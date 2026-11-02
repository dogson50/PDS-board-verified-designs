"""Read existing emitted structural netlist, PDS XML reports and model metadata only."""
from collections import Counter, deque
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
PHYSICAL = BASE / 'rc2_video_diag_r1/timing_repair_r1'
VM = PHYSICAL / 'prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.vm'
OUT = REPO / 'evidence/C10_RC2_VIDEO_BOARD_20261102'
TOP = 'd750_b044_lcd_touch_integration'
UPSTREAM = 'ad736a5ea126b0224f4c5ed36041dc438f7321cd'


def sha(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def main():
    graph, primitives, witness, lines = {}, {}, {}, {}
    current = None
    # Fabric Compiler emits one structural cell per indented type header.
    # This is a restricted inventory reader, not a general Verilog parser.
    # Only declared module types and GTP library cells become graph edges.
    with VM.open(encoding='utf-8') as stream:
        for number, line in enumerate(stream, 1):
            normalized = re.sub(r'^\(\*.*?\*\)', '', line)
            match = re.match(r'^\s*module\s+(\w+)', normalized)
            if match:
                current = match[1]
                assert current not in graph
                graph[current], primitives[current], lines[current] = Counter(), Counter(), number
            elif line.startswith('endmodule'):
                current = None
            elif current:
                match = re.match(r'^    ([A-Za-z_]\w*)\s+(?:/\*.*?\*/\s*)?(?:#\s*\(|(?:\\\S+|[A-Za-z_]\w*)\s*\()', normalized)
                if match:
                    kind = match[1]
                    graph[current][kind] += 1
                    witness.setdefault((current, kind), dict(line=number, header=line.strip()))
    for parent, children in graph.items():
        for kind, count in children.items():
            if kind.startswith('GTP_'):
                primitives[parent][kind] += count
            else:
                assert kind in graph, 'Unknown emitted cell type: ' + kind

    queue = deque([(TOP, [TOP])])
    paths = {}
    while queue:
        name, path = queue.popleft()
        if name in paths:
            continue
        paths[name] = path
        queue.extend((child, path + [child]) for child in graph[name] if child in graph)

    @lru_cache(None)
    def totals(name):
        result = Counter(primitives[name])
        for child, count in graph[name].items():
            if child in graph:
                for kind, used in totals(child).items():
                    result[kind] += used * count
        return result

    targets = dict(cpu='VexiiRiscv', l2='l2_cache_core', boot='soc_boot_sram',
                   sd='AXI2SD', ddr_phy='ddr3_bist_ddrphy_top', ethernet='ethernet_video_link',
                   camera_input='vision_video32_reader', ingress='p125_frozen_ingress',
                   hdmi='hdmi_readout', osd='vision_detection_osd', lcd_touch_mmio='soc_peripheral_subsystem',
                   touch_irq='soc_touch_irq', npu='p125_graph74_cpu_endpoint',
                   compute_tile='vision_rowtile_core', graph_rom='vision_graph_config',
                   vector_ops='vision_vector_ops', post='npu_yolo_post_candidate',
                   npu_read_dma='p125_unified_tagged_read_engine', npu_write_dma='p125_mirror_writeback',
                   video_dma='DMA4DDR_ctrl_v1', rearm='vision_frame_rearm')
    features = {}
    for feature, name in targets.items():
        assert name in paths, 'Missing reachable function: ' + feature
        path = paths[name]
        features[feature] = dict(module=name, declaration_line=lines[name], top_reachable_path=path,
                                 edge_witnesses=[witness[(a, b)] for a, b in zip(path, path[1:])],
                                 macro_cells={k: n for k, n in totals(name).items() if 'APM' in k or 'DRM' in k})
    all_macros = {k: n for k, n in totals(TOP).items() if 'APM' in k or 'DRM' in k}
    assert sum(n for k, n in all_macros.items() if 'APM' in k) == 156
    assert all_macros['GTP_DRM36K_E1'] + all_macros['GTP_DRM18K_E1'] / 2 == 241.5
    packed_mac_instances = sum(count for kind, count in graph['vision_rowtile_core'].items()
                               if kind.startswith('bbl_mac2_s8_exact'))
    assert packed_mac_instances == 128, packed_mac_instances
    features['compute_tile']['packed_dual_int8_mac_instances'] = packed_mac_instances
    usage_path = PHYSICAL / 'prj_tasks/pnr_1/place_route/report_db/route_opt_resource_usage.db'
    usage = ET.parse(usage_path)
    resource_rows = [[v.text or '' for v in row.findall('data')] for row in usage.findall('.//row')]
    resources = {name: sum(float(row[1]) for row in resource_rows if row[0] == name)
                 for name in ['LUT', 'FF', 'APM', 'DRM18K', 'DRM36K', 'DRM(grid)', 'LUT as Memory']}
    resources['DRM36K_equivalent'] = resources['DRM36K'] + resources['DRM18K'] / 2
    map_path = PHYSICAL / 'prj_tasks/pnr_1/device_map/report_db/device_map_resource_usage.db'
    map_rows = [[v.text or '' for v in row.findall('data')] for row in ET.parse(map_path).findall('.//row')]
    map_resources = {row[0]: float(row[1]) for row in map_rows if row[0] in ['LUT', 'FF', 'APM', 'DRM', 'IO', 'Distributed RAM']}
    synth_path = BASE / 'rc2_video_diag_r1/prj_tasks/syn_1/synthesize/report_db/synthesize_resource_usage.db'
    synth = ET.parse(synth_path)
    synth_cells = {row.find('data').text.strip(): int(row.findall('data')[1].text)
                   for row in synth.findall('.//row')}
    assert all(all_macros[k] == synth_cells[k] for k in all_macros)
    native = read(REPO / 'evidence/C10_VISION_NATIVE_20261030/RESULT.json')
    joint = read(REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_CONTINUOUS.json')
    source_manifest = read(PHYSICAL / 'MANIFEST.json')
    # Never rewrite source/ADF/constraints while auditing the accepted image.
    checked = []
    for item in source_manifest['inputs']:
        assert sha(item['path']) == item['sha256'], 'Candidate input changed: ' + item['path']
        checked.append(item['path'])
    git_tree = subprocess.run(['git', 'ls-tree', '-r', '--name-only', UPSTREAM], cwd=REPO,
                              capture_output=True, text=True, check=True).stdout.splitlines()
    model_paths = [p for p in git_tree if re.search(r'face|checkpoint|\.(?:pt|pth|onnx|tflite)$', p, re.I)]
    model_meta = []
    for path in ['LATEST_NPU.json', 'sim/deps/workload/RAW_ORACLE.json', 'sim/deps/workload/connected_graph.json']:
        data = subprocess.run(['git', 'show', UPSTREAM + ':' + path], cwd=REPO,
                              capture_output=True, check=True).stdout
        target = OUT / 'raw/model' / Path(path).name
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists():
            assert target.read_bytes() == data
        else:
            target.write_bytes(data)
        model_meta.append(dict(path=path, sha256=sha(target)))
    audit = dict(status='PASS_REACHABLE_SYNTHESIZED_FUNCTION_INVENTORY_NOT_NEW_FUNCTIONAL_QUALIFICATION',
                 netlist=dict(path=str(VM), sha256=sha(VM), modules=len(graph), reachable=len(paths),
                              method='Restricted structural emitted-netlist hierarchy inventory; macro totals crosscheck156APM. Not formal output-cone equivalence'),
                 features=features, all_macro_cells=all_macros,
                 pds_resource_rows=resource_rows, resource_summary=resources,
                 resources_source=dict(path=str(usage_path), sha256=sha(usage_path)),
                 resource_stages=dict(synthesis=dict(lut=57971, ff=51416, drm=241.5, apm=156, lutram=5517,
                                                    path=str(synth_path), sha256=sha(synth_path)),
                                      device_map=dict(resources=map_resources, path=str(map_path), sha256=sha(map_path)),
                                      route_opt=dict(resources=resources, path=str(usage_path), sha256=sha(usage_path)),
                                      interpretation='Report stages differ: synthesized logical counts, mapped packing and routed physical LUT including const/bypass. Do not mix stage totals or call physical buffers new functional logic'),
                 candidate_inputs_sha_verified=len(checked),
                 inference_evidence=dict(native_reference=native['full74'],
                                         native_evidence_sha256=sha(REPO / 'evidence/C10_VISION_NATIVE_20261030/RESULT.json'),
                                         continuous_status=joint['status'],
                                         continuous_sha256=sha(REPO / 'evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_CONTINUOUS.json'),
                                         scope='74ops/63convs/raw_quant_activation/post from existing simulation, not board inference; no test repeated'),
                 removal=dict(compute='Old four-array1024MAC parallel fabric replaced by one local256MAC/cycle Tile (128 packed dualINT8 APM); no model operators removed',
                              storage='Old general frontend/window/retirement/intermediate scratch structures replaced by local line/weight/psum stores, static graph map and streamed native bridges',
                              unused='Read clients2/3/4 constant no-request: response RAM/data optimized away; used kernel0/video1/post5 remain reachable',
                              qualification='No claim that arbitrary legacy GEMM/configuration API remains; full referenceGraph74 and post are the supported workload'),
                 frequency=dict(cpu_hz=125000000, npu_hz=50000000,
                                slow_setup_ns=dict(cpu=.354, npu=.293, rx=.183, ddr=.023), fast_ddr_hold_ns=.009,
                                higher_frequency='175/100 not qualified; periods8->5.714ns and20->10ns exceed current slack. Requires actual path optimization, PLL/CDC/reset recheck, fullSTA/physical and real throughput'),
                 performance=dict(reference_macs=4371456000, reference_cycles=32566571,
                                  model_mac_utilization=4371456000/(256*32566571),
                                  ideal_reference_fps_at50MHz=50000000/32566571,
                                  board_fps=None, board_cpu_coremark=None,
                                  limits='Reference exclusive NPU simulation. No measured concurrent DDR/video/cache stalls, power or end-to-end model loading FPS'),
                 model=dict(upstream='dogson50/p125-npu-yolov8-d750', inspected_main_sha=UPSTREAM,
                            tree_entries=len(git_tree), matching_checkpoint_or_face_paths=model_paths,
                            metadata=model_meta, final_face_qualification='NOT_PRESENT_IN_INSPECTED_TREE; reference COCO80,not face',
                            minimum_team_input='Face checkpoint+classes+preprocess, INT8 calibration/scale/rounding, descriptors and independent numeric/post/accuracy Golden'),
                 unqualified_board=['SD model load then same-run Graph74', 'NPU real learned-weight arithmetic',
                                    'Continuous frames and rearm under DDR/video contention', 'NPU detections to OSD',
                                    'LCD/touch in RC2', 'Ethernet TX and complete externalIO/independentDRC', 'Final face model'])
    (OUT / 'SOC_AUDIT.json').write_text(json.dumps(audit, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(dict(status=audit['status'], reachable=len(paths), macros=all_macros,
                          tile=features['compute_tile']['macro_cells'], resources=resources, model_matches=model_paths), ensure_ascii=False))


if __name__ == '__main__':
    main()
