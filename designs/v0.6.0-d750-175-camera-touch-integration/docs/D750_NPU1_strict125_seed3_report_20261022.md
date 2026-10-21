# D750 + NPU=1 严格 125 MHz 候选报告（2026-10-22）

## 结论

`npu125_strict_seed3` 是当前 NPU=1 整机候选中唯一完成完整 P&R 和多角 STA 的版本。报告给出 `Design Summary : All Constraints Met`，但该候选尚未生成 bitstream，也没有 FPGA 实板资格。因此不能把它称为已经上板运行的整机版本。

本轮允许在 175/150 MHz 无法收敛时先交付低频整机。基于当前证据，暂定 125 MHz 作为 NPU=1 的可实现候选频率；150 MHz 候选的 CPU 同域和 DDR 相关路径仍有明显负裕量，未继续盲扫。

## P&R/STA 证据

原始报告：

`experiments/npu125_strict_seed3/prj_tasks/pnr_1/report_timing/d750_b044_lcd_touch_integration.rtr`

关键结果：

| 时钟 | 约束 | P&R 估算 Fmax | 最差 slow setup slack | 状态 |
| --- | ---: | ---: | ---: | --- |
| `soc_clk_125` | 125 MHz | 131.6656 MHz | +0.405 ns | PASS |
| `ddrphy_sysclk` | 125 MHz | 131.4752 MHz | +0.394 ns | PASS |
| `npu_clk_50` | 50 MHz | 53.4731 MHz | +1.299 ns | PASS |
| `phy0_rxc` | 138.8889 MHz | 211.9093 MHz | +2.481 ns | PASS |

slow/fast setup、hold、recovery、removal 均通过。SD 时钟按 RTL 整数分频实际建模为 `sd_clk_31p25`，没有用 50 MHz 的虚假约束代替实际输出。

seed3 相比 seed5 消除了 DDR PHY 2 ps 违例；seed3 的 P&R 数据、约束和原始日志已归档在 `evidence/pds_npu125_strict_seed3/`，压缩报告为 `pnr_reports_seed3.tar.gz`。

## NPU 与功能仿真

当前 RTL 已经被 PDS 综合并保留 NPU 50 MHz PLL、PF26 核心、MMIO CDC 和共享 DMA。重新执行的 ModelSim endpoint 回归通过：

`NPU_ENDPOINT_PASS native_tensor channels=16 read_error=2 write_error=2 irq=1`

日志：`evidence/sim/modelsim_npu_endpoint_20261022j/run_from_pf26.log`，ModelSim `Errors: 0`；唯一警告是 `-novopt` 提示。

CPU+NPU+DDR 并发 testbench 已能完成编译，但仿真加载阶段仍引用旧的层级探针（`u_cpu`、`arb_choice`），与当前 RTL 层级不一致，尚未取得 `CPU_NPU_PASS`。该项标记为未通过，不能用 endpoint PASS 代替整机 PASS。

## bitstream 与实板

当前环境没有本机 `pds_shell.exe`，远端 SSH `xj_desktop@xiaojun.tail1d9244.ts.net` 本轮返回公钥认证失败。因此本轮没有生成或下载 bitstream，也没有申请/占用共享板卡锁，更没有修改 Flash 或 SD。

以下验收项目仍未完成：

- 125 MHz PLL 对应 bitstream 的生成与 SHA256；
- FPGA 实测 CPU/NPU 频率、Boot、DDR stress 和 NPU 计算；
- USB 摄像头 UDP→RGMII→DDR→HDMI 实物链路；
- YuNet 画框、LCD/GT911 触摸和 CPU+NPU+视频并发长稳运行；
- CoreMark/MHz、CoreMark/s 与已验证 175 MHz CPU-only 基线的实测比较。

已验证的独立 175 MHz CPU-only 结果仍保持为历史基线，不能外推为本 NPU=1 整机频率。

## 下一步

1. 恢复远端 PDS/JTAG 认证后，在同一 seed3 工程生成 bitstream，并核对 RTL、PLL、FDC、实现数据库和 bitstream 哈希。
2. 修正 `tb_cpu_npu.sv` 的层级探针，完成 CPU+NPU+共享 DMA 的 ModelSim PASS。
3. 仅在上述证据齐全后使用共享锁做易失 JTAG 上板，依次验证 Boot、DDR、NPU、HDMI、摄像头、LCD/触摸和长稳运行。
4. 125 MHz 整机闭环后，再以完整 STA 证据推动 150/175 MHz；不把降低约束或未配套 PLL 的报告当作频率提升。
