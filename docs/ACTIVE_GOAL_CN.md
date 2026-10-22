# D750 v0.6 SoC 当前主目标

更新时间：2026-10-22

## 唯一交付目标

基于已实板验证的 D750 175 MHz CPU 物理实现，整合 B044 USB 摄像头/以太网、DDR 视频 DMA、HDMI、LCD/GT911、FreeRTOS 和 **ENABLE_NPU=1 的 PF26 NPU**，形成同一 RTL、PLL、FDC、PDS 数据库、bitstream 和验证证据对应的 v0.6 SoC 候选。

最终演示必须由用户本人站在真实 USB 摄像头前确认：人脸进入、移动、离开和重新进入时，物理 HDMI 画面中的检测框能够实时跟随、消失和重新出现，连续运行无明显花屏、卡死或长时间中断。主机 YuNet 画框与 FPGA NPU 推理必须分开标注；主机检测不能代替 NPU 实测。

## 固定基线

- 工作树：`A:\PDS-D750-175-camera-touch`
- 分支：`feat/d750-175-camera-touch-integration`
- CPU 175 MHz 物理参考：`A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10`
- CPU 验证归档：`A:\PDS-D750-CPU-work\experiments\d750-baseline-20261019\evidence\fmax_20261020`
- PDS：`A:\pango\PDS_2025.2-ads\bin\pds_shell.exe`
- ModelSim：`A:\modletech64_2020.4\win64\vsim.exe`

## 硬性限制

1. 在用户现场确认 `我确认 v0.6 实板人脸画框效果没问题，可以上传。` 之前，禁止 Git push、远端更新、main 合并、Tag、Release 和历史分支删除。
2. 不修改或清理 `A:\PDS-D750-verify`、`A:\PDS-D750-merge-tmp`、`A:\PDS-D750-CPU-work`、原始 175 MHz PDS 数据库及历史 verified 工程。
3. 禁止 `git clean -fdx`、`git reset --hard` 和未经审计的大范围递归删除。
4. 不使用历史独立工程的 CoreMark、Boot、视频或触摸结果冒充 v0.6 整机结果。
5. 任何 PDS 约束必须反映真实时钟和 CDC；不使用虚假 false path、multicycle 或放宽周期制造 PASS。

## 优先级

1. 核对 v0.6 CPU/NPU 顶层、PLL、FDC、Boot 镜像、地址映射和参数一致性。
2. 解决 CPU Boot、DDR/CoreMark、NPU DMA/MMIO/IRQ/结果校验的真实阻塞。
3. 在原 175 MHz 工程副本上验证合法的增量实现/位置继承；不可行时保存工具错误证据，再执行完整 NPU=1 P&R。
4. 完成与正式配置一致的 RTL 仿真、PDS 多角 STA、匹配 bitstream。
5. 通过共享锁进行易失 JTAG 板测：CPU 测频、DDR stress、CoreMark、NPU 计算、视频 HDMI、LCD/触摸及并发复位恢复。
6. 准备现场演示和中文复现说明；达到门槛后停止可能影响演示的修改，等待用户现场确认。

## 完成门槛

只有同一 v0.6 候选同时具备 RTL/CDC 仿真、完整 P&R 多角 STA、匹配 bitstream、CPU/NPU/DDR 板测、真实 USB 摄像头到物理 HDMI 画框和 LCD/GT911 证据，并经过用户本人现场确认，才允许进入 GitHub 发布阶段。
