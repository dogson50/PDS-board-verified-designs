"""I03 integrates the qualified mirror-mode and full32-bit bias-port leaves."""
import argparse
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_combined_mode as mirror
import resource_goal31_window as goal

COMMON_DRIVER = Path(base.__file__)
MIRROR_DRIVER = Path(mirror.__file__)


def fabric_change(text):
    text = mirror.fabric_change(text)
    return q.one(text, '.B1_WORDS(4096),.EXTERNAL_UPPER(1)) runtime(',
        '.B1_WORDS(4096),.EXTERNAL_UPPER(1),.UNIFIED_BIAS_PORT(1)) runtime(')


def testbench_change(text):
    text = mirror.testbench_change(text)
    code = r'''
 longint r31_bias_writes[0:1];
 always@(posedge clk)if(ep.run_n)begin
  if(ep.engine.f_bias_valid==2'b11)$fatal(1,"R31_BIAS_WRITER_CONTRACT integration");
  for(integer b=0;b<2;b++)if(ep.engine.f_bias_valid[b])r31_bias_writes[b]++;
 end
 final $display("R31_BIAS_WRITER_COVERAGE owner0=%0d owner1=%0d",r31_bias_writes[0],r31_bias_writes[1]);
'''
    return q.one(text, '\n longint r31_mode_writes[0:2];', code+'\n longint r31_mode_writes[0:2];')


def configure():
    mirror_evidence = mirror.configure()
    selected = base.ROOT/'F02R2/wide64'
    evidence = base.local_candidate(selected,['function','negative','default'])
    assert evidence['metrics']['lut'] == 12016
    assert q.read(selected/'INPUT_MANIFEST.json')['bias_value_bits'] == 32
    assert q.read(selected/'INPUT_MANIFEST.json')['single_bias_writer_contract']
    base.OUT = goal.OUT/'I03_BIAS_MIRROR_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I03'
    base.EP = base.ROOT/'I03/endpoint'
    base.TAG = 'I03'
    base.EXTRA_REPLACEMENTS['p125_graph74_frontend.sv'] = selected/'candidate/p125_graph74_frontend.sv'
    base.SOURCE_TRANSFORMS['p125_graph74_fabric.sv'] = fabric_change
    base.SOURCE_TRANSFORMS['tb_graph74.sv'] = testbench_change
    base.EXTRA_PROVENANCE = [COMMON_DRIVER,MIRROR_DRIVER]
    base.EXTRA_LOCAL_EVIDENCE = [mirror_evidence,evidence]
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
        q.save(base.OUT/'BIAS_SELECTION.json',dict(timestamp=q.now(),selected=evidence,bias_value_bits=32,
            enabled_only_for_existing_onehot_writer=True,default_preserves_dual_writer=True,
            actual_integration_onehot_assertion=True,extra_pipeline_cycles=0,physical=False,promoted=False))
    elif args.action=='queue':base.queue(args.queued_action)
    else:getattr(base,args.action)()
