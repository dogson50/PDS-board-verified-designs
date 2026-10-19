"""Confirm the integration changes only the declared D750 boundaries."""
from pathlib import Path
import difflib,hashlib,json
R=Path(__file__).resolve().parents[1];P=R/'project'
up=R.parent/'d750_upstream/designs/v0.4.0-d750-d715-cpu170/project'
expected={'snapshot/source/colorbar2hdmi_ddr_test.sv','snapshot/source/soc/cpu_ddr_storage_subsystem.v','snapshot/source/soc/soc_peripheral_subsystem.v'}
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
changed=[];unchanged=[];patch=[]
for directory in ('snapshot/source','snapshot/ipcore','snapshot/npu'):
    for source in (up/directory).rglob('*'):
        if not source.is_file() or source.suffix.lower() not in ('.v','.sv','.vh','.vp','.idf'):continue
        name=source.relative_to(up).as_posix();target=P/name;assert target.exists(),name
        if source.read_bytes()==target.read_bytes():unchanged.append(name)
        else:
            changed.append(name)
            patch+=list(difflib.unified_diff(source.read_text().splitlines(True),target.read_text().splitlines(True),fromfile='D750/'+name,tofile='LCD_TOUCH/'+name))
assert set(changed)==expected,changed
for name in ('main170.fdc','D635_GSHARE_DECONGESTION.fdc'):
    assert (up/name).read_bytes()==(P/name).read_bytes(),name
frozen=json.loads((R/'evidence/RTL_INPUTS_SHA256.json').read_text())
for name,h in frozen.items():assert sha(R/name)==h,('frozen input drift',name)
result=dict(status='PASS',modified_d750_rtl=changed,unchanged_rtl_ip_files=len(unchanged),
    original_clock_region_constraints_exact=True,generated_cpu_caches_dma_ddr_sd_exact=True,
    cpu_files={n:sha(P/n) for n in unchanged if n.startswith('snapshot/source/d2el/')},
    new_rtl=['soc_irq_controller.v','soc_touch_irq.v','soc_machine_timer.v'],
    physical_timing_inherited=False,board_qualification_inherited=False)
(R/'evidence/INTEGRATION_AUDIT.json').write_text(json.dumps(result,indent=2))
(R/'evidence/D750_RTL.patch').write_text(''.join(patch))
print('PASS: only 3 declared D750 RTL boundaries changed;',len(unchanged),'RTL/IP files exact; frozen PDS inputs intact')
