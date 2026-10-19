"""Bind reusable physical constraints to the exact implementation being released."""
from pathlib import Path
import hashlib
import json

R = Path(__file__).resolve().parents[1]
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()


def verify_physical(route):
    config_path = R / 'evidence/ACTIVE_FLOORPLAN.json'
    config = json.loads(config_path.read_text())
    frozen = json.loads((R / 'evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json').read_text())
    assert 'evidence/ACTIVE_FLOORPLAN.json' in frozen, 'Active physical configuration is not frozen'
    for name, digest in frozen.items():
        assert sha(R / name) == digest, ('Physical input drift', name)
    process = json.loads((route / 'PROCESS.json').read_text(encoding='utf-8-sig'))
    flow = R / config['route_flow']
    assert Path(process['flow']).resolve() == flow.resolve(), 'Different physical flow'
    assert sha(flow) == process['flow_sha256'] == frozen[config['route_flow']]
    text = (route / 'stdout.log').read_text()
    assert 'FLOORPLAN_MAP_PASS' in text and 'FLOORPLAN_PLACED_PASS' in text
    started = (route / 'stdout.log').stat().st_ctime
    floorplan_hash = sha(R / config['constraint_file'])
    map_path, placed_path = (R / config[k] for k in ('map_check', 'placed_check'))
    mapped, placed = (json.loads(p.read_text()) for p in (map_path, placed_path))
    for path, check, mode in ((map_path, mapped, 'map'), (placed_path, placed, 'placed')):
        assert check['status'] == 'PASS' and check['mode'] == mode
        assert path.stat().st_mtime >= started, ('Stale physical check', str(path))
        assert check['floorplan_sha256'] == floorplan_hash
        assert check['anchors_applied'] == config['source_anchors'] and config['source_anchors'] > 0
        assert len(check['anchors']) == config['source_anchors']
        assert all(a['matched'] for a in check['anchors'])
        assert sha(Path(check['pcf'])) == check['pcf_sha256'], ('Physical PCF drift', mode)
    for region, minimum in (('xs_ddr_static', 500), ('xs_cpu_local', 1000),
                            ('xs_irq_local', 10), ('xs_timer_local', 20), ('xs_lcd_local', 10)):
        assert mapped['region_assignments'][region] >= minimum, region
    db_paths = {
        'synthesis_database_sha256': R / 'project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf',
        'mapped_database_sha256': R / 'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf',
        'routed_database_sha256': R / 'project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf',
    }
    for key, path in db_paths.items():
        assert sha(path) == (placed if key.startswith('routed') else mapped)[key], ('Database drift', key)
    x1, x2, y1, y2 = placed['actual_ddr_bounds']
    assert 123 <= x1 <= x2 <= 239 and 78 <= y1 <= y2 <= 207
    assert placed['fixed_route_verified'] is False, 'Fixed routing is not qualified'
    assert config['parameters'] == dict(seed=3, max_threads=8, place_mode='normal',
                                     route_mode='normal', hold_cross_srb_ps=100,
                                     hold_clock_tree_ps=50, cpu_nominal_hz=170000000)
    names = {config_path.relative_to(R).as_posix(), 'evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json',
             config['map_check'], config['placed_check'], config['plan']}
    return dict(status='PASS', revision=config['revision'], constraint_file=config['constraint_file'],
                floorplan_sha256=floorplan_hash, source_anchors=config['source_anchors'],
                region_assignments=mapped['region_assignments'], actual_ddr_bounds=placed['actual_ddr_bounds'],
                fixed_route_verified=False, parameters=config['parameters'],
                evidence_hashes={name: sha(R / name) for name in sorted(names)})
