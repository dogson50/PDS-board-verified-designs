# C10 物理 Bank 与并发门禁

本轮保留 CPU125/NPU50、原 Cache 和完整74算子。SIM_ONLY、模块综合与整机物理资格分别记录。首轮探索目标为 DRM≤395/415，不能用模块容量加减代替整机映射。

| 存储 | 真实并发与生命周期 | 能否删除物理 Bank | 代价与决定 |
|---|---|---|---|
| paired/shared weight pages | 两个 chain owner 的权重同时存活；generic 两个4608-word slot供当前计算/下一层预取 | 不能直接删第二Context；链式权重最多占0..5119，四个 packet queue 同时占pages5..8 | 权重/packet phase overlay已经存在，关闭预取本身不能回收仍被packet使用的Bank；不重复计收益 |
| 下部32个 A Bank | generic两条Stripe用于隐藏装载；chain两个Context地址分离并同时存活 | 单Stripe缩深度512→256后，72-bit端口仍各占一个DRM36K | Full74 PASS，但102 DRM不变，周期+29.73%，正式淘汰 |
| upper/SPPF 32 Bank | prefix/RGB、history/align、upper A已phase复用；相位边界须等待生产路径清空 | 不能再把已有共享算为收益 | lut16存在跨工具不确定性和高LUT代价，停止，不重跑 |
| feature四个1920×128 | 四个独立1R1W窗口；最大Context实际需要1920词 | 无合法端口/生命周期证明不能删Bank | 缩深度/spill已拒绝，停止 |
| mirror两Bank、每Bank2560×128及mode | prefix两个客户端并发、generic成对读，phase之间已有复用；第二四行槽只用于预取下一Stripe | 保留两个读Bank，删除第二槽；每Bank从1024+1024+512改为1024+256 | 模块20→12 DRM，Full74周期+7.15%；整机410→408.5，仅净减1.5，停止单独路线，不Placement/Route |
| retirement两区 | 输出lane/mesh选择与retire credit耦合，phase已共享 | 未证明消费者生命周期前不删 | 当前不是已取得收益，禁止与mirror容量重复相加 |
| 新成对 A 物理Bank | 普通72-bit两行分两拍读取/写入；Native每行有效18-bit，成对放在同一36-bit部分 | 32个256×72虚拟行落在16个512×72物理Bank | 双工具端口PASS；模块102→86 DRM、LUT14612→16223。Full74达900秒上限未完成，暂停；不做整机综合，不宣称16 DRM整机收益或STA PASS |
| Boot SRAM重复读端口 | I侧AR/next-beat互斥，D侧AR/next-beat互斥；D侧merge读可与正常读并发，必须保留 | 同一64KiB逻辑地址窗原被推断为5份镜像；合并互斥读地址，保留I读、D读与merge三个真正物理读口 | 模块80→48 DRM、LUT454→360，双工具逐周期/异值字节写/同址旧值PASS。Full74全部Golden、5335458 CPU周期和DDR事务与r17一致；当前唯一整机综合在运行，不把模块-32当整机收益 |

## 器件与物理证据

- PG2L200H容量为415个DRM36K/830个DRM18K；本机PDS 2025.2 `ipm2l_sdpram/createDrmRsrc.tcl` 有对应设备表。`createCasParam.tcl` 的宽深度选择说明：浅化72-bit RAM不自动成为半个DRM。A单Stripe的两份真实网表各102个DRM36K已证实这一点。
- UG041002对同址双口冲突有限制。候选必须保留冲突检测、同步读延迟、写使能和Fence；禁止依赖不确定read-during-write结果。
- 历史整机综合410/415 DRM，Route阶段增至413/415、LUT131431、APM569；Route-0039拥塞超时。综合资源合法不代表DRM/APM分布或互连可布通。新候选尚无Placement，不能声称已解决局部拥塞、Setup/Hold或CDC。
- V1与CPU175的原PLL/FDC/物理数据库只读保留。新增C10网表不具备已证明的placement/routing继承资格，不强制复制旧布线。

## 当前候选停止条件

1. Mirror整机若重打包抵消8 DRM收益，则不再做Full74/整机综合；保留日志与网表，转向物理Bank数改变。
2. 成对A原型若PDS不能落到16个DRM、代价出现大规模LUTRAM替代，或端口回归失败，即淘汰。原型通过后才接入frontend；不能直接把原型当完整C10候选。
3. 只有完整Full74、实际整机资源余量与合法约束均具备，才做一次Placement诊断；拥塞无改善不Route，不扫Seed。

Mirror整机VM证据表明回收的8 DRM被其他层级重映射抵消6.5（CPU2、A1、B2、RGB1、fabric0.5）。成对A必须再次通过整机门禁，不能把模块-16与Mirror-8直接相加。首版compact奇行失败根因是两拍pack期间carry提前更新；rev2将更新延后至odd-half边沿，ModelSim/Verilator同激励15136次握手通过，未修改上游或Golden。

成对A Full74在900秒预算到期停止，op46日志被截断，没有完整PASS或功能错误结论；暂停，不做整机综合。当前优先推进Boot读端口合并，适用正式SoC的ADDR_WIDTH16/DATA_WIDTH32配置；未减少64KiB容量、CPU Cache或合法地址范围，不添加访存周期，也不增加DDR字节。新物理映射的Boot初始化绑定仍须在bitstream前单独复核，不能套用V1 RAM实例名。

复现入口：`experiments/c10_single_mirror/prepare.py`、`tools/run_c10_single_stripe.py`、`tools/run_c10_frontend_synth.ps1`、`tools/run_c10_mirror_soc_synth.ps1`。原始模块网表保留于本地实验目录，精选报告与SHA存入`evidence/C10_CAPACITY_PORTS_20261029`。
