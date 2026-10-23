"""Retain failed route evidence and physical inputs before a new constraint revision."""
from pathlib import Path
import hashlib
import json
import sys
import xml.etree.ElementTree as ET
import zipfile
from check_timing import check

R = Path(__file__).resolve().parents[1]
P = R / 'project'
out = R / 'evidence' / sys.argv[1]
process = json.loads((out / 'PROCESS.json').read_text(encoding='utf-8-sig'))
assert process['lease_released'] and process['stage'] == 'route'
assert 'D750_LCD_report_timing_DONE' in (out / 'stdout.log').read_text()
config = json.loads((R / 'evidence/ACTIVE_FLOORPLAN.json').read_text())
timing = check((out / 'stdout.log').stat().st_ctime)
(out / 'TIMING_CHECK.json').write_text(json.dumps(timing, indent=2))
placement = json.loads((R / config['placed_check']).read_text())
assert not timing['passed'] or placement['status'] != 'PASS', 'Use the passing release archive flow'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
diagnosis = {}
db = P / 'prj_tasks/pnr_1/report_timing/report_db'
for kind in ('setup', 'hold', 'recovery'):
    path = db / f'report_timing_slow_path_{kind}.db'
    table = ET.parse(path).find('table')
    heads = [x.text for x in table.find('column_headers')]
    diagnosis[kind] = [dict(zip(heads, [x.text for x in row.findall('data')])) for row in table.findall('row')[:10]]
(out / 'CRITICAL_PATHS.json').write_text(json.dumps(diagnosis, indent=2))
files = {P / 'D750_LCD_TOUCH.pds', Path(process['flow'])}
frozen = json.loads((R / 'evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json').read_text())
for name, digest in frozen.items():
    assert sha(R / name) == digest, name
    files.add(R / name)
for directory in ('prj_tasks/syn_1/synthesize', 'prj_tasks/pnr_1'):
    files.update(f for f in (P / directory).rglob('*') if f.is_file() and
                 (f.suffix in ('.adf', '.db', '.pcf', '.prt', '.log', '.plr', '.ror', '.rur', '.cgs', '.ptemp')
                  or f.name.endswith('.options')))
files.update(f for f in (R / config['plan']).parent.iterdir() if f.is_file())
files.update(R / 'evidence' / n for n in ('PHYSICAL_EXTRA_INPUTS_SHA256.json', 'ACTIVE_FLOORPLAN.json',
                                         'RTL_INPUTS_SHA256.json', 'COMPLETE_INPUTS_SHA256.json'))
files.update(out / n for n in ('stdout.log', 'stderr.log', 'PROCESS.json', 'TIMING_CHECK.json', 'CRITICAL_PATHS.json'))
hashes = {f.relative_to(R).as_posix(): sha(f) for f in sorted(files)}
archive = out / 'physical_checkpoint.zip'
assert not archive.exists()
with zipfile.ZipFile(archive, 'x', zipfile.ZIP_DEFLATED, compresslevel=3) as z:
    for f in sorted(files):
        z.write(f, f.relative_to(R).as_posix())
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    for name, digest in hashes.items():
        assert hashlib.sha256(z.read(name)).hexdigest() == digest, name
(out / 'CHECKPOINT_FILES_SHA256.json').write_text(json.dumps(hashes, indent=2))
decision = dict(status='REJECT_TIMING_OR_PHYSICAL_GATE', revision=config['revision'], seed=3,
                archive=archive.relative_to(R).as_posix(), archive_sha256=sha(archive),
                timing_passed=timing['passed'], placement_status=placement['status'],
                anchors_applied=placement['anchors_applied'], expected_anchors=config['source_anchors'],
                unpreserved_anchors=[a for a in placement['anchors'] if not a['matched']],
                bit_generated=False, board_programmed=False)
(out / 'DECISION.json').write_text(json.dumps(decision, indent=2))
print(json.dumps({k: v for k, v in decision.items() if k != 'unpreserved_anchors'}, indent=2))
