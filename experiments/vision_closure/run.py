"""Isolated closure experiments; never overwrite the qualified native Route."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET

REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_native_r1')
OUT = BASE.parent / 'vision_closure_r1'
EVIDENCE = REPO / 'evidence/C10_VISION_CLOSURE_20261030'
TOP = 'd750_b044_lcd_touch_integration'
PDS = 'A:/pango/PDS_2025.2-ads/bin/pds_shell.exe'


def sha(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def step(folder, name, command, budget, env=None):
    folder.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    row = {'status': 'RUNNING', 'command': list(map(str, command)), 'budget_seconds': budget,
           'started': datetime.now().astimezone().isoformat()}
    write(folder / (name + '.json'), row)
    with (folder / (name + '.log')).open('wb') as log:
        try:
            p = subprocess.run(row['command'], cwd=folder, stdout=log, stderr=subprocess.STDOUT, timeout=budget, env=env)
            row.update(exit_code=p.returncode, status='FINISHED' if p.returncode == 0 else 'FAIL_TOOL_EXIT')
        except subprocess.TimeoutExpired:
            row.update(exit_code=124, status='FAIL_TIMEOUT')
    row.update(seconds=round(time.monotonic() - started, 3), log_sha256=sha(folder / (name + '.log')))
    write(folder / (name + '.json'), row)
    return row


def prepare():
    OUT.mkdir(exist_ok=False)
    src = BASE / 'diagnostic_route_r1'
    actual = read(REPO / 'evidence/C10_VISION_NATIVE_20261030/ROUTE_AUDIT.json')
    adf = Path(actual['database']['path'])
    if sha(adf) != actual['database']['sha256']:
        raise RuntimeError('original routed ADF mismatch')
    protected = {str(adf): sha(adf), str(src / 'capacity_soc.pds'): sha(src / 'capacity_soc.pds')}
    dest = OUT / 'resta_r1'
    dest.mkdir()
    tree = ET.parse(src / 'capacity_soc.pds')
    # Files listed in the project are copied only for task databases. Source
    # and original constraints become absolute read-only references.
    for node in tree.iter():
        for key in ['file', 'name']:
            value = node.get(key, '')
            if not value or not (key == 'file' or node.tag == 'file'):
                continue
            origin = (src / value).resolve()
            if value.replace('\\', '/').startswith('prj_tasks/') and origin.is_file():
                target = dest / value
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(origin, target)
            else:
                node.set(key, origin.as_posix())
                if origin.is_file() and origin.suffix.lower() == '.fdc':
                    protected[str(origin)] = sha(origin)
        if node.tag == 'option' and node.get('name') == 'include_path':
            for item in node.findall('./list/item'):
                item.set('value', (src / item.get('value')).resolve().as_posix())
    relative = adf.relative_to(src)
    target = dest / relative
    if not target.exists():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(adf, target)
    if sha(target) != sha(adf):
        raise RuntimeError('copied Route SHA differs')
    tree.write(dest / 'capacity_soc.pds', encoding='UTF-8', xml_declaration=True)
    write(OUT / 'BASELINE_LOCK.json', {'source_commit': subprocess.check_output(
        ['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip(),
        'protected_files': protected, 'routed_copy': str(target), 'routed_sha256': sha(target),
        'disk_free_bytes': {drive: shutil.disk_usage(drive + ':/').free for drive in ['A', 'C', 'D']},
        'scope': 'ORIGINAL_ROUTE_UNCHANGED_CONSTRAINT_ONLY_COPY_NOT_NEW_RTL_SIGNOFF'})
    print('PREPARED ' + str(dest))


def inspect():
    folder = OUT / 'resta_r1'
    script = folder / 'inspect.tcl'
    script.write_text('open_project {' + (folder / 'capacity_soc.pds').as_posix() + '}\n'
        'open_design -action route\n'
        'puts "CLOSURE_STA_COMMANDS [lsort [info commands *tim*]]"\n'
        'puts "CLOSURE_FDC_COMMANDS [lsort [info commands *fdc*]]"\n'
        'puts "CLOSURE_READ_COMMANDS [lsort [info commands *read*]]"\n'
        'foreach cmd {report_path_timing read_fdc read_sdc read_timing_constraint update_timing reset_timing} {\n'
        ' if {[llength [info commands $cmd]]} {help $cmd}\n}\n'
        'puts "CLOSURE_SYNC_PINS [get_pins {*u_gmii_packet_cdc*wptr_gray_rsync1*/D* *u_gmii_packet_cdc*rptr_gray_wsync1*/D*}]"\n'
        'puts "CLOSURE_FIFO_RAM [get_pins {*u_ddr_axi_cdc*u_w*u_fifo*ram*/CLK *u_ddr_axi_cdc*u_r*u_fifo*ram*/CLK}]"\n'
        'puts "CLOSURE_INSPECT_COMPLETE"\nexit\n', encoding='utf-8')
    print(step(folder, 'inspect', [PDS, '-file', script], 240))
    verify()


def resta(attempt=1):
    folder = OUT / ('resta_r' + str(attempt))
    if attempt > 1 and not folder.exists():
        folder.mkdir()
        shutil.copytree(OUT / 'resta_r1/prj_tasks', folder / 'prj_tasks')
        shutil.copy2(OUT / 'resta_r1/capacity_soc.pds', folder / 'capacity_soc.pds')
    if (folder / 'timing_cdc.json').exists():
        raise RuntimeError('no repeat of completed same-input re-STA')
    fdc = folder / 'cdc_boundaries.fdc'
    shutil.copy2(REPO / 'experiments/vision_closure/cdc_boundaries.fdc', fdc)
    script = folder / 'timing.tcl'
    script.write_text('open_project {' + (folder / 'capacity_soc.pds').as_posix() + '}\n'
        'set_option max_threads 8\nopen_design -action route\n'
        'help report_timing\nhelp export_timing_constraint\n'
        'source {' + fdc.as_posix() + '}\n'
        'report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew\n'
        'puts "CLOSURE_CONSTRAINT_RESTA_COMPLETE_NO_FLOW_NO_SAVE"\nexit\n', encoding='utf-8')
    row = step(folder, 'timing_cdc', [PDS, '-file', script], 420)
    log = (folder / 'timing_cdc.log').read_text(errors='replace')
    row['blocking_diagnostics'] = [line for line in log.splitlines() if line.startswith(('E:', 'C:'))
        and 'STA-3009: The clock clk_25M is not connected to any clock endpoints' not in line]
    row['status'] = ('PASS_TOOL_CONSTRAINT_RESTA_NOT_SIGNOFF' if row['exit_code'] == 0 and
        'CLOSURE_CONSTRAINT_RESTA_COMPLETE_NO_FLOW_NO_SAVE' in log and
        not row['blocking_diagnostics'] else 'FAIL_RESTA_OR_CONSTRAINT_OBJECTS')
    write(folder / 'timing_cdc.json', row)
    print(row)
    verify()


def verify():
    lock = read(OUT / 'BASELINE_LOCK.json')
    for name, digest in lock['protected_files'].items():
        if sha(name) != digest:
            raise RuntimeError('protected original changed: ' + name)
    if sha(lock['routed_copy']) != lock['routed_sha256']:
        raise RuntimeError('routed copy changed')
    print('BASELINE_SHA_PRESERVED')


def units(selected='all', attempt=1):
    cases = {
        'irq': [REPO / 'experiments/vision_closure/vision_irq_cdc.sv'],
        'events': [REPO / 'experiments/vision_closure/vision_irq_events.sv'],
        'fifo': [REPO / 'third_party/p125-npu/rtl/p125_npu_c10_20261028/async_fifo_gray.sv'],
        'packet': [Path('A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/gmii_packet_slot_cdc.sv'),
                   Path('A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/rst_sync.sv')]
    }
    all_rows = read(EVIDENCE / 'DIRECTED.json') if (EVIDENCE / 'DIRECTED.json').exists() else {}
    for name, sources in cases.items():
        if selected != 'all' and name != selected:
            continue
        sources = sources + [REPO / ('experiments/vision_closure/tb_' + name + '.sv')]
        locked = {str(p): sha(p) for p in sources}
        folder = OUT / ('unit_' + name + ('_r' + str(attempt) if attempt > 1 else ''))
        if folder.exists() and not (folder / 'qualification.done').exists() and not (folder / 'modelsim.done').exists():
            folder.rename(OUT / ('unit_' + name + '_first_failure'))
        folder.mkdir(exist_ok=False)
        tool = 'A:/modletech64_2020.4/win64/'
        script = folder / 'run.do'
        script.write_text('onerror {quit -force -code 1}\nonbreak {quit -force -code 1}\nrun -all\n'
            'if {![file exists qualification.done]} {quit -force -code 2}\nquit -force -code 0\n')
        library = step(folder, 'vlib', [tool + 'vlib.exe', 'work'], 30)
        compile_ms = step(folder, 'vlog', [tool + 'vlog.exe', '-sv', *sources], 60)
        if library['exit_code'] or compile_ms['exit_code']:raise RuntimeError(name+' ModelSim compile')
        modelsim = step(folder, 'modelsim', [tool + 'vsim.exe', '-c', '-t', '1ps', 'work.tb_' + name, '-do', script], 90)
        if modelsim['exit_code'] or not (folder / 'qualification.done').exists():
            raise RuntimeError(name + ' ModelSim failed; preserve first failure')
        (folder / 'qualification.done').rename(folder / 'modelsim.done')
        wsl = lambda p: '/mnt/' + p.as_posix()[0].lower() + p.as_posix()[2:]
        command = ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--', 'verilator', '--binary', '--timing', '--assert',
            '-Wno-fatal', '-j', '2', '--top-module', 'tb_' + name, '--Mdir', '/tmp/c10-closure-' + name + '-obj',
            '-o', 'sim', *[wsl(p) for p in sources]]
        compiled = step(folder, 'verilator_build', command, 120)
        if compiled['exit_code']:
            raise RuntimeError(name + ' Verilator build')
        executed = step(folder, 'verilator', ['wsl', '-d', 'Ubuntu-A', '--cd', wsl(folder), '--',
            '/tmp/c10-closure-' + name + '-obj/sim'], 90)
        expected = 'CLOSURE_' + name.upper() + '_PASS'
        if executed['exit_code'] or (folder / 'qualification.done').read_text().strip() != expected:
            raise RuntimeError(name + ' Verilator execution')
        for path, digest in locked.items():
            if sha(path) != digest:
                raise RuntimeError('unit source mutated')
        all_rows[name] = {'status': 'PASS_TWO_TOOLS_DIRECTED_ONLY', 'source_sha256': locked,
                         'modelsim': modelsim, 'verilator_build': compiled, 'verilator': executed}
        write(EVIDENCE / 'DIRECTED.json', all_rows)
        print(name + ' PASS_TWO_TOOLS', flush=True)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['prepare', 'inspect', 'resta', 'verify', 'units'])
    p.add_argument('--case', default='all')
    p.add_argument('--attempt',type=int,default=1)
    args = p.parse_args()
    if args.action=='units':units(args.case, args.attempt)
    elif args.action=='resta':resta(args.attempt)
    else:globals()[args.action]()
