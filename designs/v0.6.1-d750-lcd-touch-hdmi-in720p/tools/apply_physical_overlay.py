"""Edit the documented mapped PCF, retaining the exact pre-edit file and identity."""
from pathlib import Path
import hashlib
import json
import re
import sys
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
P = R / 'project'
E = (R / json.loads((R / 'evidence/ACTIVE_FLOORPLAN.json').read_text())['plan']).parent
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
spec = json.loads((P / 'frontend_physical_r5.json').read_text())
for name, digest in spec['input_databases_sha256'].items():
    assert sha(R / name) == digest, ('Different netlist: review and regenerate physical bindings', name)
pcf = P / 'prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'
original = pcf.read_text()
if sha(pcf) != spec['input_pcf_sha256']:
    previous = json.loads((E / 'OVERLAY_APPLIED.json').read_text())
    assert sha(pcf) == previous['output_pcf_sha256'], 'Unreviewed map PCF drift'
    assert sha(P / 'frontend_physical_r5.json') == previous['overlay_spec_sha256']
    assert sha(E / 'map_before_overlay.pcf') == spec['input_pcf_sha256']
    print('MAPPED_PCF_OVERLAY_PASS already applied; exact input databases verified')
    sys.exit(0)
(E / 'map_before_overlay.pcf').write_bytes(pcf.read_bytes())
rows = placements(pcf)
overrides = dict(spec['memory_anchors'])
resolved = {}
for source, wanted in spec['source_anchor_overrides'].items():
    found = [n for n in rows if n == source or n.startswith(source + '/')]
    assert len(found) == 1, ('Source anchor must resolve unambiguously', source, found)
    overrides[found[0]] = wanted
    resolved[source] = found[0]
assert len(overrides) == 16
lines = []
for line in original.splitlines():
    m = re.match(r'def_inst_site [{]([^}]+)[}]', line)
    if not m or m[1] not in overrides:
        lines.append(line)
lines.append('# r5: reviewed native PCF overrides; applied after device mapping.')
for name, loc in sorted(overrides.items()):
    lines.append('def_inst_site {' + name + '} ' + ' '.join(loc))
pcf.write_text('\n'.join(lines) + '\n')
effective = placements(pcf)
for n, loc in overrides.items():
    assert effective[n] == tuple(loc), n
(E / 'OVERLAY_APPLIED.json').write_text(json.dumps(dict(status='PASS',
    input_pcf_sha256=spec['input_pcf_sha256'], output_pcf_sha256=sha(pcf),
    input_databases_sha256=spec['input_databases_sha256'], overlay_spec_sha256=sha(P / 'frontend_physical_r5.json'),
    source_bindings=resolved, applied_overrides=overrides), indent=2))
print('MAPPED_PCF_OVERLAY_PASS overrides=16; exact synthesized/mapped netlists reused')
