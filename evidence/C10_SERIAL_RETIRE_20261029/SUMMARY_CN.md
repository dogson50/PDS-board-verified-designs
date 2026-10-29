# 串行 retirement：功能通过，整机物理筛选 REJECT

唯一改动是下一command必须等待32个retirement beat全部接受；保留原512个MAC pair、完整精度和APM累加器，以稳定的已提交累加器输出替代1024×27bit物理shadow快照。Mask/Tag/Mode快照、原三周期drain、Fence、AXI/DMA/CDC和固件合同不变。无新增RAM或DDR事务。

固定输入源SHA `356cb5a2…59f5f7`，候选SHA `5ee3555d…8b6007`。生成器精确检查1024份绑定，反向变换逐字重现冻结源；只有声明前移、快照别名化/删除赋值、command-ready增加输出存活条件。原正式RTL未替换。

| 层级 | 冻结基线 | 串行候选 | 资格 |
| --- | ---: | ---: | --- |
| 模块 LUT | 14151 | 13949 | PDS实际综合 |
| 模块 FF | 36572 | 8915 | 净减27657，shadow FF确为0 |
| DRM / LUTRAM / APM | 0 / 0 / 515 | 0 / 0 / 515 | 未增加容量或计算宏 |
| 模块 Setup / Hold | +10.761 / +0.619ns | +10.761 / +0.619ns | 综合估算；模块输出无外部捕获时序，非整机STA |
| Full74硬件周期 | 5336941 | 5646131 | +5.7934%，SIM_ONLY CPU/UI170、NPU100 |
| DDR AW / B / AR | 18440 / 18440 / 43533 | 相同 | 实际事务计数 |
| 数值/检测 | 74 / 63卷积 / 4检测 | 相同 | 全部15097600 raw/quant/act与17555200可见字节Golden |

定向ModelSim为独立握手的原版/候选对照，416个输出全位相同，覆盖三模式、部分shape、K1/2/33/2304、正负signed24溢出、背压及两类复位。有限序列12项suite为9127→9464周期；不是完整模型吞吐估计。

首轮Full74已完成全部数值/检测检查，在最终覆盖报告因region1没有旧版要求的读写重叠而FAIL，原始日志保留。新调度有意取消该并发：隔离测试仅把region1覆盖要求改为零重叠，region0仍要求重叠，保留所有端口/数据/Phase/Fence语义断言，并新增全程command/feed排他检查。修订后的Full74编译78.969秒、运行519.203秒，完整PASS。不能把首轮FAIL抹去或继承成未修改测试的PASS。

整机综合在外部 `serial_retire_r1/soc_synth_initialized`，808.344秒完成：LUT102385（+67）、FF73140（-27579）、DRM392.5/LUTRAM9521/APM569不变。实际shadow FF为0，逐层RAM映射完全不变。48个Boot RAM的13354个有效word、写入位线及地址顺序通过实际INIT解码；原CPU125/NPU50、完整Cache/74图/外设、原PLL/FDC/ROM不变。综合估算CPU/NPU同域Setup+0.785/+8.643ns；跨域/DDR Hold问题仍在，非STA PASS。

DRM目标≤385未达到。模块FF减少27657与整机净减少27579的差异是跨层优化代价；不能用模块数字相加代替整机结果。

## 唯一同Seed物理结果

Device Map 76.438秒、Place 553.250秒，均PASS；复用原SYN ADF，Seed5/decon1、PLL/FDC/IO约束相同，没有重复综合。只读物理/粗时序导出235.844秒，项目及placed ADF前后SHA不变。

| 完整SoC指标 | fanout128冻结参照 | serial retirement | 判断 |
| --- | ---: | ---: | --- |
| 最坏拥塞 | 297.40% | 316.14% | 恶化6.3013% |
| 超100% / 超200%窗口 | 82 / 21 | 93 / 27 | 全局恶化 |
| 估计总线长 | 2499214 | 2193534 | 改善12.2310% |
| Place原始WNS / TNS | -1240 / -7322 | -1261 / -7852 | 工具原始单位，非routed STA |
| 实际DRM / APM占位 | 396 / 290 | 396 / 290 | 与392.5/569综合口径分开 |
| Place FF | 101339 | 73784 | 净减27555；与综合统计分开 |
| CLMA / CLMS占位 | 24483 / 7785 | 22196 / 7084 | 逻辑占位减少但未转化为可布线性 |

CPU/NPU同域粗Setup +0.591/+1.399→+0.770/+1.546ns，局部改善；NPU→CPU -0.233→-0.268ns、RGMII→ref -0.891→-0.912ns及CPU→DDR快角Hold -1.687→-1.775ns仍失败。以上均为Place粗延迟估算，不是多角STA通过。

旧Window1/11/27以完全相同坐标统计，Compute FF分别1106→37、110→0、259→0；宏占位依然存在。新最坏北向窗口[138,1098,179,1235]内APM占位2→5，原窗口内已定位Compute FF142→0，局部密度转移而非消失。匹配的a0/b0/b1几何P95为776/988/988→772/830/853；几何距离不是实际绕线长度。各方向最坏：北269.75→316.14、东186.38→217.00、西267.17→259.52、南297.40→278.95%。不能只选线长或南向改善作为KEEP依据。

**结论：REJECT_NO_SYSTEMIC_PHYSICAL_GAIN_NO_ROUTE。** 已验证影子FF并非唯一瓶颈，APM/DRM固定宏占位与操作数/回写通信仍未解除。禁止重Place、扫Seed或Route本候选；正式RTL从未替换，撤下隔离候选，保留较优fanout128参照及全部失败证据。本轮不追加第二个架构候选，先完成真实SD权重负向测试与双输入CPU/RTL结果验证。

原始CGS、Place日志及结果在本目录；`PLACEMENT_COMPARISON.json`含同坐标宏实例/位置、匹配连线和统计覆盖，`PLACED_TIMING.json`含各域Setup/Hold，`PLACEMENT_ARTIFACT_INDEX.json`记录外部数据库/源码SHA。分析可用`py tools/analyze_c10_serial_placement.py --reuse-export`复核，不触发布局。外部数据库保留在`serial_retire_r1/soc_synth_initialized`。

复现入口：`tools/run_c10_serial_retire.py` 的 prepare、simulate、synth、serial_full74_tb、archive_full74、soc_synth；Full74使用 `run_c10_single_stripe.py`，实际命令/全部源SHA保存在归档RESULT。PDS后处理曾因过宽正则停滞，已仅停止确认无PDS子进程的本次Python统计器，复用完成的网表归档；PDS未重复执行，恢复记录的退出码为未知，依据完成日志/SNR/VM记录综合资格。
