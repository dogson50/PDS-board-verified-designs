# 当前目标：初赛 COCO80 连续摄像头检测与 HDMI 动态框

**最新用户指令覆盖下方离线限制。** 本轮固定 CPU125/NPU50、COCO80 Graph74 与现有 DFL/NMS；暂停 Face 迁移。主机只采集、RGB565 转换与发送。完成可证明的 CRC 拒收/abort 恢复、真实 E/F PHY 识别及持续 until-stop 服务后，执行一次合格新包的受控长时间现场 session。15分钟检查点不退出；输入/显示更新/推理 FPS、capture-to-OSD、source age 与错误分类分别记录。R5 仍为原始 FAIL，物理 CRC 首因 UNKNOWN；内部 STA、OSD ACK、60Hz 扫描均不单独授予产品 PASS。

安全边界、一次组合预检与全程真实锁保持；不写 Flash/SD、不改电压跳线、不抢占设备、不重跑既有数值资格、不扫 Seed。唯一状态在 ACTIVE_PROGRESS.json，取舍在 experiments/vision_async/ADR.md。以下离线审计是历史阶段。

当前已完成本候选物理实现并启动独立于 SSH 的 until-stop 现场服务，超过15分钟检查点后继续运行。用户现场确认“背景连续更新，框延迟后跟随”。保持现有服务、位流及真实排他锁，直到明确 STOP 或真实 fatal；不为归档/提交而重启。实际速率、延迟、可恢复 CRC 丢帧及未测指标只在唯一状态账本维护，不能把现场动态显示升级为 Face、低延迟实时检测或完整外部 IO 签核。

**当前范围：离线系统审计；覆盖下方 15:46 及历史板测授权。** 以 [需求与实物复审](REQUIREMENTS_PHYSICAL_AUDIT_20261103.md) 为验收基准。暂停扫描/JTAG/UART/重编程/板测及新 P&R；现有客户端已退出、真实锁已释放。仅复用原始记录和源码，不重跑已通过项目，不放宽故障门禁。

`board_acceptance_r2` 为 `FAIL_STOP_NO_RETRY`：9 帧发送、权重读回正确、0 次已验收推理、0 OSD ACK，首错 `0x918=2`；不是 raw-only 故障。已有 r5 是另一份短区间失败记录：4 次真实完成及 OSD ACK 后，`0x918=1/0x920=1` 停止。两者均不是连续稳定、数值重验或实体 HDMI PASS；原件保留。具体数据只记入 `evidence/ACTIVE_PROGRESS.json`。

最终产品仍为真实单类别 Face FPGA 推理和 HDMI 动态人脸框。现在并行开展独立 Face 模型离线可行性评估，不等待视频修复结束；核实 checkpoint/许可/数据/预处理、算子与布局、INT8 和独立 Golden，未经证明不能直接替换 Graph74 权重。COCO80 class 0 是 person。官方 CPU 评分与本项目 Face/FPS 指标分开，独立 CPU175 成绩不授予当前 CPU125/NPU50 位流 CoreMark 资格。

## 历史范围与已冻结成果

**2026-11-03 15:46 用户最新范围更新（优先于下文旧轮次“不得上板/需另行批准”）：自主推进当前 raw_fcs_repair_r1，避免反复请示和保护性代码膨胀；完成已有定向 PASS 的复用、唯一一次必要的 P&R，物理资格通过且共享板卡空闲/身份/电气/真实锁检查一次后，可自主进行一个可回退 SRAM/JTAG+RAM 固件的受控实板验收窗口。真实首错立即停止并保全；无 Flash/SD 写、跳线电压修改、抢占队友或覆盖冻结历史。不得把 raw/staged FCS 分歧“被过滤”冒充物理根因已解决，也不得把单帧、OSD ACK 或 HDMI 刷新率冒充真实连续 Face FPS。只有无法自主排除的硬件/不可逆阻塞才向用户提一个准确问题。**

最终产品验收：真实摄像头→DDR→FPGA NPU真实单类别Face模型→DFL/NMS→CPU人脸类别筛选→OSD→HDMI动态人脸框。当前先完成异步视频，再独立进入 `FACE_MODEL_MIGRATION`，核实checkpoint/数据/类别/预处理、ONNX与INT8校准、拓扑和Tensor/权重/DMA兼容性及独立Golden；未经兼容性证明不能直接替换Graph74权重。COCO80的class_id=0是person，不能作face筛选；不得修改当前80类头、DFL/NMS、类别判定或阈值来冒充人脸。检测接口必须保留bbox、class_id、confidence、源帧序号与时间戳，模型迁移不重设计视频链路。

2026-11-03 当前任务覆盖：解除视频与推理的串行耦合，在隔离分支 `feat/c10-async-video-r1` 实现连续latest-wins输入、DDR三缓冲所有权、独立HDMI扫描与NPU消费、带源序号/时间戳和过期规则的OSD。依次完成定向并发/故障验证、模块综合与必要整机快速综合，再据结果决定物理实现。用户已批准一次R13交接及30秒异步验收，始终只允许一个板卡客户端；下文“停止新增RTL/PDS”是上一阶段范围，不限制本次获授权的隔离原型。原始R13实测与冻结位流保留，不继承其并发资格。当前事实只记入 `evidence/ACTIVE_PROGRESS.json`；架构决议及复现入口为 `experiments/vision_async/ADR.md`。

当前 FCS 修复范围：首次异步验收因 raw/staged FCS 分歧以 0x7953 停止，OSD ACK 为零，不授予推理、后处理或显示 PASS。`raw_fcs_repair_r1` 已完成真实 CRC/RX error、最小包间隔、CAM0 丢包恢复和真实 W0/DMA 定向验证及整机综合，正在进行唯一物理实现，不扫 Seed。按顶部 15:46 最新授权，物理资格通过且共享板安全预检合格后，自主完成一次受控连续摄像头实板窗口。允许选择性提交本轮归属明确且验证通过的变更，不得 git add .、Push/Merge/Tag 或清理无关 dirty。异步链路闭合后再独立评估真实 Face 模型。原 r3、首次失败、R13 与回退包保留；具体结果只维护在唯一状态简报。

最终验收是同一真实位流连续接收USB摄像头帧到DDR，FPGA NPU执行模型及DFL/NMS、CPU读取真实记录提交OSD，HDMI随帧更新，测量逐帧延迟、稳态吞吐和掉帧。COCO80只是通路证明，不能冒充Face；单帧Graph74、OSD ACK、HDMI刷新率或估算FPS均不能替代应用验收。

唯一状态简报为 [ACTIVE_PROGRESS.json](../evidence/ACTIVE_PROGRESS.json)。当前复用已验证位流 `09c4f5ac12d7683c3605d6a8643daa872d2865f4109e4e16332cbc750fdd010e`，CPU125/NPU50；停止新增RTL/PDS、Seed扫描及重复74CRC/完整头部采集。

已完成：`board_repaired_r2`真实bus输入TILE4全6553600B、74CRC、六头及4个实际框一致，CPU OSD ACK4。`camera_live_r2`四张不同USB图的296CRC/全部头部/post正确、四次rearm及bank0/1/2/0通过；原始第2帧照片拍到前一帧NPU生成的物理HDMI绿色框。它证明出现/清除显示，不是移动人物或用户现场验收。原始失败及照片均保留。

production-like固件已去除逐层CRC、头部dump和逐算子UART，使用同一位流完成有界连续摄像头运行。逐帧延迟、稳态FPS、输入拒收、USB最新帧覆盖和独立post抽样结果均只维护在唯一状态简报。历史r3至r7的原始FAIL及未完成资格的被动坏包记录器候选保留，不恢复PDS工作。

当前主线：复用生产运行模式完成真实移动目标与实体HDMI随帧更新验收，随后迁移经过独立验证的Face模型。固件保留逐算子产品数/次序检查、整图计数、post/OSD及阶段周期；对FCS坏输入等待真实abort/drain ACK后有界丢弃，原始/暂存CRC有分歧的已提交输入也跳过NPU。网络尝试号、DDR实际提交序号、推理次数和OSD generation分别管理，CPU核对NPU真实源bank/序号；其它故障或恢复超时立即停止。USB最新帧覆盖与网络坏帧分别计数；首末/实际非零及恢复帧保留独立输入Golden抽样，不重复全面数值验收。raw/staged FCS分歧的物理成因尚未解决，软件拒收不冒充RTL修复或无限持续稳定资格。

安全边界：2026-11-02 19:04自主受控授权有效；复用已验收电气连接，不更改电压/跳线。每次保留共享真实字节锁、空闲/设备身份、入口manifest与必要位流固件一致性、超时及失败保全。只用易失SRAM/RAM；禁止Flash/SD持久写、抢占、干预队友、Push/Merge/Tag或覆盖冻结成果。失败关闭自己的UART/服务、释放锁，保持原始日志与回滚资产。

用户已于2026-11-03到工位，12帧短测完成9帧真实person检测，独立post抽样0/6/8一致；第3个FCS坏输入超过该轮预算后安全停止，原始FAIL保留。用户现场照片确认实体HDMI绿色人物框可见，尚不把定格照片升级为移动跟随验收。用户随后明确要求一直开着便于测试：当前复用同一位流、真实锁和已验证坏帧abort/drain，在独立Windows手动任务中持续运行，直到STOP或安全异常，不重复96帧压力测试。已知FCS只在最近32次输入最多8次且不连续3次的范围内丢弃；其它错误停止，不自动重启。现场DirectShow实际可用，MSMF只作采集后备，主机不推理/画框。实体画框随目标移动仍须现场结论，不能用OSD ACK替代。Face最小缺件为真实checkpoint、类别/预处理、INT8量化/校准、兼容图描述符及独立Golden；2026-11-03只读查询HEAD/main仍为此前检查过的ad736a5，没有新上游版本。真正闭环后再依据逐算子周期/MAC利用率/DDR/CoreMark/真实FPS制定提频与并行度恢复计划。
