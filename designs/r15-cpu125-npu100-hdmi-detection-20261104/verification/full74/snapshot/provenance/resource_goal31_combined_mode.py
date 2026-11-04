"""I02: source-bound integration of supplied canonical mirror modes."""
import argparse
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_window as goal

ORIGINAL_CONFIG_BENCH = base.configuration_bench
COMMON_DRIVER = Path(base.__file__)


def job_change(text):
    text = q.one(text,' output logic mirror_mem_we,mirror_mem_re,',
        ' output logic[1:0]mirror_storage_mode,\n output logic mirror_mem_we,mirror_mem_re,')
    return q.one(text,' assign weights_complete=',
        " assign mirror_storage_mode=kind==4?2'd2:{1'b0,activation};\n assign weights_complete=")


def fabric_change(text):
    text = q.one(text,' wire[511:0]generic_mirror_pair;',
        ' wire[511:0]generic_mirror_pair;wire[1:0]job_mirror_storage_mode;\n'
        " wire[4:0][1:0]mirror_storage_modes={job_mirror_storage_mode,2'd1,2'd1,2'd1,2'd1};")
    text = q.one(text,' p125_mirror_storage_pool mirror_storage(',
        ' p125_mirror_storage_pool #(.EXTERNAL_MODE(1)) mirror_storage(.s_mode(mirror_storage_modes),')
    return q.one(text,' p125_graph74_job job(',
        ' p125_graph74_job job(.mirror_storage_mode(job_mirror_storage_mode),')


def configuration_bench(job, window_variant):
    text, checks = ORIGINAL_CONFIG_BENCH(job,window_variant)
    tables,_,_=base.plans.tables()
    for row in checks:
        table = next(r for r in tables if r['op']==row['op'])
        expected = 2 if table['kind']==4 else table['activation']
        end = text.index(f'$fatal(1,"R31_CONFIG_ORACLE op={row["op"]} pixels=')
        index = text.rfind('if(!dut.window.busy',0,end)
        assert index>=0
        addition = f'if(mirror_storage_mode!==2\'d{expected})$fatal(1,"R31_CONFIG_ORACLE mirror mode op={row["op"]}");\n'
        text = text[:index]+addition+text[index:]
        row['mirror_mode']=expected
    return text,checks


def testbench_change(text):
    marker = '\nendmodule'
    assert text.count(marker)>0
    code = r'''
 longint r31_mode_writes[0:2];
 always@(posedge clk)if(ep.run_n)begin
  for(integer c=0;c<5;c++)if(ep.engine.mirror_mem_we[c])begin
   automatic logic[1:0]m=ep.engine.mirror_storage_modes[c];
   automatic logic[127:0]quant=ep.engine.mirror_mem_wd[c][255:128];
   automatic logic[127:0]act=ep.engine.mirror_mem_wd[c][127:0];
   if(m>2)$fatal(1,"R31_MIRROR_MODE invalid client=%0d",c);
   if(m==0&&quant!==act)$fatal(1,"R31_MIRROR_MODE identity client=%0d",c);
   if(m==2&&quant!==0)$fatal(1,"R31_MIRROR_MODE zero client=%0d",c);
   if(m==1)for(integer l=0;l<16;l++)
    if(act[l*8+:8]!==ep.engine.mirror_storage.silu[quant[l*8+:8]])
     $fatal(1,"R31_MIRROR_MODE silu client=%0d lane=%0d",c,l);
   r31_mode_writes[m]++;
  end
 end
 final $display("R31_MIRROR_MODE_COVERAGE identity=%0d silu=%0d zero=%0d",r31_mode_writes[0],r31_mode_writes[1],r31_mode_writes[2]);
'''
    return text.replace(marker,code+marker,1)


def configure():
    selected = base.ROOT/'M03/capture_payload'
    evidence = base.local_candidate(selected,['function','negative','default'])
    assert evidence['metrics']['lut'] < q.read(base.ROOT/'M03/control/RESULT.json')['metrics']['lut']
    base.OUT = goal.OUT/'I02_MIRROR_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I02'
    base.EP = base.ROOT/'I02/endpoint'
    base.TAG = 'I02'
    base.EXTRA_REPLACEMENTS = {'p125_mirror_storage_pool.sv':selected/'rtl/p125_mirror_storage_pool.sv'}
    base.SOURCE_TRANSFORMS = {'p125_graph74_job.sv':job_change,'p125_graph74_fabric.sv':fabric_change,
                              'tb_graph74.sv':testbench_change}
    base.NEGATIVE_JOB_TRANSFORM = lambda text:q.one(text,"assign mirror_storage_mode=kind==4?2'd2:{1'b0,activation};",
        "assign mirror_storage_mode=2'd1^(kind==4?2'd2:{1'b0,activation});")
    base.EXTRA_PROVENANCE = [COMMON_DRIVER]
    base.configuration_bench = configuration_bench
    base.__file__ = __file__
    return evidence


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('action',choices=['prepare','local','linux_local','synth','collect','full','review','queue'])
    parser.add_argument('--queued-action',choices=['local','synth','full'],default='synth')
    args=parser.parse_args()
    evidence=configure()
    if args.action=='prepare':
        base.prepare('pointer+count_width+data_ports','pixels')
        q.save(base.OUT/'MIRROR_SELECTION.json',dict(timestamp=q.now(),selected=evidence,
            upstream_mode='Job original captured kind/activation; fixed exact-SiLU prefix0/1/chain31/35',
            per_write_full74_oracle=True,extra_pipeline_cycles=0,physical=False,promoted=False))
    elif args.action=='queue':base.queue(args.queued_action)
    else:getattr(base,args.action)()
