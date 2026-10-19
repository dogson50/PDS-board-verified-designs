"""Move host checks out of PDS expression preprocessing; keep the same physical hypothesis."""
from pathlib import Path
import hashlib
import json
import zipfile

R = Path(__file__).resolve().parents[1]
P, E = R / 'project', R / 'evidence'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
out = E / 'floorplan_r5b'
out.mkdir(exist_ok=False)
manifest = E / 'PHYSICAL_EXTRA_INPUTS_SHA256.json'
frozen = json.loads(manifest.read_text())
for name, digest in frozen.items():
    assert sha(R / name) == digest, name
archive = E / 'floorplan_r5/preprocessing_failure.zip'
old_files = {R / name for name in frozen}
old_files.add(manifest)
old_files.update(f for f in (E / 'floorplan_r5').iterdir() if f.is_file())
with zipfile.ZipFile(archive, 'x', zipfile.ZIP_DEFLATED, compresslevel=3) as z:
    for f in sorted(old_files):
        z.write(f, f.relative_to(R).as_posix())
(E / 'floorplan_r5/PREPROCESSING_RESULT.json').write_text(json.dumps(dict(
    status='REJECT_SCRIPT_PREPROCESSING', evidence='evidence/pds_route_20261019_204516',
    map_check_pass=True, effective_anchors=65, no_placement_started=True,
    reason='PDS evaluates bracketed exec while preprocessing; move checks to the host orchestrator.',
    archive_sha256=sha(archive)), indent=2))
template = P / 'frontend_template_r5b.pds'
with zipfile.ZipFile(E / 'pds_route_20261019_183452/physical_checkpoint.zip') as z:
    template.write_bytes(z.read('D750_LCD_TOUCH.pds'))
with zipfile.ZipFile(E / 'pds_route_20261019_202714/physical_checkpoint.zip') as z:
    name = 'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'
    (R / name).write_bytes(z.read(name))
helper = R / 'tools/apply_physical_overlay.py'
text = helper.read_text().replace('import re\n', 'import re\nimport sys\n')
text = text.replace("E = R / 'evidence/floorplan_r5'", "E = (R / json.loads((R / 'evidence/ACTIVE_FLOORPLAN.json').read_text())['plan']).parent")
needle = "assert sha(pcf) == spec['input_pcf_sha256'], 'Map PCF must be the reviewed pre-overlay version'"
assert needle in text
text = text.replace(needle, '''if sha(pcf) != spec['input_pcf_sha256']:
    previous = json.loads((E / 'OVERLAY_APPLIED.json').read_text())
    assert sha(pcf) == previous['output_pcf_sha256'], 'Unreviewed map PCF drift'
    assert sha(P / 'frontend_physical_r5.json') == previous['overlay_spec_sha256']
    assert sha(E / 'map_before_overlay.pcf') == spec['input_pcf_sha256']
    print('MAPPED_PCF_OVERLAY_PASS already applied; exact input databases verified')
    sys.exit(0)''')
helper.write_text(text)
checker = R / 'tools/check_floorplan_r5b.py'
checker.write_text((R / 'tools/check_floorplan_r5.py').read_text())
route = P / 'route_floorplan_r5b.tcl'
lines = []
for line in (P / 'route_floorplan_r5.tcl').read_text().splitlines():
    if line.startswith('puts [exec '):
        continue
    lines.append(line.replace('floorplan_r5/', 'floorplan_r5b/'))
    if line.startswith('open_project '):
        lines += ['remove_constraint {E:/PDS_test_project/d750_lcd_touch/project/D635_GSHARE_DECONGESTION.fdc}',
                  'add_constraint {E:/PDS_test_project/d750_lcd_touch/project/stable_floorplan_r3.fdc}']
route.write_text('\n'.join(lines) + '\n')
assert '[exec ' not in route.read_text()
config_path = E / 'ACTIVE_FLOORPLAN.json'
config = json.loads(config_path.read_text())
config.update(revision='floorplan_r5b', route_flow=route.relative_to(R).as_posix(), checker=checker.relative_to(R).as_posix(),
              map_check='evidence/floorplan_r5b/MAP_CHECK.json', placed_check='evidence/floorplan_r5b/PLACED_CHECK.json',
              plan='evidence/floorplan_r5b/PLAN.json', template_project=template.relative_to(R).as_posix(),
              physical_orchestrator='tasks/run_stable_physical.ps1')
config_path.write_text(json.dumps(config, indent=2))
plan = out / 'PLAN.json'
plan.write_text(json.dumps(dict(status='PREPARED_NOT_QUALIFIED', parent='floorplan_r5',
    physical_hypothesis_unchanged=True, source_anchors=65, seed=3, max_threads=8,
    rtl_unchanged=True, exact_netlist_reused=True, frequency_hz=170000000,
    reason='Host preflight and postflight hold the PDS lease; Tcl contains only native EDA commands.',
    source_archive='evidence/pds_route_20261019_202714/physical_checkpoint.zip',
    source_archive_sha256=sha(E / 'pds_route_20261019_202714/physical_checkpoint.zip'),
    template_origin='evidence/pds_route_20261019_183452/physical_checkpoint.zip',
    template_sha256=sha(template), overlay_spec='project/frontend_physical_r5.json', fixed_route_verified=False), indent=2))
for f in (helper, checker, route, template, config_path, plan, Path(__file__), R / 'tasks/run_stable_physical.ps1'):
    frozen[f.relative_to(R).as_posix()] = sha(f)
manifest.write_text(json.dumps(frozen, indent=2))
progress = E / 'PROGRESS.json'
state = json.loads(progress.read_text())
state.update(stage='floorplan_r5b_prepared', physical_revision='floorplan_r5b', active_physical=None, queued=False)
progress.write_text(json.dumps(state, indent=2))
print('Host-driven pre/post checks and idempotent overlay prepared; same 65 anchors and exact netlist.')
