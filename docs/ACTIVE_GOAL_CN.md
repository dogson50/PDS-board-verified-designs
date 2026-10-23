# D750 v0.6 SoC 当前主目标

更新时间：2026-10-23

## 当前门禁：现场功能已确认，发布尚未授权

2026-10-23，用户已确认FPGA物理HDMI实时人脸画框、移动跟随、离开/重入、连续观察稳定性和LCD触摸操作/切页正常，原话为“以上功能均正常”。冻结已验收的CPU125/NPU50、NPU=1、4×128功能版本，保持现场演示，不自动启动性能恢复或改动关键文件。验收记录和匹配产物见`docs/ACTIVE_PROGRESS_CN.md`及`evidence/ACTIVE_PROGRESS.json`。

**这次回复只确认功能，不授权发布。** 在用户另行明确允许上传之前，继续禁止Push、main合并、Tag/Release和历史分支删除。后续影响功能的变更必须重新验证并取得对应批准。

## 最高优先级（2026-10-22 最新决策）：先做出能上板运行的完整 SoC，性能随后提升

**阶段一＝功能与资源收敛优先。** 正式 v0.6 必须包含真正工作的 D750 CPU、`ENABLE_NPU=1` PF26 NPU、DDR、B044 Ethernet/摄像头视频 DMA、HDMI、LCD/GT911、FreeRTOS/UART/SD。先解决 RTL 正确性、DRM/LUTRAM/LUT 资源超限、真实 P&R/STA、匹配 bitstream、Boot/DDR/NPU 实算与摄像头 HDMI 人脸画框，使完整 SoC 真正在 FPGA 上运行。**当前不以 CPU 175 MHz、CoreMark/MHz >= 5.3 或 NPU 峰值吞吐为第一阶段阻塞门槛。**

- **允许阶段一降低 CPU 频率到经真实 PLL/FDC/P&R/STA 验证的 125/150 MHz 或其他合法值**，同时降低 NPU 并行度/时钟/吞吐率、增大 NPU 延迟、复用/缩减缓冲。需要时可尝试经过仿真和测量的 CPU Cache 参数临时缩减，但必须保持 CPU ISA、Boot、DDR、软件兼容和真实计算正确性，且将降配清楚标成“阶段一功能候选”，不得覆盖或伪称原 175 MHz CPU 基线。
- **允许且鼓励 RAM 资源合理重构**：检查 NPU scratchpad/weight/tensor/IM2COL、CPU Cache、视频 FIFO 的 RAM 推断和物理装箱；适合的同步大 RAM 可映射到 FPGA 块 RAM（PDS 称 DRM），浅小存储可选择 LUTRAM，过量中间张量可在带宽允许时放 DDR，并尝试 bank/位宽/端口/深度优化。**注意 DRM 已接近满额，不能无条件强制全部 LUTRAM 转块 RAM；以 PDS 实际 DRM、LUTRAM、LUT、吞吐和时序资源报表决定方案。**
- 已知 NPU=1/175 MHz 综合 LUT 208432/159800、LUTRAM 104185/39500、DRM 414.5/415；NPU=1/150 MHz 修正综合也资源超限。**降低 CPU 时钟不能替代面积优化**，先解决存储映射和资源量，再进入合法 P&R。优先从 NPU 面积复用做起，必要时对全 SoC 作小规模可回退资源权衡，避免用空 NPU、假 PASS、虚假时钟约束换成功。
- **阶段二＝在阶段一真实实板验收通过后逐步恢复性能**：以原已验证 CPU 175 MHz、CoreMark/MHz ≈ 5.351276755 为恢复参考，重新评估 CPU Cache、时序与 NPU 并行度。原成果永远只作为历史基线，不得当作 v0.6 已通过的实测。
- **详细可执行规范：** `docs/SOC_FIRST_BRINGUP_POLICY_CN.md` 为当前最高优先级，`docs/CPU_FIRST_NPU_AREA_POLICY_CN.md` 转为阶段二性能恢复参考；两级 AGENTS 必须遵守当前阶段一优先原则。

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

## 175 MHz 已验证物理成果保留与复用（不能阻塞第一阶段 SoC 上板）

**优先复用原 175 MHz 的有效成果，但快速做出可运行的完整 SoC 是阶段一的最高目标；增量复用不可行时不能长期卡住全量 P&R。** 原始工程 `A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10\D750.pds` 与同工程 `prj_tasks\pnr_1\place_route\colorbar2hdmi_ddr_test_route.adf` 是只读基线，不得覆盖。

- 核对冻结 175 MHz CPU 的 RTL/IP/PLL、Cache 参数、RAM 推断、FDC、综合/优化开关、Seed、位置与布线报告、时序关键路径，形成原始文件哈希与 v0.6 差异清单；保留实测 175 MHz、CoreMark/MHz≈5.35 的 CPU 功能/性能优势。
- **优先在基线副本上试验 PDS 2025.2 真实支持的 checkpoint/ADF 数据库继承、增量综合/布局/布线、区域或关键资源位置约束**，尽可能保存 CPU L1/L2 BRAM、关键寄存器与关键路径的优良相对位置和布线策略，避免盲目从零放置。
- 若 PDS 不支持直接继承或新 SoC 网表/布局冲突，必须提供具体工具证据，继续复用已验证的 CPU RTL、真实 PLL/FDC、合法时序约束、RAM 映射和已证实有效的综合/P&R 参数；再进行完整 SoC 合法布局布线，**不能把原布线直接复制或假定会继续通过 175 MHz**。
- NPU=1 资源超限优先优化 NPU RTL/存储/并行度及全 SoC 的合理 RAM 映射；**阶段一可暂降 CPU 频率并尝试可回退且经过功能验证的 Cache 配置**，以优先获得完整可布局、可上板的 SoC。不得覆盖原 175 MHz 成功基线；逐轮记录资源、Fmax、Setup/Hold/CDC 与 CPU/NPU 性能对照。
- 必须保持 CPU/NPU/DDR/视频完整连接、物理引脚和真实时钟正确；旧约束只复用适用部分，新时钟/CDC、IO 必须补齐，不得照抄不适用的 false path/multicycle 或隐藏违例。新的完整 v0.6 bitstream 与实板结果必须重新验证，不得继承旧版 PASS。

## 硬性限制

1. 在用户现场确认 `我确认 v0.6 实板人脸画框效果没问题，可以上传。` 之前，禁止 Git push、远端更新、main 合并、Tag、Release 和历史分支删除。
2. 不修改或清理 `A:\PDS-D750-verify`、`A:\PDS-D750-merge-tmp`、`A:\PDS-D750-CPU-work`、原始 175 MHz PDS 数据库及历史 verified 工程。
3. 禁止 `git clean -fdx`、`git reset --hard` 和未经审计的大范围递归删除。
4. 不使用历史独立工程的 CoreMark、Boot、视频或触摸结果冒充 v0.6 整机结果。
5. 任何 PDS 约束必须反映真实时钟和 CDC；不使用虚假 false path、multicycle 或放宽周期制造 PASS。

## 当前执行优先级（功能先行）

**2026-10-22 夜间阶段更新：以下第 1–2 项属于资源曾超限时的处理顺序，目前修复版 NPU=1/CPU150/NPU50/4×128 已综合容量合法，应执行 `docs/SOC_FIRST_BRINGUP_POLICY_CN.md` 的 C0 门禁——优先修真实多角 STA 与 CDC/IO 约束，再生成合格 bitstream 并上板。最新 22:02 P&R/STA 仍 FAIL（最差 DDR PHY→CPU Setup -1.846ns、CPU→DDR PHY Hold -1.394ns、CPU 同域 Setup -0.817ns；另有 SCF 无有效起点与未约束 IO），不得仅凭面积合法宣称整机完成。Scratchpad 扩容仅在目标网络的实际功能或性能需求证明必要时启动，不影响主线。最新报告如有更新，以原始证据优先。**

1. 找到 NPU=1 完整顶层中 DRM/LUTRAM/LUT 超限的具体实例；优化 RAM 物理映射、NPU 缓冲/并行度及其他非必要资源，保证 CPU/NPU/DDR/视频真实功能。
2. 允许先用合法的 CPU 125/150 MHz 等低频配置并适度降低 NPU 性能；但必须解决面积容量，确保真正能综合并通过完整 P&R/STA。
3. 形成同一 RTL/PLL/FDC/Boot 固件的 bitstream；运行 RTL 回归、共享板卡易失 JTAG 的 CPU Boot、DDR、NPU 实算与视频/触摸真实验证。
4. 用户在真实 USB 摄像头与 FPGA 物理 HDMI 前看到人脸实时画框并亲自确认后，才可申请发布。
5. 以上功能闭环完成后再提高 CPU 频率、恢复原 175 MHz/5.35 CoreMark/MHz 性能及提升 NPU 吞吐。原 175 MHz 布局、时序约束、RTL 优化成果应保存并尽量复用，但不得妨碍快速上板。

## Scratchpad 受控恢复（2026-10-22 用户补充）

先完成当前 `4x128`、CPU150/NPU50 MHz、R0诊断回传关闭候选的初始化检查、ModelSim、综合、完整P&R和多角STA，保留可复现基线。板测项目未完成则保持PENDING。

资源收敛后仅对比 `8x128` 和 `4x256`；各自只改变BANKS或DEPTH之一，CPU、PLL/FDC、Cache、NPU其他参数、视频和综合/P&R选项保持一致。比较LUT/LUTRAM/DRM余量、Golden、可执行负载边界、周期、DDR访问/吞吐及真实P&R/STA。原生tensor路径不使用GEMM scratchpad，其PASS不能单独证明扩容收益，须补充实际访问该scratchpad的工作负载。

只有实测收益成立且资源/时序留有合理余量才选新配置；否则维持当前基线，不强行恢复 `8x256`，不提前把 `8x128` 写为正式答案。参数对照不阻塞完整SoC的Boot/DDR/NPU实算、视频HDMI、LCD/触摸和用户现场验收。

## 完成门槛

只有同一 v0.6 候选同时具备 RTL/CDC 仿真、完整 P&R 多角 STA、匹配 bitstream、CPU/NPU/DDR 板测、真实 USB 摄像头到物理 HDMI 画框和 LCD/GT911 证据，并经过用户本人现场确认，才允许进入 GitHub 发布阶段。
