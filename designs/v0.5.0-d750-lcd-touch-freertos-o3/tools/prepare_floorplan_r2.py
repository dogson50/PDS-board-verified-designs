"""Retain the r1 parser failure and consolidate PDS's one global region table."""
from pathlib import Path
import hashlib
import json
import shutil

R = Path(__file__).resolve().parents[1]
P = R / 'project'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
old = R / 'evidence/floorplan_r1'
out = R / 'evidence/floorplan_r2'
out.mkdir(exist_ok=False)
manifest = R / 'evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json'
frozen = json.loads(manifest.read_text())
for name, digest in frozen.items():
    assert sha(R / name) == digest, name
shutil.copy2(manifest, old / 'INPUTS_SHA256.json')
shutil.copy2(P / 'prj_tasks/syn_1/synthesize/constraint_check.ccr', old / 'constraint_check.ccr')
(old / 'SYNTHESIS_RESULT.json').write_text(json.dumps(dict(
    status='REJECT_CONSTRAINT_PARSE', evidence='evidence/pds_synth_20261019_200258',
    reason='PDS permits one global PAP_REGION table; inherited D635 already defines one.',
    no_placement_started=True, original_inputs_sha256=frozen), indent=2))
baseline = (P / 'D635_GSHARE_DECONGESTION.fdc').read_text()
draft = (P / 'stable_floorplan.fdc').read_text()
find_global = lambda text: next(l for l in text.splitlines() if l.startswith('define_global_attribute {PAP_REGION}'))
base_global, draft_global = find_global(baseline), find_global(draft)
regions = base_global.split('{PAP_REGION} {', 1)[1][:-1] + draft_global.split('{PAP_REGION} {', 1)[1]
lines = [
    '# Physical floorplan r2: one consolidated global PAP_REGION declaration.',
    '# Inherited D635 region definitions and assignments preserved verbatim.',
    '# Clock constraints, RTL and firmware unchanged; only physical constraints change.',
    'define_global_attribute {PAP_REGION} {' + regions,
]
lines += [l for l in baseline.splitlines() if l != base_global]
lines += [l for l in draft.splitlines() if l != draft_global]
fdc = P / 'stable_floorplan_r2.fdc'
fdc.write_text('\n'.join(lines) + '\n')
checker = R / 'tools/check_floorplan_r2.py'
checker.write_text((R / 'tools/check_floorplan.py').read_text().replace(
    'project/stable_floorplan.fdc', 'project/stable_floorplan_r2.fdc'))
synth = P / 'synth_floorplan_r2.tcl'
synth.write_text(f'''open_project {{{(P / 'D750_LCD_TOUCH.pds').as_posix()}}}
set_option max_threads 8
remove_constraint {{{(P / 'D635_GSHARE_DECONGESTION.fdc').as_posix()}}}
remove_constraint {{{(P / 'stable_floorplan.fdc').as_posix()}}}
add_constraint {{{fdc.as_posix()}}}
save_project
compile -force_to_run
set_option -options {{top_module colorbar2hdmi_ddr_test top_library work}} [get_filesets design_1]
set_option -options {{fanout_guide 64 max_path 1000 nworst 1 retiming true}} [get_actions synthesize -of_objects [get_tasks syn_1]]
synthesize -ads -force_to_run -input_db_file {{{(P / 'prj_tasks/syn_1/compile/colorbar2hdmi_ddr_test_comp.adf').as_posix()}}}
save_project
puts D750_LCD_SYNTH_DONE
exit
''')
route = P / 'route_floorplan_r2.tcl'
route.write_text((P / 'route_floorplan_r1.tcl').read_text().replace(
    'check_floorplan.py', 'check_floorplan_r2.py').replace('floorplan_r1/', 'floorplan_r2/'))
for p in (fdc, checker, synth, route, Path(__file__)):
    frozen[p.relative_to(R).as_posix()] = sha(p)
manifest.write_text(json.dumps(frozen, indent=2))
(out / 'PLAN.json').write_text(json.dumps(dict(
    status='PREPARED_NOT_QUALIFIED', parent='floorplan_r1', seed=3, max_threads=8,
    hypothesis='Consolidate inherited and new regions into the one permitted global table.',
    rtl_unchanged=True, frequency_hz=170000000, route_mode='normal', fixed_route_verified=False,
    physical_inputs_sha256=frozen, constraint_file=fdc.relative_to(R).as_posix(),
    checker=checker.relative_to(R).as_posix(), source_anchors=15), indent=2))
progress = R / 'evidence/PROGRESS.json'
state = json.loads(progress.read_text())
state.update(stage='floorplan_r2_synthesis_prepared', seed=3, queued=False,
             physical_revision='floorplan_r2', active_synthesis=None)
progress.write_text(json.dumps(state, indent=2))
print('r1 failure retained; r2 consolidated constraints and fixed-seed flows frozen.')
