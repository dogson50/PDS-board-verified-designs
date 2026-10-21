# D750 NPU=1 整合候选收尾报告（2026-10-22）

## 结论

在允许整合版降频的前提下，当前冻结候选为 `npu125_strict_seed3`。它使用真实 `cpu125_pll`（CPU/SoC 125 MHz）、NPU 50 MHz、DDR/参考时钟 125 MHz 关系，完成了 PDS 综合、布局布线、Slow/Fast 多角 STA 和 bitstream 生成。

这是一版可复现的整合候选，不是已经完成整机上板验收的版本。175 MHz D750 CPU-only 实板成果仍保留在原分支/归档中；NPU、B044 视频、HDMI、LCD/GT911 组合后资源和布线成为主要瓶颈，因此不能把 CPU-only 的 175 MHz 频率直接套到本整合顶层。

## PDS 与 bitstream 证据

候选工程：`experiments/npu125_strict_seed3/D750_LCD_TOUCH_NPU125_STRICT_SEED3.pds`。

完整多角报告 `evidence/pds_npu125_strict_seed3/d750_b044_lcd_touch_integration.rtr` 的关键结果：

| 时钟 | 约束频率 | PDS 估算频率 | 最差 Setup WNS | 结论 |
|---|---:|---:|---:|---|
| `ref_clk` | 125 MHz | 147.6669 MHz | +1.228 ns | 通过 |
| `soc_clk_125` | 125 MHz | 131.6656 MHz | +0.405 ns | 通过 |
| `phy0_rxc` | 138.8889 MHz | 211.9093 MHz | +2.481 ns | 通过 |

报告的 `Design Summary : All Constraints Met`，Slow/Fast Setup、Hold、Recovery、DDR/CDC 约束均无 failing endpoint。SD generated clock 按实际整数分频识别为 `sd_clk_31p25`，没有继续使用旧的 50 MHz 虚构时钟模型。

bitstream 已由同一个 routed ADF 生成：

- `evidence/pds_npu125_strict_seed3/d750_b044_lcd_touch_integration.sbit`，9,188,552 字节；SHA256 `305A095D3EA098E5C8C63AB4CB668B358BDAE67AC1AF2C386A728700D7DE115D`。
- 同目录保留匹配的 `.smsk`、`.bgr`、STA 报告、生成日志和 `manifest.sha256`。
- `manifest.sha256` 同时记录 PLL、FDC、关键 RTL、P&R ADF/netlist 与 bitstream 的哈希，避免不同候选混用。

## 功能仿真

已有 ModelSim 证据通过：

- CPU+NPU：`CPU_NPU_PASS cycles=168208 ... DDR_R=1056 DDR_W=575 ... Errors=0`。
- NPU endpoint：`NPU_ENDPOINT_PASS native_tensor channels=16 ... irq=1`。
- Shared DMA：`SHARED_DMA_PASS checks=161648 commands=38 grants=361 ...`。
- NPU SoC：`NPU_SOC_PASS checks=2176 axi_writes=154 axi_reads=168 ...`。
- DMA AXI BRAM：`DMA_AXI_BRAM_TB PASS pixels=256 bubbles=0 errors=0`。

这些回归覆盖 NPU MMIO、共享 DDR、DMA、IRQ、CPU mailbox 和地址解码修复；它们不等同于 USB 摄像头、HDMI 物理链路、LCD/触摸和 NPU 并发实板通过。

## 尚未通过的验收项

当前仍未完成：

1. 共享板卡上的易失 JTAG 下载、实际 CPU 时钟测量、Boot、DDR stress 和 NPU 任务。
2. 真实 USB 摄像头 + YuNet 人脸检测 + B044 UDP + FPGA HDMI 输出端到端测试。
3. 物理 HDMI、LCD/GT911 触摸与 NPU 并发稳定性及多次复位恢复测试。
4. 125 MHz 整合版 CoreMark 实测；175 MHz CPU-only 的 CoreMark 结果不能外推到 NPU=1 整机。

因此本候选可以作为下一步上板验证的正式输入，但当前不能称为“整机已验证”或“175 MHz 整合版”。

## 后续执行顺序

先用本报告和哈希清单锁定 `npu125_strict_seed3`，只做易失配置完成板级验收；若板级功能通过，再以真实摄像头链路为主线补齐视频测试。频率优化放在整机功能闭环之后：优先尝试保持 NPU=1 的 125 MHz 并改善拥塞，再评估 130–135 MHz；150 MHz 及以上候选在当前资源占用下仍不具备通过依据。

## 板级预检结果（2026-10-22）

通过既有共享锁流程连接远端 Windows 主机后，COM7 被唯一识别为 CP210x 板卡串口，JTAG 扫描识别 `PG2L200H`。`cfg_program` 日志记录成功，随后重新扫描得到 `done bit = 1`；候选 bitstream 的 SHA256 与清单一致。整个过程未写入 Flash/SD，共享锁已释放。

自动包装器在配置命令完成后等待 `cdt_cfg_shell` 进程退出超时，因此没有把这次记录成完整 board PASS。配置后 UART 20 秒收到 0 字节，尚未取得 Boot、DDR 或 NPU 输出；NPU 计算、DDR stress、CoreMark、USB 摄像头/HDMI 和 LCD/触摸并发仍为 PENDING。原始记录见 `evidence/board_npu125_seed3/BOARD_RESULT.json` 和 `BOARD_PREFLIGHT_CN.md`。

补充板级结果：同一 bitstream 在 COM7 上完成共享锁保护的 UART loader，收到 `XINGSHU_BOOT_V1 READY`，CPU 启动链路通过。加载历史 `ddr_performance/COREMARK.XBI` 时第一条 DDR boot 命令被拒绝/超时，未产生 CoreMark/DDR PASS；该镜像与当前 NPU=1 整合地址/协议尚未建立匹配关系，因此 CoreMark 仍标记为 PENDING，不能引用 175 MHz CPU-only 数字。
