"""Preserve the bounded N34513 experiment and exact mapped-result identities."""
import difflib
import gzip
import hashlib
from pathlib import Path
import shutil

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_capture_fanout import FROZEN, ROOT, SOURCE


def main():
    dst = REPO / 'evidence/C10_CAPTURE_FANOUT_20261029'
    dst.mkdir(exist_ok=True)
    archives = []

    def copy(path, relative):
        target = dst / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if path.suffix in ('.log', '.snr') and path.stat().st_size > 500000:
            target = target.with_suffix(target.suffix + '.gz')
            if not target.exists():
                with path.open('rb') as source, target.open('xb') as raw:
                    with gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0) as stream:
                        shutil.copyfileobj(source, stream)
            digest = hashlib.sha256()
            with gzip.open(target, 'rb') as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b''):
                    digest.update(block)
            if digest.hexdigest() != sha(path):
                raise RuntimeError('compressed evidence mismatch')
        else:
            if target.exists() and sha(target) != sha(path):
                raise RuntimeError('refusing to overwrite evidence: ' + str(target))
            if not target.exists():
                shutil.copy2(path, target)
        archives.append({'source': str(path), 'source_sha256': sha(path), 'source_bytes': path.stat().st_size,
                         'archive': str(target.relative_to(REPO)), 'archive_sha256': sha(target),
                         'archive_bytes': target.stat().st_size})

    copy(ROOT / 'CANDIDATE.json', Path('CANDIDATE.json'))
    copy(ROOT / 'positive/CANDIDATE.json', Path('positive/CANDIDATE.json'))
    baseline = (FROZEN / SOURCE).read_text(encoding='utf-8')
    for label, source in [('inverse', ROOT / SOURCE), ('positive', ROOT / 'positive' / SOURCE)]:
        patch = ''.join(difflib.unified_diff(baseline.splitlines(True), source.read_text(encoding='utf-8').splitlines(True),
                                            fromfile='formal/' + SOURCE, tofile=label + '/' + SOURCE))
        target = dst / (label + '.patch')
        if target.exists() and target.read_text(encoding='utf-8') != patch:
            raise RuntimeError('candidate patch changed')
        target.write_text(patch, encoding='utf-8')
    stages = {}
    for name in ('baseline_synth', 'candidate_synth', 'positive_synth', 'control_test', 'control_test_r2',
                 'soc_synth_initialized'):
        run = ROOT / name
        if not run.exists():
            continue
        if (run / 'RESULT.json').exists():
            result = read(run / 'RESULT.json')
            if result['status'].startswith('RUNNING'):
                continue
            stages[name] = result
        else:
            stages[name] = {'status': 'RUNNER_ABORT_BEFORE_RESULT_NOT_RTL_FAIL',
                            'reason': 'ModelSim -c native preference FileWatch stderr interrupted PowerShell; isolated -batch modelsimini runner used in r2'}
        for file in ('RESULT.json', 'run.tcl', 'compute.fdc', 'modelsim.ini', 'compile.log', 'run.log', 'pds.log'):
            if (run / file).exists():
                copy(run / file, Path(name) / file)
        for report in (run / 'prj_tasks/syn_1/synthesize').glob('*.snr'):
            copy(report, Path(name) / report.name)
    baseline_result = read(ROOT / 'baseline_synth/RESULT.json')
    inverse = read(ROOT / 'candidate_synth/RESULT.json')
    positive = read(ROOT / 'positive_synth/RESULT.json')
    accepted = (positive['shadow_ce']['max_load'] == 128 and positive['resources']['drm'] == 0
                and positive['resources']['apm'] == baseline_result['resources']['apm']
                and positive['resources']['lut'] <= baseline_result['resources']['lut'] * 1.02)
    write(dst / 'SUMMARY.json', {
        'scope': 'TARGETED_N34513_MODULE_MAPPING_NOT_PLACEMENT_ROUTE_STA_BOARD',
        'baseline_preserved': 'boot_read_ports_r1/soc_synth_initialized_r1 DRM392.5',
        'baseline_source_sha256': sha(FROZEN / SOURCE), 'results': stages,
        'inverse_attribute': 'REJECTED_NO_CE_FANOUT_IMPROVEMENT',
        'positive_alias': 'PASS_MODULE_GATE_SOC_RESULT_PENDING' if accepted else 'REJECTED_MODULE_GATE',
        'module_delta': {key: positive['resources'][key] - baseline_result['resources'][key]
                         for key in positive['resources']},
        'shadow_ce_max_load': [baseline_result['shadow_ce']['max_load'], inverse['shadow_ce']['max_load'],
                               positive['shadow_ce']['max_load']],
        'source_semantics': 'Double-inversion alias; source restore proof and 59049-case four-state control regression; old Full74 reused for unchanged computation, not rerun',
        'archives': archives,
        'preserved_local_databases': str(ROOT),
        'placement_route_sta_bitstream_board': 'PENDING',
    })
    print('Archived ' + str(len(archives)) + ' immutable evidence files')


if __name__ == '__main__':
    main()
