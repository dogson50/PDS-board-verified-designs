# 两行 APM Z 反馈 Folding

当前结论：**REJECT：完整功能及整机综合通过，但唯一同Seed Place全局恶化，不Route、不重试。** 正式RTL未替换，回到冻结fanout128物理参照；不是回退或删除已保存的证据。CPU125/NPU50、NPU=1、Cache及全部外设保留。

## 最终整机裁决

| 同Seed5/decon1、同约束 | fanout128 | 两行反馈Folding |
| --- | ---: | ---: |
| 综合LUT / FF | 102318 / 100719 | 113698 / 124171 |
| 综合DRM / LUTRAM / APM | 392.5 / 9521 / 569 | 392.5 / 9521 / 313 |
| 物理APM / DRM占用网格 | 290 / 396 | 160 / 395 |
| 最坏拥塞 | 297.40% | 491.58% |
| 超100% / 200%窗口 | 82 / 21 | 87 / 18 |
| Placer线长原始值 | 2499214 | 2771840（+10.9085%） |
| Placer WNS / TNS原始值 | -1240 / -7322 | -1249 / -9614 |
| CPU / NPU同域Setup粗估ns | +0.591 / +1.399 | +0.445 / +0.984 |
| CPU→DDR fast Hold粗估ns | -1.687 | -1.827 |

Place646.922秒完成，未重综合；最坏拥塞恶化65.2925%，虽少3个超200%窗口，仍无系统性收益。APM减256不能抵消LUT+11380/FF+23452及48bit部分和反馈/MUX的代价；CLMA24483→25756、CLMS7785→8372。DRM逻辑容量不变，网格少1是打包结果，不冒充删除RAM。

实际位置：旧Window11 `[522,1140,569,1217]` 的已定位Compute叶FF111→418，APM实例4→4、DRM网格2→1；新最坏区域 `[138,1194,185,1253]` Compute FF27→217、APM1→4，DRM均0。说明热点迁移，不能只用旧窗口或总APM数量选型。叶FF定位覆盖33989/35262与57643/58737，均为明确子集；fold-cell FF含替换状态，不等于净新增，重叠窗口不求和。

NPU最差同域粗估路径为`runtime/post/sum_boundary.shift_q[4]`→`retirement_storage/regions[0].paired_bank[0].payload_bwe_2/DB1[13]`：13级、扇出32，data18.822ns，其中互连16.029ns（85.2%）。CPU→DDR Hold为`u_ddr_axi_cdc/u_w/u_fifo/mem_114_x2x4/ram32x2C`→`rd_data[232]`；新增reset Removal为`ddr_lock_fault_q`→`g_npu.u_npu_rst/sync[4]/RS`，-0.502ns。均保留真实结构/约束，未添加例外；Place互连估计不能冒充Router实测或唯一拥塞因果。

只读导出在240秒超时，wrapper exit1；五份PCF成功命令与16份完整XML已经写出，校验后离线恢复，未重跑导出/STA/Place。`PHYSICAL_EXPORT_RESULT.json`保留失败、SHA与局限：没有干净退出标记，原项目导出前SHA未持久化；SYN/placed ADF核对通过，离线处理前后项目SHA一致。不是Route或最终多角STA资格。

复现只读解析：`py -3 tools/analyze_c10_folded_placement.py --reuse-export`。`PLACEMENT_COMPARISON.json`保存全局/方向/同坐标局部对照；`PLACED_TIMING.json`保存慢/快角原始路径字段；`PHYSICAL_ARTIFACTS.json`索引外部PCF、PLR、DMR、CGS、ADF与日志SHA。外部目录`experiments/folded_mac_feedback_r1`全保留。综合里程碑680de28，功能842ceb4，白名单清理ed4ade3；未新增Route/STA/bitstream/BOARD资格。

下一交付优先级：补完整模型CPU/FreeRTOS实际SD装载与正式多帧所有权；后续物理方案必须同时降低累加状态/互连代价，不能重试本实现、Operand Groups或DMA owner。当前整体判断`REQUIRES_ARCHITECTURE_CHANGE`，本候选`REJECT`。

## 已通过的功能与历史诊断

新Full74全部原数值/端口/覆盖断言不改，region1 overlap31；592.343秒、9,393,234硬件周期（+76.0041%）、74/63/4。详见`../C10_FOLDED_LOCAL_RETIREMENT_20261030/SUMMARY_CN.md`。下文PAUSED和FAIL均为保留的此前过程，不回写旧RESULT。

此前有限诊断：独立retirement在144/288受控间隔下跨工具PASS。mirror链Verilator写束差异缩为110ns复现，同源可见性控制后通过，原失败保留。因果DDR背压前缀在tile20停止，随后由有限像素消费者激励取得新Full74 PASS，未放宽原断言。详见`../C10_FOLDED_CONSUMER_PRESSURE_20261030/SUMMARY_CN.md`与`../C10_RETIREMENT_MIRROR_20261030/SUMMARY_CN.md`。

## 已验证

| 完整 Compute 模块 | fanout128 基线 | Folding | 变化 |
| --- | ---: | ---: | ---: |
| APM | 515 | 259 | -256 |
| DRM / LUTRAM | 0 / 0 | 0 / 0 | 0 |
| LUT | 14151 | 25607 | +11456 |
| FF | 36572 | 60337 | +23765 |
| Shadow FF | 27648 | 27648 | 0 |

PDS 2025.2、PG2L200H-6、NPU50 约束、8线程；综合130.672秒。综合估计 Setup +10.761ns、slow Hold +0.619ns，不是物理 STA。实际综合网表、SNR SHA 见 ARCHITECTURE_MODEL.json；不能将模块差值相加冒充整机综合。

- 单元 ModelSim/Verilator 均使用实际厂商 APM 模型，56次对照，覆盖 K1/2/33/2304、正负溢出、continuation及中途复位。
- 完整 Compute ModelSim 416个输出事务、15条命令逐bit与正式基线相同；三种模式、部分形状、独立反压、输出阻塞和复位均通过。套件周期9127→17875。Full74使用实际厂商APM模型；编译81秒、运行601.203秒后最终覆盖FAIL，不继承旧Full74。
- 原始74个op数值检查、63卷积/4检测及实际post记录检查、AW/B配平已执行通过；最终retirement region1要求读写重叠的覆盖未满足，未到最终PASS。不把这些中间结果升级为Full74 PASS。首轮全部源码/SHA/FAIL日志不变。
- 唯一补测改变DDR行为模型的合法反压：只对NPU写通道周期性阻塞WREADY（1024/2048个UI周期，CPU写不受影响），不改DUT/Golden/任何原断言。117.562秒完成前3项数值检查，region1低/高写19200/19200、读76800、hold1026205、check1103004、写阻塞917448，但overlap仍0，明确FAIL并暂停。未运行第二次Full74，不再扫DDR参数或放宽断言。见COVERAGE_PROBE_RESULT.json及原始日志。
- 首轮 GRS 模型加载、canonical观察器解码及完整模块声明顺序失败均保留。canonical 先逐bit比较，再用生产 exact_retire_decode 对独立 signed32 oracle，不改 DUT/Golden。

## 原理与代价

512个 pair 当前全部同时有效，不能删除一半。候选将共享同一B列的相邻两行映射到一个APM，交替执行，利用MODEZ=2恢复各虚拟行的本地累加状态；输入每两周期接收一包，末次快照多等待一沿。保留原shadow、retirement overlap、mode/M/N/K/精度及全部DMA/固件接口。生成器核对512个实例完整端口表和256组共同B/时钟/feed，限制修改为已验证实例及两项控制；不盲改生成RTL。

无K重放RAM、无额外DDR模型重读请求；朴素K重放需294912字节、约64个DRM原始bit容量，已排除。实际产品峰值1024→512/cycle；原io_products仍为每个接受的虚拟包1024的逻辑计数，不伪称物理峰值。原帧4330320个feed，简单串行成本模型5335906+4330320=9666226周期，仅为估计；新的Full74测量才有资格报告实际延迟。

NPU状态观察窗口已测读25025088B、写40198400B；不是包括CPU/视频的完整系统流量。720p60 RGB565显示最低110.592MB/s，10fps视频写18.432MB/s；Camera RGB888每帧2.7648MB。CPU125的256bit总线4GB/s为理论峰值，不是持续DDR或视频期限保证。Folding不引入重读、可能降低平均推理带宽，仍须并发仲裁实测。

## 物理假设与门禁

现有placed网表证实512个Compute APM分散于固定列，已定位操作数→APM几何距离P95=958，APM→shadow约238。Router中止时仍28898未布线、81734过用；尚无唯一阻塞网络的完整因果证明。减少256个固定APM有机会缓解宏密度/远距分发，新增FF、48bit反馈及MUX也可能抵消收益，最终以整机Place判断。

新Full74所有数值/端口/Phase/Fence/覆盖断言保持，1200秒运行预算（由约2倍feed成本制定，不无限延长）。通过后才允许一次CPU125/NPU50完整SoC综合，校验Boot实际INIT、全部RAM实例及外设；再一次Seed5/decon1 Place。无全局拥塞/超限窗口/关键时序的可信改善即REJECT，不Route、不扫Seed。

入口：run_c10_folded_mac.py、run_c10_folded_compute.py、run_c10_folded_full74.py；冻结输入、命令与所有资格均见相应JSON。原始VM/ADF/失败缓存在外部folded_mac_feedback_r1，不覆盖冻结fanout128/V1/CPU175。
