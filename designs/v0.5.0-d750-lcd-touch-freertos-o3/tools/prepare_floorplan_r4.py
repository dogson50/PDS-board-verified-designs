"""Anchor BTB/I-cache/predictor memories using the CPU-passed reference placement."""
from pathlib import Path
import hashlib
import json
import re
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
P, E = R / 'project', R / 'evidence'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
assert (E / 'pds_route_20261019_202714/physical_checkpoint.zip').exists()
out = E / 'floorplan_r4'
assert not out.exists() or not any(out.iterdir()), 'Do not overwrite an existing candidate'
manifest = E / 'PHYSICAL_EXTRA_INPUTS_SHA256.json'
frozen = json.loads(manifest.read_text())
for n, digest in frozen.items():
    assert sha(R / n) == digest, n
text = (P / 'stable_floorplan_r3.fdc').read_text()
old = 'define_attribute {i:u_cpu_ddr_storage/u_cpu/core/execute_ctrl2_up_Decode_UOP_lane0[9]} {PAP_LOC} {CLMA_237_756:FF0}'
assert text.count(old) == 1
text = text.replace(old, old.replace(':FF0}', ':FFAPP0}'))
reference = placements(E / 'physical_reference/integrated_seed3_placement.pcf')
rtl = (P / 'snapshot/source/d2el/VexiiRiscv.v').read_text()
anchors = []
for name, loc in reference.items():
    if not name.startswith('u_cpu_ddr_storage/u_cpu/core/') or '/gopdrm_' not in name:
        continue
    source = name.rsplit('/', 1)[0]
    leaf = source.rsplit('/', 1)[1]
    if (leaf in ('BtbPlugin_logic_mem_symbol0_0', 'BtbPlugin_logic_mem_symbol1_0', 'FetchL1Plugin_logic_plru_mem') or
            re.fullmatch(r'FetchL1Plugin_logic_banks_[0-3]_mem', leaf) or
            re.fullmatch(r'd2el_gshare_bank_[01]_[0-3]', leaf)):
        anchors.append(f'define_attribute {{i:{source}}} {{PAP_LOC}} {{{loc[0]}:{loc[1]}}}')
assert len(anchors) == 15, len(anchors)
out.mkdir(exist_ok=True)
text += '\n# r4: measured BTB/I-cache/GShare logical memory anchors; verify each split-memory name at map.\n' + '\n'.join(anchors) + '\n'
fdc = P / 'stable_floorplan_r4.fdc'
fdc.write_text(text)
assert sum('{PAP_LOC}' in l for l in text.splitlines()) == 65
checker = R / 'tools/check_floorplan_r4.py'
checker.write_text((R / 'tools/check_floorplan_r3.py').read_text().replace('stable_floorplan_r3.fdc', 'stable_floorplan_r4.fdc').replace(
    'len(anchors) == 50', 'len(anchors) == 65').replace('all 50 source anchors', 'all 65 source anchors'))
rebuild = P / 'rebuild_floorplan_r4.tcl'
rebuild.write_text((P / 'rebuild_floorplan_r3.tcl').read_text().replace('stable_floorplan_r3.fdc', 'stable_floorplan_r4.fdc'))
route = P / 'route_floorplan_r4.tcl'
route.write_text((P / 'route_floorplan_r3.tcl').read_text().replace('check_floorplan_r3.py', 'check_floorplan_r4.py').replace(
    'floorplan_r3/', 'floorplan_r4/'))
config_path = E / 'ACTIVE_FLOORPLAN.json'
config = json.loads(config_path.read_text().replace('floorplan_r3', 'floorplan_r4'))
config['source_anchors'] = 65
config_path.write_text(json.dumps(config, indent=2))
plan = out / 'PLAN.json'
plan.write_text(json.dumps(dict(status='PREPARED_NOT_QUALIFIED', parent='floorplan_r3',
    hypothesis='Fix BTB/I-cache/predictor BRAM locations for the remaining four frontend endpoints.',
    source_anchors=65, additional_memory_anchors=15, memory_names_include_synthesized_array_splits=True,
    memory_name_gate='Every logical split-memory target must resolve at map and remain placed; no RTL-name equivalence assumed.',
    corrected_ff_symbol=dict(source='execute_ctrl2_up_Decode_UOP_lane0[9]', site='CLMA_237_756', before='FF0', after='FFAPP0',
                             reason='r3 post-place SRL used FFAPP0 at the requested site; constrain the observed physical subslot explicitly.'),
    seed=3, max_threads=8, rtl_unchanged=True, frequency_hz=170000000, fixed_route_verified=False,
    prior_route='evidence/pds_route_20261019_202714', added_anchor_lines=anchors), indent=2))
for f in (fdc, checker, rebuild, route, config_path, plan, Path(__file__), R / 'tools/retain_failed_physical.py'):
    frozen[f.relative_to(R).as_posix()] = sha(f)
manifest.write_text(json.dumps(frozen, indent=2))
progress = E / 'PROGRESS.json'
state = json.loads(progress.read_text())
state.update(stage='floorplan_r4_synthesis_prepared', physical_revision='floorplan_r4', active_physical=None,
             anchors_prepared=65, anchors_applied=None, map_check_pass=False,
             remaining_violation='r3: CPU -0.072ns/4 endpoints; DDR +0.061ns; one FF subslot not preserved')
progress.write_text(json.dumps(state, indent=2))
print('r4: 15 measured memory anchors added; one FF subslot corrected; same seed3.')
