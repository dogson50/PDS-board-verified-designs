"""Inspect native PDS placement exports without ignoring missing objects."""
from pathlib import Path
import argparse, collections, json


def placements(path):
    rows = {}
    for line in Path(path).read_text(encoding='utf-8-sig').splitlines():
        if not line.startswith('def_inst_site {'):
            continue
        name, tail = line[len('def_inst_site {'):].split('}', 1)
        words = tail.split()
        location = tuple(w for w in words if not w.startswith('-'))
        if name in rows:
            assert rows[name] == location, ('Conflicting placement records', name)
        rows[name] = location
    assert rows, ('No physical placements', str(path))
    return rows


def summarize(path):
    rows = placements(path)
    return dict(file=str(path), placed_objects=len(rows),
                ddr_phy_objects=sum(n.startswith('u_ddr3_ip/u_ddrphy_top/') for n in rows),
                site_types=dict(collections.Counter(loc[0].split('_')[0] for loc in rows.values())))


def compare(reference, current, prefix='u_ddr3_ip/u_ddrphy_top/'):
    original = {n: loc for n, loc in placements(reference).items() if n.startswith(prefix)}
    actual = {n: loc for n, loc in placements(current).items() if n.startswith(prefix)}
    shared = original.keys() & actual.keys()
    return dict(prefix=prefix, reference_objects=len(original), current_objects=len(actual),
                common_objects=len(shared), moved_objects=sum(original[n] != actual[n] for n in shared),
                missing_in_current=sorted(original.keys() - actual.keys()),
                added_in_current=sorted(actual.keys() - original.keys()),
                symbol_changes={n: [original[n], actual[n]] for n in sorted(shared)
                                if len(original[n]) > 1 and len(actual[n]) > 1 and
                                original[n][1].rstrip('0123456789') != actual[n][1].rstrip('0123456789')})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('files', nargs='+', type=Path)
    parser.add_argument('--compare', action='store_true')
    args = parser.parse_args()
    result = compare(*args.files) if args.compare else [summarize(p) for p in args.files]
    print(json.dumps(result, indent=2))
