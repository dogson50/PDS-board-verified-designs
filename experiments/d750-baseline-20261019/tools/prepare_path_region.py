"""Constrain a small observed setup-path group via the post-map PCF."""
from pathlib import Path
import argparse
import hashlib
import json
import re
from prepare_pnr_variant import prepare


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', type=Path, required=True)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--bounds', nargs=4, type=int, required=True, metavar=('XMIN','XMAX','YMIN','YMAX'))
    a = ap.parse_args()
    base, dst = a.base.resolve(), a.output.resolve()
    # Limit to four data setup paths; clock/reset networks are excluded.
    blocks = (base/'cpu_paths.txt').read_text().split('Startpoint')[1:5]
    cells = set()
    for block in blocks:
        start = re.search(r'^ CLM\S+/CLK\s+[rf]\s+(\S+)/CLK\s*$', block, re.M)
        assert start, 'expected CLM launch register'
        data = block[start.end():].split(' Data arrival time', 1)[0]
        cells.add(start[1])
        for m in re.finditer(r'^ CLM\S+\s+.*?\s(u_cpu_ddr_storage/u_cpu/core/\S+)/[^/\s]+\s*$', data, re.M):
            cells.add(m[1])
    # PDS permutation suffix is added during placement, after the input map.
    cells = sorted(re.sub(r'_perm$', '', c) for c in cells)
    assert 1 <= len(cells) <= 40, len(cells)
    prepare(base, dst, 9, 1, lut6d=True)
    pcf = dst/'prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'
    old = pcf.read_bytes()
    region = 'cpu_jalr_path_local'
    additions = ['# Independent experiment: only observed data-path cells; no timing exceptions.',
                 'def_region ' + region + ' ' + ' '.join(map(str,a.bounds)) + ' {CLMA CLMS}']
    additions += ['def_inst_region {'+c+'} '+region for c in cells]
    patch = '\n'.join(additions)+'\n'
    pcf.write_bytes(old+b'\n'+patch.encode())
    (dst/'path_region.pcf').write_text(patch, encoding='utf-8')
    manifest = json.loads((dst/'INPUTS.json').read_text())
    manifest.update(region=region,bounds=a.bounds,cells=cells,
                    pcf_original_sha256=hashlib.sha256(old).hexdigest(),
                    pcf_modified_sha256=hashlib.sha256(pcf.read_bytes()).hexdigest(),
                    scope='same mapped logic and timing constraints; small post-map placement region; independent P&R/STA')
    (dst/'INPUTS.json').write_text(json.dumps(manifest,indent=2), encoding='utf-8')
    print(json.dumps({'cells':len(cells),'bounds':a.bounds}))


if __name__ == '__main__':
    main()
