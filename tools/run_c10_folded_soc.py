"""One folded whole-SoC synthesis after the exact new Full74 qualifies."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from run_c10_boot_placement import REPO, PDS, TOP, read, sha, write
from run_c10_folded_compute import ROOT, OUT, BASE, CELL, EVIDENCE
from compare_c10_capacity_mapping import parse


def main():
    full=read(ROOT/'FULL74_GATE.json');module=read(OUT/'SYNTHESIS.json')
    full_path=Path(full['qualified_directory'])/'RESULT.json'
    if sha(full_path)!=full['result_sha256']:raise RuntimeError('qualified Full74 identity')
    if (full['status']!='PASS_NEW_FULL74_GOLDEN' or module['status']!='PASS_MODULE_MAPPING_ELIGIBLE_FULL74'
            or full['candidate_sha256']!=sha(OUT/'P125AdaptiveCompute.sv')
            or module['candidate_sha256']!=full['candidate_sha256']
            or full['cell_sha256']!=sha(CELL) or module['cell_sha256']!=sha(CELL)):
        raise RuntimeError('same-source Full74/module gate')
    baseline=read(BASE.parent/'RESULT.json')
    for row in baseline['inputs']+baseline['rom_inputs']:
        if sha(Path(row['path']))!=row['sha256']:raise RuntimeError('protected baseline input changed')
    out=ROOT/'soc_synth_initialized';out.mkdir(exist_ok=False)
    local=out/'P125AdaptiveCompute.sv';shutil.copy2(OUT/local.name,local)
    cell=out/CELL.name;shutil.copy2(CELL,cell)
    template=(BASE.parent/'run.tcl').read_text(encoding='utf-8-sig')
    template,count=re.subn(r'create_project \{[^}]+\}','create_project {'+(out/'capacity_soc.pds').as_posix()+'}',template,count=1)
    if count!=1 or template.count(BASE.as_posix())!=1:raise RuntimeError('source substitution ambiguity')
    template=template.replace(BASE.as_posix(),local.as_posix())
    anchor='add_design {'+local.as_posix()+'} -library work'
    template=template.replace(anchor,anchor+'\nadd_design {'+cell.as_posix()+'} -library work')
    roms=[]
    for row in baseline['rom_inputs']:
        target=out/row['relative_path'];target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(row['path'],target)
        if sha(target)!=row['sha256']:raise RuntimeError('ROM copy identity')
        roms.append(dict(row,path=str(target)))
    # A tool-native timeout can preserve the candidate and stop its own flow;
    # a Python timeout alone leaves a PDS child running with incomplete status.
    for action, minutes in [('compile',6),('synthesize',24)]:
        wait='wait_on_tasks [get_tasks syn_1] -to_action '+action
        if template.count(wait)!=1:raise RuntimeError('synthesis wait anchor ambiguity')
        bounded=('if {[catch {'+wait+' -timeout '+str(minutes)+'} message]} {\n'
            ' puts "C10_SYNTH_BUDGET_STOP action='+action+' message=$message"\n'
            ' catch {stop_flow -all}\n save_project\n exit 2\n}')
        template=template.replace(wait,bounded)
    script=out/'run.tcl';script.write_text(template)
    record={'status':'RUNNING_SYNTHESIS_ONLY','variant':'TWO_ROW_APM_Z_FEEDBACK_FOLDING',
        'cpu_hz':125000000,'npu_hz':50000000,'enable_npu':1,'boot_image_bound':True,
        'inputs':[{'kind':kind,'path':path,'sha256':sha(Path(path))} for kind,path in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}',template)],
        'rom_inputs':roms,'resources_baseline':baseline['resources'],'full74_counts':full['counts'],
        'full74_result_sha256':sha(full_path),'full74_directory':full['qualified_directory'],'module_result_sha256':sha(OUT/'SYNTHESIS.json'),
        'script_sha256':sha(script),'route_allowed':False,
        'stop_rule':'One synthesis: native compile6min/synthesize24min waits then stop_flow in isolated project; any invalid INIT, extraDRM, APM>313, LUT>120000 or FF>140000 rejects before Place.'}
    write(out/'RESULT.json',record)
    start=time.monotonic()
    with (out/'pds.log').open('wb') as stream:
        process=subprocess.Popen([str(PDS),'-file',str(script)],cwd=out,stdout=stream,stderr=subprocess.STDOUT)
        record['pid']=process.pid;write(out/'RESULT.json',record)
        code=process.wait(timeout=1920)
    text=(out/'pds.log').read_text(errors='replace');resources={}
    for key,pattern in [('lut',r'Total LUTs:\s+(\d+)'),('lutram',r'LUTs as dram:\s+(\d+)'),('ff',r'Total Registers:\s+(\d+)'),('drm',r'Total DRMs =\s+([\d.]+)'),('apm',r'Total APMs =\s+([\d.]+)')]:
        values=re.findall(pattern,text)
        if values:resources[key]=float(values[-1])
    errors=re.findall(r'^.*Cannot open specified data file.*$',text,re.M)
    passed=code==0 and len(resources)==5 and 'Process "Synthesize" done.' in text and not errors and not re.search('Memory alloc failed|Program Error Out',text)
    record.update(status='PASS_SYNTHESIS_ONLY' if passed else 'FAIL_OR_INCOMPLETE',seconds=round(time.monotonic()-start,3),
        exit_code=code,resources=resources,initialization_errors=errors,pid=None,log_sha256=sha(out/'pds.log'))
    for ext in ['vm','adf','snr']:
        stem=TOP if ext=='snr' else TOP+'_syn';path=out/('prj_tasks/syn_1/synthesize/'+stem+'.'+ext)
        if path.exists():record[ext]={'path':str(path),'sha256':sha(path),'bytes':path.stat().st_size}
    if passed:
        record['deltas']={k:resources[k]-baseline['resources'][k] for k in resources}
        record['mapping_gate']=resources['drm']<=392.5 and resources['apm']<=313 and resources['lut']<=120000 and resources['ff']<=140000
    write(out/'RESULT.json',record);write(EVIDENCE/'SOC_SYNTHESIS.json',record)
    if not passed or not record.get('mapping_gate'):raise RuntimeError('reject synthesis or mapping')
    image=next(Path(r['path']) for r in roms if r['relative_path'].endswith('boot_image.memh'))
    audit=EVIDENCE/'BOOT_INIT_AUDIT.json'
    subprocess.run(['py',str(REPO/'tools/audit_c10_boot_init.py'),'--netlist',record['vm']['path'],'--image',str(image),'--out',str(audit),'--check-lanes'],check=True)
    old,new=[parse(p/'prj_tasks/syn_1/synthesize') for p in [BASE.parent,out]]
    changes=[{'module_or_storage':n,'baseline_drm':old['groups'].get(n,0),'candidate_drm':new['groups'].get(n,0)}
        for n in sorted(old['groups'].keys()|new['groups'].keys()) if old['groups'].get(n,0)!=new['groups'].get(n,0)]
    write(EVIDENCE/'SOC_RAM_MAPPING.json',{'baseline':old,'candidate':new,'changes':changes,'net_delta':new['drm_equivalent']-old['drm_equivalent']})
    subprocess.run(['py',str(REPO/'tools/summarize_c10_synthesis_timing.py'),'--report',record['snr']['path'],'--out',str(EVIDENCE/'SOC_TIMING.json')],check=True)
    print(json.dumps({k:record[k] for k in ['status','seconds','resources','deltas','mapping_gate']}),flush=True)


if __name__=='__main__':main()
