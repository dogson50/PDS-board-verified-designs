"""Require all three official-model outputs and matching dual-simulator metrics."""
import argparse
import json
from pathlib import Path
import re


def read_log(path):
    raw = Path(path).read_bytes()
    return raw.decode('utf-16' if raw.startswith(b'\xff\xfe') else 'utf-8')


def check(log, expected, rtl):
    assert 'MICRO_SPEECH_INFERENCE_PASS fixtures=3' in log
    assert 'MICRO_SPEECH_FAIL' not in log and 'TEST FAILED' not in log
    rows = re.findall(r'MICRO_SPEECH_METRICS fixture=(\d+) cycles=(\d+) retired=(\d+) dw_hash=(\d+) output=([-\d,]+)', log)
    # ModelSim runner also prints the host build check; select the RTL samples.
    rows = [r for r in rows if int(r[1]) > 0] if rtl else rows
    assert [int(r[0]) for r in rows] == [0, 1, 2], rows
    for row, fixture in zip(rows, expected['fixtures']):
        assert list(map(int, row[4].split(','))) == fixture['output'], row
        if rtl:
            assert int(row[1]) >= int(row[2]) > 0, row
    return rows


if __name__ == '__main__':
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument('wsl')
    parser.add_argument('modelsim')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    expected = json.loads((root / 'doc/verification/micro-speech-reference.json').read_text())
    wsl = check(read_log(args.wsl), expected, True)
    modelsim = check(read_log(args.modelsim), expected, True)
    assert wsl == modelsim, (wsl, modelsim)
    print('MICRO_SPEECH_DUAL_ENVIRONMENT_PASS fixtures=3')
