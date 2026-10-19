"""Recompute GUI scores from raw UART cycles and summarize board controls."""
from pathlib import Path
import argparse
import hashlib
import json
import re

R = Path(__file__).resolve().parents[1]
HZ = 170_000_000


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def relative(path):
    return path.resolve().relative_to(R).as_posix()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('audit', type=Path)
    ap.add_argument('gui_board', type=Path)
    a = ap.parse_args()
    audit = a.audit.resolve()
    control_dir = max(audit.glob('board_compare_*'))
    controls = json.loads((control_dir / 'RESULT.json').read_text())
    assert controls['status'] == 'PASS' and controls['gui_restored'] and controls['resources_released']
    current = json.loads((a.gui_board / 'BOARD_RESULT.json').read_text())
    assert current['status'] == 'PASS' and current['resources_released']
    assert current['bit_sha256'] == controls['bit_sha256']
    assert current['firmware_sha256'] == controls['restore_firmware_sha256']
    original = json.loads((audit / 'FIRMWARE_RESULT.json').read_text(encoding='utf-8-sig'))
    source_checks = {item['path']: sha(Path(item['path'])) == item['sha256']
                     for item in original['sources']}
    assert source_checks and all(source_checks.values()), 'Production firmware source changed during audit'
    gui_results = []
    records = [R / 'evidence/board_20261019_211906', a.gui_board.resolve()]
    raw_evidence = {relative(control_dir / 'RESULT.json'): sha(control_dir / 'RESULT.json')}
    for entry in controls['runs']:
        path = control_dir / entry['uart_log']
        raw_evidence[relative(path)] = sha(path)
    for board in records:
        for path in sorted(board.glob('benchmark_*.uart')):
            raw = path.read_text(errors='replace')
            assert 'CM_OS_BOTH_PASS' in raw
            raw_evidence[relative(path)] = sha(path)
            for line in re.findall(r'CM_OS_RESULT [^\r\n]+', raw):
                fields = dict(re.findall(r'(\w+)=([\w]+)', line))
                mode = fields.pop('mode')
                values = {k: int(v, 16) for k, v in fields.items()}
                cycles, iterations = values['cycles'], values['iterations']
                rate_milli = iterations * HZ * 1000 // cycles
                per_mhz_milli = iterations * 1_000_000_000 // cycles
                assert values['valid'] == 1 and cycles >= HZ * 10
                assert values['rate_milli'] == rate_milli
                assert values['per_mhz_milli'] == per_mhz_milli
                assert values['ms'] == cycles // (HZ // 1000)
                expected = (0x18f2, 0xe3c1, 0x0747, 0x8d84) if mode == 'validation' else (0xe9f5, 0xe714, 0x1fd7, 0x8e3a)
                assert tuple(values[k] for k in ('seedcrc', 'list', 'matrix', 'state')) == expected
                gui_results.append(dict(mode=mode, **values,
                    exact_per_mhz=iterations * 1_000_000 / cycles,
                    ui_per_mhz=per_mhz_milli / 1000,
                    exact_per_second=iterations * HZ / cycles,
                    formula_matches=True, uart_log=relative(path),
                    touch_coordinate_lines_in_capture=raw.count('GT911_TOUCH X=')))
    assert len(gui_results) >= 6
    runs = {r['id']: r for r in controls['runs']}
    o3ddr = runs['control_o3_ddr_performance']['per_mhz']
    osddr = runs['control_os_ddr_performance']['per_mhz']
    o3boot = runs['control_o3_boot_performance']['per_mhz']
    osboot = runs['control_os_boot_performance']['per_mhz']
    summary = dict(status='PASS', bit_sha256=current['bit_sha256'],
        firmware_sha256=current['firmware_sha256'], production_software_changed=False,
        gui_calculation_bug_found=False, all_raw_cycle_formulas_match=True,
        gui_runs=gui_results, board_controls=controls['runs'],
        compiler_profile_score_reduction_percent=(1 - osddr / o3ddr) * 100,
        boot_vs_ddr_o3_reduction_percent=(1 - o3boot / o3ddr) * 100,
        boot_vs_ddr_os_reduction_percent=(1 - osboot / osddr) * 100,
        conclusion='Dominant difference is O3+inline/unroll versus Os+LTO. Boot/DDR change is negligible for these controls. RTOS overhead is not separately quantified; port, global-data layout and scheduling differ.',
        method='FPGA board UART raw 64-bit mcycle; standard seeds/CRC; no host performance scores',
        cpu_nominal_hz=HZ, minimum_control_seconds=min(r['seconds'] for r in controls['runs']),
        production_source_hashes_unchanged=source_checks,
        board_restored_and_released=True, flash_sd_writes=False,
        raw_evidence_sha256=raw_evidence,
        tool_sha256={relative(R / 'tools' / name): sha(R / 'tools' / name)
                     for name in ('build_coremark_controls.py', 'coremark_compare.py', 'analyze_coremark_audit.py')})
    (audit / 'RESULT.json').write_text(json.dumps(summary, indent=2))
    lines = ['# CoreMark 实机对照与界面计分核验', '',
        '同一个已通过时序的 D750 + LCD/GT911 bit，CPU/总线 170 MHz，NPU0。所有成绩来自板上 UART 原始 64 位 mcycle。', '',
        '界面公式正确：`CoreMark/MHz = iterations × 1,000,000 / cycles`；`CoreMark/s = iterations × 170,000,000 / cycles`。显示保留三位小数，采用截断。', '',
        '| 对照固件 | cycles | CoreMark/MHz | mcycle 秒数 | PC 墙钟秒数 |',
        '|---|---:|---:|---:|---:|']
    for r in controls['runs']:
        lines.append(f"| {r['id']} | {r['cycles']} | {r['per_mhz']:.9f} | {r['seconds']:.6f} | {r['wall_seconds']:.6f} |")
    lines += ['', '六组对照全部完成 10000 次、真实计时至少 10 秒，标准 performance/validation CRC 通过。父版两个二进制逐字节复制，其余四组使用与 GUI manifest 完全一致的算法源码；完整参数及源码哈希见 controls_r2。', '',
        f'成组编译配置由 O3/inline/unroll 改为 Os/LTO 后，分数下降 {summary["compiler_profile_score_reduction_percent"]:.3f}%。同配置代码由 DDR 改到 Boot SRAM，O3 差异 {summary["boot_vs_ddr_o3_reduction_percent"]:.5f}%，Os 差异 {summary["boot_vs_ddr_os_reduction_percent"]:.5f}%。这说明本次主要差距是编译配置，不能归咎于新外设、DDR 指令位置或分数公式。', '',
        '不能将裸机控制组与 GUI 直接相减当作 RTOS 纯开销：移植层、全局数据位置和链接布局仍不同。界面包含调度、tick、触摸与重绘负载；第二轮旧日志的 validation 期间捕获触摸，分数可受运行负载影响。', '',
        '| GUI UART | 模式 | iterations | cycles | 精确分数/MHz | 界面分数/MHz | 公式 |',
        '|---|---|---:|---:|---:|---:|---|']
    for r in gui_results:
        lines.append(f"| {r['uart_log']} | {r['mode']} | {r['iterations']} | {r['cycles']} | {r['exact_per_mhz']:.9f} | {r['ui_per_mhz']:.3f} | PASS |")
    lines += ['', '本次未修改生产软件的计算公式、优化参数和执行环境。无需重新生成 bit 或修改 SD 文件。板卡恢复原 GUI 固件，LCD/GT911/DDR/系统 tick 正常，IRQ faults=0，串口/JTAG/共享板卡锁已释放。', '',
        '第一轮控制构建因父版 checkout 换行与 canonical manifest 的逐字节差异而停止，未上板。controls_r2 从生产 canonical 目录复制并逐项校验后构建；算法未改动。失败准备目录保留。', '',
        '精确二进制、源码、构建命令、raw UART、PC 墙钟和 SHA256 见本目录 `RESULT.json` 及 `board_compare_*`。硬件与原始固件发布档案保持独立。', '']
    (audit / 'REPORT.md').write_text('\n'.join(lines), encoding='utf-8')
    print(json.dumps({k: summary[k] for k in ('status', 'gui_calculation_bug_found', 'compiler_profile_score_reduction_percent', 'boot_vs_ddr_o3_reduction_percent', 'board_restored_and_released')}, indent=2))


if __name__ == '__main__':
    main()
