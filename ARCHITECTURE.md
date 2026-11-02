# D750 / C10 RISC-V Vision SoC — 架构基线与演进章程

> **版本**：ARCH-v0.3（2026-10-31；状态更新2026-11-02）　**状态**：RC1/原视频RC2冻结；原RC2同次CPU/R0/HDMI三帧及rearm为SIM资格。独立诊断位流`39f00f93...`已真实配置/DONE=1，完整Ethernet720p单帧→W0 clean commit→DDR逐像素/CRC→R0→HDMI彩条实板通过，用户确认可见。原`fae3063e...`600帧实验5760像素前缀失败保持，未证明历史根因；持续视频/NPU竞争尚无实板资格。无SD→Graph74、Camera/NPU检测框实板资格，外部IO/独立DRC未正式签核。当前证据`evidence/C10_RC2_VIDEO_BOARD_20261102/`，旧基础冒烟及所有失败原件保持。本文件不构成新增任务授权。
> **工程**：A:/PDS-D750-175-camera-touch　**开发分支**：feat/d750-soc-p125-c10-integration
> **使命**：让 D750 RISC-V CPU 与真正执行目标视觉模型的 FPGA NPU 构成可验证、可布通、可上板、可演示的 SoC；V1 仅是保底交付。
> **核心原则**：战略稳定、接口清晰、微架构可证据驱动地演化。不能“想一出是一出”，也不能因既有设计沉没成本而拒绝必要变更。

**2026-11-02当前资格补充**：39f00f93...已通过真实720p三帧bank0/1/2及CPU→NPU op0/op1全部2457600B逐字节数值板测。随后完整Graph74单帧另获授权并实板PASS：9280B固件、CPU装载3169088B真实权重/Bias，4367段物理读回CRC正确，仅另清零2368B事务尾部、不预填计算输出；真实CAM0/W0输入、74层CRC全部一致、六个头1209600B逐字节一致，实际4371456000次MAC及后处理8400位置/零检测与彩条Golden一致。活动36505911周期、整次757530390周期（包含CPU逐层CRC/命令/日志），不宣称生产FPS。49份远端文件SHA及原始UART重建通过；IRQ为MIE关闭轮询领取，不是ISR重入资格。证据`evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/RESULT.json`；prefix失败/成功独立原件保留。未改RTL/位流/P&R，锁与串口已释放、保留N74_PASS。尚无SD装载、连续NPU rearm、非零检测框或最终face模型实板资格。

**2026-11-01板级合同补充**：USB V1.2手册/CORE与BASE定位图提供676设计依据，客户版BASE SCH仅连接器三页，不能推定完整BOM/CORE DDR拓扑或现场修订。PCB的RTL8211E-VB与手册RTL8211F-CG存在未解码的实例/库差异，须通过顶标/PHY ID区分；无可信几何/介电参数时不发布走线时延。RC2的17个L6/L7 LCD/Touch脚配置3.3V，须核对J20/J24和附件，FMC摄像头2.5V建议不可直接混用。当前矩阵为`evidence/C10_BOARD_USB_20261101/BOARD_IO_CONTRACTS.json`，冻结旧矩阵不覆盖。首测CPU/UART/DDR可排除Ethernet，不授予RGMII/SD/完整IO/BOARD资格。原Boot→UART下载→CPU uncached DDR组件PASS，未改变正式RTL/约束。

**2026-11-02隔离视频诊断**：接收、W0及R0增加被动四域快照候选，CPU只读`0x10003800`触发观察器锁存，`0x10003900`起读四个域的保持银行；不清计数、不控制FIFO/DMA/commit。每域请求/ACK两级同步，完整应答后发布，缺时钟超时锁定失败；帧序号只采集实际有效take。1280×10真实1400B包/FCS及两帧逐像素/故障回归通过，未复现实板5760首错。诊断版57971 LUT/51416 FF/241.5 DRM/156 APM；首次Route后Setup失败，独立时序修复版已100033网络全通、双角Setup/Hold/Recovery/Removal及HDMI27×4通过，位流39f00f93...已生成，等待新易失配置授权。最后一次Seed5/decon1布局最坏306.87%、>100窗口35、>200窗口9、线长895154，较冻结版拥塞/线长恶化，不能称物理优化；保留用于故障观察的合格实现。2/3/4号读客户端RTL恒不发请求，布线后无响应RAM/rd_data，仅残留指针；只对其真实Gray首级施加4ns界限，级2及普通路径正常计时。冻结RC2不变；本次实验三个中间ADF因输出隔离错误丢失，原报告及独立pre-hold Route存档保留，恢复记录可追溯。证据见`evidence/C10_RC2_VIDEO_CONVERGENCE_20261102/`，均不升级实板视频或独立DRC/外部I/O资格。

**2026-11-02单帧实板闭环**：诊断位流同次收到1317个CAM0包、921600像素、1440个W0分块、115200 native beats、7200 AW/B，clean commit=1，所有故障计数增量0；bank0全帧逐像素正确、CRC `1a0dabc3`，R0实际take=20082259，用户确认彩条。网络Frame ID0与RFIFO_VIDEO本地commit序号1独立；主机原判据误将两者相等导致FAIL，原日志及退出码不覆盖，仅离线修复判据并保留7项回归。未修改RTL/位流/刺激/Golden。真实综合可达性审计保留CPU/Cache/Boot/SD/DDR/Ethernet/Video/HDMI/Touch/NPU及DMA，Tile为128个packed dual-INT8 MAC实例（256MAC/周期）；156个APM总量不等于MAC实例数。综合57971LUT/51416FF与Route Opt62320LUT/50758FF为不同统计阶段，DRM241.5/APM156一致。下一验证为现有位流有界三帧，其后最小真实NPU计算；不据单帧结果宣称旧连续故障根因已消除。

**2026-11-02三帧实板**：同一39f00f93...诊断SRAM镜像、3032B只读固件、同一sender进程，网络ID0/1/2分别commit到bank0/1/2，本地序号1/2/3。三帧各921600像素全匹配，CRC为1a0dabc3/6144d529/56a4c0a3，故障增量0且新描述符稳定R0完整区间通过；58份远端文件SHA核验。串口/服务关闭、字节锁释放。此为ACK门控好帧，不授予持续10FPS、bank2→0回绕、坏帧恢复或NPU资格；旧600帧失败原件及未定根因保持。证据`evidence/C10_RC2_VIDEO_THREE_FRAME_20261102/RESULT.json`。下一项只推进真实权重CPU→NPU prefix数值板测准备，不改当前RTL/频率/物理实现。

## 0. 怎样使用本文件

**历史视频收敛范围（2026-11-02，已推进至三帧PASS）**：45498ee的1280×4诊断资格不足以覆盖5760像素首错；随后扩展到10行并完成独立诊断实现与真实三帧资格。当前只推进NPU模型数值实板，不恢复旧综合/视频实验授权；以`docs/ACTIVE_GOAL_CN.md`为入口。

**本文件是架构决策基线（Architecture Charter），不是一份持续运行的 Codex Goal，也不是可绕过任务授权的操作命令。** 每个重大 RTL、模型、存储、时钟或 P&R 方案必须先检查这里的系统契约，再在单独明确的执行任务中验证；发现证据与架构冲突时按第 11 节修订，不得默默背离、也不得把它当作永不变化的教条。

权威顺序：**用户最新明确要求及比赛正式文件 > 经哈希锁定的 RTL/模型/实验事实与安全边界 > 本文件中“硬约束” > 当前经批准的架构决议（ADR）> 当前任务范围及试验计划 > 历史建议**。如冲突，先记录冲突和证据，再提出/实施获授权的变更。架构的“候选/目标/假设”不高于实际网表或板测。

- 根目录 ARCHITECTURE.md：稳定的系统结构、预算、决策准则、变更规则。
- docs/ACTIVE_GOAL_CN.md、evidence/ACTIVE_PROGRESS.json：**当前**实验的授权边界与状态；其中历史段落不覆盖最新明确指令。
- evidence/*/RESULT.json 和原始 PDS/仿真报告：可追溯的实验事实；本文件不替代原始证据。
- 重大结构改变，按第 11 节登记 ADR。新实验不得擅自标记已验证版本为 PASS。

## 1. 面向比赛的系统目标与取舍

### 1.1 不可牺牲（硬约束）

1. **赛题一主体是 CPU**：保留真实 RV32I 指令集语义、至少三级流水线、数据与分支冲突处理、UART/GPIO 等基本外设、真实 CoreMark v1.0；CoreMark 测试时间不少于 10 秒。分开记录 CoreMark/MHz、有效 Fmax、CoreMark/LUTs，不能用历史独立 CPU 或 V1 数据冒充新 SoC。
2. **最终 AI 应用必须在 FPGA NPU 实际执行**：真实模型权重、特征数据、算子数值、后处理检测记录均从 NPU/DDR 真实产生。Windows YuNet、主机生成检测框、模拟 MMIO、预填 Golden 输出仅可作为明确标注的演示/仿真阶段，不是最终 AI 验收。
3. **应用链路完整**：视频输入（按最终合法板卡接入路径）、预处理、模型装载、CPU 调度、NPU 执行、DFL/NMS 或实际模型所需后处理、OSD/HDMI 真实画框、DDR/SD/中断/异常处理可复现。以用户现场验收为目标。
4. **数字设计正确性高于表面 PPA**：AXI/CDC/Reset/Fence、数据一致性、RRESP/BRESP、Cache/DDR 地址与 Boot INIT、真实时钟/约束不可作假。以同源比特流和板测闭环为最终证据。
5. **保护资产**：main、已验证 V1、独立 CPU175、冻结 Golden、上游项目、PDS 已验证物理数据库与共享板卡均不因架构实验遭覆盖；不自动 Push/Merge/Tag/编程板卡。

赛题高级能力包含 Cache、预测/异常与 AI 加速的更高阶评价；尽量保留已经完成的 CPU Cache、分支预测与 IRQ，不因节省几块 RAM 就轻易退化。**第一阶段可选合法 CPU125/NPU50 功能基线，随后在完整 SoC 上争取 150/175 MHz；独立 175 MHz 历史能力不是当前 C10 已达指标。**

### 1.2 可以特化、可以调整（需要证据）

- NPU 可只支持**冻结的目标模型族**实际使用的卷积、Concat/Upsample/Pool/量化/激活/后处理，无需通用 ONNX 任意图执行器；调度可用 ROM/微码静态生成。
- PE 并行度、数据流、局部 SRAM Bank、Tensor 物化/融合、DMA 命令格式、后处理的硬件/CPU 分工可以调整，前提是数值、吞吐和真实可布通性成立。
- 使用 FreeRTOS 或较简洁的裸机调度是实现选择，不是赛题必须项；迁移须保住 SD/FatFs、IRQ、超时恢复、CoreMark 与视频时限。
- 分辨率、网络宽度、类别数、模型种类**可以作为系统级设计空间重新评估**，但模型切换要求重新确认准确率、权重来源、量化、Goldens、性能与交付功能，不能偷换检测目标。

### 1.3 不追求

不追求支持任意网络、通用 Linux、任意输入形状、最高理论 TOPS、74 层空间全部展开或“模块级最省资源”。**优先级为：正确的实际模型 → 可布通/可上板 → 可观测完整演示 → 在约束内提高吞吐/CPU 指标。**

## 2. 工作负载与证据边界

| 项目 | 已知值 / 当前状态 | 资格 |
| --- | --- | --- |
| 当前参考网络 | YOLOv8n，74 个图算子，63 个卷积；Ultralytics 8.0.196 | 冻结参考合同，不是最终人脸模型身份 |
| 当前参考输入 | bus.jpg；1280×720 → 640×360 letterbox 到 640×640 | Golden 的输入/预处理合同；尚非连续板级相机帧 |
| 卷积计算量 | 4,371,456,000 MAC/帧 | 由 Graph/独立 oracle 对照的确定性模型 |
| 当前分类 | 80 类 COCO 参考头，Golden 检测包括 class 0、5；**没有单独 face 类别** | 不得声称已实现人脸检测 |
| 模型部署 | 72,378,368 B 逻辑初始化，18,342,912 B 实际 SD 数据，54,035,456 B ZERO | CPU125 + FatFs + 原生 SD/共享 DMA/RTL DDR 模型全字节/CRC PASS，非实板 |
| NPU 计算 | CPU/FreeRTOS 预加载模型的 Full74 数值 Golden、双输入响应有独立 PASS | SIM_ONLY，不可与独立 SD 装载拼为同次 PASS |
| 连续计算与显示 | 同次真实CPU/W0 DDR/Graph74/post/R0/HDMI三帧，连续固件三次rearm后第四次start等待新租约 | RTL_DDR_MODEL，静态权重SIM_ONLY；未包含同次SD、CAM0网络或物理摄像头 |
| 完整部署 | 同次 FreeRTOS SD 装载 → Graph74、真实摄像头及 HDMI 检测框 | **待验证；不可拼接独立PASS** |

**模型冻结门 G-MODEL**：必须独立核验实际 checkpoint SHA、类别索引、输入尺寸/色彩、训练/验证数据、检测精度、量化尺度/溢出/舍入规则、后处理映射，产生可重现参考输出。演示若要求“人脸检测”，必须找到/训练并验证真正的 face checkpoint；当前 person 参考模型可继续服务 RTL 设计，但不能被当成最终应用验收。

在最终模型身份确定前，**只冻结加速器的算术正确性、数据宽度、访存协议及可重新生成的描述符接口**；不要将 bus.jpg 或 80 类结果硬编码成新 SoC 永久结构。新模型应通过受版本控制的模型清单生成：graph + quant + layout + memory map + microcode + Golden + hashes；变更模型时一起重生成/复核。

## 3. 系统边界与顶层数据路径

~~~text
                     ┌─────────────────────────────────────────┐
                     │ D750 RV32I CPU / L1-L2 Cache / Boot    │
SD/FatFs ----+------>│ MMIO · 驱动 · IRQ · CoreMark · 看门狗    │
             │       └───────────────┬─────────────────────────┘
             │                       │控制/状态/任务/地址合同
             v                       v
       ┌───────────────────────────────────────────────────────┐
       │ 共享互连 + 现有 DDR 控制器/PHY + DMA 物理所有权       │
       │  静态权重/Bias常驻 · Camera帧 · Tensor · 视频帧缓冲   │
       └──────────────┬────────────────────────┬───────────────┘
                      │                        │
         ┌────────────v────────────────┐  ┌──v────────────────┐
         │ Graph 专用 NPU 子系统        │  │ Camera/Ingress    │
         │ 描述符/微码调度              │  │ 帧所有权、缩放量化│
         │ Load / Execute / Store      │  └────────┬──────────┘
         │ Patch/Line SRAM + Weight SRAM│          │
         │ 本地 Compute Tile(s)        │<──────────┘
         │ 局部 Psum / 重量化 / 激活     │
         └────────────┬────────────────┘
                      │真实输出 Tensor/检测 Head
         ┌────────────v────────────────┐
         │ Post: DFL / Class / NMS     │
         │ 实际检测记录 → CPU/OSD       │
         └────────────┬────────────────┘
                      v
               HDMI / LCD / Touch
            （以真实帧上的检测框验收）
~~~

这是**功能边界图，不是已实现互连/时钟布置图**。保留原 CPU、DDR/PHY、SD/Camera/HDMI/Ethernet/LCD/Touch 的已验证 IP 和协议；优先替换 NPU 内部计算/缓存/调度，不在第一版同步重写整个 SoC 或 DDR IP。

**接口优先**：模型清单、NPU MMIO、IRQ、DMA owner、CPU uncached alias、Tensor 地址、视频帧所有权、Reset/Drain 为跨团队稳定契约。必要时设计兼容适配层，禁止多个候选各自私改互连和固件地址图。固件只读模型版本/CRC，经合法协议发现与启动 NPU；不能假定 fence 自动清理 CPU Cache。

## 4. NPU 微架构原则：先数据流，再确定计算阵列

1. **从访问代价倒推结构**。每层量化 MAC 数、K/输出通道/空间块、权重驻留时间、输入 patch 的重读次数、Psum 生命周期、DDR 命令长度与数量、片上 RAM 端口冲突，必须在改 RTL 前有一张逐层统计表。
2. **局部性先于峰值并行度**。优先在 FPGA APM 列附近布置有独立地址发生器/本地 SRAM 的 Tile，限制长距离 A/B 512bit 总线、全局宽退休网络、高扇出广播；寄存器减少和曼哈顿距离减少不能直接推断 Route 改善。
3. **对不同算子使用恰当数据复用**。3×3/早期大图层优先 line/patch-buffer 和跨相邻输出共享输入；1×1/多通道层优先输出组权重驻留与 Psum 局部化。至少比较 Weight-Stationary、Output-Stationary、Row/Spatial Reuse，在同资源与 DDR 合同下选合理折中；不强制对全部层采用单一 loop order。
4. **片上 RAM 是有端口/行为约束的物理宏**。每个 A/B/Psum Bank 必须声明 bit 容量、宽×深、1R1W/其他端口、读延迟、byte enable、同址读写优先级、复位、跨上下文所有权和 PDS 实际 DRM/LUTRAM 映射。不能只按总 bit 数计算“必然节约 DRM”。
5. **DMA 的“命令率”与“字节带宽”同等重要**。避免为了折叠 PE 把数据访问改为百万级短 burst；尽量连续大块搬运到局部 SRAM，允许局部地址重排/批量转置，但必须量化暂存容量和写端口，并检查 AXI 4KiB 边界、READY/VALID、写响应与反压。
6. **Load/Execute/Store 可解耦，但同步必须显式**。可模仿 Gemmini 的功能分工，不移植其 RoCC/TileLink；本设计沿用 D750 MMIO/AXI/既有 DMA。使用依赖标志/Scoreboard、generation、Fence、Backpressure，杜绝生产者提前覆盖。
7. **不变的是结果语义，不是历史微架构形状**。允许改变流水层次、并行度、各阶段访存和周期，只要新 Golden/数值参考、软件协议和可接受时延成立；旧性能/并发覆盖若属于实现特性，应加新合法性验证，不能直接删除断言冒充 PASS。

### 4.1 保留的候选设计空间，而不是立即冻结一款 Tile

- **H0：现有 C10/fanout128**。保留为代码/模型/接口与失败物理证据参照，不是可发布 Route 完成基线。
- **H1：单个 16×16 局部 Tile、Graph 专用调度**。可能大降 APM/DRM，但高延迟和百万短命令风险最大；仅为探索假设，**不是当前最终架构决定**。
- **H1当前验证边界（ADR-04）**：可维护SV实现Concat静态地址映射及Add/Pool/Upsample，SIM_ONLY新74/63/4和实际post通过；31.900342M周期，图读写118.631472MB、58452读命令，post另1.2096MB。图kernel实测59.5DRM/135APM/12098LUT/3577FF，不含CPU/post/native DMA/CDC。1x1用4行环形、3x3仍8行，物理深度未增。结果只允许接口集成，非整机/物理资格；见`experiments/vision_graph/ADR.md`。
- **H1 native边界（ADR-05）**：原MMIO CDC、Camera reader/ingress/mirror、tagged reader、writer和post接入新kernel；原始RGB及静态模型SIM_ONLY初始化，实际生成TILE4/resize，无中间Golden预载。新74/63/4、原始数值、RRESP/BRESP fail closed及两工具控制通过；32.566571M周期，native AXI读103.668288MB/写25.337600MB、AR221543/AW=B119106。endpoint模块实测77.5DRM/152APM/29205LUT/17024FF/4183LUTRAM，不能投影SoC。新ID50313701与实际peak256需隔离固件适配；未取得新CPU执行、同次SD推理或连续帧资格。见`experiments/vision_native/ADR.md`。
- **ADR-05整机实测边界**：同源完整SoC为54716LUT/47977FF/241.5DRM/156APM/5501LUTRAM，正确Boot INIT解码及141份非NPU源/约束SHA通过。同Seed5/decon1 Place最坏256.56%、超100/200窗口35/6、线长755841，相对冻结参照下降13.73%/57.32%/71.43%/69.76%；APM/DRM占位80/244。唯一Route307.672秒完成，0未布线/0重叠节点；KEEP架构，不以单一拥塞阈值否决，也不将Route成功当STA通过。实际slow/fast报告的CPU/NPU同域Setup最差+0.446/+1.186ns、Hold最小+0.014/+0.013ns，但跨域、DDR PHY及IO仍未签核。新固件仅构建未执行，旧CPU Full74/SD/BOARD资格不可继承。下一步先对当前已布通数据库完成CDC/DDR/IO签核，再考虑同源bitstream；不再增加无依据的PE实验。
- **H2：少量物理局部化 Tile（如 2 个）、共享 Burst staging + 近端 SRAM**。以局部化与推理帧率折中，需先证明本地互连、DMA 需求、DDR 负载与物理宏布置。
- **H3：保留适度并行度、重点改 patch 重用/Bank/返回路径**。如果真实带宽/重排代价压倒单 Tile 的资源收益，则优先 H3。

选择只允许在**同一模型、时钟与预算口径**下进行 Pareto 比较。先软件/RTL 访问计数与模块级 PDS 样机，尽量排除低价值候选；每次只推进**一个**完整模型/整机 Place 重试，不同时开展多个重构。全图 K-replay 不具备目前的交付资格：r2 最终覆盖失败、r3 限时运行仅 op0..70；它不是“已经证明算术错误”，也不能从模块 APM 减半推出全 SoC PPA。

## 5. 性能与数据通信预算（全部标明性质）

- **计算下界**：参考 YOLOv8n = 4.371456 GMAC/帧。50 MHz 下，1 FPS 的理想必要吞吐约 87.4 MAC/周期；5 FPS 约 437.1 MAC/周期（均未计利用率损失）。256 MAC/cycle 的单 Tile 在完全无停顿时最短约 17.076M 周期 = 0.34152 秒/帧，即最多约 2.93 FPS；实际还要加入装载、retirement、DDR、后处理、帧输入等待。
- **目前专用单 Tile 分析预算**：约 19.1991M compute+retire 周期、171.024 MB 32B 对齐 patch 读取上界、约 1,489,650 条 patch 行请求、整帧约 204.89 MB payload，估计约 1–1.54 FPS。**仅解析模型产生的预算，不是 DDR 仿真或板测**。
- **上述短patch方案已由行复用原型替代为研究方向**：640单Tile约130.08MB/帧、50200输入命令是包含预处理/后处理的修正预测；实际层回放已验证128bit逻辑突发和环形Bank，但未证明共享DDR吞吐或完整图。r1模块61.5DRM/163APM；旧150APM单指标淘汰由最新Pareto授权替代。ADR-03的M16递推AGU+统一输出读端口实测54DRM/144APM/10970LUT/3333FF，两工具20例通过；选择图级适配，不继承整机/物理资格。不能沿用旧228–260DRM整机预算作为新测量。见`evidence/C10_ROWTILE_PARETO_20261030/COMPARISON.json`。
- **性能指标须双轨**：CPU 记录真实 CoreMark/MHz、Fmax、CoreMark/LUTs；NPU 记录推理 latency、稳态 FPS、MAC 利用率、DDR 有效字节/命令、P95 burst 长、stall 原因、视频丢帧、资源与时序。FPS 不等于 HDMI 帧率。
- **基于反证的设计调整**：如果目标展示需要 ≥5 FPS，而当前模型+NPU50 在物理容量内不存在可实现的 MAC/带宽利用率方案，允许选择更轻的真实 face 模型、降低输入规模或提高合法频率；但先验证准确率与实际业务目标，不允许把视频画框帧率冒充 AI 推理帧率。

DMA/DDR 设计需提供两个负载测试：**NPU 独占**与**CPU+SD/Camera+视频并发**；后一测试才是可交付的带宽/时限依据。DDR UI 理论位宽×频率不等于实际吞吐，短请求仲裁、刷新、视频 deadline、B/R Response 会改变结论。

## 6. 物理预算与不可误读的已知基线

| 指标 | 当前 fanout128 完整 C10 参考 | 备注 |
| --- | ---: | --- |
| LUT | 102,318 | 原完整 SoC 综合 |
| FF | 100,719 | 原完整 SoC 综合 |
| LUTRAM | 9,521 | 原完整 SoC 综合 |
| DRM | 392.5 / 415 | 接近器件容量，实际 Place 口径不同 |
| APM | 569 / 740 | 需核查实际宏占位/可用列 |
| Place 最坏拥塞 | 297.40% | 全局路由困难；同 Seed 指标 |
| 拥塞窗口（>100% / >200%） | 82 / 21 | 不可只看最坏一个点 |
| 原限时 Route | 约 40 分钟后停止，28,898 未布线/81,734 overused | **未获得 Route PASS/FAIL 终态** |
| 时序 | 部分 CDC/RGMII 与 DDR Hold 仍有违规估计 | 不是多角 routed STA |

单 Tile 评估的 **DRM 228–260、APM≤220、LUT≤90k、FF≤75k、1–1.54 FPS 是目标/预估，不是硬件成绩**。其资源前提是旧 NPU 可合法替换，外设/Boot/CPU/视频、所有 buffer/CDC/接口和实际约束仍在。验证阶段以**实测资源及物理拥塞整体改善**为准，遇到模型、分布或接口证据要修订上述目标。

**物理签核**：同源 RTL/ROM/Boot/约束 SHA → 实际综合映射 → Device Map → 同 Seed/相同约束 Place → 必要时有授权的有界 Route → 布线后多角 STA（Setup/Hold/Recovery/Removal、CDC/IO、无漏约束）→ bitstream → 板测。负 WNS、拥塞下降、place 完成或门级综合 PASS 均不能代表整个链路完成。不能通过虚构 false path/multicycle、移除外设或改变模型语义换取成功。

下一轮 Place 优先希望最坏拥塞由 297.4% 明显降低（例如 20% 量级作为筛选参考），同时 >100%/>200% 窗口、PPA/时序/线长整体改善；**不是“一项改善即可 Route”**。允许工程判断在多个指标间权衡，但必须有可复核的 Pareto 与路由风险说明。Route/板卡动作需当前任务明确授权。

## 7. 权重、内存、视频与连续帧生命周期

### 7.1 内存与一致性合同

- 启动时从 SD/FatFs 载入静态权重/Bias，CPU uncached 路径 CRC 校验后设为 resident；保留 DDR 中静态权重，不因每帧更换而反复装载。
- 每帧只更新真实 Camera 输入、必要的 scratch/activation、结果记录；是否可以跳过某段清零必须有严格首次使用前写入（def-before-use）证明和负向测试。既有全模型装载 PASS 不能自动证明逐帧省略 ZERO 正确。
- 逻辑地址、CPU alias、DDR local 地址、分区 CRC、边界/溢出/读写顺序使用生成且有 SHA 的权威 memory map；禁止在 NPU、驱动、测试三份代码各自手改硬编码常量。当前内存图以 c10_payload/graph74/证据合同为准，正式变更需同步生成。
- CPU cacheable 地址如参与 DMA，必须实现真正的 clean/invalidate 或证明对应区域一直 uncached；fence 只保证次序，不保证 CPU Cache 与 DMA 一致性。SD/AXI 最后写响应完成前不得标记 payload ready。

### 7.2 推荐帧状态机（实现待验证）

~~~text
BOOT → SD_MODEL_LOAD → CRC_READY → FRAME_ACQUIRE → PREPROCESS
    → DMA_INPUT_READY → NPU_74_OPS → POST_DRAIN
    → RESULT_ACK → OSD_UPDATE → REARM → FRAME_ACQUIRE ...
                         └─ ERROR → DRAIN/ISOLATE/RECOVER
~~~

- 一帧必须带 frame_id / generation / buffer ownership；CPU、摄像头、DMA、NPU、OSD 在明确事件后才能转移所有权。
- Endpoint 的两时钟域状态、未完成 AXI 事务、post FIFO/中断、片上 weight bank、Psum 的 reset/drain 与重启属于同一个 rearm 协议；不得只清软件 execution_started 就再次 START。
- DDR 中权重常驻不等于 NPU 片上 bank 无需重装。连续两帧应证明静态权重 CRC 不变、不同图输入产生实际不同结果、Frame 0/1 不混叠；失效情况下 fail closed。
- CPU/NPU/DDR UI/视频存在异步或不同比例时钟，CDC 采用可证明握手/异步 FIFO/同步复位释放，不靠人工 false path 覆盖真实协议错误。
- 后处理必须从 NPU 真实计算结果生成检测列表，坐标应映射回摄像头分辨率；OSD 不能沿用固定四个 Golden 框。

## 8. 每项架构实验的四级验证门禁

**E0 — 问题定义和模型**：写明唯一瓶颈、原始证据、可观察改进、对照组、目标工作负载；给出每层 tensor、MAC、内存访问数、具体改动范围和风险。如果没有真实瓶颈证据，不许先改生成 RTL。

**E1 — 局部功能/映射**：独立 Golden + ModelSim/Verilator（异常、背压、reset、角值、端口冲突、DMA/fence/CRC 负向）；随后真实 PDS 模块综合，查 VM/SNR 的 RAM/APM/FF/LUT 与精确端口/关键路径，禁止拿软件计算预估当综合结果。

**E2 — 模型级功能/吞吐**：真正运行当前参考 Graph74 全算子、逐层 RAW/quant/activation/out、post 检测记录、DDR/AXI 事务和有效覆盖；如改变网络，重建参考。报告相对基线周期和 DMA 请求分布。任何 70/74、74/74 但最终断言失败、Timeout、旧 Golden 预填或错误 firmware 配对均不能写成 PASS。

**E3 — 整机物理/板测**：只有 E1/E2 合格且资源/吞吐权衡足以支持交付的候选，才进入一次同源完整 SoC 综合和同 Seed Place；Route、STA、bitstream、board 继续独立门禁。必须同时保留真实 Boot INIT、CPU/cache、SD/DDR、所有需要的外设与图像路径。

每轮发布最小结果卡：

| 字段 | 必填 |
| --- | --- |
| 身份 | 分支、commit、RTL/模型/固件/约束 SHA、板卡/PDS 版本 |
| 资格 | SIM_ONLY / RTL_SD_DDR / SYNTH / PLACE / ROUTE / STA / BOARD，明确 PASS/FAIL/TIMEOUT/NOT_RUN |
| 功能 | 覆盖算子、独立 Golden、负例、连续两帧、前处理/后处理路径 |
| 性能 | 频率、周期、FPS 假设/实测、DDR B/请求/冲突与视频 deadline |
| PPA | 整机 LUT/FF/LUTRAM/DRM/APM、关键路径、拥塞窗口、WNS/TNS/Hold |
| 结论 | KEEP / REJECT / INCOMPLETE 与明确下一步；失败首因及路径 |

不得静默调整测试 oracle、删除失败实验、把模块结果投影成整机实测，也不得将独立装载与独立 Golden 拼成同一次完整交付 PASS。

## 9. 两条产品线、四个交付里程碑

**R0 V1 保底（冻结）**：已现场验证的 125 MHz SoC/视频/触摸/主机 YuNet 演示；CPU CoreMark 等指标保留原证据，**V1 不是 FPGA 模型人脸推理**。

**R1 模型及算术可信**：真实最终模型和类别/量化/Golden 经过独立签名；reference Graph74/NPU 候选完成 E1/E2，支持预期输入与后处理，禁止硬编码固定框。

**R2 同一 SoC 运行链路**：同一次可复现执行完成 SD 静态权重载入/CRC → CPU NPU 驱动 → 全模型 → 真实检测结果；Camera/缓冲帧生命周期和 rearm 至少两帧，准确标注仿真或板卡边界。

**R3 FPGA 物理交付**：资源、Route、多角 STA、bitstream、Boot/DDR/CPU CoreMark、AI 计算和视频 OSD 实板 PASS；最后用户现场确认，再决定发布。R3 之前不替换冻结 V1；在首版上板后再追 CPU175 与 NPU FPS。

这些是**递进证据级别**，不是要求必须完成所有研究项目才有任何交付。若时间或器件限制，先守住合法赛题 CPU 与可展示的真实 FPGA AI 路径，所有取舍透明记录；但不得把降级版本冒充原完整目标。

## 10. 当前技术风险清单（随证据更新）

| 风险 ID | 当前风险 / 触发条件 | 首要应对 |
| --- | --- | --- |
| RK-01 | 最终 face checkpoint 未验证；80 类 person 不能等于 face | 先校验模型/类别与量化/测试集；建立可替换的图生成合同 |
| RK-02 | DRM/APM 高占位和局部拥塞，原 Route 未收敛 | 计算/存储/互连协同设计，少量 Tile 物理局部性；PDS 实测闭环 |
| RK-03 | 单 Tile 长延迟、约 149 万短请求可能压垮 DMA 命令通路 | 先验证聚合 Burst、line/patch reuse、真实仲裁/视频并发 |
| RK-04 | 分开的 SD 装载、SIM_ONLY Full74、两帧局部测试尚未连接 | 同源端到端执行、负向和连续真实帧验证 |
| RK-05 | CDC/RGMII/DDR Hold/复位释放与 Boot 匹配风险 | 不删除约束；专业 STA/CDC、端口例外审查、同源固件+FPGA |
| RK-06 | 最终模型变化导致 Graph/量化/后处理失配 | 模型生成清单版本化，必要时缩小网络而非强行复用旧 Golden |
| RK-07 | 并行大重构、PDS 长跑导致截止前无可交付版本 | V1 冻结，候选限时分级筛选，优先完成首个真实 R3 |

## 11. 架构变更机制（本文件是“活的”，但不能随意变）

### 11.1 三类变更

- **T0 — 实现/参数微调**：不改变 ISA、模型语义、地址/固件外部合同、DMA/CDC 边界与功能；在当前用户授权的任务范围内可自行试验。需局部回归、配置/SHA 和 KEEP/REJECT。
- **T1 — 影响 NPU 数据流、Tile、SRAM、调度或吞吐预算**：可以依据充分的新证据调整本文件，不必固守 16×16、单 Tile、当前目标资源等假设；但必须先写 ADR，包含与旧架构同口径量化、迁移/回滚路径与测试；只改隔离候选，当前任务未授权的长时 Place/Route 不自动发生。验证成立后**同一 Git 提交**更新本文件、ADR 和实验指针。
- **T2 — 改 CPU ISA/赛题承诺、演示目标/最终模型、公共 DDR/SD/视频接口、发布/板测或破坏已验证版本**：必须先得到用户明确决策或新的授权；可提交独立研究建议，但不能悄悄变更主线或假称得到授权。

### 11.2 每个新 ADR 的最小模板

~~~text
ADR-YYYYMMDD-NN  标题：
状态：PROPOSED / TRIAL / ACCEPTED / REJECTED / SUPERSEDED
问题与证据：具体旧失败结果、原始日志 SHA、必要性
不变量：比赛/CPU/模型/软件/DDR/视频哪些不能改变
方案 A/B 与为什么选它：资源、计算周期、DDR字节+请求、物理风险
新方案的失败条件：定量门禁、测试、预算与限时终止
本次执行授权：只读/模块 RTL/Full74/整机 Place/Route/板测的具体范围
结果：SIM/综合/Place/STA/板测各自资格及产物 SHA
实施/回滚：隔离分支、需要同步更新的模型和固件合同
结论及负责人：谁判断/何时；更新 ARCHITECTURE.md 的哪一节
~~~

**架构不是投票或直觉**。提出与历史结论相反的设计是允许的，但必须先说明“什么新证据让历史结论失效”。新模型算力显著降低、DDR 突发聚合成功、可布通的 Tile 实测，都是正当改变架构的理由；一个模块少了 2 万 FF、一次粗略 WNS 改善则不够。

### 11.3 本文件的变更记录

| 版本 | 时间 | 决定 | 证据与下次触发条件 |
| --- | --- | --- | --- |
| ARCH-v0.1 | 2026-10-30 | 冻结比赛/系统不变量；**KEEP 专用化方向，DEFER 正式切换单 Tile**；把计算/数据流/DDR/物理协同作为研发方法 | evidence/C10_VISION_SOC_LITE_REVIEW_20261030；触发条件为最终模型身份、真实 tile/DDR 微基准及模块 PDS 资源/时序证据 |
| ADR-02 | 2026-10-30 | 保留整条带Burst+环形输入复用，**REJECT rowtile-r1整机集成**；不因缺face权重停止参考模型RTL工程 | C10_VISION_ROWTILE_20261030：52480数值检查、两工具一致、一次PDS163APM/61.5DRM；下一步针对35个顶层APM做静态地址步进，不追加旧候选或直接Place |
| ADR-03 | 2026-10-30 | **ACCEPTED_MODULE_ONLY**：四项独立候选实测，KEEP M16组合版进入图级适配；M8为面积备选，旧150APM单指标门槛被Pareto取代 | experiments/vision_rowtile_pareto/ADR.md；20例两工具一致、输出实际少8个RAM实例/7.5DRM、顶层APM少19；没有完整图/共享AXI/SoC/Place资格 |
| ADR-04 | 2026-10-31 | **TRIAL_RC2**：W0 真实完成帧直接由 NPU DDR 客户端读取，CPU 只处理检测记录；原子 OSD，不改计算 Tile | experiments/vision_video/ADR.md；两工具 W0/预处理及模块映射通过，完整 CPU/Graph74/OSD 新联合验证与 RC2 独立物理资格分别记录；RC1 的 95112 网络 Route/内部报告通过且冻结 |

**维护纪律**：优先修改受影响的章节与一条 ADR，不要每轮在顶部堆时间线；状态记录写 evidence/ACTIVE_PROGRESS.json，不把本文件改成每小时更新的日志。过时的数值标记 SUPERSEDED 并给出链接；不能删除当时支持决策的原始证据。

## 12. 当前建议的下一步（指导选择，不构成新任务授权）

1. **保留已布通 RC1**：54726 LUT/47281 FF/241.5 DRM/156 APM；Route 95112/95112，内部已报告 Slow/Fast 检查通过。外部 IO/独立 DRC 未签核，不能写成 bitstream/BOARD PASS。不恢复已结束的 Tile/Folding/Seed 搜索。
2. **优先真实视频与结果显示**：按 ADR-04 接通 W0 完成帧→NPU native DDR reader→原预处理/Graph74→CPU 实际 post→帧边界 OSD。CPU fence 不代替缓存维护，正式视频数据不经 CPU L1。
3. **新功能取得自己的物理资格**：RC2 必须保存独立源/约束/Boot/固件/ADF，先功能与模块映射，再必要整机综合、Place/Route 和双角检查；不复用 RC1 报告签核修改版。
4. **保留真实交付缺口**：10800 秒 FreeRTOS 全 SD 联合运行在有进展的 ZERO 阶段预算退出，未完成；不得无新证据重启。最终 face checkpoint、同次 SD→完整推理、真实外部 IO/DRC、匹配 bitstream/板测继续独立闭合，不能拼接不同 PASS。

## 13. 参考资料与适用边界

- 本地正式赛题：docs/contest/2026-pango-fpga-innovation-track-topic-guide.pdf（赛题一及 CoreMark/AI 应用条件，以正式版本为准）。
- 本地历史架构决策：docs/C10_ARCHITECTURE_DECISION_20261028.md。
- 本地物理/模型量化：evidence/C10_VISION_SOC_LITE_REVIEW_20261030/SUMMARY_CN.md；同目录 MODEL.json；evidence/C10_K_REPLAY_SCREEN_20261030/r2/DECISION.json。
- 本地装载证明：evidence/C10_FULL_MODEL_CPU_SD_20261030/SUMMARY_CN.md；模型/固件：evidence/C10_DEPLOYMENT_20261029/DATA_CONTRACT.json 与 evidence/C10_MODEL_LIFECYCLE_20261030/SUMMARY_CN.md。
- Eyeriss / Row-Stationary（尽量在本地复用输入和部分和，不能直接复制 ASIC 宏网络）：https://dspace.mit.edu/entities/publication/f6342515-2b7d-411c-a8ad-a9edb23dd394
- Gemmini（Load/Execute/Store 解耦、Banked SRAM；不移植其 RoCC/TileLink）：https://chipyard.readthedocs.io/en/stable/generators/gemmini/
- FINN（量化/并行度和模型硬件协同；本项目使用 PDS，不迁移工具链）：https://xilinx.github.io/finn/
- MAESTRO（数据复用/映射性能和资源分析）：https://research.nvidia.com/publication/2020-04_maestro-data-centric-approach-understand-reuse-performance-and-hardware-cost
- ARM AMBA AXI4（Burst/4KiB 边界、握手与响应协议以正式规范及已验证 RTL 合同为准）：https://developer.arm.com/Architectures/AMBA

---

**一句话架构准则：固定我们必须交付的系统能力，允许改变实现这些能力的模型、数据流和物理结构；每次改变都必须用可复现的功能、计算、存储、PPA 与板级证据来证明有价值。**
