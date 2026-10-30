"""One bounded observation using the original failed Full74 library."""
from pathlib import Path
import shutil

import run_c10_k_replay as run
from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl


def main():
    root = run.EXP / 'k_replay_r1/full74_r2'
    manifest = read(root / 'PREPARED.json')
    if read(root / 'RESULT.json')['status'] != 'FAIL_FINAL_COVERAGE_NO_SOC_QUALIFICATION':
        raise RuntimeError('retained failure required')
    for group in ['rtl_sha256', 'payload_sha256']:
        for path, digest in manifest[group].items():
            if sha(Path(path)) != digest:raise RuntimeError('changed source ' + path)
    out = root / 'read_only_prefix'
    out.mkdir(exist_ok=False)
    evidence = REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030/r2/read_only_prefix'
    evidence.mkdir(exist_ok=False)
    obj = manifest['obj']
    deps = [obj + '/Vtb_graph74__ALL.a', *[obj + '/' + name + '.o' for name in
            ['verilated', 'verilated_dpi', 'verilated_timing', 'verilated_threads']]]
    source = REPO / 'tests/c10_k_replay_prefix_observe.cpp'
    link = ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '-O2', '-std=c++20', '-fcoroutines',
            '-I' + obj, '-I/usr/share/verilator/include', '-I/usr/share/verilator/include/vltstd',
            wsl(source), *deps, '-pthread', '-latomic', '-o', wsl(out / 'observe')]
    rows = [run.step(out, 'link', link, 60)]
    command = manifest['runtime_command'][:]
    command[command.index(wsl(root / 'observe'))] = wsl(out / 'observe')
    command[command.index('1200s')] = '180s'
    rows.append(run.step(out, 'observe', command, 195))
    text = (out / 'observe.log').read_text(errors='replace')
    if 'K_REPLAY_COVERAGE_OBSERVATION_ONLY' not in text:
        raise RuntimeError('missing bounded observation')
    result = {'status': 'OBSERVATION_ONLY_NOT_FULL74_PASS', 'steps': rows,
              'source_sha256': sha(source), 'source_manifest_sha256': sha(root / 'PREPARED.json'),
              'rtl_recompiled': False, 'model_driven': False, 'soc_qualified': False}
    write(out / 'RESULT.json', result)
    for name in ['RESULT.json', 'link.log', 'observe.log']:
        shutil.copy2(out / name, evidence / name)
    print(result['status'])


if __name__ == '__main__':main()
