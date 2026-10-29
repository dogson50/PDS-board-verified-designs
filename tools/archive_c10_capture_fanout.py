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
            if file == 'run.log' and (run / 'pds.log').exists():
                continue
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
    physical = ROOT / 'placement_r1'
    comparison_path = dst / 'PLACEMENT_COMPARISON.json'
    comparison = read(comparison_path) if comparison_path.exists() else None
    physical_rejected = comparison is not None and not comparison['physical_gate_passed']
    if (physical / 'RESULT.json').exists():
        placement = read(physical / 'RESULT.json')
        if not placement.get('active_stage'):
            stages['placement_r1'] = placement
            for name in ('RESULT.json', 'dev_map.tcl', 'dev_map.log', 'place.tcl', 'place.log',
                         'synthesis_project_before_placement.pds'):
                if (physical / name).exists():
                    copy(physical / name, Path('placement_r1') / name)
            pnr = ROOT / 'soc_synth_initialized/prj_tasks/pnr_1'
            for path in list((pnr / 'device_map').glob('*.dmr')) + list((pnr / 'place_route').glob('*.plr')) + list((pnr / 'place_route').glob('*.cgs')):
                copy(path, Path('placement_r1') / path.name)
            for path in (pnr / 'place_route/run_place.log', pnr / 'device_map/run.log',
                         pnr / 'device_map/d750_b044_lcd_touch_integration.pcf'):
                copy(path, Path('placement_r1') / path.parent.name / path.name)
    write(dst / 'SUMMARY.json', {
        'scope': 'TARGETED_N34513_MODULE_SOC_SYNTHESIS_AND_SEPARATE_PLACEMENT_NOT_ROUTE_STA_BOARD',
        'baseline_preserved': 'boot_read_ports_r1/soc_synth_initialized_r1 DRM392.5',
        'baseline_source_sha256': sha(FROZEN / SOURCE), 'results': stages,
        'inverse_attribute': 'REJECTED_NO_CE_FANOUT_IMPROVEMENT',
        'positive_alias': 'PASS_MODULE_AND_SOC_MAPPING_PHYSICAL_GATE_NOT_MET_NO_ROUTE'
                          if accepted and physical_rejected else
                          'PASS_MODULE_AND_SOC_SYNTHESIS_PHYSICAL_QUALIFICATION_SEPARATE'
                          if accepted and 'soc_synth_initialized' in stages
                          else 'PASS_MODULE_GATE_SOC_RESULT_PENDING' if accepted else 'REJECTED_MODULE_GATE',
        'module_delta': {key: positive['resources'][key] - baseline_result['resources'][key]
                         for key in positive['resources']},
        'shadow_ce_max_load': [baseline_result['shadow_ce']['max_load'], inverse['shadow_ce']['max_load'],
                               positive['shadow_ce']['max_load']],
        'source_semantics': 'Double-inversion alias; source restore proof and 59049-case four-state control regression; old Full74 reused for unchanged computation, not rerun',
        'archives': archives,
        'placement_comparison': {'evidence': str(comparison_path.relative_to(REPO)),
                                 'sha256': sha(comparison_path),
                                 'physical_gate_passed': comparison['physical_gate_passed'],
                                 'decision': comparison['decision'],
                                 'worst_congestion_reduction_percent': comparison['worst_congestion_reduction_percent']}
                                if comparison else None,
        'boot_lane_audit': {'evidence': 'evidence/C10_CAPTURE_FANOUT_20261029/BOOT_INIT_LANE_AUDIT_R2.json',
                            'sha256': sha(dst / 'BOOT_INIT_LANE_AUDIT_R2.json'),
                            'status': read(dst / 'BOOT_INIT_LANE_AUDIT_R2.json')['write_lane_address_audit']['status']}
                           if (dst / 'BOOT_INIT_LANE_AUDIT_R2.json').exists() else None,
        'preserved_local_databases': str(ROOT),
        'placement_route_sta_bitstream_board': 'PLACEMENT_COMPLETE_PHYSICAL_GATE_NOT_MET_ROUTE_NOT_STARTED_STA_BITSTREAM_BOARD_PENDING'
                                               if physical_rejected else 'PENDING',
    })
    print('Archived ' + str(len(archives)) + ' immutable evidence files')


if __name__ == '__main__':
    main()
