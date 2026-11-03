"""Portable, source-verified R12 synthesis and normal physical implementation."""
import argparse
from datetime import datetime, timezone
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
TOP = 'colorbar2hdmi_ddr_test'


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def load(path):
    return json.loads(path.read_text(encoding='utf-8'))


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2) + '\n', encoding='ascii')


def verify():
    manifest = load(ROOT / 'PACKAGE_MANIFEST.json')
    for name, digest in manifest['files'].items():
        path = ROOT / name
        assert path.is_file() and sha(path) == digest, 'Package identity mismatch: ' + name
    original = load(ROOT / 'frozen/INPUT_MANIFEST.json')
    for name, digest in original['files'].items():
        assert sha(ROOT / 'frozen' / name) == digest, 'Frozen R12 mismatch: ' + name
    for name, row in manifest['compressed'].items():
        with gzip.open(ROOT / name, 'rb') as stream:
            assert hashlib.file_digest(stream, 'sha256').hexdigest() == row['uncompressed_sha256'], name
    return manifest


def prepare(build):
    manifest = verify()
    build = build.resolve()
    assert '{' not in str(build) and '}' not in str(build)
    assert build != ROOT and ROOT not in build.parents, 'Use a build directory outside the frozen package.'
    assert not build.exists(), 'Build directory already exists; choose a new directory.'
    shutil.copytree(ROOT / 'frozen', build)
    original = manifest['original_build']
    for template, target in [('frozen/run.tcl','run.tcl'), ('evidence/original_route.tcl','route.tcl')]:
        text = (ROOT / template).read_text(encoding='utf-8')
        assert original in text
        text = text.replace(original, build.as_posix())
        assert original not in text
        (build / target).write_text(text, encoding='utf-8')
    for path in re.findall(r'^add_(?:design|constraint)\s+\{([^}]+)\}', (build / 'run.tcl').read_text(), re.M):
        assert Path(path).is_file(), path
    inputs = load(build / 'INPUT_MANIFEST.json')['files']
    binding = dict(package_manifest_sha256=sha(ROOT / 'PACKAGE_MANIFEST.json'),
        build=str(build), inputs={name:sha(build / name) for name in inputs},
        route_tcl_sha256=sha(build / 'route.tcl'),
        allowed_relocations=['run.tcl project/source/include/constraint paths','route.tcl project path'],
        RTL_constraints_and_memory_bytes_unchanged=True)
    for name,digest in inputs.items():
        if name != 'run.tcl':
            assert binding['inputs'][name] == digest, name
    save(build / 'BUILD_BINDING.json', binding)
    print('Prepared:', build, '\nFrozen inputs verified:', len(inputs))


def verify_build(build):
    verify()
    binding = load(build / 'BUILD_BINDING.json')
    assert binding['package_manifest_sha256'] == sha(ROOT / 'PACKAGE_MANIFEST.json')
    assert Path(binding['build']).resolve() == build.resolve()
    for name,digest in binding['inputs'].items():
        assert sha(build / name) == digest, 'Build input changed: ' + name
    assert sha(build / 'route.tcl') == binding['route_tcl_sha256']


def timing(path):
    text = path.read_text(errors='replace')
    rows, section = [], None
    for line in text.splitlines():
        if line.startswith('Slow Corner'):
            break
        if 'Summary(' in line:
            section = line.strip().rstrip(':')
        match = re.match(r'^\s*(\S+)(?:\s+(\S+))?\s+(-?\d+\.\d+)\s*(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s*$',line)
        if section and match:
            a,b,wns,tns,failing,total = match.groups()
            rows.append(dict(section=section, clocks=[a,b] if b else [a], wns_ns=float(wns),
                tns_ns=float(tns), failing=int(failing), total=int(total)))
    return text,rows


def collect(build):
    verify_build(build)
    report = build / f'prj_tasks/pnr_1/report_timing/{TOP}.rtr'
    exception = report.with_name(TOP + '_exception.rtr')
    assert report.is_file() and exception.is_file(), 'Complete routed timing/exception reports are required.'
    text, rows = timing(report)
    expected = {f'{check} Summary({corner} Corner)' for corner in ['Slow','Fast']
        for check in ['Setup','Hold','Recovery','Removal','Skew','Minimum Pulse Width']}
    sections = set(re.findall(r'^([^\r\n]*Summary\((?:Slow|Fast) Corner\)):',text,re.M))
    negative = [r for r in rows if r['wns_ns'] < 0 or r['failing']]
    slacks = [float(v) for v in re.findall(r'Slack \([^)]*\)\s+(-?[\d.]+)', exception.read_text(errors='replace'))]
    log = (build / 'handoff_route.log').read_text(errors='replace')
    iterations = re.findall(r'Unrouted general nets at iteration (\d+).*?: (\d+)\(overused: (\d+)\)',log)
    zero = bool(iterations and int(iterations[-1][1])==int(iterations[-1][2])==0)
    errors = re.findall(r'^\s*(?:E:|ERROR\b)[^\r\n]*',log,re.M)
    process = load(build / 'handoff_route_PROCESS.json')
    passed = bool(process['exit_code']==0 and zero and not errors and sections==expected and rows
        and not negative and 'Design Summary : All Constraints Met.' in text and slacks and min(slacks)>=0)
    result = dict(timestamp=datetime.now(timezone.utc).isoformat(), timing_closed=passed,
        stage='post_route', zero_unrouted_and_overused=zero, last_routing_iteration=iterations[-1] if iterations else None,
        all_twelve_corner_sections_present=sections==expected, negative_summary_rows=negative,
        timing_rows=rows, exception_min_slack_ns=min(slacks,default=None), errors=errors,
        report_sha256=sha(report), exception_sha256=sha(exception),
        package_manifest_sha256=sha(ROOT / 'PACKAGE_MANIFEST.json'), board=False)
    save(build / 'HANDOFF_PHYSICAL_RESULT.json',result)
    print(json.dumps(dict(timing_closed=passed,negative_rows=negative,last_iteration=result['last_routing_iteration']),indent=2))
    assert passed, 'Physical timing/convergence has not passed; see HANDOFF_PHYSICAL_RESULT.json.'


def run(build, executable, stage):
    if not build.exists():
        prepare(build)
    verify_build(build)
    executable = str(Path(executable).resolve())
    assert Path(executable).is_file(), executable
    stages = ['synth','route'] if stage=='all' else [stage]
    for current in stages:
        verify_build(build)
        project = build / 'D750_LCD_TOUCH.pds'
        if current=='synth':
            assert not project.exists(), 'Existing project: use --stage route or a new build directory.'
        else:
            assert project.exists(), 'Run --stage synth first.'
            assert (build / f'prj_tasks/syn_1/synthesize/{TOP}_syn.adf').is_file()
        script = build / ('run.tcl' if current=='synth' else 'route.tcl')
        log = build / ('handoff_' + current + '.log')
        assert not log.exists(), 'Preserve existing logs; use a new build directory for a rerun.'
        print('Starting',current,'using',executable,flush=True)
        with log.open('w',encoding='utf-8') as stream:
            process = subprocess.run([executable,'-file',str(script)],cwd=build,
                stdout=stream,stderr=subprocess.STDOUT,
                creationflags=subprocess.CREATE_NO_WINDOW if sys.platform=='win32' else 0)
        save(build / ('handoff_' + current + '_PROCESS.json'),dict(exit_code=process.returncode,
            command=[executable,'-file',str(script)],log_sha256=sha(log)))
        assert process.returncode==0, 'PDS process failed; inspect ' + str(log)
    if 'route' in stages:
        collect(build)


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['verify','prepare','run','collect'])
    parser.add_argument('--build-root',type=Path)
    parser.add_argument('--pds-shell')
    parser.add_argument('--stage',choices=['synth','route','all'],default='all')
    args = parser.parse_args()
    if args.action=='verify':
        data=verify()
        print('PASS package/frozen/compressed identities:',len(data['files']),'files')
    else:
        assert args.build_root,'--build-root is required'
        build=args.build_root.resolve()
        if args.action=='prepare':prepare(build)
        elif args.action=='collect':collect(build)
        else:
            assert args.pds_shell,'--pds-shell is required'
            run(build,args.pds_shell,args.stage)
