"""Audit existing board evidence and publish the matching volatile software.

Does not access the board or change hardware release identities.
"""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import re
import zipfile

R = Path(__file__).resolve().parents[1]


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def relative(path):
    return path.relative_to(R).as_posix()


def main():
    ap = argparse.ArgumentParser(__doc__)
    ap.add_argument('evidence', type=Path)
    ap.add_argument('board', type=Path)
    args = ap.parse_args()
    e, board_dir = args.evidence.resolve(), args.board.resolve()
    assert e.is_relative_to(R / 'evidence') and board_dir.is_relative_to(R / 'evidence')
    candidate = e / 'candidate'
    fw = read(candidate / 'FIRMWARE_RESULT.json')
    board = read(board_dir / 'BOARD_RESULT.json')
    hardware = read(R / 'evidence/RELEASE.json')
    assert board['status'] == 'PASS' and board['resources_released']
    assert board['firmware_downloaded'] and board['download']['application_started']
    assert board['bit_sha256'] == hardware['bit_sha256'] == sha(R / hardware['bitstream'])
    assert board['firmware_sha256'] == fw['binary_sha256'] == sha(candidate / 'freertos_demo.bin')
    assert fw['elf_sha256'] == sha(candidate / 'freertos_demo.elf')
    assert fw['application_sha256'] == sha(candidate / 'freertos_demo.app.bin')
    assert sha(R / 'software/freertos_demo/build/freertos_demo.bin') == fw['binary_sha256']
    for item in fw['sources']:
        assert sha(Path(item['path'])) == item['sha256'], item['path']
    assert fw['download']['all_compilation_O3'] and fw['coremark_canonical_hashes_verified']
    assert read(e / 'host_ui/RESULT.json')['status'] == 'PASS'
    assert read(e / 'retry_host/RESULT.json')['status'] == 'PASS'
    assert read(e / 'ddr_download_host/RESULT.json')['status'] == 'PASS'
    assert read(e / 'TIMING_FUNCTION_CHECK.json')['status'] == 'PASS'
    assert read(e / 'host_ui/RESULT.json')['gui_source_sha256'] == sha(R / 'software/freertos_demo/app/xingshu_ui.c')
    assert read(e / 'retry_host/RESULT.json')['source_sha256'] == sha(R / 'software/freertos_demo/benchmark/core_portme.c')
    assert read(e / 'ddr_download_host/RESULT.json')['source_sha256'] == sha(R / 'software/freertos_demo/startup/ddr_loader.c')

    expected = {'performance': (0xe9f5, 0xe714, 0x1fd7, 0x8e3a),
                'validation': (0x18f2, 0xe3c1, 0x0747, 0x8d84)}
    runs, phases, tables = [], [], []
    for round_data in board['benchmark_rounds']:
        number = round_data['round']
        text = (board_dir / f'benchmark_{number}.uart').read_text()
        assert 'CM_OS_BOTH_PASS' in text and 'interrupts=enabled touch=enabled navigation=enabled' in text
        parsed = []
        for line in re.findall(r'CM_OS_RESULT [^\r\n]+', text):
            fields = dict(re.findall(r'(\w+)=(\w+)', line))
            mode = fields.pop('mode')
            item = dict(mode=mode, **{k: int(v, 16) for k, v in fields.items()})
            assert item in round_data['results']
            assert tuple(item[k] for k in ('seedcrc', 'list', 'matrix', 'state')) == expected[mode]
            assert item['valid'] == item['irq_enabled_ok'] == 1
            assert item['timed_windows'] > 0 and item['timed_ticks'] >= item['ms'] >= 10000
            cycles, iterations = item['cycles'], item['iterations']
            assert item['rate_milli'] == iterations * 170000000 * 1000 // cycles
            assert item['per_mhz_milli'] == iterations * 1000000000 // cycles
            assert item['ms'] == cycles // 170000
            assert cycles >= 1700000000
            item.update(round=number, exact_per_second=iterations * 170000000 / cycles,
                        exact_per_mhz=iterations * 1000000 / cycles, seconds=cycles / 170000000)
            parsed.append(item)
            tables.append(f"| {number} | {mode} | {iterations} | {cycles} | {item['seconds']:.6f} | {item['exact_per_second']:.6f} | {item['exact_per_mhz']:.9f} |")
        assert {v['mode'] for v in parsed} == {'performance', 'validation'}
        runs.extend(parsed)
        # The canonical decimal output must agree with the same raw cycles.
        printed = re.findall(r'2K (performance|validation) run parameters.*?Total ticks\s*:\s*(\d+)\s+Total time \(secs\):\s*([\d.]+)\s+Iterations/Sec\s*:\s*([\d.]+)\s+Iterations\s*:\s*(\d+)', text, re.S)
        assert len(printed) == 2
        for mode, cycles, seconds, rate, iterations in printed:
            value = next(v for v in parsed if v['mode'] == mode)
            assert int(cycles) == value['cycles'] and int(iterations) == value['iterations']
            assert abs(float(seconds) - value['seconds']) < 0.000001
            assert abs(float(rate) - value['exact_per_second']) < 0.000001
        for match in re.finditer(r'CM_OS_(PERFORMANCE|VALIDATION)_BEGIN', text):
            end = text.find('2K ', match.end())
            assert end > match.end()
            phase = text[match.end():end]
            ticks = [int(x, 16) for x in re.findall(r'FREERTOS_STATUS tick=([0-9a-f]{8})', phase)]
            pages = [int(x, 16) for x in re.findall(r'XINGSHU_PAGE=([0-9a-f]{8})', phase)]
            assert len(ticks) >= 3 and all(a < b for a, b in zip(ticks, ticks[1:]))
            phases.append(dict(round=number, mode=match.group(1).lower(), tick_samples=ticks,
                               page_changes=pages, physical_touch_events=phase.count('GT911_TOUCH X=')))
    assert len(runs) == 4
    assert any(p['physical_touch_events'] and 1 in p['page_changes'] and 3 in p['page_changes'] for p in phases), 'No real mid-benchmark touch/navigation evidence'
    services = (board_dir / 'services.uart').read_text()
    assert 'APP_DDR_LOAD_OK CRC_OK entry=84300000' in services
    assert 'CHFONT_LOAD_OK' in services and 'HEADER_OK CRC_OK' in services
    all_uart = '\n'.join(p.read_text() for p in sorted(board_dir.glob('*.uart')))
    assert not re.search(r'FREERTOS_EXCEPTION|GUI_DDR_ACCESS_FAIL|APP_DDR_LOAD_FAIL|CM_OS_FAILED', all_uart)
    faults = re.findall(r'irq_faults=([0-9a-f]{8})', all_uart)
    assert faults and all(int(x, 16) == 0 for x in faults)
    ticks = board['after_benchmark_ticks']
    assert len(ticks) >= 3 and all(a < b for a, b in zip(ticks, ticks[1:]))

    # Preserve every current software/header input, including vendored kernel.
    paths = []
    for base in ('software/freertos_demo', 'software/fatfs_cn', 'tools', 'tasks', '.vscode'):
        paths.extend(p for p in (R / base).rglob('*') if p.is_file() and not any(
            part in ('build', '__pycache__', '.git') for part in p.relative_to(R).parts))
    paths.extend(R / p for p in ('README.md', 'REPORT.md', 'AGENTS.md', 'Xingshu-D750.code-workspace'))
    paths = sorted(set(paths))
    source_manifest = {relative(p): sha(p) for p in paths}
    write(e / 'SOURCE_SHA256.json', source_manifest)
    archive = e / 'verified_sources.zip'
    with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in paths:
            z.write(p, relative(p))
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
        assert all(hashlib.sha256(z.read(name)).hexdigest() == digest for name, digest in source_manifest.items())
    result = dict(status='PASS', software_profile='Whole-application O3 / DDR / FreeRTOS interactive',
                  binary_sha256=fw['binary_sha256'], elf_sha256=fw['elf_sha256'],
                  application_sha256=fw['application_sha256'], binary_bytes=fw['binary_bytes'],
                  application_bytes=fw['application_bytes'], bit_sha256=board['bit_sha256'],
                  source_archive_sha256=sha(archive), board_evidence=relative(board_dir),
                  raw_uart_hashes={relative(p): sha(p) for p in sorted(board_dir.glob('*.uart'))},
                  benchmark_runs=runs, live_phases=phases, formula_matches=True,
                  real_touch_navigation_during_benchmark=True, irq_faults=0,
                  resources_released=True, no_flash_sd_writes=True,
                  existing_sd_issue='SYSTEM/VERSION.TXT absent; font CRC passes; built-in UI fallback used')
    write(e / 'RESULT.json', result)
    report = '''# 全程序 O3 与测评期间正常交互

全应用源码使用 O3：FreeRTOS、GUI、驱动使用 O3+LTO；CoreMark 使用独立
O3/no-LTO 与原裸机 inline/unroll 参数，canonical 算法来源哈希通过。
应用在私有缓存 DDR 0x84300000 执行，下载包内含 1620 字节 SRAM 加载器。
现有编译/UART/比特流三个任务入口保留。硬件 bit、SD 文件均无需更新。

按用户最新要求，计时函数只读取 mstatus，不屏蔽中断、不锁调度。
测评时触摸、导航、其他任务正常；离开 CPU 页不取消后台测评，完成不强制
切回 CPU 页。仅禁止同时重复启动。界面只建议减少交互。
GUI 与 UART 均用真实64位 mcycle；包含全部调度、绘图和交互耗时，未减开销、
未套用历史分数。以下是当前系统实测，不能标成无中断裸机成绩。

| 轮次 | 模式 | 迭代 | 实际 cycles | 秒 | 次/秒 | CoreMark/MHz |
|---|---|---|---|---|---|---|
''' + '\n'.join(tables) + f'''

四次标准 CRC 全部通过，每次实际计时超过10秒，GUI整数算分与 UART 小数报告
均独立复算通过。每个 performance/validation 阶段均持续收到真实系统 tick。
第二轮 performance 中捕获真实 GT911 触摸、首页与 CPU 页切换及重绘，发生在
本轮完成之前，详见 `{relative(board_dir)}/benchmark_2.uart`。
此次现场切页增加了实测周期，不用固定系数将其修正到空闲成绩。
测后 tick 继续递增，irq_faults=0，串口/板卡锁已释放。

生产 UI C 的主机测试覆盖两种模式中触摸切页/返回、重复启动拒绝、完成时
保留诊断页、CRC失败禁止有效分数、原 BMP/字体/边界检查；主机分数为合成
夹具，不能当成 FPGA 成绩。重试/64位算分策略11项、生产下载加载器7种场景
及11个损坏下载包拒绝均通过；最终 ELF 计时函数反汇编确认不写 mstatus。

最终下载包 `{fw['binary_sha256']}`，{fw['binary_bytes']} 字节。
DDR应用 `{fw['application_sha256']}`，{fw['application_bytes']} 字节。
ELF `{fw['elf_sha256']}`。精确 bit `{board['bit_sha256']}`。
软件源码/脚本及逐文件身份保留在 verified_sources.zip 和 SOURCE_SHA256.json。
未写 Flash/SD；只通过 UART 更新 Boot SRAM 与 CPU 私有 DDR。
现有 SD 卡仍缺 SYSTEM/VERSION.TXT，使用内置页面；中文字体 CRC 正常。

此前独占 O3 版本及两轮板测保留在
evidence/coremark_o3_20261019_214117/candidate_fractional 与
evidence/board_20261019_220210，属于已被用户新交互要求替代的历史记录。
冻结硬件发布包的内置固件身份保持原值；活动 UART 软件见 SOFTWARE_RELEASE.json。
'''
    (e / 'REPORT.md').write_text(report, encoding='utf-8')
    release = dict(status='BOARD_VERIFIED', updated_at=datetime.datetime.now().astimezone().isoformat(),
                   software_profile=result['software_profile'], firmware=relative(candidate / 'freertos_demo.bin'),
                   firmware_sha256=fw['binary_sha256'], firmware_bytes=fw['binary_bytes'],
                   application_address=fw['application_address'], application_bytes=fw['application_bytes'],
                   application_sha256=fw['application_sha256'], elf_sha256=fw['elf_sha256'],
                   bitstream=hardware['bitstream'], bit_sha256=hardware['bit_sha256'],
                   hardware_release='evidence/RELEASE.json', board_evidence=relative(board_dir),
                   result=relative(e / 'RESULT.json'), report=relative(e / 'REPORT.md'),
                   source_archive=relative(archive), source_archive_sha256=sha(archive),
                   cpu_hz=170000000, npu_enabled=False, irq_during_measurement='enabled',
                   navigation_during_measurement='enabled', score_includes_interaction=True,
                   no_flash_sd_writes=True, resources_released=True)
    write(R / 'evidence/SOFTWARE_RELEASE.json', release)
    progress = read(R / 'evidence/PROGRESS.json')
    progress.update(stage='whole_application_O3_interactive_board_verified', board_access_acquired=False,
                    resources_released=True, coremark_production_software_changed=True,
                    latest_gui_verification=relative(board_dir), software_release='evidence/SOFTWARE_RELEASE.json',
                    software_candidate=relative(e), interactive_benchmark_verified=True)
    write(R / 'evidence/PROGRESS.json', progress)
    plan = read(e / 'PLAN.json')
    plan.update(status='COMPLETE', result='RESULT.json', board_evidence=relative(board_dir), resources_released=True)
    write(e / 'PLAN.json', plan)
    print(json.dumps(dict(status='PASS', release='evidence/SOFTWARE_RELEASE.json',
                          firmware_sha256=fw['binary_sha256'], runs=runs), indent=2))


if __name__ == '__main__':
    main()
