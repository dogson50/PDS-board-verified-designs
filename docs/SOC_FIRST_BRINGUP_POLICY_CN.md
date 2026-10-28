# v0.6 当前最高优先级：先完成完整 SoC 实板功能，性能后优化

> 2026-10-28 当前任务：用户已授权接入上游P125 C10 NPU。在新本地整合分支上先保持CPU125/NPU50和完整外设，重新验证资源、功能与P&R/STA。冻结V1及CPU175历史物理成果；新候选未获上传授权。下文2026-10-23“仅封存、不开发”属于已完成阶段，不能阻止当前授权整合工作。见 `ACTIVE_GOAL_CN.md`。

> 2026-10-23 历史覆盖规则：V1完整SoC已获用户现场确认并独立封存；它的源码、bitstream及物理工程仍保持冻结。演示已停止并释放板卡锁。

更新时间：2026-10-22 15:33（用户最新要求）。本文件覆盖此前“CPU 175 MHz / CoreMark 5.3 必须先达标，否则不能做整合版”的旧优先级；历史性能基线依旧保留，不得篡改。

## A. 第一阶段——尽快做出真实完整 SoC

目标：在 D750 FPGA 上形成同一组 RTL、PLL、FDC、PDS P&R/多角 STA、bitstream、Boot 固件和板测对应的完整 v0.6 候选，真正运行 CPU、DDR、NPU=1、B044 Ethernet、USB 摄像头视频、HDMI、LCD/GT911、UART/SD/FreeRTOS。现场展示 USB 摄像头→Windows YuNet 画框→B044 Ethernet→FPGA DDR→物理 HDMI，并单独证明 FPGA NPU 有真实计算结果及 Golden 校验。主机 YuNet 绝不能冒充 FPGA NPU 推理。

第一阶段不把“CPU 175 MHz”或“CoreMark/MHz ≥5.3”作为阻止整机首次上板的门槛。可以合法降低 CPU 频率（例如先 125/150 MHz）、NPU 时钟或吞吐率，可以牺牲 NPU 并行度/延迟，可以对 CPU Cache 和视频诊断缓冲做**明确记录、功能不退化且可回退**的临时配置权衡。CPU ISA、Boot/DDR/软件兼容、视频画框、NPU 实际计算与数据正确性不可删除或造假；不得将降配实测说成历史 175 MHz 性能。

## B. 优先处理真实资源瓶颈：适用 RAM 用 BRAM，但不是全部强塞 BRAM

PDS 的 DRM36K/FIFO 即片上块 RAM（BRAM 类资源），**不是一种尚未用到的额外空闲资源**。已有整合实验 DRM 414.5/415、LUTRAM 104185/39500、LUT 208432/159800，块 RAM 和 LUTRAM 均紧张；必须先资源归因，不允许把所有 LUTRAM 强制推断成 DRM。

具体方法：
1. 建立模块/实例存储表，量化 NPU Scratchpad、Tensor/Weight、IM2COL、GEMM、YOLO Post、DMA、CPU L1/L2、视频 FIFO/R0、DDR IP 的逻辑容量、DRM 数、LUTRAM 数、位宽深度、端口、读写冲突和利用率。
2. **BRAM 优先承载确实适合块 RAM 的存储**：容量较大的同步读 RAM/FIFO、宽深度合适且能正确推断的 RAM。修正 PDS 的真实 RAM 模板、端口/字节写使能、同址读写冲突，考虑窄宽拼装/深度调整/存储银行组织；每轮以综合网表和资源报表确认实际映射。
3. 适合 LUTRAM 的浅小状态、寄存器文件或访问模式不适合 DRM 的存储，不强制 BRAM。对于重复 Scratchpad、PE 私有缓存、多读口复制、巨大 IM2COL/后处理暂存区，优先**NPU 降并行 + 时分复用 SRAM + 计算分块 + 流式数据 + DDR 溢出**，接受 NPU 延迟增长。
4. 可对视频非主路径诊断 FIFO、CPU Cache 容量/路数进行受控临时面积实验，但不得破坏摄像头→HDMI、CPU Boot/DDR 和 CoreMark 正确性。永久修改高性能 CPU 配置需留待第二阶段评估；必须在代码与报告中可恢复。
5. 不通过降低目标时钟、伪造 False Path、删除约束、NPU 空壳、仅 NPU=0 控制版、断开 CPU/DDR/HDMI 来掩盖资源或功能错误。降低频率本身通常不减少容量，功能候选依然必须在资源容量和真实时序条件内。

## C0. 当前阶段门禁：资源已合法后立即转 STA/bitstream/上板（2026-10-22 晚更新）

**这是执行顺序调整，不修改 SoC 完整功能和用户现场发布门禁。** 最新 NPU=1/CPU150/NPU50、R0 可选诊断回传关闭、Scratchpad 4×128、保留 CPU Cache 的修复版综合资源已合法：LUT 82,896/159,800、LUTRAM 2,867/39,500、DRM 360.5/415（见 `docs/ACTIVE_PROGRESS_CN.md`，今后以实际新候选报告为准）。**不要再为压低使用率而削 NPU、Cache 或视频主通路**，除非后续真实 P&R 显示局部资源布置/布线问题。

- **物理时序优先**：先读当前最新 P&R 原始日志与 STA JSON，不重复运行已经完成的候选。2026-10-22 22:02 完成的 `A:/PDS-D750-soc150-accfix-20261022-b4d128/STA_SUMMARY.json` 仍标记 FAIL：DDR PHY → CPU Setup -1.846 ns、CPU → DDR PHY Hold -1.394 ns、CPU 同域 Setup -0.817 ns。跨域路径应先判断是否属于安全 CDC 和有效时序约束；CPU 同域真实违例不可通过 CDC 豁免消除。另有 SCF `SDC-2039` 两条无有效起点和未约束 IO 警告，**映射阶段接受 SCF 不代表最终 STA 全部有效**。数据会变化，按实时原始报告执行，不得固化旧数字冒充最新结论。
- 每轮先分类真实违例（同域/CDC/复位/外设 IO），列出最大 startpoint→endpoint、组合/布线延迟、扇出及修复收益；只做最小可回退改动，执行相关 RTL/功能回归与合法 P&R，多角检查 Setup/Hold/Recovery/Removal、未约束端口和约束例外。禁止扫大量 Seed、错误 false path/multicycle、只修报告不修硬件；必要时评估合法 CPU125 MHz 的阶段一候选，但需同一真实 PLL/FDC/Boot 与完整功能验证。
- **尽快进入实板**：仅在初始化内容完整且匹配、RTL/ROM/Boot 固件哈希一致、资源/STA/CDC/必要 IO 检查合格后生成 bitstream；使用既有共享板卡锁同一次会话完成易失 JTAG、UART Boot、DDR、CPU/NPU Golden、CoreMark、Ethernet→DDR→HDMI、LCD/GT911 验证。失败明确记录，不用旧 CPU175、NPU125 或主机 YuNet 冒充新 SoC PASS。
- **Scratchpad 暂缓扩容物理实验**：4×128 作为收敛基线。8×128 在模型 K192 分块工作量下未带来周期收益，却增加 DRM；4×256 直接 K192 在模型中缩短约 16% 周期，值得保留候选，但当前必须先做出可运行 SoC。另需跟踪固定 bank6/7 自动卷积在 4-bank 下不支持的功能缺口；最终网络若依赖该功能，则不能将 4×128 宣称为通用兼容 NPU。仅在有真实目标工作负载或功能约束时再安排物理 A/B。
- 每次回报优先给**当前唯一阻塞、真实结果、下一步高收益动作**，明确区分综合 PASS、RTL 仿真 PASS、P&R/STA PASS、bitstream 以及实板 PASS。不要花大量时间堆叠状态文档或无限期做诊断，而不前进到实板。

## C. 快速闭环，尽量减少阶段一阻塞

现有可用的 NPU=1/125 MHz P&R/bitstream/JTAG/UART Boot 候选可作为**板级排障/阶段一功能起点**，但 CPU DDR/CoreMark/NPU 计算/视频链路尚未验收。175 MHz/150 MHz 资源爆炸的综合日志是问题证据，不能反复只调频率。

顺序：保留并复用已有实板验证的 175 MHz CPU RTL/PLL/FDC/P&R 经验和 CPU 数据库（只读）；确认有效 RTL 与 Boot/DDR/视频/NPU 完整连接 → NPU/整体存储资源归因 → 选择收益最大的可回退 RTL 面积优化 → ModelSim/NPU Golden/CPU+NPU/DMA 视频回归 → 真实 PDS 综合检查 DRM/LUTRAM/LUT → 资源合法且留有适当余量 → 完整 P&R、多角 Setup/Hold/Recovery/Removal/CDC → 匹配 bitstream → JTAG 实板 Boot/DDR/CoreMark/NPU/视频/触摸 → 用户现场摄像头人脸框验收。

复用原 175 MHz routed ADF/物理位置仅在 PDS 工具和新网表**确实支持合法继承时**执行；不支持要保存证据并快速采用可验证的全量布局方案，**不得把研究增量复用变成长时间阻碍第一阶段上板的前置任务**。原 175 MHz 验证工程/bitstream/PDS 保持只读。

## D. 第二阶段——有了能用的 SoC 再恢复性能

在第一阶段 SoC 真正板测验证后，逐步恢复 D750 原独立 CPU 已验证 175.014607 MHz、CoreMark/MHz≈5.351276755 的能力，并在完整整合状态下重新跑 CoreMark、DDR 带宽、STA、功耗/资源及 CPU/NPU/视频并发；再进一步提高 NPU 吞吐和优化缓存。原结果不是 v0.6 现成 PASS。当前不能为了追性能导致第一阶段长期无法布通上板。

## E. 固定发布和分支清理门禁

全部修改只在 `A:\PDS-D750-175-camera-touch` 的 `feat/d750-175-camera-touch-integration` 开发，不碰 `main`、原 175 MHz 成功物理数据库、其他历史验证工作树。保留当前运行 PDS 进程与在途未提交工作。

**用户亲自在物理 HDMI 显示器前确认摄像头实时人脸画框效果，并明确同意上传前，禁止 Git Push、远端更新、合并 main、Tag/Release、删分支。** 允许本地 commit 与整理；发布后分支删除仍须单独批准。Codex 当前/新会话先读根目录 `AGENTS.md`、`docs/ACTIVE_GOAL_CN.md`、本文件、`docs/ACTIVE_PROGRESS_CN.md`、`evidence/ACTIVE_PROGRESS.json`，持续推进，不因某个阶段完成或单个实验失败就停止。
# 2026-10-28 最新执行覆盖：功能优先与 P&R 限时

阶段一先以完整 SoC 功能、资源合法、真实 STA 和可上板为目标：CPU 首先尝试 125 MHz，必要时可尝试 100 MHz 或更低的工程诊断频率；NPU 独立使用 50 MHz 或更低合法配置。CPU150/175 MHz 改为阶段二性能恢复目标，NPU 时钟不能替代 CPU 记录。DDR PHY、Ethernet、HDMI、RGMII、SD 等接口按各自真实协议约束保持。

P&R 采用限时、分级流程：RTL/ModelSim/Verilator/完整 graph74 Golden 和快速综合先筛选；只有 DRM/LUT/LUTRAM 有余量且关键路径可解释的候选才运行完整 P&R。高拥塞候选在保存日志、未布线统计、输入/约束和 SHA256 后可以有序停止，不能把停止点写成 Route PASS，也不能在未完成 STA 时生成正式 bitstream。不得使用虚假 false path、multicycle、删除约束或缩小模型语义换取收敛。

当前 post64 运行已按该规则停止：route 第 60 轮仍有 20,624 条未布线、51,503 条过用，产生 `Flow-0189`/exit `-1` 的主动中止证据；它只能作为拥塞改善实验，不能作为 P&R/STA 候选。

## 2026-10-28 最新执行覆盖：功能优先、允许 100 MHz 诊断

本节覆盖此前 CPU150/175 MHz 硬门槛和“等待 P&R 自然结束”的旧流程。阶段一 CPU 首选 125 MHz，必要时允许 100 MHz 或更低的工程诊断频率；NPU 独立使用 50 MHz 或更低合法配置。低于 150 MHz 的候选不能作为性能定版，但不再阻碍第一阶段完整 SoC 上板。

立即停止低收益的长时间 Route 观察：先完成完整 graph74 Golden、MMIO/IRQ/CDC/复位定向验证、模块级 DRM/LUTRAM 归因和快速综合。仅对资源余量合理且关键路径可解释的候选运行限时完整 P&R 和多角 STA；高拥塞候选在保全证据后有序终止。不得通过缩小模型语义、断开 DMA/DDR 或虚假时序例外取得 PASS。

