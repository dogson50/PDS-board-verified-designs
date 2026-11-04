"""Matched S44 DMA synthesis and immutable S42-derived full74 checks."""
import argparse,json,re,shutil,subprocess,sys
from pathlib import Path
import dma_qos_optimize as q
import npu_cpu_plan_stage1 as p

TOP='s44_transport_top'

def synth(v):
    d,m=q.verify(v)
    if v!='baseline':assert q.read(d/'PROTOCOL_RESULT.json')['passed']
    dest=d/'synthesis';dest.mkdir(exist_ok=False);(dest/'rtl').mkdir();(dest/'build').mkdir()
    names=[n for n in q.NAMES if n not in ['shared_dma_fixture.sv','axi32_async_cdc.v','axi_cdc_channel.sv']]
    for name in names:shutil.copyfile(d/'rtl'/name,dest/'rtl'/(Path(name).stem+'.sv'))
    raw=(q.OUT/'baseline/rtl/DMA4DDR_ctrl_v1.sv').read_text();start=raw.index('module DMA4DDR_ctrl_v1#(');end=raw.index(');',start)+2
    wrapper=raw[start:end].replace('module DMA4DDR_ctrl_v1#(',f'module {TOP}#(',1)+'''
 DMA4DDR_ctrl_v1 #(.ENABLE_NPU(1),.ENABLE_VSYNC(1),
  .ENABLE_W0(1),.ENABLE_W3(0),.ENABLE_R0(1),.ENABLE_R1(0),.ENABLE_R4(0),
  .W0_DATAWIDTH(32),.W0_XSIZE(1280),.W0_XSTRIDE(1280),.W0_YSIZE(720),.W0_XDIV(2),.W0_BUFSIZE(3),.W0_BASEADDR(0),
  .R0_DATAWIDTH(32),.R0_XSIZE(1280),.R0_XSTRIDE(1280),.R0_YSIZE(720),.R0_XDIV(2),.R0_BUFSIZE(3),.R0_BASEADDR(0),
  .W1_BUFDEPTH(256),.W2_BUFDEPTH(256),.R2_BUFDEPTH(256),.R3_BUFDEPTH(256)) ctrl(
  .I_W1_wclk(I_ui_clk),.I_W2_wclk(I_ui_clk),.I_R2_rclk(I_ui_clk),
  .M_AXI_ACLK(I_ui_clk),.M_AXI_ARESETn(I_ui_rstn),.sys_rst_n(I_ui_rstn),
  .R3_addr_base(32'd0),.R3_filesize(32'd0),.R3_read_start(1'b0),.I_R3_rclk(1'b0),.I_R3_tready(1'b0),.*);
endmodule
'''
    (dest/'rtl/wrapper.sv').write_text(wrapper,encoding='utf-8')
    (dest/'clocks.fdc').write_text('create_clock -name {ui_clk} -period {5.0} -waveform {0 2.5} [get_ports {I_ui_clk}]\ncreate_clock -name {video_in} -period {13.468013468} [get_ports {I_W0_wclk}]\ncreate_clock -name {video_out} -period {13.468013468} [get_ports {I_R0_rclk}]\n')
    tcl=['set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676','set_option max_threads 4']
    tcl+=['add_design {'+f.as_posix()+'} -library work' for f in sorted((dest/'rtl').glob('*.sv'))]
    tcl+=['add_constraint {'+(dest/'clocks.fdc').as_posix()+'}','set_option -options {compiler_directives {SYNTHESIS=1}} [get_filesets design_1]',
      f'compile -top_module {TOP} -verilog_standard SystemVerilog -force_to_run',
      'synthesize -ads -fanout_guide 64 -max_path 100 -nworst 1 -retiming -report_logic_level_distribution','puts "P40_MEMORY_SYNTH_DONE"','save_project']
    (dest/'run.tcl').write_text('\n'.join(tcl)+'\n');shutil.copyfile(__file__,dest/'launcher.py')
    q.save(dest/'INPUT_MANIFEST.json',dict(candidate='P125_GRAPH_FUSED_80',variant='s44_dma_'+v,top=TOP,stage='matched_DMA_with_video_post_synthesis_only',
      sources={f.relative_to(dest).as_posix():q.sha(f) for f in dest.rglob('*') if f.is_file()},parent_manifest_sha256=q.sha(d/'INPUT_MANIFEST.json'),
      ui_mhz=200,video_mhz=74.25,extra_payload_capacity=False,full74=False,route=False,promoted=False))
    r=subprocess.run([sys.executable,str(q.P125.parents[1]/'tools/run_p40_memory_synth.py'),str(dest)])
    assert r.returncode==0
    snr=dest/'build/prj_tasks/syn_1/synthesize'/(TOP+'.snr');vm=snr.with_name(TOP+'_syn.vm')
    sys.path.insert(0,str(q.P125/'tools'));from run_job_margin2_compare import paths
    result=dict(timestamp=q.now(),variant=v,stage='post_synthesis_DMA_ui200_video74.25',metrics=p.parse_snr(snr),worst_paths=paths(snr)[:12],
      source_manifest_sha256=q.sha(dest/'INPUT_MANIFEST.json'),snr=str(snr),snr_sha256=q.sha(snr),mapped_sha256=q.sha(vm),full74=False,routed=False,promoted=False)
    q.save(d/'SYNTH_RESULT.json',result);print(json.dumps(result,ensure_ascii=False),flush=True)

def full_prepare(v):
    d,m=q.verify(v);assert q.read(d/'PROTOCOL_RESULT.json')['passed'] and q.read(d/'VIDEO_RESULT.json')['passed']
    revision=q.OUT.name.rsplit('_',1)[1]
    out=q.P125/'analysis'/('RESOURCE_S44_DMA_'+v.upper()+'_'+revision);out.mkdir(exist_ok=False)
    old=q.read(q.BASE/'INPUT_MANIFEST.json');rows=[];changed=[]
    for row in old['inputs']:
        src=q.windows_path(row['path']);assert q.sha(src)==row['sha256']
        dst=out/row['role']/src.name;dst.parent.mkdir(exist_ok=True);assert not dst.exists()
        candidate=d/'rtl'/src.name
        shutil.copyfile(candidate if candidate.is_file() else src,dst)
        if q.sha(src)!=q.sha(dst):changed.append(dict(name=src.name,role=row['role'],old=q.sha(src),new=q.sha(dst)))
        rows.append(dict(row,path=q.linux_path(dst),sha256=q.sha(dst),selected_from=str(src),previous_sha256=q.sha(src)))
    shutil.copyfile(q.BASE/'runner.py',out/'runner.py');shutil.copyfile(__file__,out/'provenance/s44_evaluate.py')
    rows.append(dict(role='provenance',path=q.linux_path(out/'provenance/s44_evaluate.py'),sha256=q.sha(out/'provenance/s44_evaluate.py')))
    assert {x['name'] for x in changed}<=set(q.NAMES)
    q.save(out/'INPUT_MANIFEST.json',dict(old,variant='resource_s44_dma_'+v+'_'+revision.lower(),inputs=rows,runner_sha256=q.sha(out/'runner.py'),
      source_manifest=str(q.BASE/'INPUT_MANIFEST.json'),source_manifest_sha256=q.sha(q.BASE/'INPUT_MANIFEST.json'),firmware_changed=False,
      changed_from_S42_R6=changed,runner_identical_to_S42_R6=True,promoted=False,full74=False))
    q.save(d/'FULL74_INPUT.json',dict(path=str(out),sha256=q.sha(out/'INPUT_MANIFEST.json'),changed=changed));print(out,flush=True)

def full(v):
    d,m=q.verify(v);j=q.read(d/'FULL74_INPUT.json');out=Path(j['path']);assert q.sha(out/'INPUT_MANIFEST.json')==j['sha256']
    q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='S44_full74',variant=v,active_eda=True,selected_changed=False))
    try:
        with p.serial_lease(simulation=True):r=q.run_logged(['wsl.exe','-d',p.contract()['wsl_distribution'],'--','python3',q.linux_path(out/'runner.py'),'--input-manifest',q.linux_path(out/'INPUT_MANIFEST.json')],out,out/'launcher.log',timeout=3600)
        q.save(d/'FULL74_LAUNCH.json',r);assert r['exit_code']==0,(out/'launcher.log').read_text(errors='replace')[-6000:]
    finally:q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='S44_full74_review',variant=v,active_eda=False,selected_changed=False))

def rerun(v,app,video):
    d,m=q.verify(v);j=q.read(d/'FULL74_INPUT.json');out=Path(j['path']);manifest=q.read(out/'INPUT_MANIFEST.json')
    assert q.sha(out/'INPUT_MANIFEST.json')==j['sha256']
    for row in manifest['inputs']:assert q.sha(q.windows_path(row['path']))==row['sha256']
    matches=list((q.P125/'results').glob('*_graph74_'+manifest['variant']+'/RESULT.json'));assert len(matches)==1
    rec=q.read(matches[0]);assert rec['CPU74_nominal_function_pass']
    prev=next(x for x in rec['runs'] if x['stage']=='nominal');cmd=[x for x in prev['command'] if not x.startswith(('+APP_MHZ=','+VIDEO='))]
    cmd[1:1]=[f'+APP_MHZ={app}',f'+VIDEO={video}'];log=d/f'full74_app{app}_video{video}.log';assert not log.exists()
    command=['wsl.exe','-d',p.contract()['wsl_distribution'],'--','python3','-c','import os,subprocess,sys;os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:4]);sys.exit(subprocess.run(sys.argv[1:],cwd=sys.argv[1].rsplit("/",1)[0]).returncode)',*cmd]
    q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='S44_full74_rerun',variant=v,app=app,video=video,active_eda=True,selected_changed=False))
    try:
        with p.serial_lease(simulation=True):r=q.run_logged(command,d,log,timeout=900)
        raw=log.read_text(errors='replace');passed=r['exit_code']==0 and 'PASS P125_CPU74' in raw;metrics={}
        if passed:
            metrics={k:int(x) for k,x in re.findall(r'(\w+)=(\d+)',raw.split('PASS P125_CPU74')[1].split('\n')[0])}
            assert all(metrics[k]==val for k,val in dict(ops=74,conv=63,raw32=15097600,useful=4371456000,peak=1024,source_oracle_preloaded=0,detections=4,verified_bytes=17555200).items())
            assert metrics['DDR_aw']==metrics['DDR_b']
        q.save(d/f'FULL74_APP{app}_VIDEO{video}.json',dict(timestamp=q.now(),passed=passed,metrics=metrics,launch=r,source_result=str(matches[0]),source_manifest_sha256=j['sha256'],promoted=False))
        assert passed,raw[-6000:]
    finally:q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='S44_full74_review',active_eda=False,selected_changed=False))

if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('action',choices=['synth','full_prepare','full','rerun']);a.add_argument('--variant',choices=list(q.VARIANTS),default='qos4');a.add_argument('--app',type=int,default=200);a.add_argument('--video',type=int,default=0);a.add_argument('--revision',default='R6');z=a.parse_args()
    assert re.fullmatch('R[0-9]+',z.revision);q.OUT=q.OUT.with_name('S44_DMA_VIDEO_QOS_'+z.revision)
    if z.action=='rerun':rerun(z.variant,z.app,z.video)
    else:globals()[z.action](z.variant)
