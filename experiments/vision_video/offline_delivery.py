"""Offline-only RC2 identity audit, isolated bit generation and delivery packaging."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
import zipfile


REPO = Path(__file__).resolve().parents[2]
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
CANDIDATE = BASE / 'rc2_hdmi_centered_r1'
OUT = BASE / 'rc2_offline_delivery_20261102'
EVIDENCE = REPO / 'evidence/C10_RC2_OFFLINE_DELIVERY_20261102'
TOP = 'd750_b044_lcd_touch_integration'
ADF_SHA = '1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811'
PDS = Path('A:/pango/PDS_2025.2-ads/bin/pds_shell.exe')


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def record(path):
    path = Path(path)
    return dict(path=str(path), bytes=path.stat().st_size, sha256=sha(path))


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def audit():
    OUT.mkdir(exist_ok=True)
    manifest = read(CANDIDATE / 'MANIFEST.json')
    require((manifest['cpu_hz'], manifest['npu_hz'], manifest['enable_npu']) ==
            (125000000, 50000000, 1), 'Wrong CPU/NPU identity')
    locked = [row for group in ['inputs', 'rom_inputs', 'headers', 'firmware']
              for row in manifest[group]]
    for row in locked:
        require(sha(row['path']) == row['sha256'], 'Locked input changed: ' + row['path'])
    for path, digest in manifest['protected'].items():
        require(sha(path) == digest, 'Protected input changed: ' + path)
    adf = CANDIDATE / ('prj_tasks/pnr_1/place_route/' + TOP + '_pnr.adf')
    require(sha(adf) == ADF_SHA, 'Frozen optimized ADF differs')
    physical = read(CANDIDATE / 'RESULT.json')
    require(physical['route_final_unrouted_overused'] == [0, 0], 'Route not complete')
    require(list(map(int, physical['route_success_counts'])) == [96337, 96337], 'Wrong Route')
    readiness = read(REPO / 'evidence/C10_RC2_BOARD_READINESS_20261031/OFFLINE_READINESS.json')
    pins = readiness['rc2']['pins']
    require(len(pins) == 153 and len({p['pad'] for p in pins}) == 153, 'Wrong pad census')
    for path, digest in readiness['rc2']['pin_constraint_sources'].items():
        require(sha(path) == digest, 'Pin constraints changed: ' + path)
    prt = CANDIDATE / ('prj_tasks/pnr_1/place_route/' + TOP + '_prr_route_optimize.prt')
    actual = {}
    for line in prt.read_text().splitlines():
        parts = line.split('|')
        if len(parts) == 7 and parts[4]:
            actual[parts[4]] = dict(pad=parts[0], bank=parts[2], constrained=parts[6])
    require(len(actual) == 153, 'Optimized pin report incomplete')
    for pin in pins:
        require(actual[pin['port']] == dict(pad=pin['pad'], bank=pin['bank'], constrained='YES'),
                'Optimized pin differs: ' + pin['port'])
    boot = read(REPO / 'evidence/C10_RC2_HDMI_CENTERED_20261031/BOOT_INIT.json')
    require(boot['used_word_plane_match'] and sha(boot['image']) == boot['image_sha256']
            and sha(boot['netlist']) == boot['netlist_sha256'], 'Boot INIT proof differs')
    source = CANDIDATE / 'source/colorbar2hdmi_ddr_test_125.sv'
    require('assign pixclk_out = ~pix_clk;' in source.read_text(encoding='utf-8'),
            'Actual HDMI clock repair missing')
    tree = ET.parse(CANDIDATE / 'capacity_soc.pds')
    part = tree.find('.//part').attrib
    require(part == dict(family='Logos2', device='PG2L200H', speedgrade='-6', package='FBB676'),
            'Unexpected target part')
    logs = {}
    for path in [CANDIDATE / 'prj_tasks/pnr_1/device_map/run.log',
                 Path('A:/PDS-D750-soc125-hdmi180-20261022-b4d128/prj_tasks/pnr_1/device_map/run.log')]:
        entries = []
        for line in path.read_text(encoding='utf-8', errors='replace').splitlines():
            if re.match(r'C: DeviceMap-(?:2011|2018|2009):', line):
                entries.append(line)
        require(len(entries) == 13, 'Unexpected Map diagnostic census')
        logs[str(path)] = dict(sha256=sha(path), entries=entries)
    normalize = lambda s: re.sub(r'\[[^\]]+\.fdc', '[FDC', s)
    v = list(logs.values())
    require(list(map(normalize, v[0]['entries'])) == list(map(normalize, v[1]['entries'])),
            'RC2 diagnostics differ from accepted V1')
    dispositions = []
    for line in v[0]['entries']:
        code = re.search(r'DeviceMap-\d+', line)[0]
        dispositions.append(dict(diagnostic=line, classification='INHERITED_REVIEWED_NOT_BITGEN_BLOCKER',
            basis={
                'DeviceMap-2011': 'Same DDR ref_clk/IP hierarchy as accepted V1; no new clock rewrite. Runtime DDR health still untested.',
                'DeviceMap-2018': 'Requested IO packing not applied; actual implementation is used by routed STA, including HDMI 27 endpoints.',
                'DeviceMap-2009': 'Redundant PAP_IO_REGISTER attributes ignored; no missing pad binding. Do not edit frozen constraints to silence diagnostics.'
            }[code]))
    snapshot = {str(p): sha(p) for p in CANDIDATE.rglob('*') if p.is_file()}
    result = dict(status='PASS_OFFLINE_IDENTITY_REVIEW_NOT_INDEPENDENT_DRC_OR_BOARD',
        recorded_at=datetime.now().astimezone().isoformat(), cpu_hz=manifest['cpu_hz'],
        npu_hz=manifest['npu_hz'], enable_npu=manifest['enable_npu'], part=part,
        locked_input_count=len(locked), protected_count=len(manifest['protected']),
        manifest=record(CANDIDATE / 'MANIFEST.json'), optimized_adf=record(adf),
        project=record(CANDIDATE / 'capacity_soc.pds'), pins=pins, optimized_pin_report=record(prt),
        boot_init_evidence=record(REPO / 'evidence/C10_RC2_HDMI_CENTERED_20261031/BOOT_INIT.json'),
        boot_init_scope=boot['scope'], hdmi_actual_clock='pixclk_out = ~pix_clk; data/OSD on posedge',
        map_logs=logs, map_diagnostics=dispositions,
        independent_drc='NO_VERIFIED_STANDALONE_COMMAND; do not claim independent DRC PASS',
        external_io_scope='CPU/UART/DDR first smoke; HDMI actual phase STA qualified with stated PCB allowance; Ethernet excluded, six TX constant0, disconnect network cable onsite. No full IO/BOARD signoff.',
        frozen_snapshot=snapshot, hardware_accessed=False)
    write(OUT / 'IDENTITY.json', result)
    write(EVIDENCE / 'IDENTITY.json', {k: v for k, v in result.items() if k != 'frozen_snapshot'})
    print('OFFLINE_IDENTITY_PASS', len(locked), len(manifest['protected']), len(snapshot), flush=True)
    return result


def bitstream():
    identity = audit()
    folder = OUT / 'bitgen_r1'
    folder.mkdir(exist_ok=False)
    copied_adf = folder / (TOP + '_pnr.adf')
    shutil.copy2(identity['optimized_adf']['path'], copied_adf)
    require(sha(copied_adf) == ADF_SHA, 'Copied ADF differs')
    tree = ET.parse(CANDIDATE / 'capacity_soc.pds')
    for member in tree.getroot().findall('members'):
        if member.get('category') in ['design_set', 'cons_set', 'pnr_cons_set']:
            for item in member.iter('item'):
                if 'file' in item.attrib:
                    path = Path(item.attrib['file'])
                    if not path.is_absolute():
                        item.set('file', (CANDIDATE / path).as_posix())
    for option in tree.iter('option'):
        if option.get('name') == 'include_path':
            for item in option.iter('item'):
                path = Path(item.attrib['value'])
                if not path.is_absolute():
                    item.set('value', (CANDIDATE / path).as_posix())
    project = folder / 'rc2_bitgen.pds'
    tree.write(project, encoding='utf-8', xml_declaration=True)
    script = folder / 'generate.tcl'
    script.write_text('open_project {' + project.as_posix() + '}\n'
        'set_option max_threads 4\n'
        'set rc [catch {\n'
        'gen_bit_stream -of_flow pnr_1 -input_db_file {' + copied_adf.as_posix() + '} '
        '-create_bit_file TRUE -write_drm_data TRUE -disable_cyclic_redundancy_checking FALSE\n'
        '} message]\nputs "RC2_OFFLINE_BITGEN rc=$rc message=$message"\n'
        'if {$rc} {exit 1}\nputs "RC2_OFFLINE_BITGEN_COMPLETE"\nexit 0\n', encoding='ascii')
    command = [str(PDS), '-file', str(script)]
    result = dict(status='RUNNING', command=command, budget_seconds=600,
        started_at=datetime.now().astimezone().isoformat(), input_adf=record(copied_adf),
        project=record(project), script=record(script))
    write(folder / 'RESULT.json', result)
    start = time.monotonic()
    with (folder / 'stdout.log').open('wb') as stream:
        try:
            process = subprocess.run(command, cwd=folder, stdin=subprocess.DEVNULL, stdout=stream,
                                     stderr=subprocess.STDOUT, timeout=600)
            result['exit_code'] = process.returncode
        except subprocess.TimeoutExpired:
            result['exit_code'] = 124
    log = (folder / 'stdout.log').read_text(encoding='utf-8', errors='replace')
    result.update(seconds=round(time.monotonic()-start, 3), log=record(folder / 'stdout.log'),
                  ended_at=datetime.now().astimezone().isoformat())
    bits = list(folder.rglob('*.sbit'))
    result['bitstreams'] = [record(p) for p in bits]
    result['errors'] = re.findall(r'(?m)^E:.*$', log)
    result['critical_diagnostics'] = re.findall(r'(?m)^C:.*$', log)
    result['only_bitgen_ran'] = not bool(re.search(r'Process "(?:Compile|Synthesize|Device Map|Place|Route)" started', log))
    require(all(sha(path) == digest for path, digest in identity['frozen_snapshot'].items()),
            'Frozen candidate file changed during isolated generation')
    result['frozen_files_unchanged'] = len(identity['frozen_snapshot'])
    result['status'] = ('PASS_LOCAL_SRAM_BITSTREAM_GENERATED_NOT_BOARD' if result['exit_code'] == 0
        and 'Generating Programming File done.' in log and 'RC2_OFFLINE_BITGEN_COMPLETE' in log
        and len(bits) == 1 and bits[0].stat().st_size > 1000000 and not result['errors']
        and not result['critical_diagnostics'] and result['only_bitgen_ran'] else 'FAIL_BITSTREAM_GENERATION')
    write(folder / 'RESULT.json', result)
    write(EVIDENCE / 'BITSTREAM.json', result)
    print(json.dumps(result, indent=2), flush=True)
    require(result['status'].startswith('PASS_'), 'Preserve first bit-generator failure; no blind retry')


def package():
    bit = read(EVIDENCE / 'BITSTREAM.json')
    require(bit['status'] == 'PASS_LOCAL_SRAM_BITSTREAM_GENERATED_NOT_BOARD', 'No qualified local bit')
    identity = read(OUT / 'IDENTITY.json')
    require(all(sha(p) == digest for p, digest in identity['frozen_snapshot'].items()),
            'Frozen candidate changed before packaging')
    packet = OUT / 'first_board_package'
    packet.mkdir(exist_ok=False)
    accepted = REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/artifacts/soc125_field_accepted_20261023'
    copies = {}
    for name in ['d750_b044_lcd_touch_integration.sbit', 'loader.bin', 'LOADER_IMAGE.json', 'selected_build.json']:
        copies['v1/' + name] = accepted / name
    copies['v1/run_soc_bringup.py'] = REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/host/run_soc_bringup.py'
    for name in ['board_access_guard.py', 'uart_download.py', 'package_firmware.py']:
        copies['tools/' + name] = REPO / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools' / name
    copies.update({
        'board_handoff.py': REPO / 'experiments/vision_video/board_handoff.py',
        'test_offline.py': REPO / 'experiments/vision_video/test_board_handoff.py',
        'rc2/rc2_hdmi_centered.sbit': Path(bit['bitstreams'][0]['path']),
        'rc2/smoke.bin': BASE / 'first_smoke_r1/smoke.bin',
        'rc2/expected_uart.txt': BASE / 'first_board_packet_20261101/expected_uart.txt',
        'rc2/smoke.c': BASE / 'first_smoke_r1/smoke.c',
        'rc2/start.S': BASE / 'first_smoke_r1/start.S',
        'rc2/link.ld': BASE / 'first_smoke_r1/link.ld',
        'evidence/bitgen.stdout.log': OUT / 'bitgen_r1/stdout.log',
        'evidence/generate.tcl': OUT / 'bitgen_r1/generate.tcl',
        'evidence/bitgen.bgr': OUT / ('bitgen_r1/prj_tasks/pnr_1/generate_bitstream/' + TOP + '.bgr'),
        'evidence/BITSTREAM.json': EVIDENCE / 'BITSTREAM.json',
        'evidence/IDENTITY.json': EVIDENCE / 'IDENTITY.json',
        'evidence/BOOT_INIT.json': REPO / 'evidence/C10_RC2_HDMI_CENTERED_20261031/BOOT_INIT.json',
        'evidence/UART_BOOT_SMOKE_R3.json': REPO / 'evidence/C10_BOARD_USB_20261101/UART_BOOT_SMOKE_R3.json',
        'ONSITE_CHECKLIST_CN.md': EVIDENCE / 'ONSITE_CHECKLIST_CN.md',
        'RUNBOOK_CN.md': EVIDENCE / 'RUNBOOK_CN.md',
    })
    records = []
    for relative, source in copies.items():
        target = packet / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        require(sha(source) == sha(target), 'Package copy differs: ' + relative)
        records.append(dict(relative_path=relative, source=record(source), bytes=target.stat().st_size,
                            sha256=sha(target)))
    require(sha(packet / 'rc2/rc2_hdmi_centered.sbit') == bit['bitstreams'][0]['sha256'], 'Wrong RC2')
    require(sha(packet / 'v1/d750_b044_lcd_touch_integration.sbit') ==
            'b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9', 'Wrong rollback image')
    manifest = dict(status='OFFLINE_PACKAGE_READY_NOT_UPLOADED_OR_BOARD_TESTED',
        created_at=datetime.now().astimezone().isoformat(),
        rc2_bitstream_sha256=bit['bitstreams'][0]['sha256'],
        rc2_adf_sha256=ADF_SHA,
        v1_bitstream_sha256='b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9',
        remote_directory='C:/Users/xj_desktop/c10_rc2_first_board_20261102',
        current_board_access='FORBIDDEN_UNTIL_ONSITE_CONFIRMATION', files=records)
    write(packet / 'MANIFEST.json', manifest)
    write(EVIDENCE / 'PACKAGE_MANIFEST.json', manifest)
    archive = OUT / 'c10_rc2_first_board_20261102.zip'
    require(not archive.exists(), 'Do not overwrite an existing delivery archive')
    with zipfile.ZipFile(archive, 'x', compression=zipfile.ZIP_DEFLATED) as z:
        for path in sorted(packet.rglob('*')):
            if path.is_file():
                z.write(path, Path('c10_rc2_first_board_20261102') / path.relative_to(packet))
    with zipfile.ZipFile(archive) as z:
        require(z.testzip() is None, 'ZIP CRC failure')
        for row in records:
            name = 'c10_rc2_first_board_20261102/' + row['relative_path']
            require(hashlib.sha256(z.read(name)).hexdigest() == row['sha256'], 'ZIP SHA mismatch')
    result = dict(status='PASS_PACKAGE_FILES_AND_ZIP_SHA_NOT_BOARD', packet=str(packet),
                  manifest=record(packet / 'MANIFEST.json'), archive=record(archive), files=len(records),
                  hardware_accessed=False, uploaded=False)
    write(EVIDENCE / 'PACKAGE.json', result)
    print(json.dumps(result, indent=2), flush=True)


def verify():
    package_result = read(EVIDENCE / 'PACKAGE.json')
    packet = Path(package_result['packet'])
    require(sha(packet / 'MANIFEST.json') == package_result['manifest']['sha256'], 'Package manifest changed')
    require(sha(package_result['archive']['path']) == package_result['archive']['sha256'], 'Delivery ZIP changed')
    folder = OUT / 'offline_validation_r1'
    folder.mkdir(exist_ok=False)
    steps = []
    for name, command in [
        ('precheck', [sys.executable, '-B', 'board_handoff.py', 'precheck',
                      '--pds-bin', 'A:/pango/PDS_2025.2-ads/bin']),
        ('safety_tests', [sys.executable, '-B', 'test_offline.py'])]:
        started = time.monotonic()
        with (folder / (name + '.log')).open('wb') as log:
            done = subprocess.run(command, cwd=packet, stdin=subprocess.DEVNULL,
                                  stdout=log, stderr=subprocess.STDOUT, timeout=30)
        row = dict(name=name, command=command, exit_code=done.returncode,
                   seconds=round(time.monotonic()-started, 3), log=record(folder / (name + '.log')))
        steps.append(row)
        write(folder / 'RESULT.json', dict(status='CHECKING', steps=steps))
        require(done.returncode == 0, 'Offline validation failed: ' + name)
    bit = read(EVIDENCE / 'BITSTREAM.json')
    log = Path(bit['log']['path']).read_text(encoding='utf-8', errors='replace')
    processes = re.findall(r'Process "([^"]+)" started\.', log)
    require(processes == ['Generate Bitstream'], 'Unexpected implementation task in bit-generation log')
    require(sha(CANDIDATE / ('prj_tasks/pnr_1/place_route/' + TOP + '_pnr.adf')) == ADF_SHA,
            'Frozen ADF differs after all offline work')
    help_log = OUT / 'tool_help/commands.stdout.log'
    result = dict(status='PASS_COMPLETE_OFFLINE_PRECHECK_NO_BOARD_ACCESS', steps=steps,
        package_manifest_sha256=package_result['manifest']['sha256'],
        package_archive=package_result['archive'], bitgen_processes=processes,
        pds_shell=record(PDS), bitgen_output_sha256=bit['bitstreams'][0]['sha256'],
        adf_sha256=ADF_SHA, jtag_scans=0, ssh_connections=0, uart_opens=0,
        synthesis_place_route_runs=0, deleted_files=0,
        independent_drc='NOT_PROVEN; no public standalone DRC command found in prior loaded-design inventory or current help inventory. No hidden checker was invoked.',
        help_inventory=dict(log=record(help_log),
            unsupported_help_command='set_device: Flow-0160 during help-only query; not a bit-generator error. Retained, not used.',
            gen_bit_stream_help='SUPPORTED and used successfully with input_db_file/create_bit_file/write_drm_data/CRC options'),
        only_remaining_onsite_node='Confirm same accepted board powered, safe rails/J20/J24/accessories and JTAG connection, board released; then execute the authorized V1 health stage. RC2 programming separately authorized after V1 PASS.')
    write(folder / 'RESULT.json', result)
    write(EVIDENCE / 'OFFLINE_PRECHECK.json', result)
    print(json.dumps(result, indent=2), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['audit', 'bitstream', 'package', 'verify'])
    args = parser.parse_args()
    {'audit': audit, 'bitstream': bitstream, 'package': package, 'verify': verify}[args.action]()


if __name__ == '__main__':
    main()
