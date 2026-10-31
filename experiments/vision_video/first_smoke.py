"""Offline RC2 SRAM/UART/DDR smoke; no serial, JTAG or board API exists here."""
import importlib.util
import os
from pathlib import Path
import re
import shutil
import sys
import zlib

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import hdmi_centered as hdmi
c = hdmi.c
OUT = hdmi.OUT.parent / 'first_smoke_r1'
OLD = hdmi.rc2.RC1 / 'boot_prefix_r1'
BIN = Path('A:/modletech64_2020.4/win64')

MAIN = r'''
static uint32_t pattern(unsigned i,unsigned pass) {
 return (0x9e3779b9u*i)^0xa5c30000u^(0xffffffffu*pass);
}
int main(void) {
 volatile uint32_t *p=(volatile uint32_t *)0x90020000u;
 uint32_t crc=0;
 text("RC2_SMOKE_BEGIN\r\n");
 for(unsigned pass=0;pass<2;pass++) {
  for(unsigned i=0;i<1024;i++)p[i]=pattern(i,pass);
  __asm__ volatile("fence iorw,iorw":::"memory");
  crc=0xffffffffu;
  for(unsigned i=0;i<1024;i++) {
   uint32_t v=p[i];
   if(v!=pattern(i,pass))board_fail(0x1000u+pass);
   for(unsigned b=0;b<4;b++) {
    crc^=(v>>(8*b))&255u;
    for(unsigned bit=0;bit<8;bit++)crc=(crc>>1)^(0xedb88320u&-(crc&1u));
   }
  }
  crc=~crc;
 }
 text("RC2_SMOKE_PASS bytes=00001000 crc=");hex(crc);text("\r\n");
 for(;;) {}
}
'''

TAIL = r'''
 assign npu_wr_ready_i=0;assign npu_wr_rsp_valid_i=0;
 assign npu_rd_ready_i=0;assign npu_rd_rsp_valid_i=0;assign npu_rd_data_i=0;
 assign nw_req_o=0;assign nw_addr_o=0;assign nw_beats_o=0;assign nw_data_o=0;assign nw_strb_o=0;
 assign nr_req_o=0;assign nr_addr_o=0;assign nr_beats_o=0;
 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;
 integer cycles=0,fetches=0,fd,uart_bytes=0;
 reg first_fetch=0;reg[7:0]byte_value;reg[31:0]expected;
 reg[7:0]expected_uart[0:UART_LENGTH-1];
 initial begin
  $readmemh("expected_uart.memh",expected_uart);
  fd=$fopen("smoke_uart.bin","wb");if(!fd)$fatal(1,"UART capture open failed");
  for(integer i=0;i<8388608;i++)ram.mem[i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always @(posedge ui_clk)if(rst_n)begin
  cycles=cycles+1;
  if(cpu.c_i_arvalid&&cpu.c_i_arready)begin
   if(!first_fetch)begin
    if(cpu.c_i_araddr!==32'h2000)$fatal(1,"Wrong SRAM entry");first_fetch=1;
   end
   fetches=fetches+1;
  end
  if(cycles>=3000000)$fatal(1,"Smoke timeout PC=%h AW/AR/B=%0d/%0d/%0d",
   cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,ram.aw_count,ram.ar_count,ram.b_count);
 end
 initial begin
  wait(rst_n);
  forever begin
   @(negedge uart_tx);#540;if(uart_tx!==0)$fatal(1,"UART start bit");
   for(integer bit_index=0;bit_index<8;bit_index++)begin #1080;byte_value[bit_index]=uart_tx;end
   #1080;if(uart_tx!==1)$fatal(1,"UART stop bit");
   $fwrite(fd,"%c",byte_value);$fflush(fd);
   if(uart_bytes>=UART_LENGTH||byte_value!==expected_uart[uart_bytes])
    $fatal(1,"UART byte mismatch index=%0d actual=%02h expected=%02h",uart_bytes,byte_value,expected_uart[uart_bytes]);
   uart_bytes++;
   if(uart_bytes==UART_LENGTH)begin
    if(!first_fetch||fetches<10||ram.aw_count<2048||ram.ar_count<2048||ram.aw_count!=ram.b_count)
     $fatal(1,"Real CPU/DDR transaction coverage missing");
    for(integer i=0;i<1024;i++)begin
     expected=(32'h9e3779b9*i)^32'ha5c30000^32'hffffffff;
     for(integer b=0;b<4;b++)if(ram.mem['h20000+i*4+b]!==((expected>>(8*b))&255))
      $fatal(1,"Independent physical byte mismatch i=%0d b=%0d",i,b);
    end
    for(integer i=0;i<16;i++)if(ram.mem['h1fff0+i]!==8'ha5||ram.mem['h21000+i]!==8'ha5)
     $fatal(1,"DDR guard overwritten");
    fd=$fopen("qualification.done","w");$fwrite(fd,"RC2_SRAM_UART_DDR_SMOKE_PASS\n");$fclose(fd);
    $display("RC2_SRAM_UART_DDR_SMOKE_PASS cycles=%0d fetches=%0d AW/AR/B=%0d/%0d/%0d UART=%0d",
     cycles,fetches,ram.aw_count,ram.ar_count,ram.b_count,uart_bytes);$finish(0);
   end
  end
 end
endmodule
'''


def main():
    hdmi.configure()
    hdmi.rc2.no_other_heavy()
    manifest = hdmi.rc.check_locked()
    OUT.mkdir(exist_ok=True)
    if (OUT / 'qualification.done').exists():
        raise RuntimeError('do not repeat completed smoke')
    prior_run = OUT / 'run.log'
    if prior_run.exists() and 'Fatal: Smoke timeout' in prior_run.read_text(errors='replace'):
        uart = (OUT / 'smoke_uart.bin').read_bytes()
        if uart != b'RC2_SMOKE_BEGIN\r\nRC2_SMOKE_PASS bytes=00001000 crc=48715463\r\n':
            raise RuntimeError('unexpected CPU/DDR or UART failure, no automatic retry')
        archive = OUT / 'first_uart_terminal_match_failure'
        archive.mkdir(exist_ok=False)
        for name in ['run.log', 'run.json', 'compile.log', 'compile.json', 'tb_rc2_smoke.sv', 'smoke_uart.bin']:
            shutil.copy2(OUT / name, archive / name)
        c.write(archive / 'FAILURE.json', {'cause': 'Whole-string SV terminal matching did not recognize captured CR/LF despite complete correct external UART bytes',
            'files': {p.name: c.sha(p) for p in archive.iterdir() if p.is_file()},
            'fix': 'Exact independent byte-stream checker, including CR0d/LF0a, with unchanged firmware/DDR/guard/B-drain requirements'})
        for name in ['run.json', 'compile.json']:
            (OUT / name).rename(archive / ('original_' + name))
    if prior_run.exists() and 'Fatal: Boot private DDR address range' in prior_run.read_text(errors='replace'):
        old_fixture = (OLD / 'private_ddr_fixture.sv').as_posix()
        if old_fixture not in prior_run.read_text(errors='replace'):
            raise RuntimeError('unexpected real DDR bounds failure')
        archive = OUT / 'first_library_binding_failure'
        archive.mkdir(exist_ok=False)
        for name in ['run.log', 'run.json', 'compile.log', 'compile.json', 'tb_rc2_smoke.sv', 'smoke_ddr_fixture.sv']:
            shutil.copy2(OUT / name, archive / name)
        c.write(archive / 'FAILURE.json', {'cause': 'ModelSim -L oldwork selected old same-named fixture despite fresh compilation',
            'files': {p.name: c.sha(p) for p in archive.iterdir() if p.is_file()},
            'fix': 'Unique fixture module plus explicit local-work library precedence; no RTL/firmware/assertion changes'})
        for name in ['run.json', 'compile.json']:
            (OUT / name).rename(archive / ('original_' + name))
    origin = c.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/tools/build_soc_bringup.py'
    spec = importlib.util.spec_from_file_location('frozen_sram_layout', origin)
    layout = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(layout)
    for name, data in [('start.S', layout.START), ('link.ld', layout.LINK), ('smoke.c', layout.PREFIX + MAIN)]:
        target = OUT / name
        if target.exists() and target.read_text() != data:
            raise RuntimeError('preserve different smoke source: ' + name)
        if not target.exists():
            target.write_text(data, encoding='ascii')
    # Only layout/startup/UART helpers are reused. No legacy NPU routine is linked.
    def wsl(path):
        return '/mnt/a/' + Path(path).as_posix().split(':/', 1)[1]
    temporary = OUT / 'tmp_ascii'
    temporary.mkdir(exist_ok=True)
    model_env = dict(os.environ, TEMP=str(temporary), TMP=str(temporary))
    def step(name, command, budget=45):
        previous = OUT / (name + '.json')
        if previous.exists():
            row = c.read(previous)
            if name == 'run' and row['exit_code'] and 'Error while reopening stdout stream' in (OUT / 'run.log').read_text(errors='replace'):
                for extension in ['json', 'log']:
                    (OUT / ('run.' + extension)).rename(OUT / ('run_first_temp_failure.' + extension))
                row = c.step(OUT, name, command, budget, env=model_env)
                if row['exit_code']:
                    raise RuntimeError('smoke recovery failed; stop and preserve evidence')
                return row
            if (row['exit_code'] or row['command'] != list(map(str, command))
                    or row['log_sha256'] != c.sha(OUT / (name + '.log'))):
                raise RuntimeError('preserve previous smoke step: ' + name)
            return row
        row = c.step(OUT, name, command, budget, env=model_env)
        if row['exit_code']:
            raise RuntimeError('preserve first smoke failure: ' + name)
        return row
    steps = [step('firmware', ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-gcc',
        '-march=rv32im_zicsr', '-mabi=ilp32', '-O2', '-ffreestanding', '-fno-builtin', '-nostdlib',
        '-mno-relax', '-msmall-data-limit=0', '-Wl,--no-relax', '-T', wsl(OUT / 'link.ld'),
        wsl(OUT / 'start.S'), wsl(OUT / 'smoke.c'), '-lgcc', '-o', wsl(OUT / 'smoke.elf')]),
        step('image', ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-objcopy', '-O', 'binary',
                     wsl(OUT / 'smoke.elf'), wsl(OUT / 'smoke.bin')])]
    data = (OUT / 'smoke.bin').read_bytes()
    if len(data) >= 0xd000:
        raise RuntimeError('smoke exceeds frozen SRAM loader range')
    padded = data + bytes((-len(data)) % 4)
    image = OUT / 'smoke.memh'
    image.write_text('@00000800\n' + ''.join('%08x\n' % int.from_bytes(padded[i:i+4], 'little')
                                             for i in range(0, len(padded), 4)), encoding='ascii')
    proof = c.read(OLD / 'PREPARED.json')
    if c.read(hdmi.rc.EVIDENCE.parent / 'C10_UNIFIED_RC_20261031/BOOT_PREFIX.json')['status'].startswith('FAIL'):
        raise RuntimeError('old CPU compilation is not qualified')
    compared, fresh = [], []
    for old in map(Path, proof['sources']):
        if old.name == 'private_ddr_fixture.sv':
            continue
        targets = [Path(row['path']) for row in manifest['inputs'] if Path(row['path']).name == old.name]
        if len(targets) != 1:
            raise RuntimeError('ambiguous candidate source: ' + old.name)
        equivalent = hdmi.rc.rtl_text(old) == hdmi.rc.rtl_text(targets[0])
        if not equivalent:
            fresh.append(targets[0])
        compared.append({'source': str(targets[0]), 'sha256': c.sha(targets[0]),
                         'compiled_source': str(old), 'compiled_sha256': c.sha(old),
                         'comparison': 'Exact text, normalized CRLF/LF and UTF8 BOM only' if equivalent
                            else 'Different RC2 module: freshly compile and override old library'})
    c.write(OUT / 'SOURCE_LIBRARY_AUDIT.json', {'sources': compared,
        'fresh_modules': list(map(str, fresh)),
        'initial_strict_rejections': ['Byte SHA rejected CRLF/LF-only axi32_async_cdc difference before simulation',
            'Text comparison rejected real DMA4DDR/WFIFO_VIDEO video error-path changes; these require fresh candidate compilation, not inherited RC1 modules']})
    old_tb = (OLD / 'tb_boot_prefix.sv').read_text()
    tb = old_tb.split(' assign npu_wr_ready_i=0;')[0].replace('module tb_boot_prefix;', 'module tb_rc2_smoke;')
    tb = tb.replace(' shared_dma_fixture ', ' rc2_smoke_ddr_fixture ')
    tb = re.sub(r'\.BOOT_INIT_FILE\("[^"]+"\)', '.BOOT_INIT_FILE("' + image.as_posix() + '")', tb)
    # Match RV32 wraparound using a host implementation and independent CRC.
    expected = b''.join((((0x9e3779b9*i)^0xa5c30000^0xffffffff)&0xffffffff).to_bytes(4, 'little')
                        for i in range(1024))
    pass_text = 'RC2_SMOKE_PASS bytes=00001000 crc=%08x\r\n' % zlib.crc32(expected)
    expected_uart = b'RC2_SMOKE_BEGIN\r\n' + pass_text.encode('ascii')
    (OUT / 'expected_uart.memh').write_text(''.join('%02x\n' % value for value in expected_uart), encoding='ascii')
    tail = TAIL.replace('UART_LENGTH', str(len(expected_uart)))
    (OUT / 'tb_rc2_smoke.sv').write_text(tb + tail, encoding='ascii')
    fixture = (OLD / 'private_ddr_fixture.sv').read_text()
    fixture = fixture.replace('module shared_dma_fixture ', 'module rc2_smoke_ddr_fixture ')
    fixture = fixture.replace("32'h04000000", "32'h10000000").replace("33'h004800000", "33'h010800000")
    (OUT / 'smoke_ddr_fixture.sv').write_text(fixture, encoding='ascii')
    do = OUT / 'run.do'
    do.write_text('onerror {quit -f -code 2}\nonbreak {if {[file exists qualification.done]} {quit -f -code 0} else {quit -f -code 3}}\nrun -all\nquit -f -code 0\n')
    steps += [step('library', [BIN / 'vlib.exe', 'work']),
        step('compile', [BIN / 'vlog.exe', '-sv', '+incdir+' + str(hdmi.OUT / 'source/include'),
            '-L', OLD / 'work', *fresh, OUT / 'smoke_ddr_fixture.sv', OUT / 'tb_rc2_smoke.sv']),
        step('run', [BIN / 'vsim.exe', '-c', '-onfinish', 'stop', '-t', '1ps',
            '-L', 'work', '-L', OLD / 'work', 'work.tb_rc2_smoke', '-do', do], 120)]
    collect()


def collect():
    """Accept the saved explicit terminal proof, never rerun to fix exit handling."""
    hdmi.configure()
    hdmi.rc.check_locked()
    run = c.read(OUT / 'run.json')
    log = (OUT / 'run.log').read_text(errors='replace')
    if ((run['status'], run['exit_code']) not in [('FINISHED', 0), ('FAIL_TOOL_EXIT', 3)]
            or c.sha(OUT / 'run.log') != run['log_sha256'] or '** Fatal:' in log
            or 'Errors: 0,' not in log
            or (OUT / 'qualification.done').read_text().strip() != 'RC2_SRAM_UART_DDR_SMOKE_PASS'):
        raise RuntimeError('completed smoke does not have valid final proof')
    if run['exit_code'] == 3 and 'onbreak {quit -f -code 3}' not in (OUT / 'run.do').read_text():
        raise RuntimeError('not the diagnosed original finish/break handler')
    counts = re.findall(r'RC2_SRAM_UART_DDR_SMOKE_PASS cycles=(\d+) fetches=(\d+) AW/AR/B=(\d+)/(\d+)/(\d+) UART=(\d+)', log)
    if len(counts) != 1 or list(map(int, counts[0][2:])) != [2048, 2048, 2048, 61]:
        raise RuntimeError('CPU/UART/AXI coverage missing')
    expected = b''.join((((0x9e3779b9*i)^0xa5c30000^0xffffffff)&0xffffffff).to_bytes(4, 'little')
                        for i in range(1024))
    pass_text = 'RC2_SMOKE_PASS bytes=00001000 crc=%08x\r\n' % zlib.crc32(expected)
    uart = (OUT / 'smoke_uart.bin').read_bytes()
    if uart != b'RC2_SMOKE_BEGIN\r\n' + pass_text.encode():
        raise RuntimeError('complete independent UART bytes/CRC mismatch')
    steps = {name: c.read(OUT / (name + '.json')) for name in ['firmware', 'image', 'library', 'compile', 'run']}
    for name, step in steps.items():
        if c.sha(OUT / (name + '.log')) != step['log_sha256']:
            raise RuntimeError('completed step log changed: ' + name)
    audit = c.read(OUT / 'SOURCE_LIBRARY_AUDIT.json')
    for row in audit['sources']:
        if c.sha(row['source']) != row['sha256'] or c.sha(row['compiled_source']) != row['compiled_sha256']:
            raise RuntimeError('qualified CPU/library source changed')
    origin = c.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/tools/build_soc_bringup.py'
    files = [p for p in OUT.iterdir() if p.is_file()] + [Path(__file__), origin]
    c.write(hdmi.EVIDENCE / 'FIRST_SMOKE.json', {
        'status': 'PASS_REAL_RC2_CPU_SRAM_UART_DDR_COMPONENT_NOT_BOARD',
        'steps': steps, 'files': {str(p): c.sha(p) for p in files}, 'compiled_cpu_source_identity': audit,
        'terminal': {'cycles': int(counts[0][0]), 'fetches': int(counts[0][1]),
                     'aw': 2048, 'ar': 2048, 'b': 2048, 'uart_bytes': 61,
                     'simulator_exit_code': run['exit_code'],
                     'collection': 'Read-only completed final marker + exact61 UART bytes + zero simulator errors + physical bytes/guards/B-drain assertions. First onbreak handler also returned3 on $finish; archived raw code retained. Future wrapper distinguishes the unique final marker. No simulation rerun to change exit code.'},
        'image': str(OUT / 'smoke.bin'), 'load_address': '0x2000', 'cpu_hz': 125000000,
        'ddr_cpu': '0x90020000..0x90020fff', 'ddr_local': '0x10020000..0x10020fff',
        'expected_final_crc32': '%08x' % zlib.crc32(expected), 'uart': uart.decode('ascii'),
        'scope': 'Exact candidate CPU/Cache/UART/shared DMA, two4KiB patterns, uncached CPU readback and independent physical bytes/guards/B-drain. SRAM image installed as simulated INIT solely for entry test; actual UART loader transaction and original Boot-to-app NOT exercised. No SD, NPU start, video, PHY or BOARD qualification.',
        'board_mutation': False})
    print('RC2_FIRST_SMOKE_COMPONENT_PASS', pass_text.strip(), flush=True)


if __name__ == '__main__':
    if sys.argv[1:] == ['collect']:
        collect()
    elif not sys.argv[1:]:
        main()
    else:
        raise SystemExit('usage: first_smoke.py [collect]')
