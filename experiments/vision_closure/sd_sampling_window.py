"""Bounded read-data timing check of the frozen RC; no board-delay claim."""
from pathlib import Path
import shutil
import run as c
import release_candidate as rc


def main():
    rc.check_locked()
    folder = rc.OUT / 'sd_sampling_window'
    folder.mkdir(exist_ok=False)
    source = folder / 'source'
    source.mkdir()
    sd = c.read(rc.OUT / 'sd_full_fifo_r4/PREPARED.json')
    assert c.sha(sd['card']['path']) == sd['card']['sha256']
    card = next(Path(p) for p in sd['inputs'] if Path(p).name == 'sd_file_card_model.sv')
    assert c.sha(card) == sd['inputs'][str(card)]
    text = card.read_text()
    original = 'module sd_file_card_model(input wire clk'
    assert text.count(original) == 1 and text.count('#3;') == 5
    text = text.replace(original, 'module sd_file_card_model #(parameter realtime DATA_DELAY_NS=3.0)(input wire clk')
    text = text.replace('#3;', '#(DATA_DELAY_NS);')
    adapted = source / card.name
    adapted.write_text(text)
    tb = Path(__file__).resolve().with_name('tb_sd_sampling_window.sv')
    shutil.copy2(tb, source / tb.name)
    files = [rc.OUT / 'source' / name for name in ['sd_sectors_high.v', 'sdcmd_ctrl.v']]
    files += [adapted, source / tb.name]
    bin_dir = Path('A:/modletech64_2020.4/win64')
    build = [c.step(folder, 'vlib', [bin_dir / 'vlib.exe', 'work'], 10),
             c.step(folder, 'compile', [bin_dir / 'vlog.exe', '-sv', '-work', 'work', *files], 20)]
    assert all(row['exit_code'] == 0 for row in build)
    command = [bin_dir / 'vsim.exe', '-batch', '-onfinish', 'stop', 'work.tb_sd_sampling_window',
               '+SD_IMAGE=' + sd['card']['path'].replace('\\', '/'),
               '-do', 'onerror {quit -code 1}; run -all; quit -code 0']
    run = c.step(folder, 'run', command, 90)
    log = (folder / 'run.log').read_text(errors='replace')
    passed = run['exit_code'] == 0 and 'SD_SAMPLING_WINDOW_PASS' in log and '** Fatal:' not in log
    result = {'status': 'PASS_RTL_TWO_ASSUMED_DAT_DELAY_POINTS' if passed else 'FAIL',
        'scope': 'Unchanged RC125MHz/PIPE1 SD controller, CMD6 CHECK/SWITCH and actual512B sector for tOD3ns and16ns. Only power-up precount reduced64000->8. Card DAT latency is stimulus, not measured PCB/card timing. Not full boundary sweep, IO STA, CPU/DDR/NPU or BOARD.',
        'inputs': {str(p): c.sha(p) for p in files},
        'original_card': {'path': str(card), 'sha256': c.sha(card)},
        'card_image': sd['card'], 'sector_lba': '0x2ae2',
        'card_change': 'Only constant3ns DAT output delay parameterized; commands/bytes/CRC/state unchanged.',
        'build': build, 'run': run,
        'observations': [v for v in log.splitlines() if 'SD_SAMPLING_' in v or '** Fatal:' in v],
        'rc_changed': False}
    c.write(folder / 'RESULT.json', result)
    c.write(rc.EVIDENCE / 'SD_SAMPLING_WINDOW.json', result)
    print(result['status'], flush=True)
    if not passed:
        raise RuntimeError('sampling contract counterexample retained; no automatic RTL change')


if __name__ == '__main__':
    main()
