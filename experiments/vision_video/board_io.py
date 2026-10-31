"""Read-only RC2 board contract research; downloads never alter physical inputs."""
import argparse
from datetime import datetime
from html.parser import HTMLParser
from pathlib import Path
import json
import re
import subprocess
import sys
import urllib.parse
import urllib.request

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as c

OUT = c.OUT.parent / 'vision_video_r1/board_io_research'
EVIDENCE = c.REPO / 'evidence/C10_VIDEO_RC2_20261031'
SOURCES = {
    'rtl8211f_armboard.pdf': 'https://www.armboard.cn/download/RTL8211F-CG-Realtek.pdf',
    'linux_realtek_user.html': 'https://linux.googlesource.com/linux/kernel/git/torvalds/linux/+/6c790212c588fddeb0d852f2790840753bb604b1/drivers/net/phy/realtek/realtek_main.c',
    'pango_2532.html': 'https://pangomicro.com/open/2532.html',
    'logicmatrix_1450.html': 'https://szlogicmatrix.com/forum-post/1450.html',
    'ms7210_ultrasemi.html': 'https://doc.ultrasemi.com/zh/ic/macrosilicon/ms7210.html',
    'sd_specifications.html': 'https://www.sdcard.org/downloads/pls/',
}


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links, self.text = [], []
        self.hidden = 0

    def handle_starttag(self, tag, attrs):
        if tag in ['script', 'style']:
            self.hidden += 1
        for key, value in attrs:
            if key in ['href', 'src'] and value:
                self.links.append(value)

    def handle_endtag(self, tag):
        if tag in ['script', 'style']:
            self.hidden = max(0, self.hidden - 1)

    def handle_data(self, data):
        if not self.hidden and data.strip():
            self.text.append(data.strip())


def fetch(name, url):
    if Path(name).name != name:
        raise ValueError('download name must be a leaf')
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = OUT / 'SOURCES.json'
    rows = c.read(manifest) if manifest.exists() else {}
    dest = OUT / name
    if dest.exists():
        if name in rows and (rows[name].get('sha256') != c.sha(dest) or rows[name]['url'] != url):
            raise RuntimeError('existing source cannot be silently replaced')
        if name in rows:
            c.write(OUT / (name + '.source.json'), rows[name])
            print('REUSE_VERIFIED', name, rows[name]['sha256'])
            return
    row = {'url': url, 'retrieved': datetime.now().astimezone().isoformat(), 'timeout_seconds': 25}
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 board timing source audit'})
        try:
            with urllib.request.urlopen(req, timeout=25) as response:
                data = response.read(32 * 1024 * 1024 + 1)
                row.update(final_url=response.url, http_status=response.status,
                           content_type=response.headers.get('Content-Type', ''))
        except urllib.error.URLError as exc:
            # Reuse WSL's working CA store; do not disable TLS checking.
            row['python_transport_error'] = str(exc)
            partial = dest.with_suffix(dest.suffix + '.download')
            linux_output = '/mnt/' + partial.drive[0].lower() + partial.as_posix()[2:]
            command = ['wsl', '-d', 'Ubuntu-A', '--', 'curl', '--location', '--fail-with-body', '--connect-timeout', '10',
                       '--max-time', '25', '--max-filesize', '33554432', '--silent', '--show-error',
                       '--output', linux_output, '--write-out', '%{json}', url]
            result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
            row['curl_exit'] = result.returncode
            row['curl_stderr'] = result.stderr.decode(errors='replace')
            meta = json.loads(result.stdout.decode())
            row.update(final_url=meta['url_effective'], http_status=meta['http_code'],
                       content_type=meta.get('content_type'), tls_verification_disabled=False)
            if result.returncode:
                raise RuntimeError('WSL verified-TLS curl failed: ' + row['curl_stderr'])
            data = partial.read_bytes()
        if len(data) > 32 * 1024 * 1024:
            raise RuntimeError('source exceeds bounded download size')
        if name.endswith('.pdf') and not data.startswith(b'%PDF-'):
            raise ValueError('server did not return a PDF')
        if dest.exists() and dest.read_bytes() != data:
            raise RuntimeError('recovered retrieval differs from preserved original')
        if not dest.exists():
            dest.write_bytes(data)
        row.update(status='RETRIEVED_NOT_YET_TIMING_AUTHORITY', path=str(dest), bytes=len(data), sha256=c.sha(dest))
        if name.endswith('.html'):
            page = Page()
            page.feed(data.decode('utf-8', errors='replace'))
            text = dest.with_suffix('.txt')
            text.write_text('\n'.join(page.text), encoding='utf-8')
            row['links'] = sorted({urllib.parse.urljoin(row['final_url'], link) for link in page.links})
            row['text_sha256'] = c.sha(text)
    except Exception as exc:
        row.update(status='RETRIEVAL_FAILED', error=type(exc).__name__ + ': ' + str(exc))
    rows = c.read(manifest) if manifest.exists() else {}
    if name in rows:
        row['previous_attempt'] = rows[name]
    rows[name] = row
    c.write(OUT / (name + '.source.json'), row)
    c.write(manifest, rows)
    print(name, row['status'], ascii(row.get('sha256', row.get('error'))))


def extract(name):
    from pypdf import PdfReader
    from pypdf.errors import DependencyError
    source = OUT / name
    try:
        reader = PdfReader(source)
        rows = [{'pdf_page': n + 1, 'text': page.extract_text()} for n, page in enumerate(reader.pages)]
    except DependencyError:
        import fitz
        doc = fitz.open(source)
        if doc.needs_pass:
            raise RuntimeError('document requires credentials; no access bypass')
        rows = [{'pdf_page': n + 1, 'text': page.get_text()} for n, page in enumerate(doc)]
    c.write(source.with_suffix('.pages.json'), {'source_sha256': c.sha(source), 'pages': rows})
    source.with_suffix('.txt').write_text('\n'.join('\n=== PDF PAGE %d ===\n%s' % (p['pdf_page'], p['text']) for p in rows), encoding='utf-8')
    print('PDF_TEXT_EXTRACTED_REQUIRES_RELEVANT_PAGE_REVIEW', len(rows))


def render(name, pages):
    import fitz
    source = OUT / name
    doc = fitz.open(source)
    for number in pages:
        page = doc[number - 1]
        target = OUT / (source.stem + '_page%d.png' % number)
        page.get_pixmap(matrix=fitz.Matrix(1.5, 1.5)).save(str(target))
        print('RENDERED', target)


def contracts():
    """Derive pin/object evidence from RC2; never change its timing inputs."""
    rc2 = OUT.parent / 'rc2'
    fdc = rc2 / 'constraints/board_with_tx_pins.fdc'
    text = fdc.read_text(encoding='utf-8-sig')
    physical = c.read(EVIDENCE / 'RESULT.json')
    pins = {p: row['pad'] for p, row in physical['pin_bindings'].items()}
    declared = dict(re.findall(r'define_attribute \{p:([^}]+)\} \{PAP_IO_LOC\} \{([^}]+)\}', text))
    if (len(pins) != 153 or len(set(pins.values())) != len(pins)
            or any(pins.get(p) != loc for p, loc in declared.items())):
        raise RuntimeError('actual board pin census changed')
    timing = c.read(EVIDENCE / 'TIMING.json')
    sources = c.read(OUT / 'SOURCES.json')
    reviewed = {}
    for name, pages, use in [
        ('rtl8211f_public.pdf', [64, 65, 66, 67], 'Rev1.4 Table60: delayed RGMII output setup/hold >=1.2ns, input >=1.0ns; 2ns is typical.'),
        ('ms7210_datasheet.pdf', [13, 14], 'HJ-BMJL-PD-002 B/0 Table11.1 and SDR waveform: rising sampling, setup0.879ns/hold0.22ns; simulation-only characterization footnote.'),
        ('sd_v910_official.pdf', [300, 301, 307, 308], 'Official v9.10: Figure6-13 retains tOD<=14ns/tOH>=2.5ns despite omitted table prose; card input setup/hold numbers are not given by this figure.'),
        ('pango_hmic_s.pdf', [66, 67], 'UG042003 V1.15: use generated ADS PHY clocks, fixed locations, SSTL15/VREF/termination and priority RCF. Not board/BOM proof.')]:
        path = OUT / name
        row = sources.get(name, {})
        if row.get('sha256') and row['sha256'] != c.sha(path):
            raise RuntimeError('reviewed source differs from retrieval manifest: ' + name)
        reviewed[name] = {'path': str(path), 'sha256': c.sha(path), 'pdf_pages_visually_reviewed': pages,
                          'source': row.get('url', row.get('local_source', 'local installed vendor IP guide')), 'use': use}

    def select(prefixes):
        return {p: loc for p, loc in pins.items() if any(p.startswith(v) for v in prefixes)}

    def reports(launch, capture):
        return {corner: [r for r in rows if r.get('Launch Clock') == launch and r.get('Capture Clock') == capture]
                for corner, rows in timing['summaries'].items()
                if any(r.get('Launch Clock') == launch and r.get('Capture Clock') == capture for r in rows)}

    rows = [
        {'id': 'DDR_PHY_INTERNAL', 'status': 'PASS_REPORTED_INTERNAL_CHECKS_ONLY',
         'pins': select(['mem_', 'clk_p', 'clk_n']), 'peripheral': 'HMIC_S V1.15, PG2L200H-6 FBB676; IDF selects MT41K256M16XX, not confirmed physical suffix',
         'clock_edge': '125MHz DFI (8000ps); generated DDR PHY/byte-lane clocks, source-synchronous DQ/DQS',
         'source': 'pango_hmic_s.pdf pp66-67 and RC2 IP/IDF/generated constraints',
         'internal_adjustment': 'Vendor PLL/DLL/PHY phase and training; retain original PHY location/RCF/constraints',
         'pcb': 'No matching 676 revision schematic/length report found; external DQ/DQS/CK flight and skew unknown',
         'pds': 'Retain generated ddrphy_sysclk/phy_dq_sysclk/rst_clk and vendor PHY exceptions; internal reports do not sign external DDR timing',
         'objects': 'Existing Slow/Fast DDR clock rows and physical endpoint reports; external input/output-delay absence needs vendor PHY interpretation',
         'external_status': 'PENDING_ACTUAL_PART_AND_BOARD_TOPOLOGY'},
        {'id': 'RGMII_RX', 'status': 'PENDING_BOARD_AND_PHY_ID',
         'pins': select(['phy0_rxc', 'phy0_rxd', 'phy0_rxctrl']), 'peripheral': 'RTL8211F assumed by RTL; physical suffix/ID2/strap not read on board',
         'clock_edge': 'Gigabit DDR, both edges; conservative period7.2ns, direct RXC IO capture',
         'source': 'rtl8211f_public.pdf Table60/PDF67; Linux realtek_main.c exact supplied commit',
         'internal_adjustment': 'RC2 MDIO writes page0xd08 reg0x15 bit3=1, reg0x11 bit8=1 and reads back after BMCR reset. 2ns is not an extra FPGA delay.',
         'pcb': 'FDC assumes +/-0.25ns skew plus0.10ns uncertainty; no measured/PCB bound found',
         'pds': 'Both-edge input min-2.65/max-0.95ns; same-edge setup/next-opposite hold association is explicit and input-only',
         'objects': reports('phy0_rx_launch', 'phy0_rx_io'),
         'reason': 'Table60 supports external bounds conditional on correct RX-ID; physical device/configuration and PCB skew remain unproven'},
        {'id': 'RGMII_TX', 'status': 'BLOCKED_MISSING_OUTPUT_CONTRACT',
         'pins': select(['phy0_txc', 'phy0_txd', 'phy0_txctrl']), 'peripheral': 'RTL8211F conditional on exact physical model/ID',
         'clock_edge': '125MHz DDR TX clock/data, both edges',
         'source': 'rtl8211f_public.pdf Table60 input setup/hold>=1.0ns; RTL and Linux confirm TX-ID register bit',
         'internal_adjustment': 'TX-ID is explicitly enabled; must derive external clock/data relation from actual TXC output and PHY input contract, never blindly add2ns twice',
         'pcb': 'Actual TXC-to-TXD/TXCTRL skew unknown',
         'pds': 'Requires matched forwarded TXC clock and both-edge output delay; no TX set_output_delay exists in current RC2 FDC',
         'objects': 'Pin binding present; no external TX timing endpoints signed',
         'reason': 'An internal TX clock report cannot substitute for missing external PHY capture contract'},
        {'id': 'HDMI_PARALLEL', 'status': 'BLOCKED_FORWARDED_CLOCK_PHASE_MISMATCH',
         'pins': select(['pixclk_out', 'r_out', 'g_out', 'b_out', 'de_out', 'hs_out', 'vs_out']),
         'peripheral': 'MS7210, public B/0 data sheet; exact board revision still unknown',
         'clock_edge': '74.25MHz SDR; public waveform samples rising PCLK; RC2 OSD launches rising pix_clk',
         'source': 'ms7210_datasheet.pdf PDF13-14, actual RC2 RTL and mapped GTP_OUTBUF',
         'internal_adjustment': 'MS7210 register table programs0x000b=0x11/0x050a=0x82; no authoritative public register bit definition found to prove sampling-edge override',
         'pcb': 'FDC +/-0.5ns allowance unproven',
         'pds': 'Current hdmi_pix_pad has -invert, output max1.379/min-0.720ns. Source assign and mapped buffer are non-inverting. Isolated actual-clock diagnostic completed but omitted all27 HDMI endpoints; not a timing PASS.',
         'objects': reports('pix_clk', 'hdmi_pix_pad'),
         'reason': 'Existing positive HDMI margins use an unimplemented half-cycle phase. Preserve reports; cannot sign them as physical interface timing.'},
        {'id': 'SD_READ', 'status': 'PENDING_CARD_AND_PCB',
         'pins': select(['sdclk', 'sdcmd', 'sddat']), 'peripheral': '4-bit SD, actual card model/CID unknown',
         'clock_edge': 'Actual CPU125/4=31.25MHz after CMD6 HS negotiation; initialization clock is slower',
         'source': 'sd_v910_official.pdf Figure6-13/PDF308: output14ns max/2.5ns min; CMD6 and two tOD points proven by independent controller test',
         'internal_adjustment': 'SD_INPUT_PIPE1 real IO sampling then pipeline; not a fabricated half-cycle capture',
         'pcb': 'FDC roundtrip max2ns/min0ns not derived from PCB',
         'pds': 'sd_hs_clk_50 legacy name, actual divide_by4; input min2.5/max16ns',
         'objects': reports('sd_hs_clk_50', 'soc_clk_125'),
         'reason': 'Protocol source now supports tOD/tOH; PCB roundtrip and actual HS capability/card identity still need closure'},
        {'id': 'SD_CMD_WRITE', 'status': 'PENDING_CARD_INPUT_NUMBERS_AND_PCB',
         'pins': select(['sdclk', 'sdcmd']), 'peripheral': 'SD CMD during host drive; DAT write path is not the model-loader read workload',
         'clock_edge': '31.25MHz SDR, both host launch and card sampling must be checked from implemented edge',
         'source': 'Official v9.10 Figure6-12 names tISU/tIH but numerical card input table omitted',
         'internal_adjustment': 'Preserve actual controller drive/sample states', 'pcb': 'Clock-to-CMD relative flight unknown',
         'pds': 'Existing output max7/min-3ns remains an assumption until card input numbers and PCB skew are sourced',
         'objects': reports('soc_clk_125', 'sd_hs_clk_50'),
         'reason': 'Do not replace the missing contract with zero delay or assume data-output timing proves command-input timing'}]
    used = set(p for row in rows for p in row['pins'])
    selected_constraints = [{'line': n, 'text': line} for n, line in enumerate(text.splitlines(), 1)
                            if line.startswith(('create_clock', 'create_generated_clock', 'set_input_delay', 'set_output_delay'))]
    result = {'status': 'READ_ONLY_AUDIT_EXTERNAL_SIGNOFF_NOT_PASS', 'updated': datetime.now().astimezone().isoformat(),
              'board_identity': {'configured_device': 'PG2L200H-6FBB676', 'family_evidence': 'Historical board FDC and public MES2L676-200HP/200Pro+ product information agree at family/package level',
                                 'exact_core_base_hardware_revision': 'NOT_IDENTIFIED_FROM_AVAILABLE_DOCUMENTS',
                                 'excluded': ['MES2L200HP V1.0 484-package/RTL8211E manual', 'Pango2532 FFBG1156/64bitDDR board']},
              'input_sha256': {str(fdc): c.sha(fdc), str(EVIDENCE / 'TIMING.json'): c.sha(EVIDENCE / 'TIMING.json'),
                               str(EVIDENCE / 'RESULT.json'): c.sha(EVIDENCE / 'RESULT.json')},
              'research_source_manifest': {'path': str(OUT / 'SOURCES.json'), 'sha256': c.sha(OUT / 'SOURCES.json'),
                                           'scope': 'Original URLs, hashes, retrieval failures and excluded board documents; no cross-board pin or PCB reuse'},
              'reviewed_sources': reviewed, 'contracts': rows, 'actual_pin_count': len(pins),
              'all_actual_pins': pins, 'remaining_pins': {p: loc for p, loc in pins.items() if p not in used},
              'clock_and_io_constraint_lines': selected_constraints,
              'local_search_scope': ['A: verified PDS/FDC/IP/V1/CPU-work/history/PDF/archive listings', 'Rubber user Desktop/Downloads/ziguang and available D: board documents', 'Installed Pango HMIC_S IP guide and generated FDC/IDF/RCF'],
              'public_search_scope': ['User five specified URLs and supplied Linux commit', 'Meyesemi484/676 board product/manual searches; only484 schematic-class manual available', 'Manufacturer MS7210 page plus original B/0 PDF via LCSC', 'SD Association official v9.10 physical layer PDF'],
              'mutations': 'None to RC1/RC2 RTL/constraints/ADF. This matrix does not generate signoff constraints.'}
    phase = EVIDENCE / 'HDMI_PHASE_AUDIT.json'
    if phase.exists():
        result['actual_hdmi_phase_diagnosis'] = {'path': str(phase), 'sha256': c.sha(phase), 'status': c.read(phase)['status']}
    c.write(EVIDENCE / 'BOARD_IO_CONTRACTS.json', result)
    print('BOARD_IO_CONTRACTS_AUDITED', len(rows), 'groups', len(pins), 'pins; HDMI phase and TX contract block external signoff')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['fetch', 'extract', 'render', 'contracts'])
    p.add_argument('name', nargs='?')
    p.add_argument('--url')
    p.add_argument('--pages', type=int, nargs='+')
    a = p.parse_args()
    if a.action == 'contracts':
        contracts()
    elif a.action == 'fetch':
        fetch(a.name, a.url or SOURCES[a.name])
    elif a.action == 'extract':
        extract(a.name)
    else:
        render(a.name, a.pages)
