"""Freeze a completed, timing-passed implementation before bit generation."""
from pathlib import Path
import hashlib, json, sys, zipfile
from physical_gate import verify_physical

R = Path(__file__).resolve().parents[1]
P = R / 'project'
out = R / 'evidence' / sys.argv[1]
process = json.loads((out / 'PROCESS.json').read_text(encoding='utf-8-sig'))
timing = json.loads((out / 'TIMING_CHECK.json').read_text())
assert process['stage'] == 'route' and process['exit_code'] == 0 and process['lease_released']
assert timing['passed'] and len(timing['sections']) == 12
proof = verify_physical(out)
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
for name, digest in timing['report_hashes'].items():
    assert sha(R / name) == digest, name
flow = Path(process['flow'])
assert sha(flow) == process['flow_sha256']
files = {P / 'D750_LCD_TOUCH.pds', flow}
files.update(R / name for name in proof['evidence_hashes'])
files.update(R / name for name in json.loads((R / 'evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json').read_text()))
for directory in ('prj_tasks/syn_1/synthesize', 'prj_tasks/pnr_1'):
    files.update(f for f in (P / directory).rglob('*') if f.is_file() and
                 (f.suffix in ('.adf', '.db', '.pcf', '.prt', '.log', '.plr', '.ror', '.rur', '.cgs', '.ptemp')
                  or f.name.endswith('.options')))
hashes = {f.relative_to(R).as_posix(): sha(f) for f in sorted(files)}
archive = out / 'physical_checkpoint.zip'
assert not archive.exists()
with zipfile.ZipFile(archive, 'x', zipfile.ZIP_DEFLATED, compresslevel=3) as z:
    for f in sorted(files):
        z.write(f, f.relative_to(R).as_posix())
    for name in ('PROCESS.json', 'TIMING_CHECK.json', 'stdout.log', 'stderr.log'):
        z.write(out / name, name)
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    for name, digest in hashes.items():
        assert hashlib.sha256(z.read(name)).hexdigest() == digest, name
record = dict(status='RETAIN_TIMING_PASS', archive=archive.relative_to(R).as_posix(),
              archive_sha256=sha(archive), flow=flow.relative_to(R).as_posix(),
              flow_sha256=sha(flow), physical_constraints=proof, input_sha256=hashes)
(out / 'PHYSICAL_FREEZE.json').write_text(json.dumps(record, indent=2))
print(json.dumps({k: v for k, v in record.items() if k != 'input_sha256'}, indent=2))
