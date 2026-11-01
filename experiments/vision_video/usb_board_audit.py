"""Read original USB board sources; all derived data stays in the A: workspace."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import subprocess
import shutil
import xml.etree.ElementTree as ET

USB = Path('E:/PGL200H_raw')
REPO = Path(__file__).resolve().parents[2]
OUT = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/usb_board_audit_20261101')


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(name, value):
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def inspect():
    import fitz
    sources = list((USB / '3_Hardware').rglob('*'))
    sources += list((USB / '1_Demo_document').rglob('*200HP*.pdf'))
    sources += list((USB / '4_IC_datasheet/Ethernet_PHY').glob('*.PDF'))
    sources += list(USB.glob('PGL200H_*.md'))
    rows = []
    for p in sources:
        if not p.is_file():
            continue
        row = dict(path=str(p), bytes=p.stat().st_size, sha256=sha(p))
        if p.suffix.lower() == '.pdf':
            doc = fitz.open(str(p))
            row['pages'] = len(doc)
            pages = [page.get_text() for page in doc]
            (OUT / (p.stem + '.txt')).write_text('\n\f\n'.join(pages), encoding='utf-8')
            row['key_pages'] = [i + 1 for i, t in enumerate(pages) if re.search(r'RTL8211|PHY0_TX|MS7210|XCCC256|SCBV|L6_VADJ|J24', t)]
            print('PDF', p.name, len(doc), row['key_pages'])
        elif p.suffix.lower() in ('.pcb', '.sch'):
            data = p.read_bytes()
            row['header_hex'] = data[:64].hex()
            strings = [{'offset': m.start(), 'text': m.group().decode('gb18030', errors='replace')}
                       for m in re.finditer(rb'[\x20-\x7e\x80-\xfe]{5,}', data)]
            selected = [s for s in strings if re.search(r'RTL8211|PHY0_|MS7210|PADS|PowerPCB|MENTOR|Expedition|Layout|BASE.V1|CORE.V1|FR.?4|COPPER|DIELECTRIC|LAYER', s['text'], re.I)]
            row['key_strings'] = selected
            write(p.suffix[1:] + '_strings.json', strings)
            print(p.suffix, 'HEADER', row['header_hex'], 'key_strings', len(selected))
        rows.append(row)
    write('SOURCES.json', rows)


def render(pages):
    import fitz
    p = next((USB / '1_Demo_document').rglob('*200HP*.pdf'))
    doc = fitz.open(str(p))
    for page in pages:
        dest = OUT / ('manual_%02d.png' % page)
        doc[page - 1].get_pixmap(matrix=fitz.Matrix(1.5, 1.5)).save(str(dest))
        print(dest)


def layout():
    import fitz
    for p in (USB / '3_Hardware').rglob('*V1.2*\u70b9\u4f4d\u56fe.pdf'):
        doc = fitz.open(str(p))
        for n, page in enumerate(doc):
            dest = OUT / ('layout_' + ('CORE' if 'CORE' in p.name else 'BASE') + '_%d.png' % (n+1))
            page.get_pixmap(matrix=fitz.Matrix(1.5, 1.5)).save(str(dest))
            print(dest)


def remote():
    sys.path.insert(0, str(Path(__file__).parent))
    import board_readiness as board
    board.OUT = OUT
    rows = board.query_batch('remote_readonly_r1', {
        'identity_occupancy': "whoami; [Environment]::MachineName; Get-Service sshd,Tailscale -ErrorAction SilentlyContinue | Select-Object Name,Status; Get-CimInstance Win32_Process | Where-Object Name -match 'pds|cdt_|openocd|putty|tera|python' | Select-Object ProcessId,Name,CommandLine | ConvertTo-Json -Depth 3; $p='E:\\PDS_CPU\\handoff_20261009\\work\\soc200_scratch\\volatile_board_access.lock'; 'LOCK_EXISTS='+(Test-Path -LiteralPath $p); if(Test-Path -LiteralPath $p){Get-Item -LiteralPath $p | Select-Object Length,LastWriteTime; Get-Content -LiteralPath $p -Raw}",
        'usb_drivers': "Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match 'VID_0403|VID_10C4|VID_0547|VID_09FB' -or $_.FriendlyName -match 'Cable II|Pango|JTAG|Blaster' } | Select-Object Class,Status,FriendlyName,InstanceId | ConvertTo-Json -Depth 3; [IO.Ports.SerialPort]::GetPortNames(); Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID -match 'VID_0403|VID_10C4|VID_0547|VID_09FB' | Select-Object DeviceName,DeviceID,DriverProviderName,DriverVersion,InfName | ConvertTo-Json -Depth 3",
        'frozen_and_tools': "$r='C:\\Users\\xj_desktop\\d750_v06_runtime_20261022'; foreach($n in @('soc125-hdmi180-qualified-r1\\d750_b044_lcd_touch_integration.sbit','soc125-hdmi180-qualified-r1\\selected_build.json')){$p=Join-Path $r $n; if(Test-Path -LiteralPath $p){Get-FileHash -LiteralPath $p -Algorithm SHA256 | Format-List}}; foreach($n in @('pds.exe','cdt_js.exe','cdt_cfg_shell.exe')){$p=Join-Path 'D:\\pango\\PDS_2025.2-ads\\bin' $n; if(Test-Path -LiteralPath $p){Get-Item -LiteralPath $p | Select-Object FullName,Length,@{n='Version';e={$_.VersionInfo.FileVersion}}}}; netstat -ano | Select-String ':65420'",
    })
    write('REMOTE.json', dict(queries=rows, board_mutation=False, uart_open=False,
                             jtag_scan=False, power='UNCONFIRMED', occupant_permission='UNCONFIRMED'))


def attributes(path):
    text = path.read_text(encoding='utf-8-sig', errors='replace')
    rows = {}
    for port, key, value in re.findall(r'^define_attribute \{p:([^}]+)\} \{([^}]+)\} \{([^}]+)\}', text, re.M):
        rows.setdefault(port, {})[key] = value
    return rows


def compare():
    evidence = REPO / 'evidence/C10_RC2_HDMI_CENTERED_20261031'
    result = json.loads((evidence / 'RESULT.json').read_text(encoding='utf-8'))
    manifest = json.loads((evidence / 'MANIFEST.json').read_text(encoding='utf-8'))
    current, inputs = {}, []
    for row in manifest['inputs']:
        p = Path(row['path'])
        if p.suffix == '.fdc':
            current.update(attributes(p))
            inputs.append(dict(path=str(p), sha256=sha(p)))
    samples = {
        'ethernet': USB / '2_Demo/2_11_ethernet_test/2_11_ethernet_test/ethernet_test.fdc',
        'ddr': USB / '2_Demo/2_9_ddr3_test/2_9_ddr3_test/ddr3_test/ipcore/ddr3_test/pnr/ddr_test.fdc',
        'hdmi': USB / '2_Demo/2_10_hdmi_loop/2_10_hdmi_loop/hdmi_loop.fdc',
        'uart': USB / '2_Demo/2_8_uart_test/2_8_uart_test/uart_test.fdc',
    }
    aliases = {'rgmii_txd': 'phy0_txd', 'rgmii_rxd': 'phy0_rxd', 'rgmii_tx_ctl': 'phy0_txctrl',
               'rgmii_rx_ctl': 'phy0_rxctrl', 'rgmii_txc': 'phy0_txc', 'rgmii_rxc': 'phy0_rxc',
               'phy_rstn': 'rstn_out', 'free_clk': 'sys_clk', 'ref_clk_p': 'clk_p',
               'ref_clk_n': 'clk_n', 'rst_board': 'rst_in', 'clk': 'sys_clk',
               'uart_tx': 'uart_txd', 'uart_rx': 'uart_rxd'}
    comparisons = {}
    covered = set()
    for label, p in samples.items():
        rows, other = [], []
        for old, attr in attributes(p).items():
            base = old.split('[')[0]
            port = aliases.get(base, base) + old[len(base):]
            if port not in current:
                other.append(dict(port=old, pad=attr.get('PAP_IO_LOC')))
                continue
            checks = {k: dict(original=v, candidate=current[port].get(k)) for k, v in attr.items()
                      if k in ('PAP_IO_LOC', 'PAP_IO_STANDARD', 'PAP_IO_VCCIO', 'PAP_IO_DIRECTION')}
            passed = all(x['original'] == x['candidate'] for x in checks.values())
            rows.append(dict(source_port=old, port=port, status='MATCH' if passed else 'DIFFERENCE', checks=checks))
            covered.add(port)
        comparisons[label] = dict(path=str(p), sha256=sha(p), matched=len(rows),
                                  differences=[r for r in rows if r['status'] != 'MATCH'], rows=rows,
                                  unpaired_source_ports=other)
    ddr_original = samples['ddr'].parent.parent / 'ddr3_test.idf'
    ddr_current = next(Path(r['path']) for r in manifest['inputs'] if r['path'].endswith('ddr3_bist.idf'))
    def params(p):
        return {x.findtext('name'): x.findtext('value') for x in ET.parse(p).iter('param')}
    a, b = params(ddr_original), params(ddr_current)
    selected = [k for k in a if re.search('MEM|DFI|CLK|DQ_WIDTH|DATA_WIDTH|RATE|RANK', k)]
    dd = dict(original=dict(path=str(ddr_original), sha256=sha(ddr_original)),
              candidate=dict(path=str(ddr_current), sha256=sha(ddr_current)),
              parameters={k: dict(original=a[k], candidate=b.get(k)) for k in selected})
    pins = result['pin_bindings']
    assert len(pins) == 153 and len({v['pad'] for v in pins.values()}) == 153
    for p, row in pins.items():
        assert current[p]['PAP_IO_LOC'] == row['pad'] and row['constrained'] == 'YES'
    # Locate the unchanged pad report from this candidate, not another implementation.
    placed = OUT.parent / 'rc2_hdmi_centered_r1/prj_tasks/pnr_1/place_route/d750_b044_lcd_touch_integration_prr_place.prt'
    bank_rows = {}
    for line in placed.read_text().splitlines():
        fields = line.split('|')
        if len(fields) != 7 or fields[4] not in pins:
            continue
        pad, location, bank, _, port, direction, constrained = fields
        bank_rows.setdefault(bank, []).append(dict(port=port, pad=pad,
            standard=current[port].get('PAP_IO_STANDARD'), vccio=current[port].get('PAP_IO_VCCIO')))
    write('PIN_COMPARISON.json', dict(candidate_inputs=inputs, comparisons=comparisons,
          all153_actual_binding_match=True, source_compared_ports=len(covered),
          not_in_selected_original_examples=sorted(set(pins) - covered), ddr_parameters=dd,
          banks=bank_rows))
    for name, row in comparisons.items():
        print(name, 'compared', row['matched'], 'differences', len(row['differences']), 'unpaired', row['unpaired_source_ports'])
    print('DDR differences', {k: v for k, v in dd['parameters'].items() if v['original'] != v['candidate']})
    print('Banks', {k: dict(count=len(v), vccio=sorted({str(x['vccio']) for x in v})) for k, v in bank_rows.items()})


def tool_docs():
    import fitz
    sources = []
    for name in ['UG990002_Pango_Design_Suite_User_Guide.pdf', 'UG990004_Tcl_Command_User_Guide.pdf']:
        p = Path('A:/pango/PDS_2025.2-ads/doc') / name
        doc = fitz.open(str(p))
        rows = []
        for n, page in enumerate(doc):
            t = page.get_text()
            if re.search(r'SCBV|\bDRC\b|design rule|check_design|check_drc|cfg_scan_chain', t, re.I):
                rows.append(dict(page=n+1, text=t))
        sources.append(dict(path=str(p), sha256=sha(p), matching_pages=rows))
        print(name, 'matching_pages', [r['page'] for r in rows])
    write('PDS_DOCUMENTATION.json', sources)


def finalize():
    """Collect saved evidence and verify identities; no EDA or hardware access."""
    evidence = REPO / 'evidence/C10_BOARD_USB_20261101'
    evidence.mkdir(exist_ok=True)
    def read(p):
        return json.loads(Path(p).read_text(encoding='utf-8'))
    def save(name, value):
        (evidence / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    def record(p):
        p = Path(p)
        return dict(path=str(p), bytes=p.stat().st_size, sha256=sha(p))

    candidate = REPO / 'evidence/C10_RC2_HDMI_CENTERED_20261031'
    result, manifest = read(candidate / 'RESULT.json'), read(candidate / 'MANIFEST.json')
    verified = []
    for group in ['inputs', 'rom_inputs', 'headers', 'firmware']:
        for row in manifest[group]:
            assert sha(Path(row['path'])) == row['sha256'], row['path']
            verified.append(dict(row, group=group))
    for row in result['artifacts']:
        assert sha(Path(row['path'])) == row['sha256'], row['path']
    optimized = next(r for r in result['artifacts'] if r['path'].endswith('_pnr.adf'))
    assert optimized['sha256'] == '1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811'
    protected = []
    for name in ['C10_UNIFIED_RC_20261031', 'C10_VIDEO_RC2_20261031']:
        origin = REPO / 'evidence' / name
        origin_manifest = read(origin / 'MANIFEST.json')
        for group in ['inputs','rom_inputs','headers','firmware']:
            for row in origin_manifest.get(group, []):
                assert sha(Path(row['path'])) == row['sha256'], row['path']
        delivery = read(origin / 'DELIVERY.json')
        if name == 'C10_VIDEO_RC2_20261031':
            adfs = delivery['physical_adf']
        else:
            adfs = [dict(path=p,sha256=d) for p,d in delivery['inputs_and_outputs_sha256'].items() if p.endswith('.adf')]
        for row in adfs:
            assert sha(Path(row['path'])) == row['sha256'], row['path']
        protected.append(dict(evidence=name, manifest=record(origin/'MANIFEST.json'), adfs_verified=len(adfs)))
    health = read(REPO / 'evidence/C10_RC2_BOARD_READINESS_20261031/OFFLINE_READINESS.json')
    for row in list(health['v1']['artifacts'].values()) + [dict(path=health['cpu175']['bitstream'],sha256=health['cpu175']['sha256'])]:
        assert sha(Path(row['path'])) == row['sha256'], row['path']

    sources = []
    for row in read(OUT / 'SOURCES.json'):
        assert sha(Path(row['path'])) == row['sha256'], row['path']
        sources.append({k:v for k,v in row.items() if k != 'key_strings'})
    pins = read(OUT / 'PIN_COMPARISON.json')
    for row in pins['comparisons'].values():
        sources.append(record(row['path']))
    sources += [record(r['path']) for r in read(OUT / 'PDS_DOCUMENTATION.json')]
    linux = OUT.parent / 'board_io_research/linux_realtek_user.txt'
    sources.append(record(linux))
    # Read the frozen Git object, never the C10-modified worktree as V1.
    revision = subprocess.check_output(['git', 'rev-parse', 'feat/d750-soc125-host-yunet-v1'], cwd=REPO).decode().strip()
    fdc = 'designs/v0.6.0-d750-175-camera-touch-integration/project/main125_npu_strict.fdc'
    blob = subprocess.check_output(['git', 'show', revision + ':' + fdc], cwd=REPO)
    frozen = {}
    for port, key, value in re.findall(r'^define_attribute \{p:([^}]+)\} \{([^}]+)\} \{([^}]+)\}', blob.decode('utf-8-sig'), re.M):
        frozen.setdefault(port, {})[key] = value
    for port in ['clk_p', 'clk_n']:
        assert frozen[port]['PAP_IO_STANDARD'] == 'HSTL15D_I'
        assert frozen[port]['PAP_IO_LOC'] == result['pin_bindings'][port]['pad']
    git_source = dict(revision=revision, path=fdc, sha256=hashlib.sha256(blob).hexdigest(),
        conclusion='N3/N2 HSTL15D_I already present in frozen accepted V1; USB original uses SSTL15D_I. Historical board evidence retained; no IO-standard change made.')
    save('SOURCE_INDEX.json', dict(usb_read_only=True, sources=sources, frozen_v1_fdc=git_source,
        raw_analysis={n:record(OUT / n) for n in ['SOURCES.json','PIN_COMPARISON.json','PDS_DOCUMENTATION.json','REMOTE.json','pcb_strings.json','sch_strings.json']},
        candidate_manifest=record(candidate / 'MANIFEST.json'), verified_candidate_inputs=len(verified),
        optimized_adf=optimized, candidate_artifacts=result['artifacts']))

    old = read(REPO / 'evidence/C10_VIDEO_RC2_20261031/BOARD_IO_CONTRACTS.json')
    timing = read(candidate / 'TIMING.json')['summaries']
    hdmi = read(candidate / 'HDMI_ENDPOINT_COVERAGE.json')['checks']
    contracts = old['contracts']
    for row in contracts:
        for port, pad in row['pins'].items():
            assert result['pin_bindings'][port]['pad'] == pad
        row['objects'] = dict(evidence=str(candidate / 'TIMING.json'), checks={})
        if row['id'] == 'DDR_PHY_INTERNAL':
            row.update(peripheral='Manual V1.2: 2x XCCC256M16EP-EINAY, x16, 1GiB/32bit; MT41K256M16 variants/W634GU6NB listed as compatible. Actual board top marks not observed.',
                pcb='BASE customer schematic does not include CORE DDR circuitry; no full CORE topology/flight/stackup extracted.',
                reason='USB and RC2 vendor IP geometry/rate match; retain vendor PHY constraints. N3/N2 standard difference matches accepted frozen V1; actual DDR/BOM still a physical-board check.')
            matches = lambda r: 'ddrphy' in (r['Launch Clock']+r['Capture Clock']) or 'phy_dq' in (r['Launch Clock']+r['Capture Clock'])
        elif row['id'] == 'RGMII_RX':
            row['pcb'] = 'No trusted full CORE-connector-BASE routed length/skew extraction; old +/-0.25ns remains an assumption.'
            row['peripheral'] = 'V1.2 manual says RTL8211F-CG; PCB tail has RTL8211E-VB strings. Actual device requires top mark/PHY ID, not library text.'
            matches = lambda r: r['Launch Clock']=='phy0_rx_launch' and r['Capture Clock']=='phy0_rx_io'
        elif row['id'] == 'RGMII_TX':
            row.update(status='PENDING_PHY_ID_AND_FULL_BOARD_SKEW_EXCLUDED_FIRST_SMOKE',
                clock_edge='Design capability125MHz DDR; THIS mapped candidate has all6 TX outputs constant0, no active TX capture test.',
                pcb='No decoded native PCB net/segment lengths or stackup; no mm/ps estimate asserted.',
                reason='USB original TXC100-step IODELAY and internally-clean reports supply no TX output-delay contract. Do not add nominal PHY2ns twice. Exclude Ethernet and disconnect cable for first smoke.')
            matches = lambda r: False
        elif row['id'] == 'HDMI_PARALLEL':
            row.update(status='PASS27X4_REPAIRED_PHASE_ASSUMED_PCB_NOT_EXTERNAL_SIGNOFF',
                clock_edge='74.25MHz SDR rising MS7210 sample; actual pixclk_out=~pix_clk, OSD positive-edge launch, real half-cycle6.734ns.',
                internal_adjustment='Mapped inverter and generated -invert match actual hardware; no false_path/multicycle for HDMI.',
                pcb='Manual confirms T24/MS7210 pin contract; full flight/skew unavailable. Existing +/-0.5ns allowance remains unverified.',
                reason='Corrected candidate owns all27 endpoints in Slow/Fast Setup/Hold, no exceptions, zero TNS. Historical same-phase reports never reused.')
            row['objects'] = dict(evidence=str(candidate / 'HDMI_ENDPOINT_COVERAGE.json'),
                checks={k:{a:b for a,b in v.items() if a!='paths'} for k,v in hdmi.items()})
            continue
        elif row['id'] == 'SD_READ':
            matches = lambda r: r['Launch Clock']=='sd_hs_clk_50' and r['Capture Clock']=='soc_clk_125'
        else:
            matches = lambda r: r['Launch Clock']=='soc_clk_125' and r['Capture Clock']=='sd_hs_clk_50'
        row['objects']['checks'] = {k:[r for r in v if matches(r)] for k,v in timing.items() if k in ['slow/setup','slow/hold','fast/setup','fast/hold']}
    adjustable = [dict(r, bank=bank) for bank in ['BANKL6','BANKL7'] for r in pins['banks'][bank]]
    assert len(adjustable) == 17 and all(r['vccio']=='3.3' for r in adjustable)
    uart = {p:r['pad'] for p,r in result['pin_bindings'].items() if p in ['uart_rxd','uart_txd']}
    contracts.append(dict(id='UART',status='PASS_COMPONENT_SERIAL_PROTOCOL_NOT_BOARD',pins=uart,
        peripheral='Manual CP2102/CP210x; remote CP210x COM7 Present/OK, physical wiring still to confirm',
        clock_edge='921600 8N1 asynchronous RX through real synchronizer, actual CPU125MHz divider',
        source='Manual V1.2 and matching USB UART pins; UART_BOOT_SMOKE_R3.json',
        internal_adjustment='Two-stage RX synchronizer; BREAK plus CRC-checked loader handshake',
        pcb='Asynchronous serial; no invented synchronous0ns input/output delay',
        pds='Keep original RX synchronization/clock constraints; actual COM7 traffic requires maintenance permission',
        objects='Candidate source identities verified; originalBoot-to-UART-to-uncachedDDR component PASS, not board'))
    save('BOARD_IO_CONTRACTS.json', dict(status='USB_DESIGN_AUDIT_COMPLETE_FIRST_SMOKE_PHYSICAL_ID_VADJ_AND_LEGALITY_PENDING',
        candidate=str(candidate), identity=dict(design_manual='MES2L676-200HP V1.2 / PG2L200H-6IFBB676',
            pcb='BASE-V1.2 full-board outline/components visible in placement drawing; native binary not decoded as complete electrical netlist',
            schematic='Customer subset: 07_JTAG_IO,08_FX0,09_FX1; no complete PHY/HDMI BOM or CORE DDR schematic',
            physical_board='NOT_OBSERVED; do not equate document revision with XiaoJun actual board'),
        source_index='SOURCE_INDEX.json', original_reference_matrix=str(REPO / 'evidence/C10_VIDEO_RC2_20261031/BOARD_IO_CONTRACTS.json'),
        compared_unique_ports=pins['source_compared_ports'], all153_candidate_bindings_verified=True,
        not_covered_by_selected_usb_examples=pins['not_in_selected_original_examples'],
        banks=pins['banks'], adjustable_bank_pins=adjustable,
        voltage_gate='L6/L7 actual VADJ must match RC2 LVCMOS33/3.3V. USB camera note specifies2.5V for FMC camera, so do not assume compatibility. Owner must confirm J20/J24 and attached accessories before configuration; no jumper change authorized here.',
        scbv='Official UG990002 PDF162: Logos2 L4 and L5 both used -> SCBV setting ineffective. Both used at3.3V here; do not copy arbitrary old-example SCBV value.',
        contracts=contracts, full_external_signoff=False))

    failures = []
    for label, cause in [
        ('uart_boot_smoke_r1','Fixture modeled only smoke local0x10000000 window and rejected legitimate originalBoot DDR0x04000000 window; testbench scope error.'),
        ('uart_boot_smoke_r2','BREAK followed by only3-bit idle; receiver still terminating trailing framing-error frame, PING not recognized, Boot F(0x46) received. Production tool uses5ms settle. Legal20-bit idle in r3 fixes stimulus, no DUT change.')]:
        folder = OUT.parent / label
        failures.append(dict(label=label,cause=cause,run=read(folder/'run.json'),
            files=[record(folder/n) for n in ['run.log','tb_uart_boot_smoke.sv','raw_uart.bin']]))
    smoke = read(evidence / 'UART_BOOT_SMOKE_R3.json')
    assert smoke['status']=='PASS_COMPONENT_RTL_DDR_MODEL_NOT_BOARD'
    for p,digest in smoke['files'].items():
        assert sha(Path(p))==digest, p
    remote = read(OUT / 'REMOTE.json')
    packet = OUT.parent / 'first_board_packet_20261101'
    packet.mkdir(exist_ok=True)
    packet_sources = {
        'smoke.bin': Path(smoke['diagnostic']['path']),
        'uart_download.py': Path(smoke['production_uart_helper']['path']),
        'package_firmware.py': REPO / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools/package_firmware.py',
        'expected_uart.txt': OUT.parent / 'uart_boot_smoke_r3/application_uart.bin',
    }
    for name, source in packet_sources.items():
        target = packet / name
        if target.exists():
            assert sha(target) == sha(source), 'preserve different packet: ' + name
        else:
            shutil.copy2(str(source), str(target))
    tcl_end = '\n} err]\ncatch {cfg_disconnect}\nif {$rc != 0} {puts stderr $err; exit 1}\nexit 0\n'
    tcl_files = {
        'scan.tcl': '# Requires user AND occupant maintenance permission; not executed by this audit.\nset rc [catch {\ncfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain' + tcl_end,
        'program_frozen_v1.tcl': '# Authorized volatile V1 health check ONLY, after separate single-PG2L200H scan and SHA verification.\nset rc [catch {\ncfg_connect -ip 127.0.0.1 -port 65420\ncfg_scan_chain\ncfg_assign_file -file {C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1/d750_b044_lcd_touch_integration.sbit} -device_index 0\ncfg_reset_fpga -device_index 0\ncfg_program -device_index 0\ncfg_scan_chain' + tcl_end,
    }
    for name, text in tcl_files.items():
        target = packet / name
        if target.exists():
            assert target.read_text(encoding='ascii') == text, 'preserve different Tcl packet: ' + name
        else:
            target.write_text(text, encoding='ascii')
    packet_files = [record(packet / name) for name in list(packet_sources) + list(tcl_files)]
    (packet / 'MANIFEST.json').write_text(json.dumps(dict(status='OFFLINE_PREPARED_NO_BITSTREAM_NO_BOARD_ACCESS',
        files=packet_files, candidate_adf=optimized, boot=smoke['original_boot'],
        remote_target_directory='C:/Users/xj_desktop/rc2_first_smoke_20261101',
        scope='Only CPU SRAM/UART/two4KiB uncachedDDR patterns; no automatic programming/reset/serial open'),indent=2)+'\n',encoding='utf-8')
    save('RESULT.json', dict(status='KEEP_HDMI_RC2_PREPARED_NOT_BITSTREAM_OR_BOARD_RELEASE',
        baseline_commit='c665d5a70a6886e167eb3f653a237d68f5cad139', resources=result['resources'],
        route_success_counts=result['route_success_counts'], route_final_unrouted_overused=result['route_final_unrouted_overused'],
        optimized_adf=optimized, source_manifest_verified=True,
        hdmi_checks={k:{a:b for a,b in v.items() if a!='paths'} for k,v in hdmi.items()},
        uart_boot_smoke=smoke['terminal'], previous_failures=failures,
        remote_readonly=remote, first_test_packet=record(packet/'MANIFEST.json'),
        device_identity=dict(document_phy='RTL8211F-CG',pcb_string='RTL8211E-VB at offsets4606300,4611739; library/instance relationship not decoded',
            phy_ids={'RTL8211E':'0x001cc915','RTL8211F':'0x001cc916'},
            distinction='Different Linux delay register protocols; never substitute based on a part-library string. Live ID/strap/delay readback NOT_RUN.'),
        pcb_lengths=dict(status='NOT_EXTRACTED_NATIVE_BINARY_NO_VERIFIED_PARSER',txc_mm=None,txd_skew_mm=None,delay_ps=None,
            reason='No trustworthy net/segment decoding, CORE interconnect and dielectric stackup; no guessed lengths or ps.'),
        drc=dict(status='PENDING_NO_VERIFIED_INDEPENDENT_DRC_ENTRY',
            observed='Map constraint122 checks clean; route0unrouted/overused; DeviceMap2011 clock-buffer and2018/2009 packing/redundant-attribute diagnostics retained. No independentDRC PASS.',
            evidence=str(OUT/'PDS_DOCUMENTATION.json'),new_pds_invocations=0),
        remaining_first_smoke=['Actual CORE/BASE revision, DDR/PHY top marks, J20/J24 and attached-accessory voltage confirmation',
            'User AND occupant maintenance permission; active remote i10c_p81_system_refresh/PDS synthesis means no exclusive lease',
            'After permission: real supply/JTAG identity/UART health check with frozen rollback; before NEW RC2 configuration: final legality disposition and independently generated hashed volatile bitstream'],
        ethernet='EXCLUDED; mapped6TXconstant0, keep cable disconnected; not RGMII PASS',
        bitstream='NOT_GENERATED', board='NOT_TOUCHED', new_pnr=False, cache_cleanup=dict(files=0,bytes=0),
        protected=dict(rc1_rc2=protected, hdmi_centered='All locked inputs/artifacts SHA verified',
            v1_cpu175='Accepted local artifacts SHA verified; frozen V1 FDC read from Git object', gui63304='Not touched'),
        active_run=None))
    print('USB_BOARD_CLOSEOUT_PASS_READ_ONLY_153_PINS_UART_BOOT_NO_BOARD')


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    OUT.mkdir(parents=True, exist_ok=True)
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['inspect', 'render', 'layout', 'remote', 'compare', 'tool_docs', 'finalize'])
    parser.add_argument('pages', type=int, nargs='*')
    args = parser.parse_args()
    if args.action == 'inspect':
        inspect()
    elif args.action == 'render':
        render(args.pages)
    elif args.action == 'remote':
        remote()
    elif args.action == 'compare':
        compare()
    elif args.action == 'layout':
        layout()
    elif args.action == 'finalize':
        finalize()
    else:
        tool_docs()
