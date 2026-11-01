"""Bounded simulation of the unchanged RC2 UART loader and existing SRAM diagnostic."""
import importlib.util
import os
from pathlib import Path
import re
import sys

import first_smoke as smoke

c = smoke.c
OUT = smoke.OUT.parent / 'uart_boot_smoke_r3'
EVIDENCE = c.REPO / 'evidence/C10_BOARD_USB_20261101'


def dual_window_fixture():
    """Keep original Boot and uncached smoke DDR physically separate."""
    source = (smoke.OUT / 'smoke_ddr_fixture.sv').read_text()
    replacements = {
        'module rc2_smoke_ddr_fixture ': 'module uart_boot_ddr_fixture ',
        'mem[0:8388607]': 'mem[0:16777215]',
        'integer cycles=0,aw_count=0': 'integer smoke_aw=0,smoke_ar=0,smoke_b=0;reg smoke_write=0;\n integer cycles=0,aw_count=0',
        ' initial for(i=0;i<11;i=i+1)grant_wait[i]=0;': ''' function automatic integer storage_offset(input [29:0] address);
  if(address>=30'h04000000&&address<30'h04800000)storage_offset=address-30'h04000000;
  else if(address>=30'h10000000&&address<30'h10800000)storage_offset=8388608+address-30'h10000000;
  else begin $fatal(1,"Unmapped DDR byte %h",address);storage_offset=0;end
 endfunction
 initial for(i=0;i<11;i=i+1)grant_wait[i]=0;''',
        "if(awaddr<32'h10000000||({1'b0,awaddr}+({25'b0,awlen}+1)*32)>33'h010800000)$fatal(1,\"Boot private DDR address range\");":
        "if(!((awaddr>=30'h04000000&&({1'b0,awaddr}+({25'b0,awlen}+1)*32)<=33'h004800000)||(awaddr>=30'h10000000&&({1'b0,awaddr}+({25'b0,awlen}+1)*32)<=33'h010800000)))$fatal(1,\"DDR AW range addr=%h\",awaddr);",
        "if(araddr<32'h10000000||({1'b0,araddr}+({25'b0,arlen}+1)*32)>33'h010800000)$fatal(1,\"Boot private DDR address range\");":
        "if(!((araddr>=30'h04000000&&({1'b0,araddr}+({25'b0,arlen}+1)*32)<=33'h004800000)||(araddr>=30'h10000000&&({1'b0,araddr}+({25'b0,arlen}+1)*32)<=33'h010800000)))$fatal(1,\"DDR AR range addr=%h\",araddr);",
        "waddr<=awaddr&23'h7fffff;": "waddr<=storage_offset(awaddr);smoke_write<=(awaddr>=30'h10000000);if(awaddr>=30'h10000000)smoke_aw<=smoke_aw+1;",
        "raddr<=araddr&23'h7fffff;": "raddr<=storage_offset(araddr);if(araddr>=30'h10000000)smoke_ar<=smoke_ar+1;",
        "mem[(waddr+k)&23'h7fffff]": 'mem[waddr+k]',
        "mem[(raddr+k)&23'h7fffff]": 'mem[raddr+k]',
        'if(bvalid&&bready)begin bvalid<=0;b_count<=b_count+1;end':
        'if(bvalid&&bready)begin bvalid<=0;b_count<=b_count+1;if(smoke_write)smoke_b<=smoke_b+1;end',
    }
    for before, after in replacements.items():
        if source.count(before) != 1:
            raise RuntimeError('fixture source differs: ' + before)
        source = source.replace(before, after)
    return source


def main():
    manifest = c.read(smoke.hdmi.EVIDENCE / 'MANIFEST.json')
    for group in ['inputs', 'rom_inputs', 'headers', 'firmware']:
        for row in manifest[group]:
            if c.sha(row['path']) != row['sha256']:
                raise RuntimeError('candidate input changed: ' + row['path'])
    if OUT.exists() and any(OUT.iterdir()):
        raise RuntimeError('preserve existing experiment; do not rerun')
    OUT.mkdir(exist_ok=True)
    original = c.read(smoke.hdmi.EVIDENCE / 'FIRST_SMOKE.json')
    for row in original['compiled_cpu_source_identity']['sources']:
        if c.sha(row['source']) != row['sha256'] or c.sha(row['compiled_source']) != row['compiled_sha256']:
            raise RuntimeError('compiled library identity changed')
    boot = next(Path(r['path']) for r in manifest['rom_inputs'] if Path(r['path']).name == 'boot_image.memh')
    helper = c.REPO / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools/uart_download.py'
    spec = importlib.util.spec_from_file_location('production_uart_download', helper)
    uart = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(uart)
    image = (smoke.OUT / 'smoke.bin').read_bytes()
    packets = [uart.frame(uart.CMD_PING), uart.frame(uart.CMD_HALT)]
    corrupt = bytearray(uart.frame(uart.CMD_WRITE, 0x2800, b'BAD!'))
    corrupt[-1] ^= 1
    packets.append(bytes(corrupt))
    packets += [uart.frame(uart.CMD_WRITE, 0x2000 + n, image[n:n+256]) for n in range(0, len(image), 256)]
    packets.append(uart.frame(uart.CMD_RUN))
    stimulus = b''.join(packets)
    (OUT / 'stimulus.memh').write_text(''.join('%02x\n' % v for v in stimulus), encoding='ascii')
    (OUT / 'expected_uart.memh').write_bytes((smoke.OUT / 'expected_uart.memh').read_bytes())
    tb = (smoke.OUT / 'tb_rc2_smoke.sv').read_text().split(' integer cycles=0')[0]
    tb = tb.replace('module tb_rc2_smoke;', 'module tb_uart_boot_smoke;\n reg uart_rx=1;')
    tb = tb.replace(".uart_rxd_i(1'b1)", '.uart_rxd_i(uart_rx)')
    tb = tb.replace(' rc2_smoke_ddr_fixture ', ' uart_boot_ddr_fixture ')
    tb = re.sub(r'\.BOOT_INIT_FILE\("[^"]+"\)', '.BOOT_INIT_FILE("' + boot.as_posix() + '")', tb)
    tail = (Path(__file__).parent / 'tb_uart_boot_smoke_tail.sv').read_text()
    tail = tail.replace('STIMULUS_BYTES', str(len(stimulus))).replace('IMAGE_BYTES', str(len(image)))
    tail = tail.replace('PACKET_LENGTHS', ','.join(map(str, map(len, packets))))
    tail = tail.replace('PACKET_COUNT', str(len(packets)))
    (OUT / 'tb_uart_boot_smoke.sv').write_text(tb + tail, encoding='ascii')
    (OUT / 'uart_boot_ddr_fixture.sv').write_text(dual_window_fixture(), encoding='ascii')
    (OUT / 'run.do').write_text('onerror {quit -f -code 2}\nonbreak {if {[file exists qualification.done]} {quit -f -code 0} else {quit -f -code 3}}\nrun -all\nquit -f -code 4\n')
    tmp = OUT / 'tmp_ascii'
    tmp.mkdir()
    env = dict(os.environ, TEMP=str(tmp), TMP=str(tmp))
    steps = {}
    commands = {
        'library': [smoke.BIN / 'vlib.exe', 'work'],
        'compile': [smoke.BIN / 'vlog.exe', '-sv', '+incdir+' + str(smoke.hdmi.OUT / 'source/include'),
                    '-L', smoke.OUT / 'work', '-L', smoke.OLD / 'work', OUT / 'uart_boot_ddr_fixture.sv', OUT / 'tb_uart_boot_smoke.sv'],
        'run': [smoke.BIN / 'vsim.exe', '-c', '-onfinish', 'stop', '-t', '1ps', '-L', 'work',
                '-L', smoke.OUT / 'work', '-L', smoke.OLD / 'work', 'work.tb_uart_boot_smoke', '-do', OUT / 'run.do'],
    }
    for name, cmd in commands.items():
        steps[name] = c.step(OUT, name, cmd, 150 if name == 'run' else 30, env=env)
        if steps[name]['exit_code']:
            c.write(EVIDENCE / 'UART_BOOT_SMOKE_R3.json', dict(status='FAIL', steps=steps, board_mutation=False))
            raise RuntimeError('preserve failed step: ' + name)
    collect()


def collect():
    """Recheck the completed proof without running the simulator again."""
    prior = EVIDENCE / 'UART_BOOT_SMOKE_R3.json'
    if prior.exists():
        saved = c.read(prior)
        for path, digest in saved.get('files', {}).items():
            if c.sha(path) != digest:
                raise RuntimeError('completed proof file changed: ' + path)
        for key in ['original_boot', 'diagnostic', 'production_uart_helper']:
            if key in saved and c.sha(saved[key]['path']) != saved[key]['sha256']:
                raise RuntimeError('completed input changed: ' + key)
    steps = {name: c.read(OUT / (name + '.json')) for name in ['library', 'compile', 'run']}
    for name, row in steps.items():
        if row['exit_code'] or c.sha(OUT / (name + '.log')) != row['log_sha256']:
            raise RuntimeError('saved step failed or changed: ' + name)
    log = (OUT / 'run.log').read_text(errors='replace')
    counts = re.findall(r'RC2_UART_BOOT_DDR_PASS cycles=(\d+) fetches=(\d+) ACK/NAK=(\d+)/(\d+) SRAM=(\d+) AW/AR/B=(\d+)/(\d+)/(\d+) smoke=(\d+)/(\d+)/(\d+) UART=(\d+)', log)
    expected = b'RC2_SMOKE_BEGIN\r\nRC2_SMOKE_PASS bytes=00001000 crc=48715463\r\n'
    if (len(counts) != 1 or list(map(int, counts[0][2:])) != [7, 1, 839, 2048, 2048, 2048, 2048, 2048, 2048, 61]
            or '** Fatal:' in log or 'Errors: 0,' not in log
            or (OUT / 'qualification.done').read_text().strip() != 'RC2_UART_BOOT_DDR_PASS'
            or (OUT / 'application_uart.bin').read_bytes() != expected):
        c.write(EVIDENCE / 'UART_BOOT_SMOKE_R3.json', dict(status='FAIL_TERMINAL_PROOF', steps=steps, board_mutation=False))
        raise RuntimeError('missing terminal or independent UART proof')
    manifest = c.read(smoke.hdmi.EVIDENCE / 'MANIFEST.json')
    for row in c.read(smoke.hdmi.EVIDENCE / 'FIRST_SMOKE.json')['compiled_cpu_source_identity']['sources']:
        if c.sha(row['source']) != row['sha256'] or c.sha(row['compiled_source']) != row['compiled_sha256']:
            raise RuntimeError('compiled source/library identity changed')
    for group in ['inputs', 'rom_inputs', 'headers', 'firmware']:
        for row in manifest[group]:
            if c.sha(row['path']) != row['sha256']:
                raise RuntimeError('candidate input changed: ' + row['path'])
    boot = next(Path(r['path']) for r in manifest['rom_inputs'] if Path(r['path']).name == 'boot_image.memh')
    helper = c.REPO / 'designs/v0.5.0-d750-lcd-touch-freertos-o3/tools/uart_download.py'
    image = (smoke.OUT / 'smoke.bin').read_bytes()
    c.write(EVIDENCE / 'UART_BOOT_SMOKE_R3.json', dict(status='PASS_COMPONENT_RTL_DDR_MODEL_NOT_BOARD',
        steps=steps, original_boot=dict(path=str(boot), sha256=c.sha(boot)),
        diagnostic=dict(path=str(smoke.OUT / 'smoke.bin'), sha256=c.sha(smoke.OUT / 'smoke.bin'), bytes=len(image)),
        production_uart_helper=dict(path=str(helper), sha256=c.sha(helper)),
        coverage='Original Boot INIT; real serial BREAK/PING/HALT; bad WRITE CRC NAK and zero commits; 4 valid WRITE frames; RUN ACK; CPU two4KiB DDR patterns and physical bytes/guards/CRC/B-drain; no SD/NPU/HDMI or board claim',
        terminal=dict(cpu_cycles=int(counts[0][0]), fetch_bursts=int(counts[0][1]), ack=7, nak=1,
                      downloaded_bytes=839, aw=2048, ar=2048, b=2048, uart_bytes=61, crc32='48715463'),
        serial_timing='921600 baud, unchanged12-bit BREAK detector; test32-bit BREAK plus20-bit idle lets trailing framing-error frame finish; production helper uses20ms BREAK/5ms settle',
        uart=expected.decode(), files={str(p):c.sha(p) for p in OUT.iterdir() if p.is_file()},
        library_reference=str(smoke.hdmi.EVIDENCE / 'FIRST_SMOKE.json'), board_mutation=False))
    print('RC2_UART_BOOT_DDR_PASS')


if __name__ == '__main__':
    if sys.argv[1:] == ['collect']:
        collect()
    elif not sys.argv[1:]:
        main()
    else:
        raise SystemExit('usage: uart_boot_smoke.py [collect]')
