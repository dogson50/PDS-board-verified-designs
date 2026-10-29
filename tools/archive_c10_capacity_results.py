"""Archive bounded, completed C10 capacity/SD results; never archive build caches."""
import argparse
from collections import Counter
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

REPO = Path(__file__).resolve().parents[1]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def text(path):
    data = path.read_bytes()
    # PDS PowerShell logs use UTF-16; WSL prefixes can contain mixed encoding.
    return data.decode('utf-16') if data.startswith(b'\xff\xfe') else data.decode(errors='replace')


def record(path):
    return {'path': str(path), 'bytes': path.stat().st_size, 'sha256': sha(path)}


def load(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--run-root', type=Path, required=True)
    ap.add_argument('--include-soc', action='store_true')
    args = ap.parse_args()
    root = args.run_root.resolve()
    if root.name != 'experiments' or root.parent.name != 'PDS-D750-p125-c10-integration-20261028':
        raise RuntimeError('unexpected experiment root')
    archived = []

    def copy(source, target):
        if not source.is_file():
            raise RuntimeError('required evidence missing: ' + str(source))
        target.parent.mkdir(parents=True, exist_ok=True)
        source_record = record(source)
        if source.stat().st_size > 4 * 1024 * 1024:
            compressed = target.with_name(target.name + '.gz')
            if not compressed.exists():
                with source.open('rb') as src, compressed.open('xb') as raw:
                    with gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0) as dest:
                        shutil.copyfileobj(src, dest)
            digest = hashlib.sha256()
            with gzip.open(compressed, 'rb') as src:
                for block in iter(lambda: src.read(1024 * 1024), b''):
                    digest.update(block)
            if digest.hexdigest() != source_record['sha256']:
                raise RuntimeError('compressed archive mismatch: ' + str(source))
            # Only remove our byte-identical untracked duplicate, never the original report.
            if target.exists():
                if target.is_symlink() or sha(target) != source_record['sha256']:
                    raise RuntimeError('unexpected existing archive copy')
                target.unlink()
            archived.append(dict(source_record, archive=str(compressed.relative_to(REPO)),
                                 encoding='gzip', archive_bytes=compressed.stat().st_size,
                                 archive_sha256=sha(compressed)))
            return
        if target.exists() and sha(target) != sha(source):
            raise RuntimeError('refusing to overwrite archived evidence: ' + str(target))
        if not target.exists():
            shutil.copy2(source, target)
        if sha(source) != sha(target):
            raise RuntimeError('archive hash mismatch')
        archived.append(dict(source_record, archive=str(target.relative_to(REPO))))

    sd = root / 'sd_controller_r5'
    dst = REPO / 'evidence/C10_SD_CONTROLLER_DDR_20261029'
    for name in ('RESULT.json', 'nominal.log', 'bresp.log', 'corrupt.log', 'compile.log',
                 'metrics.json', 'payload.bin', 'feature_512_bytes.memh', 'sd_payload_card_model.sv'):
        copy(sd / name, dst / name)
    for name in ('RESULT.json', 'run.log', 'SHA256SUMS'):
        copy(sd / 'loader_host' / name, dst / 'loader_host' / name)
    for name in ('C10_FIRMWARE_BUILD_RESULT.json', 'SHA256SUMS', 'freertos_demo.elf',
                 'freertos_demo.app.bin', 'freertos_demo.bin', 'freertos_demo.map'):
        copy(sd / 'firmware_uncached' / name, dst / 'firmware_uncached' / name)

    dst = REPO / 'evidence/C10_CAPACITY_PORTS_20261029'
    summaries = {}
    for candidate, full in (('single_stripe_r1', 'full74_romfixed'), ('single_mirror_r1', 'full74')):
        run = root / candidate
        copy(run / 'CANDIDATE.json', dst / candidate / 'CANDIDATE.json')
        for source in run.glob('*.sv'):
            copy(source, dst / candidate / source.name)
        stages = ['baseline_ms3' if candidate == 'single_stripe_r1' else 'baseline_ms',
                  'candidate_ms', 'baseline_vlt', 'candidate_vlt2' if candidate == 'single_stripe_r1' else 'candidate_vlt', full]
        for stage in stages:
            for name in ('RESULT.json', 'compile.log', 'run.log', 'sources.f'):
                p = run / stage / name
                if p.exists():
                    copy(p, dst / candidate / stage / name)
        summary = {'full74': load(run / full / 'RESULT.json'), 'modules': {}}
        for version in ('baseline', 'candidate'):
            stage = run / (version + '_synth')
            for name in ('RESULT.json', 'run.tcl', 'frontend.fdc', 'pds.log'):
                copy(stage / name, dst / candidate / (version + '_synth') / name)
            synth = stage / 'prj_tasks/syn_1/synthesize'
            for p in synth.glob('*.snr'):
                copy(p, dst / candidate / (version + '_synth') / p.name)
            copy(synth / 'apm_drm_hrm_lutram_utilization.log',
                 dst / candidate / (version + '_synth') / 'apm_drm_hrm_lutram_utilization.log')
            netlist = next(synth.glob('*_syn.vm'))
            instances = re.findall(r'\b(GTP_DRM(?:36|18)K_E1)\s*/\*\s*(.*?)\s*\*/', text(netlist))
            summary['modules'][version] = {
                'result': load(stage / 'RESULT.json'), 'netlist': record(netlist),
                'drm_primitives': dict(Counter(kind for kind, _ in instances)),
                'drm_instances': [{'primitive': kind, 'instance': name} for kind, name in instances],
                'retained_local_physical_inputs': [record(p) for p in synth.glob('*_syn.adf')],
            }
            resource_patterns = {'lut': r'Total LUTs:\s+(\d+)', 'lutram': r'LUTs as dram:\s+(\d+)',
                                 'ff': r'Total Registers:\s+(\d+)', 'drm': r'Total DRMs =\s+([\d.]+)',
                                 'apm': r'Total APMs =\s+([\d.]+)'}
            log = text(stage / 'pds.log')
            summary['modules'][version]['mapped_resources'] = {
                key: float(re.findall(pattern, log)[-1]) for key, pattern in resource_patterns.items()}
        if args.include_soc and candidate == 'single_mirror_r1':
            stage = run / 'soc_synth'
            for name in ('RESULT.json', 'run.tcl', 'pds.log'):
                copy(stage / name, dst / candidate / 'soc_synth' / name)
            synth = stage / 'prj_tasks/syn_1/synthesize'
            for p in synth.glob('*.snr'):
                copy(p, dst / candidate / 'soc_synth' / p.name)
            copy(synth / 'apm_drm_hrm_lutram_utilization.log',
                 dst / candidate / 'soc_synth' / 'apm_drm_hrm_lutram_utilization.log')
            summary['soc'] = load(stage / 'RESULT.json')
            summary['soc_netlists_local'] = [record(p) for p in synth.glob('*_syn.*')]
        summaries[candidate] = summary
    result = {'scope': 'SIM_ONLY_AND_SYNTHESIS_NO_PLACEMENT_ROUTE_STA_BITSTREAM_BOARD',
              'base_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
              'candidates': summaries, 'archived': archived,
              'reproduction': 'Use each archived RESULT command with a new output directory; candidate generators remain in experiments/c10_single_*'}
    (dst / 'RESULTS.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps({'copied_files': len(archived), 'archived_bytes': sum(r['bytes'] for r in archived),
                      'result': str(dst / 'RESULTS.json')}, indent=2))


if __name__ == '__main__':
    main()
