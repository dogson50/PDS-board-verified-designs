# D750 + P125 C10 SoC

**长期架构入口**：[ARCHITECTURE.md](ARCHITECTURE.md) — 系统不变量、可变的 NPU/SoC 设计空间、模型/性能/物理门禁与基于证据的 ADR 变更机制。该文档是架构基线，不是已经完成的 RTL 或自动执行授权。

当前开发分支为`feat/d750-soc-p125-c10-integration`，目标CPU125/NPU50、`ENABLE_NPU=1`。[native行复用候选](evidence/C10_VISION_NATIVE_20261030/SUMMARY_CN.md)通过原始RGB预处理、MMIO CDC、生产共享DMA/AXI DDR新74/63/4及全量数值Golden。完整SoC实测54716LUT/47977FF/241.5DRM/156APM/5501LUTRAM，正确Boot INIT及141份非NPU输入SHA通过。同Seed Place最坏297.40→256.56%、超100/200窗口82/21→35/6、线长-69.76%。**唯一Route已完成，0未布线、0重叠节点；全局STA仍未签核，无bitstream/板测。** CPU/NPU双角同域Setup最差+0.446/+1.186ns、Hold最小+0.014/+0.013ns，剩余CDC、DDR PHY和IO问题见[布线后时序](evidence/C10_VISION_NATIVE_20261030/ROUTED_TIMING.json)。新固件只构建通过，全图仍为SIM_ONLY输入/RTL_DDR_MODEL，MMIO由C++驱动，不是新CPU/SD同次推理。正式RTL未替换；80类bus.jpg权重是参考，最终人脸模型待定。已否决候选不重试。

[完整72,378,368B模型装载](evidence/C10_FULL_MODEL_CPU_SD_20261030/SUMMARY_CN.md)已通过真实CPU125/FatFs/SD引脚/共享DMA及CPU读回CRC，资格为裸机RTL_DDR_MODEL。FreeRTOS动态双输入Full74是独立SIM_ONLY：原图完整Golden/4检测，零图0检测且仅响应资格；[SD到实际op0](evidence/C10_FATFS_ACTUAL_OP0_20261030/SUMMARY_CN.md)及BRESP/CRC拒绝是另一独立验证。尚未在同一次执行中完成FreeRTOS全模型SD装载→Full74，更不是实板资格。

较优完整物理参照DRM392.5/415，Place完成但拥塞未解决，旧诊断Route中止，尚无Route/STA/bitstream/实板资格。[两行APM反馈Folding](evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md)虽通过新Full74及整机综合/Boot INIT、APM569→313，但唯一同Seed Place最坏297.40%→491.58%、线长+10.91%、超100窗口82→87，已REJECT，不Route、不重试。正式RTL未替换，完整功能与全部成功/失败证据保留。

新增[实际endpoint两代op0/op1重入](evidence/C10_ACTUAL_PREFIX_REARM_20261030/SUMMARY_CN.md)通过：CPU/Cache/DDR不复位，排空后复位endpoint双域，静态权重CRC保持。仅裸机、两算子、SIM_ONLY与验证专用supervisor；正式endpoint仍one-shot，完整两帧FreeRTOS/Camera推理待验证。

[正式地址分段装载窗口](evidence/C10_SEGMENT_WINDOW_20261030/SUMMARY_CN.md)验证了133632B DATA/ZERO及BRESP/ZERO破坏拒绝。[生产固件分区装载](evidence/C10_MODEL_LIFECYCLE_20261030/SUMMARY_CN.md)已接入静态权重/SD初始图/scratch并完成142484B FreeRTOS构建；完整模型裸机装载已在后续通过，正式FreeRTOS加载后Full74、连续两帧和实板仍待验证。此前成功/失败全部保留。

入口：[当前进度](docs/ACTIVE_PROGRESS_CN.md) · [机器进度](evidence/ACTIVE_PROGRESS.json) · [DMA候选结论与交付距离](evidence/C10_DMA_OWNER_20261029/SUMMARY_CN.md) · [唯一Place对照](evidence/C10_OPERAND_GROUPS_20261029/SUMMARY_CN.md) · [CPU/SD/DDR证据](evidence/C10_SD_CPU_PAYLOAD_20261029/SUMMARY_CN.md)。本地研发，不Push、不合并main、不自动上板。

## 冻结V1历史成果

独立封存分支：`feat/d750-soc125-host-yunet-v1`。V1已通过真实 FPGA 测试，用户现场确认 HDMI 实时视频、动态人脸框、连续画面和 LCD/GT911 触摸操作正常。`main`保留原正式版本，不合并、不创建Tag/Release。

**V1人脸检测及画框由 Windows 主机 YuNet 完成；FPGA NPU 执行独立真实计算，尚不是板载 NPU 人脸识别。** 以下为冻结V1成果，不能转作C10新候选实板资格。

## 配置与实测

| 项目 | V1 结果 |
| --- | --- |
| CPU / NPU | 目标 125 / 50 MHz，CPU 实测 125.010987 MHz；`ENABLE_NPU=1` |
| 存储 | CPU Cache 未削减；NPU Scratchpad 4×128；DDR 缓存/非缓存各 128 KiB stress 通过 |
| 视频 | USB 摄像头 → Windows YuNet → B044 Ethernet → FPGA DDR → 物理 HDMI；R0 UDP 诊断回传关闭 |
| 交互 | FreeRTOS、LCD/GT911、UART；用户确认触摸操作和切页 |
| CoreMark Performance | 11,000 次，2,040,609,333 周期；5.390546746 CoreMark/MHz，673.877571 CoreMark/s |
| CoreMark Validation | 11,000 次，2,052,122,563 周期；5.360303618 CoreMark/MHz；CRC/tick/IRQ 通过 |
| NPU 实算 | INT8/LUT/移位/饱和、16×16×64 GEMM、native channels 1/8/16、DDR DMA 和 FreeRTOS IRQ Golden 通过 |
| 实现 | 完整 P&R、多角 STA 及 CDC/IO 专项审查通过；CPU Setup/Hold +532/+25 ps |
| 资源 | LUT 83,091.5，LUTRAM 2,857，DRM 360.5/415，FF 87,735，APM 261 |
| 连续演示 | 约 37.6 分钟、22,662 帧、10.06 FPS、1,128 次 NPU Golden；用户确认动态框及连续画面正常 |

CoreMark 来自本版 GUI/FreeRTOS 配置，不据此宣称相对历史裸机的微架构提升。125 MHz 是本版实际频率，175 MHz 仅属于独立 CPU 历史基线。演示已按授权停止交还板卡；远端运行目录保留，共享锁已释放。

## 入口

- [唯一 V1 工程及构建说明](designs/v0.6.0-d750-175-camera-touch-integration/README_CN.md)
- [bitstream、最终 ADF、固件和 SHA256 清单](designs/v0.6.0-d750-175-camera-touch-integration/artifacts/soc125_field_accepted_20261023/README_CN.md)
- [启动、停止和恢复流程](designs/v0.6.0-d750-175-camera-touch-integration/docs/LIVE_DEMO_125_CN.md)
- [用户现场确认](designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json) · [原始实板记录](designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/board-bringup-r11-gui-npu-video/RESULT.json)
- [版本与清理清单](docs/V1_ARCHIVE_AND_CLEANUP_CN.md) · [历史成果索引](docs/HISTORY_INDEX_CN.md)

在仓库根目录运行离线交接检查，不接触板卡：

```powershell
& ./designs/v0.6.0-d750-175-camera-touch-integration/host/run_v1_demo.ps1 -Mode Verify
```

真实 Windows USB 摄像头主机上的板测及演示需要共享锁、PDS 配置工具、Python 3.12 和现有网卡配置。具体命令见运行说明；仅易失 JTAG，不写 Flash/SD。仓库内路径保留历史名称以避免破坏复现关系，不代表 CPU 仍运行于 175 MHz。

## 已知限制

SD FAT/字体 CRC 已通过，但 `SYSTEM/VERSION.TXT` 和完整图标/模型资源包缺失；4-bank Scratchpad 不支持固定 bank6/7 自动卷积，未验收完整 YOLO 网络。断电恢复、更长时长可靠性、175 MHz 整机及板载 NPU 视觉模型仍未完成。

以上是已完成的V1历史授权和限制。当前C10仅本地研发/提交，不Push、不合并main、不Tag/Release、不自动占板；所有验证资格分别记录。

## 第三方来源

DDR 多通道 DMA 基于 [dogson50/ddr-multichannel-dma](https://github.com/dogson50/ddr-multichannel-dma)，许可 CERN-OHL-P-2.0，Copyright (C) 2026 Xiao Jun。保留 [NOTICE 与许可](third_party/ddr-multichannel-dma)。YuNet 来自 OpenCV Zoo，模型来源、许可及哈希见工程 `host/models/`。PDS 生成 IP 及其他依赖按原许可保留；本次不改变仓库可见性。
