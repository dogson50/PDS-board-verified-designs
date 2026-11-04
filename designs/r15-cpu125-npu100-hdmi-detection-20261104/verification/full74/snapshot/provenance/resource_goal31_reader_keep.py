"""R18: lossless response-keep encoding with unchanged Reader cycles and CDC."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import time

import dma_qos_optimize as q
import npu_reader_area_screen as reader
import resource_goal31_window as goal
import s46_reader_margin as prior
import s46_timing_candidates as c
from run_sppf_stream_exact import parse_snr
from s46_timing_parent import timing_paths

ROOT = Path('E:/PDS_CPU/R31/R18R2' if os.name == 'nt' else '/mnt/e/PDS_CPU/R31/R18R2')
PARENT = ROOT.parent/'I04/endpoint'
OUT = goal.OUT/'R18_READER_KEEP_R2'
MOD = reader.MOD
VARIANTS = ['control', 'count', 'bounded', 'tail', 'tail_bounded', 'grouped',
            'shift', 'inverted', 'normal_only', 'arrival_only']


def configure():
    c.BUILD = ROOT


def change(raw, variant):
    if variant == 'control':
        return raw
    assert variant in VARIANTS
    scope = '!ARRIVAL[i]' if variant == 'normal_only' else 'ARRIVAL[i]' if variant == 'arrival_only' else "1'b1"
    text = q.one(raw, '  localparam RB=ARRIVAL[i]?256:128,RK=RB/8;',
        '  localparam RB=ARRIVAL[i]?256:128,RK=RB/8;\n'
        '  localparam COMPACT='+scope+',KW=$clog2(RK+1),EK=COMPACT?KW:RK;')
    text = q.one(text, '  wire[RB+RK+9:0]rx_payload;', '  wire[RB+EK+9:0]rx_payload;')
    text = q.one(text, '  wire[7:0]rx_epoch=rx_payload[RB+RK+2+:8];',
        '  wire[7:0]rx_epoch=rx_payload[RB+EK+2+:8];')
    text = q.one(text, '  wire[RK-1:0]rx_keep=rx_payload[RB+:RK];',
        '  wire[RK-1:0]rx_keep;\n  wire[EK-1:0]tx_keep;')
    text = q.one(text, "  assign rx_bus[i]=298'(rx_payload);",
        "  assign rx_bus[i]=298'({rx_epoch,rx_payload[RB+EK+1],rx_payload[RB+EK],rx_keep,rx_data});")
    text = q.one(text, '  assign s_last[i]=rx_payload[RB+RK];', '  assign s_last[i]=rx_payload[RB+EK];')
    text = q.one(text, 'rx_payload[RB+RK+1]||rx_epoch', 'rx_payload[RB+EK+1]||rx_epoch')
    text = q.one(text, 'axi_cdc_channel #(.WIDTH(RB+RK+10),', 'axi_cdc_channel #(.WIDTH(RB+EK+10),')
    text = q.one(text, 'emit_last_client[i],RK\'(emit_keep_client[i]),', 'emit_last_client[i],tx_keep,')
    encoder = '''  wire[KW-1:0]limit_keep=RK==16?
   ((quad[i]||wide[i])?KW'(16):KW'(8)):
   (quad[i]?KW'(32):wide[i]?KW'(16):KW'(8));
'''
    if variant in ['bounded', 'tail_bounded']:
        encoder += '''  wire[KW-1:0]keep_count=bad[i]?KW'(0):
   ((|emit_left[i][15:KW])||emit_left[i][KW-1:0]>=limit_keep?
    limit_keep:emit_left[i][KW-1:0]);
'''
    else:
        encoder += '''  wire[KW-1:0]keep_count=bad[i]?KW'(0):
   (emit_left[i]<16'(limit_keep)?KW'(emit_left[i]):limit_keep);
'''
    if variant in ['tail', 'tail_bounded']:
        encode = "{keep_count!=0,(KW-1)'(keep_count-KW'(1))}"
        decode = "rx_code[KW-1]&&(b<=int'(rx_code[KW-2:0]))"
    elif variant == 'inverted':
        encode = "KW'(RK)-keep_count"
        decode = "rx_code<=KW'(RK-1-b)"
    else:
        encode = 'keep_count'
        decode = "rx_code>KW'(b)"
    text = q.one(text, '  wire[RK-1:0]rx_keep;\n  wire[EK-1:0]tx_keep;\n', '')
    codec = '''  wire[RK-1:0]rx_keep;
  wire[EK-1:0]tx_keep;
  if(COMPACT)begin:compact_keep
'''+encoder+'''  wire[KW-1:0]rx_code=rx_payload[RB+:KW];
  assign tx_keep='''+encode+''';
'''
    if variant == 'shift':
        codec += "  assign rx_keep={RK{1'b1}}>>(KW'(RK)-rx_code);\n"
    else:
        if variant == 'grouped':
            decode = "(rx_code[KW-1:3]>((KW-3)'(b/8)))||((rx_code[KW-1:3]==((KW-3)'(b/8)))&&(rx_code[2:0]>3'(b%8)))"
        codec += '  for(genvar b=0;b<RK;b++)begin:decode\n   assign rx_keep[b]='+decode+';\n  end\n'
    codec += '''  end else begin:original_keep
   assign tx_keep=RK'(emit_keep_client[i]);
   assign rx_keep=rx_payload[RB+:RK];
  end
'''
    return q.one(text, '  wire[7:0]rx_epoch=', codec+'  wire[7:0]rx_epoch=')


def verify(variant):
    directory = ROOT/'reader'/variant
    manifest = q.read(directory/'INPUT_MANIFEST.json')
    for name, digest in manifest['files'].items():
        assert q.sha(directory/name) == digest, name
    for name, digest in manifest['parent_sources'].items():
        assert q.sha(PARENT/'rtl'/name) == digest, name
    return directory, manifest


def prepare(variant):
    goal.deadline()
    assert q.read(goal.OUT/'I04_ACCEPTANCE.json')['passed']
    seed = prior.BUILD/'reader/pairwise_state'
    seed_inputs = q.read(seed/'INPUT_MANIFEST.json')
    for name, digest in seed_inputs['files'].items():
        assert q.sha(seed/name) == digest, name
    source = PARENT/'rtl'/(MOD+'.sv')
    assert q.sha(source) == q.sha(seed/'rtl'/source.name)
    directory = ROOT/'reader'/variant
    assert not directory.exists()
    for name in ['rtl', 'test', 'build']:
        (directory/name).mkdir(parents=True)
    sources = [source, PARENT/'rtl/axi_cdc_channel.sv', PARENT/'rtl/async_fifo_gray.sv']
    for path in sources:
        shutil.copyfile(path, directory/'rtl'/path.name)
    raw = source.read_text()
    changed = change(raw, variant)
    if variant != 'control':
        (directory/'rtl'/source.name).write_text(changed)
    reference = q.one(raw, 'module '+MOD+' #(', 'module '+MOD+'_ref #(')
    (directory/'test/reference.sv').write_text(reference)
    shutil.copyfile(seed/'test/tb.sv', directory/'test/tb.sv')
    (directory/'test/negative.sv').write_text(q.one(changed,
        "assign s_keep[i]=32'(rx_keep);", "assign s_keep[i]=32'(rx_keep)^32'd1;"))
    shutil.copyfile(seed/'module.fdc', directory/'module.fdc')
    (directory/'run.tcl').write_text((seed/'run.tcl').read_text().replace(seed.as_posix(), directory.as_posix()))
    shutil.copyfile(__file__, directory/'launcher.py')
    q.save(directory/'INPUT_MANIFEST.json', dict(timestamp=q.now(), module='reader', variant=variant, top=MOD,
        parent='I04_RETIREMENT_COMBINED', parent_acceptance_sha256=q.sha(goal.OUT/'I04_ACCEPTANCE.json'),
        parent_sources={p.name:q.sha(p) for p in sources},
        files={p.relative_to(directory).as_posix():q.sha(p) for p in directory.rglob('*') if p.is_file()},
        parameters=dict(N=6, ARRIVAL="6'b001100"), threads=4, NPU_MHz=100, UI_MHz=200,
        hypothesis='Losslessly encode thermometer keep masks inside the existing response FIFO; preserve payload, epoch, last, error, independent32entry capacities and every transfer edge.',
        oracle='Byte-identical selected T07 cycle/internal-state/independent-memory/error oracle with partial lengths and asynchronous clock profiles.',
        physical=False, full74=False, promoted=False))


def local(variant, mode):
    configure()
    directory, _ = verify(variant)
    assert q.read(goal.OUT/'ENVIRONMENT_PREFLIGHT.json')['pass']
    with c.serial_lease(simulation=True):
        result = c.run(['wsl.exe', '-d', c.contract()['wsl_distribution'], '--', 'python3', q.linux_path(__file__),
            'linux', '--variant', variant, '--mode', mode], directory, directory/(mode+'_launch.log'), timeout=2400)
    assert result['exit_code'] == 0, (directory/(mode+'_launch.log')).read_text(errors='replace')[-6000:]
    result = q.read(directory/c.detail_name(mode))
    assert result['passed'] and result['manifest_sha256'] == q.sha(directory/'INPUT_MANIFEST.json')


def synth(variant):
    directory, manifest = verify(variant)
    for mode in ['function', 'negative']:
        result = q.read(directory/c.detail_name(mode))
        assert result['passed'] and result['manifest_sha256'] == q.sha(directory/'INPUT_MANIFEST.json')
    assert not (directory/'PROCESS.json').exists()
    with c.serial_lease():
        result = c.run([c.contract()['required_tools']['pds_shell'], '-work_dir', directory/'build',
            '-project_name', 'R31_READER_KEEP_'+variant, '-file', directory/'run.tcl'],
            directory, directory/'pds.log', timeout=3600)
    q.save(directory/'PROCESS.json', result)
    log = (directory/'pds.log').read_text(errors='replace')
    assert result['exit_code'] == 0 and re.search(r'Executing : synthesize .* successfully\.', log)
    assert not re.search(r'^\s*(E:|ERROR\b)|unresolved|Cannot open specified data file', log, re.M|re.I)
    snr = directory/'build/prj_tasks/syn_1/synthesize'/(MOD+'.snr')
    vm = snr.with_name(MOD+'_syn.vm')
    paths, untimed = timing_paths(snr)
    q.save(directory/'RESULT.json', dict(timestamp=q.now(), variant=variant, stage='post_synthesis',
        metrics=parse_snr(snr), worst_paths=paths[:30], unconstrained_paths=len(untimed),
        input_manifest_sha256=q.sha(directory/'INPUT_MANIFEST.json'),
        snr=str(snr), snr_sha256=q.sha(snr), mapped_netlist=str(vm), mapped_netlist_sha256=q.sha(vm),
        source_binding={p.name:q.sha(p) for p in (directory/'rtl').iterdir()},
        parameters=manifest['parameters'], full74=False, physical=False, promoted=False))
    print(json.dumps(dict(variant=variant, metrics=parse_snr(snr))), flush=True)


def screen(variant):
    goal.deadline()
    directory, _ = verify(variant)
    for mode in ['function', 'negative']:
        if not (directory/c.detail_name(mode)).exists():
            local(variant, mode)
        assert q.read(directory/c.detail_name(mode))['passed']
    if not (directory/'RESULT.json').exists():
        synth(variant)


def queue(variant):
    while True:
        try:
            screen(variant)
            return
        except (AssertionError, OSError) as exc:
            if isinstance(exc, OSError) and exc.errno not in (32, 33):
                raise
            if not ('PDS is active' in str(exc) or 'Lease busy or unavailable' in str(exc)):
                raise
            print(q.now(), variant, 'waiting for serial EDA lease', flush=True)
            time.sleep(30)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['prepare', 'queue', 'linux'])
    parser.add_argument('--variant', choices=VARIANTS, default='count')
    parser.add_argument('--mode', choices=['function', 'negative'], default='function')
    args = parser.parse_args()
    if args.action == 'linux':
        configure()
        c.linux_test('reader', args.variant, args.mode)
    elif args.action == 'queue':
        queue(args.variant)
    else:
        prepare(args.variant)
