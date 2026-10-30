"""Persist proven timing changes on an isolated copy of the exact Place DB."""
import argparse
from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET
import run as c
import implementation as imp


def main(recover_format=False, recover_compile_db=False):
    imp.no_other_heavy()
    record=c.read(imp.OUT/'RESULT.json')
    if record['status']!='PASS_PLACE' or record.get('physical_project'):
        raise RuntimeError('only the completed new-IRQ Place may be cloned once')
    folder=imp.OUT/'constrained'
    if recover_compile_db:
        old=c.read(c.EVIDENCE/'CONSTRAINT_PERSIST_R2.json')
        if old['status']!='FAIL_CONSTRAINT_PERSIST_R2' or not any('COMPILE adf file is not found' in s for s in old['recovery_blocking_diagnostics']):
            raise RuntimeError('only evidenced missing local COMPILE DB may be recovered')
        script=folder/'apply_r3.tcl'
        if script.exists():
            raise RuntimeError('bounded COMPILE-path recovery already attempted')
        original=imp.OUT/('prj_tasks/syn_1/compile/'+c.TOP+'_comp.adf')
        local=folder/original.relative_to(imp.OUT)
        local.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(original,local)
        if c.sha(original)!=c.sha(local):
            raise RuntimeError('copied COMPILE DB mismatch')
        script.write_text((folder/'apply_r2.tcl').read_text())
        result=c.step(folder,'apply_r3',[c.PDS,'-file',script],240)
        log=(folder/'apply_r3.log').read_text(errors='replace')
        blockers=[s for s in log.splitlines() if s.startswith(('E:','C:')) and 'STA-3009: The clock clk_25M is not connected' not in s]
        old.update(status='PASS_TOOL_PERSIST_PENDING_REOPEN_AUDIT' if result['exit_code']==0 and not blockers and 'CLOSURE_PERSISTED_CONSTRAINTS_COMPLETE_NO_PHYSICAL_FLOW' in log else 'FAIL_CONSTRAINT_PERSIST_R3',
            compile_db={'original':str(original),'copy':str(local),'sha256':c.sha(local)},compile_recovery_step=result,compile_recovery_blocking_diagnostics=blockers)
        c.write(c.EVIDENCE/'CONSTRAINT_PERSIST_R3.json',old)
        print(old['status'],blockers,flush=True)
        return
    if recover_format:
        old=c.read(c.EVIDENCE/'CONSTRAINT_PERSIST.json')
        if old['status']!='FAIL_CONSTRAINT_PERSIST' or not any('Invalid file format' in s for s in old['blocking_diagnostics']):
            raise RuntimeError('only evidenced export-format failure may be recovered')
        for path,digest in old['protected_unchanged'].items():
            if c.sha(path)!=digest:
                raise RuntimeError('original changed')
        script=folder/'apply_r2.tcl'
        if script.exists():
            raise RuntimeError('bounded format recovery already attempted')
        script.write_text((folder/'apply.tcl').read_text().replace('effective.sdc','effective.fdc'))
        result=c.step(folder,'apply_r2',[c.PDS,'-file',script],240)
        log=(folder/'apply_r2.log').read_text(errors='replace')
        blockers=[s for s in log.splitlines() if s.startswith(('E:','C:')) and 'STA-3009: The clock clk_25M is not connected' not in s]
        old.update(status='PASS_TOOL_PERSIST_PENDING_REOPEN_AUDIT' if result['exit_code']==0 and not blockers and 'CLOSURE_PERSISTED_CONSTRAINTS_COMPLETE_NO_PHYSICAL_FLOW' in log else 'FAIL_CONSTRAINT_PERSIST_R2',
            first_export_failure_sha256=c.sha(folder/'apply.log'),recovery_step=result,recovery_blocking_diagnostics=blockers)
        c.write(c.EVIDENCE/'CONSTRAINT_PERSIST_R2.json',old)
        print(old['status'],blockers,flush=True)
        return
    folder.mkdir(exist_ok=False)
    placed=imp.OUT/('prj_tasks/pnr_1/place_route/'+c.TOP+'_plc.adf')
    protected={str(p):c.sha(p) for p in [imp.PROJECT,placed,Path(record['adf']['path'])]}
    tree=ET.parse(imp.PROJECT)
    for node in tree.iter():
        for key in ['file','name']:
            value=node.get(key,'')
            if not value or not (key=='file' or node.tag=='file'):
                continue
            origin=(imp.OUT/value).resolve()
            if not origin.is_file():
                continue
            if value.replace('\\','/').startswith('prj_tasks/pnr_1/'):
                target=folder/value
                target.parent.mkdir(parents=True,exist_ok=True)
                shutil.copy2(origin,target)
            elif origin.suffix.lower()=='.fdc':
                target=folder/'constraints'/origin.name
                target.parent.mkdir(exist_ok=True)
                if target.exists() and c.sha(origin)!=c.sha(target):
                    raise RuntimeError('constraint basename collision')
                shutil.copy2(origin,target)
                protected[str(origin)]=c.sha(origin)
                node.set(key,target.as_posix())
            else:
                node.set(key,origin.as_posix())
        if node.tag=='option' and node.get('name')=='include_path':
            for item in node.findall('./list/item'):
                item.set('value',(imp.OUT/item.get('value')).resolve().as_posix())
    project=folder/'capacity_soc.pds'
    tree.write(project,encoding='UTF-8',xml_declaration=True)
    local=folder/placed.relative_to(imp.OUT)
    if c.sha(local)!=c.sha(placed):
        raise RuntimeError('placed copy is not identical')
    script=folder/'apply.tcl'
    script.write_text('open_project {'+project.as_posix()+'}\nopen_design -action place\n'+
        ''.join('source {'+(folder/'constraints'/name).as_posix()+'}\n' for name in ['cdc_boundaries.fdc','irq_boundary.fdc'])+
        'export_timing_constraint -file {'+(folder/'effective.sdc').as_posix()+'}\n'+
        'save_constraints\nsave_project\nreport_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'+
        'puts "CLOSURE_PERSISTED_CONSTRAINTS_COMPLETE_NO_PHYSICAL_FLOW"\nexit\n')
    result=c.step(folder,'apply',[c.PDS,'-file',script],240)
    log=(folder/'apply.log').read_text(errors='replace')
    blockers=[s for s in log.splitlines() if s.startswith(('E:','C:')) and 'STA-3009: The clock clk_25M is not connected' not in s]
    for path,digest in protected.items():
        if c.sha(path)!=digest:
            raise RuntimeError('original changed during isolated constraint save')
    row={'status':'PASS_TOOL_PERSIST_PENDING_REOPEN_AUDIT' if result['exit_code']==0 and not blockers and 'CLOSURE_PERSISTED_CONSTRAINTS_COMPLETE_NO_PHYSICAL_FLOW' in log else 'FAIL_CONSTRAINT_PERSIST',
        'step':result,'blocking_diagnostics':blockers,'protected_unchanged':protected,
        'placed_adf_sha256_before':c.sha(placed),'placed_adf_sha256_after':c.sha(local),
        'project':str(project),'script_sha256':c.sha(script),
        'generated_files':[{'path':str(p),'bytes':p.stat().st_size,'sha256':c.sha(p)} for p in folder.rglob('*') if p.is_file() and p.suffix in ['.pcf','.scf','.fdc','.sdc']]}
    c.write(c.EVIDENCE/'CONSTRAINT_PERSIST.json',row)
    print(row['status'],blockers,flush=True)
    if row['status'].startswith('FAIL'):
        raise RuntimeError('first persistence failure')
    c.verify()


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--recover-format',action='store_true');p.add_argument('--recover-compile-db',action='store_true')
    a=p.parse_args();main(a.recover_format,a.recover_compile_db)
