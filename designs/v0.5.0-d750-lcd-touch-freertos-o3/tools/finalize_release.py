"""Bind the exact generated bit to fresh route and functional evidence."""
from pathlib import Path
import hashlib,json,shutil,sys,zipfile
from physical_gate import verify_physical
R=Path(__file__).resolve().parents[1];gate=json.loads((R/'evidence/BIT_GATE.json').read_text())
assert gate['status']=='PASS'
bit_run=R/'evidence'/sys.argv[1]
process=json.loads((bit_run/'PROCESS.json').read_text(encoding='utf-8-sig'))
assert process['exit_code']==0 and process['stage']=='bit' and process['lease_released']
assert 'D750_LCD_BIT_DONE' in (bit_run/'stdout.log').read_text()
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
assert sha(R/gate['routed_database'])==gate['routed_database_sha256'],'Routed database changed after timing gate'
route=R/gate['route_evidence'];timing=route/'TIMING_CHECK.json'
assert sha(timing)==gate['timing_check_sha256']
tr=json.loads(timing.read_text());assert tr['passed']
proof=verify_physical(route)
assert proof==gate['physical_constraints'],'Physical proof changed after bit gate'
physical=json.loads((route/'PHYSICAL_FREEZE.json').read_text())
assert physical['status']=='RETAIN_TIMING_PASS'
assert physical['physical_constraints']==proof
assert sha(R/physical['archive'])==physical['archive_sha256']
for name,h in tr['report_hashes'].items():assert sha(R/name)==h,name
for manifest in ('COMPLETE_INPUTS_SHA256.json','PHYSICAL_EXTRA_INPUTS_SHA256.json'):
    for name,h in json.loads((R/'evidence'/manifest).read_text()).items():assert sha(R/name)==h,name
bits=[f for f in (R/'project').rglob('*.sbit') if f.stat().st_mtime >= (bit_run/'stdout.log').stat().st_ctime]
assert len(bits)==1,bits
target=R/'D750_LCD_TOUCH.sbit';assert not target.exists();shutil.copy2(bits[0],target)
firmware=R/'software/freertos_demo/build/freertos_demo.bin'
boot=(R/'project/snapshot/source/soc/boot_image.memh').read_text().splitlines()[1:]
blob=b''.join(int(x,16).to_bytes(4,'little') for x in boot if x.strip())
assert blob[:firmware.stat().st_size]==firmware.read_bytes(),'Embedded boot firmware differs from release BIN'
status=dict(status='TIMING_PASSED_BOARD_PENDING',bitstream=target.relative_to(R).as_posix(),bit_sha256=sha(target),
    bit_bytes=target.stat().st_size,firmware_sha256=sha(firmware),firmware_bytes=firmware.stat().st_size,
    cpu_nominal_hz=170000000,npu_enabled=False,timing_all_12_pass=True,directed_pass=True,freertos_smoke_pass=True,
    host_ui_pass=True,parent_qualification_inherited=False,route_evidence=gate['route_evidence'],
    physical_flow=physical['flow'],physical_flow_sha256=physical['flow_sha256'],physical_constraints=proof,
    physical_checkpoint=physical['archive'],physical_checkpoint_sha256=physical['archive_sha256'],
    bit_generation_evidence=bit_run.relative_to(R).as_posix(),
    routed_database_sha256=gate['routed_database_sha256'],
    slow_setup_min_ns=tr['sections']['report_timing_slow_setup']['min_slack_ns'],
    all_hold_min_ns=min(tr['sections'][f'report_timing_{c}_hold']['min_slack_ns'] for c in ('slow','fast')),
    timing_coverage=tr['coverage'],board_verified=False)
freeze=R/'evidence/frozen_integration.zip';assert not freeze.exists()
with zipfile.ZipFile(freeze,'x',zipfile.ZIP_DEFLATED,compresslevel=3) as z:
    names=set(json.loads((R/'evidence/COMPLETE_INPUTS_SHA256.json').read_text()))
    names.update(json.loads((R/'evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json').read_text()))
    names.update(proof['evidence_hashes'])
    for d in ('software','tools','tasks','tests','.vscode'):
        names|={f.relative_to(R).as_posix() for f in (R/d).rglob('*') if f.is_file() and '__pycache__' not in f.parts and f.suffix not in ('.pyc','.lst')}
    names|={'AGENTS.md','README.md','REPORT.md','PHYSICAL_PLAN.md','Xingshu-D750.code-workspace','project/D750_LCD_TOUCH.pds','project/generate_bit.tcl'}
    names.add(physical['flow'])
    for name in sorted(names):z.write(R/name,name)
status['source_archive_sha256']=sha(freeze)
(R/'evidence/RELEASE.json').write_text(json.dumps(status,indent=2))
print(json.dumps(status,indent=2))
