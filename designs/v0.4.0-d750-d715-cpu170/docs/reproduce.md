# 打开工程、校验与复现边界

## 校验发布包

在本版本目录运行：

```powershell
python tools/verify_release.py
```

脚本检查逐文件 SHA256、比特流哈希、关键证据字段，以及发布目录中不存在 `prj_tasks`、ModelSim `work` 和 `__pycache__`。清单文件为 `SHA256SUMS.json`。

## 工程输入

`project/` 来自 `archives/frozen_source.zip`，包含顶层 RTL、CPU/L1/L2/DDR/外设源、IP 输入、`main170.fdc`、`sd_placement.fdc`、`impl.tcl` 和 `run_full.tcl`。顶层入口是：

```text
project/snapshot/source/colorbar2hdmi_ddr_test.sv
```

原始顶层仍带有历史绝对路径形式的 BOOT_INIT_FILE；在另一台机器上应先复制到独立工作目录并修正路径，再由 PDS ADS 2025.2 打开。不要直接修改发布目录，也不要把新的 `prj_tasks` 或仿真 `work` 写回 Git。

## 复现实验

完整实现归档在 `archives/frozen_project.zip`，可用于检查本次已通过布局布线的数据库。新的完整 P&R 只能复现输入和约束，不能保证得到同一个 seed、路由或 6 ps setup 余量。建议先校验 bit，再在独立工作目录运行综合、布局、布线和 timing report。

PDS 配置：PG2L200H-6-FBB676、CPU/总线 170 MHz、NPU=0、normal、seed 5、strategy 0、fanout guide 64。D750 的差异只有 hold 目标 100/50 ps；不要将它误写为 performance mode。

## 上板

选择 `bitstream/D750_D715_HOLD_MARGIN_100_50.sbit` 做易失配置，UART 使用 921600、8N1。板级原始记录和可复核 JSON 位于 `evidence/board`。本归档没有 Flash/SD 写入动作；实板验证后恢复了原始 SRAM 初始化程序。
