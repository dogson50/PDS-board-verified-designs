"""Isolated video DDR/ownership qualification. RC1 is read-only and hash checked."""
import argparse
import difflib
import json
import os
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


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'modelsim', 'verilator', 'lease-modelsim', 'lease-verilator'])
    parser.add_argument('--attempt', type=int, default=1)
    args = parser.parse_args()
    if args.action == 'prepare':
        prepare()
    elif args.action.startswith('lease-'):
        lease(args.action.split('-')[1], args.attempt)
    else:
        directed(args.action)
