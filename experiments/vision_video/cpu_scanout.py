"""One bounded CPU/Graph74 run with actual concurrent R0 DDR HDMI scanout."""
import argparse
import difflib
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as c
import cpu
import release_candidate as rc
from implementation import no_other_heavy

BASE = c.OUT.parent / 'vision_video_r1'
OLD = BASE / 'cpu_joint_r2'
OUT = BASE / 'cpu_hdmi_r1'
OBJ = '/tmp/c10-video-cpu-hdmi-r1-obj'
EVIDENCE = c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_JOINT.json'
ATTEMPT = 1


def owner_gate(top, host):
    top = cpu.replace(top, ' input wire pix_clk,', ' output wire npu_ui_drained_o,\n input wire pix_clk,')
    top = cpu.replace(top, ' assign hdmi_r0_owner_o=',
        ' assign npu_ui_drained_o=endpoint.native_idle;\n assign hdmi_r0_owner_o=')
    for old in ['aw==br&&!bpending&&!wactive&&!ractive&&!rvalid',
                'aw==br&&!bpending&&!wactive&&!(ractive&&!rcpu)']:
        host = cpu.replace(host, 'check(' + old + ',',
            'check(aw==br&&!bpending&&!wactive&&d.npu_ui_drained_o&&!(ractive&&!rcpu&&!rscanout),')
    return top, host


def rearm_gate(top, host):
    for engine in ['MODELSIM', 'VERILATOR']:
        evidence = c.read(c.REPO / ('evidence/C10_VIDEO_DDR_20261031/REARM_IDLE_' + engine + '_r3.json'))
        if evidence['status'] != 'PASS_PRE_RESET_DRAIN_AND_WAIT_START_RESET_STATE':
            raise RuntimeError('reset-qualified idle contract not proven')
    top = cpu.replace(top, ' output wire npu_ui_drained_o,',
        ' output wire npu_ui_drained_o,npu_reset_ack_o,npu_reset_eligible_o,npu_wait_start_safe_o,\n'
        ' output wire[31:0]npu_generation_o,')
    def reset_empty(prefix):
        return '(' + '&&'.join((('!' + prefix + '.' + v[1:]) if v.startswith('!') else prefix + '.' + v)
            for v in ['count_q==0', '!read_pending_q', '!fifo_valid', 'fifo_empty', 'u_fifo.wr_bin==0', 'u_fifo.rd_bin==0']) + ')'
    # CDC rd_empty_o is also reset-qualified; inspect its raw state here.
    queues = [reset_empty(p) for p in ['endpoint.shared_reads.command_cdc', 'endpoint.writer.packets',
              'endpoint.writer.acknowledgments'] +
              ['endpoint.shared_reads.clients[' + str(i) + '].response_cdc' for i in range(6)]]
    top = cpu.replace(top, ' assign npu_ui_drained_o=endpoint.native_idle;',
        ' assign npu_ui_drained_o=endpoint.native_idle;\n'
        ' assign npu_reset_ack_o=endpoint.lifecycle.reset_ack;\n'
        ' assign npu_reset_eligible_o=endpoint.lifecycle.req_sync&&!endpoint.lifecycle.reset_ack&&endpoint.native_idle;\n'
        ' assign npu_generation_o=endpoint.frame_generation;\n'
        ' assign npu_wait_start_safe_o=!endpoint.started&&!endpoint.run_n&&!endpoint.run_ui&&\n'
        '  endpoint.lifecycle_n&&endpoint.lifecycle_ui&&!endpoint.rearm_busy&&\n'
        '  !endpoint.nr_req_o&&!endpoint.nw_req_o&&!endpoint.nw_pending_b_i&&\n'
        '  !(|endpoint.shared_reads.client_active)&&!(|endpoint.shared_reads.cmd_pending)&&\n'
        '  !endpoint.shared_reads.native_active&&!endpoint.shared_reads.native_pending&&\n'
        '  !(|endpoint.shared_reads.context_active)&&!(|endpoint.shared_reads.available)&&!(|endpoint.shared_reads.used)&&\n'
        '  endpoint.writer.empty&&!endpoint.writer.ack_put&&!endpoint.ack_valid&&!(|endpoint.tr_valid)&&\n  '
        + '&&\n  '.join(queues) + ';')
    host = cpu.replace(host, ' void ui_sample(){\n',
        ' unsigned reset_drains=0,reset_acks=0;bool previous_reset_ack=false;\n'
        ' void ui_sample(){\n'
        '  if(d.npu_reset_eligible_o){\n'
        '   check(aw==br&&!bpending&&!wactive&&!bvalid&&!(ractive&&!rcpu&&!rscanout),"reset ACK before actual native DDR drain");\n'
        '   ++reset_drains;\n'
        '  }\n')
    host = cpu.replace(host, 'd.npu_ui_drained_o&&!(ractive&&!rcpu&&!rscanout),"rearm marker before native DMA drain"',
        'd.npu_wait_start_safe_o&&d.npu_generation_o==frames&&reset_drains==frames&&reset_acks==frames&&'
        '!(ractive&&!rcpu&&!rscanout),"rearm marker before proven drain/reset/wait-start"')
    host = cpu.replace(host, 'd.eval();time+=2;',
        'd.eval();if(up&&d.rst_n){\n'
        '   if(d.npu_reset_ack_o&&!previous_reset_ack){++reset_acks;check(reset_acks==reset_drains,"reset ACK lacks pre-reset drain");}\n'
        '   previous_reset_ack=d.npu_reset_ack_o;\n'
        '  }time+=2;')
    return top, host


def prepare():
    rc.check_locked()
    prior = c.read(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json')
    if prior['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_OSD':
        raise RuntimeError('prior CPU calculation boundary not qualified')
    for path, digest in prior['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('previous CPU source changed')
    OUT.mkdir(exist_ok=False)
    source = OUT / 'source'
    source.mkdir()
    top = original = rc.rtl_text(OLD / 'source/vision_native_sim.sv')
    top = cpu.replace(top, ' input wire osd_frame_boundary_i,osd_de_i,',
        ' input wire pix_clk,\n'
        ' output wire hdmi_raw_de_o,output wire[23:0]hdmi_raw_rgb_o,output wire[10:0]hdmi_x_o,hdmi_y_o,\n'
        ' output reg[31:0]hdmi_source_id_o,output reg hdmi_source_valid_o,hdmi_underrun_o,output wire hdmi_r0_owner_o,\n'
        ' input wire osd_frame_boundary_i,osd_de_i,')
    marker = ' vision_detection_osd osd('
    at = top.index(marker)
    top = top[:at] + ''' wire scan_request,scan_ready,scan_valid,scan_first,scan_last,scan_sequence_valid;
 wire[31:0]scan_data,scan_sequence;wire scan_hs,scan_vs;
 hdmi_readout scanout(.pix_clk,.rst_n,.s_tready(scan_ready),.s_tvalid(scan_valid),.s_tdata(scan_data),
  .s_tuser(scan_first),.s_tlast(scan_last),.r0_en(scan_request),.hs_out(scan_hs),.vs_out(scan_vs),
  .de_out(hdmi_raw_de_o),.r_out(hdmi_raw_rgb_o[23:16]),.g_out(hdmi_raw_rgb_o[15:8]),.b_out(hdmi_raw_rgb_o[7:0]),
  .x_out(hdmi_x_o),.y_out(hdmi_y_o));
 assign hdmi_r0_owner_o=u_ddr.ddr_read_mode==u_ddr.ddr2lcd_mode;
 always@(posedge pix_clk)begin
  if(!rst_n)begin hdmi_source_id_o<=0;hdmi_source_valid_o<=0;hdmi_underrun_o<=0;end
  else begin hdmi_source_id_o<=scan_sequence;hdmi_source_valid_o<=scan_sequence_valid;hdmi_underrun_o<=scan_ready&&!scan_valid;end
 end
''' + top[at:]
    top = cpu.replace(top, '.pclk(clk),.prst_n(rst_n),\n  .cfg_wr(osd_cfg_wr_o)',
                      '.pclk(pix_clk),.prst_n(rst_n),\n  .cfg_wr(osd_cfg_wr_o)')
    top = cpu.replace(top, '.frame_boundary(osd_frame_boundary_i),.pixel_x(osd_pixel_x_i),.pixel_y(osd_pixel_y_i),',
                      '.frame_boundary(scan_request),.pixel_x(hdmi_x_o),.pixel_y(hdmi_y_o),')
    top = cpu.replace(top, ".de_i(osd_de_i),.rgb_i(osd_rgb_i),.hs_i(1'b0),.vs_i(1'b0),",
                      '.de_i(hdmi_raw_de_o),.rgb_i(hdmi_raw_rgb_o),.hs_i(scan_hs),.vs_i(scan_vs),')
    top = cpu.replace(top, '.ENABLE_VSYNC(0)', '.ENABLE_VSYNC(1)')
    top = cpu.replace(top, '.ENABLE_R0(0)', '.ENABLE_R0(1),.R0_FRAME_DESCRIPTOR_ENABLE(1),.R0_DATAWIDTH(32),'
        '.R0_XSIZE(1280),.R0_XSTRIDE(1280),.R0_YSIZE(720),.R0_XDIV(2),.R0_BUFSIZE(3),.R0_BASEADDR(0)')
    for port, value in [('I_R0_en', 'scan_request'), ('I_R0sync_en', "1'b1"), ('I_R0_rclk', 'pix_clk'), ('I_R0_tready', 'scan_ready')]:
        top = cpu.replace(top, '.' + port + "(32'd0)", '.' + port + '(' + value + ')')
    for port, value in [('O_R0_tuser', 'scan_first'), ('O_R0_tvalid', 'scan_valid'), ('O_R0_tdata', 'scan_data'), ('O_R0_tlast', 'scan_last')]:
        top = cpu.replace(top, '.' + port + '()', '.' + port + '(' + value + ')')
    top = cpu.replace(top, '.O_R0_sync_cnt(),', '.O_R0_sync_cnt(),.O_R0_frame_sequence(scan_sequence),.O_R0_frame_sequence_valid(scan_sequence_valid),')
    target_top = source / 'vision_native_sim.sv'
    target_top.write_text(top, encoding='utf-8')
    (source / 'top.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True), top.splitlines(True))), encoding='utf-8')
    host = original = (OLD / 'source/cpu_compare.cpp').read_text(encoding='utf-8')
    host = cpu.replace(host, 'bool render_active=false,pixel_pending=false;', 'bool render_active=false,render_armed=false,pixel_pending=false;')
    host = cpu.replace(host, 'render_green=0;render_active=true;', 'render_green=0;render_armed=true;')
    start = host.index(' if(pixel_pending){', host.index('void video_sample()'))
    end = host.index('\n explicit Bench(', start)
    # Keep actual W0/admission/DDR checks; pixel checks move to the pixel clock.
    host = host[:start] + '}\n' + (HERE / 'cpu_scanout_support.inc').read_text() + '\n' + host[end:]
    start = host.index(' if(render_active){', host.index('void video_prepare()'))
    end = host.index('\n}\nvoid video_sample()', start)
    host = host[:start] + host[end:]
    host = cpu.replace(host, 'rvideo=is_video(d.araddr);if(rvideo)++video_ar;',
        'rvideo=is_video(d.araddr);rscanout=rvideo&&d.hdmi_r0_owner_o;if(rvideo){if(rscanout)++display_ar;else ++video_ar;}')
    host = cpu.replace(host, 'video_read_bytes+=32;', 'if(rscanout)display_read_bytes+=32;else video_read_bytes+=32;')
    host = cpu.replace(host, ' void step(){\n', ' void step(){\n  advance_pixel_before(time);\n')
    top, host = owner_gate(top, host)
    if ATTEMPT == 2:
        top, host = rearm_gate(top, host)
    target_top.write_text(top, encoding='utf-8')
    target_host = source / 'cpu_compare.cpp'
    target_host.write_text(host, encoding='utf-8')
    (source / 'host.patch').write_text(''.join(difflib.unified_diff(original.splitlines(True), host.splitlines(True))), encoding='utf-8')
    sources = [Path(p) for p in prior['source_sha256'] if p.endswith(('.v', '.sv')) and Path(p).name != 'vision_native_sim.sv']
    sources += [BASE / 'rc2/source/hdmi_readout.sv', target_top]
    (OUT / 'sources.f').write_text('\n'.join(cpu.wsl(p) for p in sources) + '\n')
    firmware = OLD / 'firmware/image/freertos_demo.app.bin'
    if c.sha(firmware) != prior['firmware_sha256']:
        raise RuntimeError('qualified real CPU firmware changed')
    c.write(OUT / 'PREPARED.json', {'status': 'PREPARED_NOT_PASS',
        'source_sha256': {str(p): c.sha(p) for p in sources + [target_host]},
        'firmware': str(firmware), 'firmware_sha256': c.sha(firmware),
        'prior_cpu_evidence_sha256': c.sha(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json'),
        'scope': 'SIM_ONLY static weights. Same real D750/FreeRTOS execution: actual W0/AXI DDR/native NPU Graph74/CPU post MMIO/OSD/R0 DDR/HDMI raster, concurrent display reads. No SD, actual CAM0 packet transport, physical HDMI or BOARD.',
        'clocks': 'CPU/UI125MHz,NPU50MHz,pixel74.25MHz nominal(13468ps period); application-entry simulation, not DDR PHY timing qualification.'})
    print('CPU_HDMI_JOINT_PREPARED_NOT_PASS')


def repair_prepared_owner_gate():
    m = c.read(OUT / 'PREPARED.json')
    if m['status'] != 'PREPARED_NOT_PASS' or (OUT / 'build.json').exists():
        raise RuntimeError('repair only the uncompiled preparation')
    for path, digest in m['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('uncompiled preparation changed: ' + path)
    archive = OUT / 'pre_owner_gate'
    archive.mkdir(exist_ok=False)
    top = OUT / 'source/vision_native_sim.sv'
    host = OUT / 'source/cpu_compare.cpp'
    for path in [OUT / 'PREPARED.json', top, host]:
        shutil.copy2(path, archive / path.name)
    text, code = owner_gate(top.read_text(encoding='utf-8'), host.read_text(encoding='utf-8'))
    top.write_text(text, encoding='utf-8')
    host.write_text(code, encoding='utf-8')
    m['source_sha256'] = {path: c.sha(path) for path in m['source_sha256']}
    m['prebuild_owner_gate_repair'] = {
        'reason': 'Continuous R0 may own a legal in-flight read at CPU completion; require actual endpoint.native_idle plus drained writes, and allow only CPU/R0 physical reads.',
        'archive_sha256': {str(p): c.sha(p) for p in archive.iterdir()}}
    c.write(OUT / 'PREPARED.json', m)
    print('UNCOMPILED_PREPARATION_OWNER_GATE_REPAIRED')


def run(stage):
    no_other_heavy()
    rc.check_locked()
    m = c.read(OUT / 'PREPARED.json')
    for path, digest in m['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('prepared input changed: ' + path)
    if c.sha(m['firmware']) != m['firmware_sha256'] or (OUT / (stage + '.json')).exists():
        raise RuntimeError('changed firmware or repeated stage')
    if stage == 'build':
        include = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source')
        command = ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--cc', '--exe', '--build', '--assert', '-DPRINTF_COND=0',
            '-Wno-fatal', '--unroll-count', '1024', '--unroll-stmts', '100000', '-j', '2', '--top-module', 'vision_native_sim',
            '--Mdir', OBJ, '-CFLAGS', '-std=c++17 -O2', '+incdir+' + cpu.wsl(include / 'cpu/core'),
            '+incdir+' + cpu.wsl(include / 'soc'), '-f', cpu.wsl(OUT / 'sources.f'), cpu.wsl(OUT / 'source/cpu_compare.cpp'), '-o', 'sim']
        folder, budget = OUT, 420
    else:
        if c.read(OUT / 'build.json')['exit_code']:
            raise RuntimeError('compile did not pass')
        folder = OUT / 'normal'
        folder.mkdir(exist_ok=False)
        for p in (c.BASE / 'native_r3').rglob('*.mem'):
            target = folder / p.relative_to(c.BASE / 'native_r3')
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, target)
        command = ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', 'timeout', '--signal=TERM', '--kill-after=5s',
            '2700s', OBJ + '/sim', cpu.wsl(c.BASE.parent / 'vision_graph_r1/graph_fixtures_v2'),
            '/mnt/a/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload', '0', cpu.wsl(Path(m['firmware']))]
        budget = 2720
    row = c.step(folder, stage, command, budget)
    if stage == 'execute':
        log = folder / 'execute.log'
        text = log.read_text(errors='replace')
        row.update(status='PASS_REAL_CPU_VIDEO_GRAPH74_ACTUAL_HDMI_R0_OSD' if not row['exit_code'] and 'VIDEO_CPU_HDMI_NPU_PASS' in text else 'FAIL_SEE_FIRST_CAUSE',
            scope=m['scope'], source_sha256=m['source_sha256'], firmware_sha256=m['firmware_sha256'], log=str(log),
            markers=[line for line in text.splitlines() if line.startswith(('VIDEO_', 'CLOSURE_DYNAMIC_CPU_RECORDS', 'NATIVE_FAIL'))])
        c.write(EVIDENCE, row)
    c.write(OUT / (stage + '.json'), row)
    print(row['status'], row['seconds'])
    if row['exit_code'] or row['status'].startswith('FAIL'):
        raise RuntimeError('preserve first cause; no blind retry')
    rc.check_locked()


def collect():
    row = c.read(EVIDENCE)
    if row['status'] != 'PASS_REAL_CPU_VIDEO_GRAPH74_ACTUAL_HDMI_R0_OSD':
        raise RuntimeError('actual joint execution did not pass')
    if c.sha(row['log']) != row['log_sha256']:
        raise RuntimeError('executed log changed')
    for path, digest in row['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('executed source changed')
    prior = c.read(c.REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_JOINT.json')
    for path, digest in prior['workload_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('frozen workload changed')
    final = [v for v in row['markers'] if v.startswith('VIDEO_CPU_HDMI_NPU_PASS ')]
    if len(final) != 1:
        raise RuntimeError('ambiguous completion')
    counters = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', final[0])}
    expected = {'frames': 3, 'ops': 222, 'conv': 189, 'video_AR': 10800,
                'video_AW': 21600, 'IRQ_EOI': 222}
    if any(counters[k] != value for k, value in expected.items()) or not 0 <= counters['AW'] - counters['B'] <= 1:
        raise RuntimeError('graph/IRQ/write response census mismatch')
    records, overlays = [], []
    for marker in row['markers']:
        if marker.startswith('CLOSURE_DYNAMIC_CPU_RECORDS '):
            words = [int(v, 16) for v in marker.split('words=')[1].split(',') if v]
            if len(words) != 4 + 6 * words[0]:
                raise RuntimeError('incomplete actual CPU post record')
            records.append({'count': words[0], 'candidates': words[1], 'checksum': words[2],
                            'nms_signature': words[3], 'detection_words': words[4:]})
        elif marker.startswith('VIDEO_CPU_HDMI_FRAME_PASS '):
            overlays.append({k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', marker)})
    if records != prior['cpu_actual_records']:
        raise RuntimeError('concurrent display traffic changed actual inference results')
    if len(overlays) != 3 or any(v['pixels'] != 921600 for v in overlays):
        raise RuntimeError('incomplete actual HDMI pixel coverage')
    if counters['R0_AR'] < 21600 or counters['R0_bytes'] < 3 * 3686400:
        raise RuntimeError('missing actual R0 DDR traffic')
    row.update(counters=counters, cpu_actual_records=records, actual_hdmi_pixel_checks=overlays,
        workload_sha256=prior['workload_sha256'],
        inference_result_identity='EXACT_SAME_CPU_RECORDS_AS_QUALIFIED_THREE_FRAME_TEST_WITHOUT_R0; not an independent RGB565 numeric oracle',
        drain_contract='Compute completion requires native_idle. Each UI reset ACK requires pre-reset native_idle and final DDR B; rearm marker requires matching generation, both drain observations and the enumerated wait-start reset state. R0/CPU reads may legally remain in flight; every AXI cycle retains ownership/stability assertions.',
        simulator_binary_sha256=subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', OBJ + '/sim'], stderr=subprocess.PIPE).decode().split()[0],
        verilator=subprocess.check_output(['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--version'], stderr=subprocess.PIPE).decode().strip(),
        source_and_workload_hashes_rechecked=True,
        prepared_manifest_sha256=c.sha(OUT / 'PREPARED.json'))
    c.write(EVIDENCE, row)
    rc.check_locked()
    print('COLLECTED_SAME_RUN_CPU_POST_REAL_R0_HDMI', [v['count'] for v in records])


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage', choices=['prepare', 'repair_prepared_owner_gate', 'build', 'execute', 'collect'])
    p.add_argument('--attempt', type=int, choices=[1, 2], default=1)
    args = p.parse_args()
    ATTEMPT = args.attempt
    if ATTEMPT == 2:
        OUT = BASE / 'cpu_hdmi_r2'
        OBJ = '/tmp/c10-video-cpu-hdmi-r2-obj'
        EVIDENCE = EVIDENCE.with_name('CPU_HDMI_JOINT_r2.json')
    if args.stage == 'prepare':
        prepare()
    elif args.stage == 'repair_prepared_owner_gate':
        repair_prepared_owner_gate()
    elif args.stage == 'collect':
        collect()
    else:
        run(args.stage)
