"""Real CPU instructions and production raw-LBA loader through native SD and DDR models."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import time
import zlib

from run_c10_boot_placement import REPO, sha, write
from modelsim_result_gate import result_gate

BOOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1')
ROOT = BOOT.parent / 'sd_cpu_payload_r1'
EVIDENCE = REPO / 'evidence/C10_SD_CPU_PAYLOAD_20261029'


def wsl(path):
    path = Path(path).resolve().as_posix()
    return '/mnt/' + path[0].lower() + path[2:]


def windows(path):
    return Path(path[5].upper() + ':' + path[6:])


def run(command, name, out, record, budget):
    log = out / (name + '.log')
    if log.exists():
        history = out / 'diagnostics'
        history.mkdir(exist_ok=True)
        index = len(list(history.glob(name+'-*.log')))+1
        log.rename(history/(name+'-%d.log'%index))
    start = time.monotonic()
    with log.open('wb') as stream:
        try:
            code = subprocess.run([str(p) for p in command], cwd=out, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=budget).returncode
        except subprocess.TimeoutExpired:
            code = 124
    row = {'name': name, 'command': [str(p) for p in command], 'exit_code': code,
           'seconds': round(time.monotonic()-start, 3), 'log_sha256': sha(log), 'passed':code==0}
    record['steps'].append(row)
    write(out/'RESULT.json', record)
    print(name, code, row['seconds'], flush=True)
    if code:
        record['status']='FAIL_OR_TIMEOUT_'+name.upper()
        write(out/'RESULT.json', record)
        raise RuntimeError(log.read_text(errors='replace')[-2000:])
    return log.read_text(errors='replace')


def make_tb(out):
    project = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/project'
    source = project/'snapshot/npu/tests/tb_cpu_npu_dma0.sv'
    text = source.read_text().split(' npu_soc_endpoint ep(')[0]
    text = text.replace('module tb_cpu_npu_dma0;', 'module tb_sd_cpu;')
    text = text.replace('parameter N_HALF=10,U_HALF=2.5,DELAY=37;',
                        'parameter N_HALF=10,U_HALF=4,DELAY=37;')
    text = text.replace(' wire irq;', ' wire irq=0;\n tri1 sd_cmd;tri1[3:0]sd_dat;\n wire sd_clk;reg[31:0]marker=0;')
    text = text.replace('"npu/tests/cpu_npu.memh"', '"boot.memh"')
    text = text.replace('.UART_CLOCK_HZ(200_000_000), .SD_CLOCK_HZ(200_000_000)',
                        '.UART_CLOCK_HZ(125_000_000), .SD_CLOCK_HZ(125_000_000)')
    text = text.replace('.SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1)',
                        '.SD_DATA_CLK_HZ(6_250_000), .SD_IO_PIPELINE(0)')
    for before, after in [('.sdclk_o()', '.sdclk_o(sd_clk)'), ('.sdcmd_io()', '.sdcmd_io(sd_cmd)'),
                          ('.sddat_io()', '.sddat_io(sd_dat)'),
                          ('.led_bus_value_o()', '.led_bus_value_o()')]:
        if text.count(before) != 1:
            raise RuntimeError('CPU fixture changed: '+before)
        text = text.replace(before, after)
    fixture = source.read_text().split(' shared_dma_fixture #(.DELAY(DELAY)) ram(')[1].split(
        ' assign dma_r3_tvalid_i')[0]
    text += '''
 assign npu_wr_ready_i=0;assign npu_wr_rsp_valid_i=0;
 assign npu_rd_ready_i=0;assign npu_rd_rsp_valid_i=0;assign npu_rd_data_i=0;
 assign nw_req_o=0;assign nw_addr_o=0;assign nw_beats_o=0;assign nw_data_o=0;assign nw_strb_o=0;
 assign nr_req_o=0;assign nr_addr_o=0;assign nr_beats_o=0;
 reg inject_read_error=0,inject_write_error=0;
 // Simulation-only startup acceleration, identical to the frozen pin-level SD test.
 // Native command/data timing and all CRC/DMA semantics remain active.
 defparam cpu.u_peripherals.u_axi2sd.INIT_PRECLOCKS=80;
 shared_dma_fixture #(.DELAY(DELAY),.W2_DEPTH(2048)) ram(''' + fixture
    text += '''
 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;
 wire[31:0]card_commands,card_sectors;
 sd_card_read_model card(.clk(sd_clk),.rst_n(rst_n),.cmd(sd_cmd),.dat(sd_dat),
                        .commands(card_commands),.sectors(card_sectors));
 reg[7:0]expected[0:511];reg corrupt=0,changed=0;
 integer cycles=0,sd_starts=0,sd_done=0,read_starts=0,result_fd;
 reg[31:0]previous=0;
 task automatic complete(input string tag);
  integer f;
  begin f=$fopen("qualification.done","w");$fwrite(f,"%s\\n",tag);$fclose(f);$finish;end
 endtask
 initial begin
  $readmemh("feature_512_bytes.memh",expected);
  inject_write_error=$test$plusargs("inject_bresp");
  corrupt=$test$plusargs("corrupt_readback");
  for(integer i=0;i<1048576;i++)ram.mem[i]=8'h5a;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always@(posedge ui_clk)if(rst_n)begin
  cycles=cycles+1;
  // Observe the real accepted LED write before its intentional 8-bit truncation.
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
     marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!==previous)begin
   $display("CPU_SD_MARKER cycle=%0d value=%h",cycles,marker);previous=marker;$fflush();
  end
  if(npu_wr_valid_o||npu_rd_valid_o)$fatal(1,"Unexpected NPU MMIO in SD-only test");
  if(dma_r3_read_start_o)$fatal(1,"Unexpected DDR instruction fetch");
  if(dma_w2_write_start_o)begin
   sd_starts=sd_starts+1;
   if(dma_w2_addr_base_o!==32'h10400000||dma_w2_filesize_o!=128)
     $fatal(1,"Incorrect payload address or size");
  end
  if(dma_w2_done_i)begin
   sd_done=sd_done+1;
   if(ram.b_count+int'(ram.bvalid&&ram.bready)!=ram.aw_count)
     $fatal(1,"DMA done precedes final B response");
   if(!inject_write_error)for(integer i=0;i<512;i++)
     if(ram.mem[i]!==expected[i])$fatal(1,"SD DDR byte mismatch offset=%0d",i);
   if(corrupt&&!changed)begin ram.mem[17]=ram.mem[17]^1;changed=1;end
  end
  if(dma_r2_read_start_o)begin
   read_starts=read_starts+1;
   if(dma_r2_addr_base_o<32'h10400000||
      dma_r2_addr_base_o+dma_r2_filesize_o*4>32'h10400200)
     $fatal(1,"CPU read outside payload alias addr=%h words=%0d",dma_r2_addr_base_o,dma_r2_filesize_o);
  end
  if(inject_write_error&&marker===32'hbad00005)begin
   if(sd_starts!=1||sd_done!=1||read_starts!=0)$fatal(1,"Vacuous DMA error test");
   $display("CPU_SD_EXPECTED_BRESP_ERROR_PASS cycles=%0d",cycles);complete("CPU_SD_EXPECTED_BRESP_ERROR_PASS");
  end else if(corrupt&&marker===32'hbad00006)begin
   if(!changed||read_starts==0)$fatal(1,"Vacuous CRC error test");
   $display("CPU_SD_EXPECTED_CRC_ERROR_PASS cycles=%0d",cycles);complete("CPU_SD_EXPECTED_CRC_ERROR_PASS");
  end else if(marker[31:16]===16'hbad0)$fatal(1,"CPU firmware failure %h",marker);
  else if(marker===32'h600d5100)begin
   if(inject_write_error||corrupt||card_sectors!=1||sd_starts!=1||sd_done!=1||
      read_starts<1||ram.b_count!=ram.aw_count)$fatal(1,"Vacuous CPU SD PASS");
   result_fd=$fopen("metrics.json","w");
   $fwrite(result_fd,"{\\"cpu_cycles\\":%0d,\\"sd_commands\\":%0d,\\"sectors\\":%0d,\\"sd_starts\\":%0d,\\"read_starts\\":%0d,\\"aw\\":%0d,\\"b\\":%0d,\\"ar\\":%0d}\\n",
           cycles,card_commands,card_sectors,sd_starts,read_starts,ram.aw_count,ram.b_count,ram.ar_count);
   $fclose(result_fd);
   $display("CPU_SD_PAYLOAD_CRC_PASS cycles=%0d reads=%0d",cycles,read_starts);complete("CPU_SD_PAYLOAD_CRC_PASS");
  end
  if(cycles>6000000)$fatal(1,"CPU SD timeout marker=%h commands=%0d sectors=%0d",marker,card_commands,card_sectors);
 end
endmodule
'''
    target = out/'tb_sd_cpu.sv'
    target.write_text(text)
    return target


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--prepare', action='store_true')
    ap.add_argument('--run', action='store_true')
    ap.add_argument('--refresh-fixture', action='store_true')
    ap.add_argument('--archive-result', action='store_true')
    args = ap.parse_args()
    out = ROOT
    if args.archive_result:
        record=json.loads((out/'RESULT.json').read_text())
        latest=record['steps'][-5:]
        if ([row['name'] for row in latest]!=['vlib','compile','nominal','bresp','corrupt']
                or any(row['exit_code']!=0 or not row['passed'] for row in latest)
                or record['status']!='PASS_CPU_SD_RAW_LBA_DDR_MODEL_CRC_WITH_TWO_NEGATIVES'):
            raise RuntimeError('latest strict qualification is incomplete')
        record['historical_steps_not_latest_qualification']=record.get('historical_steps_not_latest_qualification',[])+record['steps'][:-5]
        record['steps']=latest
        record['latest_qualification_scope']='Only these five steps establish current PASS; earlier attempts are retained separately.'
        write(out/'RESULT.json',record)
        write(EVIDENCE/'RESULT.json',record)
        return
    if args.prepare:
        out.mkdir(exist_ok=False)
        data = (REPO/'evidence/C10_SD_CONTROLLER_DDR_20261029/payload.bin').read_bytes()
        if len(data)!=512:
            raise RuntimeError('expected frozen feature segment')
        (out/'payload.bin').write_bytes(data)
        (out/'feature_512_bytes.memh').write_text(''.join('%02x\n'%b for b in data))
        (out/'payload_config.h').write_text('#define PAYLOAD_BYTES 512u\n#define PAYLOAD_LBA 0x123u\n#define PAYLOAD_CRC 0x%08xu\n'%zlib.crc32(data))
        # The card receives bytes solely over its native pins. No DDR preloading.
        card = REPO/'designs/v0.5.0-cpu-ethernet-hdmi-integrated/project/tests/sd_card_read_model.sv'
        model = card.read_text()
        model = model.replace(' reg cmd_oe=0,cmd_out=1,dat_oe=0;',
            ' reg[7:0]payload[0:511];initial $readmemh("feature_512_bytes.memh",payload);\n reg cmd_oe=0,cmd_out=1,dat_oe=0;')
        model = model.replace("value=((n/2)*37)^lba^8'h5a;", 'value=payload[n/2];')
        model = model.replace('17: begin response(17,0,0);', '17: begin if(arg!=32\'h123)$fatal(1,"Wrong raw LBA");response(17,0,0);')
        (out/'sd_payload_card_model.sv').write_text(model)
        make_tb(out)
        package = REPO/'evidence/c10_firmware_build_20261029_r16/source/software'
        fat = package/'fatfs_cn'
        sw = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'
        tests = REPO/'tests/c10_sd_cpu'
        record = {'status':'BUILDING', 'scope':'CPU_INSTRUCTIONS_RAW_LBA_SD_CONTROLLER_SHARED_DMA_DDR_MODEL_NOT_FREERTOS_FATFS_OR_BOARD',
                  'cpu_hz':125000000,'sd_data_hz':6250000, 'payload_bytes':512,
                  'payload_sha256':sha(out/'payload.bin'), 'crc32':'%08x'%zlib.crc32(data),
                  'cpu_destination':'0x90400000', 'ddr_local_destination':'0x10400000',
                  'source_descriptor_offset':'0x00400000', 'steps':[]}
        flags = ['-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0',
                 '-O2','-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections',
                 '-nostdlib','-nostartfiles','-Wl,--gc-sections,--no-relax',
                 '-T',wsl(tests/'link.ld'),'-I',wsl(sw),'-I',wsl(out),
                 '-I',wsl(package/'freertos_demo/app'),'-I',wsl(fat/'include'),
                 '-I',wsl(fat/'drivers'),'-I',wsl(fat/'fs/fatfs'),'-I','/usr/include/newlib']
        src = [tests/'start.S',tests/'main.c',sw/'c10_payload.c',fat/'drivers/sdio.c']
        record['software_inputs']={str(p):sha(p) for p in src+[tests/'link.ld',package/'freertos_demo/app/soc_address_map.h',fat/'include/soc.h',fat/'drivers/sdio.h',sw/'c10_payload.h']}
        run(['wsl.exe','-d','Ubuntu-A','--','riscv64-unknown-elf-gcc']+flags+
            [wsl(p) for p in src]+['-lgcc','-o',wsl(out/'sd_cpu.elf')], 'firmware_build',out,record,60)
        run(['wsl.exe','-d','Ubuntu-A','--','riscv64-unknown-elf-objcopy','-O','binary',
             wsl(out/'sd_cpu.elf'),wsl(out/'sd_cpu.bin')], 'objcopy',out,record,15)
        binary = (out/'sd_cpu.bin').read_bytes()
        binary += b'\0'*(-len(binary)%4)
        (out/'boot.memh').write_text('@00000800\n'+''.join('%08x\n'%int.from_bytes(binary[i:i+4],'little') for i in range(0,len(binary),4)))
        record['elf']={'path':str(out/'sd_cpu.elf'),'sha256':sha(out/'sd_cpu.elf'),'code_bytes':len(binary)}
        # Reuse r17's qualified CPU source set; exclude the large NPU graph.
        filelist = (BOOT/'full74/sources.f').read_text().splitlines()
        names = {'axi32_async_cdc.v','cpu_axi_quiesce_ctrl.v','l2_axi_unified.v','l2_cache_core.v',
                 'l2_line_axi_bridge.v','D2elAxiMerge.v','D2elCpuAxi.sv','VexiiRiscv_freertos.v',
                 'd2el_axi64_l2_bridge.sv','d2el_l2_maint_csr.sv','Dmemory_subsystem.v','Imemory_subsystem.v',
                 'axi32_dma_axis_adapter.v','axi32_loader_write_adapter.v','axi32_sync_drain_port.v',
                 'cpu_ddr_storage_subsystem_freertos.v','soc_axi_addr_decoder.v','soc_axi_master_mux.v',
                 'soc_interconnect.v','soc_peripheral_subsystem_freertos.v','soc_uart_axi.v','uart_loader.v',
                 'uart_remote_entry.v','uart_rx_phy.v','uart_tx_arbiter.v','uart_tx_phy.v',
                 'soc_machine_timer.v','soc_touch_irq.v','soc_irq_controller.v','soc_boot_sram.v'}
        sources = [windows(p) for p in filelist if Path(p).name in names]
        if len(sources)!=len(names):
            raise RuntimeError('qualified CPU sources missing')
        project = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/project'
        sources += [project/'imports/b044/ddr'/n for n in ['DMA4DDR_ctrl_v1.v','uiFDMA.v','WFIFOdma_v1.v',
                    'RFIFOdma_v1.v','sfifo.v','dma_stream_packer.v','uisetvbuf.v','WFIFO_VIDEO.v','RFIFO_VIDEO.v']]
        sources += [project/'snapshot/source/sd'/n for n in ['AXI2SD.v','sd_sectors_high.v','sdcmd_ctrl.v']]
        sources += [project/'snapshot/source/soc/sd_dma_axis_writer.v',
                    project/'snapshot/source/cdc/axi_cdc_channel.v',
                    project/'snapshot/source/ethernet/async_fifo_gray.v',
                    project/'snapshot/npu/tests/shared_dma_fixture.sv',
                    out/'sd_payload_card_model.sv',out/'tb_sd_cpu.sv']
        record['rtl_inputs'] = {str(p):sha(p) for p in sources}
        (out/'sources.f').write_text('\n'.join(str(p) for p in sources)+'\n')
        record['status']='PREPARED_NOT_SIMULATED'
        write(out/'RESULT.json',record)
    if args.refresh_fixture:
        record=json.loads((out/'RESULT.json').read_text())
        history=out/'diagnostics'
        history.mkdir(exist_ok=True)
        for p in [out/'RESULT.json',out/'tb_sd_cpu.sv']:
            index=len(list(history.glob(p.stem+'-before-fixture-*'+p.suffix)))+1
            target=history/(p.stem+'-before-fixture-%d'%index+p.suffix)
            target.write_bytes(p.read_bytes())
        make_tb(out)
        record['fixture_correction']='Observe 32-bit accepted CSR write; r17 private-app reset core is replaced with unchanged formal Boot-reset core from qualified synthesis inputs.'
        record['sd_initialization_scope']='SIM_ONLY INIT_PRECLOCKS=80 instead of hardware64000; command/data clock divisors, CRC and handshake unchanged. Not a board power-up timing result.'
        write(out/'RESULT.json',record)
    if args.prepare or args.refresh_fixture:
        record=json.loads((out/'RESULT.json').read_text())
        qualified=json.loads((BOOT/'soc_synth_initialized_r1/RESULT.json').read_text())
        lookup={Path(row['path']).name:row for row in qualified['inputs'] if row['kind']=='design'}
        updated={}
        for p in record['rtl_inputs']:
            name=Path(p).name.replace('_freertos','')
            row=lookup.get(name)
            if row:
                path=Path(row['path'])
                if sha(path)!=row['sha256']:raise RuntimeError('formal baseline input changed')
            else:
                path=Path(p)
            updated[str(path)]=sha(path)
        record['rtl_inputs']=updated
        record['formal_bindings_source_sha256']=sha(BOOT/'soc_synth_initialized_r1/RESULT.json')
        (out/'sources.f').write_text('\n'.join(updated)+'\n')
        write(out/'RESULT.json',record)
    if args.run:
        record=json.loads((out/'RESULT.json').read_text())
        record['status']='RUNNING_CPU_SD_QUALIFICATION'
        record['steps']=[]
        record.pop('first_error',None)
        write(out/'RESULT.json',record)
        for p,digest in record['rtl_inputs'].items():
            if sha(Path(p))!=digest: raise RuntimeError('source changed: '+p)
        bin_dir=Path('A:/modletech64_2020.4/win64')
        ini=out/'modelsim.ini'
        ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
        run([bin_dir/'vlib.exe','work'],'vlib',out,record,15)
        includes=REPO/'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc'
        run([bin_dir/'vlog.exe','-sv','-modelsimini',ini,'-work','work','+incdir+'+str(includes),
             *record['rtl_inputs']], 'compile',out,record,120)
        for name,flag,marker in [('nominal',[], 'CPU_SD_PAYLOAD_CRC_PASS'),
                                 ('bresp',['+inject_bresp'],'CPU_SD_EXPECTED_BRESP_ERROR_PASS'),
                                 ('corrupt',['+corrupt_readback'],'CPU_SD_EXPECTED_CRC_ERROR_PASS')]:
            if (out/'qualification.done').exists():(out/'qualification.done').unlink()
            text=run([bin_dir/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_sd_cpu',
                      *flag,'-do',result_gate(marker,out/'qualification.done')], name,out,record,180)
            if marker not in text or '** Fatal' in text:
                record['steps'][-1]['passed']=False
                record['status']='FAIL_MISSING_MARKER_OR_FATAL_'+name.upper()
                write(out/'RESULT.json',record)
                raise RuntimeError(text[-2400:])
            record['steps'][-1]['marker']=marker
        record['status']='PASS_CPU_SD_RAW_LBA_DDR_MODEL_CRC_WITH_TWO_NEGATIVES'
        record['metrics']=json.loads((out/'metrics.json').read_text())
        write(out/'RESULT.json',record)
        EVIDENCE.mkdir(exist_ok=True)
        for p in [out/'RESULT.json',out/'tb_sd_cpu.sv',out/'sd_payload_card_model.sv',out/'payload.bin',
                  out/'boot.memh',out/'sd_cpu.elf',out/'sd_cpu.bin',out/'payload_config.h',out/'sources.f',
                  *out.glob('*.log')]:
            (EVIDENCE/p.name).write_bytes(p.read_bytes())
        print(record['status'], flush=True)


if __name__=='__main__':
    try:
        main()
    except Exception as error:
        if (ROOT/'RESULT.json').exists():
            record=json.loads((ROOT/'RESULT.json').read_text())
            record['status']='FAIL_OR_TIMEOUT'
            record['first_error']=str(error)
            write(ROOT/'RESULT.json',record)
        raise
