"""Build an isolated passive RC2 diagnostic overlay and bounded RTL tests. No board/EDA actions."""
import argparse
from datetime import datetime
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
FROZEN = BASE / 'rc2_hdmi_centered_r1'
TOOL = Path('A:/modletech64_2020.4/win64')

def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError('non-unique patch anchor: ' + old)
    return text.replace(old, new)

def write(path, text):
    with path.open('w',encoding='utf-8',newline='\n') as stream:
        stream.write(text)

def read(path):
    return path.read_text(encoding='utf-8-sig')

def overlay(out):
    src = out / 'source'
    src.mkdir()
    manifest = json.loads(read(FROZEN / 'MANIFEST.json'))
    # Preserve every locked candidate file, not just the edited RTL.
    locked = {}
    for path in FROZEN.rglob('*'):
        if path.is_file():
            locked[str(path)] = sha(path)
    edits = {}
    def edit(name, operation):
        original = FROZEN / 'source' / name
        text = operation(read(original))
        target = src / name
        write(target, text)
        edits[name] = {'origin': str(original), 'original_sha256': sha(original),
                       'patched_sha256': sha(target)}
    def dma(t):
        t = replace(t, '    output wire O_diag_w0_error,',
                    '    output wire O_diag_w0_error,\n    output wire [31:0] O_diag_w0_addr,\n    output wire [7:0] O_diag_w0_native,')
        return replace(t, 'assign O_diag_w0_done = O_w0_frame_done;',
          "assign O_diag_w0_addr = W0_BASEADDR+{O_fdma_w0bufn,W0_addr};\n"
          "assign O_diag_w0_native = {3'd0,(ddr_write_mode==isp2ddr_mode),W0_REQ,I_fdma_wbusy,I_fdma_werror,I_fdma_w0valid};\n"
          'assign O_diag_w0_done = O_w0_frame_done;')
    edit('DMA4DDR_ctrl_v1.v', dma)
    def eth(t):
        t = replace(t, '    output wire [31:0] gmii_cdc_status,',
          '    output wire [31:0] gmii_cdc_status,slot_storage_drops,\n'
          '    output wire diag_staged_valid,diag_staged_good,')
        t = replace(t, '    wire staged_valid, staged_error, staged_packet_good;',
          '    wire staged_valid, staged_error, staged_packet_good;\n'
          '    assign diag_staged_valid=staged_valid;assign diag_staged_good=staged_packet_good;')
        return replace(t, '.mac_valid(pc_rx_valid), .mac_error(pc_rx_error), .status(gmii_cdc_status)',
          '.mac_valid(pc_rx_valid), .mac_error(pc_rx_error), .status(gmii_cdc_status),\n'
          '        .storage_drop_count(slot_storage_drops)')
    edit('ethernet_video_link.sv', eth)
    def endpoint(t):
        # The frozen PDS input allows this forward declaration; ModelSim does not.
        t = replace(t, ' wire n_wr_en,n_rd_en;', ' wire pre_done;\n wire n_wr_en,n_rd_en;')
        t = replace(t, ' wire pre_done,pre_error,', ' wire pre_error,')
        t = replace(t, ' output wire video_request_o,video_release_o,',
          ' output wire video_request_o,video_release_o,\n'
          ' output wire diag_rd_en_o,output wire[11:0]diag_rd_addr_o,input wire[31:0]diag_rd_data_i,')
        t = replace(t, ' assign osd_cfg_wr_o=',
          ' assign diag_rd_en_o=n_rd_en;assign diag_rd_addr_o=n_rd_addr;\n assign osd_cfg_wr_o=')
        return replace(t, 'n_rd_addr[11:8]==7?osd_cfg_rd_data_i:0;',
          'n_rd_addr[11:8]==7?osd_cfg_rd_data_i:n_rd_addr[11:8]>=8&&n_rd_addr[11:8]<=12?diag_rd_data_i:0;')
    edit('vision_soc_endpoint.sv', endpoint)
    def top(t):
        t = replace(t, '    wire osd_cfg_wr;',
          '    wire diag_rd_en;wire[11:0]diag_rd_addr;wire[31:0]diag_rd_data;\n'
          '    wire[31:0]slot_storage_drops,diag_w0_addr;wire[7:0]diag_w0_native;\n'
          '    wire diag_staged_valid,diag_staged_good;\n    wire osd_cfg_wr;')
        t = replace(t, '      .osd_cfg_wr_o(osd_cfg_wr),',
          '      .diag_rd_en_o(diag_rd_en),.diag_rd_addr_o(diag_rd_addr),.diag_rd_data_i(diag_rd_data),\n'
          '      .osd_cfg_wr_o(osd_cfg_wr),')
        t = replace(t, '        assign video_request=0;',
          '        assign diag_rd_en=0;assign diag_rd_addr=0;\n        assign video_request=0;')
        t = replace(t, '.rx_filtered_packets(rx_filtered_packets), .gmii_cdc_status(gmii_cdc_status),',
          '.rx_filtered_packets(rx_filtered_packets), .gmii_cdc_status(gmii_cdc_status),\n'
          '        .slot_storage_drops(slot_storage_drops),.diag_staged_valid(diag_staged_valid),.diag_staged_good(diag_staged_good),')
        t = replace(t, '        .O_diag_w0_state  (w0_state_debug),',
          '        .O_diag_w0_state  (w0_state_debug),\n'
          '        .O_diag_w0_addr(diag_w0_addr),.O_diag_w0_native(diag_w0_native),')
        ports = '''recovered_rx_clk pc_rx_clk core_clk pix_clk recovered_rx_valid recovered_rx_error
recovered_fcs_bad staged_fcs_bad staged_fcs_malformed rx_filtered_packets slot_storage_drops
gmii_cdc_status phy_status_ref phy_delays_ref pc_fcs_good_count pc_fcs_bad_count pc_fcs_malformed_count
mac_filtered_packets mac_storage_drops gated_fcs_bad gated_fcs_malformed pc_packet_count pc_pixel_count
pc_header_reject_count pc_active_frame_id pc_gate_debug w0_input_debug pc_frame_start_pulse
pc_frame_done_pulse pc_frame_bad_pulse video_w0_tvalid diag_w0_full pc_w0_abort_toggle
pc_w0_abort_done_toggle diag_w0_done diag_w0_error diag_w0_bufn w0_state_debug diag_w0_addr
diag_w0_native dma_axi_awvalid dma_axi_awready dma_axi_bvalid dma_axi_bready dma_axi_bresp
r0_tvalid r0_tready r0_tuser r0_en r0_frame_sequence_valid r0_frame_sequence tx_init_done init_fail'''.split()
        block = '\n    vision_video_diag u_video_diag(\n'
        block += '      .reset_n(rst_in&&core_clk_rst_n&&pix_reset_n&&npu_rst_n),.npu_clk(npu_clk_50),\n'
        block += '      .rd_en(diag_rd_en),.rd_addr(diag_rd_addr),.rd_data(diag_rd_data),\n'
        block += '      .staged_valid(diag_staged_valid),.staged_packet_good(diag_staged_good),\n'
        block += ',\n'.join('      .'+p+'('+('dbg_ddrphy_init_fail' if p=='init_fail' else p)+')' for p in ports)+');\n'
        return replace(t, '\nendmodule\n\n\n//---', block + '\nendmodule\n\n\n//---')
    edit('colorbar2hdmi_ddr_test_125.sv', top)
    shutil.copy2(HERE / 'vision_video_diag.sv', src / 'vision_video_diag.sv')
    row = {'status': 'ISOLATED_NOT_IMPLEMENTED', 'frozen': str(FROZEN),
           'frozen_manifest_sha256': sha(FROZEN / 'MANIFEST.json'),
           'locked': locked, 'edits': edits, 'new_module_sha256': sha(src / 'vision_video_diag.sv')}
    write(out / 'OVERLAY.json', json.dumps(row, indent=2)+'\n')
    return row

def fixture(out):
    origin = BASE / 'pipeline_modelsim_r1/video_dma_fixture.sv'
    t = read(origin)
    t = replace(t, ' output wire w0done,w0error,w0overflow,',
      ' output wire w0done,w0error,w0overflow,\n'
      ' input wire abort_toggle,output wire abort_ack, input wire stall_writes,\n'
      ' input wire pixclk,read_request,read_ready,output wire read_valid,read_first,read_last,\n'
      ' output wire[31:0]read_data,read_sequence,output wire read_sequence_valid,\n'
      ' output wire[31:0]w0_input_debug,w0_state_debug,diag_w0_addr,\n'
      ' output wire[7:0]diag_w0_native,diag_w0_bufn,')
    t = replace(t, '.ENABLE_VSYNC(0)', '.ENABLE_VSYNC(1)')
    # Bounded four-line window: full width, FIFO depth, FDMA/AXI burst sizes unchanged.
    t = replace(t, '.W0_YSIZE(720)', '.W0_YSIZE(4)')
    t = replace(t, '.ENABLE_R0(0)', '.ENABLE_R0(1),.R0_FRAME_DESCRIPTOR_ENABLE(1),.R0_DATAWIDTH(32),'
                '.R0_XSIZE(1280),.R0_XSTRIDE(1280),.R0_YSIZE(4),.R0_XDIV(2),.R0_BUFSIZE(3),.R0_BASEADDR(0)')
    t = replace(t, ".I_W0_abort_toggle(1'b0),.O_W0_abort_done_toggle(),",
      '.I_W0_abort_toggle(abort_toggle),.O_W0_abort_done_toggle(abort_ack),\n'
      ' .O_diag_w0_input(w0_input_debug),.O_diag_w0_state(w0_state_debug),\n'
      ' .O_diag_w0_addr(diag_w0_addr),.O_diag_w0_native(diag_w0_native),.O_diag_w0_bufn(diag_w0_bufn),')
    for p,value in [('I_R0_en','read_request'),('I_R0sync_en',"1'b1"),('I_R0_rclk','pixclk'),('I_R0_tready','read_ready')]:
        t=replace(t, '.'+p+"(32'd0)", '.'+p+'('+value+')')
    for p,value in [('O_R0_tuser','read_first'),('O_R0_tvalid','read_valid'),('O_R0_tdata','read_data'),('O_R0_tlast','read_last')]:
        t=replace(t, '.'+p+'()', '.'+p+'('+value+')')
    t=replace(t, '.O_R0_sync_cnt(),', '.O_R0_sync_cnt(),.O_R0_frame_sequence(read_sequence),.O_R0_frame_sequence_valid(read_sequence_valid),')
    t=replace(t, 'wready<=wactive&&(cycles%4!=1);', 'wready<=wactive&&!stall_writes&&(cycles%4!=1);')
    write(out/'video_dma_fixture.sv',t)
    return {'origin':str(origin),'sha256':sha(origin),'patched_sha256':sha(out/'video_dma_fixture.sv')}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--attempt',type=int,required=True)
    args=parser.parse_args()
    out=BASE/('video_diag_r'+str(args.attempt))
    out.mkdir(exist_ok=False)
    row={'status':'PREPARING','started':datetime.now().astimezone().isoformat(),'out':str(out),'steps':[]}
    try:
        ov=overlay(out);row['overlay_sha256']=sha(out/'OVERLAY.json')
        row['fixture']=fixture(out)
        sources=[out/'source/vision_video_diag.sv',out/'video_dma_fixture.sv']
        names=['DMA4DDR_ctrl_v1.v','WFIFO_VIDEO.v','uiFDMA.v','WFIFOdma_v1.v','RFIFOdma_v1.v',
               'RFIFO_VIDEO.v','sfifo.v','dma_stream_packer.v','uisetvbuf.v','pc_w0_admission.sv',
               'gmii_rx_stage.sv','gmii_fcs_monitor.v','gmii_packet_slot_cdc.sv','gmii_mac_packet_filter.sv',
               'pc_video_udp_rx.v','npu_mmio_cdc.sv','axi_cdc_channel.sv','async_fifo_gray.sv']
        for name in names:
            p=out/'source'/name
            if not p.exists():shutil.copy2(FROZEN/'source'/name,p)
            sources.append(p)
        # Compile all modified production glue too; the top supplies rst_sync.
        shutil.copy2(FROZEN/'source/include/soc_address_map.vh',out/'source/soc_address_map.vh')
        sources += [out/'source'/n for n in ['colorbar2hdmi_ddr_test_125.sv','ethernet_video_link.sv','vision_soc_endpoint.sv']]
        for name in ['tb_video_diag.sv','tb_video_diag_cdc.sv']:
            shutil.copy2(HERE/name,out/name);sources.append(out/name)
        row['source_sha256']={str(p):sha(p) for p in sources}
        tmp=out/'tmp_ascii';tmp.mkdir()
        env=dict(os.environ,TEMP=str(tmp),TMP=str(tmp))
        def step(name,cmd,budget=90):
            command=list(map(str,cmd))
            with (out/(name+'.log')).open('wb') as log:
                r=subprocess.run(command,cwd=out,stdout=log,stderr=subprocess.STDOUT,timeout=budget,env=env)
            row['steps'].append({'name':name,'command':command,'exit_code':r.returncode,'log_sha256':sha(out/(name+'.log'))})
            if r.returncode:raise RuntimeError('first failure: '+name)
        # Build only; this script has no SSH/JTAG/UART entry point.
        spec=importlib.util.spec_from_file_location('diag_layout',REPO/'designs/v0.6.0-d750-175-camera-touch-integration/tools/build_soc_bringup.py')
        layout=importlib.util.module_from_spec(spec);spec.loader.exec_module(layout)
        write(out/'start.S',layout.START);write(out/'link.ld',layout.LINK)
        shutil.copy2(HERE/'video_diag_snapshot.c',out/'video_diag_snapshot.c')
        def wsl(p):return '/mnt/a/'+p.as_posix().split(':/',1)[1]
        step('firmware',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc','-march=rv32im_zicsr','-mabi=ilp32',
          '-O2','-ffreestanding','-fno-builtin','-nostdlib','-mno-relax','-msmall-data-limit=0','-Wl,--no-relax',
          '-T',wsl(out/'link.ld'),wsl(out/'start.S'),wsl(out/'video_diag_snapshot.c'),'-lgcc','-o',wsl(out/'snapshot.elf')])
        step('image',['wsl','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',wsl(out/'snapshot.elf'),wsl(out/'snapshot.bin')])
        if (out/'snapshot.bin').stat().st_size>=0xd000:raise RuntimeError('firmware exceeds SRAM budget')
        row['firmware']={'bytes':(out/'snapshot.bin').stat().st_size,'sha256':sha(out/'snapshot.bin'),
                         'source_sha256':sha(out/'video_diag_snapshot.c'),'scope':'BUILD_ONLY_NOT_CPU_EXECUTED_OR_BOARD_TESTED'}
        step('library',[TOOL/'vlib.exe','work'])
        step('compile',[TOOL/'vlog.exe','-sv','+incdir+'+str(out/'source'),*sources])
        for bench in ['tb_video_diag_cdc','tb_video_diag']:
            marker=bench+'.done'
            write(out/(bench+'.do'),'onerror {quit -f -code 2}\nonbreak {if {[file exists '+marker+']} {quit -f -code 0} else {quit -f -code 3}}\nrun -all\nquit -f -code 4\n')
            step(bench,[TOOL/'vsim.exe','-c','-onfinish','stop','-t','1ps','work.'+bench,'-do',out/(bench+'.do')],120)
            log=read(out/(bench+'.log'))
            if '** Fatal:' in log or (out/marker).read_text().strip()!=bench+'_PASS':raise RuntimeError('missing success '+bench)
        spec=importlib.util.spec_from_file_location('diag_decode',HERE/'video_diag_decode.py')
        decoder=importlib.util.module_from_spec(spec);spec.loader.exec_module(decoder)
        records=decoder.parse(read(out/'snapshots_uart.txt'))
        decoded=decoder.compare(records[0],records[1],5120)
        if not decoded['complete_counter_chain']:raise RuntimeError('decoder did not recognize actual good second frame')
        for corrupted in [read(out/'snapshots_uart.txt').split('VDG_END')[0],
                          read(out/'snapshots_uart.txt').split('VDG_END')[0]+'VDG_END\nVDG ADDR=00000900 DATA=00000000\n',
                          read(out/'snapshots_uart.txt').replace('STATUS=00000002','STATUS=00000004',1),
                          read(out/'snapshots_uart.txt').replace('VDG ADDR=00000900','VDG ADDR=00000904',1)]:
            try:decoder.parse(corrupted)
            except ValueError:pass
            else:raise RuntimeError('decoder accepted corrupted or invalid snapshot')
        write(out/'DECODED.json',json.dumps(decoded,indent=2)+'\n')
        row['decoder']='PASS_SIM_SECOND_FRAME_AND_REJECT_INVALID_TRUNCATED_DUPLICATE_LOGS'
        row['status']='PASS_DIRECTED_DIAGNOSTICS_NOT_BOARD_ROOTCAUSE'
    except Exception as e:
        row.update(status='FAIL',first_failure=str(e))
        raise
    finally:
        if 'ov' in locals():
            row['frozen_unchanged']=all(Path(p).exists() and sha(p)==h for p,h in ov['locked'].items())
            if not row['frozen_unchanged']:row['status']='FAIL_FROZEN_CHANGED'
        row['finished']=datetime.now().astimezone().isoformat()
        write(out/'RESULT.json',json.dumps(row,indent=2)+'\n')
        print(json.dumps(row,indent=2))
    if not row.get('frozen_unchanged'):raise RuntimeError('frozen identity check failed')

if __name__=='__main__':main()
