"""Read saved reports only: resource/traffic model and archive corrections."""
from collections import Counter
import json
from pathlib import Path
import re
import shutil

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_folded_compute import ROOT, OUT, EVIDENCE
from analyze_c10_interconnect import cells, modules


def main():
    corrections=[]
    for top in ['c10_folded_mac2_baseline','c10_folded_mac2']:
        folder=ROOT/top/'prj_tasks/syn_1/synthesize'
        recorded=read(ROOT/'SYNTHESIS.json')['runs'][top]['report_sha256']
        for report in folder.glob('*.snr'):
            if sha(report)!=recorded[str(report)]:raise RuntimeError('original SNR changed')
            dest=EVIDENCE/report.name
            previous=sha(dest) if dest.exists() else None
            shutil.copy2(report,dest)
            if sha(dest)!=sha(report):raise RuntimeError('SNR archive mismatch')
            corrections.append({'source':str(report),'archive':str(dest),'old_archive_sha256':previous,'sha256':sha(dest),
                'reason':'Initial archive used one common filename for normal and exception SNR. Original reports unchanged; recopy by exact name, no EDA repeat.'})
    write(EVIDENCE/'REPORT_ARCHIVE_CORRECTION.json',corrections)
    deployment=REPO/'evidence/C10_SEGMENTED_DEPLOYMENT_20261029'
    log=deployment/'unit_run.log'
    cases=re.findall(r'^PAYLOAD_TEST_(\w+)=PASS$',log.read_text(),re.M)
    if len(cases)!=24 or len(set(cases))!=24:raise RuntimeError('saved Loader test coverage')
    corrected=read(deployment/'unit_RESULT.json')
    corrected.update(cases=cases,case_count=len(cases),source_log_sha256=sha(log),
        correction='Original RESULT case array listed17 old cases; saved same-run log contains24 actual PASS markers. Original retained. No test rerun.')
    write(deployment/'unit_COVERAGE_CORRECTION.json',corrected)

    vm=OUT/'module_synth/prj_tasks/syn_1/synthesize/P125AdaptiveCompute_syn.vm'
    snr=vm.parent/'P125AdaptiveCompute.snr'
    primitive=cells(modules(vm,['P125AdaptiveCompute'])['P125AdaptiveCompute'])
    kinds=Counter(c['kind'] for c in primitive)
    mapping=read(OUT/'SYNTHESIS.json')
    physical=read(REPO/'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json')
    dynamic=REPO/'evidence/C10_DEPLOYMENT_20261029/DYNAMIC_ORIGINAL.log'
    log=dynamic.read_text(errors='replace')
    ops=[{k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',line)} for line in log.splitlines() if 'CPU74_OP_PASS op=' in line]
    if [o['op'] for o in ops]!=list(range(74)):raise RuntimeError('74-layer input model required')
    feed=sum(o['feed_ticks'] for o in ops)
    counters=[(int(g),int(b),int(n)) for g,b,n in re.findall(r'ARCH17_UI group=(\d+) bin=(\d+) cycles=(\d+)',log)]
    accepted={direction:sum(n for g,b,n in counters if b==index)*32 for direction,index in [('write',16),('read',17)]}
    base=read(REPO/'evidence/C10_DEPLOYMENT_20261029/DYNAMIC_ORIGINAL.json')['metrics']
    rows={'baseline':mapping['baseline'],'folded':mapping['resources']}
    npu_seconds=base['hardware_cycles']/50e6
    projected_cycles=base['hardware_cycles']+feed
    model={'scope':'REAL_MODULE_MAPPING_PLUS_EXPLICIT_PERFORMANCE_ESTIMATES_NOT_SOC_PLACE_STA_OR_BOARD',
        'inputs_sha256':{str(p):sha(p) for p in [vm,snr,dynamic,OUT/'SYNTHESIS.json',REPO/'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json']},
        'module_resources':rows,'module_delta':mapping['deltas'],
        'mapped_primitive_kinds':dict(kinds),'actual_shadow_ff':sum(c['kind'].startswith('GTP_DFF') and bool(re.search(r'shadow_\d+_\d+',c['instance'])) for c in primitive),
        'module_timing':{'npu50_setup_estimate_ns':10.761,'slow_hold_estimate_ns':0.619,'estimated_fmax_mhz':108.2368,'scope':'SYNTHESIS_ESTIMATE_NOT_PHYSICAL_STA'},
        'physical_evidence':{'reference_apm':physical['actual_macro_counts']['APM'],'drm36_equivalent':physical['drm36_equivalent_from_instances'],
            'located_operand_to_apm':physical['operand_register_to_apm_edges'],
            'limitation':'Geometric subset, not all routed wires or uniquely proven Router blocked-net causality. Removed APM fixed sites may help, added FF/feedback/mux may counteract.'},
        'per_layer':ops,'virtual_feed_beats':feed,'products':4371456000,
        'products_per_cycle':{'baseline':1024,'folded':512,'counter_contract':'Original io_products is logical accepted-virtual-packet accounting; not instantaneous physical folded peak.'},
        'same_clock_projection':{'clock_hz':50000000,'baseline_cycles_at_functional_UI170_NPU100':base['hardware_cycles'],
            'baseline_seconds_if_cycles_held':npu_seconds,'baseline_fps_if_cycles_held':1/npu_seconds,
            'folded_cycles_add_one_per_feed_estimate':projected_cycles,'folded_seconds_if_cycles_held':projected_cycles/50e6,
            'caveat':'Not a bound: overlap, frontend backpressure, CPU125 versus UI170, physical DDR and other clients change cycles. New Full74 required.'},
        'ddr':{'observed_npu_accepted_bytes_in_CPU_status_window':accepted,'observation':'ARCH17 bins16/17 ×32byte take/valid; excludes unrelated clients and setup outside status window.',
            'candidate_added_model_bytes_by_architecture':0,'premise':'Hold the2nd row and restore local48bit Z feedback; never replay K or reread DDR. Verify actual Full74 transaction totals, not fixed golden totals.',
            'naive_K_replay_bytes_rejected':1024//8*2304,'naive_K_replay_drm36_raw_bits_estimate':(1024*2304)/36864,
            'cpu_bus_theoretical_bytes_s':125000000*32,'warning':'Bus peak is not sustained DDR bandwidth or deadline proof.'},
        'video_floor':{'geometry':[1280,720],'framebuffer_bytes_per_pixel':2,'hdmi60_read_bytes_s':1280*720*2*60,
            'video10fps_write_bytes_s':1280*720*2*10,'npu_rgb888_input_bytes_per_frame':2764800,
            'additional_input_copy_if_needed_bytes_per_frame':2*2764800,
            'missing':'Actual SD initialization time, camera RGB565/RGB888 conversion/scaling/quantization cost, LCD/CPU/cache demand, arbitration worst latency and video deadlines not measured.'},
        'comparison':{'local_tile_replication':'REJECT_PREVIOUS_OPERAND_GROUPS; does not remove512 concurrent APMs, previous worst460.32%. No retry.',
            'feedback_folding':'ONLY_NEW_CANDIDATE; exact256 two-row groups, no K replay memory, original shadow/retirement overlap retained. Local128 virtual accumulator bits and48-bit Z feedback add load; full SoC physical result decides.'},
        'stop':'Any Full74 numerical/protocol failure stops SoC. If qualified, one SoC synth then one Seed5/decon1 Place. No Route unless global congestion/overlimit/timing gains credible.'}
    write(EVIDENCE/'ARCHITECTURE_MODEL.json',model)
    print(json.dumps({'module_resources':rows,'virtual_feed_beats':feed,'accepted_npu_ddr_bytes':accepted,'shadow_ff':model['actual_shadow_ff']}),flush=True)


if __name__=='__main__':main()
