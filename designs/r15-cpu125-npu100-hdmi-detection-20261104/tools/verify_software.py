"""Run the packaged real-C service, UI, metrics and video-label regressions."""
import argparse
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--gcc', type=Path, required=True)
    parser.add_argument('--label', default='build_verify')
    args = parser.parse_args()
    assert args.label.startswith('build_') and args.label.replace('_', '').isalnum()
    software = ROOT / 'software/freertos'
    output = software / args.label
    output.mkdir(exist_ok=False)
    gcc = args.gcc.resolve()
    environment = os.environ.copy()
    environment['PATH'] = str(gcc.parent) + os.pathsep + environment.get('PATH', '')
    common = [str(gcc), '-std=c11', '-O2', '-g', '-Wall', '-Wextra', '-static',
              '-Wl,--disable-dynamicbase,--image-base,0x140000000']
    for include in (software / 'source/app', software / 'source/benchmark',
                    software / 'tests/host_stubs', ROOT / 'software/vendor/fatfs_cn/include'):
        common += ['-I', str(include)]
    results = {}

    def run(name, command):
        process = subprocess.run([str(p) for p in command], capture_output=True,
                                 env=environment, timeout=120)
        text = (process.stdout + process.stderr).decode(errors='replace')
        (output / (name + '.log')).write_text(text, encoding='utf-8')
        assert process.returncode == 0, (name, text)
        results[name] = text.strip()

    for name, file in (('labels', 'test_detection_labels.c'), ('service', 'test_npu_service.c'),
                       ('metrics', 'test_metrics.c'), ('ui', 'test_ui.c'),
                       ('benchmark', 'test_benchmark_service.c')):
        executable = output / (name + '.exe')
        run(name + '_compile', [*common, software / 'tests' / file, '-o', executable])
        arguments = [executable]
        if name == 'labels':
            arguments += [output / 'labels.ppm']
        if name == 'ui':
            arguments += [ROOT / 'sdcard/SYSTEM/FONTS/CHFONT.BIN', output]
        run(name, arguments)
    (output / 'RESULT.json').write_text(json.dumps(dict(passed=True, cases=results), indent=2) + '\n')
    print(json.dumps(dict(passed=True, cases={k: v for k, v in results.items()
                                             if not k.endswith('_compile')}), indent=2))


if __name__ == '__main__':
    main()
