"""One isolated, hash-locked native rearm SoC; never edit a qualified database."""
import argparse
from collections import Counter
import difflib
import importlib.util
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

import run as c
import cpu
import implementation as imp
import native_rearm as nr
import timing

HERE = Path(__file__).resolve().parent
OUT = c.OUT / 'unified_rc1'
EVIDENCE = c.REPO / 'evidence/C10_UNIFIED_RC_20261031'
PROJECT = OUT / 'capacity_soc.pds'
PIN = c.OUT / 'pin_repair_r2'
BOUNDARIES = ['cdc_boundaries.fdc', 'irq_boundary.fdc', 'rearm_boundary.fdc']


def rtl_text(path):
    data = Path(path).read_bytes()
    try:
        text = data.decode('utf-8-sig')
    except UnicodeDecodeError:
        text = data.decode('cp936')
    return text.replace('\r\n', '\n')


def persist(row):
    c.write(OUT / 'RESULT.json', row)
    c.write(EVIDENCE / 'RESULT.json', row)


def check_locked():
    row = c.read(OUT / 'MANIFEST.json')
    for item in row['inputs'] + row['rom_inputs'] + row['headers'] + row['firmware']:
        if c.sha(item['path']) != item['sha256']:
            raise RuntimeError('RC input changed: ' + item['path'])
    for path, digest in row['protected'].items():
        if c.sha(path) != digest:
            raise RuntimeError('qualified reference changed: ' + path)
    return row


def normalized(text):
    # Only ROM pathname spelling is normalized. Arithmetic and control remain.
    for name in ['silu.mem', 'cy_exp.mem', 'cy_sigmoid.mem']:
        text = re.sub(r'"[^"\n]*' + re.escape(name) + r'"', '"' + name + '"', text)
    return text.replace('\r\n', '\n')


def prepare():
    imp.no_other_heavy()
    imp.gate()
    nr.collect()
    old = c.read(c.EVIDENCE / 'PIN_REPAIR.json')
    if old['status'] != 'PASS_NEW_ROUTE_REPORTED_TIMING_IO_PENDING':
        raise RuntimeError('correct-pin routed reference missing')
    tested = c.read(nr.OUT / 'PREPARED.json')
    by_name = {Path(p).name: Path(p) for p in tested['source_sha256'] if p.endswith(('.v', '.sv'))}
    if 'vision_frame_rearm.sv' not in by_name:
        raise RuntimeError('real endpoint lifecycle not in CPU simulation')
    dynamic = c.read(c.EVIDENCE / 'DYNAMIC_TWO_FRAME.json')
    if dynamic['status'] != 'PASS_REAL_CPU_DYNAMIC_TWO_FRAME_METAMORPHIC':
        raise RuntimeError('dynamic CPU qualification missing')
    for path, digest in dynamic['source_sha256'].items():
        if c.sha(path) != digest:
            raise RuntimeError('dynamic source mismatch: ' + path)
    if c.sha(dynamic['log']) != dynamic['log_sha256']:
        raise RuntimeError('dynamic log mismatch')
    if (OUT / 'MANIFEST.json').exists() or PROJECT.exists():
        raise RuntimeError('never overwrite a prepared candidate')
    OUT.mkdir(exist_ok=True)
    source = OUT / 'source'
    constraints = OUT / 'constraints'
    source.mkdir(exist_ok=True)
    constraints.mkdir(exist_ok=True)
    old_impl = c.read(c.EVIDENCE / 'IMPLEMENTATION.json')
    roms = []
    for item in old['rom_inputs']:
        target = OUT / item['relative_path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(item['path'], target)
        if c.sha(target) != item['sha256']:
            raise RuntimeError('ROM copy changed')
        roms.append(dict(item, path=str(target), origin=item['path']))
    rom_map = {Path(v['path']).name: Path(v['path']) for v in roms}
    template = (PIN / 'synth.tcl').read_text(encoding='utf-8-sig')
    template = re.sub(r'create_project \{[^}]+\}', 'create_project {' + PROJECT.as_posix() + '}', template, count=1)
    records, compared, patches = [], [], []
    for kind, origin in re.findall(r'(?m)^add_(design|constraint) \{([^}]+)\}', template):
        original = Path(origin)
        chosen = by_name.get(original.name, original) if kind == 'design' else original
        # Keep the production CPU reset vector; the application-level CPU test
        # intentionally enters DDR directly, not the immutable UART Boot loader.
        target = (source if kind == 'design' else constraints) / original.name
        if any(Path(v['path']).name == original.name for v in records):
            raise RuntimeError('duplicate basename: ' + original.name)
        text = rtl_text(chosen)
        if kind == 'design':
            for name, rom in rom_map.items():
                if name != 'boot_image.memh':
                    text = re.sub(r'"[^"\n]*' + re.escape(name) + r'"', '"' + rom.as_posix() + '"', text)
            if text == rtl_text(chosen):
                shutil.copy2(chosen, target)
            else:
                target.write_text(text, encoding='utf-8')
        else:
            shutil.copy2(chosen, target)
        template = template.replace('{' + origin + '}', '{' + target.as_posix() + '}')
        row = {'kind': kind, 'path': str(target), 'sha256': c.sha(target),
               'origin': str(chosen), 'origin_sha256': c.sha(chosen)}
        records.append(row)
        if kind == 'design' and original.name in by_name:
            if normalized(rtl_text(target)) != normalized(rtl_text(chosen)):
                raise RuntimeError('non-ROM functional change: ' + original.name)
            compared.append({'name': original.name, 'cpu_tested_path': str(chosen),
                             'cpu_tested_sha256': c.sha(chosen), 'rc_sha256': c.sha(target),
                             'equivalence': 'EXACT_TEXT_EXCEPT_HASH_IDENTICAL_ROM_BINDING'})
        if normalized(rtl_text(original)) != normalized(text):
            patches.extend(difflib.unified_diff(rtl_text(original).splitlines(True),
                text.splitlines(True), fromfile='pin_repair/' + original.name, tofile='rc/' + original.name))
    lifecycle = source / 'vision_frame_rearm.sv'
    shutil.copy2(by_name[lifecycle.name], lifecycle)
    records.append({'kind': 'design', 'path': str(lifecycle), 'sha256': c.sha(lifecycle),
                    'origin': str(by_name[lifecycle.name]), 'origin_sha256': c.sha(by_name[lifecycle.name])})
    anchor = template.index('add_constraint ')
    template = template[:anchor] + 'add_design {' + lifecycle.as_posix() + '} -library work\n' + template[anchor:]
    headers = []
    # Snapshot the actual include inputs, without copying old build trees.
    include_dirs = re.findall(r'\{(A:/[^{}]+)\}', re.search(r'include_path \{(.*?)\} verilog_standard', template).group(1))
    include_dir = source / 'include'
    include_dir.mkdir(exist_ok=True)
    for directory in include_dirs:
        for header in Path(directory).glob('*.vh'):
            target = include_dir / header.name
            if target.exists() and c.sha(target) != c.sha(header):
                raise RuntimeError('header name collision')
            shutil.copy2(header, target)
            headers.append({'path': str(target), 'sha256': c.sha(target), 'origin': str(header)})
    template = re.sub(r'include_path \{.*?\} verilog_standard',
                      'include_path {{' + include_dir.as_posix() + '}} verilog_standard', template)
    template = template.replace('CLOSURE_PIN_REPAIR_COMPLETE', 'UNIFIED_RC_SYNTH_COMPLETE')
    (OUT / 'synth.tcl').write_text(template)
    (source / 'against_pin_repair.patch').write_text(''.join(patches))
    for name in BOUNDARIES:
        target = constraints / name
        shutil.copy2(HERE / name, target)
        records.append({'kind': 'postmap_constraint', 'path': str(target), 'sha256': c.sha(target),
                        'origin': str(HERE / name), 'origin_sha256': c.sha(HERE / name)})
    firmware = OUT / 'firmware'
    firmware.mkdir(exist_ok=True)
    for name in ['npu_service.c', 'build.sh']:
        shutil.copy2(nr.OUT / 'firmware' / name, firmware / name)
    build = (firmware / 'build.sh').read_text()
    build = cpu.replace(build, cpu.wsl(nr.OUT / 'firmware/npu_service.c'), cpu.wsl(firmware / 'npu_service.c'))
    (firmware / 'build.sh').write_bytes(build.replace('\r\n', '\n').encode())
    firmware_records = []
    for variant, reference in [('qualified_golden', nr.OUT / 'firmware/image'),
                               ('qualified_dynamic', c.OUT / 'dynamic_frames_r1/firmware/image')]:
        dest = firmware / variant
        dest.mkdir(exist_ok=True)
        for path in reference.iterdir():
            if path.suffix in ['.elf', '.bin', '.json', '.memh', '.map'] and path.is_file():
                target = dest / path.name
                shutil.copy2(path, target)
                firmware_records.append({'path': str(target), 'sha256': c.sha(target), 'origin': str(path)})
    physical_cpu = next(v for v in records if Path(v['path']).name == 'VexiiRiscv.v')
    sim_cpu = by_name['VexiiRiscv_freertos.v']
    cpu_diff = list(difflib.unified_diff(Path(physical_cpu['path']).read_text().splitlines(True),
        sim_cpu.read_text().splitlines(True), fromfile='rc_boot_cpu', tofile='qualified_app_cpu'))
    (source / 'cpu_app_entry.patch').write_text(''.join(cpu_diff))
    protected = dict(old['protected_inputs'])
    protected.update({v['path']: v['sha256'] for v in old['artifacts'] if v['path'].endswith('.adf')})
    protected.update(tested['source_sha256'])
    for name in ['NATIVE_REARM_CPU.json', 'DYNAMIC_TWO_FRAME.json', 'PIN_REPAIR.json']:
        path = c.EVIDENCE / name
        protected[str(path)] = c.sha(path)
    manifest = {'status': 'PREPARED_NOT_IMPLEMENTED', 'source_commit': subprocess.check_output(
        ['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
        'cpu_hz': 125000000, 'npu_hz': 50000000, 'enable_npu': 1, 'endpoint_mmio_id': '50313703',
        'inputs': records, 'rom_inputs': roms, 'headers': headers, 'firmware': firmware_records,
        'protected': protected, 'functional_source_comparison': compared,
        'cpu_entry_boundary': {'physical_reset_pc': '0x00002000', 'qualified_sim_reset_pc': '0x84300000',
             'diff': str(source / 'cpu_app_entry.patch'), 'qualification': 'APPLICATION_ENTRY_CPU_EXECUTION_ONLY_BOOT_EXECUTION_NOT_INHERITED'},
        'qualification': {'rearm': str(c.EVIDENCE / 'NATIVE_REARM_CPU.json'),
                          'dynamic': str(c.EVIDENCE / 'DYNAMIC_TWO_FRAME.json'),
                          'scope': 'FUNCTIONAL_HASH_REUSE_OF_UNCHANGED_NPU_REARM_CPU_APP_PATH_NOT_INHERITED_PHYSICAL_OR_BOOT_EXECUTION'},
        'lifecycle_contract': 'Integrated endpoint hardware, not test supervisor. Retirement+post copied/ACK+IRQ W1C before request; local queues and final AXI responses idle before four-phase reset; generation increments on release; weights and CPU/DDR untouched.',
        'baseline_resources': old['resources'], 'baseline_placement': old['placement'],
        'synthesis_script_sha256': c.sha(OUT / 'synth.tcl')}
    c.write(OUT / 'MANIFEST.json', manifest)
    c.write(EVIDENCE / 'MANIFEST.json', manifest)
    persist({'status': 'PREPARED', 'manifest_sha256': c.sha(OUT / 'MANIFEST.json'), 'stages': {}})
    print('UNIFIED_RC_PREPARED', len(records), len(headers), len(compared), flush=True)


def firmware():
    imp.no_other_heavy()
    check_locked()
    row = c.read(OUT / 'RESULT.json')
    if 'firmware' in row['stages']:
        raise RuntimeError('firmware build already recorded')
    command = ['wsl', '-d', 'Ubuntu-A', '--', 'env',
        'C10_FIRMWARE_OUT=' + cpu.wsl(OUT / 'firmware/sd_golden'), 'C10_RUN_MODE=GOLDEN_TEST',
        'C10_SIM_ONLY_PRELOADED=0', 'bash', cpu.wsl(OUT / 'firmware/build.sh')]
    if (OUT / 'firmware_build.json').exists():
        result = c.read(OUT / 'firmware_build.json')
        if result['command'] != command or c.sha(OUT / 'firmware_build.log') != result['log_sha256']:
            raise RuntimeError('completed firmware result changed')
    else:
        result = c.step(OUT, 'firmware_build', command, 150)
    files = [{'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
             for p in (OUT / 'firmware/sd_golden').glob('*') if p.suffix in ['.elf', '.bin', '.json', '.map'] and p.is_file()]
    row['stages']['firmware'] = dict(result, artifacts=files,
        actual_service={'path': str(OUT / 'firmware/npu_service.c'), 'sha256': c.sha(OUT / 'firmware/npu_service.c')},
        build_script_sha256=c.sha(OUT / 'firmware/build.sh'),
        qualification='BUILD_ONLY_REAL_SD_REQUIRED_NOT_EXECUTED_NOT_BOARD')
    persist(row)
    if result['exit_code']:
        raise RuntimeError('firmware build failed')
    print('UNIFIED_SD_FIRMWARE_BUILD_PASS_NOT_EXECUTED', flush=True)


def map_constraints():
    """Expand only proven first-stage/owned-payload boundaries from this VM."""
    from scf_generate import primitives
    row = c.read(OUT / 'RESULT.json')
    leaf = primitives(Path(row['vm']['path']))
    if c.sha(row['vm']['path']) != row['vm']['sha256']:
        raise RuntimeError('synth VM changed')
    lines, groups = [], []
    def regs(prefix, stem):
        return [p for p, kind in leaf if p.startswith(prefix + '/') and '/' not in p[len(prefix) + 1:]
                and kind.startswith('GTP_DFF') and re.match(re.escape(stem) + r'(?:\[|_vname$|$)', p.rsplit('/', 1)[1])]
    def add(name, src, dst, bound, skew=False):
        if not src or not dst:
            raise RuntimeError('empty actual synth boundary: ' + name)
        # PDS dev_map canonicalizes scalar output FF _vname aliases. This
        # exact behavior was established by the preserved IRQ SCF experiment.
        src = [p[:-6] if p.endswith('_vname') else p for p in src]
        dst = [p[:-6] if p.endswith('_vname') else p for p in dst]
        a = '[get_cells {' + ' '.join(src) + '}]'
        b = '[get_pins {' + ' '.join(p + '/D' for p in dst) + '}]'
        lines.append('set_max_delay -datapath_only ' + str(bound) + ' -from ' + a + ' -to ' + b)
        if skew:
            lines.append('set_max_skew ' + str(bound) + ' -from ' + a + ' -to ' + b)
        lines.append('set_false_path -hold -from ' + a + ' -to ' + b)
        groups.append({'boundary': name, 'sources': src, 'destinations': dst, 'bound_ns': bound, 'skew': skew})
    rg = 'u_ethernet_video_link/u_gmii_packet_cdc'
    for stem, sink in [('wptr', 'wptr_gray_rsync1'), ('rptr', 'rptr_gray_wsync1')]:
        add(rg + '/' + stem, regs(rg, stem + '_gray') + regs(rg, stem + '_bin'), regs(rg, sink), 3.6, True)
    native = ['control_cdc/u_' + ch + '/u_fifo' for ch in ['wreq', 'wrsp', 'rreq', 'rrsp']]
    native += ['shared_reads/command_cdc/u_fifo', 'writer/packets/u_fifo', 'writer/acknowledgments/u_fifo']
    native += ['shared_reads/clients[%d].response_cdc/u_fifo' % i for i in [0, 1, 5]]
    native = ['g_npu.u_npu_endpoint/' + p for p in native]
    fifos = ['u_ddr_axi_cdc/u_' + ch + '/u_fifo' for ch in ['aw', 'w', 'b', 'ar', 'r']]
    for fifo in fifos + native:
        if not fifo.endswith('control_cdc/u_wrsp/u_fifo'):
            ram = [p for p, k in leaf if p.startswith(fifo + '/mem') and k.startswith(('GTP_DRM', 'GTP_RAM'))]
            add(fifo + '/payload', ram, regs(fifo, 'rd_data'), 8.0)
        if fifo in native:
            for direction, sink in [('wr', 'wr_gray_rd_sync1'), ('rd', 'rd_gray_wr_sync1')]:
                add(fifo + '/' + direction, regs(fifo, direction + '_gray') + regs(fifo, direction + '_bin'), regs(fifo, sink), 4.0, True)
    prefix = 'g_npu.u_npu_endpoint/irq_boundary'
    add(prefix, regs(prefix, 'irq_source'), regs(prefix, 'irq_meta'), 8.0)
    prefix = 'g_npu.u_npu_endpoint/lifecycle'
    for source, sink in [('reset_request', 'req_meta'), ('reset_ack', 'ack_meta')]:
        add(prefix + '/' + source, regs(prefix, source), regs(prefix, sink), 8.0)
    path = OUT / 'constraints/exact_synth.scf'
    if path.exists():
        raise RuntimeError('do not regenerate completed constraint candidate')
    path.write_text('# Exact primitive instances from this RC synth VM; first stages only.\n' + '\n'.join(lines) + '\n')
    result = {'status': 'GENERATED_NOT_YET_DEVICE_MAP_VERIFIED', 'path': str(path), 'sha256': c.sha(path),
              'netlist_sha256': row['vm']['sha256'], 'primitive_count': len(leaf),
              'constraint_count': len(lines), 'groups': groups}
    c.write(EVIDENCE / 'MAP_CONSTRAINTS.json', result)
    print('EXACT_RC_BOUNDARIES_GENERATED', len(groups), len(lines), flush=True)


def directed():
    import os
    imp.no_other_heavy()
    manifest = check_locked()
    row = c.read(OUT / 'RESULT.json')
    if 'directed' in row['stages']:
        raise RuntimeError('directed already recorded')
    base = c.read(c.EVIDENCE / 'REARM_VERILATOR_r1.json')['source_sha256']
    by_name = {Path(v['path']).name: Path(v['path']) for v in manifest['inputs'] if v['kind'] == 'design'}
    sources = [by_name.get(Path(p).name, Path(p)) for p in base if not p.endswith('tb_rearm.sv')]
    # The same protocol stimulus, now bound to the release-candidate writer.
    sources.append(HERE / 'tb_rearm.sv')
    results = {}
    for engine in ['modelsim', 'verilator']:
        folder = OUT / ('directed_' + engine)
        folder.mkdir(exist_ok=False)
        if engine == 'modelsim':
            tool = Path('A:/modletech64_2020.4/win64')
            temp = folder / 'temp'
            temp.mkdir()
            env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
            script = folder / 'run.do'
            script.write_text('onerror {quit -force -code 1}\nonbreak {quit -force -code 1}\nrun -all\nif {![file exists qualification.done]} {quit -force -code 2}\nquit -force -code 0\n')
            commands = [('library', [tool / 'vlib.exe', 'work'], 30),
                        ('compile', [tool / 'vlog.exe', '-sv', *sources], 90),
                        ('execute', [tool / 'vsim.exe', '-c', '-t', '1ps', 'work.tb_rearm', '-do', script], 60)]
        else:
            env = None
            obj = '/tmp/c10-unified-rc1-rearm-obj'
            commands = [('compile', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--',
                'verilator', '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '2', '--top-module', 'tb_rearm',
                '--Mdir', obj, '-o', 'sim', *[cpu.wsl(p) for p in sources]], 150),
                ('execute', ['wsl', '-d', 'Ubuntu-A', '--cd', cpu.wsl(folder), '--', 'timeout', '30s', obj + '/sim'], 40)]
        steps = []
        for name, command, budget in commands:
            step = c.step(folder, name, command, budget, env=env)
            steps.append(step)
            if step['exit_code']:
                break
        log = (folder / 'execute.log').read_text(errors='replace') if (folder / 'execute.log').exists() else ''
        valid = len(steps) == len(commands) and all(v['exit_code'] == 0 for v in steps)
        valid = valid and 'CLOSURE_REARM_PASS generations=3 bytes=512 negative_cases=4' in log and (folder / 'qualification.done').exists()
        results[engine] = {'status': 'PASS' if valid else 'FAIL', 'steps': steps,
                          'source_sha256': {str(p): c.sha(p) for p in sources}}
        row['stages']['directed'] = results
        persist(row)
        if not valid:
            raise RuntimeError('preserve first directed failure')
    c.write(EVIDENCE / 'DIRECTED.json', results)
    print('UNIFIED_TWO_TOOL_REARM_PASS', flush=True)


def recover_ip_snapshot():
    imp.no_other_heavy()
    manifest = check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'FAIL_SYNTH' or 'resources' in row:
        raise RuntimeError('recovery only before any successful synthesis')
    archive = OUT / 'compile_failure_ip_dependency'
    error = (archive if archive.exists() else OUT) / 'prj_tasks/syn_1/compile/run.log'
    errors = [v for v in error.read_text(errors='replace').splitlines() if v.startswith('E:')]
    if len(errors) != 1 or "'pll' is referenced to undefined module" not in errors[0]:
        raise RuntimeError('not the diagnosed IDF dependency packaging failure')
    if not archive.exists():
        archive.mkdir()
        for name in ['MANIFEST.json', 'RESULT.json', 'synthesis.json', 'synthesis.log', 'synth.tcl']:
            shutil.copy2(OUT / name, archive / name)
    # Native paths, one verified workspace, move only the ended local task tree.
    for path in [PROJECT, OUT / 'prj_tasks']:
        if not path.exists() and (archive / path.name).exists():
            continue
        if not path.resolve().is_relative_to(OUT.resolve()) if sys.version_info >= (3, 9) else path.parent.resolve() != OUT.resolve():
            raise RuntimeError('move target escaped RC')
        children = [path] + (list(path.rglob('*')) if path.is_dir() else [])
        if any(getattr(p.lstat(), 'st_file_attributes', 0) & 0x400 for p in children):
            raise RuntimeError('reparse point in failed build; no move')
        shutil.move(str(path), str(archive / path.name))
    script = (OUT / 'synth.tcl').read_text()
    dependencies = []
    for item in manifest['inputs']:
        if not item['path'].endswith('.idf'):
            continue
        origin = Path(item['origin'])
        directory = OUT / 'ip' / origin.stem
        directory.mkdir(parents=True, exist_ok=True)
        names = {node.get('pathname') for node in ET.parse(origin).getroot().findall('./file_list/source/file')
                 if node.get('pathname')}
        names.add(origin.name)
        # Transitive encrypted RTL is retained in its original relative tree.
        names.update(str(p.relative_to(origin.parent)) for p in origin.parent.rglob('*')
                     if p.suffix.lower() in ['.v', '.sv', '.vp', '.vh', '.mem', '.memh', '.fdc', '.scf'] and p.is_file())
        for name in sorted(names):
            source = origin.parent / name
            if not source.is_file():
                raise RuntimeError('missing IDF source dependency: ' + str(source))
            target = directory / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            dependencies.append({'path': str(target), 'sha256': c.sha(target), 'origin': str(source)})
        target = directory / origin.name
        script = script.replace('{' + Path(item['path']).as_posix() + '}', '{' + target.as_posix() + '}')
        item['path'] = str(target)
        item['sha256'] = c.sha(target)
    manifest['headers'] += dependencies
    manifest['packaging_recovery'] = {'archive': str(archive), 'first_error': errors[0],
        'failed_compile_log_sha256': c.sha(archive / 'prj_tasks/syn_1/compile/run.log'),
        'change': 'Snapshot original IDF and all declared/transitive relative files. No RTL/ROM bytes changed, no completed synthesis repeated.'}
    (OUT / 'synth.tcl').write_text(script)
    manifest['synthesis_script_sha256'] = c.sha(OUT / 'synth.tcl')
    for name in ['MANIFEST.json']:
        c.write(OUT / name, manifest)
        c.write(EVIDENCE / name, manifest)
    row['status'] = 'PREPARED'
    row['manifest_sha256'] = c.sha(OUT / 'MANIFEST.json')
    row['packaging_failure'] = manifest['packaging_recovery']
    row['stages']['compile_failed'] = row['stages'].pop('synth')
    persist(row)
    # The next compiler writes new result/log names only after the old copies
    # have been archived and hashed above.
    print('IDF_RELATIVE_DEPENDENCIES_RESTORED', len(dependencies), flush=True)


def synth():
    imp.no_other_heavy()
    m = check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PREPARED' or any(row['stages']['directed'][k]['status'] != 'PASS' for k in ['modelsim', 'verilator']):
        raise RuntimeError('directed gate')
    row['status'] = 'RUNNING_SYNTH'
    persist(row)
    result = c.step(OUT, 'synthesis', [c.PDS, '-file', OUT / 'synth.tcl'], 1900)
    log = (OUT / 'synthesis.log').read_text(errors='replace')
    valid = not result['exit_code'] and imp.states(PROJECT).get('Synthesize') == 'OK' and 'UNIFIED_RC_SYNTH_COMPLETE' in log and not re.search(r'(?m)^E:', log)
    spec = importlib.util.spec_from_file_location('native_rc_resources', c.REPO / 'experiments/vision_native/run.py')
    native = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(native)
    row['stages']['synth'] = result
    row['status'] = 'PASS_SYNTH_PENDING_INIT' if valid else 'FAIL_SYNTH'
    if valid:
        row['resources'] = native.resource_values(log)
        row['deltas'] = {k: v - m['baseline_resources'][k] for k, v in row['resources'].items()}
        for ext in ['vm', 'adf', 'snr']:
            path = OUT / ('prj_tasks/syn_1/synthesize/' + c.TOP + ('' if ext == 'snr' else '_syn') + '.' + ext)
            row[ext] = {'path': str(path), 'sha256': c.sha(path), 'bytes': path.stat().st_size}
    persist(row)
    if not valid:
        raise RuntimeError('synthesis failed')
    image = next(v['path'] for v in m['rom_inputs'] if v['relative_path'].endswith('boot_image.memh'))
    for name, tool, args in [
        ('boot_audit', 'audit_c10_boot_init.py', ['--netlist', row['vm']['path'], '--image', image, '--check-lanes', '--out', EVIDENCE / 'BOOT_INIT.json']),
        ('synth_timing', 'summarize_c10_synthesis_timing.py', ['--report', row['snr']['path'], '--out', EVIDENCE / 'SYNTHESIS_TIMING.json'])]:
        test = c.step(OUT, name, ['py', '-3', '-X', 'utf8', c.REPO / 'tools' / tool, *args], 120)
        if test['exit_code']:
            raise RuntimeError('actual INIT/timing collection failed')
    r = row['resources']
    if r['drm'] > 260 or r['apm'] > 170 or r['lut'] > 60000 or r['ff'] > 52000:
        raise RuntimeError('unexpected resource growth')
    row['status'] = 'PASS_SYNTH_INIT'
    row['boot_audit_sha256'] = c.sha(EVIDENCE / 'BOOT_INIT.json')
    persist(row)
    print(row['status'], r, flush=True)


def physical(stage):
    imp.no_other_heavy()
    check_locked()
    row = c.read(OUT / 'RESULT.json')
    expected = {'dev_map': 'PASS_SYNTH_INIT', 'place': 'PASS_DEV_MAP', 'route': 'PASS_PLACE', 'route_optimize': 'PASS_ROUTE'}[stage]
    if row['status'] != expected or stage in row['stages']:
        raise RuntimeError('no repeated physical stage')
    script = 'open_project {' + PROJECT.as_posix() + '}\nset_option max_threads 16\n'
    if stage == 'dev_map':
        exact = c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')
        if c.sha(exact['path']) != exact['sha256']:
            raise RuntimeError('generated SCF changed')
        script += 'add_constraint {' + Path(exact['path']).as_posix() + '}\n'
    script += '''set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
'''
    minutes = {'dev_map': 5, 'place': 15, 'route': 30, 'route_optimize': 15}[stage]
    script += ('launch_tasks [get_tasks pnr_1] -to_action ' + stage + '\n'
        'set code [catch {wait_on_tasks [get_tasks pnr_1] -to_action ' + stage + ' -timeout ' + str(minutes) + '} message]\n'
        'puts "UNIFIED_RC_WAIT code=$code message=$message"\n'
        'if {$code} {catch {stop_flow -all}; save_project; exit 2}\n'
        'save_project\nputs "UNIFIED_RC_PHYSICAL_COMPLETE"\nexit\n')
    path = OUT / (stage + '.tcl')
    path.write_text(script)
    row['status'] = 'RUNNING_' + stage.upper()
    persist(row)
    result = c.step(OUT, stage, [c.PDS, '-file', path], minutes * 60 + 60)
    log = (OUT / (stage + '.log')).read_text(errors='replace')
    title = {'dev_map': 'Device Map', 'place': 'Place', 'route': 'Route', 'route_optimize': 'Route Optimize'}[stage]
    valid = not result['exit_code'] and imp.states(PROJECT).get(title) == 'OK' and 'UNIFIED_RC_PHYSICAL_COMPLETE' in log and not re.search(r'(?m)^E:', log)
    unexpected = bool(re.search(r'Executing\s*:\s*(compile|synthesize)\s', log))
    valid = valid and not unexpected
    row['stages'][stage] = dict(result, unexpected_resynthesis=unexpected, script_sha256=c.sha(path))
    row['status'] = ('PASS_' if valid else 'FAIL_') + stage.upper()
    if stage == 'dev_map' and valid:
        report = OUT / 'prj_tasks/pnr_1/device_map/constraint_check.ccr'
        text = report.read_text()
        exact = c.read(EVIDENCE / 'MAP_CONSTRAINTS.json')
        expected = 'Found 0 error(s), 0 critical warning(s), 0 warning(s), out of %d constraint(s)' % exact['constraint_count']
        valid = expected in text
        row['stages'][stage]['constraint_check'] = {'path': str(report), 'sha256': c.sha(report), 'expected': expected}
        if not valid:
            row['status'] = 'FAIL_MAP_CONSTRAINT_AUDIT'
    if stage == 'place' and valid:
        sys.path.insert(0, str(c.REPO / 'tools'))
        from summarize_c10_placement import parse
        summary = parse(OUT / 'prj_tasks/pnr_1/place_route/place.cgs')
        row['placement'] = {'worst_percent': summary['worst_windows'][0]['congestion_percent'],
            'over100': summary['windows_over_100_percent'], 'over200': len(summary['windows_over_200_percent']),
            'wirelength': summary['placement_metrics']['final_ep_fp']['wire_length_raw']}
        bindings = [v.split('|') for v in (OUT / ('prj_tasks/pnr_1/place_route/' + c.TOP + '_prr_place.prt')).read_text().splitlines()]
        bindings = [v for v in bindings if len(v) == 7 and v[4]]
        row['pin_bindings'] = {v[4]: {'pad': v[0], 'constrained': v[6]} for v in bindings}
        expected_pads = c.read(c.EVIDENCE / 'PIN_REPAIR.json')['expected_tx_pads']
        if len(bindings) != 153 or any(v[6] != 'YES' or (v[4] in expected_pads and v[0] != expected_pads[v[4]]) for v in bindings):
            valid = False
            row['status'] = 'FAIL_PIN_AUDIT'
    if stage == 'route':
        routed = (OUT / 'prj_tasks/pnr_1/place_route/run_route.log').read_text(errors='replace')
        counts = re.findall(r'Unrouted general nets.*?:\s*(\d+)\(overused:\s*(\d+)\)', routed)
        success = re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)', routed)
        row['route_final_unrouted_overused'] = list(map(int, counts[-1])) if counts else None
        row['route_success_counts'] = success[-1] if success else None
        # Tool versions may report final success without repeating overlap.
        final_counts = re.findall(r'Unrouted nets at iteration \d+ \([^\n]*\):\s*(\d+)', routed)
        final_zero = bool(final_counts) and int(final_counts[-1]) == 0
        valid = valid and row['route_final_unrouted_overused'] == [0, 0] and final_zero
        valid = valid and bool(success) and int(success[-1][0]) == int(success[-1][1]) and 'has been routed successfully.' in routed
        row['status'] = 'PASS_ROUTE' if valid else 'FAIL_ROUTE_EVIDENCE'
    row['artifacts'] = [{'path': str(p), 'sha256': c.sha(p), 'bytes': p.stat().st_size}
        for p in (OUT / 'prj_tasks/pnr_1').rglob('*') if p.is_file() and p.suffix in ['.adf', '.prt', '.plr', '.cgs', '.dmr', '.ror']]
    persist(row)
    check_locked()
    print(row['status'], result['seconds'], flush=True)
    if not valid:
        raise RuntimeError('first physical failure; do not retry without diagnosis')


def collect_route():
    """Recover only the diagnosed log-format collection failure; run no EDA."""
    imp.no_other_heavy()
    check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'FAIL_ROUTE_EVIDENCE':
        raise RuntimeError('not the preserved collector failure')
    c.write(EVIDENCE / 'ROUTE_COLLECTION_FAILURE.json', row)
    step = row['stages']['route']
    if c.sha(OUT / 'route.log') != step['log_sha256'] or step['exit_code'] or step['unexpected_resynthesis']:
        raise RuntimeError('original route process did not complete cleanly')
    if imp.states(PROJECT).get('Route') != 'OK':
        raise RuntimeError('project is not actually routed')
    for item in row['artifacts']:
        if c.sha(item['path']) != item['sha256']:
            raise RuntimeError('completed route artifact changed')
    log = (OUT / 'prj_tasks/pnr_1/place_route/run_route.log').read_text()
    counts = re.findall(r'Total net:\s*(\d+),\s*route succeed net:\s*(\d+)', log)
    general = re.findall(r'Unrouted general nets.*?:\s*(\d+)\(overused:\s*(\d+)\)', log)
    final = re.findall(r'Unrouted nets at iteration \d+ \([^\n]*\):\s*(\d+)', log)
    if not counts or int(counts[-1][0]) != int(counts[-1][1]) or int(counts[-1][0]) < 90000:
        raise RuntimeError('missing all-net success census')
    if not general or general[-1] != ('0', '0') or not final or int(final[-1]) != 0 or 'has been routed successfully.' not in log:
        raise RuntimeError('route incomplete or resource overuse')
    row.update(status='PASS_ROUTE', route_success_counts=list(map(int, counts[-1])),
               route_final_unrouted_overused=[0, 0], route_final_all_unrouted=0)
    row['route_collection_recovery'] = {
        'action': 'READ_ONLY_LOG_FORMAT_FIX_NO_ROUTE_RERUN',
        'original_failure_sha256': c.sha(EVIDENCE / 'ROUTE_COLLECTION_FAILURE.json'),
        'route_log_sha256': c.sha(OUT / 'prj_tasks/pnr_1/place_route/run_route.log')}
    persist(row)
    print('PASS_ROUTE_READ_ONLY_COLLECTION', row['route_success_counts'], flush=True)


def sta(collect_only=False, extra_skew_ns=(), report_folder='explicit_sta',
        failure_record='STA_ENTRY_FAILURE.json'):
    imp.no_other_heavy()
    check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PASS_ROUTE_OPTIMIZE':
        raise RuntimeError('optimized routed RC required')
    folder = OUT / report_folder
    if not collect_only:
        folder.mkdir(exist_ok=False)
    protected = {v['path']: v['sha256'] for v in row['artifacts']}
    protected[str(PROJECT)] = c.sha(PROJECT)
    script = folder / 'report.tcl'
    content = ('open_project {' + PROJECT.as_posix() + '}\nopen_design -action route_optimize\n' +
        ''.join('source {' + (OUT / 'constraints' / name).as_posix() + '}\n' for name in BOUNDARIES) +
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'
        'puts "UNIFIED_RC_STA_COMPLETE"\nexit\n')
    if collect_only:
        if script.read_text() != content:
            raise RuntimeError('completed STA script changed')
        step = c.read(folder / 'report.json')
        if c.sha(folder / 'report.log') != step['log_sha256']:
            raise RuntimeError('completed STA log changed')
    else:
        script.write_text(content)
        step = c.step(folder, 'report', [c.PDS, '-file', script], 360)
    log = (folder / 'report.log').read_text(errors='replace')
    errors = [v for v in log.splitlines() if v.startswith(('E:', 'C:')) and 'STA-3009: The clock clk_25M is not connected' not in v]
    if (step['exit_code'] or errors or 'UNIFIED_RC_STA_COMPLETE' not in log) and not collect_only:
        c.write(EVIDENCE / failure_record, {'step': step, 'errors': errors})
        raise RuntimeError('STA entry failure')
    startup_diagnostics = []
    if collect_only:
        first = c.read(EVIDENCE / failure_record)
        if first['step']['log_sha256'] != step['log_sha256'] or first['errors'] != errors:
            raise RuntimeError('not the original strict failure')
        start = log.index('Executing : source ' + (OUT / 'constraints' / BOUNDARIES[0]).as_posix())
        startup_diagnostics = [v for v in log[:start].splitlines() if v in errors]
        remaining = [v for v in log[start:].splitlines() if v in errors]
        expected = {12, 13, 32, 33, 48, 49, 64, 65, 72, 73, 80, 81, 88, 89}
        actual_lines = []
        for diagnostic in startup_diagnostics:
            match = re.match(r'^C: SDC-2039: \[.+/exact_synth.scf\(line number: (\d+)\)\]', diagnostic)
            if not match:
                raise RuntimeError('unknown startup diagnostic')
            actual_lines.append(int(match.group(1)))
        if step['exit_code'] or remaining or len(actual_lines) != 14 or set(actual_lines) != expected or 'UNIFIED_RC_STA_COMPLETE' not in log:
            raise RuntimeError('not the proven 14 stale RAM-alias diagnostics')
    for name in BOUNDARIES:
        if 'Executing : source ' + (OUT / 'constraints' / name).as_posix() + ' successfully.' not in log:
            raise RuntimeError('mapped constraints did not load: ' + name)
    timing.extract(OUT, 'route_optimize', EVIDENCE / 'TIMING.json')
    actual = c.read(EVIDENCE / 'TIMING.json')
    root = Path(actual['database_root'])
    from pin_repair import audit_reported_constraints
    coverage = audit_reported_constraints(root, extra_skew_ns=extra_skew_ns)
    c.write(EVIDENCE / 'CONSTRAINT_COVERAGE.json', coverage)
    boundary_checks = {}
    for corner in ['slow', 'fast']:
        path = root / ('exception_report_' + corner + '_set_max_delay_setup.db')
        exceptions = timing.tables(path)[0]['rows']
        names = {'req_meta': 'reset_request', 'ack_meta': 'reset_ack'}
        for sink, source in names.items():
            found = [r for r in exceptions if '/lifecycle/' + sink + '/' in r['End Point']]
            if len(found) != 1 or '/lifecycle/' + source + '/' not in found[0]['Start Point'] or float(found[0]['Slack']) < 0:
                raise RuntimeError('rearm first-stage coverage missing or failing')
            boundary_checks[corner + '/' + sink] = found
        for name in ['mpw', 'skew', 'path_max_skew']:
            summary = timing.tables(root / ('report_timing_' + corner + '_' + name + '.db'))[0]
            bad = [r for r in summary['rows'] if any(int(r.get(k, '0')) for k in ['Failing Endpoints', 'Failing End Point']) or (name == 'path_max_skew' and r.get('Slack') and float(r['Slack']) < 0)]
            if bad:
                raise RuntimeError('pulse/skew failure')
    for path, digest in protected.items():
        if c.sha(path) != digest:
            raise RuntimeError('STA changed physical inputs')
    valid = not any(actual['failing_clock_pairs'].values())
    row['stages']['sta'] = dict(step, constraints=[{'path': str(OUT / 'constraints' / p), 'sha256': c.sha(OUT / 'constraints' / p)} for p in BOUNDARIES],
                               rearm_first_stage_coverage=boundary_checks,
                               fifo_gray_irq_coverage_sha256=c.sha(EVIDENCE / 'CONSTRAINT_COVERAGE.json'),
                               startup_alias_diagnostics=startup_diagnostics,
                               entry='EXPLICIT_MAPPED_BOUNDARY_SOURCE; DEFAULT_GUI_CONSTRAINTS_NOT_SIGNED_OFF',
                               collection='READ_ONLY_COMPLETED_REPORT_NO_STA_RERUN' if collect_only else 'STRICT_INITIAL_COLLECTION')
    row['status'] = 'PASS_ROUTE_REPORTED_STA_IO_DRC_PENDING' if valid else 'ROUTE_PASS_STA_FAIL'
    row['io_signoff'] = 'PENDING_REAL_EXTERNAL_CONTRACTS'
    row['drc'] = 'PENDING_INDEPENDENT_SUPPORTED_CHECK'
    row['bitstream'] = 'NOT_GENERATED'
    row['board'] = 'NOT_RUN'
    persist(row)
    print(row['status'], flush=True)


def collect_sta():
    sta(collect_only=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'firmware', 'directed', 'recover_ip_snapshot', 'map_constraints', 'synth', 'dev_map', 'place', 'route', 'collect_route', 'route_optimize', 'sta', 'collect_sta', 'verify'])
    args = parser.parse_args()
    if args.stage in ['prepare', 'firmware', 'directed', 'recover_ip_snapshot', 'map_constraints', 'synth', 'collect_route', 'sta', 'collect_sta']:
        globals()[args.stage]()
    elif args.stage == 'verify':
        check_locked()
        print('UNIFIED_RC_INPUTS_UNCHANGED')
    else:
        physical(args.stage)
