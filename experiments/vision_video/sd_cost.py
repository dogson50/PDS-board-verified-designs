"""Read-only cost analysis of the terminated SD run; never restart simulation."""
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vision_closure'))
import run as c


def main():
    evidence = c.REPO / 'evidence/C10_UNIFIED_RC_20261031'
    diagnosis = c.read(evidence / 'SD_FULL_TERMINAL_DIAGNOSIS.json')
    log = c.OUT / 'unified_rc1/sd_full_fifo_r4/execute_paths_r2/execute.log'
    text = log.read_bytes().decode('utf-8', errors='replace').replace('\0', '')
    samples = []
    for line in text.splitlines():
        if line.startswith('CLOSURE_CPU_PROGRESS '):
            samples.append({k: int(v, 16 if k == 'PC' else 10) for k, v in
                            re.findall(r'(CPU|PC|load_bytes|CRC_beats|AR|AW|B)=([0-9a-f]+)', line)})
    if not samples or samples[-1]['CPU'] != diagnosis['sample']['CPU']:
        raise RuntimeError('terminal sample identity differs')
    # One long CRC-only interval, with no writes or SD loading mixed in.
    first = next(v for v in samples if v['CPU'] == 775000000)
    last = next(v for v in samples if v['CPU'] == 1400000000)
    if first['AW'] != last['AW'] or first['load_bytes'] != last['load_bytes']:
        raise RuntimeError('not a pure readback interval')
    words = last['CRC_beats'] - first['CRC_beats']
    reads = last['AR'] - first['AR']
    if reads != words:
        raise RuntimeError('readback word/AXI count differs')
    crc_cycles_per_byte = (last['CPU'] - first['CPU']) / (words * 4)
    zero_cycles_per_byte = diagnosis['sampled_zero_initialization_cost']['cpu_cycles_per_initialized_byte']
    total, zero, scratch, camera = 72378368, 54035456, 22401024, 2764800
    c.write(evidence / 'SD_INITIALIZATION_COST.json', {
        'status': 'COST_MODEL_FROM_REAL_TERMINATED_RUN_NOT_BOARD_MEASUREMENT',
        'source_log': {'path': str(log), 'sha256': c.sha(log)},
        'executed_elf': diagnosis['elf'],
        'terminal': diagnosis['sample'],
        'bytes': {'total_logical': total, 'actual_sd_data': total - zero,
                  'zero_total': zero, 'scratch_zero': scratch, 'static_weight_holes_zero': zero - scratch,
                  'camera_data_not_zero': camera},
        'zero': {'cycles_per_byte': zero_cycles_per_byte, 'useful_bytes_per_axi_write': 4,
                 'estimated_seconds_at125MHz': zero * zero_cycles_per_byte / 125000000},
        'physical_crc': {'first_sample': first, 'last_sample': last, 'words': words,
                         'axi_reads': reads, 'cycles_per_byte': crc_cycles_per_byte,
                         'axi_beat_bytes': 32, 'useful_bytes_per_axi_read': 4,
                         'estimated_seconds_for_all_bytes_at125MHz': total * crc_cycles_per_byte / 125000000},
        'simulation': {'wall_budget_seconds': 10799.953,
                       'at_least_cpu_cycles_per_host_second': samples[-1]['CPU'] / 10799.953,
                       'observed_crc_only_cpu_cycle_fraction': (last['CPU'] - first['CPU']) / samples[-1]['CPU'],
                       'interpretation': 'CPU scalar ZERO stores and physical word CRC generate many native DMA/AXI transactions; host RTL event execution converts seconds of modeled hardware into hours. No simulator profiler was captured, so host CPU-versus-AXI hot-function attribution is not claimed.'},
        'decision': 'NO_NEW_CLEAR_DMA; retain all ZERO and full physical CRC semantics. Current estimate is one-time boot cost, not per-frame. Prioritize video/post delivery.',
        'initialization_removal': 'NOT_PROVEN. Scratch first-write-before-read plus padding/tail bytes and CRC contracts must all be proved before removing any ZERO extent; prior K27-tail failure remains relevant.',
        'short_loop': 'Reuse existing bounded segment-window API and exact ELF/markers for local debugging; no precomputed outputs, no simulation checkpoint claimed, no full SD rerun authorized by this script.'})
    print('COST_ONLY zero_seconds=%.3f crc_seconds=%.3f' %
          (zero * zero_cycles_per_byte / 125000000, total * crc_cycles_per_byte / 125000000))


if __name__ == '__main__':
    main()
