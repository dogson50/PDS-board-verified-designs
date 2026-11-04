"""I04 integrates measured retirement modes without adding a handshake edge."""
import argparse
from pathlib import Path

import dma_qos_optimize as q
import resource_goal31_combined as base
import resource_goal31_combined_bias as bias
import resource_goal31_combined_mode as mirror
import resource_goal31_window as goal

COMMON_DRIVER = Path(base.__file__)
BIAS_DRIVER = Path(bias.__file__)
MIRROR_DRIVER = Path(mirror.__file__)


def job_change(text):
    text = mirror.job_change(text)
    return q.one(text, ' p125_graph74_retire retire(',
        " p125_graph74_retire #(.EXTERNAL_ENCODING(1)) retire(.s_encoding({4{{1'b0,activation}}}),")


def chain_change(text):
    text = q.one(text, '.COUT(256),.EPOCH(0)) pixels35(',
        ".COUT(256),.EPOCH(0),.EXTERNAL_ENCODING(1)) pixels35(.s_encoding({4{2'd1}}),")
    return q.one(text, ' p125_retire_channels pixels31(',
        " p125_retire_channels #(.EXTERNAL_ENCODING(1)) pixels31(.s_encoding({4{2'd1}}),")


def prefix_change(text):
    for pixels, mode, name in [(102400, 0, 'pixels0'), (25600, 1, 'pixels1')]:
        text = q.one(text, f'.PIXELS({pixels}),.MODE({mode})) {name}(',
            f".PIXELS({pixels}),.MODE({mode}),.EXTERNAL_ENCODING(1)) {name}(.s_encoding({{4{{2'd1}}}}),")
    return text


def configuration_bench(job, window_variant):
    text, checks = mirror.configuration_bench(job, window_variant)
    for row in checks:
        start = text.index(f'$fatal(1,"R31_CONFIG_ORACLE mirror mode op={row["op"]}");')
        end = text.index('\n', start)
        mode = row['mirror_mode'] if row['kind'] == 1 else None
        if mode is not None:
            text = text[:end] + f"\nif(dut.retire.s_encoding!=={{4{{2'd{mode}}}}})$fatal(1,\"R31_CONFIG_ORACLE retire mode op={row['op']}\");" + text[end:]
            row['retire_mode'] = mode
    return text, checks


def testbench_change(text):
    text = bias.testbench_change(text)
    checks = ''
    for path in ['ep.engine.prefix01.pixels0', 'ep.engine.prefix01.pixels1',
                 'ep.engine.chain31.pixels31', 'ep.engine.chain31.pixels35', 'ep.engine.job.retire']:
        checks += f'''
 always@(posedge clk)if(ep.run_n&&{path}.put)begin
  for(integer b=0;b<4;b++)begin
   automatic logic[1:0]m={path}.s_encoding[b];
   automatic logic[63:0]q={path}.s_quant[b*64+:64];
   automatic logic[63:0]a={path}.s_activated[b*64+:64];
   if(m>2||(m==0&&q!==a)||(m==2&&q!==0))$fatal(1,"R31_RETIRE_ENCODING_PREMISE {path}");
   if(m==1)for(integer l=0;l<8;l++)
    if(a[l*8+:8]!=={path}.canonical_silu[q[l*8+:8]])$fatal(1,"R31_RETIRE_ENCODING_SILU {path}");
   r31_retire_mode_writes[m]++;
  end
 end
'''
    checks = '\n longint r31_retire_mode_writes[0:2];\n' + checks
    checks += ' final $display("R31_RETIRE_MODE_COVERAGE identity=%0d silu=%0d zero=%0d",r31_retire_mode_writes[0],r31_retire_mode_writes[1],r31_retire_mode_writes[2]);\n'
    return text.replace('\nendmodule', checks + '\nendmodule', 1)


def configure():
    bias_evidence = bias.configure()
    selections = [
        ('p125_retire_channels.sv', base.ROOT/'R05/fixed/provided_mask_direct'),
        ('p125_graph74_retire.sv', base.ROOT/'R05/runtime/provided_direct'),
        ('p125_retire_pixels.sv', base.ROOT/'R06R2/fixed/provided_mask_direct'),
    ]
    evidence = [base.local_candidate(path, ['function', 'negative', 'default']) for _, path in selections]
    for row in evidence:
        assert row['metrics']['lut'] > 0
    base.OUT = goal.OUT/'I04_RETIREMENT_COMBINED'
    base.SIM = q.P125/'analysis/RESOURCE_R31_I04'
    base.EP = base.ROOT/'I04/endpoint'
    base.TAG = 'I04'
    base.EXTRA_REPLACEMENTS.update({name: path/'rtl'/name for name, path in selections})
    for name in ['p125_graph74_chain_app.sv', 'p125_graph74_prefix_shared.sv']:
        base.EXTRA_REPLACEMENTS[name] = goal.PARENT/'rtl'/name
    base.SOURCE_TRANSFORMS.update({'p125_graph74_job.sv': job_change,
        'p125_graph74_chain_app.sv': chain_change, 'p125_graph74_prefix_shared.sv': prefix_change,
        'tb_graph74.sv': testbench_change})
    base.configuration_bench = configuration_bench
    base.EXTRA_LOCAL_EVIDENCE += evidence
    base.EXTRA_PROVENANCE = [COMMON_DRIVER, MIRROR_DRIVER, BIAS_DRIVER]
    base.__file__ = __file__
    return evidence


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare','local','linux_local','synth','collect','full','review','queue'])
    parser.add_argument('--queued-action', choices=['local','synth','full'], default='synth')
    args = parser.parse_args()
    evidence = configure()
    if args.action == 'prepare':
        base.prepare('pointer+count_width+data_ports', 'pixels')
        q.save(base.OUT/'RETIREMENT_SELECTION.json', dict(timestamp=q.now(), selected=evidence,
            encoding='Fixed prefix/chain use exact SiLU; runtime convolution uses original captured activation.',
            all66bits_and_memory_ports_retained=True, extra_pipeline_cycles=0,
            full74=False, physical=False, promoted=False))
    elif args.action == 'queue':
        base.queue(args.queued_action)
    else:
        getattr(base, args.action)()
