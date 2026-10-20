# PDS-board-verified-designs

**HDMI 摄像头显示版本**：[v0.5.0-d750-hdmi-only-1080p](designs/v0.5.0-d750-hdmi-only-1080p)，D750 CPU170 + HDMI_IN → DDR3 → HDMI_OUT，统一 1080p60；移除以太网 RX/TX 和 R0 网络分叉。时序全部通过，已下载 D7500003 并由用户确认板卡摄像头画面正常。附[换电脑使用指南](designs/v0.5.0-d750-hdmi-only-1080p/docs/TEAM_GUIDE.md)、可直接在台式机执行的下载/摄像头脚本，以及[可选远程操作说明](designs/v0.5.0-d750-hdmi-only-1080p/docs/REMOTE.md)。这是独立视频版本，不替代下列 CPU 与 LCD/FreeRTOS 工程。

**最新星枢交互集成版**：[v0.5.0-d750-lcd-touch-freertos-o3](designs/v0.5.0-d750-lcd-touch-freertos-o3)，D750 170 MHz + LCD/GT911 + FreeRTOS，全程序 O3/DDR 执行，测评中触摸与切页正常。12/12 时序及实板验收通过；实测约 5.385 CoreMark/MHz（含正常系统负载），NPU 保持关闭。CPU 优化基线仍独立保留。

**当前 CPU 性能开发基线**：[D750 / D715-D635 v0.4（170 MHz）](designs/v0.4.0-d750-d715-cpu170)，已完成 P&R 与实板验证，CoreMark performance 为 **5.351274493 CoreMark/MHz**。此版本由 `d750-release` 合入 `main`；原 C09 v0.4、v0.5 视频集成候选和触摸屏历史工作均独立保留，不参与本次 CPU 改动。

此前已验证的 SoC 版本为 **[v0.4.0 · C09 缓存地址修复 / NPU可选 SoC](designs/v0.4.0-c09-cache-regions-npu-optional)**：NPU关闭时200MHz时序及实板验收通过；修复Boot D-cache覆盖，新增cached-DMA软件所有权，CoreMark长测Boot **2.07677** / DDR **2.07257 CoreMark/MHz**（12次约24秒测试全部通过）。附中文讲解、3张SVG、PPA、原始工程/bit/ELF与日志；NPU开启分支尚未完成路由和上板验收。旧[R17归档](designs/v0.3.0-s30-standard-l2-r17)保留。

此前的 [v0.2.0 UART SoC 归档](designs/v0.2.0-soc-uart-download) 继续保留。

2026 年全国大学生嵌入式芯片与系统设计竞赛 FPGA 创新设计赛道——紫光同创赛题一的各个迭代上板版本。

正式版本均经过实际上板验证；尚未验收的工程单独标记为候选。各目录保存可复现工程输入、仿真记录、bitstream 和时序报告，已上板版本另附实板证据。

> 仓库当前设置为 Private。项目中包含紫光同创 PDS 生成 IP 和其他第三方依赖；如果未来计划公开仓库，应先逐项检查相应许可与再分发条件。

## 已验证版本

| Tag | 日期 | 版本 | 器件 | 状态 |
| --- | --- | --- | --- | --- |
| `v0.5.0-d750-hdmi-only-1080p` | 2026-10-20 | D7500003 HDMI_IN/DDR3/HDMI_OUT 1080p60，CPU170，无以太网 | Logos2 PG2L200H-6FBB676 | 时序、下载及短时摄像头显示检查通过；本地启动流程实测通过 |
| `v0.5.0-d750-lcd-touch-freertos-o3` | 2026-10-19 | 星枢 D750 170 MHz + LCD/触摸中断 + FreeRTOS/O3/DDR | Logos2 PG2L200H-6FBB676 | ✅ 时序、显示、触摸、两轮 CPU 实测通过；NPU关闭 |
| `v0.4.0-d750-d715-cpu170` | 2026-10-18 | D750 / D715-D635 CPU，170 MHz，CoreMark 实板长测 | Logos2 PG2L200H-6FBB676 | ✅ 时序、CPU 与 DDR 功能实板验证通过 |
| `v0.4.0-c09-cache-regions-npu-optional` | 2026-10-13 | C09缓存地址修复、NPU可选（关闭版），200MHz，CoreMark长测 | Logos2 PG2L200H-6FBB676 | ✅ 时序、功能及12次长测通过 |
| `v0.3.0-s30-standard-l2-r17` | 2026-10-12 | S30 + 64KiB 标准 L2，200MHz，UART/SD 大程序 | Logos2 PG2L200H-6FBB676 | ✅ 时序及实板功能验证通过 |
| `v0.1.0` | 2026-09-26 | DDR → HDMI 720p60 Colorbar | Logos2 PG2L200H-6FBB676 | ✅ 上板验证通过 |

版本目录：[`designs/v0.1.0-ddr2hdmi-720p60-colorbar`](designs/v0.1.0-ddr2hdmi-720p60-colorbar)

## B044 R0 以太网摄像头到 HDMI

当前已验收的 B044 R0 版本支持 PC 摄像头经以太网发送到 PGL200Pro / PG2L200H 开发板，板端通过 DDR 输出到物理 HDMI，并将接收流回传到 PC 显示。中文交付说明、运行脚本和验收证据见：

- [B044 中文交付说明](designs/v0.2.0-r0-ethernet-camera-720p/README_CN.md)
- [B044 英文说明](designs/v0.2.0-r0-ethernet-camera-720p/README.md)
- [B044 正式标签 v0.2.0-r0-b044](https://github.com/dogson50/PDS-board-verified-designs/tree/v0.2.0-r0-b044/designs/v0.2.0-r0-ethernet-camera-720p)

验收结果：1280×720 实时视频约 29 FPS，实测约每秒丢 1～2 帧，返回 RGB565 像素差异为 0。Bit、源码、下载记录和 SHA256 清单均已归档。
## 赛题资料

- [`2026 FPGA 创新设计赛道选题指南（紫光同创）`](docs/contest/2026-pango-fpga-innovation-track-topic-guide.pdf)

## 版本归档约定

每次上板验证成功后：

1. 新建 `designs/vX.Y.Z-功能名称/`；
2. 保存干净的 PDS 工程输入，不提交 `prj_tasks`、ModelSim `work` 等可再生目录；
3. 保存仿真 testbench、PASS 日志、最终 `.sbit` 和 SHA256；
4. 在 `media/` 中保存图片，较大的视频优先作为 GitHub Release 附件；
5. 创建不可变 Git tag 和 GitHub Release。

## 第三方来源

本项目的多通道 DDR DMA RTL 基于：

- `https://github.com/dogson50/ddr-multichannel-dma`
- 许可证：CERN-OHL-P-2.0
- Copyright (C) 2026 Xiao Jun

本仓库保留了对应的 SPDX、Copyright 和 Source Location 声明。许可证与 NOTICE 见 [`third_party/ddr-multichannel-dma`](third_party/ddr-multichannel-dma)。

本项目针对紫光同创 Logos2 DDR/HDMI 系统做了集成适配，并重点改进了 `sfifo.v` 的 256→32 位读取路径，使其通过双缓存预取实现连续无气泡像素输出；同时修复了视频读通道 AXI-Stream `valid/ready` 握手。

## v0.5.0 CPU + 以太网视频集成候选

[候选目录](designs/v0.5.0-cpu-ethernet-hdmi-integrated)已完成联合RTL仿真及r12完整P&R：720p像素一致，CPU/SD/W0/R0并发通过；DRM 162/415。CPU 200 MHz时序PASS（setup +0.065 ns），实板CPU/SD/DDR/Cache检查和四次CoreMark长测通过，Boot **2.07677** / DDR **2.07258 CoreMark/MHz**。视频/HDMI实板验收及外部IO预算PENDING；仍为候选，不标记verified。
