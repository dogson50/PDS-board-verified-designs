"""Prepare local source/redirect anchors after the archived r5b path diagnosis."""
from pathlib import Path
import hashlib
import json
import zipfile
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
P, E = R / 'project', R / 'evidence'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
manifest = E / 'PHYSICAL_EXTRA_INPUTS_SHA256.json'
frozen = json.loads(manifest.read_text())
for name, digest in frozen.items():
    assert sha(R / name) == digest, name
prior = E / 'pds_route_20261019_205338'
decision = json.loads((prior / 'DECISION.json').read_text())
assert decision['status'] == 'REJECT_TIMING_OR_PHYSICAL_GATE'
assert sha(R / decision['archive']) == decision['archive_sha256']
out = E / 'floorplan_r6'
out.mkdir(exist_ok=False)
base = P / 'base_map_floorplan_r6.pcf'
with zipfile.ZipFile(E / 'pds_route_20261019_202714/physical_checkpoint.zip') as z:
    base.write_bytes(z.read('project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'))
spec = json.loads((P / 'frontend_physical_r5.json').read_text())
spec['base_pcf'] = base.relative_to(R).as_posix()
assert sha(base) == spec['input_pcf_sha256']
current_pcf = P / 'prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'
spec['accepted_input_pcf_sha256'] = [sha(base), sha(current_pcf)]
reference = E / 'physical_reference/integrated_seed3_placement.pcf'
reference_rows = placements(reference)
ddr_source = 'u_ddr3_ip/u_ddrphy_top/ddrphy_dfi/phy_wrdata_en_d[0]'
ddr_match = [(n, loc) for n, loc in reference_rows.items() if n.startswith(ddr_source + '/')]
assert len(ddr_match) == 1
spec['source_anchor_overrides'][ddr_source] = ddr_match[0][1]
cpu = 'u_cpu_ddr_storage/u_cpu/core/'
bindings = (
    ('execute_ctrl4_up_late0_SrcPlugin_SRC2_lane0[0]/opit_0_L6Q',
     'execute_ctrl4_up_late0_SrcPlugin_SRC2_lane0[0]/opit_0_L6Q'),
    ('N706_3_3/gateop', 'N706_3_3/gateop_perm'),
    ('N12811/LUT6_inst', 'N12811/LUT6_inst'),
    ('N720_9_5/gateop', 'N720_9_5/gateop_perm'),
)
spec['mapped_anchors'] = [dict(map_object=cpu + mapped, placed_object=cpu + placed,
    location=reference_rows[cpu + placed]) for mapped, placed in bindings]
spec['expected_overrides'] = 21
spec['reference_placement'] = reference.relative_to(R).as_posix()
spec['reference_placement_sha256'] = sha(reference)
spec_path = P / 'frontend_physical_r6.json'
spec_path.write_text(json.dumps(spec, indent=2))
checker = R / 'tools/check_floorplan_r6.py'
text = (R / 'tools/check_floorplan_r5b.py').read_text()
text = text.replace("'project/frontend_physical_r5.json'", "'project/frontend_physical_r6.json'")
text = text.replace('        assert len(anchors) == 65', '''        anchors += [(item['map_object'] if a.mode == 'map' else item['placed_object'],
                     tuple(item['location'])) for item in spec['mapped_anchors']]
        assert len(anchors) == 69''')
text = text.replace('all 65 effective anchors', 'all 69 effective anchors')
checker.write_text(text)
route = P / 'route_floorplan_r6.tcl'
route.write_text((P / 'route_floorplan_r5b.tcl').read_text().replace('floorplan_r5b/', 'floorplan_r6/'))
runner = R / 'tasks/run_stable_physical.ps1'
text = runner.read_text()
needle = "    Invoke-PhysicalProof -ProofArguments @((Join-Path $Root 'tools\\apply_physical_overlay.py'))"
assert needle in text
text = text.replace(needle, "    Invoke-PhysicalProof -ProofArguments @((Join-Path $Root $Config.overlay_applier))")
runner.write_text(text)
config_path = E / 'ACTIVE_FLOORPLAN.json'
config = json.loads(config_path.read_text())
config.update(revision='floorplan_r6', route_flow=route.relative_to(R).as_posix(),
    checker=checker.relative_to(R).as_posix(), map_check='evidence/floorplan_r6/MAP_CHECK.json',
    placed_check='evidence/floorplan_r6/PLACED_CHECK.json', plan='evidence/floorplan_r6/PLAN.json',
    mapped_overlay=spec_path.relative_to(R).as_posix(), overlay_applier='tools/apply_physical_overlay_r6.py',
    source_anchors=69)
config_path.write_text(json.dumps(config, indent=2))
plan = out / 'PLAN.json'
plan.write_text(json.dumps(dict(status='PREPARED_NOT_QUALIFIED', parent='floorplan_r5b',
    hypothesis='Shorten the remaining route-dominated write-enable and CPU source/PC redirect cones with measured local anchors.',
    prior_route=prior.relative_to(R).as_posix(), prior_archive=decision['archive'],
    prior_archive_sha256=decision['archive_sha256'], rtl_unchanged=True, exact_netlist_reused=True,
    seed=3, max_threads=8, frequency_hz=170000000, source_anchors=69, fixed_route_verified=False,
    new_cpu_anchors=spec['mapped_anchors'], changed_ddr_source={ddr_source:ddr_match[0][1]},
    reference_placement=spec['reference_placement'], reference_placement_sha256=sha(reference),
    original_synthesis_stdout='evidence/pds_synth_20261019_202404',
    synthesis_evidence_restored='evidence/pds_route_20261019_205338/SYNTHESIS_REUSE.json'), indent=2))
for f in (base, spec_path, checker, route, runner, config_path, plan, Path(__file__),
          R / 'tools/apply_physical_overlay_r6.py'):
    frozen[f.relative_to(R).as_posix()] = sha(f)
manifest.write_text(json.dumps(frozen, indent=2))
state_path = E / 'PROGRESS.json'
state = json.loads(state_path.read_text())
state.update(stage='floorplan_r6_prepared', physical_revision='floorplan_r6', active_physical=None,
    anchors_prepared=69, anchors_applied=None, map_check_pass=False,
    remaining_violation='r5b rejected: CPU -0.002ns/2 endpoints; DDR -0.029ns/2 endpoints', queued=False)
state_path.write_text(json.dumps(state, indent=2))
print('r6 prepared: 69 anchors, same netlist/seed3/170MHz/8threads; no synthesis needed.')
