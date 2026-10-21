# D750 v0.4 基线复现与 L2 / Fmax 分析（2026-10-19）

本轮在 Rubber 完成 Git 同步、源码补齐、发布内容审计、ModelSim 复现及共享 FPGA 实板复测。开发基线始终是 `designs/v0.4.0-d750-d715-cpu170`。没有修改 CPU/L2 RTL、历史 bitstream/evidence、C09、v0.5 或 LCD/触摸屏接口。

下一阶段的证据驱动路线见[突破计划](../../research/d750-breakthrough-plan-20261019.md)；next-line 地址局部性分析见[evidence/nextline/RESULT.json](evidence/nextline/RESULT.json)。

最新补充：`real175-seed2-decon0-route-h20-10` 已完成真实 175 MHz PLL、完整 P&R/多角 STA 和一次上电后的 FPGA 实板复测。板上独立 QPC 计数为 **174.994197–175.035016 MHz**，中值 **175.014607 MHz**；DDR stress 和 10000 次 CoreMark 均通过，详情见[175 MHz 实板记录](evidence/fmax_20261020/REAL175_BOARD_RETEST_20261021.md)。seed9 的 170 MHz 和 next-line 诊断仍作为历史对照保留；L2 hit rate 仍为 22.4576%/18.3036%。

## 175 MHz 候选定版与实板验证（2026-10-21）

当前定版候选为 `real175-seed2-decon0-route-h20-10`，P&R 175 MHz setup slack 为 CPU `+84 ps`、全局最小 setup/hold `+15/+8 ps`，估算 Fmax `177.611 MHz`，多角 STA 为 `All Constraints Met`。其 PLL 参数为 `125 / 5 × 42 / 6 = 175 MHz`，对应 bitstream SHA256 为 `3ed5eb78f6299e6759d26742ea4a6b84cdc6d808a352cdbb091a0aca0f078ac3`。

板卡上电后，同一 bitstream 的 CPU 频率实测为 `174.994197–175.035016 MHz`，中值 `175.014607 MHz`。私有 DDR `0x84000000` 的 10000 次 CoreMark 为 performance `5.351276755 CoreMark/MHz`（`1,868,712,918` cycles，CRC `e9f5/e714/1fd7/8e3a/988c`）和 validation `5.325321794 CoreMark/MHz`（`1,877,820,794` cycles，CRC `18f2/e3c1/0747/8d84/d1af`）；DDR stress 在 `0x86000000` 的 4×1 MiB 测试全部通过。与 170 MHz 基线相比，每 MHz 得分、周期和 CRC 保持一致，CoreMark/s 理论提升约 `2.81%`。

配置后的 10 次 Boot smoke 观察到 `CM_DONE`，但低于 CoreMark 的 10 秒有效时长，故不作为有效成绩；10000 次 DDR runs 才是本次功能和性能证据。本次只完成一次上电后的成功易失加载，尚未采集多次独立断电重启，因此当前定性为 **175 MHz board-validated candidate（单次上电）**，不宣称长期稳定性或官方提交。完整原始日志和结构化 JSON 见[实板复测目录](evidence/fmax_20261020/real175-board-retest-20261021/)。

## Git 与归档边界

| 引用 | 同步后的提交 |
|---|---|
| GitHub main（最新读取） | `5f7975fd9ab700bcb52627cb231813386a6dfd10` |
| GitHub main 中的 D750 v0.4 合并祖先 | `3f26178772e2a4d2e0fa78c1288b2aae778aaba1` |
| GitHub d750-release | `89e824e27698325afe5d637d88cdbc143a571e9d` |
| feat/d750-l2-fmax 的 CPU 基线父提交 | `3f26178772e2a4d2e0fa78c1288b2aae778aaba1` |
| feat/d750-l2-fmax（本地与远端） | `ee5703cf8334a228cf28c8d3fdc39d19d693a002` |
| Rubber 本地 main | `c89dfba7ea3b64b987536868d2ca85635e7909a8` |
| Rubber 合并前 main | `51df1f08a6d7890e16c7dbfdae20df82d8202517` |

本地 main 使用普通 merge 接入已合并的远端 main，11 个 LCD 提交全部仍为其祖先；现在领先 origin/main 12 个提交（11 个原提交加本地 merge），未推送 main。LCD 目录合并前后 Git tree 均为 `89cf147cb864743b1c75a9724b25d9bfe7369f41`。未重复执行 GitHub 合并。

修复了 157 个缺失对象，开发工作树完整检出 D750 的 **630 个受控文件**，包括 RTL/IP/约束/PDS/固件源码/复现脚本/归档/bitstream。D750 历史可达对象检查缺失数为 0。GitHub main、队友分支、开发基线的 D750 子树均为：

```text
ca42ee54432b6a127ecfe369476fb6792be31e78
```

本目录是开发分支新增的实验记录；它不改变上述冻结子树。`A:/PDS-D750-verify` 和 `A:/PDS-D750-merge-tmp` 未做 checkout/reset/clean/删除。运行输出位于 `A:/PDS-D750-lab-20261019`，不写回发布目录。

## 验证结果与口径

| 项目 | 原版证据 | 本次实际执行 |
|---|---|---|
| 发布检查脚本 | 声明 PASS | `verify_release.py` PASS；另补全量清单审计，见下述已确认缺陷 |
| Git 文件树 | 队友冻结版 | 630 文件完整；相同 D750 tree；0 缺失对象 |
| ModelSim CPU/L1/L2/CoreMark | 10 iterations，AXI 内存模型 | 两种模式的 CRC、cycles、全部原缓存计数逐项相同 |
| DDR 仿真 | 行为 AXI DDR | 已复现；未运行物理 DDR PHY/门级仿真 |
| PDS 2025.2 build 211867 | 已完成 P&R、170 MHz 多角 STA | 另有 `real175-seed2-decon0-route-h20-10` 完成 175 MHz 目标约束下的完整 P&R/多角 STA；冻结 170 MHz 数据仍作为历史基线 |
| 实板配置与 CPU Boot | 已验证 D750 bit | 使用同一 bit 易失配置成功，CPU 初始化程序输出 CM_DONE |
| 实板 DDR stress | 1 MiB，4 patterns/rounds | 四轮通过，65536 次 L2 maintenance |
| 实板 CoreMark | performance 5.351274493；validation 5.325321794 | performance **5.351276775**；validation **5.325321794** |

PDS 工程源文件和 Tcl 带原机绝对路径及 `../../soc/...` 相对路径，BOOT_INIT_FILE 还指向原 D005 路径。打开独立副本时已迁移工程引用。对最小实现归档尝试重新 `report_timing` 时，PDS 返回 `pnr_1/report_timing is disabled`，即使显式指定冻结 ADF 也未启动分析。因此 **成功打开不等于本次重新时序收敛**；不能用旧报告冒充本次 P&R。下一轮完整构建应从冻结源 ZIP 重建独立工程、修正 boot 初始化路径，再执行完整 synth/place/route/STA。日志在 [PDS 打开记录](evidence/pds-open.log) 和 [STA 尝试记录](evidence/pds-timing.log)。

### SHA256 清单的真实问题

原 `verify_release.py` 实际只检查 bit 哈希及结果字段，没有遍历 `SHA256SUMS.json`。本次发现清单末尾多出字面量 `\n`，标准 JSON 解析会失败。读取 JSON 主体后对 **629 条**清单逐项审计：

- 242 项与 Git blob 字节哈希完全一致。
- 331 项可由 `frozen_source.zip` 中哈希相同的原文件证明，仅换行符转换不同。
- 52 项通过原 CRLF 字节还原匹配。
- 4 份 UART 原记录包含混合换行，从队友原证据目录只读取回后匹配原哈希，规范化后与 Git 内容一致。

因此严格“逐文件字节 SHA256 全部通过”为 **false**；排除换行符转换后，内容一致性通过，无法解释的差异为 **0**。没有改写旧清单或旧证据掩盖此问题。工具 [verify_baseline.py](tools/verify_baseline.py) 明确分别报告这两类结论；[审计结果](evidence/verification-final.json) 可直接复核。

关键不可变文件 SHA256：

| 文件 | SHA256 |
|---|---|
| D750 sbit | `89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed` |
| frozen_source.zip | `3f7a671b126313c35f8e111bfc0451d4c8cb2e824611dc7813242deb4d6ee711` |
| frozen_project.zip | `04034595130b5bf62f593137bad4e5c62a1d09b15ce25620eab2cbf113bdea86` |

### 复现输入补全

发布包缺少原 runner 引用的 `axi_memory_port.sv`、10 次迭代仿真固件；归档的 `run/tb_d2el.sv` 也不是最终成功 run2 的 testbench（缺少统计 MMIO 写入的高字节处理）。本次从队友原路径 `E:/PDS_CPU/evidence/D750_D715_HOLD_MARGIN_100_50/cache_sim` 只读取回 inputs，验证其 SHA256 与发布 `CACHE_HIT_RATE_RESULT.json` 一致，放入本实验的 `inputs/`。生产 RTL 从原冻结 ZIP 读取，并逐文件核对原 SHA256。新 runner 不再依赖原 E 盘工作目录。

`INPUTS_SHA256.json` 覆盖补充输入。10 次仿真打印“Must execute for at least 10 secs”是短测时长检查，原成功日志同样如此；本次通过标准是 CRC/周期/缓存统计匹配，未称其为有效的 CoreMark 长测成绩。

## 本次实板 CoreMark 复核

2026-10-19 通过既有 SSH 到 xiaojun，取得使用权后，全程使用既有 `volatile_board_access.lock` 与独占 UART COM7、921600 8N1。配置前无其他 downloader。仅 JTAG 易失配置和 UART SRAM/DDR 下载，**Flash/SD 写入均为 false**；完成后恢复初始 SRAM 程序并释放锁。远端输出独立保存在 `E:/PDS_CPU/experiments/d750_baseline_20261019_1138/D750_D715_HOLD_MARGIN_100_50`。

独立 Windows QPC/UART 频率见证为 **170.205910–170.246974 MHz**，中值 **170.226442 MHz**。周期计数跨越 32 位，使用 64 位计时。CoreMark 在私有 DDR `0x84000000` 执行，`ITERATIONS=10000`，`TOTAL_DATA_SIZE=2000`，三个算法分配各 666 bytes。两组运行时间均超过 10 秒。

| 模式 | 原版 cycles | 本次 cycles | 本次 CoreMark/MHz | 本次见证时长 | 主机测量时长 |
|---|---:|---:|---:|---:|---:|
| performance | 1,868,713,708 | 1,868,712,911 | 5.351276775 | 10.977806298 s | 10.9940500 s |
| validation | 1,877,820,794 | 1,877,820,794 | 5.325321794 | 11.031310812 s | 11.0440178 s |

计算公式为 `10000 × 10^6 / cycles`。performance 比原记录少 797 cycles，变化约 0.000043%；validation 完全一致。此微小差异不作为优化成果。`retired_wider_bracket` 与 cycle CSR 的采样窗口不同，继续不报告 IPC。

| 模式 | seed / list / matrix / state / final CRC |
|---|---|
| performance | `e9f5 / e714 / 1fd7 / 8e3a / 988c` |
| validation | `18f2 / e3c1 / 0747 / 8d84 / d1af` |

以上均匹配原 native oracle。上游 CoreMark commit 为 `1f483d5b8316753a742cbf5590caf5bd0a4e4777`；工具链 xPack GCC **15.2.0**，`rv32im_zicsr_zifencei / ilp32`，`-O3 -finline-functions -finline-limit=1000 -funroll-loops -funroll-all-loops`，无链接 relaxation；完整命令仍在原 `BUILD.json`。本次重新核对远端编译器文件 SHA256 为 `9fd3aecdd6ae127a5545709f44f8f154b4a39898b021fe87d2991947b0a235c5`。本次复测执行原固件，未重新编译固件。

| 模式 | coremark.bin SHA256 | launch.bin SHA256 |
|---|---|---|
| performance | `150b57c720b909b91c5bec052d6d6ee9073cb0a37db2254b16099383bd5ccfe5` | `051d2c6f6dc7d74c50cacd702385ed648599c060a4006fadd6c44ec2b7b8edf0` |
| validation | `c3c9df3f30d02ecf01dc744bae63892107db6f5c43f6991452f0aea0bfd200e2` | `141300e8296b97ce91d9293a1ef857bca3e17fdd6275cec57941ae65c5e4384d` |

实板 [总结果](evidence/board/REPRODUCTION_RESULT.json)、[CoreMark](evidence/board/COREMARK_RESULT.json)、[频率](evidence/board/clock_board/RESULT.json)、[DDR stress](evidence/board/stress_board_r2/RESULT.json) 均为本次新生成记录。`official_submission=false`。

## L2：低命中率并不意味着高优化收益

本次 ModelSim 2020.4 原样复现结果：

| 10 次迭代模式 | cycles | L1I access / miss | L1D load access / miss | L2 hit / miss | L2 命中率 |
|---|---:|---:|---:|---:|---:|
| performance | 1,943,432 | 1,470,008 / 471 | 517,203 / 8 | 106 / 366 | 22.45763% |
| validation | 1,953,134 | 1,472,456 / 446 | 523,019 / 8 | 82 / 366 | 18.30357% |

L1 已吸收绝大多数访问；L2 比例的分母只有 472/448 次 line lookup，并非 CPU 的所有 load/store。L1D 计数只覆盖 load。两组 DDR read 均为 366、DDR write 均为 0。

仅在实验 testbench 加观察计数器，未修改生产 RTL。对照组周期数保持完全一致。计时窗口内 366 次 miss 均落在 **366 个不同的 32-byte line**，没有重复 miss，涉及 11712 bytes。这支持首触达/短测冷启动主导的解释，未发现该窗口内容量或冲突导致的重复 miss；不能据此断言所有地址在计时窗口之前从未访问。

| 测量（L2 core req 握手→rsp 握手） | performance | validation |
|---|---:|---:|
| hit latency | 5 cycles（106 次） | 5 cycles（82 次） |
| miss latency | 26 cycles（366 次） | 26 cycles（366 次） |
| 模型 miss 相对 hit 增量 | 21 cycles | 21 cycles |
| L2 busy 累计 | 10046 cycles | 9926 cycles |
| I 口读事务未完成周期 | 15026 | 14618 |
| D 口读事务未完成周期 | 740 | 740 |

L2 busy 约占窗口 0.51%；端口 pending 是等待占用指标，CPU 可同时执行其他工作，不能直接称为 CPU 全流水线 stall。统计 MMIO 与 CSR 的窗口边界相差约 196 cycles，也不能混用分母声称精确 stall 比例。

再做内存模型敏感性实验：仅将 DDR 地址区间的首拍等待由 2 改为 12 cycles，保持 RTL、固件、其他地址延迟不变。CRC 均通过，miss latency 从 26 变为 36：

| 模式 | +10 DDR cycles 后总 cycles | CPU cycles 增量 | 增幅 |
|---|---:|---:|---:|
| performance | 1,946,314 | 2882 | 0.14829% |
| validation | 1,956,091 | 2957 | 0.15140% |

366 次 miss 的额外服务时间是 3660 cycles，只有部分显露为程序延迟，说明存在重叠。按当前模型把所有 miss 假设变成 hit，事务延迟预算为 `366×21=7686 cycles`，约总周期 0.40%；这不是已经实现的性能收益，也不是物理 DDR 上的 miss penalty。10000 次实板长测会进一步摊薄冷启动成本。现有证据不支持优先扩大 L2、增加 way 或为了命中率改流水线。

原始新增计数和模型实验见 [L2 分析结果](evidence/l2_analysis/RESULT.json)；全部派生修改只在实验输出目录的 testbench/内存模型中。

## Fmax：先处理布线与旁路/JALR 路径

冻结 P&R 报告的 CPU slow setup 是 **+0.010 ns**；全局最差 **+0.006 ns** 属于 DDR PHY 跨时钟路径，两者必须区分。原多角 12 组 summary 全部通过，TNS/THS=0；hold 最小 +0.021 ns。配置仍为 normal、seed 5、strategy 0、fanout guide 64、NPU=0，D750 hold 目标 100/50 ps；未新增 STA 例外。

CPU 最差路径：

```text
d2el_late_adder_0_lo_q[1]
 → late0_IntAluPlugin_logic_wb_payload
 → lane0_IntFormatPlugin_logic_stages_1_raw
 → execute_ctrl2_up_integer_RS1_lane1 / early1_SRC1
 → d2el_jalr_target_q_1 carry chain
 → N15985.eq_6/gateop_perm/I1
```

共有 **13 级逻辑**，data delay **5.258 ns**，其中 logic **2.010 ns（38.2%）**、route **3.248 ns（61.8%）**，clock skew **−0.058 ns**。冻结报告的 CPU estimated frequency 是 **170.2895 MHz**，不构成 180 MHz 证明。

170→180 MHz 周期缩短约 0.3268 ns，扣除现有 10 ps 余量，最差路径至少需追回约 **0.3168 ns**。还存在共享 soc_clk 域的 SD 路径 +0.026 ns、DivPlugin→adder chunk +0.041 ns、SRC2→shift partial +0.053 ns；只修第一条仍不足以收敛 180 MHz。

下一轮优先级：

1. **P0：保持可复现输入。** 使用本目录补齐的模型/固件和严格区分换行符的审计工具。完整 PDS 重建须在独立实验目录修正输入路径；冻结 ZIP、bit 与证据继续不动。
2. **P1：做 Fmax 可行性实验。** 先围绕 late-ALU/旁路/RS1/JALR 的布局局部性、拥塞和高扇出做有限 seed/placement 对照，同时跟踪 SD、除法旁路、移位路径和 DDR PHY 的 6 ps 边界。只做分析和约束实验的方案准备；RTL 流水线重构须待这些结果支持后再决定。
3. **P2：L2 先补工作负载证据。** 在更长仿真、大于 L1 的工作集及可校准 DDR 延迟下统计 warm/cold、重复 miss、dirty eviction、背压和 CPU 可见等待。CoreMark 当前低 L2 命中率不是容量不足的充分证据。

180 MHz 或更高只能在新候选完整 synth/place/route、多角 setup/hold/CDC 检查以及实板复测全部通过后宣称成功。本轮没有产生新的高频 RTL/bitstream。

## 复现命令

在开发工作树执行；`D750_OUTPUT` 必须指向新的独立实验目录：

```powershell
D:\Anaconda\python.exe experiments/d750-baseline-20261019/tools/verify_baseline.py
$env:D750_MODELSIM = 'A:/modletech64_2020.4/win64'
$env:D750_OUTPUT = 'A:/PDS-D750-reproduce-new'
D:\Anaconda\python.exe experiments/d750-baseline-20261019/tools/run_baseline.py
D:\Anaconda\python.exe experiments/d750-baseline-20261019/tools/run_l2_analysis.py
```

基线 runner 并行执行 performance/validation；分析 runner 并行执行四种模式/延迟组合。两者拒绝覆盖已有同名输出目录。ModelSim 仿真时间刻度为 5 ns，性能结论使用周期数；它不表示验证了 200 MHz 物理时序。

板卡复测仅在重新获得共享板卡使用权后，在原远端 Windows 主机运行：

```powershell
py -3 board_reproduce.py --output E:/PDS_CPU/experiments/d750_baseline_NEW
```

该脚本使用原证据目录的已验证固件、板级脚本和原共享锁，建立全新输出目录，校验 bit/源/数据库哈希，执行易失配置、CPU Boot、频率、CoreMark 和 stress；finally 恢复初始化程序。任何占用或哈希错误都停止。原板级脚本只作为复核参考保存在 `tools/original_board/`。
