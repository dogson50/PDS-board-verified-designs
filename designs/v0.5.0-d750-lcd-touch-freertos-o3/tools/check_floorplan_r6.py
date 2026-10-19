"""Reject a candidate if its measured physical constraints did not take effect."""
from pathlib import Path
import argparse, hashlib, json, re
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('mode', choices=('map', 'placed'))
    ap.add_argument('--pcf', type=Path, required=True)
    ap.add_argument('--ddr-region', type=Path)
    ap.add_argument('--output', type=Path, required=True)
    a = ap.parse_args()
    result = dict(status='FAIL', mode=a.mode)
    try:
        for manifest in ('RTL_INPUTS_SHA256.json', 'COMPLETE_INPUTS_SHA256.json',
                         'PHYSICAL_EXTRA_INPUTS_SHA256.json'):
            for name, digest in json.loads((R / 'evidence' / manifest).read_text()).items():
                assert sha(R / name) == digest, ('Physical/source input changed', name)
        source = (R / 'project/stable_floorplan_r3.fdc').read_text()
        anchors = []
        for line in source.splitlines():
            if line.startswith('define_attribute ') and '{PAP_LOC}' in line:
                name, _, loc = re.findall('[{]([^}]*)[}]', line)
                anchors.append((name.removeprefix('i:'), tuple(loc.split(':'))))
        assert len(anchors) == 50
        spec = json.loads((R / 'project/frontend_physical_r6.json').read_text())
        anchors = [(name, tuple(spec['source_anchor_overrides'].get(name, loc))) for name, loc in anchors]
        anchors += [(name, tuple(loc)) for name, loc in spec['memory_anchors'].items()]
        anchors += [(item['map_object'] if a.mode == 'map' else item['placed_object'],
                     tuple(item['location'])) for item in spec['mapped_anchors']]
        assert len(anchors) == 69
        rows = placements(a.pcf)
        checks = []
        for name, wanted in anchors:
            found = {n: loc for n, loc in rows.items() if n == name or n.startswith(name + '/')}
            matched = [n for n, loc in found.items() if loc == wanted]
            checks.append(dict(source_object=name, expected=wanted, matched=matched, found=found))
        result.update(pcf=str(a.pcf), pcf_sha256=sha(a.pcf), anchors=checks,
                      anchors_applied=sum(bool(x['matched']) for x in checks),
                      floorplan_sha256=sha(R / 'project/stable_floorplan_r3.fdc'))
        assert result['anchors_applied'] == len(anchors), 'Not all 69 effective anchors are applied'
        if a.mode == 'map':
            text = a.pcf.read_text()
            counts = {}
            for region, minimum in (('xs_ddr_static', 500), ('xs_cpu_local', 1000),
                                    ('xs_irq_local', 10), ('xs_timer_local', 20), ('xs_lcd_local', 10)):
                assert 'def_region ' + region + ' ' in text, ('Region missing', region)
                counts[region] = sum(line.startswith('def_inst_region ') and
                                     line.split()[-1] == region for line in text.splitlines())
                assert counts[region] >= minimum, ('Region was not applied', region, counts[region])
            result['region_assignments'] = counts
            result['mapped_database_sha256'] = sha(R / 'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf')
            result['synthesis_database_sha256'] = sha(R / 'project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf')
        else:
            assert a.ddr_region is not None
            text = a.ddr_region.read_text()
            bounds = tuple(map(int, re.search('[(]([0-9]+),([0-9]+),([0-9]+),([0-9]+)[)]', text).groups()))
            assert 123 <= bounds[0] <= bounds[1] <= 239 and 78 <= bounds[2] <= bounds[3] <= 207, ('DDR region escaped', bounds)
            result['actual_ddr_bounds'] = bounds
            result['routed_database_sha256'] = sha(R / 'project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf')
            result['fixed_route_verified'] = False
        result['status'] = 'PASS'
    except Exception as e:
        result['error'] = repr(e)
        raise
    finally:
        a.output.parent.mkdir(parents=True, exist_ok=True)
        a.output.write_text(json.dumps(result, indent=2))
        print('FLOORPLAN_' + a.mode.upper() + '_' + result['status'] +
              ' anchors=' + str(result.get('anchors_applied', 0)))


if __name__ == '__main__':
    main()
