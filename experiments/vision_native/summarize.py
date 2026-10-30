"""Read-only qualification audit and compact result index; no EDA reruns."""
import importlib.util
from pathlib import Path
import re

spec = importlib.util.spec_from_file_location('native', Path(__file__).with_name('run.py'))
n = importlib.util.module_from_spec(spec)
spec.loader.exec_module(n)
read, write, sha = n.read, n.write, n.sha


def main():
    fixture = read(n.graph.OUT / 'GRAPH_FIXTURES_v2.json')
    for p, digest in {**fixture['model_sha256'], **fixture['fixture_sha256']}.items():
        if sha(Path(p)) != digest:
            raise RuntimeError('frozen model/fixture changed: ' + p)
    bridge = [read(n.EVIDENCE / p) for p in ['BRIDGE_MODELSIM_r2.json', 'BRIDGE_VERILATOR_r1.json']]
    control = [read(n.EVIDENCE / ('CONTROL_%s_r3.json' % tool)) for tool in ['MODELSIM', 'VERILATOR']]
    if bridge[0]['markers'] != bridge[1]['markers'] or control[0]['markers'] != control[1]['markers']:
        raise RuntimeError('cross-tool markers differ')
    full = read(n.EVIDENCE / 'NATIVE_r3_fault0.json')
    for p, digest in full['inputs'].items():
        if sha(Path(p)) != digest:
            raise RuntimeError('qualified native input changed')
    log = Path(full['log'])
    if sha(log) != full['log_sha256']:
        raise RuntimeError('native log changed')
    text = log.read_text(errors='replace')
    passed = re.findall(r'^NATIVE_OP_PASS op=(\d+) ', text, re.M)
    if list(map(int, passed)) != list(range(74)) or len(re.findall(r'^NATIVE_DETECTION_PASS ', text, re.M)) != 4:
        raise RuntimeError('full sequential completion missing')
    metrics = dict((k, int(v)) for k, v in re.findall(r'(\w+)=(\d+)', re.search(r'^NATIVE_FULL74_PASS .+$', text, re.M).group(0)))
    if metrics['products'] != 4371456000 or metrics['AW'] != metrics['B'] or metrics['raw_words'] != 943600:
        raise RuntimeError('actual MAC/raw/Fence completion mismatch')
    for mode in [1, 2]:
        neg = read(n.EVIDENCE / ('NATIVE_r3_fault%d.json' % mode))
        if neg['status'] != 'PASS_FAIL_CLOSED' or sha(Path(neg['log'])) != neg['log_sha256']:
            raise RuntimeError('negative missing')
    module = read(n.EVIDENCE / 'ENDPOINT_SYNTHESIS.json')
    for key in ['vm', 'snr']:
        if sha(Path(module[key]['path'])) != module[key]['sha256']:
            raise RuntimeError('mapped endpoint artifact changed')
    result = {'decision': 'KEEP_NATIVE_M16_FOR_WHOLE_SOC_PHYSICAL_SCREEN',
        'scope': 'SIM_ONLY_RAW_CAMERA_STATIC_MODEL_AND_RTL_NATIVE_DMA_AXI_DDR_NOT_CPU_SD_OR_BOARD',
        'full74': metrics, 'full74_seconds': full['steps'][0]['seconds'],
        'input_qualification': 'raw Camera and static payload only; original RTL produced TILE4/resize; no intermediate preload',
        'model_and_fixtures_postrun_match_prior_frozen_manifest': fixture['model_sha256'],
        'fixture_manifest_sha256': sha(n.graph.OUT / 'GRAPH_FIXTURES_v2.json'),
        'bridge_cross_tool_exact': True, 'control_cross_tool_exact': True, 'RRESP_BRESP_fail_closed': True,
        'endpoint_pds': module['resources'], 'exclusive_model_seconds_at_50MHz_not_board': metrics['npu_cycles'] / 50000000.,
        'mac_utilization': metrics['products'] / (metrics['npu_cycles'] * 256.),
        'logical_graph_no_native_cycles': 31900342,
        'native_cycle_delta': metrics['npu_cycles'] - 31900342,
        'native_cycle_delta_percent': (metrics['npu_cycles'] / 31900342. - 1) * 100,
        'full_pipeline': {'new_cpu_execution': 'PENDING', 'SD_load_then_new_graph': 'PENDING', 'continuous_frames': 'PENDING',
            'camera_HDMI_board': 'PENDING', 'route_STA_bitstream': 'PENDING'},
        'frozen_physical_baseline': {'lut':102318,'ff':100719,'drm':392.5,'apm':569,'lutram':9521,
            'worst_congestion_percent':297.4,'over100':82,'over200':21,'wire_length':2499214},
        'evidence_sha256': {p.name: sha(p) for p in n.EVIDENCE.glob('*.json') if p.name != 'RESULT.json'},
        'external_root': str(n.OUT), 'production_sources_changed': False}
    for name, key in [('SOC_SYNTHESIS.json', 'soc_synthesis'), ('BOOT_INIT_AUDIT.json', 'boot_init'), ('PLACEMENT.json', 'place')]:
        p = n.EVIDENCE / name
        if not p.exists():
            result[key] = 'PENDING_NOT_QUALIFIED'
        else:
            detail = read(p)
            result[key] = {'status': detail['status'], 'evidence': str(p.relative_to(n.REPO)), 'sha256': sha(p)}
            for field in ['resources', 'deltas', 'seconds']:
                if field in detail:
                    result[key][field] = detail[field]
    write(n.EVIDENCE / 'RESULT.json', result)
    print({k: result[k] for k in ['decision', 'endpoint_pds', 'mac_utilization', 'native_cycle_delta']})


if __name__ == '__main__':
    main()
