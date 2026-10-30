"""Single same-seed folded Place comparison; read-only PDS export, no flow."""
from collections import Counter
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET

from run_c10_boot_placement import REPO, PDS, TOP, read, sha, write
from run_c10_folded_compute import ROOT, EVIDENCE
from analyze_c10_interconnect import cells, PREFIX
from analyze_c10_operand_placement import (sites, inside, categories, congestion_rows,
    overlap, place_accounting, timing_tables)
from summarize_c10_placement import parse

BASE=ROOT.parent/'capture_fanout_r1'


def compute_leaf_ff(vm):
    selected={};name=None;lines=[]
    with vm.open() as stream:
        for line in stream:
            match=re.match(r'^module\s+(\S+)',line)
            if match:
                raw=match[1]
                name=raw if raw=='P125AdaptiveCompute' or raw.startswith(('c10_folded_mac2','bbl_mac2_s8')) else None
                lines=[]
            if name:
                lines.append(line)
                if line.startswith('endmodule'):selected[name]=''.join(lines);name=None
    result={}
    def walk(module,prefix):
        text=selected[module]
        for cell in cells(text):
            if cell['kind'].startswith('GTP_DFF'):
                result[prefix+cell['instance'].lstrip('\\')]=cell['kind']
        for child,inst in re.findall(r'^\s+(\w+)\s+(\S+)\s*\(',text,re.M):
            if child in selected:walk(child,prefix+inst.lstrip('\\')+'/')
    walk('P125AdaptiveCompute',PREFIX)
    return result


def population(folder,vm):
    logic,macros=sites(folder);flops=compute_leaf_ff(vm)
    located={n:logic[n] for n in flops if n in logic}
    return {'logic':logic,'macros':macros,'flops':located,
        'coverage':{'compute_leaf_ff':len(flops),'located_compute_leaf_ff':len(located),
            'macro_instances':dict(Counter(m['kind'] for m in macros.values())),
            'macro_sites':{kind:len({m['xy'] for m in macros.values() if m['kind']==kind}) for kind in ['APM','DRM']}}}


def region(rects,pop):
    macros={n:m for n,m in pop['macros'].items() if inside(m['xy'],rects)}
    return {'macro_instances':dict(Counter(m['kind'] for m in macros.values())),
        'macro_sites':{kind:len({m['xy'] for m in macros.values() if m['kind']==kind}) for kind in ['APM','DRM']},
        'located_compute_ff':sum(any(inside(x,rects) for x in xy) for xy in pop['flops'].values()),
        'located_fold_cell_ff':sum('/fold_' in n and any(inside(x,rects) for x in xy) for n,xy in pop['flops'].items()),
        'macros':macros}


def main():
    global ROOT, EVIDENCE
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--reuse-export',action='store_true')
    ap.add_argument('--candidate',choices=['folded','k-replay'],default='folded')
    ap.add_argument('--recover-timeout-export',action='store_true',
        help='Validate already-written PCF/XML after the original 240s export timeout; never invokes PDS')
    args=ap.parse_args()
    if args.candidate=='k-replay':
        ROOT=BASE.parent/'k_replay_r1'
        EVIDENCE=REPO/'evidence/C10_K_REPLAY_SCREEN_20261030/r2'
    if args.recover_timeout_export and not args.reuse_export:
        ap.error('--recover-timeout-export requires --reuse-export')
    synth=ROOT/'soc_synth_initialized';prior=BASE/'soc_synth_initialized'
    result=read(ROOT/'placement_r1/RESULT.json')
    if result['status']!='PASS_PLACE_ONLY':raise RuntimeError('same-source Place must complete')
    settings=[];constraints=[]
    for root in [BASE,ROOT]:
        settings.append([l for l in (root/'placement_r1/place.tcl').read_text().splitlines() if l.startswith('set_option') and 'input_db_file' not in l])
        constraints.append({r['path']:r['sha256'] for r in read(root/'soc_synth_initialized/RESULT.json')['inputs'] if r['kind']=='constraint'})
    if settings[0]!=settings[1] or constraints[0]!=constraints[1] or not constraints[0]:raise RuntimeError('Place conditions differ')
    out=ROOT/'physical_review';out.mkdir(exist_ok=args.reuse_export)
    project=synth/'capacity_soc.pds';adf=synth/f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf'
    protected={str(p):sha(p) for p in [project,adf]}
    if sha(adf)!=result['placed_adf']['sha256']:raise RuntimeError('placed ADF identity')
    if args.recover_timeout_export:
        if (out/'EXPORT.json').exists():raise RuntimeError('original export result already exists')
        log=(out/'export.log').read_text(errors='replace')
        names=['placed_APM.pcf','placed_DRM.pcf','compute.pcf','dma.pcf','chain_writer.pcf']
        for name in names:
            if (not (out/name).is_file() or not (out/name).stat().st_size or
                    not re.search(r'Executing : generate_constraint -file [^\r\n]*'+re.escape(name)+r'[^\r\n]* successfully\.',log)):
                raise RuntimeError('incomplete original PCF export: '+name)
        reports=synth/'design_workspace/pnr_1/place/report_path_timing/report_db'
        validated=[]
        for corner in ('slow','fast'):
            for check in ('setup','hold','recovery','removal'):
                for infix in ('','path_'):
                    p=reports/('report_timing_'+corner+'_'+infix+check+'.db')
                    table=ET.parse(p).getroot().find('table')
                    if table is None or not table.findall('row') or not table.findall('./column_headers/data'):
                        raise RuntimeError('incomplete timing XML: '+str(p))
                    validated.append({'path':str(p),'bytes':p.stat().st_size,'sha256':sha(p)})
        if sha(Path(result['syn_adf']))!=result['syn_adf_sha256']:raise RuntimeError('SYN ADF changed')
        write(out/'EXPORT.json',{'status':'TIMEOUT_240S_OUTPUTS_RECOVERED_OFFLINE_NOT_CLEAN_TOOL_EXIT',
            'exit_code':None,'timed_out':True,'budget_seconds':240,'original_exec_session':8213,
            'error':'subprocess.TimeoutExpired in original PDS read-only export; wrapper exit1, raw log retained',
            'recovered_outputs_only':True,'new_pds_flow_started':False,
            'script_sha256':sha(out/'export.tcl'),'log_sha256':sha(out/'export.log'),
            'pcf':[{'path':str(out/name),'sha256':sha(out/name)} for name in names],
            'validated_timing_xml':validated,'placed_adf_sha256':sha(adf),
            'syn_adf_sha256':sha(Path(result['syn_adf'])),
            'limitation':'XML well-formedness and completed PCF commands establish readable saved outputs only. Original tool completion marker is absent. Original project pre-export SHA was not persisted; project hash protection below covers offline recovery only.'})
    if not args.reuse_export:
        exports=[('placed_APM.pcf','-dev_unit APM -detail'),('placed_DRM.pcf','-dev_unit DRM -detail'),
            ('compute.pcf','-logic -detail -module_inst g_npu.u_npu_endpoint/engine/shared/compute'),
            ('dma.pcf','-logic -detail -module_inst u_dma'),('chain_writer.pcf','-logic -detail -module_inst g_npu.u_npu_endpoint/engine/chain_writer')]
        script=out/'export.tcl'
        script.write_text('open_project {'+project.as_posix()+'}\nset_option max_threads 8\nopen_design -action place\n'+
            '\n'.join('generate_constraint -file {'+(out/name).as_posix()+'} '+flags for name,flags in exports)+
            '\nreport_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\nputs "FOLDED_READONLY_NO_FLOW_NO_SAVE"\nexit\n')
        start=time.monotonic()
        with (out/'export.log').open('wb') as stream:
            code=subprocess.run([str(PDS),'-file',str(script)],cwd=out,stdout=stream,stderr=subprocess.STDOUT,timeout=240).returncode
        write(out/'EXPORT.json',{'exit_code':code,'seconds':round(time.monotonic()-start,3),'script_sha256':sha(script),'log_sha256':sha(out/'export.log')})
    exported=read(out/'EXPORT.json')
    clean_export=(exported['exit_code']==0 and 'FOLDED_READONLY_NO_FLOW_NO_SAVE' in (out/'export.log').read_text(errors='replace'))
    recovered_export=exported.get('recovered_outputs_only',False)
    if recovered_export:
        for row in exported['pcf']+exported['validated_timing_xml']:
            if sha(Path(row['path']))!=row['sha256']:raise RuntimeError('recovered output changed: '+row['path'])
        if (sha(out/'export.log')!=exported['log_sha256'] or
                sha(out/'export.tcl')!=exported['script_sha256']):
            raise RuntimeError('original timed-out export evidence changed')
    if ((not clean_export and not recovered_export) or len(list(out.glob('*.pcf')))!=5
            or any(sha(Path(p))!=digest for p,digest in protected.items())):raise RuntimeError('read-only export not qualified')
    folders=[prior,synth];summaries=[parse(p/'prj_tasks/pnr_1/place_route/place.cgs') for p in folders]
    rows=[congestion_rows(p/'prj_tasks/pnr_1/place_route/place.cgs') for p in folders]
    pops=[population(folder,p/f'prj_tasks/syn_1/synthesize/{TOP}_syn.vm') for folder,p in zip([BASE/'read_only_physical_exports',out],folders)]
    anchors=[('baseline',r) for r in rows[0] if r['values']['Window'] in ['window1','window11','window27']]
    anchors += [('candidate',r) for r in sorted(rows[1],key=lambda r:float(r['values']['Congestion'].rstrip('%')),reverse=True)[:5]]
    regions=[{'anchor_design':name,'anchor':r,'baseline_exact_region':region(r['region'],pops[0]),'candidate_exact_region':region(r['region'],pops[1]),
        'overlapping_same_type_direction':[dict(other,region_iou=overlap(r['region'],other['region'])) for other in rows[1 if name=='baseline' else 0]
            if other['values']['Type']==r['values']['Type'] and other['values']['Direction']==r['values']['Direction'] and overlap(r['region'],other['region'])>0]}
        for name,r in anchors]
    for r in regions:
        r['compute_ff_net_change_same_region']=(r['candidate_exact_region']['located_compute_ff']-
            r['baseline_exact_region']['located_compute_ff'])
    reduction=100*(1-summaries[1]['worst_windows'][0]['congestion_percent']/summaries[0]['worst_windows'][0]['congestion_percent'])
    wire=[p['placement_metrics']['final_ep_fp']['wire_length_raw'] for p in summaries]
    gain=(reduction>=20 and wire[1]<=wire[0]*1.03 and summaries[1]['windows_over_100_percent']<=summaries[0]['windows_over_100_percent']*1.05
        and len(summaries[1]['windows_over_200_percent'])<=len(summaries[0]['windows_over_200_percent']))
    record={'scope':'PLACEMENT_ESTIMATE_NOT_ROUTE_STA','baseline':summaries[0],'candidate':summaries[1],
        'export_run_status':exported.get('status','CLEAN_READONLY_EXPORT'),
        'worst_reduction_percent':round(reduction,4),'wirelength_change_percent':round(100*(wire[1]/wire[0]-1),4),
        'same_place_options':settings[0],'same_constraint_hashes':constraints[0],
        'physical_place_accounting':{n:place_accounting(p) for n,p in zip(['baseline','candidate'],folders)},
        'congestion_categories':{n:categories(r) for n,r in zip(['baseline','candidate'],rows)},
        'compute_leaf_and_macro_coverage':{n:p['coverage'] for n,p in zip(['baseline','candidate'],pops)},
        'fixed_coordinate_regions':regions,'physical_screen_gain':gain,
        'decision':'REVIEW_TIMING_FOR_ONE_BOUNDED_ROUTE' if gain else 'REJECT_NO_SYSTEMIC_PHYSICAL_GAIN_NO_ROUTE',
        'limits':'Overlapping/variable CGS windows not summed; macro x/y site counts distinct from primitives. Fold-cell FF counts include replacement state, not just net-new FF; compare same-region deltas separately. No geometric wire estimate substitutes for Router or STA.',
        'protected_hashes_unchanged':protected}
    write(EVIDENCE/'PLACEMENT_COMPARISON.json',record)
    parent=read(REPO/'evidence/C10_OPERAND_GROUPS_20261029/PLACED_TIMING.json')['runs']['parent']
    write(EVIDENCE/'PLACED_TIMING.json',{'scope':'COARSE_PLACED_DELAY_NOT_ROUTED_STA','baseline':parent,'baseline_reused':True,
        'export_run_status':exported.get('status','CLEAN_READONLY_EXPORT'),'candidate':timing_tables(synth)})
    shutil.copy2(out/'EXPORT.json',EVIDENCE/'PHYSICAL_EXPORT_RESULT.json')
    for p in [ROOT/'placement_r1/RESULT.json',synth/'prj_tasks/pnr_1/place_route/place.cgs',synth/'prj_tasks/pnr_1/place_route/run_place.log']:
        shutil.copy2(p,EVIDENCE/('PLACEMENT_RESULT.json' if p.name=='RESULT.json' else p.name))
    artifacts=[p for p in out.iterdir() if p.is_file()]+[project,adf]
    for folder in [synth/'prj_tasks/pnr_1/place_route',synth/'prj_tasks/pnr_1/device_map']:
        artifacts.extend(p for p in folder.iterdir() if p.is_file())
    write(EVIDENCE/'PHYSICAL_ARTIFACTS.json',{'artifacts':[{'path':str(p),'bytes':p.stat().st_size,'sha256':sha(p)} for p in sorted(set(artifacts))]})
    print(json.dumps({k:record[k] for k in ['decision','worst_reduction_percent','wirelength_change_percent']}),flush=True)


if __name__=='__main__':main()
