# 当前目标：D750 SoC V1 封存与安全整理

更新：2026-10-23。用户最新指令覆盖历史自动推送/发布安排。本轮不启动 V2，不改变验收版设计。

## 已验收版本

CPU125/NPU50、`ENABLE_NPU=1`、Scratchpad4×128、CPU Cache 未削减、R0 UDP 诊断回传关闭。CPU 实测125.010987 MHz，Performance 5.390546746 CoreMark/MHz、673.877571 CoreMark/s。Windows YuNet 检测/画框，经 B044 Ethernet→FPGA DDR→物理 HDMI 显示；FPGA NPU 另行执行真实计算及 Golden。

用户已回复“HDMI 实时画面和人脸框正常，继续现场检查触摸”，随后对触摸切页、动态框跟随/离开/重入和连续稳定性回复“以上功能均正常”。原始记录保留于设计 evidence 的 `USER_FIELD_CHECK_20261023.json`。`bc651eec2a025d032d32694437caea03b991dbbf` 是已冻结验收提交。

## 本轮授权与顺序

1. 在现有工作树 `A:\PDS-D750-175-camera-touch` 封存源码、固件、PLL/FDC、最终 ADF、sbit、参数、SHA256 与现场证据。
2. 使用独立分支 `feat/d750-soc125-host-yunet-v1`，完成交接元数据、中文 README、恢复工具及本地复现检查；不复制工程。
3. 仅正常 Push V1，核对远端 SHA。main 不变，不创建 Tag/Release，不 force push。
4. 审计独有提交、可恢复性、工作树占用与队友依赖。完全被 V1 覆盖且已保全的原 integration 分支可以删除；不明依赖/独有成果/受保护分支保留并列出。
5. 白名单清理可重建 ModelSim/PDS 缓存、重复临时项目；必要输入、失败原因和关键证据先归档并校验。保护历史 verified、原175 MHz物理成果与队友项目。
6. 记录最终远端分支、工作树、归档路径/哈希、删除清单、释放字节和待人工决定项目。

用户已明确允许停止远端演示供队友用板。演示已通过 STOP 流程退出、共享锁释放；保留运行目录，不重新抢占板卡。

## 禁止事项

不修改主仓库 `A:\PDS-board-verified-designs` main，不删除他人在用分支、未归档独有成果、受保护历史基线。不使用 `git clean -fdx`、`git reset --hard`、force push 或未经审计的批量删除。不修改验收 RTL/PLL/FDC/固件/bitstream。不得把主机 YuNet 宣传为 FPGA NPU 人脸识别。

历史参考：`A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10` 及 `A:\PDS-D750-CPU-work\experiments\d750-baseline-20261019\evidence\fmax_20261020` 必须保留。

## 完成标准

V1 远端分支正常上传并核验，验收二进制哈希不变，交接检查通过；安全清理真实执行且可恢复；报告少量暂留项目。main 不合并，V2 不启动。下一轮功能更新需新的验收与上传授权。
