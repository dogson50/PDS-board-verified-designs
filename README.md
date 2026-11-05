# PDS FPGA CPU 与 NPU 系统

2026 年紫光同创赛题一工程归档。器件为 Logos2 PG2L200H；仓库同时保存完整系统、独立 CPU 基线、视频工程和历史候选。

**当前完整系统选 R15：CPU125 / NPU100 / DMA200，HDMI 输入、板上 YOLOv8n 推理、框与类别置信度输出。**

[进入 R15 完整工程](https://github.com/dogson50/PDS-board-verified-designs/tree/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104) · [R15 使用说明](https://github.com/dogson50/PDS-board-verified-designs/blob/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104/README.md) · [全部版本](VERSIONS.md) · [分支用途](docs/versions/BRANCHES.md)

## 按用途选择

| 你要做什么 | 选择哪个版本 | 验证范围 |
| --- | --- | --- |
| 上板演示 CPU + NPU + HDMI 检测 | [R15 完整系统](https://github.com/dogson50/PDS-board-verified-designs/tree/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104) | CPU125 / NPU100；完整 74 仿真、整机物理时序和现场功能通过 |
| 不带 NPU 的 HDMI 输入、LCD/触摸 SoC 基线 | [v0.6.1 HDMI 输入版](https://github.com/dogson50/PDS-board-verified-designs/tree/3d46545881504b1e5278a2486ddeb133a7b6ac87/designs/v0.6.1-d750-lcd-touch-hdmi-in720p) | CPU170；720p60 HDMI 输入到输出，现场显示确认 |
| 独立研究 CPU、Cache、DDR 与裸机性能 | [D750 CPU170 基线](https://github.com/dogson50/PDS-board-verified-designs/tree/89e824e27698325afe5d637d88cdbc143a571e9d/designs/v0.4.0-d750-d715-cpu170) | 无 NPU；CoreMark、DDR 与物理时序有独立证据 |
| 查找旧 LCD/FreeRTOS、以太网视频和彩条版本 | [历史版本总表](VERSIONS.md#历史版本) | 每个版本的输入链路与验收边界分别列明 |
| 接续 R12 布线交接或比较 C10、V1 | [版本总表](VERSIONS.md) | R12 无合格布线/位流；C10、V1 不继承 R15 资格 |

`main` 是仓库导航及既有历史归档入口。R15、v0.6.1 等工程保留在各自分支，**首页中的固定提交链接才是对应版本的完整入口**；只下载 `main` 的 ZIP 不包含这些分支的工程。

## R15 包含什么

PDS 工程、RTL/IP/约束、最终布线数据库与比特流、CPU/FreeRTOS 源码和 ELF/APP/BIN、模型权重及 SD 资源、74 算子验证数据、原始时序与板测证据均在同一版本目录中。

数据链路：PC 摄像头经 HDMI 输入开发板，RGB565 写入 DDR，NPU 执行 YOLOv8n COCO80，CPU 处理完成事件与显示信息，HDMI 输出八槽硬件框和软件类别/置信度文字。PC 提供视频源，不运行该版模型推理。CPU 测评自动停止推理；停止后清除框和文字。

- 时钟：CPU125、NPU100、应用/DMA200、native DDR125、输出像素74.25 MHz。
- 完整图有视频仿真：5,830,330 个 NPU 周期，74 算子、4 个检测、17,555,200 字节输出核验。
- 综合资源：89,153 LUT、112,783 FF、311 BRAM36 等效块、538 APM。
- 最终布线：12 项慢/快角内部时序摘要通过，最小 Setup/Hold 为 +0.015/+0.016 ns；DDR/PHY 未豁免。
- 现场直播约 17.7 FPS；FreeRTOS 中停止 NPU 后 CoreMark Performance 为 625.998/s，约 5.008/MHz。

模型是通用目标检测，`person` 不是专用人脸类别。数值板测与软件 oracle 对照、量化精度、完整外部 I/O 和温压耐久资格以该版 [RELEASE.json](https://github.com/dogson50/PDS-board-verified-designs/blob/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50/designs/r15-cpu125-npu100-hdmi-detection-20261104/RELEASE.json) 为准。

## 只获取 R15

```powershell
git clone --filter=blob:none --sparse --branch release/r15-cpu125-npu100-hdmi-detection-20261104 https://github.com/dogson50/PDS-board-verified-designs.git PDS-R15
git -C PDS-R15 sparse-checkout set designs/r15-cpu125-npu100-hdmi-detection-20261104
cd PDS-R15/designs/r15-cpu125-npu100-hdmi-detection-20261104
python -B tools/verify_package.py
```

上述检查不访问板卡。若要逐字复现归档，先核对 `git rev-parse HEAD` 为 `696b1f236b8fbebb3d1ae5d3a57a60fae255ac50`。跨电脑构建和实际下载步骤见 R15 说明；`FREERTOS.BIN` 是 XSFWDDR1 串口分段装载包，拷入 SD 不等于自动启动。

## 版本与证据管理

- [版本总表](VERSIONS.md)：按用途与资格分类，固定提交、目录和证据入口齐全。
- [分支用途](docs/versions/BRANCHES.md)：说明当前 9 个分支的角色，避免把分支命名当作最终资格。
- [版本维护规则](docs/versions/POLICY.md)：新版本如何登记、保存 bit/固件身份和测试边界。
- [机器可读清单](docs/versions/catalog.json)：版本与分支的统一数据源；校验命令见维护规则。
- [赛题指南](docs/contest/2026-pango-fpga-innovation-track-topic-guide.pdf) · [许可说明](LICENSING.md) · [DDR DMA 第三方来源](third_party/ddr-multichannel-dma/README.md)。

同名 `v0.4.0`、`v0.5.0` 曾用于不同设计，旧名称继续保留用于复现。选择时看完整名称、实际时钟及固定提交；较高 CPU 主频不能替代当前完整系统的资格。
