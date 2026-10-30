"""One isolated whole-K replay prototype, gated directed tests then PDS mapping."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from modelsim_result_gate import result_gate
from run_c10_boot_placement import REPO, PDS, read, sha, write
from run_c10_sd_cpu import wsl


EXP = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments')
OUT = EXP / 'k_replay_r1/compute'
BASE = EXP / 'capture_fanout_r1/soc_synth_initialized/P125AdaptiveCompute.sv'
RTL = REPO / 'third_party/p125-npu/rtl/p125_npu_c10_20261028'
SOURCE = REPO / 'tests/rtl/c10_k_replay_compute.sv'
EVIDENCE = REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030'
VENDOR = Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation')
MODELSIM = Path('A:/modletech64_2020.4/win64')


def change(text, before, after):
    if text.count(before) != 1:
        raise RuntimeError('test anchor changed: ' + before)
    return text.replace(before, after)


def prepare():
    if sha(BASE) != '356cb5a2d27123e9c17b4c12be53ab80f30015f31383d393ed5d55337559f5f7':
        raise RuntimeError('frozen reference changed')
    model = REPO / 'evidence/C10_K_REPLAY_SCREEN_20261030/MODEL.json'
    if read(model)['status'] != 'PASS_SOFTWARE_SCHEDULE_MODEL_ONLY_NOT_RTL_OR_PDS':
        raise RuntimeError('software schedule screen missing')
    OUT.mkdir(parents=True, exist_ok=False)
    (OUT / 'baseline.sv').write_text(BASE.read_text().replace(
        'module P125AdaptiveCompute(', 'module P125AdaptiveComputeRef('))
    shutil.copy2(SOURCE, OUT / SOURCE.name)
    tb = (REPO / 'tests/tb_c10_serial_retire.sv').read_text()
    tb = change(tb, 'module tb_c10_serial_retire;',
        "module tb_c10_k_replay;\n  GTP_GRS GRS_INST(.GRS_N(1'b1));")
    tb = change(tb, 'P125AdaptiveCompute dut(', 'c10_k_replay_compute dut(')
    tb = change(tb, 'integer beat,lane;', 'integer beat,lane,logical_beat,target; bit pending;')
    tb = change(tb, '      beat=0;',
        '      beat=0; pending=0; target=(id==1 && send_count==count)?2*send_count:send_count;')
    tb = change(tb, 'while(beat<send_count)', 'while(beat<target)')
    tb = change(tb, '        iv[id]=cycle%5!=0;',
        '        if(!pending)pending=cycle%5!=0;\n        iv[id]=pending; logical_beat=beat%count;')
    tb = change(tb, 'beat*19+lane*37', 'logical_beat*19+lane*37')
    tb = change(tb, 'beat*7+lane*23', 'logical_beat*7+lane*23')
    tb = change(tb, 'if(iv[id] && ir[id]) beat=beat+1;',
        'if(iv[id] && ir[id])begin beat=beat+1;pending=0;end')
    tb = change(tb, 'if(!reset && dut.shadowValid && (dut.fire || cr[1]))',
        'if(!reset && dut.state==4 && (dut.fire || cr[1]))')
    tb = change(tb, '  reg [1:0] was_stalled=0;',
        '  reg [1:0] was_stalled=0,input_stalled=0;\n  reg[1023:0]input_held[2];')
    tb = change(tb, '      if(reset) was_stalled[d]=0;',
        '      if(reset)begin was_stalled[d]=0;input_stalled[d]=0;end')
    tb = change(tb, '        payload={data[d],mask[d],otag[d],index[d],omode[d]};',
        '''        if(input_stalled[d]&&(!iv[d]||{a[d],b[d]}!==input_held[d]))
          $fatal(1,"source changed a stalled input dut=%0d",d);
        input_stalled[d]=iv[d]&&!ir[d];input_held[d]={a[d],b[d]};
        payload={data[d],mask[d],otag[d],index[d],omode[d]};''')
    tb = change(tb, 'stalls[0]==0 || stalls[1]==0 || commands[0]!=15 || commands[1]!=15)',
        'stalls[0]==0 || stalls[1]==0 || commands[0]!=15 || commands[1]!=15 || feeds[1]!=2*feeds[0]-5)')
    tb = tb.replace('SERIAL_RETIRE_PASS', 'C10_K_REPLAY_DIRECTED_PASS')
    (OUT / 'tb.sv').write_text(tb)
    sources = [OUT / 'baseline.sv', OUT / SOURCE.name, OUT / 'tb.sv',
               RTL / 'bbl_mac2_s8_exact.sv', RTL / 'bbl_mac2_s8_apm.sv',
               VENDOR / 'GTP_APM_E2.v', VENDOR / 'GTP_GRS.v', SOURCE]
    record = {
        'status': 'PREPARED_NOT_RTL_PASS',
        'inputs_sha256': {str(p): sha(p) for p in sources},
        'baseline_sha256': sha(BASE),
        'source_model': str(model),
        'scope': 'Compute-only prototype, 2 full-K input passes from a retaining producer; original32-lane packets, no per-product partial-sum feedback. Production frontend is not changed or qualified.',
        'hypothesis': '256 rather than512 MAC pairs and half-frame LUTRAM staging can reduce APM/FF and long communication without added DRM/DDR payload. Physical benefits remain unknown.',
        'premise': 'Frozen graph74 K1..2304, no accumulate/defer; unchanged supported shapes and exact32 result. No claim for unsupported extended accumulator APIs.',
        'budget': 'One vendor ModelSim120s and one Verilator240s cross-check, then one PDS600s; no overlapping full-model SD/Full74/EDA tasks.',
        'stop': 'Any data/mask/tag/order, stable-valid, reset, duplicate, dropped, total-products failure stops. Reject mapped DRM>0, APM>260, FF not reduced >=20000 or LUT growth>5percent. New Full74 and real frontend changes are required before SoC/Place.',
    }
    write(OUT / 'PREPARED.json', record)
    print(json.dumps({'status': record['status'], 'directory': str(OUT)}))


def identity():
    record = read(OUT / 'PREPARED.json')
    for p, expected in record['inputs_sha256'].items():
        if sha(Path(p)) != expected:
            raise RuntimeError('prepared input changed: ' + p)
    return record


def idle_gate():
    full = EXP / 'deployment_r1/full_model_cpu_r3'
    if read(full / 'RUNNING.json')['status'] != 'ENDED_SEE_RESULT':
        raise RuntimeError('keep the running full-volume CPU SD test protected')


def step(directory, name, command, budget):
    log = directory / (name + '.log')
    if log.exists():
        raise RuntimeError('immutable step; preserve previous result')
    started = time.monotonic()
    with log.open('wb') as stream:
        try:
            code = subprocess.run(list(map(str, command)), cwd=directory, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=budget).returncode
        except subprocess.TimeoutExpired:
            code = None
    row = {'status': 'PASS_PROCESS_ONLY' if code == 0 else 'FAIL', 'exit_code': code,
           'seconds': round(time.monotonic() - started, 3),
           'command': list(map(str, command)), 'log_sha256': sha(log)}
    write(directory / (name + '.json'), row)
    if code != 0:
        raise RuntimeError('first failure: ' + str(log))
    return row


def mapped_counts(netlist, top):
    from collections import Counter
    text = netlist.read_text(encoding='utf-8')
    bodies = dict(re.findall(r'^module\s+(\S+)(.*?^endmodule)', text, re.M | re.S))
    if top not in bodies:
        raise RuntimeError('missing mapped top ' + top)
    children = re.compile(r'^\s*(\w+)\s+(?:/\*[^\n]*?\*/\s*)?\S+\s*\(', re.M)
    hierarchy = {}
    for name, body in bodies.items():
        hierarchy[name] = {'local_primitives': dict(Counter(re.findall(
                           r'^\s*(?:\(\*[^\n]*?\*\)\s*)*(GTP_\w+)\b', body, re.M))),
                           'children': dict(Counter(child for child in children.findall(body)
                                                    if child in bodies))}

    def expand(name, stack):
        if name in stack:
            raise RuntimeError('recursive mapped hierarchy ' + name)
        result = Counter(hierarchy[name]['local_primitives'])
        for child, count in hierarchy[name]['children'].items():
            for primitive, value in expand(child, stack + [name]).items():
                result[primitive] += value * count
        return result

    expanded = dict(expand(top, []))
    return {'top': top, 'expanded_primitives': expanded, 'hierarchy': hierarchy,
            'apm': sum(v for k, v in expanded.items() if k.startswith('GTP_APM')),
            'drm': sum(v * (0.5 if '18K' in k else 1) for k, v in expanded.items()
                       if k.startswith('GTP_DRM')),
            'netlist_sha256': sha(netlist)}


def directed():
    # A short single-core ModelSim probe may accompany the single-core147MB
    # SD workload. All compilations, Full74 and PDS stages retain idle_gate.
    identity()
    out = OUT / 'directed';out.mkdir(exist_ok=False)
    ini = out / 'modelsim.ini'
    ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
    sources = [OUT / 'baseline.sv', OUT / SOURCE.name, RTL / 'bbl_mac2_s8_exact.sv',
               RTL / 'bbl_mac2_s8_apm.sv', VENDOR / 'GTP_APM_E2.v',
               VENDOR / 'GTP_GRS.v', OUT / 'tb.sv']
    rows = [step(out, 'library', [MODELSIM / 'vlib.exe', 'work'], 30),
            step(out, 'compile', [MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, *sources], 60),
            step(out, 'simulate', [MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini,
                 '-onfinish', 'stop', 'work.tb_c10_k_replay', '-do',
                 result_gate('C10_K_REPLAY_DIRECTED_PASS', out / 'qualification.done')], 30)]
    text = (out / 'simulate.log').read_text(errors='replace')
    marker = re.search(r'C10_K_REPLAY_DIRECTED_PASS comparisons=416[^\r\n]*', text)
    if not marker or not (out / 'qualification.done').exists():
        raise RuntimeError('missing complete directed qualification')
    record = {'status': 'PASS_VENDOR_MODELSIM_COMPUTE_ONLY_NOT_FULL74', 'steps': rows,
              'marker': marker[0], 'candidate_sha256': sha(SOURCE),
              'execution_budget': '30s short single-core directed probe alongside CPU-only SD simulation; no concurrent PDS/Full74/Verilator compilation',
              'scope': '3modes,K1/2/33/2304,partial shapes,exact32 signed24 wraps,2K input,held valid/data,independent output backpressure,reset midfeed/blocked output; no frontend or full graph qualification'}
    write(OUT / 'DIRECTED.json', record)
    EVIDENCE.mkdir(exist_ok=True)
    for p in [OUT / 'PREPARED.json', OUT / 'DIRECTED.json', out / 'simulate.log',
              out / 'compile.log', OUT / 'tb.sv', SOURCE, Path(__file__)]:
        shutil.copy2(p, EVIDENCE / p.name)
    print(json.dumps({'status': record['status'], 'marker': marker[0]}))


def verilator(recovery=False, noinline=False):
    idle_gate()
    identity()
    directed_record = read(OUT / 'DIRECTED.json')
    if directed_record['status'] != 'PASS_VENDOR_MODELSIM_COMPUTE_ONLY_NOT_FULL74':
        raise RuntimeError('vendor primitive directed gate incomplete')
    out = OUT / ('verilator_noinline' if noinline else 'verilator_o2' if recovery else 'verilator');out.mkdir(exist_ok=False)
    obj = '/tmp/c10-k-replay-20261030-' + ('r3' if noinline else 'r2' if recovery else 'r1') + '-obj'
    extra = ['-MAKEFLAGS', 'OPT_FAST=-O2 OPT_SLOW=-O2 OPT_GLOBAL=-O2'] if recovery else []
    if noinline:
        extra = ['-CFLAGS', '-fno-inline', '-MAKEFLAGS', 'OPT_FAST=-O0 OPT_SLOW=-O0 OPT_GLOBAL=-O0']
        if read(OUT / 'verilator_o2/simulate.json')['exit_code'] != 4:
            raise RuntimeError('noinline probe is limited to the second archived host SIGILL')
    if recovery and read(OUT / 'verilator/simulate.json')['exit_code'] != 4:
        raise RuntimeError('O2 recovery is limited to the archived host SIGILL')
    # Independent behavioral MAC model and compiler cross-check. The vendor
    # primitive result above remains the numerical authority for module PDS.
    sources = [OUT / 'baseline.sv', OUT / SOURCE.name, RTL / 'bbl_mac2_s8_exact.sv',
               RTL / 'bbl_mac2_s8_apm.sv', VENDOR / 'GTP_GRS.v', OUT / 'tb.sv']
    rows = [step(out, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator',
                 '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2',
                 '--top-module', 'tb_c10_k_replay', '-Mdir', obj, '-o', 'sim',
                 *extra, *[wsl(p) for p in sources]], 240),
            step(out, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(out), '--',
                 'timeout', '--signal=TERM', '--kill-after=5s', '120s', obj + '/sim'], 130)]
    text = (out / 'simulate.log').read_text(errors='replace')
    marker = re.search(r'C10_K_REPLAY_DIRECTED_PASS comparisons=416[^\r\n]*', text)
    if not marker or not (out / 'qualification.done').exists():
        raise RuntimeError('missing complete Verilator qualification')
    record = {'status': 'PASS_VERILATOR_BEHAVIORAL_COMPUTE_ONLY_NOT_FULL74',
              'steps': rows, 'marker': marker[0], 'candidate_sha256': sha(SOURCE),
              'scope': directed_record['scope'], 'obj': obj,
              'host_sigill_o2_recovery': recovery,
              'host_coroutine_noinline_probe': noinline,
              'original_host_failure': str(OUT / 'verilator/simulate.json') if recovery else None}
    write(OUT / 'VERILATOR.json', record)
    write(EVIDENCE / 'VERILATOR.json', record)
    for p in [out / 'simulate.log', out / 'compile.log']:
        shutil.copy2(p, EVIDENCE / ('verilator_' + p.name))
    print(json.dumps({'status': record['status'], 'marker': marker[0]}))


def verilator_cpp():
    idle_gate();identity()
    out=OUT/'verilator_cpp';out.mkdir(exist_ok=False)
    sources=[OUT/'baseline.sv',OUT/SOURCE.name,RTL/'bbl_mac2_s8_exact.sv',
             RTL/'bbl_mac2_s8_apm.sv',REPO/'tests/rtl/c10_compute_compare.sv',
             REPO/'tests/c10_k_replay_compare.cpp']
    locked={str(p):sha(p) for p in sources}
    write(out/'PREPARED.json',{'sha256':locked,
          'scope':'Independent cycle driver and exact32 numeric oracle; no SV timed tasks/fork or altered DUT/Golden.'})
    obj='/tmp/c10-k-replay-cpp-20261030-'+OUT.name+'-obj'
    rows=[step(out,'compile',['wsl','-d','Ubuntu-A','--','verilator',
          '--cc','--exe','--build','--assert','-Wno-fatal','-j','2',
          '--top-module','c10_compute_compare','-Mdir',obj,'-o','sim',
          '-CFLAGS','-std=c++20 -O2',*[wsl(p) for p in sources]],240),
          step(out,'simulate',['wsl','-d','Ubuntu-A','--cd',wsl(out),'--',
          'timeout','30s','stdbuf','-oL','-eL',obj+'/sim'],40)]
    text=(out/'simulate.log').read_text(errors='replace')
    marker=re.search(r'C10_K_REPLAY_CPP_PASS comparisons=416[^\r\n]*',text)
    if not marker:raise RuntimeError('missing independent cross-tool qualification')
    for p,digest in locked.items():
        if sha(Path(p))!=digest:raise RuntimeError('C++ cross-check input changed '+p)
    record={'status':'PASS_VERILATOR_BEHAVIORAL_COMPUTE_ONLY_NOT_FULL74',
        'steps':rows,'marker':marker[0],'candidate_sha256':sha(SOURCE),
        'scope':'416 baseline/candidate packets plus independent exact32 numeric oracle; 3modes,K1/2/33/2304,partial shapes,independent backpressure,midfeed and blocked-output reset. No actual frontend or Full74 qualification.',
        'source_sha256':locked,'obj':obj,
        'sv_timed_task_crosscheck':'BLOCKED_HOST_SIGILL_IN_GENERATED_COROUTINE_NOT_NUMERICAL_RTL_FAILURE',
        'original_host_failures':{name:read(EXP/'k_replay_r1/compute'/name/'simulate.json') for name in
                                 ['verilator','verilator_o2','verilator_noinline']}}
    write(OUT/'VERILATOR.json',record);write(EVIDENCE/'VERILATOR.json',record)
    for name in ['PREPARED.json','compile.log','simulate.log']:
        shutil.copy2(out/name,EVIDENCE/('cpp_'+name))
    for source in sources[-2:]:shutil.copy2(source,EVIDENCE/source.name)
    for name in ['verilator','verilator_o2','verilator_noinline']:
        original=EXP/'k_replay_r1/compute'/name
        for p in original.glob('*.json'):shutil.copy2(p,EVIDENCE/(name+'_'+p.name))
        for p in original.glob('simulate*.log'):shutil.copy2(p,EVIDENCE/(name+'_'+p.name))
    print(json.dumps({'status':record['status'],'marker':marker[0]}))


def synth():
    idle_gate()
    identity()
    for name in ['DIRECTED', 'VERILATOR']:
        result = read(OUT / (name + '.json'))
        if not result['status'].startswith('PASS_') or result['candidate_sha256'] != sha(SOURCE):
            raise RuntimeError('same-source directed gate incomplete')
    out = OUT / 'module_synth';out.mkdir(exist_ok=False)
    fdc = out / 'npu50.fdc'
    fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n')
    sources = [OUT / SOURCE.name, RTL / 'bbl_mac2_s8_exact.sv', RTL / 'bbl_mac2_s8_apm.sv']
    script = out / 'run.tcl'
    script.write_text('''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module c10_k_replay_compute top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
if {[catch {wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 9} message]} {
 puts "C10_K_REPLAY_MODULE_BUDGET_STOP $message"
 catch {stop_flow -all}
 save_project
 exit 2
}
save_project
exit
''' % ((out / 'compute.pds').as_posix(), '\n'.join(
        'add_design {' + p.as_posix() + '} -library work' for p in sources), fdc.as_posix()))
    run = step(out, 'pds', [PDS, '-file', script], 600)
    text = (out / 'pds.log').read_text(errors='replace')
    resources = {}
    for key, pattern in [('lut', r'Total LUTs:\s+(\d+)'), ('lutram', r'LUTs as dram:\s+(\d+)'),
                         ('ff', r'Total Registers:\s+(\d+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                         ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(pattern, text)
        if values:
            resources[key] = float(values[-1])
    baseline_result = read(EXP / 'capture_fanout_r1/positive_synth/RESULT.json')
    baseline = baseline_result['resources']
    complete = len(resources) == 5 and 'Process "Synthesize" done.' in text and not re.search(
        'Memory alloc failed|Cannot open specified data file|Program Error Out', text)
    gain = complete and resources['drm'] == 0 and resources['apm'] <= 260 and \
        resources['ff'] <= baseline['ff'] - 20000 and resources['lut'] <= baseline['lut'] * 1.05
    record = {'status': 'PASS_MODULE_MAPPING_ONLY_FRONTEND_FULL74_PENDING' if gain else
                        'REJECT_OR_INCOMPLETE_MODULE_MAPPING',
              'run': run, 'resources': resources, 'baseline': baseline,
              'deltas': {k: v - baseline[k] for k, v in resources.items()},
              'candidate_sha256': sha(SOURCE), 'complete': complete,
              'scope': 'COMPUTE_MODULE_NOT_SOC_PLACE_ROUTE_STA_OR_BOARD',
              'frontend_2k_lifetime': 'PENDING_ACTUAL_RTL', 'full74': 'PENDING',
              'soc_synthesis': 'NOT_AUTHORIZED_BY_MODULE_RESULT_ALONE', 'route': 'NOT_RUN'}
    netlist = out / 'prj_tasks/syn_1/synthesize/c10_k_replay_compute_syn.vm'
    if complete:
        mapping = mapped_counts(netlist, 'c10_k_replay_compute')
        record['mapped_hierarchy'] = mapping
        ff = sum(v for k, v in mapping['expanded_primitives'].items() if k.startswith('GTP_DFF'))
        record['mapped_registers'] = ff
        old_vm = Path(baseline_result['mapped_vm']['path'])
        if sha(old_vm) != baseline_result['mapped_vm']['sha256']:
            raise RuntimeError('frozen reference netlist changed')
        record['baseline_mapped_hierarchy'] = mapped_counts(old_vm, 'P125AdaptiveCompute')
        if (mapping['apm'] != resources['apm'] or mapping['drm'] != resources['drm']
                or ff != resources['ff']):
            record['status'] = 'FAIL_NETLIST_RESOURCE_ACCOUNTING'
            record['complete'] = False
        record['netlist'] = {'path': str(netlist), 'sha256': sha(netlist),
                             'bytes': netlist.stat().st_size}
    write(OUT / 'SYNTHESIS.json', record)
    write(EVIDENCE / 'SYNTHESIS.json', record)
    for p in [out / 'pds.log', script, fdc, OUT / SOURCE.name]:
        shutil.copy2(p, EVIDENCE / p.name)
    for p in (out / 'prj_tasks/syn_1/synthesize').glob('*.snr'):
        shutil.copy2(p, EVIDENCE / p.name)
    if complete and record['complete']:
        report=out/'prj_tasks/syn_1/synthesize/c10_k_replay_compute.snr'
        step(out,'timing_extract',['py','-3',REPO/'tools/summarize_c10_synthesis_timing.py',
             '--report',report,'--out',EVIDENCE/'MODULE_TIMING.json'],30)
    print(json.dumps({k: record[k] for k in ['status', 'run', 'resources', 'deltas']}))


def frontends():
    idle_gate()
    identity()
    import prepare_c10_k_replay_frontends as producers
    out = OUT.parent / 'frontends_r3'
    failed = OUT.parent / 'frontends'
    archive = EVIDENCE / 'frontend_compile_failure_r1'
    archive.mkdir(exist_ok=True)
    for name in ['PREPARED.json', 'DIRECTED_PREPARED.json', 'compile.log', 'compile.json',
                 'p125_graph74_frontend.sv', 'p125_graph74_frontend_ref.sv',
                 'p125_rgb_frontend.sv', 'p125_rgb_frontend_ref.sv']:
        if not (archive / name).exists():
            shutil.copy2(failed / name, archive / name)
    failed = OUT.parent / 'frontends_r2'
    archive = EVIDENCE / 'frontend_stimulus_failure_r2'
    archive.mkdir(exist_ok=False)
    for name in ['PREPARED.json', 'DIRECTED_PREPARED.json', 'compile.log', 'compile.json',
                 'simulate.log', 'simulate.json', 'tb_c10_k_replay_frontends.sv']:
        shutil.copy2(failed / name, archive / name)
    producers.main(out)
    files = []
    for name in ['p125_rgb_frontend.sv', 'p125_graph74_frontend.sv']:
        source = RTL / name
        reference = out / (source.stem + '_ref.sv')
        text = source.read_text()
        if 'graph74' in name:
            text = producers.declaration_order(text)
        module = source.stem
        text = change(text, 'module ' + module + ' #(', 'module ' + module + '_ref #(')
        reference.write_text(text)
        files.extend([reference, out / name])
    test = out / 'tb_c10_k_replay_frontends.sv'
    shutil.copy2(REPO / 'tests/tb_c10_k_replay_frontends.sv', test)
    files += [RTL / 'p125_post_stream.sv', test]
    shutil.copy2(EXP / 'boot_read_ports_r1/full74/silu.mem', out / 'silu.mem')
    manifest = {'status': 'PREPARED_FRONTEND_DIRECTED_NOT_PASS',
                'sha256': {str(p): sha(p) for p in [*files, out / 'silu.mem']},
                'scope': 'Actual RGB K27 and two generic contexts K16/32, independent three-stripe filling, both K passes bitwise compared with original producers, stalled-vector stability and bank reuse. Synthetic Compute sink; no numerical post/large-K/native144/reset-midfeed qualification.'}
    write(out / 'DIRECTED_PREPARED.json', manifest)
    ini = out / 'modelsim.ini'
    ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
    rows = [step(out, 'library', [MODELSIM / 'vlib.exe', 'work'], 30),
            step(out, 'compile', [MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, *files], 60),
            step(out, 'simulate', [MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini,
                  '-voptargs=+acc', '-onfinish', 'stop', 'work.tb_c10_k_replay_frontends',
                  '-do', result_gate('C10_K_REPLAY_FRONTENDS_PASS', out / 'qualification.done')], 120)]
    text = (out / 'simulate.log').read_text(errors='replace')
    marker = re.search(r'C10_K_REPLAY_FRONTENDS_PASS comparisons=642[^\r\n]*', text)
    if not marker or not (out / 'qualification.done').is_file():
        raise RuntimeError('actual producers qualification missing')
    vout = out / 'verilator';vout.mkdir()
    shutil.copy2(out / 'silu.mem', vout / 'silu.mem')
    obj = '/tmp/c10-k-replay-frontends-20261030-r3-obj'
    rows += [step(vout, 'compile', ['wsl', '-d', 'Ubuntu-A', '--', 'verilator',
                  '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2',
                  '--top-module', 'tb_c10_k_replay_frontends', '-Mdir', obj, '-o', 'sim',
                  *[wsl(p) for p in files]], 240),
             step(vout, 'simulate', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(vout), '--',
                  'timeout', '--signal=TERM', '--kill-after=5s', '120s', obj + '/sim'], 130)]
    cross = (vout / 'simulate.log').read_text(errors='replace')
    if 'C10_K_REPLAY_FRONTENDS_PASS comparisons=642' not in cross or not (vout / 'qualification.done').is_file():
        raise RuntimeError('Verilator producer qualification missing')
    for p, expected in manifest['sha256'].items():
        if sha(Path(p)) != expected:
            raise RuntimeError('producer input changed ' + p)
    record = {'status': 'PASS_DIRECTED_ACTUAL_PRODUCERS_NOT_FULL74', 'steps': rows,
              'marker': marker[0], 'scope': manifest['scope'], 'input_sha256': manifest['sha256']}
    write(out / 'DIRECTED.json', record)
    write(EVIDENCE / 'FRONTENDS_DIRECTED.json', record)
    for p in [out / 'simulate.log', out / 'compile.log', out / 'PREPARED.json',
              out / 'DIRECTED_PREPARED.json', *out.glob('*.patch')]:
        shutil.copy2(p, EVIDENCE / ('frontends_' + p.name))
    for name in ['simulate.log', 'compile.log']:
        shutil.copy2(vout / name, EVIDENCE / ('frontends_verilator_' + name))
    print(json.dumps({'status': record['status'], 'marker': marker[0]}))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'directed', 'verilator', 'verilator-o2', 'verilator-noinline', 'verilator-cpp', 'synth', 'frontends'])
    args = parser.parse_args()
    {'prepare': prepare, 'directed': directed, 'verilator': verilator,
     'verilator-o2': lambda: verilator(True),
     'verilator-noinline': lambda: verilator(True, True), 'verilator-cpp': verilator_cpp, 'synth': synth,
     'frontends': frontends}[args.stage]()
