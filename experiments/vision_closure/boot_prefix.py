"""Execute the exact RC Boot image from the production reset PC, without app preload."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess

import run as c
import release_candidate as rc

OUT = rc.OUT / 'boot_prefix_r1'
HERE = Path(__file__).resolve().parent
BIN = Path('A:/modletech64_2020.4/win64')


def prepare():
    manifest = rc.check_locked()
    if (OUT / 'RESULT.json').exists():
        failed = c.read(OUT / 'RESULT.json')
        log = (OUT / 'compile.log').read_text(errors='replace')
        if (len(failed['steps']) != 2 or failed['steps'][-1]['exit_code'] == 0 or
                "'inject_read_error' already declared" not in log or (OUT / 'COMPILE_FIRST_FAILURE.json').exists()):
            raise RuntimeError('preserve completed Boot prefix attempt')
        (OUT / 'RESULT.json').rename(OUT / 'COMPILE_FIRST_FAILURE.json')
        (OUT / 'PREPARED.json').rename(OUT / 'PREPARED_COMPILE_FIRST_FAILURE.json')
        (OUT / 'tb_boot_prefix.sv').rename(OUT / 'tb_boot_prefix_compile_first_failure.sv')
        (OUT / 'source_final').rename(OUT / 'source_compile_first_failure')
    OUT.mkdir(exist_ok=True)
    if (OUT / 'PREPARED.json').exists():
        (OUT / 'PREPARED.json').rename(OUT / 'PREPARED_BEFORE_DDR_BACKING.json')
        (OUT / 'tb_boot_prefix.sv').rename(OUT / 'tb_boot_prefix_before_ddr.sv')
    old = c.BASE.parent / 'deployment_r1/payload_crc_r1'
    original_template = (old / 'tb_crc_cpu.sv').read_text()
    template = original_template
    template = template.split(' assign npu_wr_ready_i=0;')[0]
    template = template.replace('module tb_crc_cpu;', 'module tb_boot_prefix;')
    top = (rc.OUT / 'source/colorbar2hdmi_ddr_test_125.sv').read_text(encoding='utf-8-sig')
    parameters = top.split('    cpu_ddr_storage_subsystem #(', 1)[1].split('    ) u_cpu_ddr_storage (', 1)[0]
    image = rc.OUT / 'snapshot/source/soc/boot_image.memh'
    parameters = parameters.replace('CPU_FREQ_MHZ*1_000_000', '125_000_000')
    parameters = parameters.replace('ENABLE_NPU == 1', '1')
    parameters = parameters.replace('snapshot/source/soc/boot_image.memh', image.as_posix())
    start = template.index(' cpu_ddr_storage_subsystem #(')
    end = template.index('    ) cpu(', start)
    template = template[:start] + ' cpu_ddr_storage_subsystem #(\n' + parameters + template[end:]
    template = template.replace('.uart_txd_o()', '.uart_txd_o(uart_tx)')
    template = template.replace(' wire sd_clk;',
        ' reg inject_read_error=0,inject_write_error=0;wire uart_tx;wire sd_clk;')
    tail = HERE / 'tb_boot_prefix_tail.sv'
    fixture_instance = ' shared_dma_fixture ' + original_template.split(' shared_dma_fixture ', 1)[1].split(
        ' assign dma_r3_tvalid_i=0;', 1)[0]
    (OUT / 'tb_boot_prefix.sv').write_text(template + fixture_instance + tail.read_text())
    sources = []
    for original in c.read(old / 'PREPARED.json')['rtl_sources']:
        original = Path(original)
        if original.name in ['shared_dma_fixture.sv', 'tb_crc_cpu.sv']:
            continue
        choices = [Path(v['path']) for v in manifest['inputs']
                   if v['kind'] == 'design' and Path(v['path']).stem == original.stem]
        if len(choices) != 1:
            raise RuntimeError('not an exact RC source: ' + original.name)
        sources.append(choices[0])
    fixture_source = c.REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/tests/shared_dma_fixture.sv'
    fixture = fixture_source.read_text().replace('mem[0:1048575]', 'mem[0:8388607]')
    fixture = fixture.replace("20'hfffff", "23'h7fffff")
    for channel in ['aw', 'ar']:
        anchor = '   if(' + channel + 'valid&&' + channel + 'ready)begin'
        check = '\n    if(' + channel + "addr<32'h04000000||({1'b0," + channel + "addr}+({25'b0," + channel + "len}+1)*32)>33'h004800000)$fatal(1,\"Boot private DDR address range\");"
        if fixture.count(anchor) != 1:
            raise RuntimeError('DDR fixture handshake anchor changed')
        fixture = fixture.replace(anchor, anchor + check)
    backing = OUT / 'private_ddr_fixture.sv'
    backing.write_text(fixture)
    sources.append(backing)
    source = OUT / 'source_final'
    source.mkdir()
    for path in [Path(__file__).resolve(), tail]:
        shutil.copy2(path, source / path.name)
    image_bytes = bytearray(65536)
    address = 0
    for token in image.read_text().split():
        if token.startswith('@'):
            address = int(token[1:], 16) * 4
        else:
            image_bytes[address:address + 4] = int(token, 16).to_bytes(4, 'little')
            address += 4
    strings = [v.decode('ascii') for v in re.findall(rb'[\x20-\x7e]{8,}', image_bytes)]
    row = {'status': 'PREPARED_NOT_EXECUTED', 'sources': list(map(str, sources)),
        'inputs': {str(p): c.sha(p) for p in sources + [image, OUT / 'tb_boot_prefix.sv', tail, fixture_source,
            Path(__file__).resolve(), old / 'tb_crc_cpu.sv', old / 'PREPARED.json']},
        'rc_manifest_sha256': c.sha(rc.OUT / 'MANIFEST.json'),
        'parameters': parameters, 'reset_pc': '0x00002000', 'boot_sha256': c.sha(image),
        'rom_printable_strings': strings,
        'scope': 'Exact RC CPU/Cache/Boot/UART/shared DMA and top-level CPU parameters, 125MHz; no app or DDR preload, private8MiB DDR model starts A5 and checks full physical range. Boot UART prefix only, not complete application loader, NPU, peripherals, full SoC or BOARD.',
        'budget_seconds': 120, 'cycle_budget': 1000000}
    c.write(OUT / 'PREPARED.json', row)
    print('\n'.join(strings), flush=True)


def run():
    rc.check_locked()
    proof = c.read(OUT / 'PREPARED.json')
    for path, digest in proof['inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('Boot prefix input changed: ' + path)
    if (OUT / 'RESULT.json').exists():
        raise RuntimeError('preserve the single Boot prefix attempt')
    steps = []
    suffix = '_recovered' if (OUT / 'COMPILE_FIRST_FAILURE.json').exists() else ''
    temp = OUT / 'tmp_ascii'
    temp.mkdir(exist_ok=True)
    env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
    commands = [('vlib' + suffix, [BIN / 'vlib.exe', 'work'], 15),
        ('compile' + suffix, [BIN / 'vlog.exe', '-sv', '+incdir+' + str(rc.OUT / 'source/include'),
            *proof['sources'], OUT / 'tb_boot_prefix.sv'], 45)]
    script = OUT / 'run.do'
    script.write_text('onerror {quit -code 1 -force}\n'
        'onbreak {if {[file exists qualification.done]} {quit -code 0 -force} '
        'else {quit -code 1 -force}}\n'
        'run -all\nif {[file exists qualification.done]} {quit -code 0 -force} '
        'else {quit -code 2 -force}\n')
    commands.append(('run' + suffix, [BIN / 'vsim.exe', '-batch', '-onfinish', 'stop', '-t', '1ps', '-voptargs=+acc',
        'work.tb_boot_prefix', '-do', script], proof['budget_seconds']))
    for name, command, budget in commands:
        step = c.step(OUT, name, command, budget, env=env)
        steps.append(step)
        if step['exit_code']:
            break
    log_path = OUT / ('run' + suffix + '.log')
    collect(steps, proof, log_path)


def collect(steps, proof, log_path, recovery=None):
    log = log_path.read_text(errors='replace') if log_path.exists() else ''
    uart = OUT / 'boot_uart.bin'
    data = uart.read_bytes() if uart.exists() else b''
    # The peripheral waveform must contain the banner stored in this exact ROM.
    valid = (steps[-1]['exit_code'] == 0 and 'RC_BOOT_PREFIX_PASS' in log and
             b'FREERTOS_BOOT' in data and not any(v in log for v in ['** Fatal:', '** Error:', '$readmem file not found']))
    result = {'status': 'PASS_REAL_CPU_BOOT_UART_PREFIX' if valid else 'FAIL_BOOT_PREFIX',
        'scope': proof['scope'], 'steps': steps, 'prepared_sha256': c.sha(OUT / 'PREPARED.json'),
        'uart_hex': data.hex(), 'uart_ascii': data.decode('ascii', errors='replace'),
        'uart_sha256': c.sha(uart) if uart.exists() else None,
        'milestones': [v for v in log.splitlines() if 'RC_BOOT_' in v],
        'runtime_recovery': recovery,
        'production_rtl_firmware_changed': False}
    c.write(OUT / 'RESULT.json', result)
    c.write(rc.EVIDENCE / 'BOOT_PREFIX.json', result)
    print(result['status'], flush=True)
    if not valid:
        raise RuntimeError('preserve first Boot prefix failure')


def recover_tool():
    rc.check_locked()
    prior = c.read(OUT / 'RESULT.json')
    log = (OUT / 'run_recovered.log').read_text(errors='replace')
    if (prior['status'] != 'FAIL_BOOT_PREFIX' or 'Error while reopening stdout stream' not in log
            or 'RC_BOOT_' in log or (OUT / 'TOOL_FIRST_FAILURE.json').exists()):
        raise RuntimeError('not the preserved pre-execution ModelSim startup error')
    proof = c.read(OUT / 'PREPARED.json')
    for path, digest in proof['inputs'].items():
        selected = Path(path)
        if selected == Path(__file__).resolve():
            selected = OUT / 'source_final/boot_prefix.py'
        if c.sha(selected) != digest:
            raise RuntimeError('compiled Boot input changed: ' + path)
    (OUT / 'RESULT.json').rename(OUT / 'TOOL_FIRST_FAILURE.json')
    shutil.copy2(Path(__file__).resolve(), OUT / 'source_runtime_recovery.py')
    temp = OUT / 'tmp_ascii'
    temp.mkdir(exist_ok=False)
    env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
    command = [BIN / 'vsim.exe', '-batch', '-onfinish', 'stop', '-t', '1ps', '-voptargs=+acc',
               'work.tb_boot_prefix', '-do', OUT / 'run.do']
    step = c.step(OUT, 'run_ascii', command, proof['budget_seconds'], env=env)
    collect(prior['steps'][:2] + [step], proof, OUT / 'run_ascii.log',
        {'change': 'Same compiled work and TB/ROM; batch mode and ASCII TEMP/TMP only.',
         'prior_result_sha256': c.sha(OUT / 'TOOL_FIRST_FAILURE.json'),
         'collector_source_sha256': c.sha(OUT / 'source_runtime_recovery.py'), 'temp': str(temp)})


def recover_exit():
    rc.check_locked()
    prior = c.read(OUT / 'RESULT.json')
    log = (OUT / 'run_ascii.log').read_text(errors='replace')
    marker = OUT / 'qualification.done'
    if (prior['status'] != 'FAIL_BOOT_PREFIX' or prior['steps'][-1]['exit_code'] != 1 or
            'RC_BOOT_PREFIX_PASS' not in log or '** Fatal:' in log or '** Error:' in log or
            not marker.exists() or marker.read_text().strip() != 'RC_BOOT_PREFIX_PASS' or
            (OUT / 'EXIT_FIRST_FAILURE.json').exists()):
        raise RuntimeError('not the proven normal-finish/onbreak mismatch')
    proof = c.read(OUT / 'PREPARED.json')
    for path, digest in proof['inputs'].items():
        selected = Path(path)
        if selected == Path(__file__).resolve():
            selected = OUT / 'source_final/boot_prefix.py'
        if c.sha(selected) != digest:
            raise RuntimeError('compiled Boot input changed: ' + path)
    (OUT / 'RESULT.json').rename(OUT / 'EXIT_FIRST_FAILURE.json')
    marker.rename(OUT / 'qualification_first_exit.done')
    (OUT / 'boot_uart.bin').rename(OUT / 'boot_uart_first_exit.bin')
    script = OUT / 'run_checked_finish.do'
    script.write_text('onerror {quit -code 1 -force}\n'
        'onbreak {if {[file exists qualification.done]} {quit -code 0 -force} '
        'else {quit -code 1 -force}}\nrun -all\n'
        'if {[file exists qualification.done]} {quit -code 0 -force} '
        'else {quit -code 2 -force}\n')
    shutil.copy2(Path(__file__).resolve(), OUT / 'source_exit_recovery.py')
    temp = OUT / 'tmp_ascii'
    env = dict(os.environ, TEMP=str(temp), TMP=str(temp))
    command = [BIN / 'vsim.exe', '-batch', '-onfinish', 'stop', '-t', '1ps', '-voptargs=+acc',
               'work.tb_boot_prefix', '-do', script]
    step = c.step(OUT, 'run_checked_finish', command, proof['budget_seconds'], env=env)
    collect(prior['steps'][:2] + [step], proof, OUT / 'run_checked_finish.log',
        {'change': 'Same compiled work/TB/ROM. Normal finish accepted only after fresh completion file; errors/missing marker fail. Log additionally rejects Fatal/Error.',
         'prior_result_sha256': c.sha(OUT / 'EXIT_FIRST_FAILURE.json'),
         'collector_source_sha256': c.sha(OUT / 'source_exit_recovery.py'),
         'tcl_sha256': c.sha(script), 'temp': str(temp)})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', choices=['prepare', 'run', 'recover_tool', 'recover_exit'])
    globals()[parser.parse_args().stage]()
