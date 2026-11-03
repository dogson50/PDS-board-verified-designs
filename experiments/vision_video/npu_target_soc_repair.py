"""Isolated TILE4 mapping and equivalent bank-address timing repair build."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import shutil
import xml.etree.ElementTree as ET

import npu_target_mirror_repair as repair
import npu_target_agu_repair as agu
import prepare_npu_target as target

OUT=repair.OUT/'soc_parallel_agu_r3'
TOP='d750_b044_lcd_touch_integration'
PDS='A:/pango/PDS_2025.2-ads/bin/pds_shell.exe'


def save(value):
    previous=target.read(OUT/'STATUS.json') if (OUT/'STATUS.json').exists() else {}
    previous.update(value)
    target.write(OUT/'STATUS.json',previous)


def run(label,script,budget):
    base=label;attempt=1
    while (OUT/(label+'.log')).exists():
        attempt+=1;label=base+'_r'+str(attempt)
    path=OUT/(label+'.tcl');path.write_text(script,'utf-8')
    with (OUT/(label+'.log')).open('wb') as log:
        proc=subprocess.run([PDS,'-file',str(path)],stdout=log,stderr=subprocess.STDOUT,timeout=budget,cwd=OUT)
    text=(OUT/(label+'.log')).read_text(errors='replace')
    if proc.returncode or re.search(r'(?m)^E:',text):
        save(dict(status='FAIL_'+label.upper(),exit_code=proc.returncode,log=str(OUT/(label+'.log'))))
        raise RuntimeError('PDS failure, original log retained: '+label)
    print('PASS_PDS',label,flush=True)
    return text


def prepare():
    OUT.mkdir(exist_ok=False)
    roms=target.read(repair.FROZEN/'MANIFEST.json')['rom_inputs']
    for item in roms:
        dest=OUT/item['relative_path'];dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(item['path'],dest)
        if target.sha(dest)!=item['sha256']:
            raise RuntimeError('changed required initialization input: '+str(dest))
    original=(repair.FROZEN/'synth.tcl').read_text('utf-8-sig')
    script=re.sub(r'create_project \{[^}]+\}','create_project {'+(OUT/'capacity_soc.pds').as_posix()+'}',original,count=1)
    old=(repair.FROZEN/'source/p125_ingress_mirrors.sv').as_posix()
    script=script.replace(old,(repair.OUT/'p125_ingress_mirrors.sv').as_posix())
    qualified=target.read(agu.OUT/'RESULT.json')
    if qualified['source_sha256']!=target.sha(agu.OUT/'vision_rowtile_core.sv'):
        raise RuntimeError('AGU source changed after equivalence test')
    old_agu=(repair.FROZEN/'source/vision_rowtile_core.sv').as_posix()
    if script.count(old_agu)!=1:
        raise RuntimeError('frozen AGU source not uniquely selected')
    script=script.replace(old_agu,(agu.OUT/'vision_rowtile_core.sv').as_posix())
    (OUT/'synth.tcl').write_text(script,'utf-8')
    target.write(OUT/'MANIFEST.json',dict(parent_manifest=str(repair.FROZEN/'MANIFEST.json'),
        frozen_pass_reused=True,delta_file=str(repair.OUT/'p125_ingress_mirrors.sv'),
        delta_sha256=target.sha(repair.OUT/'p125_ingress_mirrors.sv'),
        address_delta_file=str(agu.OUT/'vision_rowtile_core.sv'),
        address_delta_sha256=qualified['source_sha256'],address_equivalence=qualified,
        rom_inputs=roms,
        synth_script_sha256=target.sha(OUT/'synth.tcl'),cpu_hz=125000000,npu_hz=50000000,
        affected_scope='TILE4 parity-tail physicalRAM mapping and equivalent parallel bank address selection;unchanged graph/latency/ports/clocks/ROM/pins',
        directed_log=str(repair.OUT/'fixed_test.stdout'),module_mapping=str(repair.OUT/'MAPPED.json')))
    save(dict(status='PREPARED_TWO_LOCAL_DELTAS'))


def synth():
    import sys
    sys.path.insert(0,str(target.HERE.parent/'vision_closure'))
    from implementation import no_other_heavy
    no_other_heavy()
    save(dict(status='RUNNING_SYNTH'))
    script=(OUT/'synth.tcl').read_text('utf-8')
    text=run('synth',script,1500)
    if 'Cannot open specified data file' in text:
        save(dict(status='FAIL_SYNTH_INIT_INPUT'))
        raise RuntimeError('required initialization input was not read')
    vm=OUT/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm')
    net=vm.read_text('utf-8-sig')
    block=net[net.index('module p125_rgb_mirror_packets_1'):]
    block=block[:block.index('endmodule')]
    widths=re.findall(r'\.DATA_WIDTH_A\((\d+)\)',block)
    if '72' in widths:
        raise RuntimeError('SoC unexpectedly restored shared72bit tail')
    audit_boot(vm)
    save(dict(status='PASS_SYNTH_MAPPING',vm=str(vm),vm_sha256=target.sha(vm),tile_ram_widths=widths))


def mapped_constraints():
    sys.path.insert(0,str(target.HERE.parent/'vision_closure'))
    from scf_generate import primitives
    vm=OUT/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm')
    leaf=primitives(vm)
    source=repair.FROZEN/'timing_repair_r1/constraints/exact_synth_repair.scf'
    changes={}
    def translate(match):
        names=match.group(1).split()
        if not any('/mem' in p for p in names):
            return match.group()
        prefixes={p.split('/mem')[0] for p in names}
        if len(prefixes)!=1:
            raise RuntimeError('mixed payload boundary')
        prefix=prefixes.pop()
        actual=[p for p,k in leaf if p.startswith(prefix+'/mem') and k.startswith(('GTP_RAM','GTP_DRM'))]
        if not actual:
            raise RuntimeError('missing current payload RAM: '+prefix)
        changes[prefix]=dict(old=len(names),new=len(actual))
        return '[get_cells {'+' '.join(actual)+'}]'
    text=re.sub(r'\[get_cells \{([^}]+)\}\]',translate,source.read_text('utf-8'))
    folder=OUT/'constraints';folder.mkdir(exist_ok=True)
    scf=folder/'exact_synth.scf'
    scf.write_text(text,'utf-8')
    check=OUT/'prj_tasks/pnr_1/device_map/constraint_check.ccr'
    if check.exists():
        shutil.copy2(check,OUT/'map_original_alias_failure.ccr')
    manifest=target.read(OUT/'MANIFEST.json')
    manifest.update(mapped_scf=str(scf),mapped_scf_sha256=target.sha(scf),payload_alias_changes=changes)
    target.write(OUT/'MANIFEST.json',manifest)
    save(dict(status='PASS_SYNTH_MAPPING',vm=str(vm),vm_sha256=target.sha(vm)))
    print('CURRENT_PAYLOAD_NAMES',changes,flush=True)


def route_reuse_place():
    if target.read(OUT/'STATUS.json')['status']!='PASS_DEV_MAP':
        raise RuntimeError('new initialized Device Map required')
    original=repair.OUT/'soc'
    def topology(path):
        text=path.read_text('utf-8-sig')
        match=re.search(r'(?ms)^module soc_boot_sram\s.*?^endmodule',text)
        if not match:
            raise RuntimeError('missing Boot module for layout compatibility')
        boot=re.sub(r"\.INIT_[0-9A-F]{2}\([^)]*\)",'.INIT_DATA_REMOVED()',match.group())
        text=text[:match.start()]+boot+text[match.end():]
        # PDS re-encrypts the unchanged vendor simulation models on each export.
        text=re.sub(r'(?s)`pragma protect begin_protected.*?`pragma protect end_protected',
            'OPAQUE_VENDOR_MODEL',text)
        return re.sub(r'\s+','',re.sub(r'(?m)//[^\n]*','',text))
    vm='prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm'
    if topology(original/vm)!=topology(OUT/vm):
        raise RuntimeError('initialized topology differs; run normal Place')
    inputs=lambda root:[s for s in (root/'synth.tcl').read_text('utf-8').splitlines() if s.startswith('add_design ')]
    if inputs(original)!=inputs(OUT):
        raise RuntimeError('vendor/design inputs changed; do not reuse placement')
    placed=original/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf')
    mapped=OUT/('prj_tasks/pnr_1/device_map/'+TOP+'_map.adf')
    manifest=target.read(OUT/'MANIFEST.json')
    manifest['placement_reuse']=dict(path=str(placed),sha256=target.sha(placed),
        compatibility='All visible synthesized topology and non-Boot INIT identical;same frozen vendor/design input commands. Randomly re-encrypted vendor simulation models excluded from text comparison;native Router must validate placement compatibility',
        original_vm_sha256=target.sha(original/vm),new_vm_sha256=target.sha(OUT/vm))
    target.write(OUT/'MANIFEST.json',manifest)
    save(dict(status='RUNNING_ROUTE_REUSE_PLACE'))
    run('route_reuse_place','open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'+
        'set_option max_threads 16\nset_option -options {route_mode normal slack_weight 80 optimize_routing_recovery true} '+
        '[get_actions route -of_objects [get_tasks pnr_1]]\nroute -force_to_run -input_db_file {'+mapped.as_posix()+'} '+
        '-input_place_db_file {'+placed.as_posix()+'}\nsave_project\nexit\n',1860)
    log=(OUT/'prj_tasks/pnr_1/place_route/run_route.log').read_text(errors='replace')
    success=re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)',log)
    if not success or success[-1][0]!=success[-1][1]:
        raise RuntimeError('initialized route not complete')
    save(dict(status='PASS_ROUTE',placement='Reused exact compatible Seed5/decon1 placement,not a new Place run'))


def physical(stage):
    project=OUT/'capacity_soc.pds'
    previous=target.read(OUT/'STATUS.json')
    expected={'dev_map':'PASS_SYNTH_MAPPING','place':'PASS_DEV_MAP','route':'PASS_PLACE','route_optimize':'PASS_ROUTE'}
    setup_recovery=False
    if stage=='dev_map' and previous['status'].startswith('FAIL_DEV_MAP'):
        failed=Path(previous['log']).read_text(errors='replace')
        setup_recovery='Process "Device Map" started.' not in failed
    if stage=='route' and previous['status']=='FAIL_ROUTE':
        setup_recovery='Flow-0011: Input adf file is not found' in Path(previous['log']).read_text(errors='replace')
    if previous['status']!=expected[stage] and not setup_recovery:
        raise RuntimeError('physical stage dependency: '+previous['status'])
    script='open_project {'+project.as_posix()+'}\nset_option max_threads 16\n'
    if stage=='dev_map':
        scf=repair.FROZEN/'timing_repair_r1/constraints/exact_synth_repair.scf'
        constraints={str((OUT/v.get('file')).resolve()) for group in ET.parse(project).getroot().findall('members')
            if group.get('category') in ['cons_set','pnr_cons_set'] for v in group.iter('item') if v.get('file')}
        if (OUT/'constraints/exact_synth.scf').exists():
            if str(scf.resolve()) in constraints:
                script+='remove_constraint {'+scf.as_posix()+'}\n'
            scf=OUT/'constraints/exact_synth.scf'
        if str(scf.resolve()) not in constraints:
            script+='add_constraint {'+scf.as_posix()+'}\n'
    script+='''set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal slack_weight 80 optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 0 fix_hold_violation_threshold_for_clk_tree 0} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
'''
    minutes={'dev_map':5,'place':15,'route':30,'route_optimize':15}[stage]
    if stage=='dev_map' and (OUT/'constraints/exact_synth.scf').exists():
        adf=OUT/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.adf')
        script+='set code [catch {dev_map -force_to_run -input_db_file {'+adf.as_posix()+'}} message]\n'
    elif stage=='route':
        mapped=OUT/('prj_tasks/pnr_1/device_map/'+TOP+'_map.adf')
        placed=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf')
        script+='set code [catch {route -force_to_run -input_db_file {'+mapped.as_posix()+'} -input_place_db_file {'+placed.as_posix()+'}} message]\n'
    elif stage=='route_optimize':
        routed=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_route.adf')
        script+='set code [catch {route_optimize -force_to_run -input_db_file {'+routed.as_posix()+'}} message]\n'
    else:
        script+='launch_tasks [get_tasks pnr_1] -to_action '+stage+'\n'
        script+='set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action '+stage+' -timeout '+str(minutes)+'} message]\n'
    script+='if {$code} {catch {stop_flow -all};save_project;exit 2}\nsave_project\nexit\n'
    save(dict(status='RUNNING_'+stage.upper()))
    label=stage
    attempt=1
    while (OUT/(label+'.log')).exists():
        attempt+=1
        label=stage+'_r'+str(attempt)
    text=run(label,script,minutes*60+60)
    if stage=='dev_map':
        check=OUT/'prj_tasks/pnr_1/device_map/constraint_check.ccr'
        summary=[line for line in check.read_text(errors='replace').splitlines() if 'Found ' in line]
        print('CONSTRAINTS',summary,flush=True)
        if any(re.search(r'Found [1-9]|[1-9]\d* critical warning|[1-9]\d* warning',v) for v in summary):
            raise RuntimeError('changed constraint endpoints; inspect map check')
    if stage=='route':
        log=(OUT/'prj_tasks/pnr_1/place_route/run_route.log').read_text(errors='replace')
        success=re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)',log)
        if not success or success[-1][0]!=success[-1][1]:
            raise RuntimeError('route not complete')
    save(dict(status='PASS_'+stage.upper()))


def sta():
    status=target.read(OUT/'STATUS.json')
    entry_recovery=status['status']=='FAIL_EXPORT' and 'COMPILE adf file is not found' in Path(status['log']).read_text(errors='replace')
    if status['status']!='PASS_ROUTE_OPTIMIZE' and not entry_recovery:
        raise RuntimeError('STA requires completed route and hold optimization')
    entry='open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'
    # Explicit dev_map inputs confuse the export command's compile-DB lookup.
    entry+=''.join('set_option -options {input_db_file {}} [get_actions '+stage+
        ' -of_objects [get_tasks pnr_1]]\n' for stage in ['dev_map','place','route_optimize'])
    entry+='set_option -options {input_db_file {} input_place_db_file {}} [get_actions route -of_objects [get_tasks pnr_1]]\n'
    entry+='open_design -action route_optimize\n'
    export=OUT/'effective.fdc'
    log=run('export',entry+'export_timing_constraint -file {'+export.as_posix()+'}\n'+
        'get_pins {*shared_reads/clients*.response_cdc/u_fifo/*/CLK}\n'+
        'get_pins {*shared_reads/clients*.response_cdc/u_fifo/*sync1*/D}\nexit\n',180)
    selected=[]
    for line in export.read_text('utf-8-sig').splitlines():
        command=re.sub(r'\s+',' ',line.lstrip('#')).strip()
        if command.startswith(('set_max_delay ','set_max_skew ','set_false_path ')) and any(
            stem in command for stem in ['u_gmii_packet_cdc/overrun_sync','clients[4].response_cdc/u_fifo/',
                'u_video_diag/','u_video_lease/','u_detection_osd/']):
            selected.append(command)
    pins=sorted(set(re.findall(r'\bt:([^\s]+)',log)))
    for client in [2,3]:
        prefix='g_npu.u_npu_endpoint/shared_reads/clients['+str(client)+'].response_cdc/u_fifo/'
        for stem,first in [('wr','wr_gray_rd_sync1'),('rd','rd_gray_wr_sync1')]:
            sources=[p for p in pins if p.startswith((prefix+stem+'_gray[',prefix+stem+'_bin[')) and p.endswith('/CLK')]
            sinks=[p for p in pins if p.startswith(prefix+first+'[') and p.endswith('/D')]
            if not sources or not sinks:
                raise RuntimeError('missing inactive pointer boundary: '+prefix+stem)
            for command in ['set_max_delay -datapath_only 4.0','set_max_skew 4.0','set_false_path -hold']:
                selected.append(command+' -from [get_pins {'+' '.join(sources)+'}] -to [get_pins {'+' '.join(sinks)+'}]')
    extra=OUT/'constraints/routed_extra.fdc'
    extra.write_text('\n'.join(selected)+'\n','utf-8')
    boundaries=[repair.FROZEN/'constraints'/v for v in ['cdc_boundaries.fdc','irq_boundary.fdc','rearm_boundary.fdc']]+[extra]
    script=entry+''.join('source {'+p.as_posix()+'}\n' for p in boundaries)+\
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\nputs "TARGET_STA_COMPLETE"\nexit\n'
    log=run('sta',script,420)
    if 'TARGET_STA_COMPLETE' not in log:
        raise RuntimeError('STA report incomplete')
    sourced=log[log.index('Executing : source '+boundaries[0].as_posix()):]
    errors=[line for line in sourced.splitlines() if line.startswith(('E:','C:'))
        and 'STA-3009: The clock clk_25M is not connected' not in line]
    if errors:
        raise RuntimeError('routed constraint source failed: '+str(errors[:8]))
    analyze_sta()


def analyze_sta():
    sys.path.insert(0,str(target.HERE.parent/'vision_closure'))
    import timing
    timing.extract(OUT/'design_workspace','route_optimize',OUT/'TIMING.json')
    result=target.read(OUT/'TIMING.json')
    if any(result['failing_clock_pairs'].values()):
        save(dict(status='FAIL_STA',timing=str(OUT/'TIMING.json')))
        raise RuntimeError('actual routed timing failed')
    expected={color+'_out['+str(bit)+']' for color in 'rgb' for bit in range(8)}|{'de_out','hs_out','vs_out'}
    checks={};root=Path(result['database_root'])
    for corner in ['slow','fast']:
        for check in ['setup','hold']:
            rows=[r for t in timing.tables(root/('report_timing_'+corner+'_path_'+check+'.db')) for r in t['rows'] if r.get('End Point') in expected]
            if len(rows)!=27 or {r['End Point'] for r in rows}!=expected or any(
                r['Launch Clock']!='pix_clk' or r['Capture Clock']!='hdmi_pix_pad' or r['Exception'] or
                abs(float(r['Requirement'])-6.734)>.002 or float(r['Slack'])<0 for r in rows):
                raise RuntimeError('HDMI27 timing coverage failed: '+corner+'/'+check)
            checks[corner+'/'+check]=min(float(r['Slack']) for r in rows)
    from pin_repair import audit_reported_constraints
    inactive=tuple('g_npu.u_npu_endpoint/shared_reads/clients['+str(i)+'].response_cdc/u_fifo' for i in [2,3,4])
    coverage=audit_reported_constraints(root,extra_skew_ns=(8.0,8.0),extra_pointer_only=inactive)
    target.write(OUT/'CDC_COVERAGE.json',coverage)
    target.write(OUT/'HDMI.json',dict(endpoints=27,checks=checks))
    save(dict(status='PASS_STA',timing=str(OUT/'TIMING.json'),hdmi27x4=checks))


def optimizer_options():
    run('optimizer_options','open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'+
        'help route_optimize\nreport_option [get_actions route_optimize -of_objects [get_tasks pnr_1]]\nexit\n',90)


def routed_netlist():
    if target.read(OUT/'STATUS.json')['status'] not in ['PASS_STA','FAIL_STA']:
        raise RuntimeError('requires completed actual routed STA')
    adf=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_pnr.adf')
    run('routed_netlist','open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'+
        'gen_netlist -of_flow pnr_1 -force_to_run -input_db_file {'+adf.as_posix()+'} '+
        '-func_sim_only -sdf_annotate FALSE\nexit\n',300)
    audit_routed_boot()


def audit_routed_boot():
    mapped=OUT/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm')
    routed=OUT/('prj_tasks/pnr_1/generate_netlist/'+TOP+'_sim.v')
    def planes(path,flat):
        text=path.read_text('utf-8-sig')
        if not flat:
            text=re.search(r'(?ms)^module soc_boot_sram\s.*?^endmodule',text).group()
        result={}
        pattern=r'\b(?:GTP_DRM\w+|V_DRM36K_E1)\s*(?:/\*.*?\*/\s*)?#\((.*?)\)\s+(\S+)\s*\('
        for match in re.finditer(pattern,text,re.S):
            params,name=match.groups()
            if flat:
                member=re.search(r'/u_boot_sram/(mem_[id]_[^/]+)/',name)
                if not member:
                    continue
                name=member.group(1)
            init={k:(int(width),int(digits,2 if base=='b' else 16)) for k,width,base,digits in
                re.findall(r"\.(INIT_[0-9A-F]{2})\((\d+)'([bh])([01a-fA-F0-9]+)\)",params)}
            result[name]=init
        return result
    expected,actual=planes(mapped,False),planes(routed,True)
    differences=[dict(instance=name,parameter=key,
        expected=expected[name].get(key),actual=actual.get(name,{}).get(key))
        for name in expected for key in expected[name]
        if expected[name][key]!=actual.get(name,{}).get(key)]
    passed=len(expected)==len(actual)==48 and not differences and all(len(v)==128 for v in actual.values())
    result=dict(status='PASS_ROUTED_BOOT_INIT' if passed else 'FAIL_ROUTED_BOOT_INIT',
        mapped_sha256=target.sha(mapped),routed_sha256=target.sha(routed),
        primitive_count=len(actual),different_planes=len(differences),first_difference=differences[:1])
    target.write(OUT/'ROUTED_BOOT_INIT.json',result)
    if not passed:
        save(dict(status='FAIL_ROUTED_BOOT_INIT'))
        raise RuntimeError('Routed Boot INIT differs from qualified synthesis; preserve and rebuild placement')
    print('PASS_ROUTED_BOOT_INIT',flush=True)


def fresh_place():
    status=target.read(OUT/'STATUS.json')
    disabled_entry=status['status'].startswith('FAIL_FRESH_PLACE') and 'CommandPub-0012' in Path(status['log']).read_text(errors='replace')
    if status['status']!='FAIL_ROUTED_BOOT_INIT' and not disabled_entry:
        raise RuntimeError('fresh placement requires measured routed INIT failure')
    archive=OUT/'milestones/reused_place_zero_boot'
    if not disabled_entry:
        archive.mkdir(parents=True,exist_ok=True)
        for name in ['prj_tasks/pnr_1','design_workspace/pnr_1']:
            shutil.copytree('\\\\?\\'+str((OUT/name).resolve()),
                '\\\\?\\'+str((archive/name).resolve()),dirs_exist_ok=True)
        for name in ['capacity_soc.pds','STATUS.json','TIMING.json','HDMI.json','CDC_COVERAGE.json','ROUTED_BOOT_INIT.json']:
            shutil.copy2(OUT/name,archive/name)
    mapped=OUT/('prj_tasks/pnr_1/device_map/'+TOP+'_map.adf')
    save(dict(status='RUNNING_FRESH_INITIALIZED_PLACE',rejected_placement=str(archive)))
    run('fresh_place','open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'+
        'set_option max_threads 16\n'+
        'set_option -options {input_db_file {} input_place_db_file {}} [get_actions route -of_objects [get_tasks pnr_1]]\n'+
        ''.join('set_option -options {input_db_file {}} [get_actions '+stage+' -of_objects [get_tasks pnr_1]]\n'
            for stage in ['route_optimize','gen_netlist','gen_bit_stream'])+
        'set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]\n'+
        'place -force_to_run -input_db_file {'+mapped.as_posix()+'}\nsave_project\nexit\n',960)
    save(dict(status='PASS_PLACE',placement='Fresh Seed5/decon1 from initialized mapped DB; old zero-INIT placement rejected'))
    manifest=target.read(OUT/'MANIFEST.json')
    manifest['rejected_placement_reuse']=manifest.pop('placement_reuse',None)
    manifest['placement']=dict(path=str(OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf')),
        qualification='Fresh Seed5/decon1 from initialized mapped DB; no reuse of zero-INIT placement')
    target.write(OUT/'MANIFEST.json',manifest)


def audit_boot(vm):
    image=OUT/'snapshot/source/soc/boot_image.memh'
    command=[sys.executable,'-B',str(target.HERE.parents[1]/'tools/audit_c10_boot_init.py'),
        '--netlist',str(vm),'--image',str(image),'--check-lanes','--out',str(OUT/'BOOT_INIT.json')]
    proc=subprocess.run(command,capture_output=True,timeout=120)
    (OUT/'boot.stdout').write_bytes(proc.stdout);(OUT/'boot.stderr').write_bytes(proc.stderr)
    if proc.returncode:
        save(dict(status='FAIL_SYNTH_BOOT_INIT'))
        raise RuntimeError('new synthesis Boot INIT failed before physical implementation')


def hold_setup_repair():
    if target.read(OUT/'STATUS.json')['status']!='FAIL_STA':
        raise RuntimeError('requires the measured post-hold setup failure')
    archive=OUT/'milestones/hold_guardband100_50'
    archive.mkdir(parents=True,exist_ok=False)
    shutil.copytree(OUT/'prj_tasks/pnr_1',archive/'pnr_1')
    for name in ['STATUS.json','TIMING.json','sta.log','capacity_soc.pds']:
        shutil.copy2(OUT/name,archive/name)
    routed=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_route.adf')
    save(dict(status='RUNNING_HOLD_SETUP_REPAIR',previous_hold_evidence=str(archive),
        reason='Pre-hold Route WNS+138ps;100/50ps extra hold margins caused DDR setup-24ps;remove only optional margins'))
    run('hold_setup_repair','open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'+
        'set_option max_threads 16\nroute_optimize -force_to_run -input_db_file {'+routed.as_posix()+'} '+
        '-fix_hold_violation_in_route TRUE -fix_hold_violation_threshold_for_clock_path_cross_srb 0 '+
        '-fix_hold_violation_threshold_for_clk_tree 0\nsave_project\nexit\n',600)
    save(dict(status='PASS_ROUTE_OPTIMIZE',hold_extra_margin_ps=[0,0]))


def setup_route_repair():
    status=target.read(OUT/'STATUS.json')
    option_rejected=status['status'].startswith('FAIL_SETUP_ROUTE_REPAIR') and any(message in
        Path(status['log']).read_text(errors='replace') for message in ["legal value range is '10 ~ 99'",'CommandPub-0012'])
    if status['status']!='FAIL_STA' and not option_rejected:
        raise RuntimeError('requires measured setup failure')
    timing=target.read(OUT/'TIMING.json')
    worst=timing['worst_paths']['slow/setup']['npu_clk_50/npu_clk_50']
    if 'stride2_copy' not in worst['Start Point'] or '/line_bank[' not in worst['End Point']:
        raise RuntimeError('not the measured route-dominated line-address path')
    archive=OUT/'milestones/setup_fail_r1'
    if not option_rejected:
        archive.mkdir(parents=True,exist_ok=False)
        for name in ['prj_tasks/pnr_1','design_workspace/pnr_1']:
            shutil.copytree('\\\\?\\'+str((OUT/name).resolve()),'\\\\?\\'+str((archive/name).resolve()))
        for name in ['capacity_soc.pds','STATUS.json','TIMING.json','ROUTED_BOOT_INIT.json']:
            shutil.copy2(OUT/name,archive/name)
    mapped=OUT/('prj_tasks/pnr_1/device_map/'+TOP+'_map.adf')
    placed=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf')
    manifest=target.read(OUT/'MANIFEST.json')
    manifest['timing_route_repair']=dict(reason=worst,slack_weight_before=80,slack_weight_after=99,
        placement_sha256=target.sha(placed),seed=5,clock_changes=False,one_bounded_attempt=True,
        previous_evidence=str(archive))
    target.write(OUT/'MANIFEST.json',manifest)
    save(dict(status='RUNNING_SETUP_ROUTE_REPAIR'))
    run('setup_route_repair','open_project {'+(OUT/'capacity_soc.pds').as_posix()+'}\n'+
        'set_option max_threads 16\n'+
        ''.join('set_option -options {input_db_file {}} [get_actions '+stage+' -of_objects [get_tasks pnr_1]]\n'
            for stage in ['route_optimize','gen_netlist','gen_bit_stream'])+
        'set_option -options {route_mode normal slack_weight 99 optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]\n'+
        'route -force_to_run -input_db_file {'+mapped.as_posix()+'} -input_place_db_file {'+placed.as_posix()+'}\nsave_project\nexit\n',1860)
    log=(OUT/'prj_tasks/pnr_1/place_route/run_route.log').read_text(errors='replace')
    success=re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)',log)
    if not success or success[-1][0]!=success[-1][1]:
        raise RuntimeError('timing repair route incomplete')
    save(dict(status='PASS_ROUTE',timing_repair='Same initialized placement;slack_weight99,STA pending'))


def bitstream():
    if target.read(OUT/'STATUS.json')['status']!='PASS_STA':
        raise RuntimeError('bitstream requires own routed STA')
    if target.read(OUT/'ROUTED_BOOT_INIT.json')['status']!='PASS_ROUTED_BOOT_INIT':
        raise RuntimeError('bitstream requires actual routed Boot INIT')
    def pins(path):
        result={}
        for line in path.read_text('utf-8-sig').splitlines():
            fields=line.split('|')
            if len(fields)==7 and fields[4]:
                result[fields[4]]=(fields[0],fields[2],fields[6])
        return result
    name=TOP+'_prr_route_optimize.prt'
    current=pins(OUT/'prj_tasks/pnr_1/place_route'/name)
    frozen=pins(repair.FROZEN/'timing_repair_r1/prj_tasks/pnr_1/place_route'/name)
    if len(current)!=153 or current!=frozen:
        raise RuntimeError('153 pad/bank bindings changed')
    boot=target.read(OUT/'BOOT_INIT.json')
    if not boot['used_word_plane_match']:
        raise RuntimeError('no qualified synthesis Boot INIT')
    project=OUT/'capacity_soc.pds'
    part=ET.parse(project).find('.//part').attrib
    if part!=dict(family='Logos2',device='PG2L200H',speedgrade='-6',package='FBB676'):
        raise RuntimeError('part mismatch')
    adf=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_pnr.adf')
    digest=target.sha(adf)
    log=run('bitstream','open_project {'+project.as_posix()+'}\n'+
        'gen_bit_stream -of_flow pnr_1 -input_db_file {'+adf.as_posix()+'} '+
        '-create_bit_file TRUE -write_drm_data TRUE -disable_cyclic_redundancy_checking FALSE\n'+
        'puts "TARGET_BITGEN_COMPLETE"\nexit\n',600)
    bits=list((OUT/'prj_tasks/pnr_1/generate_bitstream').glob('*.sbit'))
    if len(bits)!=1 or 'Generating Programming File done.' not in log or 'TARGET_BITGEN_COMPLETE' not in log or target.sha(adf)!=digest:
        raise RuntimeError('bitgen incomplete or changed ADF')
    manifest=target.read(OUT/'MANIFEST.json')
    if 'placement_reuse' in manifest:
        manifest['rejected_placement_reuse']=manifest.pop('placement_reuse')
    placed=OUT/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf')
    manifest['placement']=dict(path=str(placed),sha256=target.sha(placed),
        qualification='Fresh Seed5/decon1 from initialized mapped DB; old zero-INIT layout archived and rejected')
    manifest.update(qualified_status='PASS_ROUTED_STA_BOOT_PINS_BITSTREAM_NOT_BOARD',
        adf_sha256=digest,bitstream=str(bits[0]),bitstream_sha256=target.sha(bits[0]),
        boot_init=str(OUT/'BOOT_INIT.json'),timing=str(OUT/'TIMING.json'),pin_count=153)
    target.write(OUT/'MANIFEST.json',manifest)
    save(dict(status='PASS_BITSTREAM_NOT_BOARD',bitstream_sha256=manifest['bitstream_sha256']))
    print('PASS_BITSTREAM_NOT_BOARD',manifest['bitstream_sha256'],flush=True)


def implement():
    mapped_constraints()
    for stage in ['dev_map','place','route','route_optimize']:
        physical(stage)
    sta()
    routed_netlist()
    bitstream()


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['prepare','synth','implement','mapped_constraints','dev_map','place','route','route_reuse_place','route_optimize','sta','analyze_sta','optimizer_options','routed_netlist','audit_routed_boot','fresh_place','hold_setup_repair','setup_route_repair','bitstream'])
    action=parser.parse_args().action
    if action in ['prepare','synth','implement','mapped_constraints','sta','analyze_sta','optimizer_options','routed_netlist','audit_routed_boot','fresh_place','hold_setup_repair','setup_route_repair','route_reuse_place','bitstream']:
        globals()[action]()
    else:
        physical(action)
