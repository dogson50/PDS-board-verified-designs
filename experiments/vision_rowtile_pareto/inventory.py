"""Stream the frozen mapped VM: hierarchy costs, not source-size guesses."""
from collections import Counter
from functools import lru_cache
import re

from run import REPO, EVIDENCE, read, write, sha

VM = __import__('pathlib').Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/soc_synth_initialized/prj_tasks/syn_1/synthesize/d750_b044_lcd_touch_integration_syn.vm')


def main():
    expected = read(REPO / 'evidence/C10_CAPTURE_FANOUT_20261029/SOC_CAPTURE_MAPPING.json')['vm_sha256']
    if sha(VM) != expected:
        raise RuntimeError('frozen mapped baseline changed')
    modules = {}
    name = None
    for line in VM.open(encoding='utf-8'):
        m = re.match(r'module\s+(\S+)', line)
        if m:
            name = m.group(1)
            modules[name] = {'local': Counter(), 'children': Counter()}
        if name is None:
            continue
        p = re.match(r'\s*(?:\(\*[^\n]*?\*\)\s*)*(GTP_\w+)\b', line)
        if p:
            modules[name]['local'][p.group(1)] += 1
        else:
            p = re.match(r'\s*(\w+)\s+(?:/\*[^\n]*?\*/\s*)?(?:\\\S+|\w+)\s*\(', line)
            if p:
                modules[name]['children'][p.group(1)] += 1
        if line.startswith('endmodule'):
            name = None

    @lru_cache(None)
    def expand(module):
        cells = Counter(modules[module]['local'])
        for child, count in modules[module]['children'].items():
            if child in modules:
                cells.update({k: v * count for k, v in expand(child).items()})
        return cells

    def costs(cells):
        return {'apm': sum(v for k, v in cells.items() if k.startswith('GTP_APM')),
                'drm': sum(v * (.5 if '18K' in k else 1) for k, v in cells.items() if k.startswith('GTP_DRM')),
                'ff_cells': sum(v for k, v in cells.items() if k.startswith('GTP_DFF')),
                'lut_primitive_cells_not_report_lut_equivalents': sum(v for k, v in cells.items() if k.startswith('GTP_LUT'))}

    top = 'd750_b044_lcd_touch_integration'
    totals = costs(expand(top))
    if totals['apm'] != 569 or totals['drm'] != 392.5:
        raise RuntimeError('hierarchical accounting mismatch: ' + str(totals))
    interesting = [k for k in modules if re.search('P125AdaptiveCompute|p125_graph74_fabric|p125_graph74_frontend|p125_upper_sppf_storage_pool|p125_mirror_storage_pool|p125_retirement_storage_pool|p125_feature_storage_pool|p125_unified_tagged_read_engine|p125_mirror_writeback|VexiiRiscv|soc_boot_sram', k)]
    connectivity = read(REPO / 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json')
    result = {'status': 'EXACT_FROZEN_VM_HIERARCHY_NOT_NEW_SYNTHESIS_OR_ROUTED_CAUSALITY',
              'source': str(VM), 'sha256': expected, 'expanded_top': totals,
              'hierarchy': {k: {'expanded': costs(expand(k)), 'local': costs(modules[k]['local']),
                                'children': {c: n for c, n in modules[k]['children'].items() if c in modules}}
                            for k in interesting},
              'physical_evidence': 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json',
              'physical_evidence_sha256': sha(REPO / 'evidence/C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json'),
              'mesh_apm_distribution': connectivity['mesh_apm_distribution'],
              'interpretation': 'Old runtime buffers and array communication must be replaced together. Hierarchy overlap is not additive; parent contains children. Geometry is not a Router blocked-net causal proof.'}
    write(EVIDENCE / 'BASELINE_INVENTORY.json', result)
    print({'expanded_top': totals, 'hierarchy': {k: result['hierarchy'][k]['expanded'] for k in interesting}})


if __name__ == '__main__':
    main()
