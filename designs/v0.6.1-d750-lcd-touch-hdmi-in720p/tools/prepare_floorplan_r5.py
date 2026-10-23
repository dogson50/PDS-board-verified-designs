"""Reuse the exact r3 netlist and apply post-map memory placement constraints."""
from pathlib import Path
import hashlib
import json
import re
import zipfile
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
P, E = R / 'project', R / 'evidence'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
out = E / 'floorplan_r5'
out.mkdir(exist_ok=False)
manifest = E / 'PHYSICAL_EXTRA_INPUTS_SHA256.json'
frozen = json.loads(manifest.read_text())
for name, digest in frozen.items():
    assert sha(R / name) == digest, name
with zipfile.ZipFile(out / 'prior_physical_inputs.zip', 'x', zipfile.ZIP_DEFLATED, compresslevel=3) as z:
    z.write(manifest, manifest.relative_to(R).as_posix())
    for name in sorted(frozen):
        z.write(R / name, name)
    z.write(P / 'D750_LCD_TOUCH.pds', 'project_after_r4_failed_synth.pds')
baseline = E / 'pds_route_20261019_202714/physical_checkpoint.zip'
decision = json.loads((baseline.parent / 'DECISION.json').read_text())
assert sha(baseline) == decision['archive_sha256']
restored = ('project/D750_LCD_TOUCH.pds',
            'project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf',
            'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf',
            'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf')
with zipfile.ZipFile(baseline) as z:
    for name in restored:
        (R / name).write_bytes(z.read(name))
reference = placements(E / 'physical_reference/integrated_seed3_placement.pcf')
memory = {}
for name, loc in reference.items():
    if not name.startswith('u_cpu_ddr_storage/u_cpu/core/') or '/gopdrm_' not in name:
        continue
    leaf = name.rsplit('/', 1)[0].rsplit('/', 1)[1]
    if leaf in ('BtbPlugin_logic_mem_symbol0_0', 'BtbPlugin_logic_mem_symbol1_0', 'FetchL1Plugin_logic_plru_mem') or re.fullmatch(
            r'FetchL1Plugin_logic_banks_[0-3]_mem|d2el_gshare_bank_[01]_[0-3]', leaf):
        memory[name] = loc
assert len(memory) == 15
spec_path = P / 'frontend_physical_r5.json'
spec = dict(status='FROZEN', base_logical_constraints='project/stable_floorplan_r3.fdc',
    input_databases_sha256={name: sha(R / name) for name in restored if name.endswith('.adf')},
    input_pcf_sha256=sha(R / restored[-1]), memory_anchors=memory,
    source_anchor_overrides={'u_cpu_ddr_storage/u_cpu/core/execute_ctrl2_up_Decode_UOP_lane0[9]': ['CLMA_237_756', 'FFAPP0']})
spec_path.write_text(json.dumps(spec, indent=2))
checker = R / 'tools/check_floorplan_r5.py'
text = (R / 'tools/check_floorplan_r3.py').read_text()
text = text.replace('        assert len(anchors) == 50', '''        assert len(anchors) == 50
        spec = json.loads((R / 'project/frontend_physical_r5.json').read_text())
        anchors = [(name, tuple(spec['source_anchor_overrides'].get(name, loc))) for name, loc in anchors]
        anchors += [(name, tuple(loc)) for name, loc in spec['memory_anchors'].items()]
        assert len(anchors) == 65''').replace('all 50 source anchors', 'all 65 effective anchors')
checker.write_text(text)
route = P / 'route_floorplan_r5.tcl'
text = (P / 'route_floorplan_r3.tcl').read_text().replace('check_floorplan_r3.py', 'check_floorplan_r5.py').replace(
    'floorplan_r3/', 'floorplan_r5/')
old_map = 'dev_map -force_to_run -input_db_file {E:/PDS_test_project/d750_lcd_touch/project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf} -override_pcf TRUE'
assert old_map in text
text = text.replace(old_map, 'puts [exec {C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe} {E:/PDS_test_project/d750_lcd_touch/tools/apply_physical_overlay.py}]')
route.write_text(text)
config_path = E / 'ACTIVE_FLOORPLAN.json'
config = json.loads(config_path.read_text().replace('floorplan_r4', 'floorplan_r5'))
config['constraint_file'] = 'project/stable_floorplan_r3.fdc'
config.pop('synthesis_flow', None)
config['mapped_overlay'] = spec_path.relative_to(R).as_posix()
config['source_anchors'] = 65
config_path.write_text(json.dumps(config, indent=2))
plan = out / 'PLAN.json'
plan.write_text(json.dumps(dict(status='PREPARED_NOT_QUALIFIED', parent='floorplan_r3',
    hypothesis='Preserve r3 logical mapping and place the 15 frontend RAM objects with native post-map PCF constraints.',
    source_anchors=65, synthesized_memory_anchors=15, source_ff_override=spec['source_anchor_overrides'],
    seed=3, max_threads=8, rtl_unchanged=True, frequency_hz=170000000, fixed_route_verified=False,
    exact_netlist_reused=True, prior_route='evidence/pds_route_20261019_202714',
    restored_inputs_sha256={name: sha(R / name) for name in restored}, source_archive=baseline.relative_to(R).as_posix(),
    source_archive_sha256=sha(baseline),
    official_reference='UG990202 Design Workspace Guide, placement constraint edit mode: merge placement locks into the mapped PCF'), indent=2))
for f in (spec_path, checker, route, config_path, plan, Path(__file__), R / 'tools/apply_physical_overlay.py', R / 'tasks/run_pds.ps1'):
    frozen[f.relative_to(R).as_posix()] = sha(f)
manifest.write_text(json.dumps(frozen, indent=2))
progress = E / 'PROGRESS.json'
state = json.loads(progress.read_text())
state.update(stage='floorplan_r5_physical_overlay_prepared', physical_revision='floorplan_r5',
             active_physical=None, active_synthesis=None, anchors_prepared=65, anchors_applied=None,
             map_check_pass=False, exact_netlist_reused=True)
progress.write_text(json.dumps(state, indent=2))
print('r3 exact synth/map restored; native PCF overlay frozen; no resynthesis needed for this physical-only change.')
