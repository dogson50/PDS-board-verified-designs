# PDS 2025.2 真实环境探测

- 启动脚本副本：`A:\PDS-D750-pds-scratch-20261022\run_synth.tcl`
- 完整日志：`A:\PDS-D750-pds-scratch-20261022\stdout.log`
- scratch 工程：`A:\PDS-D750-pds-scratch-20261022\D750_LCD_TOUCH.pds`
- 阶段：compile + synth，使用 16 线程；脚本通过 `XINGSHU_PDS_STAGE=synth` 在综合后退出。
- PDS license checkout：PASS；license 文件提示 12 天后失效。
- compile：PASS；综合已进入 `mod-gen` 后优化，尚未结束。
- 关键风险：大量 `Adm-4088` 表示 DRM 不足，NPU/CPU cache/视频 RAM 被拆为 LUT RAM。必须等待综合最终资源汇总后再决定 RTL/参数修复，不能直接进入 P&R。
- 原始 `A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10` 未被写入。
