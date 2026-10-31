"""Hash the actual RC signoff inputs and preserve unclosed external contracts."""
from pathlib import Path, PurePosixPath
import hashlib
import json
import re
import subprocess
import xml.etree.ElementTree as ET

import run as c
import release_candidate as rc


def file_record(path):
    path = Path(path)
    return {'path': str(path), 'sha256': c.sha(path), 'bytes': path.stat().st_size}


def unique_windows_hashes(records):
    seen, result = {}, {}
    for name, digest in records.items():
        key = str(Path(name).resolve()).casefold()
        if key in seen:
            if result[seen[key]] != digest:
                raise RuntimeError('conflicting hashes for Windows path aliases: ' + name)
        else:
            seen[key] = name
            result[name] = digest
    return result


def verify_firmware(result):
    build = result['stages']['firmware']
    records = [build['actual_service']] + build['artifacts']
    for item in records:
        if c.sha(item['path']) != item['sha256']:
            raise RuntimeError('compiled firmware artifact changed: ' + item['path'])
    if c.sha(rc.OUT / 'firmware/build.sh') != build['build_script_sha256']:
        raise RuntimeError('compiled firmware build script changed')
    return records


def camera_source_archives():
    folders = {'CAMERA_CPU_COPY.json': 'camera_cpu_copy_counts_r2',
               'CAMERA_CACHE_PROBE.json': 'camera_cpu_cache_probe',
               'CAMERA_EVICTION_PROBE.json': 'camera_cpu_evict_probe',
               'CAMERA_IRQ_PROBE.json': 'camera_cpu_irq_probe',
               'CAMERA_RTOS_PROBE.json': 'camera_rtos_r5'}
    records = {}
    for name, directory in folders.items():
        proof = c.read(rc.EVIDENCE / name)
        folder = rc.OUT / directory
        snapshots, missing = {}, []
        for original, digest in proof['inputs'].items():
            basename = Path(original).name
            prefix = hashlib.sha256(original.encode()).hexdigest()[:8] + '_'
            matches = [p for p in [folder / 'source' / basename,
                       folder / 'source' / (prefix + basename)] if p.exists() and c.sha(p) == digest]
            if matches:
                snapshots[original] = file_record(matches[0])
            else:
                missing.append({'original': original, 'expected_sha256': digest})
        if missing and name not in ['CAMERA_CPU_COPY.json', 'CAMERA_CACHE_PROBE.json']:
            raise RuntimeError('qualified camera source snapshot missing: ' + name)
        binaries = []
        for filename, key in [('copy.elf', 'elf'), ('copy.bin', 'app')]:
            path = folder / filename
            if c.sha(path) != proof['firmware_sha256'][key]:
                raise RuntimeError('camera binary changed: ' + str(path))
            binaries.append(file_record(path))
        if c.sha(folder / 'run.log') != proof['run']['log_sha256']:
            raise RuntimeError('camera log changed: ' + directory)
        records[name] = {'evidence': file_record(rc.EVIDENCE / name),
            'source_snapshots': snapshots, 'firmware': binaries, 'run_log': file_record(folder / 'run.log'),
            'missing_exact_source_snapshots': missing,
            'status': 'PASS_EXACT_SOURCE_BINARY_LOG_ARCHIVE' if not missing else
                      'LEGACY_SOURCE_SNAPSHOT_GAP_BINARY_AND_LOG_REPLAY_RETAINED'}
    result = {'scope': 'Read-only archive check; no functional rerun or replacement of original results.',
              'records': records}
    c.write(rc.EVIDENCE / 'CAMERA_SOURCE_ARCHIVES.json', result)
    return result


def record_cleanup():
    path = c.REPO / 'evidence/EXPERIMENT_CLEANUP_REPORT_20261031_UNIFIED_RC.json'
    if path.exists():
        row = c.read(path)
        if row['deleted_files'] or row['removed_file_count'] or row['released_bytes']:
            raise RuntimeError('not the zero-deletion preservation record')
        for name, digest in row['retained_sha256'].items():
            if c.sha(name) != digest:
                raise RuntimeError('retained cleanup evidence changed: ' + name)
        return file_record(path)
    command = ['powershell', '-NoProfile', '-Command',
        "@{ volumes=@(Get-PSDrive A,C,D | ForEach-Object { @{name=$_.Name;free_bytes=$_.Free} }); "
        "protected_cpu175=@(Get-CimInstance Win32_Process -Filter 'ProcessId=63304' | "
        "Select-Object ProcessId,Name,CommandLine) } | ConvertTo-Json -Depth 5 -Compress"]
    before = json.loads(subprocess.check_output(command).decode('utf-8-sig'))
    manifest = rc.check_locked()
    result = c.read(rc.OUT / 'RESULT.json')
    retained = dict(manifest['protected'])
    retained.update({v['path']: v['sha256'] for v in result['artifacts']})
    for name, digest in retained.items():
        if c.sha(name) != digest:
            raise RuntimeError('physical/protected evidence changed: ' + name)
    for file in [rc.OUT / 'MANIFEST.json', rc.OUT / 'RESULT.json',
                 rc.OUT / 'sd_full_fifo_r4/PREPARED.json', rc.OUT / 'sd_full_fifo_r4/RESULT.json']:
        retained[str(file)] = c.sha(file)
    after = json.loads(subprocess.check_output(command).decode('utf-8-sig'))
    row = {'status': 'PRESERVE_REFERENCED_CACHES_NO_DELETION',
        'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
        'deleted_files': [], 'whitelist': [], 'removed_file_count': 0,
        'removed_logical_bytes': 0, 'released_bytes': 0,
        'accounting_verified': True,
        'before': before, 'after': after,
        'volume_changes_are_not_cleanup_savings': True,
        'retained_sha256': retained,
        'retained': ['All RC and historical PDS databases, logs, netlists, constraints, ROM and Golden/model inputs',
            '/tmp/c10-unified-rc1-sd-fifo-r4-obj: shared by SD and real CPU Camera component executables',
            'All failed SD/Boot/Camera preparations and simulations, binaries and exact source archives',
            '/tmp/c10-unified-rc1-sd-runtime-fifo-r4/A: -> /mnt/a; no recursive traversal',
            'V1, CPU175 GUI63304, main, Touch, upstream, Git and Codex sessions'],
        'reason': 'Current compiler cache is a reproducibility dependency. No unreferenced cache was selected; no delete command executed.'}
    c.write(path, row)
    return file_record(path)


def sd_terminal_outcome(sd):
    if sd['status'].startswith('RUNNING'):
        raise RuntimeError('existing bounded SD process has no terminal result')
    folder = rc.OUT / 'sd_full_fifo_r4'
    prepared = c.read(folder / 'PREPARED.json')
    for name, digest in prepared['inputs'].items():
        if c.sha(name) != digest:
            raise RuntimeError('joint test input changed: ' + name)
    for key in ['model', 'card']:
        if c.sha(prepared[key]['path']) != prepared[key]['sha256']:
            raise RuntimeError('joint data changed: ' + key)
    log_path = folder / 'execute_paths_r2/execute.log'
    if c.sha(log_path) != sd['execute']['log_sha256']:
        raise RuntimeError('joint terminal log changed')
    log = log_path.read_text(errors='replace')
    progress = [v for v in log.splitlines() if v.startswith('CLOSURE_CPU_PROGRESS ')]
    def values(line):
        return {k: int(v, 16 if k == 'PC' else 10) for k, v in
                re.findall(r'\b(CPU|PC|completed|load_bytes|CRC_beats|AR|AW|B)=(\w+)', line)}
    last = values(progress[-1]) if progress else {}
    previous = values(progress[-2]) if len(progress) > 1 else {}
    ready = 'UNIFIED_CPU_SD_FULL_MODEL_READY' in log
    complete = 'UNIFIED_SD_FULL74_TWO_FRAME_PASS' in log
    failure = next((v for v in log.splitlines() if any(t in v for t in
        ['CLOSURE_CPU_FAIL', '** Fatal:', 'Assertion failed', '$readmem file not found'])), None)
    bytes_written = last.get('load_bytes', 0)
    if ready:
        phase = 'NPU_TWO_FRAME_EXECUTION'
    elif bytes_written < 47212544:
        phase = 'STATIC_WEIGHT_INITIALIZATION'
    elif bytes_written == 47212544:
        phase = 'STATIC_WEIGHT_READBACK_OR_RETURN'
    elif bytes_written <= 47212544 + 2764800:
        phase = 'CAMERA_SEED_LOAD_OR_READBACK'
    elif bytes_written < 72378368:
        phase = 'SCRATCH_ZERO_INITIALIZATION'
    else:
        phase = 'FINAL_SCRATCH_CRC_OR_READY_BARRIER'
    io_progress = any(last.get(k, 0) > previous.get(k, 0) for k in
                      ['load_bytes', 'CRC_beats', 'completed', 'AR', 'AW']) if previous else False
    passed = sd['execute']['exit_code'] == 0 and ready and complete and failure is None
    reason = 'PASS_SAME_EXECUTION' if passed else ('FIRST_LOGGED_FAILURE' if failure else
        'BUDGET_EXHAUSTED_WITH_DATA_PROGRESS' if sd['execute']['exit_code'] == 124 and io_progress else
        'INCOMPLETE_REQUIRES_FIRST_STATE_DIAGNOSIS')
    return {'status': reason, 'phase_at_last_sample': phase, 'last_sample': last,
        'last_sample_delta': {k: last.get(k, 0) - previous.get(k, 0) for k in
            ['CPU', 'load_bytes', 'CRC_beats', 'AR', 'AW', 'completed']} if previous else {},
        'first_logged_failure': failure, 'model_ready': ready, 'two_full74_complete': complete,
        'raw_result': file_record(folder / 'RESULT.json'), 'log': file_record(log_path),
        'firmware': file_record(prepared['firmware']), 'stage_inference':
            'Initialization order is weights, Camera seed, scratch. Counters are bounded samples, not final memory snapshots or standalone CRC PASS markers.',
        'qualification': prepared['scope'], 'no_restart_or_budget_extension': True}


def sd_terminal_diagnosis(outcome):
    sample = outcome['last_sample']
    pc = sample.get('PC')
    if pc is None:
        return {'status': 'NO_SAMPLED_PC_NO_INSTRUCTION_DIAGNOSIS'}
    elf = Path(outcome['firmware']['path']).with_name('freertos_demo.elf')
    first = max(0, (pc & ~63) - 64)
    command = ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-objdump',
               '-d', '--start-address=' + hex(first), '--stop-address=' + hex(first + 192),
               '/mnt/' + elf.drive[0].lower() + '/' + elf.as_posix()[3:]]
    folder = rc.OUT / 'sd_full_fifo_r4'
    execution = c.step(folder, 'terminal_objdump', command, 20)
    if execution['exit_code'] != 0:
        raise RuntimeError('terminal ELF disassembly failed')
    log = folder / 'terminal_objdump.log'
    instructions = log.read_text(errors='replace')
    zero_loop = all(re.search(pattern, instructions) for pattern in [
        r'84308188:\s+0007a023\s+sw\s+zero,0\(a5\)',
        r'8430818c:\s+00478793\s+addi\s+a5,a5,4',
        r'84308190:\s+fee79ce3\s+bne\s+a5,a4,84308188'])
    active_zero = (zero_loop and pc in [0x84308188, 0x8430818c, 0x84308190]
                   and outcome['phase_at_last_sample'] == 'SCRATCH_ZERO_INITIALIZATION'
                   and outcome['last_sample_delta'].get('load_bytes', 0) > 0
                   and outcome['last_sample_delta'].get('AW', 0) > 0)
    delta = outcome['last_sample_delta']
    cost = ({'cpu_cycles_per_initialized_byte': delta['CPU'] / delta['load_bytes'],
             'initialized_bytes_per_new_aw': delta['load_bytes'] / delta['AW']}
            if active_zero else None)
    row = {'status': 'OBSERVED_ZERO_STORE_LOOP_WITH_DDR_PROGRESS' if active_zero else
                     'INSTRUCTION_WINDOW_RECORDED_NO_ZERO_LOOP_CLASSIFICATION',
        'elf': file_record(elf), 'disassembly': file_record(log), 'execution': execution,
        'sample': sample, 'sample_delta': outcome['last_sample_delta'],
        'sampled_zero_initialization_cost': cost,
        'source': file_record(c.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/software/c10_payload.c'),
        'instruction_check_scope': 'Exact archived firmware only; sampled PC and all three loop opcodes checked against its ELF.',
        'limits': 'Read-only terminal diagnosis, not a final DDR snapshot, full payload CRC, Full74 or BOARD PASS.'}
    path = rc.EVIDENCE / 'SD_FULL_TERMINAL_DIAGNOSIS.json'
    c.write(path, row)
    return file_record(path)


def collect():
    manifest = rc.check_locked()
    result = c.read(rc.OUT / 'RESULT.json')
    sd = c.read(rc.EVIDENCE / 'SD_FULL.json')
    if sd['status'].startswith('RUNNING'):
        raise RuntimeError('wait for the existing bounded SD execution before final delivery collection')
    sd_outcome = sd_terminal_outcome(sd)
    verified_firmware = verify_firmware(result)
    sd_diagnosis = sd_terminal_diagnosis(sd_outcome)
    camera_archives = camera_source_archives()
    cleanup = record_cleanup()
    source = rc.OUT / 'source'
    fdc = rc.OUT / 'constraints/board_with_tx_pins.fdc'
    phy = rc.OUT / 'rtl8211f_datasheet.pdf'
    docs = Path('A:/pango/PDS_2025.2-ads/doc')
    interfaces = [
        {'group': 'DDR_PHY', 'status': 'PENDING_BOARD_AND_VENDOR_EXTERNAL_SIGNOFF',
         'source': 'RC DDR IDF, generated PHY FDC/SCF, board_with_tx_pins.fdc:954-984; actual routed Slow/Fast PHY paths',
         'contract': 'Generated PHY clocks, PHASE_SHIFT=2, edges5/13/21 and vendor multicycle2 retained. Internal SERDES timing is not an external DQ/DQS/CA board signoff.',
         'missing': ['actual board DDR device/BOM and PCB skew', 'vendor signoff procedure for DQ/DQS/CA and ordinary top-level missing-delay diagnostics'],
         'no_guessed_delay_added': True},
        {'group': 'RGMII_RX', 'status': 'PENDING_PCB_DELAY_AND_PHY_READBACK',
         'source': 'RTL8211F Rev1.4 Table60 PDF67/printed60; FDC1121-1165; rtl8211f_mdio_init.v',
         'contract': {'clock_period_ns': 7.2, 'phy_output_setup_hold_min_ns': 1.2,
                      'existing_input_delay_min_max_ns': [-2.65, -0.95],
                      'existing_assumed_pcb_skew_ns': 0.25, 'existing_assumed_noise_ns': 0.10},
         'missing': ['prove PCB skew bound', 'new-candidate MDIO RXDLY readback'],
         'limits': 'Same-edge setup/next-opposite hold pairing retained; no blanket asynchronous exception.'},
        {'group': 'RGMII_TX', 'status': 'PENDING_PAD_CLOCK_AND_OUTPUT_DELAYS',
         'source': 'RTL8211F Rev1.4 Table60 PDF67; pin strapping PDF16/23; pgl_rgmii_r0_mirror_tx.v:599-626',
         'contract': {'receiver_setup_hold_min_ns': 1.0, 'without_internal_delay_tx_skew_min_max_ns': [-0.5, 0.5],
                      'internal_delay_typical_ns_not_a_bound': 2.0,
                      'txd_pads': ['E20', 'B21', 'C21', 'D21']},
         'missing': ['actual PHY revision and post-reset TXDLY readback', 'TX delay min/max and PCB skew',
                     'propagated TXC pad clock, rising/falling output checks'],
         'limits': 'Actual TXD OPPOSITE_EDGE and TXC/TXCTRL SAME_EDGE ODDRs exist. Typical delay cannot establish min/max.'},
        {'group': 'SD', 'status': 'PENDING_CARD_BOARD_BOUNDARY_REPORTED_TIMING_TO_BE_AUDITED',
         'source': 'FDC1058-1112; sd_sectors_high.v; AXI2SD.v',
         'contract': {'sd_pad_clock': 'soc_clk_125 /4,31.25MHz despite legacy name sd_hs_clk_50',
                      'input_delay_min_max_ns': [2.5, 16.0], 'command_output_max_ns': 7.0,
                      'rtl_parameters': {'SD_DATA_CLK_HZ': 50000000, 'SD_IO_PIPELINE': 1}},
         'missing': ['card timing mode and board trace validation', 'readback/CRC on actual card'],
         'digital_evidence': 'SD_SAMPLING_WINDOW.json: unchanged125MHz/PIPE1 controller performs CMD6 CHECK/SWITCH, selects group1 high speed and reads512B exactly at DAT tOD3ns and16ns; actual pad period32ns. INIT preclocks reduced only in directed unit. These two assumed points are not measured PCB bounds or a complete timing sweep.',
         'limits': 'Read-only four-bit SD DAT outputs are inactive; CMD is bidirectional. RTL card-model PASS is not board qualification.'},
        {'group': 'HDMI_RGB', 'status': 'PENDING_PCB_SKEW_CONFIRMATION',
         'source': 'FDC946-950 cites MS7210 HJ-BMJL-PD-002 B/0 pp13-14',
         'contract': {'forwarded_clock': 'inverted pixclk_out', 'receiver_setup_hold_ns': [0.879, 0.22],
                      'existing_output_delay_max_min_ns': [1.379, -0.720], 'assumed_board_skew_ns': 0.5},
         'missing': ['confirm installed transmitter and PCB skew allowance'],
         'limits': 'Existing constraint citation is not an independently checked schematic or datasheet identity.'},
        {'group': 'UART', 'status': 'PENDING_ASYNC_PROTOCOL_SIGNOFF',
         'source': 'uart_rx_phy.v, uart_tx_phy.v, soc_uart_axi.v',
         'contract': 'Asynchronous serial, input synchronizers and bit sampling; ordinary synchronous input delay is not sufficient.',
         'missing': ['baud/tolerance and synchronizer audit for RC; board UART check']},
        {'group': 'LCD_TOUCH', 'status': 'PENDING_EXTERNAL_DEVICE_AND_PROTOCOL_SIGNOFF',
         'source': 'soc_peripheral_subsystem.v, gt911.c, lcd_service.c',
         'contract': 'Software-driven parallel LCD pulses plus open-drain Touch I2C, sampled inputs and IRQ. Preserve frozen drivers.',
         'missing': ['installed LCD timing table', 'pulse-width/setup/hold audit', 'Touch pullup/rise-time and IRQ synchronization']},
        {'group': 'HDMI_I2C_MDIO', 'status': 'PENDING_SERIAL_PROTOCOL_SIGNOFF',
         'source': 'rtl8211f_mdio_init.v and video configuration I2C sources',
         'contract': 'Serial management clocks and bidirectional/open-drain pins; review turnaround, minimum pulse widths and input synchronization.',
         'missing': ['device identity/pullups/PCB timing', 'actual management-clock and readback verification']},
        {'group': 'RESET_LED_REFERENCE_CLOCK', 'status': 'PENDING_FINAL_CLASSIFIED_REVIEW',
         'source': 'top-level rst_sync, DDR differential reference clock and LED assignments',
         'contract': 'Reference clock is a clock input; LEDs static/status outputs; external reset assertion asynchronous with local synchronized release.',
         'missing': ['final reset recovery/removal coverage and actual board pin/voltage review']}
    ]
    idfs = []
    for item in manifest['inputs']:
        if item['path'].endswith('.idf'):
            root = ET.parse(item['path']).getroot()
            text = ET.tostring(root, encoding='unicode')
            if 'MT41K' in text:
                idfs.append(dict(file_record(item['path']),
                    configuration='MT41K256M16XX; DQ32; input125MHz; DFI period8000ps. Board BOM not inferred from IP setting.'))
    io = {'status': 'PENDING_EXTERNAL_IO_NOT_SIGNED_OFF', 'candidate': str(rc.OUT),
          'fdc': file_record(fdc), 'interfaces': interfaces, 'ddr_configuration': idfs,
          'phy_datasheet': dict(file_record(phy), revision='1.4',
             url='https://m5stack.oss-cn-shenzhen.aliyuncs.com/resource/docs/products/core/M5CoreMP135/RTL8211F.pdf'),
          'drc': {'status': 'PENDING_INDEPENDENT_SUPPORTED_POST_ROUTE_CHECK',
             'documents_checked': [file_record(docs / name) for name in [
                 'UG990004_Tcl_Command_User_Guide.pdf', 'UG990202_Design_Workspace_User_Guide.pdf',
                 'UG990002_Pango_Design_Suite_User_Guide.pdf']],
             'finding': 'No documented independent check_drc/report_drc entry found. Workspace PDF126/127 DRC-0089/0090/2056/2057 are Device Map checks. Map zero diagnostics and Router zero unrouted/overuse retained; not substituted for independent DRC.'},
          'search_boundary': 'Finite search of local repo/docs, Pango docs, user documents/downloads and D: found no verified board schematic/PCB skew contract. No guessed timing or new exceptions.'}
    c.write(rc.EVIDENCE / 'IO_SIGNOFF.json', io)
    gap = {
        'status': 'SOURCE_CONFIRMED_GAPS_NOT_END_TO_END_CAMERA_PASS',
        'source_identity': [file_record(source / name) for name in [
            'colorbar2hdmi_ddr_test_125.sv', 'pc_video_udp_rx.v', 'p125_camera_reader.sv',
            'vision_soc_endpoint.sv', 'vision_frame_rearm.sv']],
        'video_producer': 'Top395-448 and pc_video_udp_rx.v13-16,303-318: CAM0 RGB565 big-endian wire -> parser bit replication -> 32-bit00RRGGBB W0 words -> three video buffers. DDR little-endian bytes are B,G,R,0, NOT packedRGB565. W0 DMA completion commits display buffer. Historical host box rendering remains described in the source.',
        'npu_input': 'p125_camera_reader CAMERA=0x02800000, fixed1280x720 RGB888; reads even rows and ingress generates640x640 letterbox/TILE4. Not physically connected to W0 expanded00RRGGBB.',
        'actual_cpu_results': 'RC npu_service reads post MMIO six words per actual detection into soc_npu_result; no production result-to-video renderer is called.',
        'minimal_missing_steps': [
            'Acquire a completed video frame with atomic frame_id/buffer ownership; prevent producer reuse until snapshot completes.',
            'Repack video32-bit00RRGGBB words into packedR,G,B NPU input. Video CPU0x80000000 is actually L1-cacheable despite L2 bypass; CPU0x90000000 is a different DDR region, not a video alias. NPU input0x92800000 is uncached. RC-specific32KiB eviction fallback passed two tiny CPU frame updates but requires exclusive cached access/frame lease/reserved buffer and full-frame validation before integration. Fence alone fails.',
            'Run NPU against the immutable snapshot, tag actual results with frame_id/generation, copy results before post ACK and rearm.',
            'Render actual boxes into an owned display frame or frame-tagged overlay and commit at a frame boundary; explicitly handle stale/late results.',
            'Test Camera+display+NPU DDR contention, dropped frames and recovery; do not equate video refresh rate with inference FPS.'
        ],
        'rearm_scope': 'Production endpoint drain/Fence/ACK/reset/generation is implemented and routed. Its two-frame firmware is not yet a continuous live-Camera ownership scheduler.',
        'final_model': 'Current640x640/80-class COCO reference is not a face checkpoint. Finite filename search, including ignored files, under A:/npu_schedule_26研究生数模 found no .pt/.onnx/face YAML/JSON. Teammate must identify a real checkpoint; no model fabricated.',
        'isolated_pixel_adapter': {'evidence': 'CAMERA_PIXELS.json',
            'qualification': 'Full1280x720 packing,65536 source colors,ASAN/UBSAN,7 negative cases andRV32 object PASS. Not linked to RC firmware, no CPU RTL/frame lease/DMA/Camera/HDMI claim.',
            'full_frame_read_write_bytes': [3686400,2764800], 'cpu_word_accesses_not_axi_transactions': 1612800,
            'transaction_correction': 'Earlier all-uncached estimate is invalid for video source: L1 line reads observed. Full-frame AXI count and throughput remain unmeasured.',
            'performance': 'CPU cost not measured, explicit minimal functional fallback only; not a realtime throughput claim.'},
        'cpu_coherency': {
            'first_copy': 'CAMERA_CPU_COPY.json: FAIL, only8 video DDR beats for64 source words; original uncached coverage assertion retained',
            'negative': 'CAMERA_CACHE_PROBE.json:192 stale bytes after external update, zero second-frame video reads despite fence',
            'isolated_workaround': 'CAMERA_EVICTION_PROBE.json: two fresh192B CPU copies with8 new DDR beats each, independent physical bytes/guards and all B responses drained',
            'replacement_proof': 'CAMERA_CACHE_POLICY.json:95040 initial full-set tag/policy states, exact locked RC tree-PLRU equations',
            'interrupt_guard': 'CAMERA_IRQ_PROBE.json: real mtime expires during masked sweep and is serviced after restore; disabled/enabled MIE and invalid-input return preserved, two fresh192B CPU copies. App-entry component only, not FreeRTOS integration.',
            'rtos_component': 'CAMERA_RTOS_PROBE.json: real D750/FreeRTOS task,5 ticks,2 instruction-checked scheduler ECALLs, critical-section sweep and two192B fresh copies. Host immutable tiny lease, not production Camera integration or full-frame throughput.',
            'clean_video_precondition': 'CPU never writes DMA video buffers; dirty old video lines could overwrite a fresh DMA frame during eviction. Software fallback is not a general DMA invalidate operation.',
            'scope': 'App-entry CPU component, not production RC integration, FreeRTOS Camera scheduling, full-frame performance, HDMI or BOARD',
            'production_rtl_or_rc_firmware_changed': False},
        'board': 'NOT_RUN', 'rtl_changed_by_this_audit': False
    }
    c.write(rc.EVIDENCE / 'CAMERA_DELIVERY_GAPS.json', gap)
    app = rc.OUT / 'firmware/sd_golden'
    build = c.read(app / 'C10_FIRMWARE_BUILD_RESULT.json')
    def windows_path(value):
        parts = PurePosixPath(value).parts
        return Path(parts[2] + ':/').joinpath(*parts[3:]) if value.startswith('/mnt/') else Path(value)
    software = [windows_path(p) for p in build['input_sha256']]
    software += [rc.OUT / 'firmware/npu_service.c', rc.OUT / 'firmware/build.sh']
    package = c.REPO / 'evidence/c10_firmware_build_20261029_r16/source/software'
    for directory in [package / 'freertos_demo', package / 'fatfs_cn']:
        software += [p for p in directory.rglob('*') if p.is_file() and p.suffix in ['.c', '.h', '.S', '.ld']]
    hashes = dict((p, digest) for p, digest in ((v['path'], v['sha256']) for group in
        ['inputs', 'rom_inputs', 'headers', 'firmware'] for v in manifest[group]))
    for path in software:
        hashes[str(path)] = c.sha(path)
    for path in app.iterdir():
        if path.suffix in ['.elf', '.bin', '.map', '.json'] and path.is_file():
            hashes[str(path)] = c.sha(path)
    for item in result.get('artifacts', []):
        if c.sha(item['path']) != item['sha256']:
            raise RuntimeError('physical artifact no longer matches result')
        hashes[item['path']] = item['sha256']
    for path in [rc.PROJECT, rc.OUT / 'synth.tcl', rc.OUT / 'constraints/exact_synth.scf']:
        hashes[str(path)] = c.sha(path)
    for name in ['TIMING.json', 'CONSTRAINT_COVERAGE.json', 'IO_SIGNOFF.json', 'BOOT_INIT.json',
                 'CAMERA_DELIVERY_GAPS.json', 'CAMERA_PIXELS.json', 'CAMERA_CPU_COPY.json',
                 'CAMERA_CACHE_PROBE.json', 'CAMERA_EVICTION_PROBE.json', 'CAMERA_CACHE_POLICY.json',
                 'CAMERA_IRQ_PROBE.json', 'CAMERA_RTOS_PROBE.json', 'SD_SAMPLING_WINDOW.json',
                 'CAMERA_SOURCE_ARCHIVES.json', 'BOOT_PREFIX.json', 'SD_FULL.json',
                 'SD_FULL_TERMINAL_DIAGNOSIS.json']:
        path = rc.EVIDENCE / name
        if path.exists():
            hashes[str(path)] = c.sha(path)
            if name == 'TIMING.json':
                hashes.update(c.read(path)['source_sha256'])
    delivery = {'status': result['status'], 'git_evidence_commit': subprocess.check_output(
        ['git', 'rev-parse', 'HEAD'], cwd=c.REPO, text=True).strip(),
        'rc_manifest': file_record(rc.OUT / 'MANIFEST.json'), 'result': file_record(rc.OUT / 'RESULT.json'),
        'firmware_matches_recorded_build': verified_firmware,
        'isolated_camera_archive_qualification': camera_archives,
        'experiment_cleanup_report': cleanup,
        'inputs_and_outputs_sha256': unique_windows_hashes(hashes),
        'firmware_metadata_correction': 'Compiled service is isolated unified_rc1/firmware/npu_service.c, SHA listed here and in RESULT.stages.firmware.actual_service. Old packager input_sha256 also lists formal SW/npu_service.c but it was not the selected compilation unit.',
        'cpu_qualification': manifest['qualification'], 'cpu_reset_boundary': manifest['cpu_entry_boundary'],
        'tools': {'pds_shell': file_record(c.PDS), 'riscv_gcc': build['toolchain'],
                  'cpu_workload_qualification': file_record(c.EVIDENCE / 'CPU_QUALIFICATION.json')},
        'full_sd_execution': c.read(rc.EVIDENCE / 'SD_FULL.json') if (rc.EVIDENCE / 'SD_FULL.json').exists() else 'NOT_RUN',
        'full_sd_terminal': sd_outcome,
        'full_sd_terminal_diagnosis': sd_diagnosis,
        'bitstream': 'BLOCKED_IO_DRC_SIGNOFF_NOT_GENERATED', 'board': 'NOT_RUN'}
    c.write(rc.EVIDENCE / 'DELIVERY.json', delivery)
    print('RC_DELIVERY_HASH_AND_PENDING_IO_MATRIX_SAVED', len(hashes), flush=True)


if __name__ == '__main__':
    collect()
