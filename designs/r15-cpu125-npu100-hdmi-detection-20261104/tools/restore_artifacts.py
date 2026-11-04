"""Restore large historical evidence and verify every original SHA256."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    provenance = json.loads((ROOT / 'PROVENANCE.json').read_text())
    for name, row in provenance['compressed'].items():
        target = output / row['restored_path']
        assert target.resolve().is_relative_to(output)
        target.parent.mkdir(parents=True, exist_ok=True)
        with gzip.open(ROOT / name, 'rb') as source, target.open('xb') as destination:
            shutil.copyfileobj(source, destination, length=1024*1024)
        with target.open('rb') as stream:
            assert hashlib.file_digest(stream, 'sha256').hexdigest() == row['sha256'], name
        print(str(target))


if __name__ == '__main__':
    main()
