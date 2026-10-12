from pathlib import Path
import json,hashlib,datetime
r=Path(__file__).resolve().parent.parent;p=r/'board_r1'
def read(f):return json.loads(f.read_text())
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
source=read(r/'source_sha256.json')
bad=[f for f,h in source.items() if sha(r/f)!=h];assert not bad,bad
q=read(r/'CURRENT_QUALIFICATION.json');assert sha(Path(q['bitstream']['path']))==q['bitstream']['sha256']
assert read(p/'SUITE_RESULT.json')['passed']
for i in range(3):
 assert read(p/f'repeat_{i}/RESULT.json')['passed']
 for f in ['APP','L2_MAINT_DIAG','RELIABILITY','CACHE','BENEFIT']:assert read(p/f'repeat_{i}/{f}.json')['passed']
for tag in ['program_0','program_1','program_2','program_final']:
 v=read(p/tag/'RESULT.json');assert v['program_pass'] and v['boot_ready'] and v['ddr_app_pass'];assert v['bit_sha256']==q['bitstream']['sha256']
benefit=read(p/'standard_benefit_build/RESULT.json');assert benefit['passed'] and len(benefit['repetitions'])==3
sd=read(p/'sd_extended_build/RESULT.json');assert sd['passed'] and len(sd['tests'])==12
result=dict(passed=True,completed_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),bitstream=q['bitstream'],source_files_verified=len(source),suite_repetitions=3,sd_auto_boot_passes=4,reliability_checks=135208*3,sd_extended_tests=12,benefit=benefit,coremark_measured=False,flash_written=False,sd_written=False,final_state='R17 volatile FPGA configuration; stock BRAM boot; SD APP emitted DDR_APP_PASS',scope='Bounded functional board suite; not exhaustive coverage, power-cycle qualification, thermal/voltage stress or CoreMark qualification')
(p/'BOARD_RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
q.update(board_verified=True,board_evidence='board_r1/BOARD_RESULT.json',board_suite_repetitions=3,board_qualification_scope=result['scope'])
(r/'CURRENT_QUALIFICATION.json').write_text(json.dumps(q,indent=2)+'\n')
report='''# R17 标准 L2 SoC 上板验证报告

本轮验证通过。冻结的 R17 RTL 与约束未修改，源文件哈希复核一致；COM7，921600 baud，PG2L200H，采用共享板卡访问锁。仅 JTAG 易失配置和 RAM 程序下载，未写 Flash、未写 SD 卡。

## 版本及物理结果

- 工程：`S30_L2_R17_COMBINED.pds`。
- bit：`prj_tasks/pnr_1/generate_bitstream/colorbar2hdmi_ddr_test.sbit`，9,188,552 字节。
- SHA256：`91679660ef6d7532032f690b5659015655c44efabadfd5897ce7a819d8a3b230`。
- SoC 200MHz；P&R 为 normal、seed 4。当前工具不接受 performance，不能把本结果标为 performance。
- 布局布线全部 94 条时序汇总行通过；soc slow setup WNS +0.008ns，最小 soc hold WNS +0.042ns。裕度仍小，不能由有限上板测试推导额外电压温度裕度。
- 物理 LUT 25,827（包括常量/旁路/存储类别），FF 25,689；DRM36K 142 + DRM18K 6，容量折合 145 个 36K；物理 DRM 网格 147/415。口径见 PHYSICAL_RESULTS.json。
- 此前 11 组仿真通过，见 SIM_REPORT_R17.md；本报告新增实板证据。

## 实板测试

| 项目 | 结果与覆盖 |
|---|---|
| 重新配置后 SD 自动启动 | 主测试三次 + 最终恢复一次，均出现 SD_BOOT_OK 和 DDR_APP_PASS |
| UART 大程序 | 三次下载并执行；载荷 132,020 字节，内存 148,404 字节，超过 boot BRAM；128KiB 数据校验通过 |
| UART 负向协议 | 错误头 CRC、非法目标地址、未完整传输即执行、乱序块、错误包 CRC、整镜像 CRC 均拒绝；随后正确镜像恢复成功 |
| UART 重传/恢复 | 每个应用重复首块可接受；BREAK/PING/HALT/WRITE/RUN 恢复路径反复通过 |
| 标准 L2 维护 | 全量 flush、逐行 clean/invalidate、DDR 及 L2 数据校验三轮通过 |
| 内存可靠性 | 每轮四个 epoch、135,208 次检查，三轮合计 405,624 次；覆盖私有/共享窗口、字节/半字、边界、驱逐写回及代码修改/FENCE.I |
| 缓存工作集 | 1/8/32/128KiB 工作集的写入、维护和重复读三轮通过 |
| SD FIFO | 9 扇区分批读取并重读逐字比较，三轮通过 |
| SD DMA 对齐 | 1 扇区，目标 0x97020000，三轮通过 |
| SD DMA 非32B对齐 | 8 扇区，目标 0x97020004，三轮通过；仍满足4字节对齐 |
| SD DMA 分批 | 9 扇区按8+1分批，目标 0x9702001c，三轮通过 |

DMA 逐字对比 FIFO 参考内容，写前将目标填为参考数据的反码，检查前后保护区不被破坏。通过共享非缓存窗口验证，不意味着硬件实现了缓存一致性 snoop。全程仅读取 SD 现有扇区，SD 自动启动使用卡上已有 APP.XBI，无需读卡器。

## 标准 L2 复用收益

旧 BENEFIT.XBI 假定“维护无关单行会清空整个旧 L2”，该假定不适用于本版；其 PASS 仅计入数据正确性，不作为收益证据。

新增 standard_benefit_build：数据32KiB，先预热，再用独立24KiB缓冲区驱逐16KiB L1 DCache。冷热两组均执行1024次逐行失效，冷组针对数据区，暖组针对未访问区域；维护在计时区间之外。每轮8个样本，三轮共24个样本；所有校验和均为 1e321000，退休指令括号计数均为32,782。

| 重复 | 冷读周期中位数 | 暖读周期中位数 | 冷/暖 |
|---|---:|---:|---:|
'''
for v in benefit['repetitions']:report+=f"| {v['repetition']+1} | {v['cold_median']} | {v['warm_median']} | {v['speedup']:.4f}× |\n"
report+='''
约3.30×是本受控读取负载的复用收益，包含实际处理器/互连开销；未在实板直接采集逐级命中计数，不能称为精确L2命中延迟或等同CoreMark/整体应用加速，也不是关闭L2的另一套设计对照。

## 证据与边界

- board_r1/BOARD_RESULT.json：汇总；EVIDENCE_SHA256.json：本轮证据哈希。
- program_0/1/2、program_final：JTAG命令日志、bit哈希与原始启动串口。
- repeat_0/1/2：各应用原始串口、镜像元数据与协议事务。
- standard_benefit_build：新收益测试的源码、构建命令、镜像、24个样本。
- sd_extended_build：SD扩展测试源码、镜像与12次实板记录；沿用已审查的只读诊断逻辑，DMA目标调整到0x97020000以避开视频区及运行程序。

本次属于有界功能验证，不代表穷举所有替换/异常组合、长时间老化、掉电重启或温压扫描。CoreMark未重测，不能据本报告声明CoreMark/MHz达标。最终板上保留本R17，重新配置后已由原始BRAM boot从SD启动并输出DDR_APP_PASS。没有修改正式RTL，也未执行Git发布。
'''
(r/'BOARD_REPORT.md').write_text(report,encoding='utf-8')
manifest={str(f.relative_to(r)):sha(f) for f in p.rglob('*') if f.is_file() and f.name!='EVIDENCE_SHA256.json' and '__pycache__' not in f.parts}
manifest['BOARD_REPORT.md']=sha(r/'BOARD_REPORT.md');manifest['CURRENT_QUALIFICATION.json']=sha(r/'CURRENT_QUALIFICATION.json')
(p/'EVIDENCE_SHA256.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(json.dumps(dict(passed=True,source_files_verified=len(source),evidence_files=len(manifest))))
