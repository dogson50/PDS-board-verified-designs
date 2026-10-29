"""Archive Boot read-port qualification, mapped primitive counts and exact inputs."""
import argparse
from collections import Counter
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil

from archive_c10_paired_a import REPO, identity


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--candidate', type=Path, required=True)
    args = ap.parse_args()
    root = args.candidate.resolve()
    if root.name != 'boot_read_ports_r1':
        raise RuntimeError('unexpected experiment')
    dst = REPO / 'evidence/C10_BOOT_READ_PORTS_20261029'
    copied = []

    def copy(path, relative):
        info = identity(path)
        target = dst / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if path.stat().st_size > 4 * 1024 * 1024:
            target = target.with_name(target.name + '.gz')
            if not target.exists():
                with path.open('rb') as source, target.open('xb') as raw:
                    with gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0) as dest:
                        shutil.copyfileobj(source, dest)
            digest = hashlib.sha256()
            with gzip.open(target, 'rb') as source:
                for block in iter(lambda: source.read(1024 * 1024), b''):
                    digest.update(block)
            if digest.hexdigest() != info['sha256']:
                raise RuntimeError('gzip hash mismatch')
            info['encoding'] = 'gzip'
        else:
            if target.exists() and target.read_bytes() != path.read_bytes():
                raise RuntimeError('refusing to replace evidence: ' + str(target))
            if not target.exists():
                shutil.copy2(path, target)
        copied.append(dict(info, archive=str(target.relative_to(REPO)), stored=identity(target)))

    for name in ('CANDIDATE.json', 'DECISION.json', 'soc_boot_sram.v', 'soc_boot_sram_base.v', 'soc_address_map.vh'):
        if (root / name).exists():
            copy(root / name, name)
    tb = REPO / 'tests/tb_c10_boot_read_ports.sv'
    copy(tb, Path('testbench') / (identity(tb)['sha256'] + '.sv'))
    results = {}
    for stage in ('modelsim', 'verilator', 'modelsim_partial', 'verilator_partial',
                  'baseline_synth', 'candidate_synth', 'full74', 'soc_synth', 'soc_synth_initialized_r1'):
        run = root / stage
        if not (run / 'RESULT.json').exists():
            continue
        result = json.loads((run / 'RESULT.json').read_text(encoding='utf-8-sig'))
        if 'status' not in result or str(result['status']).startswith('RUNNING'):
            continue
        results[stage] = result
        for name in ('RESULT.json', 'compile.log', 'run.log', 'sources.f', 'run.tcl', 'frontend.fdc', 'pds.log'):
            if (run / name).exists():
                # PDS run.log duplicates pds.log; preserve one complete original.
                if stage.endswith('synth') and name == 'run.log':
                    continue
                copy(run / name, Path(stage) / name)
        synth = run / 'prj_tasks/syn_1/synthesize'
        if synth.exists():
            for path in synth.glob('*_syn.vm'):
                primitives = re.findall(r'\b(GTP_DRM(?:36|18)K_E1)\s*/\*\s*(.*?)\s*\*/',
                                        path.read_text(errors='replace'))
                counts = Counter(kind for kind, _ in primitives)
                drm = counts['GTP_DRM36K_E1'] + counts['GTP_DRM18K_E1'] / 2
                if drm != result['resources']['drm']:
                    raise RuntimeError('primitive/report disagreement')
                results[stage]['mapped_ram'] = {'netlist': identity(path), 'drm': drm, 'counts': dict(counts),
                    'instances': [{'primitive': kind, 'name': name} for kind, name in primitives]}
            for path in synth.glob('*_syn.adf'):
                results[stage].setdefault('local_adf', []).append(identity(path))
            for path in list(synth.glob('*.snr')) + list(synth.glob('apm_drm_hrm_lutram_utilization.log')):
                copy(path, Path(stage) / path.name)
    physical = root / 'placement_r1'
    if (physical / 'RESULT.json').exists():
        result = json.loads((physical / 'RESULT.json').read_text(encoding='utf-8'))
        if result.get('active_stage') is None:
            results['placement_r1'] = result
            for name in ('RESULT.json', 'dev_map.tcl', 'dev_map.log', 'place.tcl', 'place.log',
                         'synthesis_project_before_placement.pds'):
                if (physical / name).exists():
                    copy(physical / name, Path('placement_r1') / name)
            placed = root / 'soc_synth/prj_tasks/pnr_1/place_route'
            for path in list(placed.glob('*.plr')) + list(placed.glob('*.cgs')):
                copy(path, Path('placement_r1') / path.name)
    summary = {'scope': 'MODULE_AND_SIM_ONLY_AND_SYNTHESIS_SEPARATE_NOT_PLACEMENT_ROUTE_STA_BOARD',
               'candidate': str(root), 'results': results, 'archives': copied,
               'preserved': ['CPU Cache/capacity/AXI contract', 'r17', 'V1', 'CPU175', 'main', 'upstream C10'],
               'full74_clock_scope': 'CPU/UI170 NPU100 inherited functional model; physical synthesis CPU125 NPU50'}
    dst.mkdir(parents=True, exist_ok=True)
    (dst / 'SUMMARY.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps({'stages': list(results), 'files': len(copied), 'summary': str(dst / 'SUMMARY.json')}, indent=2))


if __name__ == '__main__':
    main()
