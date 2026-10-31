"""Prove endpoint run/reset idle qualification on the exact RC2 data engines."""
import argparse
import os
from pathlib import Path
import shutil
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as c
import cpu
import release_candidate as rc
sys.path.insert(0, str(HERE))
import rc2


def main(engine, attempt):
    rc2.no_other_heavy()
    rc.check_locked()
    base = c.OUT.parent / 'vision_video_r1'
    folder = base / ('rearm_idle_' + engine + '_r' + str(attempt))
    folder.mkdir(exist_ok=False)
    prior = c.read(c.REPO / 'evidence/C10_VISION_NATIVE_20261030/BRIDGE_VERILATOR_r1.json')
    snapshot = base / 'rc2/source'
    sources = []
    for path, digest in prior['source_sha256'].items():
        origin = Path(path)
        if c.sha(origin) != digest:
            raise RuntimeError('qualified dependency changed')
        if origin.name in ['vision_write_bridge.sv', 'tb_write_bridge.sv']:
            continue
        sources.append(snapshot / origin.name if (snapshot / origin.name).exists() else origin)
    sources += [snapshot / 'p125_unified_tagged_read_engine.sv', snapshot / 'vision_frame_rearm.sv']
    bench = folder / 'tb_rearm_idle.sv'
    shutil.copy2(HERE / bench.name, bench)
    sources.append(bench)
    locked = {str(p): c.sha(p) for p in sources}
    env = None
    if engine == 'modelsim':
        tool = Path('A:/modletech64_2020.4/win64')
        temp = folder / 'temp'
        temp.mkdir()
        env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
        do = folder / 'run.do'
        do.write_text('onerror {quit -force -code 1}\nonbreak {quit -force -code 1}\nrun -all\n'
                      'if {![file exists qualification.done]} {quit -force -code 2}\nquit -force -code 0\n')
        commands = [('library', [tool / 'vlib.exe', 'work'], 30),
                    ('compile', [tool / 'vlog.exe', '-sv', *sources], 90),
                    ('execute', [tool / 'vsim.exe', '-c', '-t', '1ps', 'work.tb_rearm_idle', '-do', do], 60)]
    else:
        obj = '/tmp/c10-video-rearm-idle-r' + str(attempt) + '-obj'
        commands = [('compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--binary', '--timing', '--assert',
                      '-Wno-fatal', '-j', '2', '--top-module', 'tb_rearm_idle', '--Mdir', obj, '-o', 'sim',
                      *[cpu.wsl(p) for p in sources]], 180),
                    ('execute', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', 'timeout', '30s', obj + '/sim'], 40)]
    target = c.REPO / ('evidence/C10_VIDEO_DDR_20261031/REARM_IDLE_' + engine.upper() + '_r' + str(attempt) + '.json')
    row = {'status': 'RUNNING', 'source_sha256': locked, 'steps': [],
           'scope': 'Production RC2 reader/writer/lifecycle and real DMA4DDR/AXI DDR fixture, exact endpoint run gating; not CPU, Graph74 or BOARD.'}
    c.write(target, row)
    try:
        for name, command, budget in commands:
            step = c.step(folder, name, command, budget, env=env)
            row['steps'].append(step)
            if step['exit_code']:
                raise RuntimeError('first failure: ' + str(folder / (name + '.log')))
        log = (folder / 'execute.log').read_text(errors='replace')
        if 'REARM_IDLE_PASS' not in log or not (folder / 'qualification.done').exists() or 'Fatal:' in log or '%Error' in log:
            raise RuntimeError('no clean completion')
        if any(c.sha(p) != digest for p, digest in locked.items()):
            raise RuntimeError('source mutated')
        row.update(status='PASS_PRE_RESET_DRAIN_AND_WAIT_START_RESET_STATE',
                   markers=[line for line in log.splitlines() if 'REARM_IDLE_' in line])
    except Exception:
        row['status'] = 'FAIL_SEE_FIRST_CAUSE'
        raise
    finally:
        c.write(target, row)
    rc.check_locked()
    print(row['status'], row['markers'])


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('engine', choices=['modelsim', 'verilator'])
    p.add_argument('--attempt', type=int, default=2)
    a = p.parse_args()
    main(a.engine, a.attempt)
