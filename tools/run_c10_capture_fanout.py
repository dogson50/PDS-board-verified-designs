"""Screen one documented fanout attribute on the measured capture-enable hotspot."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from run_c10_boot_placement import PDS, REPO, TOP, read, sha, write


ROOT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1')
FROZEN = Path('A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10')
SOURCE = 'P125AdaptiveCompute.sv'
ANCHOR = '  wire         _GEN_11 = ~(&state) | defer | ~_GEN_10;'
REPLACEMENT = '  wire         _GEN_11 /* synthesis syn_maxfan = 128 */ = ~(&state) | defer | ~_GEN_10;'


def capture_ce_summary(vm):
    lines = []
    inside = False
    with vm.open(encoding='utf-8', errors='replace') as stream:
        for line in stream:
            if re.match(r'^module P125AdaptiveCompute\b', line):
                inside = True
            if inside:
                lines.append(line)
                if line.startswith('endmodule'):
                    break
    if not inside:
        raise RuntimeError('mapped compute module missing')
    cells = re.findall(r'\b(GTP_\w+)\s*(?:/\*.*?\*/\s*)?(?:#\(.*?\)\s*)?(\S+)\s*\((.*?)\);', ''.join(lines), re.S)
    loads, shadow = Counter(), Counter()
    for kind, name, body in cells:
        ce = re.search(r'\.CE\s*\(([^()]+)\)', body)
        if ce:
            loads[ce.group(1).strip()] += 1
            if 'shadow_' in name:
                shadow[ce.group(1).strip()] += 1
    return {'registers': sum(shadow.values()), 'distinct_drivers': len(shadow),
            'max_load': max(shadow.values(), default=0), 'top': shadow.most_common(12),
            'all_ce_top': loads.most_common(12)}


def prepare():
    if ROOT.exists():
        raise RuntimeError('refusing to overwrite candidate')
    ROOT.mkdir()
    baseline = (FROZEN / SOURCE).read_text(encoding='utf-8')
    if baseline.count(ANCHOR) != 1:
        raise RuntimeError('capture-enable anchor changed')
    modified = baseline.replace(ANCHOR, REPLACEMENT)
    if modified.replace(' /* synthesis syn_maxfan = 128 */', '') != baseline:
        raise RuntimeError('candidate changes executable RTL')
    (ROOT / SOURCE).write_text(modified, encoding='utf-8')
    write(ROOT / 'CANDIDATE.json', {
        'hypothesis': 'Local duplication of the 27729-load snapshot enable reduces compute interconnect concentration',
        'single_change': 'syn_maxfan=128 on _GEN_11; no executable RTL token changes',
        'baseline': str(FROZEN / SOURCE), 'baseline_sha256': sha(FROZEN / SOURCE),
        'candidate_sha256': sha(ROOT / SOURCE),
        'rtl_after_removing_new_attribute_identical': True,
        'clock_mhz': 50, 'cpu_mhz_soc_target': 125,
        'expected_drm_apm_delta': 0, 'expected_cycles_ddr_delta': 0,
        'reference': 'PDS2025.2 ADS Synthesis User Guide section8.2.14 pp111-114 (PDF113-116)',
        'budget': '10min per module synthesis; no Full74 rebuild for comment-only change',
        'stop_rule': 'Reject if target shadow CE remains above512 loads, resources grow over2percent or new synthesis errors occur; whole SoC synthesis only after module proof',
        'qualification': 'NONE_YET_NOT_ROUTE_STA_BITSTREAM_BOARD',
    })


def synth(variant):
    out = ROOT / (variant + '_synth')
    out.mkdir(exist_ok=False)
    original = FROZEN / SOURCE if variant == 'baseline' else ROOT / ('positive/' + SOURCE if variant == 'positive' else SOURCE)
    local = out / SOURCE
    shutil.copy2(original, local)
    dependencies = [FROZEN / name for name in ('bbl_mac2_s8_exact.sv', 'bbl_mac2_s8_apm.sv')]
    fdc = out / 'compute.fdc'
    fdc.write_text('create_clock -name npu_clk_50 -period 20 [get_ports clock]\n', encoding='ascii')
    project = out / 'compute.pds'
    script = out / 'run.tcl'
    designs = '\n'.join('add_design {' + p.as_posix() + '} -library work' for p in [local] + dependencies)
    script.write_text(f'''create_project {{{project.as_posix()}}} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
{designs}
add_constraint {{{fdc.as_posix()}}}
set_option -options {{top_module P125AdaptiveCompute top_library work verilog_standard SystemVerilog compiler_directives {{SYNTHESIS=1}} loop_limit 8192}} [get_filesets design_1]
set_option -options {{fanout_guide 64 max_path 100 nworst 2 retiming true}} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
set code [catch {{wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 10}} message]
puts "CAPTURE_FANOUT_WAIT code=$code message=$message"
catch {{stop_flow -all}} message
save_project
exit
''', encoding='utf-8')
    record = {'status': 'RUNNING_MODULE_SYNTHESIS', 'scope': 'MODULE_SYNTHESIS_ONLY',
              'variant': variant, 'inputs': {str(p): sha(p) for p in [local, *dependencies, fdc]},
              'tool': str(PDS), 'script_sha256': sha(script), 'max_threads': 8,
              'budget_minutes': 10, 'clock_mhz': 50}
    write(out / 'RESULT.json', record)
    start = time.monotonic()
    print('START module ' + variant, flush=True)
    log = out / 'pds.log'
    with log.open('wb') as stream:
        process = subprocess.Popen([str(PDS), '-file', str(script)], cwd=out,
                                   stdout=stream, stderr=subprocess.STDOUT)
        record['pid'] = process.pid
        write(out / 'RESULT.json', record)
        code = process.wait()
    text = log.read_text(errors='replace')
    resources = {}
    for key, expression in [('lut', r'Total LUTs:\s+(\d+)'), ('lutram', r'LUTs as dram:\s+(\d+)'),
                            ('ff', r'Total Registers:\s+(\d+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                            ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(expression, text)
        if values:
            resources[key] = float(values[-1])
    record.update(seconds=round(time.monotonic() - start, 3), exit_code=code, resources=resources,
                  pid=None, log_sha256=sha(log),
                  attribute_recognized=bool(re.search('Convert attribute name from syn_maxfan', text)),
                  status='PASS_MODULE_SYNTHESIS_ONLY' if code == 0 and len(resources) == 5
                         and not re.search('Memory alloc failed|Program Error Out|Cannot open specified data file', text)
                         else 'FAIL_OR_BUDGET_STOP')
    vm = out / 'prj_tasks/syn_1/synthesize/P125AdaptiveCompute_syn.vm'
    if vm.exists():
        mapped = capture_ce_summary(vm)
        record['mapped_vm'] = {'path': str(vm), 'sha256': sha(vm)}
        record['all_ce_top'] = mapped.pop('all_ce_top')
        record['shadow_ce'] = mapped
    write(out / 'RESULT.json', record)
    print(json.dumps(record), flush=True)
    return record


def soc_synth():
    from run_c10_boot_placement import ROOT as BOOT
    base = BOOT / 'soc_synth_initialized_r1'
    baseline = read(base / 'RESULT.json')
    module = read(ROOT / 'positive_synth/RESULT.json')
    module_base = read(ROOT / 'baseline_synth/RESULT.json')
    candidate = read(ROOT / 'positive/CANDIDATE.json')
    full74 = read(BOOT / 'full74/RESULT.json')
    original = FROZEN / SOURCE
    replacement = ROOT / 'positive' / SOURCE
    if (baseline['status'] != 'PASS_SYNTHESIS_ONLY' or baseline['resources']['drm'] != 392.5
            or full74['status'] != 'PASS' or module['status'] != 'PASS_MODULE_SYNTHESIS_ONLY'
            or module['shadow_ce']['registers'] != module_base['shadow_ce']['registers']
            or module['shadow_ce']['max_load'] > 128
            or module['resources']['lut'] > module_base['resources']['lut'] * 1.02
            or module['resources']['drm'] != 0 or module['resources']['apm'] != 515):
        raise RuntimeError('targeted module gate not met')
    if sha(replacement) != candidate['candidate_sha256'] or sha(original) != candidate['baseline_sha256']:
        raise RuntimeError('candidate changed')
    if not candidate['reverse_only_alias_and_conditional_reproduces_baseline_exactly']:
        raise RuntimeError('functional reuse proof missing')
    for row in baseline['inputs'] + baseline['rom_inputs']:
        if sha(Path(row['path'])) != row['sha256']:
            raise RuntimeError('qualified baseline input changed: ' + row['path'])
    out = ROOT / 'soc_synth_initialized'
    out.mkdir(exist_ok=False)
    local = out / SOURCE
    shutil.copy2(replacement, local)
    template = (base / 'run.tcl').read_text(encoding='utf-8-sig')
    template, count = re.subn(r'create_project \{[^}]+\}', 'create_project {' + (out / 'capacity_soc.pds').as_posix() + '}', template, count=1)
    if count != 1 or template.count(original.as_posix()) != 1:
        raise RuntimeError('unexpected synthesis input template')
    template = template.replace(original.as_posix(), local.as_posix())
    roms = []
    for row in baseline['rom_inputs']:
        target = out / row['relative_path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(row['path'], target)
        if sha(target) != row['sha256']:
            raise RuntimeError('ROM copy mismatch')
        roms.append(dict(row, path=str(target)))
    script = out / 'run.tcl'
    script.write_text(template, encoding='utf-8')
    inputs = [{'kind': kind, 'path': path, 'sha256': sha(Path(path))}
              for kind, path in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}', template)]
    record = {'status': 'RUNNING_SYNTHESIS_ONLY', 'cpu_hz': 125000000, 'npu_hz': 50000000,
              'resources_baseline': baseline['resources'], 'variant': 'CAPTURE_ENABLE_LOCAL_FANOUT128',
              'boot_image_bound': True, 'rom_inputs': roms, 'inputs': inputs,
              'script_sha256': sha(script), 'source_result_sha256': sha(base / 'RESULT.json'),
              'module_result_sha256': sha(ROOT / 'positive_synth/RESULT.json'),
              'full74_reuse': {'result_sha256': sha(BOOT / 'full74/RESULT.json'),
                              'scope': 'Same cycle/DDR/RTL semantics after proven double-inversion alias; physical synthesis not simulation rerun',
                              'source_restore_proof': str(ROOT / 'positive/CANDIDATE.json')},
              'stop_rule': 'No placement unless mapped shadow CE split persists, DRM<=395 and INIT audit passes',
              'max_threads': 16, 'route_allowed': False}
    write(out / 'RESULT.json', record)
    start = time.monotonic()
    print('START one whole-SoC synthesis; no placement', flush=True)
    log = out / 'pds.log'
    with log.open('wb') as stream:
        process = subprocess.Popen([str(PDS), '-file', str(script)], cwd=out,
                                   stdout=stream, stderr=subprocess.STDOUT)
        record['pid'] = process.pid
        write(out / 'RESULT.json', record)
        code = process.wait()
    text = log.read_text(errors='replace')
    resources = {}
    for key, expression in [('lut', r'Total LUTs:\s+(\d+)'), ('lutram', r'LUTs as dram:\s+(\d+)'),
                            ('ff', r'Total Registers:\s+(\d+)'), ('drm', r'Total DRMs =\s+([\d.]+)'),
                            ('apm', r'Total APMs =\s+([\d.]+)')]:
        values = re.findall(expression, text)
        if values:
            resources[key] = float(values[-1])
    errors = re.findall(r'^.*Cannot open specified data file.*$', text, re.M)
    record.update(seconds=round(time.monotonic() - start, 3), exit_code=code, resources=resources,
                  pid=None, log_sha256=sha(log), initialization_errors=errors,
                  status='PASS_SYNTHESIS_ONLY' if code == 0 and len(resources) == 5 and not errors
                         and not re.search('Memory alloc failed|Program Error Out', text) else 'FAIL_OR_INCOMPLETE')
    for extension in ('vm', 'adf', 'snr'):
        stem = TOP if extension == 'snr' else TOP + '_syn'
        path = out / f'prj_tasks/syn_1/synthesize/{stem}.{extension}'
        if path.exists():
            record[extension] = {'path': str(path), 'sha256': sha(path), 'bytes': path.stat().st_size}
    write(out / 'RESULT.json', record)
    print(json.dumps({key: record[key] for key in ('status', 'seconds', 'resources', 'exit_code')}), flush=True)
    return 0 if record['status'] == 'PASS_SYNTHESIS_ONLY' else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--prepare', action='store_true')
    ap.add_argument('--prepare-positive', action='store_true')
    ap.add_argument('--synth', choices=['baseline', 'candidate', 'positive'])
    ap.add_argument('--soc-synth', action='store_true')
    ap.add_argument('--inspect-soc', action='store_true', help='Read only the completed mapped SoC, no EDA run')
    args = ap.parse_args()
    branch = subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPO, text=True).strip()
    if branch != 'feat/d750-soc-p125-c10-integration':
        raise RuntimeError('wrong branch')
    if args.prepare:
        prepare()
    if args.prepare_positive:
        old = read(ROOT / 'candidate_synth/RESULT.json')
        if old['shadow_ce']['max_load'] < 20000:
            raise RuntimeError('positive revision only justified after measured inverse-attribute failure')
        out = ROOT / 'positive'
        out.mkdir(exist_ok=False)
        baseline = (FROZEN / SOURCE).read_text(encoding='utf-8')
        alias = '  wire capture_enable /* synthesis syn_maxfan = 128 */ = ~_GEN_11;\n'
        branch = '    if (_GEN_11) begin\n    end\n    else begin\n      shadow_0_0'
        changed = branch.replace('if (_GEN_11)', 'if (~capture_enable)')
        if baseline.count(branch) != 1 or baseline.count(ANCHOR) != 1:
            raise RuntimeError('snapshot conditional anchor changed')
        text = baseline.replace(ANCHOR, ANCHOR + '\n' + alias.rstrip('\n')).replace(branch, changed)
        restored = text.replace(ANCHOR + '\n' + alias.rstrip('\n'), ANCHOR).replace(changed, branch)
        if restored != baseline:
            raise RuntimeError('unrelated RTL change')
        (out / SOURCE).write_text(text, encoding='utf-8')
        write(out / 'CANDIDATE.json', {
            'baseline_sha256': sha(FROZEN / SOURCE), 'candidate_sha256': sha(out / SOURCE),
            'single_change': 'same syn_maxfan128 moved to positive capture alias actually feeding CE',
            'inverse_attribute_result': old['shadow_ce'],
            'proof': 'capture_enable=~_GEN_11; original if(_GEN_11) replaced by if(~capture_enable), retaining empty true branch and write else; double inversion preserves0/1/X Boolean-derived condition',
            'reverse_only_alias_and_conditional_reproduces_baseline_exactly': restored == baseline,
            'latency_ram_ddr_changes': False,
            'budget': 'one final module synthesis10min; no further attribute search if ineffective',
        })
    if args.synth:
        manifest = read(ROOT / 'CANDIDATE.json')
        if sha(ROOT / SOURCE) != manifest['candidate_sha256'] or sha(FROZEN / SOURCE) != manifest['baseline_sha256']:
            raise RuntimeError('candidate inputs changed')
        if args.synth == 'positive':
            positive = read(ROOT / 'positive/CANDIDATE.json')
            if sha(ROOT / 'positive' / SOURCE) != positive['candidate_sha256']:
                raise RuntimeError('positive candidate input changed')
        return 0 if synth(args.synth)['status'] == 'PASS_MODULE_SYNTHESIS_ONLY' else 1
    if args.soc_synth:
        return soc_synth()
    if args.inspect_soc:
        result = read(ROOT / 'soc_synth_initialized/RESULT.json')
        if result['status'] != 'PASS_SYNTHESIS_ONLY':
            raise RuntimeError('completed synthesis required')
        vm = ROOT / f'soc_synth_initialized/prj_tasks/syn_1/synthesize/{TOP}_syn.vm'
        mapped = capture_ce_summary(vm)
        passed = mapped['registers'] == 27648 and 1 < mapped['distinct_drivers'] and mapped['max_load'] <= 128
        record = {'scope': 'ACTUAL_SOC_MAPPED_CAPTURE_CE_NOT_PLACEMENT_OR_STA',
                  'status': 'PASS_SOC_CAPTURE_SPLIT' if passed else 'FAIL_SOC_CAPTURE_SPLIT',
                  'vm_sha256': sha(vm), 'resources': result['resources'], 'capture': mapped,
                  'resource_gate': result['resources']['drm'] <= 395, 'boot_init': 'SEPARATE_AUDIT_REQUIRED',
                  'placement_allowed_by_this_report': False}
        out = REPO / 'evidence/C10_CAPTURE_FANOUT_20261029/SOC_CAPTURE_MAPPING.json'
        write(out, record)
        print(record)
        return 0 if passed else 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
