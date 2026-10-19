# 稳定物理实现：r6 全时序及 69 点位置检查通过

2026-10-19 用户要求停止换种子搜索，改为用可复用的物理约束稳定实现。
种子 1 排队任务已取消，未启动该轮 PDS。r6 已取得新集成版时序资格；
比特流及板测状态以 `evidence/RELEASE.json` 和具体 `BOARD_RESULT.json` 为准。

## 约束范围

1. 从已经时序通过并上板验证的 D750 父版数据库提取 DDR PHY 的位置。
   父版来源、数据库和导出文件分别留存 SHA256；不修改父版工程。
2. 优先固定 DDR 内部、连接关系未变化的单元和局部连线。
   不把新增 CPU/总线接点或共享时钟的连接关系假定为未变化。
3. 对 CPU 关键部分和 LCD/触摸/IRQ/定时器采用有余量的区域约束。
   区域必须由现有物理数据库和资源分布导出，不凭空编造坐标。
4. 固定一个实现种子作为复现参数，串行运行，最多 8 线程。
   不再把种子轮换作为当前主要收敛办法。

## 必须区分的能力

- 位置锁定保证指定对象放在指定位置；区域约束限制或引导放置范围。
- 位置锁定本身不保证连线、时钟偏斜和最终时序完全保持。
- PDS 2025.2 本机运行时帮助提供 `generate_constraint -type fixed_route`。
  对整块 DDR 和指定写使能网络的实测导出均只有位置记录，未取得固定连线。
  当前实现稳定位置和模块区域，仍重新布线；不能宣称已完成增量布线或获得固定加速比。
- 保存整个 ADF 可重用同一网表的实现结果；不能把旧 ADF 直接用于已改 RTL，
  并声称新设计获得相同资格。
- 软件修改通常只需重新编译、UART 下载，不涉及本次物理约束重实现。

## 每次修改 SoC 后的验证

检查目标对象、类型和内部连接是否仍匹配；导出约束可能允许不存在的实例被忽略，
因此必须记录约束命中数、未命中对象和最终实际位置/连线。
变化的模块应解除对应细粒度锁定，保留适用的区域约束后重新优化。
重新检查全部 12 组快慢角时序，通过后才生成 bit 并板测。
不降低 170 MHz 目标，不添加掩盖违例的时序例外。

## 官方依据和当前证据

- `D:/pango/PDS_2025.2-ads/doc/UG990004_Tcl_Command_User_Guide.pdf`：
  `generate_constraint`、`def_inst_site`、`define_attribute`。
- `D:/pango/PDS_2025.2-ads/doc/UG990202_Design_Workspace_User_Guide.pdf`：
  位置约束、区域约束、`PAP_LOC`、`PAP_REGION`、`PAP_SOFT_REGION`。
- `evidence/pds_inspect_20261019_193224/stdout.log`：当前安装版本实际命令帮助。
- `evidence/physical_reference/INPUTS.json`：独立复制的父版及集成种子 3 数据库身份。
- `project/export_physical_reference.tcl`：带显式数据库路径的导出入口。

第一次导出因工具未从新目录找到默认 PNR 路径而失败，保留原日志；
后续改用运行时帮助确认的 `-db` 等显式输入，不重跑综合或布局布线。

## 当前可执行版本：floorplan_r2

有效约束为 `project/stable_floorplan_r2.fdc`。保留父版 SD/分支比较器区域，
新增 DDR 硬区域和 CPU、IRQ/触摸、定时器、LCD 四个软区域。
15 个 DDR 源名称锚点来自父版实际实现，避免依赖易变的 LUT 打包后名称。
不固定整个 CPU，以便修改局部逻辑后仍给实现工具调整空间。

r1 因新增与继承的全局 PAP_REGION 声明重复，被综合约束检查拒绝。
r2 将两者合并成一条全局声明，保留所有继承定义和分配；原文件仍冻结保留。
`evidence/floorplan_r1/SYNTHESIS_RESULT.json` 留存失败。
恢复完整工程前端解决显式 DB 流程关闭上游 Compile 的状态，记录于
`evidence/floorplan_r2/FLOW_RECOVERY.json`，未手改 PDS 内部开关。

r2 已完成综合和映射检查：15/15 锚点生效；DDR/CPU/IRQ/timer/LCD
分别有 5364/10500/31/84/22 个映射对象获得区域分配。
这些是映射对象数，不能解释为 LUT 面积或最终放置通过。
证据：`evidence/floorplan_r2/MAP_CHECK.json`。
固定种子 3、normal、8 线程、hold100/50 ps，最终位置与时序尚待检查。

`evidence/ACTIVE_FLOORPLAN.json` 指定当前物理版本；
`evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json` 冻结新增 FDC、流程及检查工具。
`tools/physical_gate.py` 将区域检查、锚点、实际 PCF、综合/映射/布线 DB
与具体 route 绑定，再允许生成及发布 bit。6 项发布门禁测试通过，使用的是
人工测试文件，不属于 FPGA 功能或时序验证。

## r2 结果与 r3 局部锚点

r2 的实际位置检查通过，15 个锚点均保留，DDR 实际范围为
`(123,239,101,202)`；全时序检查失败，不能生成 bit。
CPU setup −0.388 ns / 25 个端点，DDR setup −0.006 ns / 1 个端点，
其余 11 组通过。CPU 路径为乘法结果到 jalr 分块判断，12 级逻辑、
3.495 ns 连线延迟；DDR 路径为 `this_group_ca_dly` 到地址输出。
精确实现归档在 `evidence/pds_route_20261019_201234/physical_checkpoint.zip`。

r3 保留 r2 区域和 15 个 DDR 锚点，新增 34 个 CPU 原生寄存器/进位组锚点，
位置来自此前 CPU setup +0.164 ns 的集成布局；新增一个 DDR CA 控制锚点，
位置来自通过时序的父版。合计 50 个源名称锚点，仍固定 seed3/8线程/normal。
有效 FDC 为 `project/stable_floorplan_r3.fdc`，重建入口为
`project/rebuild_floorplan_r3.tcl`，实现入口为 `project/route_floorplan_r3.tcl`。
r3 尚待映射、最终位置和全部时序检查，不继承引用布局的通过资格。
r2 完整物理输入和旧版门禁已保存在
`evidence/floorplan_r2/frozen_physical_inputs.zip`，本轮变更身份见 r3 的 PLAN。

## r3 结果、r4 阶段问题与当前 r5

r3 DDR setup 已达到 +0.061 ns；CPU setup −0.072 ns / 4 个端点，
余下瓶颈是 BTB 到指令缓存、分支比较结果到 BTB 的寻址连线。
原乘法到 jalr 的最差路径已不在全局前列，不能据此宣称所有 CPU 路径通过。
最终位置检查还拦截一个子位置变化：Decode UOP 位 9 在同一 CLMA 上由
`FF0` 变为 `FFAPP0`。本轮未豁免该差异，保留 49/50 的失败检查。
证据：`evidence/pds_route_20261019_202714`，包含数据库、约束、全部输入及原始报告归档。

r4 尝试在逻辑 FDC 中固定前端 RAM，发现 5 个原生 I-cache 数组可在综合前识别，
BTB/GShare 的 10 个拆分名字在这一阶段不存在，约束检查拒绝，未开始布局。
PDS 的 launch/wait 流程此时仍返回 0 并继续执行完成打印。运行脚本已增加
明确错误日志与新鲜综合数据库检查；`evidence/floorplan_r5/RUNNER_GUARD_TESTS.json`
以真实失败、成功日志验证该门禁，不能仅凭退出码或打印标记判断综合通过。

r5 改为在正确阶段设置物理约束：

- 精确恢复 r3 的 SYN/MAP 数据库和映射 PCF，并校验其 SHA256。
  RTL、软件和综合网表不变，这次位置调整不需要重新综合。
- `project/stable_floorplan_r3.fdc` 是当前逻辑区域/50 个源级锚点的基础。
  `project/frontend_physical_r5.json` 描述映射后的 15 个 RAM 位置及一个 FF 子位置修正。
- `tools/apply_physical_overlay.py` 将 16 条明确的 `def_inst_site` 更新合并进映射 PCF，
  保留编辑前 PCF；RAM 拆分对象使用精确 GOP 名称，不作为 RTL 名称使用。
- `tools/check_floorplan_r5.py` 检查合并后的 65 个位置、区域分配和最终位置。
  实现入口为 `project/route_floorplan_r5.tcl`；固定 seed3/8线程/normal/hold100/50。

这种映射后 PCF 编辑符合本机 UG990202 第 6 项“布局约束编辑模式”的流程：
从实现结果取位置，与映射 PCF 合并，供后续布局使用。它仍不是固定布线。
目前 r5 在共享资源队列中；未取得最终位置/时序/板测资格。

映射后 GOP 名称与具体综合网表绑定。SoC RTL 改动后必须使用新 SYN/MAP，
重新审核 RAM 拆分名字、类型和连接；不能直接把本次冻结 MAP 当成新设计。
源级区域和源级锚点可以随新综合传递，映射后 RAM 锁定则在新 map 后重新绑定。

## 当前执行入口：r5b 主控流程

PDS 的 `-file` 预处理会提前求值嵌入表达式的外部 `exec`，r5 因重复执行
位置更新脚本而停止，未开始布局。该失败、当时的 65 点映射通过记录和旧脚本
保存在 `evidence/floorplan_r5/preprocessing_failure.zip`。

r5b 没有改变物理假设和网表。使用 `tasks/run_stable_physical.ps1` 在共享 lease 内
依次完成源身份检查、映射 PCF 更新、65 点检查、PDS 实现与最终位置检查；
`project/route_floorplan_r5b.tcl` 只包含原生 EDA 命令，避免外部命令被提前求值。
主控每次从冻结的完整前端模板恢复合法 action 状态，避免手改 PDS XML 开关。
位置合并脚本支持重复执行，只接受冻结原始 PCF 或此前同版本的精确合并结果。

当前 SYN/MAP 分别为
`87b1add5c3275c0404e47f3fb965bed1c335e2b2bc7e8353221b429d7cfdeec5`、
`a2673dc6018fff61e0f6ac505ceda69fc175adb3bbefa89e6fd7e748eb73d236`。
主控已通过映射前检查，PDS 日志确认 BTB/指令缓存/GShare 的 RAM 位置限制
被原生布局器识别。

## r5b 完成与 r6 的剩余路径处理

r5b 的 65 个位置全部保留，DDR 实际范围 `(123,239,101,200)`。
CPU setup −0.002 ns / 2 端点，DDR setup −0.029 ns / 2 端点；其余 11 组通过，
仍拒绝生成 bit。原始证据、精确数据库及当时物理输入已归档于
`evidence/pds_route_20261019_205338/physical_checkpoint.zip`。

剩余 CPU 路径为比较结果经 PC 重定向到 I-cache、late0 SRC2 经写回/旁路到加法器；
DDR 为写使能 FF 到两组 DQS TSERDES。最差 CPU 和 DDR 路径连线占比为
82.9% 和 89.2%。r6 从已有 CPU setup +0.164 ns 的集成结果提取四个局部位置：
late0 SRC2 位0和三个位于 PC 重定向通路的 LUT；同时将 DDR 写使能源 FF 移到
该参考中更靠近数据片的位置。它是基于路径的物理调整，参考结果不作为本轮资格。

r6 合计检查 69 个位置，仍使用 r3 的精确 SYN/MAP，seed3、normal、8线程、
170MHz、hold100/50 ps 均保持不变；没有重新综合或放宽时序。
新增合同为 `project/frontend_physical_r6.json`，映射对象和布局后对象名分开记录，
以处理工具加上的 `_perm` 后缀。`tools/apply_physical_overlay_r6.py` 只接受审核过的
原始/前版 PCF 和同版本精确输出，并拒绝未知漂移；最终仍逐个核对实际位置。
`N...` 组合单元名称只对当前映射有效，新 SoC 需要重新审核并绑定。

匹配 r3 SYN ADF 的原始综合日志/报告已从 checkpoint 恢复，SYN SHA 未变。
记录为 `evidence/pds_route_20261019_205338/SYNTHESIS_REUSE.json`，原始成功 stdout
在 `evidence/pds_synth_20261019_202404`。这是数据库复用，不是新综合。

r6 证据为 `evidence/pds_route_20261019_210735`。69/69 个最终位置通过，DDR
实际范围 `(123,239,101,200)`。全部 12 组新鲜时序报告通过：CPU setup
+0.046 ns，DDR 最小 setup +0.020 ns，快慢角 hold 最小 +0.041 ns；没有失败端点。
这证明本候选的位置约束生效并完成时序闭合，不代表所有将来的 SoC 修改自动通过。

同一候选的 SYN/MAP 可精确复用来调整物理位置，已实际省去本轮重新综合/映射。
RTL 修改后必须生成新 SYN/MAP，核对新对象及连接后更新绑定。尚无固定连线、
跨网表增量布线加速或温压/长时间运行资格；不能由本次结果推算固定加速倍数。

同一冻结候选的物理重跑入口：

```powershell
.\tasks\run_stable_physical.ps1
```

这条入口会检查旧 SYN/MAP 的精确身份。修改 SoC 后应先生成新候选的 SYN/MAP，
再审核并重新冻结映射后绑定，不能沿用这里的旧数据库来代表新 RTL。
