"""Apply a reviewed physical-only revision to an exact frozen mapped netlist."""
from pathlib import Path
import hashlib
import json
import re
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    config = json.loads((R / 'evidence/ACTIVE_FLOORPLAN.json').read_text())
    spec_path = R / config['mapped_overlay']
    spec = json.loads(spec_path.read_text())
    out = (R / config['plan']).parent
    for name, digest in spec['input_databases_sha256'].items():
        assert sha(R / name) == digest, ('Different mapped netlist', name)
    base = R / spec['base_pcf']
    assert sha(base) == spec['input_pcf_sha256'], 'Frozen base PCF changed'
    pcf = R / 'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'
    previous = out / 'OVERLAY_APPLIED.json'
    accepted = set(spec['accepted_input_pcf_sha256'])
    if previous.exists():
        proof = json.loads(previous.read_text())
        assert proof['overlay_spec_sha256'] == sha(spec_path)
        accepted.add(proof['output_pcf_sha256'])
    assert sha(pcf) in accepted, 'Unreviewed map PCF drift'
    if not (out / 'map_before_overlay.pcf').exists():
        (out / 'map_before_overlay.pcf').write_bytes(base.read_bytes())
    assert sha(out / 'map_before_overlay.pcf') == spec['input_pcf_sha256']
    original = base.read_text()
    rows = placements(base)
    map_names = set(re.findall(r'^def_inst_region [{]([^}]+)[}]', original, re.M)) | rows.keys()
    overrides = dict(spec['memory_anchors'])
    resolved = {}
    for source, wanted in spec['source_anchor_overrides'].items():
        found = [n for n in rows if n == source or n.startswith(source + '/')]
        assert len(found) == 1, ('Ambiguous source anchor', source, found)
        overrides[found[0]] = wanted
        resolved[source] = found[0]
    for item in spec['mapped_anchors']:
        name = item['map_object']
        assert name in map_names and name not in overrides, ('Missing/duplicate mapped object', name)
        overrides[name] = item['location']
    assert len(overrides) == spec['expected_overrides']
    lines = []
    for line in original.splitlines():
        match = re.match(r'def_inst_site [{]([^}]+)[}]', line)
        if not match or match[1] not in overrides:
            lines.append(line)
    lines.append('# Reviewed post-map physical anchors; exact database identities are checked.')
    lines += ['def_inst_site {' + n + '} ' + ' '.join(loc) for n, loc in sorted(overrides.items())]
    pcf.write_text('\n'.join(lines) + '\n')
    actual = placements(pcf)
    assert all(actual[n] == tuple(loc) for n, loc in overrides.items())
    previous.write_text(json.dumps(dict(status='PASS', input_pcf_sha256=spec['input_pcf_sha256'],
        output_pcf_sha256=sha(pcf), input_databases_sha256=spec['input_databases_sha256'],
        overlay_spec_sha256=sha(spec_path), source_bindings=resolved,
        applied_overrides=overrides), indent=2))
    print('MAPPED_PCF_OVERLAY_PASS overrides=' + str(len(overrides)) + '; exact netlist reused')


if __name__ == '__main__':
    main()
