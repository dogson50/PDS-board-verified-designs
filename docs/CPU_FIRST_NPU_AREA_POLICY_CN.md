# v0.6 CPU 优先、NPU 面积让步策略（用户最新要求）

更新时间：2026-10-22
适用范围：`A:\PDS-D750-175-camera-touch` 的 `feat/d750-175-camera-touch-integration`，覆盖与之冲突的旧 NPU=0、CPU 降配或优先降频方案。

## 核心决策（最高优先级）

**优先保护已经实板验证的 D750 CPU 能力：175 MHz，CoreMark/MHz 基线约 5.351276755（用户口述约 5.3）；在不削弱 CPU 微架构及性能基线的前提下，允许适当牺牲 NPU 并行度、吞吐量、延迟及片上缓冲规模，快速实现 NPU=1 的完整 SoC 合法综合、布局布线和实板功能收敛。**

- 175 MHz 与约 5.35 CoreMark/MHz 是已验证的独立 CPU **基线/整机验收目标**，不是当前 v0.6 整机已通过的性能。最终整机仍须同一 RTL/PLL/FDC/bitstream 实测并重新跑 CoreMark（含 CRC、编译选项、CoreMark/s、CoreMark/MHz）。
- **禁止用减小 CPU L1/L2 Cache、削减其路数/容量、停用关键旁路或改变 CPU ISA/核心参数等方式换资源**，除非先证明与原 175 MHz CPU 性能/功能等价且取得用户明确批准。不要用降 CPU 频率作为默认正式交付方案。
- CPU 关键结构、原 175 MHz 物理实现和优化成果优先保护；要检查 CPU L1D/L2 BRAM 是否因 NPU 占据 DRM 而被挤成 LUTRAM，并将所需块 RAM 优先留给 CPU。
- 正式整合必须 `ENABLE_NPU=1`、真实 NPU 计算功能存在，不能留 MMIO 空壳、假完成信号、常量运算或只综合空模块。主机 YuNet 画框不能冒充 FPGA NPU 推理。

## 资源优化排序与允许的 NPU 性能取舍

1. **先排除配置/综合映射问题**：核对 CPU/NPU PLL 与 FDC 匹配、RAM 推断/双口读写语义、无意的存储复制、NPU scratchpad/tensor/weight/IM2COL/YOLO Post、视频 FIFO/R0 诊断缓存的综合报告；按照真实 RAM 实例归因 DRM/LUTRAM/LUT。
2. **NPU 优先换面积**：允许减少 PE/MAC 并行通道数或同时执行单元、降低 tile/batch 大小、缩小可安全缩小的 scratchpad、时分复用计算单元与存储端口、流式/分块处理并复用中间存储，必要时将合适的中间张量转移到 DDR；接口 ready/valid、DMA 仲裁和反压必须正确。
3. 可以接受 NPU 执行更慢、延迟增加、吞吐量下降；**不能牺牲计算结果正确性、必要的算子支持、Golden Reference、DMA/MMIO/IRQ 或影响 CPU/视频链路**。量化每项 NPU 吞吐损失（任务周期、吞吐量、访存带宽）及资源收益。
4. NPU 时钟频率降低有助于 NPU 时序，但**不会自动减少 RAM/LUT 资源**；必须以 RTL 面积变化和 PDS 综合资源实测证明是否节省。NPU 保持合法独立时钟与 CDC。
5. 附属视频诊断/R0 缓冲可在不影响真实 USB 摄像头→B044→DDR→HDMI 画框验收的前提下考虑精简；不得破坏用户要求的主视频功能。
6. 不把不同 PLL、不同 RTL/FDC、NPU=0、不同综合参数或旧版证据混作一次 A/B；不要继续盲目扫 Seed。

## 收敛与验证闭环

- 当前阻塞基线：NPU=1/175 MHz 综合 LUT 208432/159800、LUTRAM 104185/39500、DRM 414.5/415，已超器件资源，必须先解决面积/存储映射才能合法 P&R。
- 正在运行的 `A:\PDS-D750-pds-scratch-150-fix2-20261022` 为**诊断/功能过渡候选**；严禁中断或混用其输出。较低 CPU 频率可用于诊断或暂存过渡证据，但**不得在未经用户另行批准的情况下替代“保留 175 MHz CPU 能力”的最终目标**。
- 每轮：RAM/单元归因 → 最小独立 RTL 改动 → NPU Golden/CPU+NPU/共享 DMA 回归 → 相同配置综合资源对照 → 资源合法后 P&R、多角 STA → 实板 CPU 175 MHz/CoreMark/DDR/NPU/视频并发验证。先追求明确的大幅资源回收，避免长期抠低价值微优化。
- 对 CPU 性能的验收必须对照原 175 MHz 基线，解释 CoreMark/MHz、CoreMark/s、CPU Cache、DDR 带宽、视频/NPU 争用和运行稳定性；任何无法维持目标的结果标为 FAIL/PENDING，不虚报。
- 保留独立 175 MHz 已验证数据库、历史 bitstream 和重要证据。当前开发仅允许本地 commit；**用户现场验证 HDMI 实时人脸画框并明确批准前，禁止 push、合并 main、Tag/Release 和删除分支**；发布后删除历史分支仍须用户另行批准。

## 执行指令

Codex 当前/新会话必须先读本文件与 `docs/ACTIVE_GOAL_CN.md`、`docs/ACTIVE_PROGRESS_CN.md`、`evidence/ACTIVE_PROGRESS.json`，继续现有唯一整合主线。以“保护 CPU 175 MHz/5.35 CoreMark/MHz，主动牺牲 NPU 性能换面积及资源余量”作为接下来综合前 RTL 优化的优先决策；不得停留在仅有分析或汇报。
