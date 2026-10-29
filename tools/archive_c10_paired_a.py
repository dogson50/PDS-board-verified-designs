"""Capture paired-A results, immutable input identities and real mapped RAM instances."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

REPO = Path(__file__).resolve().parents[1]


def identity(path):
    return {'path': str(path), 'bytes': path.stat().st_size,
            'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--candidate', type=Path, required=True)
    args = ap.parse_args()
    root = args.candidate.resolve()
    dst = REPO / 'evidence/C10_PAIRED_A_20261029'
    if root.parent.name != 'paired_a_frontend_r1':
        raise RuntimeError('unexpected isolated candidate')
    copied = []

    def copy(path, relative):
        target = dst / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists() and target.read_bytes() != path.read_bytes():
            raise RuntimeError('existing evidence differs: ' + str(target))
        if not target.exists():
            shutil.copy2(path, target)
        copied.append(dict(identity(path), archive=str(target.relative_to(REPO))))

    for path in root.glob('*.sv'):
        copy(path, path.name)
    copy(root / 'CANDIDATE.json', 'CANDIDATE.json')
    if (root / 'DECISION.json').exists():
        copy(root / 'DECISION.json', 'DECISION.json')
    for name in ('p125_graph74_frontend.sv', 'modelsim/RESULT.json', 'modelsim/run.log'):
        path = root.parent / name
        if path.exists():
            copy(path, Path('first_revision_failure') / name)
    results = {}
    for stage in ('modelsim', 'verilator', 'module_synth', 'full74', 'soc_synth'):
        run = root / stage
        if not (run / 'RESULT.json').exists():
            continue
        result = json.loads((run / 'RESULT.json').read_text(encoding='utf-8-sig'))
        if 'status' not in result:
            continue
        results[stage] = result
        for name in ('RESULT.json', 'run.log', 'compile.log', 'sources.f', 'run.tcl', 'frontend.fdc'):
            if (run / name).exists():
                copy(run / name, Path(stage) / name)
        if stage == 'full74' and (run / 'sources.f').exists():
            sources = []
            for line in (run / 'sources.f').read_text().splitlines():
                if line.startswith('/mnt/'):
                    path = Path(line[5].upper() + ':' + line[6:])
                    sources.append(identity(path))
            results[stage]['resolved_rtl_inputs'] = sources
        synth = run / 'prj_tasks/syn_1/synthesize'
        if synth.exists():
            for path in synth.glob('*_syn.vm'):
                content = path.read_bytes().decode(errors='replace')
                primitives = re.findall(r'\b(GTP_DRM(?:36|18)K_E1)\s*/\*\s*(.*?)\s*\*/', content)
                counts = Counter(kind for kind, _ in primitives)
                drm = counts['GTP_DRM36K_E1'] + counts['GTP_DRM18K_E1'] / 2
                if drm != result['resources']['drm']:
                    raise RuntimeError('mapped primitive total disagrees with resource report')
                results[stage]['mapped_ram'] = {
                    'netlist': identity(path), 'counts': dict(counts), 'drm': drm,
                    'instances': [{'primitive': kind, 'instance': name} for kind, name in primitives]}
            for path in synth.glob('*_syn.adf'):
                results[stage].setdefault('local_physical_inputs', []).append(identity(path))
            for name in ('apm_drm_hrm_lutram_utilization.log',):
                if (synth / name).exists():
                    copy(synth / name, Path(stage) / name)
            if stage == 'module_synth':
                copy(run / 'pds.log', Path(stage) / 'pds.log')
                for path in synth.glob('*.snr'):
                    copy(path, Path(stage) / path.name)
    report = {'qualification': 'ISOLATED_CANDIDATE_NOT_PLACEMENT_ROUTE_STA_BITSTREAM_BOARD',
              'git_head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
              'candidate': str(root), 'results': results, 'archived': copied,
              'preserved': ['r17 functional baseline', 'frozen V1', 'CPU175', 'main', 'upstream C10'],
              'full74_clocks': 'Inherited r13 CPU/UI170,NPU100; functional comparison, not CPU125/NPU50 qualification'}
    dst.mkdir(parents=True, exist_ok=True)
    (dst / 'SUMMARY.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({'stages': list(results), 'files': len(copied), 'summary': str(dst / 'SUMMARY.json')}, indent=2))


if __name__ == '__main__':
    main()
