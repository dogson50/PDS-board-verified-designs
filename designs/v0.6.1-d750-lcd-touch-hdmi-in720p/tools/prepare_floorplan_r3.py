"""Add measured CPU native-group and DDR command-control anchors after r2 diagnosis."""
from pathlib import Path
import hashlib
import json
import re
import zipfile
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
P = R / 'project'
E = R / 'evidence'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
manifest = E / 'PHYSICAL_EXTRA_INPUTS_SHA256.json'
frozen = json.loads(manifest.read_text())
for name, digest in frozen.items():
    assert sha(R / name) == digest, name
archive = E / 'floorplan_r2/frozen_physical_inputs.zip'
assert not archive.exists()
with zipfile.ZipFile(archive, 'x', zipfile.ZIP_DEFLATED, compresslevel=3) as z:
    z.write(manifest, manifest.relative_to(R).as_posix())
    for name in sorted(frozen):
        z.write(R / name, name)
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    for name, digest in frozen.items():
        assert hashlib.sha256(z.read(name)).hexdigest() == digest
(E / 'floorplan_r2/FROZEN_INPUTS_ARCHIVE.json').write_text(json.dumps(dict(
    archive=archive.relative_to(R).as_posix(), sha256=sha(archive), version='floorplan_r2'), indent=2))
out = E / 'floorplan_r3'
out.mkdir(exist_ok=False)
anchors = [line for line in (E / 'physical_reference/integrated_seed3_groups.fdc').read_text().splitlines()
           if line.startswith('define_attribute {i:u_cpu_ddr_storage/u_cpu/') and '{PAP_LOC}' in line]
assert len(anchors) == 34
name = 'u_ddr3_ip/u_ddrphy_top/ddrphy_slice_top/i_dqs_group[1].ddrphy_data_slice/ddrphy_dqs_rddata_align/this_group_ca_dly'
parent = placements(E / 'physical_reference/parent_placement.pcf')
found = [(n, loc) for n, loc in parent.items() if n.startswith(name + '/')]
assert len(found) == 1
loc = found[0][1]
anchors.append(f'define_attribute {{i:{name}}} {{PAP_LOC}} {{{loc[0]}:{loc[1]}}}')
fdc = P / 'stable_floorplan_r3.fdc'
fdc.write_text((P / 'stable_floorplan_r2.fdc').read_text() +
               '\n# r3: CPU native groups from CPU-passed integrated seed3; DDR CA from passed parent.\n' +
               '\n'.join(anchors) + '\n')
assert sum('{PAP_LOC}' in l for l in fdc.read_text().splitlines()) == 50
checker = R / 'tools/check_floorplan_r3.py'
checker.write_text((R / 'tools/check_floorplan_r2.py').read_text().replace(
    'stable_floorplan_r2.fdc', 'stable_floorplan_r3.fdc').replace('len(anchors) == 15', 'len(anchors) == 50').replace(
    'all 15 source anchors', 'all 50 source anchors'))
fresh = (P / 'rebuild_floorplan_r2.tcl').read_text().replace('stable_floorplan_r2.fdc', 'stable_floorplan_r3.fdc')
rebuild = P / 'rebuild_floorplan_r3.tcl'
rebuild.write_text(fresh)
route = P / 'route_floorplan_r3.tcl'
route.write_text((P / 'route_floorplan_r2.tcl').read_text().replace('check_floorplan_r2.py', 'check_floorplan_r3.py').replace(
    'floorplan_r2/', 'floorplan_r3/'))
gate = R / 'tools/physical_gate.py'
text = gate.read_text().replace("check['anchors_applied'] == config['source_anchors'] == 15",
                                "check['anchors_applied'] == config['source_anchors'] and config['source_anchors'] > 0").replace(
    'floorplan_sha256=floorplan_hash, source_anchors=15,', 'floorplan_sha256=floorplan_hash, source_anchors=config[\'source_anchors\'],')
assert text != gate.read_text()
gate.write_text(text)
config_path = E / 'ACTIVE_FLOORPLAN.json'
config = json.loads(config_path.read_text())
config = json.loads(json.dumps(config).replace('floorplan_r2', 'floorplan_r3'))
config['source_anchors'] = 50
config['synthesis_flow'] = rebuild.relative_to(R).as_posix()
config_path.write_text(json.dumps(config, indent=2))
plan = out / 'PLAN.json'
plan.write_text(json.dumps(dict(status='PREPARED_NOT_QUALIFIED', parent='floorplan_r2',
    hypothesis='Stabilize CPU arithmetic/branch native groups and DDR command/control FF with measured source anchors.',
    prior_route='evidence/pds_route_20261019_201234', source_anchors=50, additional_cpu_anchors=34,
    additional_ddr_anchors=1, seed=3, max_threads=8, rtl_unchanged=True, frequency_hz=170000000,
    fixed_route_verified=False, constraints_file=fdc.relative_to(R).as_posix(),
    inputs_archive_r2=archive.relative_to(R).as_posix(), inputs_archive_r2_sha256=sha(archive),
    added_anchor_lines=anchors), indent=2))
for f in (fdc, checker, rebuild, route, gate, config_path, plan, Path(__file__)):
    frozen[f.relative_to(R).as_posix()] = sha(f)
manifest.write_text(json.dumps(frozen, indent=2))
progress = E / 'PROGRESS.json'
state = json.loads(progress.read_text())
state.update(stage='floorplan_r3_synthesis_prepared', active_physical=None, physical_revision='floorplan_r3',
             anchors_prepared=50, anchors_applied=None, remaining_violation='r2 rejected: CPU -0.388ns/25 endpoints; DDR -0.006ns/1 endpoint')
progress.write_text(json.dumps(state, indent=2))
print('r2 frozen inputs retained; r3 has 50 measured source anchors, same seed3.')
