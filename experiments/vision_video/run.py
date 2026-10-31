"""Isolated video DDR/ownership qualification. RC1 is read-only and hash checked."""
import argparse
import difflib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as closure
import release_candidate as rc
import cpu
from implementation import no_other_heavy

OUT = closure.OUT.parent / 'vision_video_r1'
EVIDENCE = closure.REPO / 'evidence/C10_VIDEO_DDR_20261031'
TOOL = Path('A:/modletech64_2020.4/win64')


def checked_step(folder, name, command, budget, env=None):
    row = closure.step(folder, name, command, budget, env=env)
    log = (folder / (name + '.log')).read_text(errors='replace')
    if '** Fatal:' in log or '%Error:' in log:
        row.update(status='FAIL_SIMULATOR_FATAL', qualification_exit_code=1)
        closure.write(folder / (name + '.json'), row)
        raise RuntimeError(f'{name} simulator fatal, see {folder / (name + ".log")}')
    if row['exit_code']:
        raise RuntimeError(f'{name} failed, see {folder / (name + ".log")}')
    return row


def prepare():
    rc.check_locked()
    if (OUT / 'PREPARED.json').exists():
        raise RuntimeError('never overwrite prepared evidence')
    OUT.mkdir(parents=True, exist_ok=True)
    source = OUT / 'source'
    source.mkdir(exist_ok=True)
    patches = []
    sources = []
    for name in ['p125_unified_tagged_read_engine.sv', 'axi_cdc_channel.sv', 'async_fifo_gray.sv']:
        origin = rc.OUT / 'source' / name
        if not origin.exists():
            raise RuntimeError('missing RC source: ' + name)
        text = rc.rtl_text(origin)
        old = text
        if name == 'p125_unified_tagged_read_engine.sv':
            text = cpu.replace(text, ' parameter N=6,parameter [N-1:0] ARRIVAL=6\'b001100,',
                ' parameter N=6,parameter [N-1:0] ARRIVAL=6\'b001100,\n parameter CAMERA_VIDEO=0,')
            text = cpu.replace(text, "wire[31:0]math_addr=finishing?prepared_addr:32'h10000000+command_addr;",
                "wire camera_local=CAMERA_VIDEO!=0&&cmd_id==1;\n "
                "wire[31:0]math_addr=finishing?prepared_addr:(camera_local?32'd0:32'h10000000)+command_addr;")
            text = cpu.replace(text, ' wire command_bad=command_bytes==0',
                " // Only camera client1 may address completed W0 banks; no general alias.\n"
                " wire video_range_ok=(command_addr<32'h00384000&&command_end<=33'h000384000)||\n"
                "  (command_addr>=32'h01000000&&command_end<=33'h001384000)||\n"
                "  (command_addr>=32'h02000000&&command_end<=33'h002384000);\n"
                " wire video_bad=camera_local&&(!video_range_ok||command_bytes!=5120||cmd_blocks!=1||!cmd_wide||cmd_quad);\n"
                ' wire command_bad=video_bad||command_bytes==0')
        path = source / name
        path.write_text(text, encoding='utf-8')
        patches += list(difflib.unified_diff(old.splitlines(True), text.splitlines(True),
            fromfile='rc1/' + name, tofile='video/' + name))
        sources.append(path)
    (source / 'rtl.patch').write_text(''.join(patches), encoding='utf-8')
    for name in ['vision_video32_reader.sv', 'tb_video32.sv']:
        shutil.copy2(HERE / name, source / name)
        sources.append(source / name)
    model = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload/connected_model.hex')
    # Input only: the same frozen RGB image is quantized to the actual CAM0
    # RGB565 wire format. No model output or intermediate tensor is loaded.
    raw = bytearray(2764800)
    seen = bytearray(len(raw))
    for line in model.read_text().splitlines():
        fields = line.split()
        if len(fields) != 2:
            continue
        addr = int(fields[0], 16) - 0x02800000
        if 0 <= addr < len(raw):
            value = bytes.fromhex(fields[1])[::-1]
            raw[addr:addr + len(value)] = value
            seen[addr:addr + len(value)] = b'\1' * len(value)
    if not all(seen):
        raise RuntimeError('Camera source coverage incomplete')
    data = OUT / 'data'
    data.mkdir()
    golden_hashes = {}
    for frame in range(2):
        video, pairs = [], []
        expanded = bytearray(len(raw))
        for pixel in range(1280 * 720):
            r, g, b = raw[3 * pixel:3 * pixel + 3] if frame == 0 else ((pixel * 13 + 17) & 255, (pixel // 1280 * 7 + 41) & 255, (pixel * 3 + 91) & 255)
            packed = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)
            r5, g6, b5 = packed >> 11, (packed >> 5) & 63, packed & 31
            r, g, b = (r5 << 3) | (r5 >> 2), (g6 << 2) | (g6 >> 4), (b5 << 3) | (b5 >> 2)
            expanded[pixel * 3:pixel * 3 + 3] = bytes([r, g, b])
            video.append(f'{(r << 16) | (g << 8) | b:08x}\n')
        for y in range(0, 720, 2):
            for x in range(0, 1280, 2):
                offset = (y * 1280 + x) * 3
                pairs.append(expanded[offset:offset + 6][::-1].hex() + '\n')
        for name, content in [(f'video{frame}.hex', video), (f'pairs{frame}.hex', pairs)]:
            target = data / name
            target.write_text(''.join(content), encoding='ascii')
            golden_hashes[str(target)] = closure.sha(target)
    row = {'status': 'PREPARED_NOT_TESTED', 'source_commit': subprocess.check_output(
        ['git', 'rev-parse', 'HEAD'], cwd=closure.REPO, text=True).strip(),
        'rc1_locked': True, 'source_sha256': {str(p): closure.sha(p) for p in sources},
        'frozen_camera_model': {'path': str(model), 'sha256': closure.sha(model)},
        'golden_sha256': golden_hashes,
        'scope': 'RTL_DDR_MODEL Camera pixels from frozen image RGB565 expansion; not old RGB888 numerical Full74 Golden, live Camera or BOARD',
        'disk_start_free_bytes': {d: shutil.disk_usage(d + ':/').free for d in ['A', 'C', 'D']}}
    closure.write(OUT / 'PREPARED.json', row)
    print('PREPARED', OUT)


def directed(engine):
    no_other_heavy()
    rc.check_locked()
    row = closure.read(OUT / 'PREPARED.json')
    sources = list(row['source_sha256'])
    for path, digest in row['source_sha256'].items():
        if closure.sha(path) != digest:
            raise RuntimeError('prepared source changed')
    # Preserve the first complete compile/run evidence, including its source.
    revision = 2
    original_bench = OUT / 'source/tb_video32.sv'
    bench = OUT / ('tb_video32_r%d.sv' % revision)
    if not bench.exists():
        shutil.copy2(HERE / 'tb_video32.sv', bench)
    if closure.sha(bench) != closure.sha(HERE / 'tb_video32.sv'):
        raise RuntimeError('revision already frozen')
    sources = [str(bench) if Path(p).name == original_bench.name else p for p in sources]
    row['source_sha256'] = {p: closure.sha(p) for p in sources}
    folder = OUT / (engine + '_r%d' % revision)
    folder.mkdir(exist_ok=False)
    if engine == 'modelsim':
        temp = folder / 'temp'
        temp.mkdir()
        env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        script = folder / 'run.do'
        script.write_text('onerror {quit -code 1 -force}\nonbreak {quit -code 1 -force}\n'
            'run -all\nif {![file exists qualification.done]} {quit -code 2 -force}\nquit -code 0 -force\n', encoding='ascii')
        steps = [checked_step(folder, 'library', [TOOL / 'vlib.exe', 'work'], 30),
            checked_step(folder, 'compile', [TOOL / 'vlog.exe', '-sv', *sources], 90),
            checked_step(folder, 'run', [TOOL / 'vsim.exe', '-c', '-t', '1ps', 'work.tb_video32',
                '+DATA=' + (OUT / 'data').as_posix(), '-do', script], 180, env=env)]
    else:
        obj = '/tmp/c10-video32-r1-obj'
        steps = [checked_step(folder, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator',
            '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2', '--top-module', 'tb_video32',
            '--Mdir', obj, *[cpu.wsl(Path(p)) for p in sources]], 180),
            checked_step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--', obj + '/Vtb_video32',
                '+DATA=' + cpu.wsl(OUT / 'data')], 120)]
    log = (folder / 'run.log').read_text(errors='replace')
    if 'VIDEO32_SUITE_PASS' not in log or 'Fatal' in log or '%Error' in log:
        raise RuntimeError('missing clean full completion')
    result = dict(row, status='PASS_' + engine.upper() + '_RTL_DDR_MODEL_VIDEO_PIXELS', steps=steps,
        checks=['3 complete frames including2 distinct images', '230400 RGB pairs/frame',
            '1843200 source bytes/frame', '360 even-row descriptors/frame',
            'native burst grant/done delays; consumer backpressure;4KiB/no-overread',
            'bad keep/last/native error/missing response/illegal bank fail closed', 'midframe reset and complete restart'])
    closure.write(folder / 'RESULT.json', result)
    closure.write(EVIDENCE / (engine.upper() + '.json'), result)
    rc.check_locked()
    print(result['status'])


def lease(engine, attempt):
    no_other_heavy()
    rc.check_locked()
    folder = OUT / ('lease_' + engine + '_r' + str(attempt))
    folder.mkdir(exist_ok=False)
    origin = rc.OUT / 'source/pc_w0_admission.sv'
    text = rc.rtl_text(origin)
    old = text
    text = cpu.replace(text, 'parameter integer PREPARSER_FENCE=0',
        'parameter integer PREPARSER_FENCE=0, parameter integer ENABLE_PAUSE=0')
    text = cpu.replace(text, '    input wire packet0_pending,',
        '    input wire packet0_pending,\n    input wire pause_i, output wire quiet_o,')
    text = cpu.replace(text, '    assign can_start_frame = (slot_available',
        '    wire pause_gate=ENABLE_PAUSE!=0&&pause_i;\n'
        '    assign quiet_o=pause_gate&&slot_available&&!incomplete_frame&&!abort_pending;\n'
        '    assign can_start_frame = !pause_gate && (slot_available')
    text = cpu.replace(text, '                if ((slot_available || committed || aborted)',
        '                if (!pause_gate && (slot_available || committed || aborted)')
    text = cpu.replace(text, '            if (frame_start) begin',
        '            if(pause_gate&&!incomplete_frame)frame_enable<=0;\n            if (frame_start) begin')
    admission = folder / origin.name
    admission.write_text(text, encoding='utf-8')
    (folder / 'admission.patch').write_text(''.join(difflib.unified_diff(
        old.splitlines(True), text.splitlines(True), fromfile='rc1/'+origin.name, tofile='video/'+origin.name)))
    sources = [admission]
    for name in ['vision_video_lease.sv', 'tb_video_lease.sv']:
        shutil.copy2(HERE / name, folder / name)
        sources.append(folder / name)
    if engine == 'modelsim':
        temp = folder / 'temp'
        temp.mkdir()
        env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        script = folder / 'run.do'
        script.write_text('onerror {quit -code 1 -force}\nonbreak {quit -code 1 -force}\n'
            'run -all\nif {![file exists qualification.done]} {quit -code 2 -force}\nquit -code 0 -force\n')
        steps = [checked_step(folder, 'library', [TOOL / 'vlib.exe', 'work'], 30),
            checked_step(folder, 'compile', [TOOL / 'vlog.exe', '-sv', *sources], 60),
            checked_step(folder, 'run', [TOOL / 'vsim.exe', '-c', '-t', '1ps', 'work.tb_video_lease', '-do', script], 60, env)]
    else:
        obj = '/tmp/c10-video-lease-r1-obj'
        steps = [checked_step(folder, 'compile', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', 'verilator',
            '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2', '--top-module', 'tb_video_lease',
            '--Mdir', obj, *[cpu.wsl(p) for p in sources]], 120),
            checked_step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', obj + '/Vtb_video_lease'], 30)]
    log = (folder / 'run.log').read_text(errors='replace')
    if 'VIDEO_LEASE_SUITE_PASS' not in log:
        raise RuntimeError('lease completion missing')
    row = {'status': 'PASS_' + engine.upper() + '_THREE_CLOCK_FRAME_LEASE_COMPONENT', 'steps': steps,
        'source_sha256': {str(p): closure.sha(p) for p in sources},
        'scope': 'Real pc_w0_admission with new pause input; W0 completion/abort events explicitly driven, not yet actual video writer or SoC/BOARD'}
    closure.write(folder / 'RESULT.json', row)
    closure.write(EVIDENCE / ('LEASE_' + engine.upper() + '.json'), row)
    print(row['status'])


def osd(engine, attempt):
    no_other_heavy()
    rc.check_locked()
    folder = OUT / ('osd_' + engine + '_r' + str(attempt))
    folder.mkdir(exist_ok=False)
    sources = []
    for name in ['vision_detection_osd.sv', 'tb_detection_osd.sv']:
        shutil.copy2(HERE / name, folder / name)
        sources.append(folder / name)
    if engine == 'modelsim':
        temp = folder / 'temp'
        temp.mkdir()
        env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        script = folder / 'run.do'
        script.write_text('onerror {quit -code 1 -force}\nonbreak {quit -code 1 -force}\n'
            'run -all\nif {![file exists qualification.done]} {quit -code 2 -force}\nquit -code 0 -force\n')
        steps = [checked_step(folder, 'library', [TOOL / 'vlib.exe', 'work'], 30),
            checked_step(folder, 'compile', [TOOL / 'vlog.exe', '-sv', *sources], 60),
            checked_step(folder, 'run', [TOOL / 'vsim.exe', '-c', '-t', '1ps', 'work.tb_detection_osd', '-do', script], 60, env)]
    else:
        obj = '/tmp/c10-video-osd-r1-obj'
        steps = [checked_step(folder, 'compile', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', 'verilator',
            '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2', '--top-module', 'tb_detection_osd',
            '--Mdir', obj, *[cpu.wsl(p) for p in sources]], 120),
            checked_step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', obj + '/Vtb_detection_osd'], 30)]
    log = (folder / 'run.log').read_text(errors='replace')
    if 'OSD_SUITE_PASS' not in log:
        raise RuntimeError('OSD completion missing')
    row = {'status': 'PASS_' + engine.upper() + '_OSD_RENDERING_AND_ATOMIC_COMMIT_COMPONENT',
        'steps': steps, 'source_sha256': {str(p): closure.sha(p) for p in sources},
        'scope': 'Input records driven by testbench, no NPU inference or CPU execution in this component test',
        'display_limit': 8, 'npu_output_limit_unchanged': 64,
        'coordinates': 'model640 -> x*2; clip((y-140)*2,0,720); half-open boxes;2pixel border',
        'policy': 'Latest complete inference at next display boundary; frame ID retained, display-age increments per refresh; not same-frame tracking claim'}
    closure.write(folder / 'RESULT.json', row)
    closure.write(EVIDENCE / ('OSD_' + engine.upper() + '.json'), row)
    print(row['status'])


def run_component(folder, sources, top, engine, budget=60, plusargs=None):
    plusargs = plusargs or []
    if engine == 'modelsim':
        temp = folder / 'temp'
        temp.mkdir()
        env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        script = folder / 'run.do'
        script.write_text('onerror {quit -code 1 -force}\nonbreak {if {[file exists qualification.done]} {quit -code 0 -force} else {quit -code 1 -force}}\n'
            'run -all\nif {![file exists qualification.done]} {quit -code 2 -force}\nquit -code 0 -force\n')
        return [checked_step(folder, 'library', [TOOL / 'vlib.exe', 'work'], 30),
            checked_step(folder, 'compile', [TOOL / 'vlog.exe', '-sv', *sources], 90),
            checked_step(folder, 'run', [TOOL / 'vsim.exe', '-c', '-onfinish', 'stop', '-t', '1ps', 'work.' + top, *plusargs, '-do', script], budget, env)]
    obj = '/tmp/c10-' + folder.name + '-obj'
    return [checked_step(folder, 'compile', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', 'verilator',
        '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2', '--top-module', top,
        '--Mdir', obj, *[cpu.wsl(p) for p in sources]], 180),
        checked_step(folder, 'run', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', obj + '/V' + top, *plusargs], budget)]


def readout(engine, attempt):
    no_other_heavy()
    rc.check_locked()
    folder = OUT / ('readout_' + engine + '_r' + str(attempt))
    folder.mkdir(exist_ok=False)
    sources = []
    for origin in [OUT / 'rc2/source/hdmi_readout.sv', HERE / 'vision_detection_osd.sv', HERE / 'tb_readout_osd.sv']:
        target = folder / origin.name
        shutil.copy2(origin, target)
        sources.append(target)
    steps = run_component(folder, sources, 'tb_readout_osd', engine, 90)
    if 'READOUT_OSD_PASS frames=2 pixels=1843200' not in (folder / 'run.log').read_text(errors='replace'):
        raise RuntimeError('no complete readout-to-OSD qualification')
    row = {'status': 'PASS_' + engine.upper() + '_ACTUAL_READOUT_OSD_PIXEL_SYNC_ALIGNMENT',
        'steps': steps, 'source_sha256': {str(p): closure.sha(p) for p in sources},
        'scope': 'Actual modified production hdmi_readout -> actual OSD for two complete720p rasters. Input stream and MMIO records are test stimuli; no R0 DDR DMA, CPU or NPU in this boundary test.'}
    closure.write(folder / 'RESULT.json', row)
    closure.write(EVIDENCE / ('READOUT_' + engine.upper() + '.json'), row)
    print(row['status'])


def pipeline(engine, attempt):
    no_other_heavy()
    rc.check_locked()
    folder = OUT / ('pipeline_' + engine + '_r' + str(attempt))
    if (folder / 'compile.json').exists():
        raise RuntimeError('preserve prior pipeline build/run')
    folder.mkdir(exist_ok=True)
    qualified = closure.read(EVIDENCE / 'W0_VERILATOR.json')
    sources = []
    for p, digest in qualified['source_sha256'].items():
        p = Path(p)
        if closure.sha(p) != digest:
            raise RuntimeError('actual W0-qualified source changed')
        if p.name == 'tb_w0_commit.sv':
            continue
        text = rc.rtl_text(p)
        if p.name == 'video_dma_fixture.sv':
            text = cpu.replace(text, '.W0_YSIZE(4)', '.W0_YSIZE(720)')
            text = text.replace('20480', '3686400').replace('61439', '11059199')
        target = folder / p.name
        target.write_text(text, encoding='utf-8')
        sources.append(target)
    files = [OUT / 'rc2/source/pc_w0_admission.sv',
        OUT / 'source/p125_unified_tagged_read_engine.sv']
    files += [rc.OUT / 'source' / name for name in ['axi_cdc_channel.sv', 'async_fifo_gray.sv', 'p125_frozen_ingress.sv']]
    files += [HERE / name for name in ['vision_video32_reader.sv', 'vision_video_lease.sv', 'tb_video_pipeline.sv']]
    for p in files:
        target = folder / p.name
        shutil.copy2(p, target)
        sources.append(target)
    plusargs = ['+DATA=' + ((OUT / 'data').as_posix() if engine == 'modelsim' else cpu.wsl(OUT / 'data'))]
    steps = run_component(folder, sources, 'tb_video_pipeline', engine, budget=300, plusargs=plusargs)
    log = (folder / 'run.log').read_text(errors='replace')
    if 'VIDEO_PIPELINE_SUITE_PASS' not in log:
        raise RuntimeError('video pipeline completion missing')
    row = {'status': 'PASS_' + engine.upper() + '_ACTUAL_VIDEO_W0_DDR_LEASE_PREPROCESS_TWO_FRAMES',
        'steps': steps, 'source_sha256': {str(p): closure.sha(p) for p in sources},
        'scope': 'Actual W0/DMA4DDR/uiFDMA/AXI DDR model, admission+lease, tagged DMA reader, frozen letterbox/quantization/TILE4. Two distinct full RGB565-expanded frames; not Graph74 compute, CPU, OSD, live packet capture or BOARD.',
        'full_source_pixels_per_frame': 921600, 'preprocess_pixels_per_frame': 409600,
        'actual_source_read_bytes_per_frame': 1843200,
        'axi_aw_b_ar_per_frame': [7200,7200,3600],
        'input_sha256': closure.read(OUT / 'PREPARED.json')['golden_sha256']}
    closure.write(folder / 'RESULT.json', row)
    closure.write(EVIDENCE / ('PIPELINE_' + engine.upper() + '.json'), row)
    rc.check_locked()
    print(row['status'])


def w0(engine, attempt):
    no_other_heavy()
    rc.check_locked()
    folder = OUT / ('w0_' + engine + '_r' + str(attempt))
    folder.mkdir(exist_ok=False)
    fixture = closure.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/tests/shared_dma_fixture.sv'
    text = fixture.read_text()
    text = cpu.replace(text, 'module shared_dma_fixture', 'module video_dma_fixture')
    text = cpu.replace(text, ' input wire clk,rst_n,input wire inject_read_error,inject_write_error,',
        ' input wire clk,rst_n,pclk,input wire w0valid,w0first,w0last,input wire[31:0]w0data,input wire[7:0]w0bank,\n'
        ' output wire w0done,w0error,w0overflow,\n input wire inject_read_error,inject_write_error,')
    text = cpu.replace(text, 'reg [7:0] mem[0:1048575];',
        "reg [7:0] mem[0:61439];\n function automatic integer physical_index(input integer a);\n"
        " begin if((a>>24)>2||(a&24'hffffff)>=20480)$fatal(1,\"video physical address\");\n"
        " physical_index=(a>>24)*20480+(a&24'hffffff);end endfunction")
    text = cpu.replace(text, '.ENABLE_W0(0),', '.ENABLE_W0(1),.W0_PACKET_MODE(1),.W0_XSIZE(1280),.W0_XSTRIDE(1280),.W0_YSIZE(4),')
    for port, old, new in [('I_W0_en', "32'd0", "1'b1"), ('I_W0_wclk', "32'd0", 'pclk'),
        ('I_W0_tuser', "32'd0", 'w0first'), ('I_W0_tvalid', "32'd0", 'w0valid'),
        ('I_W0_tdata', "32'd0", 'w0data'), ('I_W0_tlast', "32'd0", 'w0last'), ('I_W0_buf', "32'd0", 'w0bank')]:
        text = cpu.replace(text, f'.{port}({old})', f'.{port}({new})')
    text = cpu.replace(text, ' .O_W0_sync_cnt(),',
        ' .O_W0_sync_cnt(),.O_diag_w0_done(w0done),.O_diag_w0_error(w0error),.O_diag_w0_full(w0overflow),\n'
        " .I_W0_abort_toggle(1'b0),.O_W0_abort_done_toggle(),")
    text = cpu.replace(text, "waddr<=awaddr&20'hfffff;", 'waddr<=awaddr;')
    text = cpu.replace(text, "raddr<=araddr&20'hfffff;", 'raddr<=araddr;')
    text = text.replace("mem[(waddr+k)&20'hfffff]", 'mem[physical_index(waddr+k)]')
    text = text.replace("mem[(raddr+k)&20'hfffff]", 'mem[physical_index(raddr+k)]')
    text = cpu.replace(text, 'wbad<=(awaddr[29:28]==1)?inject_write_error:cpu_error;',
        'wbad<=inject_write_error&&(aw_count%8==2);')
    target = folder / 'video_dma_fixture.sv'
    target.write_text(text, encoding='utf-8')
    sources = [target]
    for name in ['DMA4DDR_ctrl_v1.v', 'WFIFO_VIDEO.v', 'uiFDMA.v', 'WFIFOdma_v1.v', 'RFIFOdma_v1.v',
        'RFIFO_VIDEO.v', 'sfifo.v', 'dma_stream_packer.v', 'uisetvbuf.v']:
        source = OUT / 'transport_source' / name
        if not source.exists():
            source = rc.OUT / 'source' / name
        shutil.copy2(source, folder / name)
        sources.append(folder / name)
    shutil.copy2(HERE / 'tb_w0_commit.sv', folder / 'tb_w0_commit.sv')
    sources.append(folder / 'tb_w0_commit.sv')
    steps = run_component(folder, sources, 'tb_w0_commit', engine)
    log = (folder / 'run.log').read_text(errors='replace')
    if 'W0_COMMIT_SUITE_PASS' not in log:
        raise RuntimeError('W0 completion missing')
    row = {'status': 'PASS_' + engine.upper() + '_ACTUAL_W0_DMA_AXI_DDR_COMMIT_AND_BRESP',
        'steps': steps, 'source_sha256': {str(p): closure.sha(p) for p in sources},
        'scope': '1280x4 bounded video window, real WFIFO_VIDEO/sfifo/DMA4DDR/uiFDMA,3 physical banks, delayed B, byte/CRC checks and midframe BRESP failure. Not full720-row Camera/NPU or BOARD',
        'bytes_per_frame': 20480, 'frames': 3, 'fdma_descriptors_per_frame': 8, 'aw_b_per_frame': [40,40],
        'negative': 'only third burst in middle frame returns SLVERR; whole-frame error must survive following successful bursts'}
    closure.write(folder / 'RESULT.json', row)
    closure.write(EVIDENCE / ('W0_' + engine.upper() + '.json'), row)
    print(row['status'])


def module_synth():
    no_other_heavy()
    rc.check_locked()
    qualified = {}
    for name in ['MODELSIM', 'VERILATOR', 'LEASE_MODELSIM', 'LEASE_VERILATOR', 'OSD_MODELSIM', 'OSD_VERILATOR', 'W0_MODELSIM', 'W0_VERILATOR']:
        result = closure.read(EVIDENCE / (name + '.json'))
        if not result['status'].startswith('PASS_'):
            raise RuntimeError('missing component gate: ' + name)
        for p, digest in result['source_sha256'].items():
            if closure.sha(p) != digest:
                raise RuntimeError('qualified source mutated: ' + p)
        qualified[name] = closure.sha(EVIDENCE / (name + '.json'))
    folder = OUT / 'frontend_synthesis'
    folder.mkdir(exist_ok=False)
    sources = []
    for name in ['vision_video32_reader.sv', 'vision_video_lease.sv', 'vision_detection_osd.sv', 'vision_video_frontend.sv']:
        for result_name in ['VERILATOR', 'LEASE_VERILATOR', 'OSD_VERILATOR']:
            result = closure.read(EVIDENCE / (result_name + '.json'))
            matches = [d for p, d in result['source_sha256'].items() if Path(p).name == name]
            if matches and closure.sha(HERE / name) != matches[0]:
                raise RuntimeError('current RTL differs from qualified source: ' + name)
        shutil.copy2(HERE / name, folder / name)
        sources.append(folder / name)
    fdc = folder / 'clocks.fdc'
    fdc.write_text('create_clock -name npu50 -period 20 [get_ports nclk]\n'
        'create_clock -name ui200 -period 5 [get_ports uclk]\n'
        'create_clock -name parser125 -period 8 [get_ports pclk]\n'
        'create_clock -name pixel74 -period 13.468 [get_ports pixclk]\n')
    script = folder / 'synth.tcl'
    script.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module vision_video_frontend top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 5} message]} {
 puts "VIDEO_MODULE_BUDGET_STOP $message"
 catch {stop_flow -all}
 save_project
 exit 2
}
save_project
exit
''' % ((folder / 'frontend.pds').as_posix(), '\n'.join('add_design {' + p.as_posix() + '} -library work' for p in sources), fdc.as_posix()))
    step = checked_step(folder, 'pds', [closure.PDS, '-file', script], 360)
    log = (folder / 'pds.log').read_text(errors='replace')
    resources = {}
    for key, pattern in [('lut', r'Total LUTs:\s+([\d.]+)'), ('lutram', r'LUTs as dram:\s+([\d.]+)'),
                         ('ff', r'Total Registers:\s+([\d.]+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                         ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, log)
        if values:
            resources[key] = float(values[-1])
    if len(resources) != 5 or 'Process "Synthesize" done.' not in log:
        raise RuntimeError('incomplete PDS mapping')
    vm = folder / 'prj_tasks/syn_1/synthesize/vision_video_frontend_syn.vm'
    reports = list(folder.rglob('*.snr'))
    row = {'status': 'PASS_MODULE_SYNTHESIS_NOT_SOC_OR_PHYSICAL', 'resources': resources, 'step': step,
        'source_sha256': {str(p): closure.sha(p) for p in sources + [script, fdc]},
        'netlist': {'path': str(vm), 'sha256': closure.sha(vm)},
        'reports': {str(p): closure.sha(p) for p in reports}, 'qualification_sha256': qualified,
        'scope': 'New reader+three-domain lease+8box double-buffer OSD only; excluded existing shared engine and production W0. No arithmetic subtraction claiming RC2 resources.',
        'sta': 'Synthesis clock estimates only, cross-domain bundle/control constraints require RC2 mapped endpoints and routed checks'}
    closure.write(folder / 'RESULT.json', row)
    closure.write(EVIDENCE / 'MODULE_SYNTHESIS.json', row)
    rc.check_locked()
    print(row['status'], resources)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'modelsim', 'verilator', 'lease-modelsim', 'lease-verilator', 'osd-modelsim', 'osd-verilator', 'w0-modelsim', 'w0-verilator', 'pipeline-modelsim', 'pipeline-verilator', 'readout-modelsim', 'readout-verilator', 'synth'])
    parser.add_argument('--attempt', type=int, default=1)
    args = parser.parse_args()
    if args.action == 'prepare':
        prepare()
    elif args.action == 'synth':
        module_synth()
    elif args.action.startswith('lease-'):
        lease(args.action.split('-')[1], args.attempt)
    elif args.action.startswith('osd-'):
        osd(args.action.split('-')[1], args.attempt)
    elif args.action.startswith('w0-'):
        w0(args.action.split('-')[1], args.attempt)
    elif args.action.startswith('pipeline-'):
        pipeline(args.action.split('-')[1], args.attempt)
    elif args.action.startswith('readout-'):
        readout(args.action.split('-')[1], args.attempt)
    else:
        directed(args.action)
