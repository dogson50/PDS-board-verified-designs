# D750 + P125 C10 SoC

**2026-11-02当前**：CPU125/NPU50的39f00f93位流已通过三帧720p及完整Graph74彩条单帧实板数值检查。真实图片非零四框的74层Golden、post RTL与OSD离线验证及远端独立包已就绪，等待新的单次板测授权。继续推进真实NPU非零检测及连续摄像头/HDMI，尚无face或持续推理资格。当前摘要见[ACTIVE_GOAL_CN](docs/ACTIVE_GOAL_CN.md)，新证据见[OFFLINE.json](evidence/C10_RC2_NPU_TARGET_OSD_20261102/OFFLINE.json)。下方旧阶段描述按历史资格保留。

**长期架构入口**：[ARCHITECTURE.md](ARCHITECTURE.md) — 系统不变量、可变的 NPU/SoC 设计空间、模型/性能/物理门禁与基于证据的 ADR 变更机制。该文档是架构基线，不是已经完成的 RTL 或自动执行授权。

当前开发分支为`feat/d750-soc-p125-c10-integration`，CPU125/NPU50、`ENABLE_NPU=1`。[native交付收敛](evidence/C10_VISION_CLOSURE_20261030/SUMMARY_CN.md)已完成真实D750/Cache/FreeRTOS/mtime/IRQ控制的Full74：74算子、63卷积、4条CPU实读检测及全部原图Golden通过。输入/静态模型仍为SIM_ONLY，数据经生产共享DMA/AXI DDR模型，不是实板或同次全模型SD加载。正式RTL未替换；80类bus.jpg权重仅为参考，最终人脸checkpoint待定。

独立HDMI修复RC2已有27端点双角Setup/Hold覆盖（Slow+5.549/+3.117ns、Fast+5.146/+4.591ns），Route96337网络全通，55603LUT/48335FF/241.5DRM/156APM/5501LUTRAM。SRAM位流`fae3063e...`已获授权实际配置，JTAG/DONE/原Boot/UART/两种4KiB DDR及CRC首测通过。同一位流现已显示用户照片确认的**绿色诊断框**；网络彩条仍黑屏，DDR仅前5760像素连续正确，完整帧交付/R0尚未通过。不是SD/Graph74/Camera/NPU检测框实板PASS，独立DRC/完整外部IO也未签核。当前[实板分段证据](evidence/C10_RC2_HDMI_BOARD_20261102/SUMMARY_CN.md)与[基础冒烟](evidence/C10_RC2_BOARD_SMOKE_20261102/SUMMARY_CN.md)独立保存；未重跑P&R或长联合仿真。

冻结的原[视频RC2](evidence/C10_VIDEO_RC2_20261031/SUMMARY_CN.md)保留CPU125/NPU50及全部外设，实测55672LUT/49200FF/241.5DRM/156APM/5501LUTRAM，Boot INIT与153管脚核对通过。自己的Seed5 Place最坏279.47%、超100/200窗口50/8；Route288.782秒、97569网络全通、0未布线/过用。Slow/Fast已报告内部检查零失败，CPU/NPU慢角Setup+0.510/+0.897ns、快角Hold+0.021/+0.031ns。其原始HDMI同相错误诊断及[BOARD_IO_CONTRACTS](evidence/C10_VIDEO_RC2_20261031/BOARD_IO_CONTRACTS.json)不覆盖，修复版使用自己的独立物理证据。原RC2、[RC1](evidence/C10_UNIFIED_RC_20261031/SUMMARY_CN.md)及更早数据库保持不变。

[隔离视频只读诊断](evidence/C10_RC2_VIDEO_DIAG_20261102/SUMMARY_CN.md)已通过真实包/FCS/admission/W0/AXI DDR模型/R0与CDC定向验证，能够区分丢包、溢出、abort恢复及BRESP错误。尚未综合或上板，不能当作实板根因；仅提出一次必要诊断实现计划，原RC2位流不变。

[完整72,378,368B模型装载](evidence/C10_FULL_MODEL_CPU_SD_20261030/SUMMARY_CN.md)已通过真实CPU125/FatFs/SD引脚/共享DMA及CPU读回CRC，资格为裸机RTL_DDR_MODEL。FreeRTOS动态双输入Full74是独立SIM_ONLY：原图完整Golden/4检测，零图0检测且仅响应资格；[SD到实际op0](evidence/C10_FATFS_ACTUAL_OP0_20261030/SUMMARY_CN.md)及BRESP/CRC拒绝是另一独立验证。统一RC唯一同次全SD→Full74执行在10800秒预算耗尽，最后采样仍在scratch真实写零（68,629,540/72,378,368B、0算子），未通过完整装载或Full74；未重启、未修改断言。终态和592项SHA见[交付清单](evidence/C10_UNIFIED_RC_20261031/DELIVERY.json)。另从真实Boot PC0x2000到UART启动前缀已通过，但仍不是Boot到新应用或实板资格。

历史通用C10物理参照DRM392.5/415、Place297.40%，旧诊断Route中止；native已取得自己的Route资格。[两行APM反馈Folding](evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md)及Operand Groups、DMA owner、serial retirement、K Replay均已停止投入，全部成功/失败证据保留，不重试。

[生产native rearm](evidence/C10_VISION_CLOSURE_20261030/NATIVE_REARM_CPU.json)已通过真实FreeRTOS同输入两帧完整Golden：148算子/126卷积/8检测，CPU/Cache/DDR不复位、帧间毒化Tensor、静态权重CRC保持。统一RC逐份核对功能源码并完成自己的综合/Route及上述报告时序；CPU验证从应用入口执行，不等于Boot执行或BOARD。RC2现已取得下方同次视频DDR/真实检测/HDMI画框仿真资格，物理CAM0/HDMI及同次SD仍待验证，旧缺口清单保持历史身份。

[原图→零图连续两帧](evidence/C10_VISION_CLOSURE_20261030/DYNAMIC_TWO_FRAME.json)也已实际通过：148算子/126卷积、CPU检测记录4→0、IRQ/EOI148，978.390秒；原图保留完整数值Golden，零图仅metamorphic，不冒称独立Golden。仍是SIM_ONLY原始RGB/静态模型，不是SD同次全图或板载Camera。

[真实FreeRTOS/FatFs/SD片段到native计算](evidence/C10_VISION_CLOSURE_20261030/SD_NATIVE_SUITE.json)通过1536B DATA/ZERO装载、CPU uncached CRC、op0/op1原Golden及BRESP/CRC拒绝；其余模型/Bias/Camera仍SIM_ONLY。[生产分区装载器](evidence/C10_MODEL_LIFECYCLE_20261030/SUMMARY_CN.md)继续复用；完整FreeRTOS SD模型装载后Full74和实板仍未通过，不能拼接独立证据。

入口：[当前进度](docs/ACTIVE_PROGRESS_CN.md) · [机器进度](evidence/ACTIVE_PROGRESS.json) · [DMA候选结论与交付距离](evidence/C10_DMA_OWNER_20261029/SUMMARY_CN.md) · [唯一Place对照](evidence/C10_OPERAND_GROUPS_20261029/SUMMARY_CN.md) · [CPU/SD/DDR证据](evidence/C10_SD_CPU_PAYLOAD_20261029/SUMMARY_CN.md)。本地研发，不Push、不合并main、不自动上板。

新增[同次真实CPU/R0/HDMI联合验证](evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_JOINT_r2.json)：真实W0/DDR→帧租约→NPU Graph74→FreeRTOS实读post→OSD→生产R0 DDR/HDMI，三帧222算子/189卷积、检测4/4/0及每帧921600像素通过。[连续控制固件](evidence/C10_VIDEO_DDR_20261031/CPU_HDMI_CONTINUOUS.json)另外通过三次rearm和第四次start等待新租约。原图完整Golden，RGB565/零图仅独立预处理参考与计算响应资格；像素不经CPU L1，权重仍SIM_ONLY，无同次SD、CAM0网络/物理摄像头或BOARD资格。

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
