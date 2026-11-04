"""Source-bound full74 of the selected bands, Window and post combination."""
import argparse
from pathlib import Path
import re
import shutil

import i10c_p122_post_review as local

q, c, BASE = local.q, local.c, local.BASE
OUT = BASE / 'P123_LAYOUT_POST_FULL74_R1'
SIM = q.P125 / 'analysis/P123_LAYOUT_POST_COMBINED_R1'
PARENT = q.P125 / 'analysis/P114_B16_COMBINED_R1'
BUNDLE = local.OUT / 'PENDING_BUNDLE.json'


def record(path):
    return dict(path=str(path), sha256=q.sha(path))


def descriptor_checks(audit):
    code = 'integer p123_descriptors=0;\nalways@(posedge clk)if(ep.run_n&&ep.engine.job.configure)begin\n'
    code += " case(int'(ep.engine.job.op))\n"
    count = 0
    for op, row in audit['desired'].items():
        if row['kind'] not in [1,4]:
            continue
        count += 1
        code += op+':begin\n'
        for i in range(4):
            for signal, field in [('source_stride','source_stride_'),('source_end','segment_end_'),('source_base','source_base_')]:
                code += f" if(ep.engine.job.{signal}[{i}]!==32'd{row[field+str(i)]})$fatal(1,\"P123_DESCRIPTOR op={op} {signal}{i}\");\n"
        code += f" if(ep.engine.job.source_row_words!==32'd{row['row_words']}||ep.engine.job.source_single_span!==2'd{row['single_span']})$fatal(1,\"P123_DESCRIPTOR geometry op={op}\");\n"
        if row.get('join_a_stride',0):
            code += f" if(ep.engine.job.join_a!==32'd{row['join_a']}||ep.engine.job.join_a_stride!==32'd{row['join_a_stride']})$fatal(1,\"P123_DESCRIPTOR residual op={op}\");\n"
        code += ' p123_descriptors++;end\n'
    return code+' endcase\nend\n', count


def source_tables(audit):
    rows, _, _ = local.experiment.layout.study.repair.old.plan.tables()
    views = {(v['op'],v['source']):v for v in audit['sources']}
    code = ''
    for row in rows:
        op = row['op']
        code += f" perf1_source_pixels[{op}]=32'd{row['src_h']*row['src_w']};\n"
        for s in range(4):
            view = views.get((op,s), {})
            for suffix, value in [('groups',view.get('groups',0)),('count',view.get('selected_groups',0)),
                                  ('offset',view.get('selected_offset',0)),('base',view.get('raw_base',0))]:
                code += f" perf1_source_{suffix}[{op}][{s}]=32'd{value};\n"
    return code


def adapt_tb(text, audit):
    start = text.index(' initial begin\n perf1_source_pixels[0]')
    end = text.index('\n end\n integer perf1_runs', start)
    text = text[:start]+' initial begin\n'+source_tables(audit)+text[end:]
    start = text.index('integer p111_descriptors=0;')
    end = text.index(' integer arrival_native_beats=', start)
    checks, count = descriptor_checks(audit)
    text = text[:start]+checks+'\n'+text[end:]
    marker = '   $display("ARCH6_FRONTIER'
    text = q.one(text, marker,
        f'   if(p123_descriptors!={count})$fatal(1,"P123_DESCRIPTOR_COVERAGE %0d",p123_descriptors);\n'+marker)
    assert 'P111_DESCRIPTOR' not in text
    assert 'perf1_address<perf1_source_base[op][s]+' in text
    return text


def prepare():
    assert not OUT.exists() and not SIM.exists()
    assert q.read(local.OUT / 'FINAL_VERIFICATION.json')['passed']
    for evidence in q.read(local.OUT / 'REVIEW.json')['evidence']:
        assert q.sha(Path(evidence['path'])) == evidence['sha256']
    selected = q.read(BUNDLE)
    for row in selected['files'].values():
        assert q.sha(Path(row['path'])) == row['sha256']
    audit = q.read(Path(selected['files']['DESCRIPTOR_AUDIT.json']['path']))
    assert audit['bits'] == 368 and len(audit['sources']) == 89
    OUT.mkdir()
    SIM.mkdir()
    parent = q.read(PARENT / 'INPUT_MANIFEST.json')
    inputs, changed = [], []
    for row in parent['inputs']:
        source = q.windows_path(row['path'])
        assert q.sha(source) == row['sha256'], source
        target = SIM / row['role'] / source.name
        target.parent.mkdir(exist_ok=True)
        key = row['role']+'/'+source.name
        chosen = Path(selected['files'][key]['path']) if key in selected['files'] else source
        shutil.copyfile(chosen, target)
        if source.name == 'tb_graph74.sv':
            target.write_text(adapt_tb(source.read_text(),audit), encoding='utf-8')
        digest = q.sha(target)
        inputs.append(dict(role=row['role'], path=q.linux_path(target), sha256=digest,
                           selected_from=str(chosen), parent_sha256=row['sha256']))
        if digest != row['sha256']:
            changed.append(dict(role=row['role'], name=source.name, old_sha256=row['sha256'], sha256=digest))
    for key in ['silu.mem','rtl/post/cy_exp.mem','rtl/post/cy_sigmoid.mem']:
        source = Path(selected['files'][key]['path'])
        target = SIM / 'memory' / source.name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(source, target)
        inputs.append(dict(role='memory',path=q.linux_path(target),sha256=q.sha(target), selected_from=str(source)))
    # The established bench generates clocks directly, without the board PLL.
    source = Path(selected['files']['rtl/npu100_pll.v']['path'])
    target = SIM / 'physical_clock_rtl' / source.name
    target.parent.mkdir()
    shutil.copyfile(source,target)
    inputs.append(dict(role='physical_clock_rtl',path=q.linux_path(target),sha256=q.sha(target),
                       selected_from=str(source),elaborated=False))
    provenance = dict(selected_bundle=BUNDLE, selected_review=local.OUT / 'REVIEW.json',
        schema=Path(selected['files']['SCHEMA.json']['path']), descriptor_audit=Path(selected['files']['DESCRIPTOR_AUDIT.json']['path']),
        program=Path(selected['files']['program.memh']['path']), driver=Path(__file__))
    for name, source in provenance.items():
        target = SIM / 'provenance' / ('p123_'+name+source.suffix)
        shutil.copyfile(source,target)
        inputs.append(dict(role='provenance',path=q.linux_path(target),sha256=q.sha(target)))
    runner = (PARENT / 'runner.py').read_text()
    # The complete run retains every full74 check; avoid a duplicate six-op run.
    start = runner.index('# Same compiled binary first runs a short real numerical/protocol prefix.')
    end = runner.index('\n\n\nreplace_once("v=obj/',start)
    runner = runner[:start]+'# Run the requested full74 once; prior local gates are source-bound in provenance.\n'+runner[end:]
    marker = 'exec(compile(source, str(__file__), "exec"), globals())'
    runner = q.one(runner, marker, '''replace_once("mems=[R/'data/silu.mem',F/'rtl/post/cy_exp.mem',F/'rtl/post/cy_sigmoid.mem']",
 "mems=[Path(row['path']) for row in batch['inputs'] if row['role']=='memory']")
'''+marker)
    (SIM / 'runner.py').write_text(runner,encoding='utf-8')
    manifest = dict(schema='p125.immutable_full74_batch.v1',variant=SIM.name.lower(),
        timestamp=q.now(), simulation_profiles=['nominal'],inputs=inputs,
        runner_sha256=q.sha(SIM / 'runner.py'), parent_manifest=record(PARENT / 'INPUT_MANIFEST.json'),
        selected_bundle=record(BUNDLE), performance_cycles_max=6111732,
        CPU_mhz=125,NPU_mhz=100,application_mhz=200,native_DDR_mhz=125,video_enabled=True,
        CPU_once_NPU_autonomous=True, instruction_words=882, descriptor_significant_bits=368,
        full74_requested=True,synthesis_requested=False,physical=False,promoted=False)
    q.save(SIM / 'INPUT_MANIFEST.json', manifest)
    q.save(OUT / 'AUTHORIZATION.json',dict(timestamp=q.now(),request='Combine selected versions and run full74 once.',
        CPU_frozen=True, CPU200_paused=True,simulation_threads=4,serial=True,
        nominal200_video=True, no_synthesis_or_physical_run=True))
    q.save(OUT / 'SOURCE_DIFF.json',dict(parent=record(PARENT / 'INPUT_MANIFEST.json'),
        selected_bundle=record(BUNDLE),changes=changed,
        source_table='89 merged views from audited topology; obsolete pre-merge count fields are not used.',
        golden_oracles_and_DDR_video_model_unchanged=True,
        runner_changes=['Skip duplicate six-operator subprocess; complete74 checks unchanged.',
                        'Bind identical ROM tables to copied memory inputs.']))
    verify()
    print(dict(prepared=str(OUT),simulation=str(SIM),changed=changed),flush=True)


def verify():
    manifest = q.read(SIM / 'INPUT_MANIFEST.json')
    assert q.sha(SIM / 'runner.py') == manifest['runner_sha256']
    selected = q.read(BUNDLE)
    for row in manifest['inputs']:
        assert q.sha(q.windows_path(row['path'])) == row['sha256'],row['path']
    copied = {row['role']+'/'+Path(row['path']).name:row for row in manifest['inputs']}
    for key,row in selected['files'].items():
        assert q.sha(Path(row['path'])) == row['sha256']
        if key.startswith('rtl/') and key.endswith(('.sv','.v')):
            role = 'physical_clock_rtl' if Path(key).name == 'npu100_pll.v' else 'rtl'
            actual = copied[role+'/'+Path(key).name]
            assert actual['sha256'] == row['sha256'],key
    for name in ['tb_graph74.sv','graph74_main.c','npu_program.h']:
        assert any(Path(row['path']).name == name for row in manifest['inputs'])
    return manifest


def full():
    verify()
    assert not (OUT / 'FULL74_LAUNCH.json').exists()
    live = q.read(BASE / 'LIVE.json')
    live.update(timestamp=q.now(),active_eda=True, P123_full74_status='running',
        P123_simulation_manifest=str(SIM / 'INPUT_MANIFEST.json'))
    q.save(BASE / 'LIVE.json',live)
    try:
        with c.serial_lease(simulation=True):
            proc = c.run(['wsl.exe','-d',c.contract()['wsl_distribution'],'--','python3',
                q.linux_path(SIM / 'runner.py'),'--input-manifest',q.linux_path(SIM / 'INPUT_MANIFEST.json')],
                SIM, OUT / 'full74_launcher.log',timeout=7200)
        q.save(OUT / 'FULL74_LAUNCH.json',proc)
        assert proc['exit_code'] == 0,(OUT / 'full74_launcher.log').read_text(errors='replace')[-7000:]
    finally:
        live=q.read(BASE / 'LIVE.json')
        live.update(timestamp=q.now(),active_eda=False,P123_full74_status='process_terminal_review_pending')
        q.save(BASE / 'LIVE.json',live)
    print(dict(full74_process_pass=True),flush=True)


def review():
    manifest=verify()
    identity=q.sha(SIM / 'INPUT_MANIFEST.json')
    found=[p for p in (q.P125 / 'results').glob('*_graph74_'+manifest['variant']+'/RESULT.json')
        if q.read(p).get('prepared_source_manifest_sha256') == identity]
    assert len(found)==1,found
    result_path=found[0]
    result=q.read(result_path)
    assert result['CPU74_nominal_function_pass'] and result['application_mhz']==200
    assert result['cpu_mhz']==125 and result['npu_mhz']==100 and result['ddr_model']['video_enabled']
    for row in manifest['inputs']:
        if row['role'] not in ['provenance','physical_clock_rtl']:
            assert result['source_sha256'][row['path']] == row['sha256'],row['path']
    for run in result['runs']:
        assert run['exit_code']==0 and q.sha(result_path.parent / run['log'])==run['sha256']
    m=result['measurements'][0]
    for key,value in dict(ops=74,conv=63,detections=4,verified_bytes=17555200,useful=4371456000,peak=1024,
                          source_oracle_preloaded=0,full74_function=1).items():
        assert m[key]==value,(key,m.get(key))
    text=(result_path.parent / 'nominal.log').read_text()
    video_line=next(line for line in text.splitlines() if line.startswith('DDR_REALISM '))
    video={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',video_line)}
    assert video['video_underflows']==0 and min(video['video_read_bytes'],video['video_write_bytes'])>0
    assert len(m['operator_checkpoints'])==74 and m['program_upload']['words']==882
    baseline=q.read(BASE / 'P98_R11_QUALIFICATION_R2/FULL74_REVIEW.json')['measurements']
    prior=q.read(BASE / 'P114_B16_QUALIFICATION_R1/FULL74_REVIEW.json')['measurements']
    passed=m['cycles']<=manifest['performance_cycles_max'] and m['cycle_gate_pass']
    report=dict(timestamp=q.now(),function_pass=True,performance_pass=passed,
        result=record(result_path),source_manifest=record(SIM / 'INPUT_MANIFEST.json'),measurements=m,
        video=video,reference_cycles=baseline['cycles'],previous_layout_cycles=prior['cycles'],
        delta_cycles_vs_R11=m['cycles']-baseline['cycles'],delta_cycles_vs_P114=m['cycles']-prior['cycles'],
        source_identities_verified=True,CPU_core_unchanged=True,CPU_once_NPU_autonomous=True,
        synthesis=False,physical=False,promoted=False,timing_qualified=False)
    q.save(OUT / 'FULL74_REVIEW.json',report)
    q.save(OUT / 'DECISION.json',dict(decision='full74_function_and_performance_pass_pending_parent_timing' if passed else
        'full74_function_pass_performance_gate_failed',review=record(OUT / 'FULL74_REVIEW.json'),
        promoted=False, physical=False, R11_selection_unchanged=True))
    live=q.read(BASE / 'LIVE.json')
    live.update(timestamp=q.now(),P123_full74_status='function_pass',P123_full74_cycles=m['cycles'],
        P123_full74_performance_pass=passed,P123_full74_review=str(OUT / 'FULL74_REVIEW.json'),
        P123_full74_delta_vs_R11=report['delta_cycles_vs_R11'],P123_full74_delta_vs_P114=report['delta_cycles_vs_P114'],
        post_new_full74_run=True,layout_recovery_full74_run=True,P123_promoted=False)
    q.save(BASE / 'LIVE.json',live)
    print({k:v for k,v in report.items() if k not in ['measurements','video']},flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('action',choices=['prepare','verify','full','review'])
    parser.add_argument('--revision',default='R2')
    args=parser.parse_args()
    assert re.fullmatch(r'R[1-9][0-9]*',args.revision)
    OUT=OUT.with_name('P123_LAYOUT_POST_FULL74_'+args.revision)
    SIM=SIM.with_name('P123_LAYOUT_POST_COMBINED_'+args.revision)
    globals()[args.action]()
