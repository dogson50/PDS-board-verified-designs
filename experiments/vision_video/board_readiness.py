"""Bounded SSH inventory only; never acquire the board or open UART/JTAG."""
import argparse
import base64
import gzip
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rc2
c = rc2.c
OUT = rc2.OUT.parent / 'board_readiness_r1'
EVIDENCE = c.REPO / 'evidence/C10_RC2_BOARD_READINESS_20261031'


def query_batch(label, queries):
    """Serialize primitive values only; keep a slow provider from hiding other checks."""
    folder = OUT / label
    folder.mkdir(parents=True, exist_ok=False)
    ssh = shutil.which('ssh') or str(Path(os.environ['SystemRoot']) / 'Sysnative/OpenSSH/ssh.exe')
    rows = {}
    for name, query in queries.items():
        encoded = base64.b64encode(("[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false);" + query).encode('utf-16le')).decode()
        command = [ssh, '-i', str(Path.home() / '.ssh/id_ed25519_a800'), '-o', 'BatchMode=yes',
                   '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=8',
                   'xj_desktop@xiaojun.tail1d9244.ts.net',
                   'powershell -NoProfile -NonInteractive -EncodedCommand ' + encoded]
        start = time.monotonic()
        try:
            result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=25)
            stdout, stderr, code = result.stdout, result.stderr, result.returncode
        except subprocess.TimeoutExpired as exc:
            stdout, stderr, code = exc.stdout or b'', exc.stderr or b'', 124
        (folder / (name + '.stdout')).write_bytes(stdout)
        (folder / (name + '.stderr')).write_bytes(stderr)
        rows[name] = {'exit_code': code, 'seconds': round(time.monotonic() - start, 3),
                      'query': query, 'stdout': str(folder / (name + '.stdout')),
                      'stdout_sha256': c.sha(folder / (name + '.stdout')),
                      'stderr_sha256': c.sha(folder / (name + '.stderr'))}
        c.write(folder / 'RESULT.json', rows)
        print(name, code, flush=True)
    return rows


def short_queries():
    queries = {
        'identity_services': "[Environment]::MachineName; whoami; Get-Service sshd,Tailscale -ErrorAction SilentlyContinue | ForEach-Object { '{0}|{1}' -f $_.Name,$_.Status }; Get-Process | Where-Object { $_.ProcessName -match 'pds|cdt|openocd|putty|tera|python|serial' } | ForEach-Object { '{0}|{1}|{2}' -f $_.Id,$_.ProcessName,$_.Path }",
        'usb_uart': "Get-ChildItem 'HKLM:\\SYSTEM\\CurrentControlSet\\Enum\\USB' | Where-Object { $_.PSChildName -match 'VID_09FB|VID_0403|VID_10C4|VID_1A86|VID_067B' } | ForEach-Object { $_.PSChildName; Get-ChildItem $_.PSPath | ForEach-Object { $p=Get-ItemProperty $_.PSPath; '{0}|{1}|{2}' -f $_.PSChildName,$p.FriendlyName,$p.Service } }; [IO.Ports.SerialPort]::GetPortNames(); Get-ItemProperty 'HKLM:\\HARDWARE\\DEVICEMAP\\SERIALCOMM' | Format-List",
        'present_devices': "Get-PnpDevice -PresentOnly -Class USB,Ports | Where-Object { $_.FriendlyName -match 'Cable II|JTAG|USB.Blaster|USB Serial|USB-SERIAL|CP210|CH340|FTDI|CH910' } | ForEach-Object { '{0}|{1}|{2}' -f $_.Status,$_.FriendlyName,$_.InstanceId }",
        'locks_runtime': "$r='C:\\Users\\xj_desktop\\d750_v06_runtime_20261022'; Get-ChildItem -LiteralPath $r -Force | ForEach-Object { '{0}|{1}|{2}' -f $_.Name,$_.Length,$_.LastWriteTime.ToString('o') }; $p='E:\\PDS_CPU\\handoff_20261009\\work\\soc200_scratch\\volatile_board_access.lock'; 'LOCK_EXISTS='+(Test-Path -LiteralPath $p); if(Test-Path -LiteralPath $p){Get-Content -LiteralPath $p -Raw}; foreach($n in @('host\\run_v1_demo.ps1','soc125-hdmi180-qualified-r1\\selected_build.json','soc125-hdmi180-qualified-r1\\d750_b044_lcd_touch_integration.sbit')){$p=Join-Path $r $n; if(Test-Path -LiteralPath $p){Get-FileHash -LiteralPath $p -Algorithm SHA256 | ForEach-Object { $_.Hash+'|'+$_.Path }; if($n -like '*.json'){Get-Content -LiteralPath $p -Raw}}}",
        'tools_documents': "foreach($r in @('C:\\pango','D:\\pango','E:\\pango','D:\\PangoDesignSuite','E:\\PDS_CPU')){if(Test-Path -LiteralPath $r){Get-ChildItem -LiteralPath $r -Force | ForEach-Object { $_.FullName }}}; Get-Command pds,cdt_cfg_shell -ErrorAction SilentlyContinue | ForEach-Object { $_.Source }",
    }
    rows = query_batch('ssh_short_r1', queries)
    c.write(EVIDENCE / 'REMOTE_PREFLIGHT.json', {
        'status': 'SSH_READ_ONLY_SHORT_QUERIES_COMPLETE', 'queries': rows,
        'board_mutation': False, 'jtag_scan': 'NOT_RUN', 'serial_open': 'NOT_RUN',
        'power': 'NOT_CONFIRMED_BY_USB_ENUMERATION', 'occupant_permission': 'NOT_REQUESTED_NO_BOARD_ACCESS',
        'prior_inventory_timeout': str(OUT / 'ssh_readonly_r5/TIMEOUT.json')})


def detail_queries():
    queries = {
        'cable_all_classes': "Get-PnpDevice -PresentOnly | Where-Object { $_.FriendlyName -match 'Cable II|Pango|JTAG|Blaster' -or $_.InstanceId -match 'VID_0547|VID_09FB' } | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Class,$_.Status,$_.FriendlyName,$_.InstanceId }",
        'occupancy_tools': "Get-Process | Where-Object { $_.ProcessName -match '^(pds|cdt_js|cdt_cfg_shell|python|python3|pythonw)$' } | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Id,$_.ProcessName,$_.MainWindowTitle,$_.StartTime.ToString('o') }; netstat -ano | Select-String ':65420'; foreach($n in @('cdt_cfg_shell.exe','cdt_js.exe','pds.exe')){$p=Join-Path 'D:\\pango\\PDS_2025.2-ads\\bin' $n; if(Test-Path -LiteralPath $p){$f=Get-Item -LiteralPath $p; '{0}|{1}|{2}' -f $f.FullName,$f.Length,$f.VersionInfo.FileVersion}}",
        'runtime_scripts': "$r='C:\\Users\\xj_desktop\\d750_v06_runtime_20261022\\designs\\v0.6.0-d750-175-camera-touch-integration'; foreach($n in @('host\\run_v1_demo.ps1','host\\run_soc_bringup.py','artifacts\\soc125_field_accepted_20261023\\ACCEPTED_MANIFEST.json')){$p=Join-Path $r $n; 'EXISTS|'+$p+'|'+(Test-Path -LiteralPath $p); if(Test-Path -LiteralPath $p){Get-FileHash -LiteralPath $p -Algorithm SHA256 | ForEach-Object { $_.Hash+'|'+$_.Path }}}",
        'local_board_documents': "foreach($r in @('C:\\Users\\xj_desktop\\Downloads','C:\\Users\\xj_desktop\\Desktop','E:\\PDS_CPU','E:\\PDS_fpga_projects')){if(Test-Path -LiteralPath $r){Get-ChildItem -LiteralPath $r -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '200HP|100HP|100Pro|676|MS7210|RTL8211|原理|硬件' } | ForEach-Object { '{0}|{1}' -f $_.FullName,$_.Length }}}",
    }
    rows = query_batch('ssh_detail_r1', queries)
    prior = c.read(EVIDENCE / 'REMOTE_PREFLIGHT.json')
    prior['detail_queries'] = rows
    c.write(EVIDENCE / 'REMOTE_PREFLIGHT.json', prior)


def document_queries():
    queries = {
        'bounded_board_documents': "foreach($r in @('C:\\Users\\xj_desktop\\Downloads','C:\\Users\\xj_desktop\\Desktop','E:\\PDS_CPU\\handoff_20261009','E:\\PDS_fpga_projects')){if(Test-Path -LiteralPath $r){'ROOT|'+$r; Get-ChildItem -LiteralPath $r -File -Recurse -Depth 3 -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\\.(pdf|zip|7z|sch|pcbdoc|txt|md)$' -and $_.Name -match '200HP|100HP|100Pro|676|MS7210|RTL8211|schematic|hardware|board|PCB' } | Select-Object -First 40 | ForEach-Object { '{0}|{1}' -f $_.FullName,$_.Length }}}",
        'programming_device_class': "Get-PnpDevice -PresentOnly | Where-Object { $_.Class -match 'Programming' -or $_.FriendlyName -match 'Cable|Pango|JTAG|Blaster' } | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Class,$_.Status,$_.FriendlyName,$_.InstanceId }; Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceID -match 'VID_0403&PID_6010|VID_10C4&PID_EA60' } | ForEach-Object { '{0}|{1}|{2}|{3}|{4}' -f $_.DeviceID,$_.DeviceName,$_.DriverProviderName,$_.DriverVersion,$_.InfName }",
    }
    rows = query_batch('ssh_documents_r1', queries)
    prior = c.read(EVIDENCE / 'REMOTE_PREFLIGHT.json')
    prior['document_and_programming_class_queries'] = rows
    c.write(EVIDENCE / 'REMOTE_PREFLIGHT.json', prior)


def offline():
    """Audit immutable health-check artifacts and actual RC2 pad assignments."""
    rc2.configure()
    rc2.rc.check_locked()
    design = c.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration'
    artifacts = design / 'artifacts/soc125_field_accepted_20261023'
    accepted_path = artifacts / 'ACCEPTED_MANIFEST.json'
    accepted = c.read(accepted_path)
    frozen = 'feat/d750-soc125-host-yunet-v1'
    frozen_commit = subprocess.check_output(['git', 'rev-parse', frozen], cwd=c.REPO, text=True).strip()
    inputs_path = design / 'evidence/soc125_hdmi180_20261023/INPUT_MANIFEST.json'
    if c.sha(inputs_path) != accepted['input_manifest_sha256']:
        raise RuntimeError('frozen source index differs')
    inputs = c.read(inputs_path)['files']
    paths = [(design / 'project' / name).relative_to(c.REPO).as_posix() for name in inputs]
    request = ''.join(frozen_commit + ':' + p + '\n' for p in paths).encode()
    output = subprocess.run(['git', 'cat-file', '--batch'], cwd=c.REPO, input=request,
                            stdout=subprocess.PIPE, check=True).stdout
    offset, changed_current = 0, []
    for name in inputs:
        end = output.index(b'\n', offset)
        header = output[offset:end].split()
        if len(header) != 3 or header[1] != b'blob':
            raise RuntimeError('missing frozen source: ' + name)
        size = int(header[2])
        blob = output[end + 1:end + 1 + size]
        digest = hashlib.sha256(blob).hexdigest()
        if digest != inputs[name]['source_sha256']:
            raise RuntimeError('frozen V1 branch source differs: ' + name)
        current = design / 'project' / name
        if c.sha(current) != digest:
            changed_current.append(name)
        offset = end + 2 + size
    records = {}
    for name, expected in accepted['artifacts'].items():
        path = artifacts / name
        if c.sha(path) != expected['sha256'] or path.stat().st_size != expected['bytes']:
            raise RuntimeError('accepted binary changed: ' + name)
        records[name] = dict(expected, path=str(path))
    cpu175 = Path('A:/PDS-D750-lab-20261020/real175-seed2-decon0-route-h20-10')
    bit175 = cpu175 / 'prj_tasks/pnr_1/generate_bitstream/colorbar2hdmi_ddr_test.sbit'
    baseline = c.read(design / 'evidence/BASELINE_INPUTS.json')['d750_cpu_only_reference']
    if c.sha(bit175) != baseline['bitstream_sha256']:
        raise RuntimeError('CPU175 binary differs from verified baseline')
    board = rc2.OUT / 'constraints/board_with_tx_pins.fdc'
    attrs = {}
    pin_sources = {}
    tree = ET.parse(rc2.OUT / 'capacity_soc.pds')
    for item in tree.iter('item'):
        if item.get('format') != 'fdc' or 'file' not in item.attrib:
            continue
        source = Path(item.attrib['file'])
        if not source.is_absolute():
            source = (rc2.OUT / source).resolve()
        pin_sources[str(source)] = c.sha(source)
        for port, key, value in re.findall(r'define_attribute \{p:([^}]+)\} \{([^}]+)\} \{([^}]+)\}', source.read_text(encoding='utf-8-sig')):
            if key in attrs.get(port, {}) and attrs[port][key] != value:
                raise RuntimeError('conflicting physical attributes: ' + port + '/' + key)
            attrs.setdefault(port, {})[key] = value
    prt = rc2.OUT / 'prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_prr_place.prt'
    pins = []
    for line in prt.read_text().splitlines():
        parts = line.split('|')
        if len(parts) != 7 or not parts[4]:
            continue
        pad, location, bank, _, port, direction, constrained = parts
        a = attrs.get(port, {})
        if a.get('PAP_IO_LOC') != pad or constrained != 'YES':
            raise RuntimeError('physical pin differs from constraint: ' + port)
        pins.append({'port': port, 'pad': pad, 'bank': bank, 'direction': direction,
                     'io_standard': a.get('PAP_IO_STANDARD'), 'vccio': a.get('PAP_IO_VCCIO')})
    if len(pins) != 153 or len({p['pad'] for p in pins}) != 153:
        raise RuntimeError('153-pad census failed')
    c.write(EVIDENCE / 'OFFLINE_READINESS.json', {
        'status': 'PASS_FROZEN_BINARIES_AND_153_PAD_BINDINGS_NOT_BOARD_SIGNOFF',
        'v1': {'frozen_commit': frozen_commit, 'verified_source_count': len(inputs),
               'accepted_manifest_sha256': c.sha(accepted_path), 'artifacts': records,
               'current_c10_worktree_is_not_v1_source_snapshot': changed_current,
               'preferred_health_check': 'Use frozen accepted bitstream/loader; never rebuild from the C10-modified project source.'},
        'cpu175': {'bitstream': str(bit175), 'sha256': c.sha(bit175),
                   'qualification': 'Separate historical CPU/CoreMark board reference. No inherited C10 status.',
                   'board_reference': baseline},
        'rc2': {'pins': pins, 'pin_constraint_sources': pin_sources, 'physical_pin_report_sha256': c.sha(prt),
                'bank_voltage_qualification': 'Configured IO standard/VCCIO only. Actual rails/revision not freshly measured.',
                'resources': c.read(rc2.EVIDENCE / 'RESULT.json')['resources']},
        'hardware_accessed': False, 'programming_mode': 'Future authorized volatile JTAG SRAM only; no Flash/SD write or cfg_reset_fpga in this audit.'})
    print('OFFLINE_READINESS_PASS', len(inputs), len(pins), 'V1_SOURCE_BRANCH', frozen_commit)


def candidate():
    """Build a bounded test plan and audit the new candidate without touching hardware."""
    import hdmi_centered as hdmi
    hdmi.configure()
    manifest = hdmi.rc.check_locked()
    result = c.read(hdmi.OUT / 'RESULT.json')
    same, deltas = [], []
    for row in manifest['inputs'] + manifest['rom_inputs'] + manifest['headers']:
        path, old = Path(row['path']), Path(row['rc2_origin'])
        if old.suffix in ['.v', '.sv', '.fdc', '.scf', '.vh']:
            expected = hdmi.rc.rtl_text(old).replace(hdmi.SOURCE.as_posix(), hdmi.OUT.as_posix())
            if old.name == 'colorbar2hdmi_ddr_test_125.sv':
                if expected.count('assign pixclk_out = pix_clk;') != 1:
                    raise RuntimeError('unrecognized original HDMI clock')
                expected = expected.replace('assign pixclk_out = pix_clk;', 'assign pixclk_out = ~pix_clk;')
                deltas.append(str(path))
            if hdmi.rc.rtl_text(path) != expected:
                raise RuntimeError('unexpected source change: ' + str(path))
        elif c.sha(path) != c.sha(old):
            raise RuntimeError('unexpected binary/header change: ' + str(path))
        same.append({'path': str(path), 'sha256': c.sha(path), 'rc2_origin': str(old), 'rc2_sha256': c.sha(old)})
    if len(deltas) != 1:
        raise RuntimeError('not a single functional delta')
    prior = c.read(EVIDENCE / 'OFFLINE_READINESS.json')
    pins = result.get('pin_bindings', {})
    if len(pins) != 153 or any(pins[p['port']]['pad'] != p['pad'] or pins[p['port']]['constrained'] != 'YES'
                               for p in prior['rc2']['pins']):
        raise RuntimeError('new153-pin identity mismatch')
    vm = Path(result['vm']['path'])
    mapped = hdmi.rc.rtl_text(vm)
    tx = {}
    for port in ['phy0_txc', 'phy0_txctrl'] + ['phy0_txd[%d]' % i for i in range(4)]:
        pattern = r'\.O\s*\(' + re.escape(port) + r'\),\s*\.I\s*\(1\x27b0\)'
        match = re.search(pattern, mapped)
        if not match:
            raise RuntimeError('Ethernet excluded-scope TX output is not constant0: ' + port)
        tx[port] = match.group()
    artifacts = result.get('artifacts', [])
    for row in artifacts:
        if c.sha(row['path']) != row['sha256']:
            raise RuntimeError('candidate physical evidence changed')
    ledger = hdmi.SOURCE.parent / 'board_io_research/SOURCES.json'
    matrix = c.read(c.REPO / 'evidence/C10_VIDEO_RC2_20261031/BOARD_IO_CONTRACTS.json')
    ledger_entries = c.read(ledger)
    actual_sources = {}
    for name, row in matrix['reviewed_sources'].items():
        path = Path(row['path'])
        if c.sha(path) != row['sha256']:
            raise RuntimeError('reviewed original data sheet changed')
        actual_sources[name] = row
    report = {
        'status': 'PREPARED_NOT_PROGRAMMING_AUTHORIZATION',
        'candidate': str(hdmi.OUT), 'candidate_status': result['status'],
        'resources': result['resources'], 'deltas_vs_original_rc2': result['deltas'],
        'only_functional_delta': 'Real forwarded HDMI clock inversion. All other design/ROM/header inputs equivalent after path rebasing.',
        'input_identity': same, 'pin_count': 153, 'pin_and_iostandard_reference_sha256': c.sha(EVIDENCE / 'OFFLINE_READINESS.json'),
        'physical_artifacts': artifacts, 'ethernet_tx_safe_zero_primitives': tx,
        'ethernet_scope': 'No Ethernet traffic in first Boot/UART/DDR test. TXC/TXCTRL/TXD constant0. RX/PHY ID/delay and PCB timing NOT signed off; authorized operator keeps Ethernet cable disconnected for this stage. No timing exceptions added.',
        'supported_checks': {
            'device_map': result['stages'].get('dev_map'),
            'placement': result['stages'].get('place'),
            'route': result['stages'].get('route'),
            'independent_drc': 'NOT_AVAILABLE_AS_VERIFIED_STANDALONE_COMMAND; device-map legality/constraint check and route overlap checks retain their actual scope. No independent DRC PASS claim.'},
        'sources': actual_sources,
        'source_ledger': {'path': str(ledger), 'current_sha256': c.sha(ledger),
            'historical_matrix_referenced_sha256': matrix['research_source_manifest']['sha256'],
            'note': 'Historical matrix references prior ledger revision. Added676 retrieval attempts extended external ledger; old matrix untouched. Original reviewed PDFs independently rehashed above.',
            'new676_entries': {k: v for k, v in ledger_entries.items() if '676_100pro' in k or 'studocu_676' in k}},
        'test_ladder': [
            {'level': 1, 'image': 'Frozen accepted V1 bitstream/loader or separately verified CPU175 binary, never C10 rebuild',
             'entry': prior['v1']['preferred_health_check'], 'pass': 'ExpectedPG2L200H JTAG chain/DONE, fresh921600 UART, measured clock, old-image DDR self-test',
             'qualification': 'Historical image hardware health only, not RC2 PASS'},
            {'level': 2, 'image': 'This independently routed phase-repaired RC2, only after stage gates and separate authorized volatile programming',
             'pass': 'Boot/UART at921600 then validated RC2-specific SRAM diagnostic; DDR readback. Optional read-only SD sector test requires known card/CID and transport CRC/error checks. HDMI only after actual27x4 endpoint timing passes',
             'legacy_runner': 'run_soc_bringup.py programs/resets automatically and tests legacy NPU offsets. Do not run it against RC2 or falsify selected_build timing/coverage fields.'},
            {'level': 3, 'pass': 'Real SD model + Graph74 + multiple owned frames and actual post/HDMI; simulation and board evidence remain separate'},
            {'level': 4, 'pass': 'Verified face checkpoint, quantization/Golden, actual Camera and detection overlay现场验收'}],
        'needs_user_material': 'Exact core/baseboard model/revision then corresponding DDR BOM/topology and HDMI/SD/RGMII PCB skew; not required to invent values or to validate frozen-image health',
        'needs_permission': 'User AND current occupant confirm maintenance window before any UART open/write, JTAG access, board reset or volatile FPGA programming. Do not infer permission from lock-file contents.',
        'programming_policy': 'Future explicit volatile JTAG SRAM .sbit only, exactPG2L200H; no flash erase/program, SD write, unattended reset, or board action in this audit',
        'board_mutation': False, 'cache_cleanup': {'deleted_count': 0, 'deleted_bytes': 0}}
    for label, name in [('boot_init', 'BOOT_INIT.json'), ('hdmi_coverage', 'HDMI_ENDPOINT_COVERAGE.json'),
                        ('timing', 'TIMING.json'), ('phase_mapping', 'PHASE_MAPPING.json'),
                        ('sram_smoke', 'FIRST_SMOKE.json')]:
        path = hdmi.EVIDENCE / name
        if path.exists():
            report[label] = {'path': str(path), 'sha256': c.sha(path), 'status': c.read(path).get('status')}
    c.write(EVIDENCE / 'FIRST_TEST_READINESS.json', report)
    print('FIRST_TEST_PLAN_AND_SAME_SOURCE153PINS_TX_IDLE_VERIFIED_NO_BOARD_ACCESS')


def closeout():
    """Index completed evidence and keep board access separate from offline checks."""
    import hdmi_centered as hdmi
    hdmi.configure()
    manifest = hdmi.rc.check_locked()
    result = c.read(hdmi.OUT / 'RESULT.json')
    coverage = c.read(hdmi.EVIDENCE / 'HDMI_ENDPOINT_COVERAGE.json')
    timing = c.read(hdmi.EVIDENCE / 'TIMING.json')
    smoke = c.read(hdmi.EVIDENCE / 'FIRST_SMOKE.json')
    readiness = c.read(EVIDENCE / 'FIRST_TEST_READINESS.json')
    if result['status'] != 'PASS_ROUTE_REPORTED_STA_IO_DRC_PENDING':
        raise RuntimeError('completed candidate STA required')
    if not coverage['status'].startswith('PASS27X4_') or any(timing['failing_clock_pairs'].values()):
        raise RuntimeError('actual timing gate failed')
    if readiness['candidate_status'] != result['status']:
        raise RuntimeError('refresh candidate readiness after STA')
    if smoke['status'] != 'PASS_REAL_RC2_CPU_SRAM_UART_DDR_COMPONENT_NOT_BOARD':
        raise RuntimeError('RC2 bounded smoke component missing')
    for path, digest in smoke['files'].items():
        if c.sha(path) != digest:
            raise RuntimeError('smoke component evidence changed')
    raw_route = hdmi.OUT / 'prj_tasks/pnr_1/place_route/run_route.log'
    counts = re.findall(r'Total net:\s*(\d+), route succeed net:\s*(\d+)', raw_route.read_text())
    if len(counts) != 1 or counts[0][0] != counts[0][1]:
        raise RuntimeError('actual router net census missing or incomplete')
    for row in result['artifacts']:
        if c.sha(row['path']) != row['sha256']:
            raise RuntimeError('physical artifact identity changed')
    paths = [hdmi.EVIDENCE / name for name in ['MANIFEST.json', 'RESULT.json', 'BOOT_INIT.json',
             'TIMING.json', 'CONSTRAINT_COVERAGE.json', 'VIDEO_CDC_COVERAGE.json',
             'HDMI_ENDPOINT_COVERAGE.json', 'STA_ROUTED_ENTRY_FAILURE.json', 'PHASE_MAPPING.json',
             'PHASE_MODELSIM.json', 'PHASE_VERILATOR.json', 'PHASE_MODELSIM_NEGATIVE.json', 'FIRST_SMOKE.json']]
    paths += [EVIDENCE / name for name in ['REMOTE_PREFLIGHT.json', 'OFFLINE_READINESS.json',
              'FIRST_TEST_READINESS.json', 'HDMI_ACTUAL_EDGE_DIAGNOSIS.json']]
    paths += [HERE / name for name in ['board_readiness.py', 'hdmi_centered.py', 'hdmi_entry.py',
              'remote_readonly.ps1', 'first_smoke.py']]
    summaries = {}
    for check, rows in timing['summaries'].items():
        summaries[check] = [row for row in rows if row.get('Launch Clock') == row.get('Capture Clock')
                           and row.get('Launch Clock') in ['soc_clk_125', 'npu_clk_50']]
    report = {
        'status': 'KEEP_HDMI_CENTERED_ROUTED_AND_REPORTED_STA_NOT_BOARD_RELEASE',
        'source_commit_before_local_commit': subprocess.check_output(
            ['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
        'candidate': str(hdmi.OUT), 'manifest_sha256': c.sha(hdmi.OUT / 'MANIFEST.json'),
        'functional_delta': manifest['single_functional_delta'],
        'resources': result['resources'], 'deltas': result['deltas'],
        'placement': result['placement'],
        'route': {'routed': int(counts[0][1]), 'total': int(counts[0][0]),
                  'unrouted_overused': result['route_final_unrouted_overused'],
                  'log_sha256': c.sha(raw_route),
                  'seconds': result['stages']['route']['seconds'],
                  'hold_optimization_seconds': result['stages']['route_optimize']['seconds']},
        'reported_cpu_npu_timing': summaries, 'hdmi27x4': {
            name: {k: v for k, v in row.items() if k != 'paths'}
            for name, row in coverage['checks'].items()},
        'sram_smoke': {'image': smoke['image'], 'sha256': c.sha(smoke['image']),
            'load_address': smoke['load_address'], 'terminal': smoke['terminal'], 'scope': smoke['scope']},
        'timing_limit': 'Explicit routed-name constraints;14 obsolete synthesis RAM-alias startup diagnostics preserved and independently classified. All subsequent boundary sources load and reported checks pass. Not unconstrained-port, PCB or independent DRC signoff.',
        'stage_gates': {
            'frozen_health_check': {
                'offline': 'PASS_ACCEPTED_V1_AND_SEPARATE_CPU175_IDENTITIES',
                'requires_before_board_action': ['Explicit user AND occupant maintenance-window permission',
                    'Then identify actual cable/JTAG chain, power and fresh921600 UART; none inferred from USB enumeration'],
                'scope': 'Use accepted frozen V1 binary first. Its success is not RC2 success.'},
            'new_rc2_boot_uart_ddr': {
                'offline_pass': ['Source/Boot INIT/firmware identity', '153 pad bindings and configured IO standard/VCCIO',
                    'Own complete Route and reported Slow/Fast checks', 'Actual HDMI27x4 and video CDC coverage',
                    'RC2 SRAM CPU/UART/DDR smoke component and independent byte/CRC/guard checks'],
                'pending': ['Supported final legality/DRC disposition: Map/Router checks passed in their scope; no verified independent checker',
                    'Actual board revision/DDR parts/topology and physical rail compatibility; historical frozen-board qualification retained separately'],
                'loader': 'SRAM smoke component passed at0x2000; current test installs image as simulation INIT, not an actual UART transfer. Use matching frozen hardware SRAM loader after explicit maintenance permission; legacy runner must not access obsolete NPU offsets.',
                'excluded': 'Ethernet traffic and SD card operations. Six actual TX outputs constant0; keep Ethernet disconnected. No RGMII timing PASS claimed.',
                'bitstream': 'NOT_GENERATED_NOT_RELEASED', 'board': 'NOT_ACCESSED'},
            'hdmi_video': {'reported_timing': 'PASS27X4',
                'pending': 'Unverified +/-0.5ns PCB allowance and actual installed MS7210 configuration. No measured PCB timing claim.'},
            'sd': {'status': 'SEPARATE_LATER_STAGE',
                'pending': 'Known card/CID, actual CMD/DAT external timing and read-only sector CRC/error test; no card writes authorized'},
            'final_demo': {'status': 'NOT_FIRST_SMOKE_BLOCKERS',
                'pending': ['Same-run complete SD model and NPU', 'Real Camera transport and NPU/HDMI under peripheral competition',
                    'Actual face checkpoint/quantization/Golden', 'Board CoreMark and complete field acceptance']}},
        'physical_artifacts': result['artifacts'], 'protected_originals': manifest['protected'],
        'evidence': {str(p): c.sha(p) for p in paths},
        'cleanup': {'deleted_count': 0, 'deleted_bytes': 0, 'deleted_files': []},
        'board_mutation': False, 'programming_authorized': False}
    c.write(EVIDENCE / 'DELIVERY.json', report)
    print('KEEP_HDMI_CENTERED_NO_BOARD_RELEASE', report['route'], flush=True)


def remote():
    OUT.mkdir(parents=True, exist_ok=True)
    folder = OUT / 'ssh_readonly_r5'
    folder.mkdir(exist_ok=False)
    script = HERE / 'remote_readonly.ps1'
    packed = base64.b64encode(gzip.compress(script.read_bytes())).decode()
    loader = "$m=[IO.MemoryStream]::new([Convert]::FromBase64String('" + packed + "'));" \
             "$g=[IO.Compression.GZipStream]::new($m,[IO.Compression.CompressionMode]::Decompress);" \
             "$r=[IO.StreamReader]::new($g);& ([ScriptBlock]::Create($r.ReadToEnd()))"
    encoded = base64.b64encode(loader.encode('utf-16le')).decode()
    ssh = shutil.which('ssh')
    if not ssh:
        ssh = str(Path(os.environ['SystemRoot']) / 'Sysnative/OpenSSH/ssh.exe')
    command = [ssh, '-i', str(Path.home() / '.ssh/id_ed25519_a800'), '-o', 'BatchMode=yes',
               '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=10',
               'xj_desktop@xiaojun.tail1d9244.ts.net',
               'powershell -NoProfile -NonInteractive -EncodedCommand ' + encoded]
    prior = EVIDENCE / 'REMOTE_PREFLIGHT.json'
    if prior.exists():
        c.write(OUT / 'SSH_R2_FAILURE.json', c.read(prior))
    if len(command[-1]) > 7800:
        raise RuntimeError('Windows SSH encoded command exceeds bounded length')
    try:
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    except subprocess.TimeoutExpired as exc:
        (folder / 'remote.stdout').write_bytes(exc.stdout or b'')
        (folder / 'remote.stderr').write_bytes(exc.stderr or b'')
        c.write(folder / 'TIMEOUT.json', {'status': 'REMOTE_READ_ONLY_INVENTORY_TIMEOUT',
                'budget_seconds': 60, 'script_sha256': c.sha(script),
                'stdout_sha256': c.sha(folder / 'remote.stdout'), 'board_mutation': False})
        raise RuntimeError('bounded inventory timeout; inspect saved stage markers') from None
    (folder / 'remote.stdout').write_bytes(result.stdout)
    (folder / 'remote.stderr').write_bytes(result.stderr)
    row = {'status': 'SSH_READ_ONLY_INVENTORY' if result.returncode == 0 else 'FAIL_SSH_INVENTORY',
           'exit_code': result.returncode, 'remote_host': 'xiaojun.tail1d9244.ts.net/100.107.193.58',
           'host_fingerprint': 'SHA256:HS8zlVxhHfj0Dxc1RXeMoMeBmlRExBH+4fUwSfs1Ngk',
           'script': str(script), 'script_sha256': c.sha(script),
           'stdout': str(folder / 'remote.stdout'), 'stdout_sha256': c.sha(folder / 'remote.stdout'),
           'stderr_sha256': c.sha(folder / 'remote.stderr'), 'board_mutation': False,
           'launcher_recovery': '32-bit Python requires Sysnative SSH. Windows remote command length is bounded using an in-memory gzip script. Prior executable/command-length/stdin-timeout failures preserved; no board operation occurred.'}
    if result.returncode == 0:
        output = result.stdout.decode('utf-8-sig')
        row['stage_markers'] = [line for line in output.splitlines() if line.startswith('PREFLIGHT_')]
        row['inventory'] = json.loads(output.split('PREFLIGHT_RESULT', 1)[-1].strip())
    c.write(EVIDENCE / 'REMOTE_PREFLIGHT.json', row)
    print(row['status'], result.returncode)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['remote', 'short', 'detail', 'documents', 'offline', 'candidate', 'closeout'])
    args = parser.parse_args()
    {'remote': remote, 'short': short_queries, 'detail': detail_queries, 'documents': document_queries, 'offline': offline, 'candidate': candidate, 'closeout': closeout}[args.action]()
