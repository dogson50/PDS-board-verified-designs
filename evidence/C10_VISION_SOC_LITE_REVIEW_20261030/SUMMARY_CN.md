# 固定模型 RISC-V Vision SoC：有界架构决策

**结论：KEEP 专用化方向；REJECT 立即替换正式 C10。** 本轮约30分钟只读审查，不修改正式RTL，不启动原型、综合、Place或Route。K-replay最后一次Full74超时，仅op0..70，拒绝交付资格；不是已证实的算术或物理失败。原失败断言与全部产物保留，见[决策](../C10_K_REPLAY_SCREEN_20261030/r2/DECISION.json)。

```mermaid
flowchart LR
  SD["SD / FatFs / c10_payload\nDATA+ZERO+CRC，静态权重只装载一次"] --> CPU
  CPU["保留 RV32 CPU125\nCache / Trap / IRQ / CoreMark"] --> CTRL
  CPU --> DMA
  CAM["Camera / Ethernet\n预处理、帧所有权"] --> DDR
  CTRL["固定74项调度ROM\n地址walker / Fence / timeout"] --> TILE
  TILE["单个16×16局部Tile，NPU50\nA双页+B整K页 / INT8 MAC\n量化、SiLU / 局部窄输出"] <--> DMA
  DMA["专用逻辑队列 / 转置暂存\n复用唯一DMA4DDR物理owner"] <--> DDR
  DDR["原DDR控制器\n只读权重 / 分层Tensor / 帧缓冲"] --> POST
  POST["DFL / 分类 / NMS\n真实检测记录与CPU画框"] --> VIDEO
  DDR --> VIDEO["HDMI / LCD / Touch\n保留UART / GPIO / Ethernet"]
```

**不可牺牲项与模型身份。** 赛题PDF第10–11页要求RV32I、至少三级流水线、数据/分支冲突处理、UART/GPIO、真实CoreMark v1.0不少于10秒、FPGA系统应用；不要求FreeRTOS。保留已有CPU/Cache/分支预测/异常中断、64KiB Boot、全部外设与CPU175/V1冻结工程。当前Graph74是Ultralytics8.0.196的YOLOv8n、bus.jpg、80分类头，Golden类别0/0/5/0；未取得最终人脸checkpoint、类别和精度/校准资格。元数据报告了checkpoint SHA，但当前没有独立核验其文件。不能把该模型固化后称为人脸模型。

**唯一最小方案。** 全图串行复用一个Tile，不把74层空间展开。循环顺序为层→N16输出组→4×4空间块→完整K；该输出组的B页保持至全部空间块结束，A双页交替填充/消费。每页最大2304×128bit=36KiB，各1R1W，每feed仅局部A/B各128bit。三页容量下界24个DRM36等效，宽深/端口映射暂留48–60 DRM预算；另有池化行缓冲、输出/FIFO/post。256B转置暂存至少需要解决group16 DDR到K×16pixel的写入重排，不能假定一拍写16个独立地址。取消的是通用双Context、全局宽retirement/operand网络及大feature/upper/mirror暂存架构；必须用DDR逐层物化与新调度替代其功能，不能直接删RAM声明。保留原地址合同与全部74算子、INT8精度、Bias/移位/饱和/SiLU、三尺度DFL/NMS。

| 指标/资格 | 冻结C10完整SoC实测 | Whole-K Replay实测 | 单Tile专用SoC预算，未综合 |
|---|---|---|---|
| LUT / FF | 102318 / 100719 | 仅Compute模块7069 / 4026 | 整机上限90000 / 75000 |
| DRM36 / APM / LUTRAM | 392.5 / 569 / 9521 | 模块0 / 258 / 224；整机未知 | 整机228–260 DRM预算，上限270；APM≤220、LUTRAM≤11000 |
| 端口与通信 | 多池并发、四组计算宏跨区域连接 | 原存储保留，整K重放 | 单Context；A双页+B单页；局部256bit输出，无跨Tile operand |
| 周期 | 已通过Full74记录5335458；非板测FPS | 合格完整周期未知；失败r2 op73报告10549510 | 纯MAC17076000；含每tile36周期退出估19199100；未含全部访存停顿 |
| DDR / 吞吐 | 旧Full74 AW/B各18406、AR43447，非字节或板测带宽 | 未获得最终事务/终态资格 | 204889344 B/帧，计划0.65–1.0秒/帧，即1–1.54 FPS；不得与旧命令数直接作流量比 |
| 物理资格 | Place297.40%，>100%/200%窗口82/21，线长2499214；Route中止 | 无整机综合/Place | 无RTL/映射/Place，不能声称可布通 |

**预算来源与代价。** 74项软件描述符的关键几何/目标地址与真实graph逐项核对，63Conv的MAC数逐层对照独立RAW oracle：共4,371,456,000 MAC，原权重3,146,160B、group16权重3,148,032B、Bias22,912B、各层输出17,555,200B。完整逐层Tensor/重用/读写/周期表在[MODEL.json](MODEL.json)；72,378,368B部署镜像及其54,035,456B ZERO不是有效参数量。新调度使输入随N16组重复读，保守32B对齐patch读171,024,000B/帧，共1,489,650条短行命令。0.65秒目标需315MB/s NPU payload及229万命令/秒；加720p60双向32bit视频442MB/s和假设CPU预留100MB/s，共约858MB/s。256bit/UI125的4GB/s只是内部峰值；现有DMA轮转owner保持至事务完成，不能默认拥有多条并发短请求。必须验证真实命令率、反压和视频期限，≥1GB/s是共享负载验证目标而非实测能力。若项目需要≥5 FPS，本方案的50MHz计算下界已不满足，应直接否决该尺寸。

**物理依据与改动规模。** 当前精确层级映射中NPU占228.5 DRM，其余SoC164 DRM保留；228–260是164加新NPU64–96的设计预算，绝非整机资源相减实测。现有512个Compute APM pair分散在多宏列，operand寄存器→APM的1024条几何边P95=958，热点DRM/APM密度达100%；坐标距离不是实际路由延迟。新方案试图同时缩小宏集合、端口集合和全局通信，不以FF/APM下降推断Place成功；128 APM下界也未证明能放进一个局部区域。CPU/DDR PHY/外设RTL复用；主要新增Tile包装、页/转置控制、静态walker、局部结果出口及非卷积调度，属于替换NPU数据流的较大改动。现有64KiB Boot、地址映射、c10_payload、SD/DDR模型、CPU固件启动、独立RAW/Quant/Activation/Post oracle可复用；旧Full74 PASS、RAM并发覆盖、IRQ/rearm和事务计数不能继承。Compute为1,390,694B CIRCT生成RTL，当前tracked发布包未含Scala/FIR/MLIR源；后续维护小模块与表生成源，禁止对展开大文件做文本式重构。

**运行时取舍。** 可选裸机固定任务循环，保留定时/设备IRQ、超时/看门狗、错误恢复和CoreMark独立模式；复用FatFs/c10_payload，通过uncached路径或经验证的Cache维护完成DMA一致性，fence不等于clean。帧序为权重CRC就绪→帧所有权/Fence→74算子→post→DMA/BRESP排空→IRQ/CPU画框→ACK/rearm；异常仅隔离NPU，不能复位CPU/DDR。正式endpoint仍one-shot。裸机不会保证节省任何DRM；FreeRTOS GUI/触摸/网络服务迁移需要新的时限验证，因此保留现有FreeRTOS作参照，不立即删OS。

**最大三个风险及可量化门禁。** ①最终人脸模型身份/精度未闭合：先独立复现checkpoint→量化→RAW/Quant/Post、类别和验证集精度；不能把80类参考当最终人脸资格。②短请求/转置/存储端口限制：隔离原型用实际group16地址，验证K=27..2304、边界/concat、1R1W冲突、reset/背压、RRESP/BRESP/CRC拒绝、Fence/B返回后完成；三页PDS≤60 DRM，计算APM目标128另计控制开销，真实共享负载满足≤1秒/帧、无视频欠载，否则REJECT。③全局物理与CDC：新Full74全部数值/检测/输出顺序及合法调度覆盖通过后，唯一整机综合核对INIT/全部外设/资源上限，再同Seed5/decon1一次Place；最坏拥塞目标≤238%、>100/200窗口均减少、线长不增且Setup/Hold无严重退化，才提Route方案。门槛是筛选标准，非结果或Route授权。

**交付边界与下一项。** 全72,378,368B真实CPU125/FatFs/SD/DDR装载已在裸机RTL_DDR_MODEL通过；FreeRTOS双输入Full74为独立SIM_ONLY，原图有数值Golden、零图仅响应验证；SD权重到op0及故障注入为另一独立测试。不能拼接为同次完整系统PASS。仍缺同一次FreeRTOS全SD装载→Full74、正式连续帧、Camera真实检测画框、Route、多角STA、bitstream和C10板测。**唯一建议下一任务：取得并独立验证最终训练模型、量化与类别/后处理合同；用其生成固定调度输入，然后才决定是否为局部Tile建独立原型。** 当前不切换正式SoC。

复核命令：`py -3 tools/model_c10_vision_soc_lite.py --verify`。已通过只读重算及输入SHA核对；本机没有`python`命令别名，使用现有py启动器。JSON记录全部输入SHA及逐层预算；计算/端口/带宽均明确标记未验证，未占板、未清理任何新缓存、未改CPU175 GUI或正式RTL。
