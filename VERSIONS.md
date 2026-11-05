# 版本总表

整理日期：2026-11-05。按用途与验证范围选版本；每个工程入口固定到完整提交。

[返回首页](README.md) · [分支用途](docs/versions/BRANCHES.md) · [维护规则](docs/versions/POLICY.md)

## 推荐版本与基线

当前完整系统为 **R15**。CPU基线、无NPU视频基线和完整系统分别选择，不互相借用频率或板测分数。

### R15 CPU + NPU + HDMI 完整系统

HDMI 摄像头输入；板上 COCO80 推理；框与类别置信度；FreeRTOS 与 CPU 测评。

实际配置：CPU125 / NPU100 / 应用DMA200 / nativeDDR125 MHz。

验证范围：完整74有视频仿真、整机布线和12项内部时序摘要、现场功能通过；非生产/PVT全签核。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104/README.md)

- 原始分支：`release/r15-cpu125-npu100-hdmi-detection-20261104`
- 固定提交：`696b1f236b8fbebb3d1ae5d3a57a60fae255ac50`
- 目录：`designs/r15-cpu125-npu100-hdmi-detection-20261104`

证据：[RELEASE.json](https://github.com/dogson50/PDS-board-verified-designs/blob/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104/RELEASE.json) · [PROVENANCE.json](https://github.com/dogson50/PDS-board-verified-designs/blob/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104/PROVENANCE.json) · [PACKAGE_MANIFEST.json](https://github.com/dogson50/PDS-board-verified-designs/blob/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104/PACKAGE_MANIFEST.json)

- bit SHA256：`e150dc5b194721b997bbab0928aa8b5768a215725f185b2727ed959d9d293d36`
- 固件 SHA256：`47bd9b7104aa7c3b217dc88b83ff36f5d61e092136bfba845d00cf211cfa0538`

### v0.6.1 LCD/触摸 + HDMI 输入基线

无 NPU 的 HDMI 输入至 DDR 再输出，LCD/GT911/FreeRTOS。

实际配置：CPU170 MHz；NPU关闭；720p60。

验证范围：12项时序通过、板上程序运行及物理显示由用户确认；README中的早期待确认以RELEASE.json为准。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/3d46545881504b1e5278a2486ddeb133a7b6ac87/designs/v0.6.1-d750-lcd-touch-hdmi-in720p) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/3d46545881504b1e5278a2486ddeb133a7b6ac87/designs/v0.6.1-d750-lcd-touch-hdmi-in720p/README.md)

- 原始分支：`release/v0.6.1-d750-lcd-touch-hdmi-in720p`
- 固定提交：`3d46545881504b1e5278a2486ddeb133a7b6ac87`
- 目录：`designs/v0.6.1-d750-lcd-touch-hdmi-in720p`

证据：[evidence/RELEASE.json](https://github.com/dogson50/PDS-board-verified-designs/blob/3d46545881504b1e5278a2486ddeb133a7b6ac87/designs/v0.6.1-d750-lcd-touch-hdmi-in720p/evidence/RELEASE.json)

### D750 / D715-D635 CPU170 基线

独立 CPU、Cache、DDR 与裸机性能基线。

实际配置：CPU170 MHz；NPU关闭。

验证范围：物理时序与CPU/DDR板测通过，裸机5.351274493 CoreMark/MHz；不转移到R15集成版。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/89e824e27698325afe5d637d88cdbc143a571e9d/designs/v0.4.0-d750-d715-cpu170) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/89e824e27698325afe5d637d88cdbc143a571e9d/designs/v0.4.0-d750-d715-cpu170/README.md)

- 原始标签：`v0.4.0-d750-d715-cpu170`
- 固定提交：`89e824e27698325afe5d637d88cdbc143a571e9d`
- 目录：`designs/v0.4.0-d750-d715-cpu170`

证据：[evidence/board/COREMARK_RESULT.json](https://github.com/dogson50/PDS-board-verified-designs/blob/89e824e27698325afe5d637d88cdbc143a571e9d/designs/v0.4.0-d750-d715-cpu170/evidence/board/COREMARK_RESULT.json)

## 历史版本

### v0.5 LCD/触摸 + FreeRTOS O3

LCD、GT911、FreeRTOS/O3与DDR程序执行。

实际配置：CPU170 MHz；NPU关闭。

验证范围：历史时序、显示、触摸与CPU测评证据；GitHub旧Latest指向此版本。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/5f7975fd9ab700bcb52627cb231813386a6dfd10/designs/v0.5.0-d750-lcd-touch-freertos-o3) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/5f7975fd9ab700bcb52627cb231813386a6dfd10/designs/v0.5.0-d750-lcd-touch-freertos-o3/README.md)

- 原始标签：`v0.5.0-d750-lcd-touch-freertos-o3`
- 固定提交：`5f7975fd9ab700bcb52627cb231813386a6dfd10`
- 目录：`designs/v0.5.0-d750-lcd-touch-freertos-o3`

证据：[evidence/RELEASE.json](https://github.com/dogson50/PDS-board-verified-designs/blob/5f7975fd9ab700bcb52627cb231813386a6dfd10/designs/v0.5.0-d750-lcd-touch-freertos-o3/evidence/RELEASE.json)

### v0.5 HDMI-only 1080p

独立HDMI-only 1080p视频演示及主机摄像头工作流。

实际配置：以此版工程为准。

验证范围：独立历史视频版，非R15的HDMI输入/NPU整机。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/4069482b872b39c9598cdbc0e7ba418782f208b8/designs/v0.5.0-d750-hdmi-only-1080p) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/4069482b872b39c9598cdbc0e7ba418782f208b8/designs/v0.5.0-d750-hdmi-only-1080p/README.md)

- 原始标签：`v0.5.0-d750-hdmi-only-1080p`
- 固定提交：`4069482b872b39c9598cdbc0e7ba418782f208b8`
- 目录：`designs/v0.5.0-d750-hdmi-only-1080p`

### V1 主机YuNet + FPGA视频/NPU计算验证

PC运行YuNet并画框，经以太网送FPGA显示；NPU执行独立Golden测试。

实际配置：实际CPU125 / NPU50 MHz；目录175是历史名称。

验证范围：现场视频、动态框和触摸确认；不代表板载NPU完整人脸推理。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/4ba248f84eda5eb36e253f6efbb7a9de60730d91/designs/v0.6.0-d750-175-camera-touch-integration) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/4ba248f84eda5eb36e253f6efbb7a9de60730d91/designs/v0.6.0-d750-175-camera-touch-integration/README_CN.md)

- 原始分支：`feat/d750-soc125-host-yunet-v1`
- 固定提交：`4ba248f84eda5eb36e253f6efbb7a9de60730d91`
- 目录：`designs/v0.6.0-d750-175-camera-touch-integration`

证据：[evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json](https://github.com/dogson50/PDS-board-verified-designs/blob/4ba248f84eda5eb36e253f6efbb7a9de60730d91/designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json)

### v0.4 C09缓存地址修复SoC

旧CPU SoC的Boot D-cache修复和cached-DMA所有权。

实际配置：CPU200 MHz；通过的是NPU关闭版。

验证范围：NPU关闭时板测与CoreMark长测通过；与D750 CPU170是不同CPU基线，NPU开启未完成验收。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/8785195e235fe5aa7e51af8ca29077ebcfb13c65/designs/v0.4.0-c09-cache-regions-npu-optional) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/8785195e235fe5aa7e51af8ca29077ebcfb13c65/designs/v0.4.0-c09-cache-regions-npu-optional/README.md)

- 原始标签：`v0.4.0-c09-cache-regions-npu-optional`
- 固定提交：`8785195e235fe5aa7e51af8ca29077ebcfb13c65`
- 目录：`designs/v0.4.0-c09-cache-regions-npu-optional`

### v0.3 S30 + 标准L2 R17

64KiB标准L2、UART与SD大程序。

实际配置：CPU200 MHz；旧CPU工程。

验证范围：历史时序与实板功能通过；不是D750/R15的CPU200资格。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/6fe3b2c0486f614e3b33072b12c3c484ecac8b10/designs/v0.3.0-s30-standard-l2-r17) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/6fe3b2c0486f614e3b33072b12c3c484ecac8b10/designs/v0.3.0-s30-standard-l2-r17/README.md)

- 原始标签：`v0.3.0-s30-standard-l2-r17`
- 固定提交：`6fe3b2c0486f614e3b33072b12c3c484ecac8b10`
- 目录：`designs/v0.3.0-s30-standard-l2-r17`

### v0.2 UART下载SoC

CPU启动、Boot SRAM、UART固件下载与DDR AXIS适配。

实际配置：以此版工程为准。

验证范围：历史板上启动、下载、心跳和约束内时序通过；无NPU。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/da1a15b83a5cdd5b0047cdb539b096378044b037/designs/v0.2.0-soc-uart-download) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/da1a15b83a5cdd5b0047cdb539b096378044b037/designs/v0.2.0-soc-uart-download/README.md)

- 原始标签：`v0.2.0`
- 固定提交：`da1a15b83a5cdd5b0047cdb539b096378044b037`
- 目录：`designs/v0.2.0-soc-uart-download`

### v0.2 B044 R0以太网摄像头

PC摄像头经以太网至DDR/HDMI，支持回传核对。

实际配置：720p视频工程。

验证范围：历史视频实板约29FPS、回传RGB565一致；与v0.2 UART版是不同设计。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/dddaf226fb0e30f80ee6ba53a1f18177b1e51893/designs/v0.2.0-r0-ethernet-camera-720p) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/dddaf226fb0e30f80ee6ba53a1f18177b1e51893/designs/v0.2.0-r0-ethernet-camera-720p/README.md)

- 原始标签：`v0.2.0-r0-b044`
- 固定提交：`dddaf226fb0e30f80ee6ba53a1f18177b1e51893`
- 目录：`designs/v0.2.0-r0-ethernet-camera-720p`

### v0.1 DDR至HDMI彩条

最早的DDR到HDMI彩条链路。

实际配置：720p60视频工程。

验证范围：历史上板通过；不是摄像头检测工程。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/e82139cff4995b44f79121d8894ed5c24d6f881e/designs/v0.1.0-ddr2hdmi-720p60-colorbar) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/e82139cff4995b44f79121d8894ed5c24d6f881e/designs/v0.1.0-ddr2hdmi-720p60-colorbar/README.md)

- 原始标签：`v0.1.0`
- 固定提交：`e82139cff4995b44f79121d8894ed5c24d6f881e`
- 目录：`designs/v0.1.0-ddr2hdmi-720p60-colorbar`

## 候选与交接版本

### R12跨电脑布线交接

冻结RTL、综合证据、5,996,172周期Full74，供另一电脑实施物理实现。

实际配置：CPU125 / NPU100 / 应用DMA200 / nativeDDR125 MHz。

验证范围：仅综合/仿真交接；无合格布线和bit；DDR/PHY负项未豁免，不能当作上板版。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/362969645a5ead7ac1d9735b51141965351fffce/designs/r12-cpu125-npu100-app200-20261103) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/362969645a5ead7ac1d9735b51141965351fffce/designs/r12-cpu125-npu100-app200-20261103/README.md)

- 原始分支：`handoff/r12-cpu125-npu100-app200-20261103`
- 固定提交：`362969645a5ead7ac1d9735b51141965351fffce`
- 目录：`designs/r12-cpu125-npu100-app200-20261103`

证据：[PACKAGE_MANIFEST.json](https://github.com/dogson50/PDS-board-verified-designs/blob/362969645a5ead7ac1d9735b51141965351fffce/designs/r12-cpu125-npu100-app200-20261103/PACKAGE_MANIFEST.json)

### C10 COCO80以太网检测演示r1

以太网输入的板上Graph74/DFL/NMS/OSD演示，约1.31FPS。

实际配置：CPU125 / NPU50 MHz。

验证范围：冻结演示与15分钟检查点已有；非最终全功能签核，外部IO/集成CoreMark等边界见冻结说明；不混用R15成绩。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/e651e4405a2df56ed95d9cb6961ab5758f1069dc/docs/contest_delivery_20261103) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/e651e4405a2df56ed95d9cb6961ab5758f1069dc/docs/contest_delivery_20261103/README_CN.md)

- 原始分支：`release/c10-contest-demo-r1`
- 固定提交：`e651e4405a2df56ed95d9cb6961ab5758f1069dc`
- 目录：`docs/contest_delivery_20261103`

证据：[DATA_TABLE_CN.md](https://github.com/dogson50/PDS-board-verified-designs/blob/e651e4405a2df56ed95d9cb6961ab5758f1069dc/docs/contest_delivery_20261103/DATA_TABLE_CN.md) · [MEASUREMENTS_ONE_PAGE_CN.md](https://github.com/dogson50/PDS-board-verified-designs/blob/e651e4405a2df56ed95d9cb6961ab5758f1069dc/docs/contest_delivery_20261103/MEASUREMENTS_ONE_PAGE_CN.md)

### v0.5 CPU + 以太网视频候选

CPU、SD、DDR与以太网视频集成探索；由相邻历史tag固定归档。

实际配置：旧CPU200 MHz候选。

验证范围：部分CPU/DDR/物理证据已有，视频/HDMI现场与完整外部IO未验收；同一tag内也有候选目录，不代表全部verified。

[完整目录](https://github.com/dogson50/PDS-board-verified-designs/tree/5f7975fd9ab700bcb52627cb231813386a6dfd10/designs/v0.5.0-cpu-ethernet-hdmi-integrated) · [使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/5f7975fd9ab700bcb52627cb231813386a6dfd10/designs/v0.5.0-cpu-ethernet-hdmi-integrated/README.md)

- 原始标签：`v0.5.0-d750-lcd-touch-freertos-o3`
- 固定提交：`5f7975fd9ab700bcb52627cb231813386a6dfd10`
- 目录：`designs/v0.5.0-cpu-ethernet-hdmi-integrated`

## 不要混用的版本

- R15 的 PC 只供视频，模型在 FPGA NPU 执行；V1 的 YuNet 检测和画框在 PC。
- C10 是 CPU125/NPU50 的以太网演示；R15 是 CPU125/NPU100 的 HDMI 完整系统。
- R12 是综合/仿真交接，未包含合格布线或可直接上板位流。
- S30/C09 的 CPU200 属于旧 CPU 工程，不代表 D750/R15 已闭合 CPU200 时序。
- GitHub Releases 只收录部分历史版本；其旧 Latest 标签不作为当前系统入口。

本页由 `docs/versions/catalog.json` 生成。修改清单后运行 `python tools/repository/catalog.py --write --check`。
