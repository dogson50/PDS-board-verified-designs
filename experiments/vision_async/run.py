"""Isolated async overlay and directed tests. No board/client operations."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
FROZEN = BASE / 'rc2_video_diag_r1/source'
REPAIR = BASE / 'npu_target_mirror_repair_20261102_r1'
R13 = REPAIR / 'camera_runtime_r13/board_package'
OUT = BASE / 'async_video_20261103_r1'
PDS = Path('A:/pango/PDS_2025.2-ads/bin/pds.exe')
TOP = 'd750_b044_lcd_touch_integration'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def wsl(path):
    return '/mnt/' + path.drive[0].lower() + path.as_posix()[2:]


def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError('overlay anchor count %d: %s' % (text.count(old), old[:100]))
    return text.replace(old, new)


def save(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n', encoding='utf-8')


def step(folder, label, command, budget=180, env=None):
    started = time.monotonic()
    with (folder / (label + '.stdout')).open('wb') as out, (folder / (label + '.stderr')).open('wb') as err:
        p = subprocess.run([str(v) for v in command], cwd=folder, stdout=out, stderr=err,
                           timeout=budget, env=env)
    result = dict(command=[str(v) for v in command], exit_code=p.returncode,
                  wall_seconds=time.monotonic() - started)
    save(folder / (label + '.json'), result)
    print(label, p.returncode, '%.3fs' % result['wall_seconds'], flush=True)
    if p.returncode:
        raise RuntimeError(str(folder / label) + ' failed; original logs retained')
    return result


def prepare():
    out = OUT / 'source'
    out.mkdir(parents=True, exist_ok=True)
    origins = {}

    def emit(name, text):
        origins[name] = dict(path=str(FROZEN / name), sha256=sha(FROZEN / name))
        (out / name).write_text(text, 'utf-8')

    # Keep the old RFIFO default for all other users, enable ownership only on R0.
    text = (FROZEN / 'RFIFO_VIDEO.v').read_text('utf-8-sig')
    text = replace(text, 'parameter   FRAME_DESCRIPTOR_ENABLE=0',
                   'parameter   OWNED_BUFFERS=0,\nparameter   FRAME_DESCRIPTOR_ENABLE=0')
    text = replace(text, 'input I_ui_clk,', '''input wire I_owned_valid,
input wire [7:0] I_owned_bank,
input wire [31:0] I_owned_sequence,
output wire O_owned_take,
input I_ui_clk,''')
    text = replace(text, 'wire [7:0]    r0_buf_sel_active =',
                   'wire [31:0] selected_sequence = OWNED_BUFFERS ? I_owned_sequence : r0_committed_sequence;\n'
                   'wire [7:0]    r0_buf_sel_active = OWNED_BUFFERS ? I_owned_bank :')
    text = replace(text, '.di(r0_committed_sequence)', '.di(selected_sequence)')
    text = replace(text, 'wire descriptor_ready;',
                   'assign O_owned_take = OWNED_BUFFERS && R0_MS == S_RST;\nwire descriptor_ready;')
    text = replace(text, '((STRICT_FRAME_COMMIT == 0) || r0_committed_valid)',
                   '(OWNED_BUFFERS ? I_owned_valid : ((STRICT_FRAME_COMMIT == 0) || r0_committed_valid))')
    emit('RFIFO_VIDEO.v', text)

    text = (FROZEN / 'DMA4DDR_ctrl_v1.v').read_text('utf-8-sig')
    text = replace(text, 'module DMA4DDR_ctrl_v1#(', 'module DMA4DDR_ctrl_v1#(\nparameter R0_OWNED_BUFFERS=0,')
    # Ports are inserted beside the existing R0 input, not a second DMA engine.
    anchor = 'input  wire [7:0]      I_R0_buf,'
    text = replace(text, anchor, '''input wire I_R0_owned_valid,
input wire [7:0] I_R0_owned_bank,
input wire [31:0] I_R0_owned_sequence,
output wire O_R0_owned_take,
    ''' + anchor)
    text = replace(text, '.FRAME_DESCRIPTOR_ENABLE(R0_FRAME_DESCRIPTOR_ENABLE),',
                   '.OWNED_BUFFERS(R0_OWNED_BUFFERS),\n    .FRAME_DESCRIPTOR_ENABLE(R0_FRAME_DESCRIPTOR_ENABLE),')
    text = replace(text, ') u_r0fifo_video (', ''') u_r0fifo_video (
    .I_owned_valid(I_R0_owned_valid),.I_owned_bank(I_R0_owned_bank),
    .I_owned_sequence(I_R0_owned_sequence),.O_owned_take(O_R0_owned_take),''')
    text = replace(text, 'end else begin : g_r0_disabled',
                   "end else begin : g_r0_disabled\n    assign O_R0_owned_take=1'b0;")
    emit('DMA4DDR_ctrl_v1.v', text)

    text = (FROZEN / 'vision_soc_endpoint.sv').read_text('utf-8-sig')
    text = replace(text, ' input wire video_frame_valid_i,',
                   ' input wire [31:0] video_frame_stamp_i,video_frame_network_id_i,\n input wire video_frame_valid_i,')
    text = replace(text, 'reg[31:0]source_frame_base,source_frame_id;',
                   'reg[31:0]source_frame_base,source_frame_id,source_frame_stamp,source_network_id;')
    text = replace(text, 'source_frame_base<=0;source_frame_id<=0;',
                   'source_frame_base<=0;source_frame_id<=0;source_frame_stamp<=0;source_network_id<=0;')
    text = replace(text, 'source_frame_id<=video_frame_id_i;',
                   'source_frame_id<=video_frame_id_i;source_frame_stamp<=video_frame_stamp_i;source_network_id<=video_frame_network_id_i;')
    text = replace(text, "12'h0b4:n_rd_data=source_frame_base;12'h0b8:n_rd_data=source_frame_id;",
                   "12'h0b4:n_rd_data=source_frame_base;12'h0b8:n_rd_data=source_frame_id;\n"
                   "   12'h0bc:n_rd_data=source_frame_stamp;12'h0c0:n_rd_data=source_network_id;")
    emit('vision_soc_endpoint.sv', text)

    text = (FROZEN / 'vision_detection_osd.sv').read_text('utf-8-sig')
    text = replace(text, ' parameter integer BOXES=8',
                   ' parameter integer ASYNC_VIDEO=0,MAX_AGE_MS=1500,\n parameter integer BOXES=8')
    text = replace(text, ' input wire nclk,nrst_n,pclk,prst_n,',
                   ' input wire video_sequence_valid,input wire [31:0] video_sequence,time_gray,\n'
                   ' input wire nclk,nrst_n,pclk,prst_n,')
    text = replace(text, ' reg [31:0] stage_id,delivered_id,generation;', ''' reg [31:0] stage_id,delivered_id,generation,stage_stamp,active_stamp;
 reg [31:0] scan_count,update_count,observed_sequence;
 reg [31:0] ack_time,ack_video_sequence,ack_scans,ack_updates;
 reg [BOXES-1:0][31:0] stage_labels,delivered_labels;
 reg [BOXES-1:0] label_written;
 reg stamp_written;
 (* ASYNC_REG="TRUE" *) reg [31:0] time_meta,time_sync;
 wire [31:0] time_ms;
 for(genvar t=0;t<32;t=t+1)begin:decode_time
  assign time_ms[t]=^time_sync[31:t];
 end
 wire fresh=ASYNC_VIDEO==0||(video_sequence_valid&&
     $signed(video_sequence-displayed_frame_id)>=0&&
     (time_ms-active_stamp)<=MAX_AGE_MS);
 always @(posedge pclk or negedge prst_n)
  if(!prst_n)begin time_meta<=0;time_sync<=0;end
  else begin time_meta<=time_gray;time_sync<=time_meta;end''')
    text = replace(text, "12'h728:cfg_rd_data=delivered_id;",
                   "12'h720:cfg_rd_data=stage_stamp;\n   12'h724:cfg_rd_data=stage_labels[index];\n"
                   "   12'h734:cfg_rd_data=delivered_labels[index];\n"
                   "   12'h738:cfg_rd_data=ack_time;12'h73c:cfg_rd_data=ack_video_sequence;\n"
                   "   12'h740:cfg_rd_data=ack_scans;12'h744:cfg_rd_data=ack_updates;\n"
                   "   12'h728:cfg_rd_data=delivered_id;")
    text = replace(text, 'stage<=0;written<=0;stage_id<=0;',
                   'stage_stamp<=0;stage_labels<=0;delivered_labels<=0;label_written<=0;stamp_written<=0;stage<=0;written<=0;stage_id<=0;')
    text = replace(text, 'valid_commit=opened&&stage_id!=0&&stage_count<=BOXES;',
                   'valid_commit=opened&&stage_id!=0&&stage_count<=BOXES&&(ASYNC_VIDEO==0||stamp_written);')
    text = replace(text, "if(k<stage_count&&written[k]!=4'b1111)",
                   "if(k<stage_count&&(written[k]!=4'b1111||(ASYNC_VIDEO!=0&&!label_written[k])))")
    text = replace(text, 'begin delivered_id<=stage_id;generation<=generation+1;end',
                   'begin delivered_labels<=stage_labels;delivered_id<=stage_id;generation<=generation+1;end')
    text = replace(text, '1:begin opened<=1;stage_count<=0;written<=0;',
                   '1:begin opened<=1;stamp_written<=0;label_written<=0;stage_count<=0;written<=0;')
    text = replace(text, "12'h708:if(opened", "12'h720:if(opened)stage_stamp<=cfg_data;else protocol_error<=1;\n     12'h708:if(opened")
    text = replace(text, "12'h720:if(opened)stage_stamp<=cfg_data;else protocol_error<=1;",
                   "12'h720:if(opened)begin stage_stamp<=cfg_data;stamp_written<=1;end else protocol_error<=1;\n"
                   "     12'h724:if(opened)begin stage_labels[index]<=cfg_data;label_written[index]<=1;end else protocol_error<=1;")
    text = replace(text, 'if(b<active_count&&', 'if(fresh&&b<active_count&&')
    text = replace(text, 'displayed_frame_id<=0;display_age<=0;',
                   'scan_count<=0;update_count<=0;observed_sequence<=0;ack_time<=0;ack_video_sequence<=0;ack_scans<=0;ack_updates<=0;\n'
                   '   active_stamp<=0;displayed_frame_id<=0;display_age<=0;')
    text = replace(text, 'if(frame_boundary)begin', '''if(de_i&&pixel_x==0&&pixel_y==0&&video_sequence_valid&&video_sequence!=observed_sequence)begin
    observed_sequence<=video_sequence;update_count<=update_count+1;
   end
   if(frame_boundary)begin
    scan_count<=scan_count+1;''')
    text = replace(text, 'active_boxes<=stage;active_count<=stage_count;',
                   'ack_time<=time_ms;ack_video_sequence<=observed_sequence;ack_scans<=scan_count+1;ack_updates<=update_count;\n'
                   '     active_stamp<=stage_stamp;active_boxes<=stage;active_count<=stage_count;')
    emit('vision_detection_osd.sv', text)

    text = (FROZEN / 'colorbar2hdmi_ddr_test_125.sv').read_text('utf-8-sig')
    text = replace(text, 'wire[31:0]video_frame_base,video_frame_id;', '''wire[31:0]video_frame_base,video_frame_id,video_frame_stamp,video_network_id;
    wire async_write_available,async_latest_valid,async_display_take;
    wire [7:0] async_latest_bank;
    wire [31:0] async_latest_sequence,async_latest_stamp,async_time_gray;''')
    text = replace(text, '.video_request_o(video_request)',
                   '.video_frame_stamp_i(video_frame_stamp),.video_frame_network_id_i(video_network_id),\n      .video_request_o(video_request)')
    text = replace(text, '.pause_i(video_pause)', '.pause_i(!async_write_available)')
    start = text.index('    vision_video_lease u_video_lease(')
    end = text.index('    vision_detection_osd u_detection_osd', start)
    text = text[:start] + '''    vision_async_banks u_async_banks(.uclk(core_clk),.urst_n(core_clk_rst_n),
      .wclk(video_wclk),.wrst_n(rst_in),.nclk(npu_clk_50),.nrst_n(npu_rst_n),
      .write_accept(pc_frame_start_pulse&&pc_slot_ready),.write_pending(pc_packet0_pending),.write_network_id(pc_active_frame_id),
      .write_available(async_write_available),.write_bank(wr_bufn),
      .frame_done(diag_w0_done),.frame_error(diag_w0_error),.frame_bank(diag_w0_bufn),
      .abort_done_toggle(pc_w0_abort_done_toggle),.display_take(async_display_take),
      .latest_valid(async_latest_valid),.latest_bank(async_latest_bank),
      .latest_sequence(async_latest_sequence),.latest_stamp(async_latest_stamp),
      .start(video_request),.release_frame(video_release),.frame_valid(video_frame_valid),
      .frame_base(video_frame_base),.frame_id(video_frame_id),.frame_stamp(video_frame_stamp),
      .frame_network_id(video_network_id),.fault(video_fault),.time_gray(async_time_gray),
      .commits(),.reclaimed(),.display_owned(),.display_bank());
''' + text[end:]
    text = replace(text, 'vision_detection_osd u_detection_osd',
                   'vision_detection_osd #(.ASYNC_VIDEO(1)) u_detection_osd')
    text = replace(text, '.frame_boundary(r0_en)',
                   '.video_sequence_valid(r0_frame_sequence_valid),.video_sequence(r0_frame_sequence),.time_gray(async_time_gray),\n      .frame_boundary(r0_en)')
    start = text.index('    // The frame counter lives in the Ethernet parser clock domain,')
    end = text.index('    wire [7:0] rd_bufn;', start)
    text = text[:start] + '    wire [7:0] wr_bufn;\n' + text[end:]
    text = replace(text, '.R0_FRAME_DESCRIPTOR_ENABLE (1)',
                   '.R0_OWNED_BUFFERS(1),\n        .R0_FRAME_DESCRIPTOR_ENABLE (1)')
    text = replace(text, '.I_R0_buf         (rd_bufn)', '''.I_R0_owned_valid(async_latest_valid),.I_R0_owned_bank(async_latest_bank),
        .I_R0_owned_sequence(async_latest_sequence),.O_R0_owned_take(async_display_take),
        .I_R0_buf         (rd_bufn)''')
    emit('colorbar2hdmi_ddr_test_125.sv', text)
    shutil.copy2(HERE / 'vision_async_banks.sv', out)

    fw = OUT / 'firmware'
    fw.mkdir(exist_ok=True)
    for name in ['npu_full74.c', 'video_diag_snapshot.c', 'full74_config.h', 'start.S', 'link.ld']:
        shutil.copy2(R13 / name, fw)
    text = (fw / 'npu_full74.c').read_text('utf-8')
    text = replace(text, 'static void osd_committed(uint32_t id,uint32_t generation,uint32_t count) {', '''static void osd_committed(uint32_t id,uint32_t generation,uint32_t count) {
 text("N74_VIDEO stamp_ms=");hex(NPU(0x738));text(" sequence=");hex(NPU(0x73c));
 text(" scans=");hex(NPU(0x740));text(" updates=");hex(NPU(0x744));text("\\r\\n");''')
    (fw / 'npu_full74.c').write_text(text, 'utf-8')
    text = (R13 / 'npu_two_frame.c').read_text('utf-8')
    start = text.index('  snapshot(snapshots++);\n  text("N74_FRAME_BEGIN')
    end = text.index('  uint32_t start=NPU(0x00c)', start)
    text = text[:start] + '  text("N74_FRAME_BEGIN index=");hex(frame);text("\\r\\n");\n' + text[end:]
    text = replace(text, ' unsigned snapshots=0,last_input_sequence=0;', ' unsigned last_input_sequence=0;')
    text = replace(text, '  uint32_t prefix_cycles=NPU(0x00c)-start;', '''  uint32_t prefix_cycles=NPU(0x00c)-start;
  uint32_t input_sequence=NPU(0x0b8);
  if(!input_sequence||(int32_t)(input_sequence-last_input_sequence)<=0)fail(0x7951);
  text("N74_SOURCE id=");hex(input_sequence);text(" network=");hex(NPU(0x0c0));
  text(" stamp_ms=");hex(NPU(0x0bc));text(" bank=");hex(NPU(0x0b4));text("\\r\\n");''')
    text = replace(text, 'NPU(0x0b4)!=(((input_sequence-1u)%3u)<<24)',
                   '(NPU(0x0b4)!=0&&NPU(0x0b4)!=0x01000000u&&NPU(0x0b4)!=0x02000000u)')
    text = text.replace('  snapshot(snapshots++);\n', '')
    text = replace(text, '#include "npu_full74.c"',
                   '#include "npu_full74.c"\n#include "async_health.h"')
    text = replace(text, ' unsigned last_input_sequence=0;',
                   ' async_health(1);\n unsigned last_input_sequence=0;')
    text = replace(text, '  uint32_t start=NPU(0x00c),cpu_start=ticks();',
                   '  async_health(0);\n  uint32_t start=NPU(0x00c),cpu_start=ticks();')
    text = replace(text, '  unsigned error=target_submit_osd();',
                   '  async_health(0);\n  unsigned error=target_submit_osd();')
    shutil.copy2(HERE / 'async_health.h', fw)
    (fw / 'npu_async.c').write_text(text, 'utf-8')
    text = (R13 / 'npu_target_osd.h').read_text('utf-8')
    text = replace(text, 'osd_write(0x704,id);', 'osd_write(0x704,id);osd_write(0x720,osd_read(0x0bc));')
    text = replace(text, 'osd_write(0x70c,i);', 'osd_write(0x70c,i);osd_write(0x724,records[i][4]);')
    (fw / 'npu_target_osd.h').write_text(text, 'utf-8')

    save(OUT / 'MANIFEST.json', dict(status='PREPARED_ISOLATED_NOT_BOARD',
         frozen_r13_package_sha256=sha(R13 / 'PACKAGE.json'), origins=origins,
         overlay_sha256={p.name: sha(p) for p in out.iterdir()},
         firmware_sha256={p.name: sha(p) for p in fw.iterdir()},
         board_access=False, baseline_service='R13 preserved'))
    print('PREPARED', OUT, flush=True)


def firmware():
    fw = OUT / 'firmware'
    step(fw, 'compile', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(fw), '--',
         'riscv64-unknown-elf-gcc', '-march=rv32im_zicsr', '-mabi=ilp32', '-O2',
         '-Wall', '-Wextra', '-Werror', '-ffreestanding', '-nostdlib',
         '-DFULL74_CAMERA', '-DFULL74_LIVE', '-DFULL74_FRAME_COUNT=0',
         '-T', 'link.ld', 'start.S', 'npu_async.c', '-o', 'npu_async.elf'])
    step(fw, 'binary', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(fw), '--',
         'riscv64-unknown-elf-objcopy', '-O', 'binary', 'npu_async.elf', 'npu_async.bin'])
    manifest = json.loads((OUT / 'MANIFEST.json').read_text('utf-8'))
    manifest['firmware_sha256'] = {p.name: sha(p) for p in fw.iterdir()
                                 if p.suffix in ['.c', '.h', '.S', '.ld', '.elf', '.bin']}
    manifest['firmware_bytes'] = (fw / 'npu_async.bin').stat().st_size
    save(OUT / 'MANIFEST.json', manifest)


def host():
    folder = OUT / 'host'
    folder.mkdir(exist_ok=True)
    native = REPO / 'designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.cs'
    text = native.read_text('utf-8-sig')
    text = replace(text, 'long sendDone = NowTicks();', '''long sendDone = NowTicks();
                    Console.WriteLine("ASYNC_SENT frame={0}", frame);
                    Console.Out.Flush();''')
    path = folder / 'async_sender.cs'
    path.write_text(text, 'utf-8')
    shutil.copy2(HERE / 'host.py', folder)
    shutil.copy2(REPO / 'experiments/vision_video/npu_camera_live_control.py', folder)
    step(folder, 'compile', ['C:/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe',
         '/nologo', '/unsafe', '/optimize+', '/out:' + str(folder / 'async_sender.exe'), path])


def host_test(attempt):
    folder = OUT / ('host_test_r%d' % attempt)
    folder.mkdir(exist_ok=False)
    for name in ['host.py', 'test_host.py']:
        shutil.copy2(HERE / name, folder)
    shutil.copy2(REPO / 'experiments/vision_video/npu_camera_live_control.py', folder)
    step(folder, 'run', [sys.executable, '-m', 'unittest', '-v', 'test_host'], 20)


def health_test(attempt):
    folder = OUT / ('health_test_r%d' % attempt)
    folder.mkdir(exist_ok=False)
    for name in ['async_health.h', 'test_health.cpp']:
        shutil.copy2(HERE / name, folder)
    step(folder, 'compile', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--',
         'g++', '-std=c++17', '-O2', '-Wall', '-Wextra', '-Werror', 'test_health.cpp', '-o', 'health_test'], 30)
    step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--', './health_test'], 10)


def simulate(kind, engine, attempt):
    load = kind == 'load'
    folder = OUT / ('%s_%s_r%d' % (kind, engine, attempt))
    if load:
        kind = 'ddr'
    folder.mkdir(exist_ok=False)
    source = OUT / 'source'
    names = ['vision_async_banks.sv']
    if kind == 'osd':
        names += ['vision_detection_osd.sv']
    if kind == 'ddr':
        names += ['DMA4DDR_ctrl_v1.v', 'RFIFO_VIDEO.v', 'vision_detection_osd.sv',
                  'WFIFO_VIDEO.v', 'WFIFOdma_v1.v', 'RFIFOdma_v1.v', 'uiFDMA.v',
                  'sfifo.v', 'dma_stream_packer.v', 'uisetvbuf.v', 'pc_w0_admission.sv',
                  'hdmi_readout.sv', 'vision_video32_reader.sv',
                  'p125_unified_tagged_read_engine.sv', 'axi_cdc_channel.sv', 'async_fifo_gray.sv']
    sources = []
    for name in names:
        origin = source / name if (source / name).exists() else FROZEN / name
        shutil.copy2(origin, folder / name)
        sources.append(folder / name)
    top = 'tb_async_' + kind
    shutil.copy2(HERE / (top + '.sv'), folder)
    if load:
        path = folder / (top + '.sv')
        path.write_text(replace(path.read_text('utf-8'), 'parameter BACKGROUND_LOAD=0',
                                'parameter BACKGROUND_LOAD=1'), 'utf-8')
    sources.append(folder / (top + '.sv'))
    if kind == 'ddr':
        text = (BASE / 'scanout_verilator_r1/video_dma_fixture.sv').read_text('utf-8-sig')
        if load:
            text = replace(text, 'mem[0:11059199]', 'mem[0:11059711]')
            text = replace(text, 'begin if((a>>24)>2',
                           'begin if(a>=32\'h10000000&&a<32\'h10000200)return 11059200+(a-32\'h10000000);\n if((a>>24)>2')
            text = replace(text, 'wbad<=inject_write_error&&(aw_count%8==2);',
                           'wbad<=inject_write_error&&awaddr[29:28]==0&&(aw_count%8==2);')
        text = replace(text, ' output wire w0done,w0error,w0overflow,', ''' output wire w0done,w0error,w0overflow,
 input wire abort_request,output wire abort_ack,
 output wire [7:0] w0completed_bank,
 input wire owned_valid,input wire [7:0] owned_bank,input wire [31:0] owned_sequence,
 output wire owned_take,''')
        text = replace(text, '.R0_FRAME_DESCRIPTOR_ENABLE(1)', '.R0_OWNED_BUFFERS(1),.R0_FRAME_DESCRIPTOR_ENABLE(1)')
        text = replace(text, ".I_W0_abort_toggle(1'b0),.O_W0_abort_done_toggle(),",
                       '.I_W0_abort_toggle(abort_request),.O_W0_abort_done_toggle(abort_ack),\n'
                       ' .O_diag_w0_bufn(w0completed_bank),')
        text = replace(text, '.I_R0_buf(32\'d0),', '''.I_R0_buf(32'd0),
 .I_R0_owned_valid(owned_valid),.I_R0_owned_bank(owned_bank),
 .I_R0_owned_sequence(owned_sequence),.O_R0_owned_take(owned_take),''')
        path = folder / 'video_dma_fixture.sv'
        path.write_text(text, 'utf-8')
        sources.append(path)
    save(folder / 'INPUTS.json', {p.name: sha(p) for p in sources})
    if engine == 'verilator':
        obj = '/tmp/c10-async-%s-r%d-obj' % ('load' if load else kind, attempt)
        step(folder, 'compile', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--',
             'verilator', '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2',
             '--top-module', top, '--Mdir', obj, *[wsl(p) for p in sources]], 240)
        step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--', obj + '/V' + top], 480 if load else 300)
    else:
        tool = Path('A:/modletech64_2020.4/win64')
        temp = folder / 'temp'
        temp.mkdir()
        env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        step(folder, 'library', [tool / 'vlib.exe', 'work'])
        step(folder, 'compile', [tool / 'vlog.exe', '-sv', *sources])
        script = folder / 'run.do'
        script.write_text('onerror {quit -code 1 -force}\n'
                          'onbreak {if {[file exists qualification.done]} {quit -code 0 -force} else {quit -code 1 -force}}\n'
                          'run -all\nquit -code 0 -force\n', 'ascii')
        step(folder, 'run', [tool / 'vsim.exe', '-c', '-onfinish', 'stop', '-t', '1ps',
             'work.' + top, '-do', script], 300, env)
    text = (folder / 'run.stdout').read_text(errors='replace')
    if 'ASYNC_%s_PASS' % kind.upper() not in text or not (folder / 'qualification.done').exists():
        raise RuntimeError('simulation completion missing: ' + str(folder))
    save(folder / 'RESULT.json', dict(status='PASS_SIM_ONLY',
         summary=[line for line in text.splitlines() if 'ASYNC_' in line],
         scope='Actual ownership/CDC RTL; DDR test also real DMA, source reader, scanout and OSD. '
               'Synthetic pixels and OSD records; no Graph74, CPU or board execution.'))
    print(text[-1800:], flush=True)


def synthesize(kind, attempt):
    folder = OUT / ('%s_synth_r%d' % (kind, attempt))
    folder.mkdir(exist_ok=False)
    source = folder / 'source'
    shutil.copytree(OUT / 'source', source)
    top = 'async_module_top'
    if kind == 'soc':
        parent = REPAIR / 'soc_parallel_agu_r3'
        script = (parent / 'synth.tcl').read_text('utf-8-sig')
        script = re.sub(r'create_project \{[^}]+\}',
                        'create_project {' + (folder / 'async_soc.pds').as_posix() + '}', script, count=1)
        for path in source.iterdir():
            if path.name in ['vision_async_banks.sv', 'gmii_fcs_pair_gate.sv']:
                continue
            script = replace(script, (FROZEN / path.name).as_posix(), path.as_posix())
        script = replace(script, 'add_design {' + (FROZEN / 'vision_video_lease.sv').as_posix() + '}',
                         'add_design {' + (source / 'vision_async_banks.sv').as_posix() + '}')
        if (source / 'gmii_fcs_pair_gate.sv').exists():
            script = replace(script, 'add_design {' + (source / 'vision_async_banks.sv').as_posix() + '}',
                'add_design {' + (source / 'gmii_fcs_pair_gate.sv').as_posix() + '} -library work\n' +
                'add_design {' + (source / 'vision_async_banks.sv').as_posix() + '}')
        manifest = json.loads((parent / 'MANIFEST.json').read_text('utf-8-sig'))
        for item in manifest['rom_inputs']:
            dest = folder / item['relative_path']
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(item['path'], dest)
        top = 'd750_b044_lcd_touch_integration'
    else:
        async_mode = kind == 'async'
        wrapper = (HERE / 'module_top.sv').read_text('utf-8')
        wrapper = replace(wrapper, 'parameter integer ASYNC_VIDEO=1',
                          'parameter integer ASYNC_VIDEO=%d' % async_mode)
        (folder / 'module_top.sv').write_text(wrapper, 'utf-8')
        # Legacy elaboration uses the unchanged OSD; unused async ports are removed.
        osd = (source if async_mode else FROZEN) / 'vision_detection_osd.sv'
        if not async_mode:
            wrapper = wrapper.replace('.ASYNC_VIDEO(ASYNC_VIDEO)', '.BOXES(8)')
            wrapper = wrapper.replace('.video_sequence_valid,.video_sequence,.time_gray,', '')
            (folder / 'module_top.sv').write_text(wrapper, 'utf-8')
        files = [source / 'vision_async_banks.sv', FROZEN / 'vision_video_lease.sv',
                 osd, folder / 'module_top.sv']
        script = 'create_project {%s} -project_type rtl -force -syn_tool ads -in_process\n' % (folder / 'module.pds').as_posix()
        script += 'set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676\nset_option max_threads 8\n'
        script += ''.join('add_design {%s} -library work\n' % p.as_posix() for p in files)
        script += 'set_option -options {top_module async_module_top top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1}} [get_filesets design_1]\n'
        script += 'launch_tasks [get_tasks syn_1] -to_action synthesize\nwait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 5\nsave_project\nexit\n'
    path = folder / 'synth.tcl'
    path.write_text(script, 'utf-8')
    inputs = [Path(p) for p in re.findall(r'add_design \{([^}]+)\}', script)]
    save(folder / 'INPUTS.json', {p.as_posix(): sha(p) for p in inputs})
    step(folder, 'pds', [PDS, '-file', path], 1500 if kind == 'soc' else 360)
    log = folder / 'prj_tasks/syn_1/synthesize/run.log'
    report = log.read_text('utf-8-sig', errors='replace')
    resources = {}
    for label in ['LUTs', 'Registers', 'DRMs', 'APMs']:
        match = re.search(r'Total\s+' + label + r'\s*[:=]?\s*([\d,.]+)', report)
        if not match:
            raise RuntimeError('Missing synthesis resource: ' + label)
        resources[label] = float(match.group(1).replace(',', ''))
    if 'Cannot open specified data file' in report:
        raise RuntimeError('Synthesis missing initialization input')
    netlist = folder / ('prj_tasks/syn_1/synthesize/' + top + '_syn.vm')
    save(folder / 'RESULT.json', dict(status='PASS_SYNTHESIS_ONLY', resources=resources,
         netlist_sha256=sha(netlist), scope=kind, sta='NOT_RUN', board='NOT_RUN'))
    print(json.dumps(resources), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare', 'firmware', 'host', 'host-test', 'health-test', 'control', 'ddr', 'load', 'osd',
                                         'legacy-synth', 'async-synth', 'soc-synth'])
    parser.add_argument('--engine', choices=['verilator', 'modelsim'], default='verilator')
    parser.add_argument('--attempt', type=int, default=1)
    args = parser.parse_args()
    if args.action == 'host-test':
        host_test(args.attempt)
    elif args.action == 'health-test':
        health_test(args.attempt)
    elif args.action.endswith('-synth'):
        synthesize(args.action.split('-')[0], args.attempt)
    elif args.action in ['control', 'ddr', 'load', 'osd']:
        simulate(args.action, args.engine, args.attempt)
    else:
        globals()[args.action]()
