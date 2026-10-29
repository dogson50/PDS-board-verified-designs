# Operand Groups最终决策：REJECT

唯一Seed5/decon1 Place已结束，632.125秒PASS_PLACE_ONLY。B Operand分组确实缩短部分计算端口连线，但全局最坏拥塞与线长明显恶化，撤下候选，不运行Route、不追加Seed或Place。正式RTL从未替换；恢复fanout128作为现有较优物理参照，原正确Boot INIT基线及所有实验数据库保留。

## 同口径整机对照

CPU125/NPU50、ENABLE_NPU=1、Cache及全部外设相同。直接父基线是fanout128；原正确INIT版本仅作背景，不能选较差基线掩盖回退。实际PDS参数、约束SHA逐项相同，见[物理对照](PLACEMENT_COMPARISON.json)。

| 指标 | 原正确INIT | 直接父基线fanout128 | Operand Groups |
| --- | ---: | ---: | ---: |
| 综合LUT | 102128 | 102318 | 102620 |
| 综合FF | 100499 | 100719 | 102274 |
| Place实际FF / CLM占位 | 101129 / 30502 | 101339 / 32268 | 102920 / 32341 |
| 综合LUTRAM / DRM / APM | 9521 / 392.5 / 569 | 9521 / 392.5 / 569 | 9521 / 392.5 / 569 |
| Place最坏拥塞 | 338.68% | 297.40% | 460.32% |
| 报告窗口>100% / >200% | 66 / 24 | 82 / 21 | 74 / 19 |
| 估计线长（原始单位） | 2668819 | 2499214 | 2658536 |
| placer WNS / TNS（原始单位） | -1249 / -21458 | -1240 / -7322 | -1240 / -6837 |

相对直接父基线，最坏拥塞+54.78%、线长+6.37%，新增302LUT/1555FF；不能用TNS略改善或少8个超限窗口抵消整体回退。CGS是重叠且不同尺寸的热点列表，不是统一网格，窗口数量不能换算成过用面积。四方向最坏拥塞分别为：北269.75%→297.81%、南297.40%→460.32%、东186.38%→189.28%、西267.17%→184.29%；南向>200%窗口5→15，西向9→0，表明拥塞转移而非系统性解决。

## 局部连线、密度与寄存器代价

- 按相同pair/port交集比较：B0/B1各352条几何边，P95分别988→471、988→399，A0共384条为776→709。覆盖1088/1536条端口边，未定位的边不参与比较；Manhattan坐标距离不是Router实际线长或具体阻塞网归因。
- 所有1536个新增B分组FF均保留且定位；源端额外D负载落在256个mapped net、每网6个新增D pin。Place实际FF净增1581、CLM占位净增73、LUT bypass净增350，区别于综合阶段的+1555FF。没有额外DDR流量或计算周期，但源端、时钟/使能和寄存器占位并非零代价，不能证明全局恶化全部由某一种负载造成。
- 原Window11固定矩形`(522,1140)..(569,1217)`：DRM实例2→3，占据DRM坐标均2；APM4→2，直接compute FF110→3。原Window1固定矩形`(486,1092)..(581,1337)`：DRM12→12、APM16→12、compute FF1106→11。原Window27固定矩形`(276,318)..(335,353)`：DRM2→2、APM2→2、compute FF259→216。旧热点逻辑确实迁出，但候选CGS没有这些完全相同矩形的密度/拥塞值，不能把很小IoU的重叠窗口当作同区域测量或声称已消除。
- 候选最坏南向矩形`(168,222)..(209,311)`为460.32%，LUT87.22%、LUTM40%、FF51.53%、DRM100%，区域无APM；第二热点`(588,486)..(713,623)`369.03%，DRM/APM均100%、LUTM72.95%，固定矩形APM8→10、compute FF407→543（其中新分组33）；第三热点`(132,240)..(197,425)`360.86%，DRM/APM均100%、LUT86.35%。不能只盯计算APM邻近的一段连线。
- 全芯片405个DRM实例始终不变（380×36K+25×18K=392.5等效DRM），占据物理DRM坐标396→395/415；569APM占据290→288/370坐标。两种计数口径不同，半块容量和空闲物理位置不能混为一谈。局部100%密度仍约束互连。

## 关键路径：Place粗延迟估算，非最终STA

对父基线和候选使用相同`report_path_timing`选项，只读载入placed ADF，无flow/save；工程及placed ADF SHA前后相同。原始XML路径表、每组最差起终点与逻辑/估计布线延迟见[PLACED_TIMING](PLACED_TIMING.json)，不是综合报告替代物理结果。

| 指标（ns） | 父基线 | 候选 |
| --- | ---: | ---: |
| CPU125同域慢角Setup | +0.591 | +0.799 |
| NPU50同域慢角Setup | +1.399 | +0.956 |
| NPU50→CPU125慢角Setup | -0.233 | +0.288 |
| RGMII phy0_rxc→ref_clk慢角Setup | -0.891 | -0.891 |
| CPU125→DDR快角Hold | -1.687 | -1.832 |
| 全部报告组最差Hold（慢/快） | -1.775 / -1.799 | -1.846 / -1.832 |

父基线CPU同域最差为DMA R0 frame descriptor `fifo_full_r`反馈，2级逻辑、估计布线6.639/总数据7.118ns；候选转为CPU drain `m_state_q_reg[5]`→interconnect `target_periph_q_copy`，11级逻辑、估计布线4.669/6.908ns。父基线NPU最差为reset `sync[7]`→runtime `shared_weight_pages[5]`地址，8级、最大扇出376、估计布线16.397/18.513ns；候选为同起点→prefix camera `reservoir[0]`使能，11级、最大扇出375、估计布线16.059/18.656ns。RGMII最差仍是GMII packet CDC的`wptr_bin[5]`→`wptr_gray_rsync1[5]`，需要依据真实CDC/时钟合同分类，禁止随意false path。

报告的Recovery/Removal最差值均为正，但仍有Setup/Hold失败与未约束IO警告；没有最终已布线多角STA资格。[SOC_CRITICAL_PATHS](SOC_CRITICAL_PATHS.json)单独保留综合路径作归因参考，不混用。

## 保留的功能证据

定向17命令、9673周期、512结果、反压/reset逐周期一致；模块PDS123.563秒，LUT14151→14267、FF36572→38108，DRM0/APM515不变。新Full74编译97.953秒、运行560.141秒，74算子/63卷积/4检测、17555200字节PASS；硬件5333296周期、CPU5335458周期、DDR AW/B/AR=18406/18406/43447，逐算子及最终日志SHA与基准一致。测试时钟CPU/UI170、NPU100，资格为SIM_ONLY，不能当CPU125/NPU50或实板验收。

唯一整机综合948.266秒；RAM层级变化0。48个Boot RAM、13354有效word、位线/地址/INIT静态核对PASS；64KiB逻辑容量及Boot镜像未改。候选因物理回退淘汰，不是功能FAIL或Route FAIL。

## 下一刀与最短交付路径

现有较优完整SoC参照仍是fanout128：LUT102318、FF100719、LUTRAM9521、DRM392.5、APM569。此前唯一40分钟Route在38轮后主动停止，仍28898未布线/81734过用；不是自然Route FAIL，没有具体blocked-net名单，不再重复运行。

优先研究共享DMA写数据选择，而非继续复制Operand或随机Folding。已有实际mapped cone为256bit五路数据选择394个组合primitive、深度上界3级；32bit strobe为34个primitive、上界2级。`_N710093/_N710123`各64个负载覆盖`(537,1062)..(603,1194)`，与旧DMA/compute/writer交界重合；可定位的264条内部数据cone边P95距离144、最大199。证据来自`C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json`及正式`DMA4DDR_ctrl_v1.v:538`，覆盖有限，尚不能断言是唯一阻塞网。

下一项单变量假设是事务期间稳定的一热owner选择及局部数据切分；先核对`I_fdma_wvalid`取数时序、`O_NW_take`、AW/W/B所有权、pending_B、字节掩码和Fence/reset。若需弹性级，初估单级需256data+32strb+控制FF，不新增DRM/DDR事务；吞吐、延迟和能否切断真实跨区连线尚待定向验证，不直接盲插寄存器。

1. **可布通**：先改善上述共享互连，并获得同源功能/资源及Place证据；本轮没有新的Route方案执行资格，未重Route。
2. **STA PASS**：合法Route后逐项处理RGMII/CDC、DDR Hold、全部关键时钟、Recovery/Removal及未约束IO，不能继承粗估算PASS。
3. **Bitstream**：Route/DRC/真实多角STA通过后，以同源网表、PLL/FDC、Boot INIT和固件SHA生成。
4. **真实演示**：获得用户授权后验CPU Boot/DDR/SD加载/NPU Golden/视频触摸并发。当前CPU raw-LBA→SD→DDR模型512B及BRESP/破坏故障测试PASS；FreeRTOS/FatFs完整payload、物理SD/DDR、SD加载数据交付C10、摄像头预处理与真实检测框仍未验收，不能用预加载Full74或Windows YuNet替代。

## 恢复与归档

外部受保护目录为`A:/PDS-D750-p125-c10-integration-20261028/experiments/operand_groups_r1`；大数据库不重复提交Git。见[产物SHA索引](PLACEMENT_ARTIFACT_INDEX.json)、[Place结果](PLACEMENT_RESULT.json)、[原始CGS](place.cgs)、[Place日志](run_place.log)及[源文件索引](SOURCE_INDEX.json)。只读分析复现：`py -3 tools/analyze_c10_operand_placement.py --reuse-export`，不调用PDS。首次导出后比较器矩形变量遮蔽导致分析异常，修正后复用原五份PCF；没有重跑导出/Full74/综合/Place。

本阶段保留全部PDS输入、数据库、时序缓存、PCF及日志，未删除文件；此前已审计清理的371文件386273047字节不重复计算。仅本地提交，不Push、不合并main、不Tag、不上板，CPU175 GUI PID63304未动。
