"""Read-only cross-tool and mapped primitive audit for the one row Tile run."""
from collections import Counter
from datetime import datetime
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

from run import REPO, OUT, EVIDENCE, RTL, SOURCES, DATA, read, sha, write


def main():
    modelsim = read(OUT / 'MODELSIM.json')
    verilator = read(OUT / 'VERILATOR.json')
    synth = read(OUT / 'SYNTHESIS.json')
    if not modelsim['input_sha256'] == verilator['input_sha256'] == synth['source_sha256']:
        raise RuntimeError('same-source identity mismatch')
    def markers(record):
        result = []
        for line in record['markers']:
            match = re.search(r'ROWTILE_(?:CASE_PASS|NEGATIVE_PASS|DIRECTED_PASS|READ_BURST|WRITE_BURST) (?:id|cases)=.*', line)
            if match:
                result.append(match.group(0))
        if len([v for v in result if v.startswith(('ROWTILE_CASE_PASS','ROWTILE_NEGATIVE_PASS','ROWTILE_DIRECTED_PASS'))]) != 12:
            raise RuntimeError('incomplete marker extraction')
        return result
    if markers(modelsim) != markers(verilator):
        raise RuntimeError('cross-tool cycle/data/transaction mismatch')
    cases = []
    for marker in markers(modelsim):
        if marker.startswith('ROWTILE_CASE_PASS'):
            values = dict(re.findall(r'(\w+)=([0-9a-f]+)', marker))
            values = {k: int(v, 16 if k == 'CRC' else 10) for k, v in values.items()}
            values['products_per_wall_cycle'] = values['products'] / values['cycles']
            values['mac_utilization_wall'] = values['products'] / (256 * values['cycles'])
            values['payload_bytes_per_product'] = (values['read_bytes'] + values['write_bytes']) / values['products']
            cases.append(values)
    vm = Path(synth['netlist']['path'])
    text = vm.read_text()
    modules = dict(re.findall(r'^module\s+(\S+)(.*?^endmodule)', text, re.M | re.S))
    top = modules['vision_rowtile']
    ram = []
    # This PDS VM emits parameterized primitives with original names in comments.
    for m in re.finditer(r'(GTP_DRM\w+)\s*/\*\s*(.*?)\s*\*/\s*#\((.*?)\)\s+(\\\S+|\w+)\s*\((.*?)\);', top, re.S):
        kind, original, parameters, name, body = m.groups()
        params = dict(re.findall(r'\.(\w+)\s*\(([^)]+)\)', parameters))
        ports = dict(re.findall(r'\.(\w+)\s*\((.*?)\)(?:,|\s*$)', body, re.M | re.S))
        group = 'input_ring' if 'line_bank' in name else 'weight' if 'b_mem' in name else 'output_pack' if 'out_mem' in name else 'other'
        ram.append({'primitive': kind, 'instance': name, 'group': group,
            'parameters': {k: v.strip() for k, v in params.items() if not k.startswith('INIT')},
            'ports': {k: v.strip() for k, v in ports.items() if k in ['CLKA', 'CLKB', 'CEA', 'CEB', 'WEA', 'WEB', 'ADDRA', 'ADDRB', 'CSA', 'CSB', 'DIA', 'DIB']}})
    if len(ram) != 63:
        raise RuntimeError('incomplete physical RAM extraction: ' + str(len(ram)))
    ram_totals = {g: {'instances': sum(r['group'] == g for r in ram),
        'drm36_equivalents': sum((.5 if '18K' in r['primitive'] else 1) for r in ram if r['group'] == g)}
        for g in sorted(set(r['group'] for r in ram))}
    graph = read(DATA/'connected_graph.json')
    comparison_model = read(EVIDENCE/'MODEL_CORRECTED.json')
    single = comparison_model['rows'][0]
    once_input = sum(o['src_h']*o['src_w']*((o['cin']+15)//16)*16 for o in graph['ops'] if o['kind']==1)
    layer_once = once_input + single['totals']['weight_ddr_bytes'] + single['totals']['output_ddr_bytes'] + sum(single['other_payload_bytes'].values())
    apm_top = re.findall(r'GTP_APM\w+\s*/\*\s*(.*?)\s*\*/', top)
    snr = vm.parent / 'vision_rowtile.snr'
    report = snr.read_text()
    lines = report.splitlines()
    excerpt = EVIDENCE/'TIMING_EXCERPT.snr'
    excerpt.write_text('Original full report: '+str(snr)+'\nSHA256: '+sha(snr)+'\n\n'+
        '\n'.join(lines[:90]+lines[355:607])+'\n')
    path = re.search(r'Startpoint\s*:\s*([^\n]+)\nEndpoint\s*:\s*([^\n]+)', report)
    result = {'status': 'PASS_CROSS_TOOL_NUMERIC_PROTOCOL_REJECT_R1_RESOURCE_SCREEN',
        'decision': 'KEEP_ROW_REUSE_PRINCIPLE_REJECT_R1_FOR_SOC_INTEGRATION',
        'reason': '163 APM exceeds predeclared150 cap:128 exact MAC pairs plus35 top-level address/config/stats arithmetic APM. No second synthesis, Full74, SoC or Place.',
        'created_at': datetime.now().astimezone().isoformat(),
        'source_commit_before_changes': subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),
        'cross_tool': {'exact_marker_equality': True, 'cases': 11,
            'independent_real_raw_quant_act_checks': sum(v['independent_raw_quant_act_checks'] for v in read(Path(modelsim['fixture_manifest']))['fixtures']),
            'modelsim_vendor_seconds': modelsim['steps'][-1]['seconds'],
            'verilator_seconds': verilator['steps'][-1]['seconds'],
            'cases_measured': cases, 'negative_cases': ['RRESP', 'BRESP', 'unaligned source'],
            'burst_histogram_markers': [m for m in markers(modelsim) if '_BURST ' in m],
            'ring_reuse': 'op9 covers12 rows,4 input strips, reuses both physical strip slots; no source RTL change from synthesized version',
            'reset_recovery_case': 103, 'write_completion': 'Only after final accepted successful response; all bytes+CRC+unique writes checked',
            'scope': 'MODULE_REFERENCE_LAYER_REPLAY, no actual AXI/CPU/SD/CDC/Full74 or board'},
        'resources': synth['resources'], 'resource_screen': synth['resource_screen'],
        'apm_attribution': {'exact_mac_pairs': 128, 'top_level_other': len(apm_top), 'top_instances': apm_top},
        'ram_totals': ram_totals,
        'ram_port_audit': {'all_modes': sorted(set(r['parameters']['RAM_MODE'] for r in ram)),
            'input': '16 logical banks512x128, each maps2 DRM36, one synchronous read+write port; fill and execute are exclusive',
            'weight': '2304x128, sync1R1W,14 DRM36+1 DRM18; depth rounded to4096 at9bit physical width',
            'output': '1280x128, two read-address families N9813/N10073 map two7.5DRM copies; source WREAD and WDATA reads are exclusive but not merged in this netlist',
            'output_duplicate_claim': 'Confirmed two mapped read-address families and identical write address; savings from merging are NOT synthesized'},
        'traffic_hierarchy': {'unit':'payload bytes per640 reference frame, not AXI command count',
            'per_layer_materialized_once_input_read_bytes':once_input,
            'per_layer_materialized_once_total_budget':layer_once,
            'lower_bound_scope':'Assumes each layer source read once across all output groups; not a global lower bound with layer fusion, not proven attainable with61.5DRM',
            'old_patch_design_estimate_bytes':204889344,
            'new_row_reuse_prediction_bytes':single['predicted_payload_bytes'],
            'new_input_command_prediction':single['input_commands'],
            'current_C10_actual_full_frame_bytes':'NOT_MEASURED_FROM_EXISTING_COMMAND_COUNTERS',
            'prototype_actual':'cases_measured plus burst_histogram_markers; logical128bit transport+DDR BFM, NOT real sharedAXI/controller/video arbitration'},
        'timing_synthesis_only': {'clock_mhz': 50, 'fmax_estimate_mhz': 51.7706,
            'slow_setup_wns_ns': .684, 'slow_hold_whs_ns': .619,
            'critical_start_end': list(path.groups()) if path else None,
            'clock_loads': 3624, 'max_control_set_fanout': 768,
            'unconstrained_io': 'Module internal signals exposed as1818 top ports; I/O has no system delays. No physical fit or STA qualification.'},
        'comparison_boundary': {'old_compute_only': {'lut':14151,'ff':36572,'drm':0,'apm':515,'lutram':0},
            'new_scope': 'MAC+ring+B+post+output pack+address/transport/stats; not same module boundary. Do not subtract module totals as SoC gains.',
            'soc_resources_changed': False, 'soc_place_route_sta': 'NOT_RUN'},
        'model_identity': read(REPO/'evidence/C10_VISION_SOC_LITE_REVIEW_20261030/MODEL.json')['model_identity'],
        'next_single_task': 'Replace the proved local Tile runtime geometry multipliers with generated per-layer static increments/offset tables; preserve current datapath/Goldens, then recheck module resource and timing before graph integration.',
        'artifact_sha256': {str(p): sha(p) for p in SOURCES+[RTL/'silu.mem',vm,snr,
             vm.with_suffix('.adf'), vm.parent/'apm_drm_hrm_lutram_utilization.log',
             OUT/'module_synth/tile.pds', OUT/'MODELSIM.json',OUT/'VERILATOR.json',Path(modelsim['fixture_manifest'])] if p.exists()},
        'driver_sha256': {str(p):sha(p) for p in Path(__file__).parent.glob('*') if p.is_file()},
        'tools': {'pds':'2025.2 build211867','modelsim':'2020.4','verilator':'5.020','python':sys.version},
        'known_limitations': ['Only one source segment plus channel-group offset; Concat views/nonconv/post/graph scheduler are not implemented.',
            'No integrated sharedAXI/DDR arbitration or CDC; logical128bit transaction BFM is the test boundary.',
            'Runtime descriptor range logic is not a production safety contract: large16bit group_offset can truncate33bit source-size intermediates; weight/bias end wrap is not fully bounded. Static generated legal descriptors must replace this before integration.',
            'No same-address fill/consume conflict is permitted: phases are exclusive. Error recovery requires reset after transport drain; transport abort/watchdog ownership is not a SoC protocol proof.'],
        'production_rtl_changed': False}
    if len(apm_top) != 35:
        raise RuntimeError('APM attribution changed')
    write(EVIDENCE/'RAM_MAPPING.json', {'netlist_sha256': sha(vm),'totals':ram_totals,'instances':ram})
    write(EVIDENCE/'RESULT.json',result)
    write(EVIDENCE/'EXPERIMENT_CLEANUP_REPORT.json', {
        'status':'CACHE_RETAINED_ONE_HASH_VERIFIED_REPOSITORY_REPORT_DUPLICATE_REPLACED_BY_EXCERPT',
        'removed_files':1,'deleted_paths':[str(EVIDENCE/'vision_rowtile.snr')],
        'freed_logical_bytes':2912005,'freed_allocated_bytes':None,
        'cache_removed_files':0,'cache_freed_bytes':0,
        'archived_duplicate':{'retained_full_original':str(snr),'sha256':sha(snr),
            'replacement_excerpt':str(excerpt),'file_count':1,'logical_bytes':2912005,
            'audit':'Both files were non-reparse regular files with equalSHA before apply_patch removed only the repository duplicate. Full original stays protected; no physical/database/source/cache deletion.'},
        'task_start_free_bytes':{'A':225264136192,'C':46242504704,'D':80604504064},
        'fixture_preparation_free_bytes':read(OUT/'FIXTURES.json')['initial_disk_free_bytes'],
        'final_free_bytes':{d:shutil.disk_usage(d+':/').free for d in ['A','C','D']},
        'retained':[str(OUT),'/tmp/c10-vision-rowtile-20261030-r1-obj',
            'Frozen V1/CPU175/Golden/all prior experiment sources/logs/databases'],
        'note':'Disk free delta includes new evidence/builds and unrelated activity; allocated release was not isolated/measured and is not claimed. Counts are one archived duplicate, zero cache files. No recursive removal or links traversed.'})
    print(json.dumps({'decision':result['decision'],'ram':ram_totals,'apm_top':len(apm_top)}))


if __name__ == '__main__':main()
