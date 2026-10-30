"""Lock actual CPU qualification, workload identities and preserved failures."""
import re
import subprocess

import run as c
import cpu


def main():
    rows = {str(mode): c.read(c.EVIDENCE / ('CPU_MODE%d.json' % mode)) for mode in range(3)}
    if any(row['status'] != 'PASS_REAL_CPU_SIM_ONLY' for row in rows.values()):
        raise RuntimeError('actual CPU qualification incomplete')
    normal = (cpu.OUT / 'mode0/execute.log').read_text(errors='replace')
    line = next(line for line in normal.splitlines() if line.startswith('CLOSURE_CPU_FULL74_PASS'))
    counters = {key: int(value) for key, value in re.findall(r'(\w+)=(\d+)', line)}
    if counters['ops'] != 74 or counters['conv'] != 63 or counters['detections'] != 4:
        raise RuntimeError('CPU final counters')
    workload = c.BASE.parent / 'vision_graph_r1/graph_fixtures_v2'
    from pathlib import Path
    data = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload')
    files = list(workload.glob('*')) + [data / name for name in ['connected_model.hex', 'connected_reference.bin', 'full_raw_int32.bin', 'full_quant_reference.bin']]
    files += [p for p in (c.OUT / 'firmware_r1/image').glob('*') if p.suffix.lower() in ['.bin', '.elf', '.map', '.memh', '.json']]
    identities = {str(path): {'sha256': c.sha(path), 'bytes': path.stat().st_size} for path in files if path.is_file()}
    commands = {
        'binary_sha256': ['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', cpu.OBJ + '/sim', cpu.OBJ + '/sim-fault'],
        'verilator': ['wsl', '-d', 'Ubuntu-A', '--', 'verilator', '--version'],
        'riscv_gcc': ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-gcc', '--version'],
        'host_cpp': ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '--version']}
    tools = {name: subprocess.check_output(command, stderr=subprocess.PIPE).decode(errors='replace').strip() for name, command in commands.items()}
    failures = []
    for folder, reason in [
        ('cpu_native_r1/mode0', 'post LUT ROM working-directory omission; stopped, not functional PASS'),
        ('cpu_native_r1/mode0_r2', 'op1 visible remains asserted; level IRQ controller re-pends and starves foreground'),
        ('cpu_native_r2/mode0', '74 numeric operations pass, but held post_done re-pends IRQ after ACK; CPU final detection readback incomplete')]:
        path = c.OUT / folder / 'execute.log'
        failures.append({'reason': reason, 'log': str(path), 'sha256': c.sha(path)})
    result = {'status': 'PASS_REAL_D750_FREERTOS_NATIVE_FULL74_SIM_ONLY_NOT_SD_OR_BOARD',
        'scope': rows['0']['scope'], 'entry': '0x84300000 application entry, actual D750 CPU/Cache/FreeRTOS/IRQ/mtime',
        'counters': counters, 'workload_firmware_sha256': identities, 'tools': tools,
        'test_result_sha256': {mode: c.sha(c.EVIDENCE / ('CPU_MODE%s.json' % mode)) for mode in rows},
        'preserved_first_failures': failures,
        'static_memory_contract': 'Only raw Camera and static model/Bias plus explicit 32B transaction tail ZERO initialized. All intermediate output tensors poisoned until actual producer writes. CPU private DDR has separate full address backing.',
        'cache_contract': 'NPU output records are actual MMIO reads. Shared input is SIM_ONLY uncached initialization; this does not prove CPU cache clean for SD/Camera writes.',
        'irq_contract': 'Registered NPU source, two receiving FFs, rising completion event, error once, W1C set wins ACK; source ACK flushed before production IRQ controller CLEAR/EOI.',
        'sd_same_execution': 'NOT_RUN', 'physical_signoff': 'OLD_ROUTE_CANNOT_SIGN_NEW_IRQ_RTL', 'board': 'NOT_RUN'}
    c.write(c.EVIDENCE / 'CPU_QUALIFICATION.json', result)
    print(line)


if __name__ == '__main__':
    main()
