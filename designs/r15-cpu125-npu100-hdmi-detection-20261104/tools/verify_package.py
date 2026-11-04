"""Check byte-exact package identities and local PDS input references."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / 'PACKAGE_MANIFEST.json'


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def packaged(path):
    relative = path.relative_to(ROOT)
    return path.is_file() and path != MANIFEST and relative.as_posix() != 'software/freertos/FIRMWARE_RESULT.json' and not any(
        part.startswith('build') or part == '__pycache__' for part in relative.parts[:-1])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write-manifest', action='store_true')
    parser.add_argument('--deep', action='store_true')
    args = parser.parse_args()
    if args.write_manifest:
        files = {p.relative_to(ROOT).as_posix(): dict(bytes=p.stat().st_size, sha256=sha(p))
                 for p in sorted(ROOT.rglob('*')) if packaged(p)}
        assert all(row['bytes'] < 100*1024*1024 for row in files.values())
        MANIFEST.write_text(json.dumps(dict(schema='r15.system_package.v1', files=files), indent=2) + '\n')
    manifest = json.loads(MANIFEST.read_text())
    for name, row in manifest['files'].items():
        path = ROOT / name
        assert path.is_file() and path.stat().st_size == row['bytes'] and sha(path) == row['sha256'], name
    provenance = json.loads((ROOT / 'PROVENANCE.json').read_text())
    for name, row in provenance['files'].items():
        assert sha(ROOT / name) == row['sha256'], name
    if args.deep:
        for name, row in provenance['compressed'].items():
            with gzip.open(ROOT / name, 'rb') as stream:
                assert hashlib.file_digest(stream, 'sha256').hexdigest() == row['sha256'], name
    project = ROOT / 'project'
    tree = ET.parse(project / 'D750_LCD_TOUCH.pds')
    inputs = []
    for member in tree.getroot().findall('members'):
        if member.get('category') in ('design_set', 'constraint_set', 'constraint'):
            inputs += member.findall('.//inputs/item[@file]')
    assert inputs
    for node in inputs:
        path = Path(node.get('file'))
        assert not path.is_absolute() and ':' not in str(path), path
        assert (project / path).is_file(), path
    print(json.dumps(dict(passed=True, files=len(manifest['files']), pds_inputs=len(inputs),
        compressed_deep_checked=args.deep, bytes=sum(row['bytes'] for row in manifest['files'].values())), indent=2))


if __name__ == '__main__':
    main()
