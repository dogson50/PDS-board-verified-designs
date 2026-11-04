"""User-authorized isolated parallel simulations; PDS remains excluded.

One Windows supervisor owns the existing global and simulation leases for the
whole batch. Each child has immutable inputs, a different content-addressed
object directory, firmware, cwd, and logs. No global lease implementation is
changed. At most two compilers, each with two jobs, are used initially.
"""
import argparse
import concurrent.futures
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import dma_qos_optimize as q

sys.path.insert(0, str(q.P125 / 'tools'))
from p125_execution_lease import serial_lease
from p125_environment import contract, linux_path

OUT = q.ROUND / 'S46_OVERLAP_R1'
BASE = q.P125 / 'analysis/RESOURCE_S45_READ_NONQUAD32_R2'
VARIANTS = ['window3', 'weight_tiles', 'command_lookahead', 'retire_release', 'control']
SMOKE = '''     if($test$plusargs("S46_LOCAL")&&cpu_reports==6)begin
      $display("PASS S46_LOCAL ops=%0d raw=%0d products=%0d",cpu_reports,total_raw,useful_products);
      $finish;
     end
'''


def edit(name, text, variant):
    if variant == 'window3' and name == 'p125_graph74_ddr_view4.sv':
        # Keep quad/128-bit transfer format separate from publication policy.
        text = q.one(text, 'wire ready_rows=piece_mode?piece_ready:full_rows_ready;',
                     'wire ready_rows=!raster_mode?piece_ready:full_rows_ready;')
        text = q.one(text, 'block_distance[l]<(piece_mode?0:1)',
                     'block_distance[l]<(raster_mode?1:0)')
        text = q.one(text, 'if(issue)begin\n     pad_q<=pad;', '''if(issue)begin
`ifndef SYNTHESIS
     if(!raster_mode&&!piece_ready)$fatal(1,"S46 read before committed word frontier");
`endif
     pad_q<=pad;''')
    if variant == 'weight_tiles':
        if name == 'p125_graph74_job.sv':
            text = q.one(text, 'input logic cfg_cached_weights,cfg_weight_slot,prefetch_complete,',
                         'input logic cfg_cached_weights,cfg_weight_slot,prefetch_complete,\n input logic[7:0]prefetch_tiles,')
            text = q.one(text, 'assign weight_ready=cached_weights?{1\'b0,cached_complete}:foreground_weight_ready;',
                         "assign weight_ready=cached_weights?{1'b0,(cached_complete||(|prefetch_tiles))}:foreground_weight_ready;")
            text = q.one(text, "assign weight_tile_ready=cached_weights?{8'd0,{8{cached_complete}}}:foreground_weight_tile_ready;",
                         "assign weight_tile_ready=cached_weights?{8'd0,(prefetch_tiles|{8{cached_complete}})}:foreground_weight_tile_ready;")
        if name == 'p125_graph74_fabric.sv':
            text = q.one(text, 'logic pf_valid,pf_loading,pf_complete,pf_slot,pf_control_error;',
                         'logic pf_valid,pf_loading,pf_complete,pf_slot,pf_control_error;\n wire[1:0][7:0]prefetch_tile_ready;')
            text = q.one(text, 'p125_runtime_weights weights(.rd_blocks(),',
                         'p125_runtime_weights #(.EARLY_TILES(1)) weights(.tile_ready(prefetch_tile_ready),.rd_blocks(),')
            text = q.one(text, '.prefetch_complete(pf_complete)',
                         '.prefetch_complete(pf_complete),.prefetch_tiles(prefetch_tile_ready[0])')
    if variant == 'command_lookahead' and name == 'p125_graph74_frontend.sv':
        # A read can start on the next edge after the final physical pack write.
        # The command itself does not read RAM and the full stripe is committed
        # before feeding/read_k can advance. No payload or port is added.
        text = q.one(text,
            'exec_stripe[f]<stripes[f]&&ready_bank[f][exec_stripe[f][0]];',
            '''exec_stripe[f]<stripes[f]&&(ready_bank[f][exec_stripe[f][0]]||
   (pack_finish&&pack_last_packet&&pack_owner==f&&pack_stripe==exec_stripe[f][0]));''')
    if variant == 'retire_release' and name == 'p125_graph74_retire.sv':
        # The synchronous RAM output is the holding register for the last word.
        # Free its storage after that last read, retaining the output bundle
        # under backpressure and the real Fence/ACK completion boundary.
        text = q.one(text,
            'if(release_q)begin ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;pixel<=0;group_index<=0;exhausted<=0;end',
            '// Storage release follows the final physical read below.')
        text = q.one(text,
            'if(pixel==read_m-1)exhausted<=1;else pixel<=pixel+1;',
            '''if(pixel==read_m-1)begin
      ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;
      pixel<=0;exhausted<=0;
     end else pixel<=pixel+1;''')
    return text


def prepare():
    assert os.name == 'nt'
    OUT.mkdir(exist_ok=False)
    old = q.read(BASE / 'INPUT_MANIFEST.json')
    for variant in VARIANTS:
        dest = q.P125 / 'analysis' / ('RESOURCE_S46_' + variant.upper() + '_R1')
        dest.mkdir(exist_ok=False)
        rows, changed = [], []
        for entry in old['inputs']:
            src = q.windows_path(entry['path'])
            assert q.sha(src) == entry['sha256'], src
            target = dest / entry['role'] / src.name
            target.parent.mkdir(exist_ok=True)
            assert not target.exists(), target
            raw = src.read_bytes()
            if entry['role'] == 'rtl':
                text = raw.decode('utf-8').replace('\r\n', '\n')
                new = edit(src.name, text, variant)
                if src.name == 'tb_graph74.sv':
                    new = q.one(new, '     cpu_reports++;\n', '     cpu_reports++;\n' + SMOKE)
                    assert new.replace(SMOKE, '', 1) == text
                if new != text:
                    raw = new.replace('\n', '\r\n' if b'\r\n' in raw else '\n').encode('utf-8')
            target.write_bytes(raw)
            if q.sha(target) != entry['sha256']:
                changed.append(src.name)
            rows.append(dict(entry, path=linux_path(target), sha256=q.sha(target),
                             previous_sha256=entry['sha256']))
        expected = {
            'window3': ['p125_graph74_ddr_view4.sv'],
            'weight_tiles': ['p125_graph74_job.sv', 'p125_graph74_fabric.sv'],
            'command_lookahead': ['p125_graph74_frontend.sv'],
            'retire_release': ['p125_graph74_retire.sv'], 'control': []}[variant]
        assert set(changed) == set(expected + ['tb_graph74.sv']), changed
        runner = (BASE / 'runner.py').read_text()
        runner = q.one(runner, '"\'-j\',\'4\'"', '"\'-j\',\'2\'"')
        runner = q.one(runner,
            '"os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:4])"',
            '"os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:2])"')
        injection = '''
# Same compiled binary first runs a short real numerical/protocol prefix.
# The default full74 run has no S46_LOCAL plusarg and retains all checks.
replace_once("  txt=execute([v/'sim',", """  local=execute([v/'sim','+S46_LOCAL','+APP_MHZ=200','+VIDEO=1',f'+BOOT={out/"firmware.memh"}',f'+DATA={R/"data/ingress"}',f'+MODEL={model}',f'+RAW={raw}',f'+QUANT={quant}',f'+REFERENCE={ref}'],'local6',cwd=v)
  assert 'PASS S46_LOCAL ops=6 ' in local
  rec['S46_local_numerical_prefix_pass']=True
  txt=execute([v/'sim',""")
'''
        runner = q.one(runner, 'exec(compile(source, str(__file__), "exec"), globals())',
                       injection + '\nexec(compile(source, str(__file__), "exec"), globals())')
        (dest / 'runner.py').write_text(runner, encoding='utf-8')
        (dest / 'provenance/s46_launcher.py').write_bytes(Path(__file__).read_bytes())
        rows.append(dict(role='provenance',path=linux_path(dest/'provenance/s46_launcher.py'),
                         sha256=q.sha(dest/'provenance/s46_launcher.py')))
        q.save(dest / 'INPUT_MANIFEST.json', dict(old, variant='resource_s46_'+variant+'_r1', inputs=rows,
            runner_sha256=q.sha(dest/'runner.py'), parent_manifest_sha256=q.sha(BASE/'INPUT_MANIFEST.json'),
            changed_from_S45=changed, same_firmware_model_clocks_oracles=True,
            observer_change='Only optional +S46_LOCAL exits after six independently checked operators; default full74 unchanged.',
            execution_change='Two build jobs per process; independent manifests/cwds; shared supervisor lease.',
            promoted=False, selected_changed=False))
    q.save(OUT/'BATCH.json', dict(timestamp=q.now(), variants=VARIANTS, max_parallel=2,
        compile_jobs_per_child=2, global_compile_jobs_max=4, pds_serial=True,
        parent_cycles=6143712, target80_cycles=5336250, promoted=False))
    print(OUT, flush=True)


def worker(variant):
    dest = q.P125 / 'analysis' / ('RESOURCE_S46_' + variant.upper() + '_R1')
    manifest = dest / 'INPUT_MANIFEST.json'
    before = q.sha(manifest)
    assert q.sha(dest/'runner.py') == q.read(manifest)['runner_sha256']
    start=time.monotonic()
    with (dest/'launcher.log').open('w', encoding='utf-8') as log:
        rc = subprocess.run(['wsl.exe','-d',contract()['wsl_distribution'],'--','python3',
            linux_path(dest/'runner.py'),'--input-manifest',linux_path(manifest)],
            cwd=dest,stdout=log,stderr=subprocess.STDOUT,timeout=5400).returncode
    assert q.sha(manifest) == before
    results=list((q.P125/'results').glob('*_graph74_resource_s46_'+variant+'_r1/RESULT.json'))
    rec=q.read(results[0]) if len(results)==1 else {}
    passed=rc==0 and rec.get('CPU74_nominal_function_pass',False)
    cycles=rec.get('measurements',[{}])[0].get('cycles') if rec.get('measurements') else None
    value=dict(variant=variant,passed=passed,exit_code=rc,wall_seconds=time.monotonic()-start,
        result=str(results[0]) if results else None,cycles=cycles,
        saved_cycles=6143712-cycles if cycles else None,
        utilization_percent=4371456000/(1024*cycles)*100 if cycles else None,
        target80_reached=bool(passed and cycles<=5336250),selected_changed=False,promoted=False)
    if variant=='control' and passed:
        value['parallel_control_cycle_identity']=cycles==6143712
        assert value['parallel_control_cycle_identity'],value
    q.save(OUT/(variant+'_RESULT.json'),value)
    print(json.dumps(value,ensure_ascii=False),flush=True)
    return value


def run():
    assert os.name=='nt'
    q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='S46_parallel_simulations',
        active_eda=True,simulation_parallel=2,pds_serial=True,selected_changed=False,promoted=False))
    results=[]
    try:
        with serial_lease(simulation=True):
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                jobs={pool.submit(worker,v):v for v in VARIANTS}
                for future in concurrent.futures.as_completed(jobs):
                    try: results.append(future.result())
                    except BaseException as exc:
                        row=dict(variant=jobs[future],passed=False,launcher_failure=repr(exc))
                        q.save(OUT/(jobs[future]+'_LAUNCH_FAILURE.json'),row);results.append(row)
                    q.save(OUT/'PROGRESS.json',dict(timestamp=q.now(),completed=results,total=len(VARIANTS)))
        q.save(OUT/'SUMMARY.json',dict(timestamp=q.now(),results=results,promoted=False,
            target80_reached=any(x.get('target80_reached') for x in results)))
    finally:
        q.save(q.ROUND/'LIVE.json',dict(timestamp=q.now(),stage='S46_parallel_batch_review',
            active_eda=False,selected_changed=False,promoted=False,results=results))


if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('action',choices=['prepare','run']);args=ap.parse_args()
    globals()[args.action]()
