# C10 / D750 系统需求与实物约束复审

日期：2026-11-03
状态：基于现有源码、板级资料、实板日志的工程复审；不是最终外部硬件签核。
范围：官方紫光 FPGA 赛题一 + 用户自定义的真实摄像头 Face 检测演示。

## 0. 结论先行

当前失败不是“一个视频逻辑小 bug”。系统有四个未闭合的独立问题：
1. 输入链路的物理定义与实际板卡 PHY/时序尚未签核；
2. 异步视频修复版最新实板验收仍 FAIL，触发点是 staged_bad_packets（0x918），不是被豁免的 raw FCS 计数；
3. 当前 NPU 的 COCO80 Graph74 不是 Face 模型，Face checkpoint/预处理/INT8 校准/独立 Golden 均未完成；
4. 异步调度只能解耦采集、显示与推理，不能提升 NPU 算力；现有实测约 1.108 inference FPS，离实时检测有明显差距。

不能再以“仿真 PASS / 综合 PASS / P&R PASS”替代产品闭环，也不能把主机发送 FPS、HDMI 扫描 FPS 或 OSD ACK 当作 NPU FPS。

## 1. 官方竞赛要求与产品目标必须分开

### 官方赛题一（《紫光FPGA赛题介绍.pdf》）

- 基础：RV32I CPU、不少于 3 级流水线、处理数据冲突与分支跳转、UART/GPIO。
- 高阶：2 路组相联 I/D Cache、动态分支预测、异常/中断、基于 RISC-V 的 AI 加速单元。
- AI 高阶任务：移植 YOLO 或轻量模型，融合传感器/显示设备，完成图形加速、语义识别或机械控制等应用。
- CPU 评分：CoreMark/MHz、最高频率、CoreMark/LUT；CoreMark 运行不少于 10 秒。
- AI 评价：模型资源/时序/主频、处理延迟与识别率、架构/数据流/资源/性能报告。

官方文件没有指定必须做人脸检测。Face 是本项目自行选择的应用目标，不得反过来冒充官方规定。

### 用户自定义最终产品

真实摄像头图像 -> FPGA 接收 -> DDR 帧缓存 -> FPGA NPU 执行真实单类别 Face 模型 -> DFL/NMS -> CPU Face 类别筛选 -> OSD -> HDMI 动态人脸框。

主机只允许采集/传输图像，不允许在主机上做推理或画框。必须区分源帧、DDR commit、NPU inference、post、OSD ACK、HDMI 实际显示。

## 2. 当前真实输入链路

当前实际路径是：

PC 侧 USB 摄像头 -> 主机采集/RGB565 转换 -> UDP/CAM0 发送 -> 板载千兆 Ethernet / RGMII -> FCS/Packet Slot CDC -> CAM0 Parser -> W0/DMA -> DDR。

因此当前是“主机桥接式真实摄像头输入”，不是 OV5640 DVP 直接进 FPGA 的独立摄像头采集系统。主机不得推理/画框；这一边界必须保留并如实说明。

板卡资料支持 OV5640 双目摄像头经 MES-FMC-LPC-IO 的 J2/DVP 输入，但当前没有足够证据证明 J2 摄像头已实物连接。历史用户记录显示 J3 触摸屏已连接；J3 不是摄像头 J2。历史 J20 曾设为 L6/L7 3.3V，而 OV5640 资料要求摄像头 Bank L6 2.5V（J20=ADJ、J24=2V5）；不得把历史跳线状态当作当前状态，也不得未经现场确认热插拔或更改电压。

本轮建议：先沿用已存在的 PC USB 摄像头 -> Ethernet -> FPGA 路径完成当前演示闭环，不在当前冲刺中擅自切换到未经实物确认的 OV5640 DVP；但产品必须明确标注“主机桥接式输入”，不能宣称独立摄像头 SoC。

## 3. 实物清单与物理签核缺口

已确认/有证据：
- JTAG 扫描识别 PG2L200H；本轮新位流配置 DONE=1。
- 板级 Ethernet Link Up，1Gbps。
- MES2L676-200HP V1.2 资料、MS7200 HDMI 接收 / MS7210 HDMI 发送资料可用。
- 旧位流下有真实 HDMI 诊断框可见证据；新修复候选没有新的实体 HDMI 视觉验收。
- 真实 DDR 权重 3,169,088B 下载并物理读回 CRC 一致；这不等于连续视频写入与 HDMI/NPU 并发带宽 PASS。

仍未签核：
- 实际核心板/底板丝印修订与完整板级 BOM。
- 板卡手册写 RTL8211F-CG，但 PCB 资料出现 RTL8211E-VB 字符串；必须以实装 PHY 顶标/MDIO PHY ID 确认，不能仅凭 RTL 库名认定。
- 当前 RTL 假设 RTL8211F，并配置 RX delay；RGMII RX 物理延迟、strap、PHY 内部延迟与 FPGA 输入延迟组合尚未由实际 PHY ID/板级偏斜证明。
- 无可信完整 CORE/BASE PCB 走线长度、偏斜、stackup 提取；旧的 +/-0.25ns 只是约束假设。
- DDR CORE 原理图/完整走线 flight/skew 未提取；DDR 内部 STA 不等于外部 DDR PCB 签核。
- 当前 BOARD_IO_CONTRACTS.json 的 full_external_signoff=false；有 115 个 unconstrained I/O warning，不能宣称所有外部 IO 已签核。
- HDMI 27 个端点内部 Slow/Fast Setup/Hold 报告通过，但完整 PCB flight/skew 未证实；新候选还没有现场显示器观察。

当前板卡约束资料位置：
- evidence/C10_BOARD_USB_20261101/BOARD_IO_CONTRACTS.json
- E:/PGL200H_raw/PGL200H_板卡验收与例程适配建议.md
- E:/PGL200H_raw/1_Demo_document/实物指导手册篇/MES2L676-200HP硬件使用手册_v1.2.pdf

## 4. 2026-11-03 最新真实证据

### 当前异步修复版

证据目录：
A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/async_video_20261103_r1/raw_fcs_repair_r1/board_acceptance_r2/board_result/

- bitstream SHA256：d7cc4f41b7efcfb133bcb3418e13c5f7b6e6627694b59880cc71687875f9e51a
- firmware SHA256：8e815f091ba1e26594112bdf6dd35ab5a9245c1d6248491ae613c24234a41265
- 实板已配置，DONE=1；权重 3,169,088B 读回 CRC 一致。
- 主机发送 9 帧，输入请求 10FPS，主机传输完成约 10.04FPS。
- RESULT.json：FAIL_STOP_NO_RETRY；frames=[]；METRICS.inferences=0；detection_record_changes=0；OSD/HDMI 观测未完成。
- UART 已出现 N74_SOURCE 和 N74_POST 记录，说明固件到达 NPU source/post-register 访问路径；但没有被验收的数值推理记录、OSD ACK 或物理显示 PASS。
- UART 首错：N74_INPUT_FAULT register=0x918 expected=0 actual=2。

### 0x918 的准确含义

REGISTER_MAP.json：
- 0x914 = rx_error_cycles
- 0x918 = staged_bad_packets
- 0x91c = recovered_fcs_bad
- 0x920 = staged_fcs_bad
- 0x924 = staged_malformed

vision_video_diag.sv 中 0x918 计数事件为：
staged_prev && !staged_valid && !staged_packet_good

async_health.h 将 0x918 作为致命计数；只有 0x91c 在 paired packet gate 条件下允许 raw CRC 观察计数变化。因此本轮停止是 staged_bad_packets 增加 2，不是之前假设的 raw-only FCS 增量。该计数不能单独区分 CRC、RX_ER 或格式错误。

本轮失败固件没有在 fail 前完整输出 0x914/0x91c/0x920/0x924/0xa60/0xa64 等相关快照，所以物理根因仍未证实。禁止继续盲改 FCS、放宽门禁或把过滤坏包说成 PHY 根因已修复。

### 物理实现

本轮修复候选已完成唯一 Seed5/decon1 Route/STA/Boot/153 pad/bitstream：
- Slow Setup +0.031ns，Slow Hold +0.050ns；
- Fast Setup +0.429ns，Fast Hold +0.038ns；
- 八组检查无 failing endpoint；
- 115 unique unconstrained I/O warnings，与父候选相同；
- RGMII PHY ID/PCB skew 未签核，故不能把内部 P&R PASS 等同板级接口 PASS。

### 状态账本失真

evidence/ACTIVE_PROGRESS.json 仍标记 15:46 的 “AUTHORIZED_CAMERA_WINDOW_STARTING”，但 board_acceptance_r2/RESULT.json 已记录后续 FAIL_STOP_NO_RETRY。状态账本没有跟进最新实板结果。必须先更新状态，不得继续引用旧状态称正在等待结果。

## 5. NPU/模型/性能的根本缺口

真实板级 Graph74 测试：
evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/RESULT.json

- CPU=125MHz，NPU=50MHz。
- 真实权重/Bias 3,169,088B。
- 74 个算子 CRC 匹配；六个输出头 1,209,600B 逐字节匹配。
- 实际 MAC=4,371,456,000。
- 后处理 colorbar Golden 为 0 detections。
- 模型是 COCO80，不是 Face；class_id=0 是 person。
- 这证明真实 CPU/NPU 执行与数值链路的一部分，不证明 Face、人脸识别率或生产 FPS。

R13 历史生产模式实测约 1.1078 inference FPS、约 0.908s USB-to-ACK。异步调度只解耦采集/显示/NPU，不会凭空提升 NPU 计算吞吐。

按 4.371456 GMAC 和 1.1078 FPS 粗估，现有有效吞吐约 4.84 GMAC/s；若把 10 inference FPS 作为产品基线，单帧模型预算约 0.48 GMAC，仍需以实际模型和端到端实测修正。该估算不是硬件理论峰值。

Face 最小缺件：真实 checkpoint、类别定义、预处理、ONNX 图、INT8 校准数据/参数、算子/张量布局兼容说明、独立 Golden 与有标签验证集。FACE_MODEL_MIGRATION 当前 NOT_STARTED。这不是视频修复完成后的装饰工作，而是产品功能本身的核心工作，必须并行推进模型可行性审查。

当前集成 SoC 是 CPU125/NPU50；此前独立 CPU175MHz/约5.35 CoreMark/MHz 的成绩不能直接套用到该集成位流。CPU 竞赛评分必须在指定的、SHA 对应的实际位流上单独跑 CoreMark >=10秒。

## 6. DDR 并发预算

ADR-06 记录：
- 720p60 HDMI BGR0 扫描约 221.184MB/s。
- 720p30 W0 写入 BGR0 帧缓存约 110.592MB/s。
- NPU 模型/中间张量历史流量约 129.006MB/次 inference。
- 在约 1.108 inference FPS 下，合计流量粗估约 475MB/s，尚未计入协议与 CPU 开销。

当前 DMA4DDR_ctrl_v1 是单一 native DDR 请求仲裁入口，owner 持有至 uiFDMA 完成，读写请求在 native 接口串行仲裁。三缓冲不是三条 DDR 物理通道。185.9MB/s 的 Verilator synthetic write 不是实板持续带宽证明。不得盲目增加第二个 DDR master；先用真实板级计数/时延证明是否有 deadline miss。

## 7. 推荐的工程验收基线（本节是项目建议，不是官方赛题数值）

- 输入：真实 USB 摄像头图像，1280x720；当前用 PC 桥接时，PC 仅采集/格式转换/传输。
- FPGA：完整帧接收、CRC/格式检查、DDR clean commit；真实 Face NPU 推理；CPU 完成 Face 类别策略；OSD 绑定源帧 ID/时间戳。
- 输出：HDMI 1280x720@60Hz，实体显示真实摄像头画面及随人物移动/离开而更新/清除的人脸框。
- 推理：建议最低 10 inference FPS；显示扫描 FPS 与 inference FPS 分开报告。
- 延迟：建议 USB capture 到对应 OSD 可见更新 <=200ms；不能用发送完成时间代替。
- 质量：使用独立标注 Face 验证集报告 precision/recall/AP；不得用 COCO person 冒充 Face。
- 连续性：至少 30 秒稳定运行，报告输入、完整 commit、推理、OSD 更新、各类丢帧和故障增量；此为产品建议门槛，不是当前已通过结果。
- 主机不得推理/画框；现场要能证明 HDMI 动态框跟随不同位置的人脸。

## 8. 下一步工程动作（不是重新开一轮盲目编码）

1. 先把 ACTIVE_PROGRESS.json 更新为当前 board_acceptance_r2 的真实 FAIL，记录本轮授权已消耗、锁已释放、无 Flash/SD 写入；保留全部原始证据。
2. 暂停新的 P&R/上板。对 0x918 做源码语义确认，使用现有日志/寄存器定义关联 0x914、0x91c、0x920、0x924、0xa60、0xa64；区分 RX_ER、raw CRC、staged CRC、malformed、PHY delay/status。若现有证据不足，明确标记根因未知，不允许猜。
3. 审核 rtl8211f_mdio_init 的实际 PHY ID/strap/RX-ID 配置与当前板卡文档冲突；没有实际 ID 和 PCB skew 证据时，RGMII 外部时序只能标记 conditional/unverified。
4. 并行启动 Face 模型可行性：自行寻找有 checkpoint/许可/数据/可复现 Golden 的轻量 Face 模型，统计 GMAC、输入尺寸、算子支持、INT8 校准、量化误差、后处理接口；优先选择能复用当前 NPU Graph74 运算/数据通路的最小模型，不得让我选模型。
5. 计算并验证 DDR 真实并发 deadline；保持单一 DDR master，除非实测证明仲裁造成明确 deadline miss。
6. 只有离线最小修复、定向仿真、综合/STA 与物理输入约束通过后，才准备下一版板测包。上一轮单次 board window 已 FAIL 并消耗；不能重复编程当前同一候选。
7. 禁止过度保护性编程：不加无证据 guard/assert/wrapper/retry/rollback/第二套 runner；保留真正必要的 CRC、帧完整性、CDC、DDR ownership 与硬件安全。普通架构决策由 Codex 自主做，不逐项问用户。
8. 不覆盖 CPU175/V1/main/旧位流/失败证据；不 git add .，不清理无关 dirty，不自动 Push/Merge/Tag。

## 9. 证据入口

- 官方赛题：Library file《紫光FPGA赛题介绍.pdf》，第 10-11 页（PDF page index 10-11）。
- 板级接口合同：evidence/C10_BOARD_USB_20261101/BOARD_IO_CONTRACTS.json。
- 异步架构：experiments/vision_async/ADR.md。
- 最新异步失败：A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/async_video_20261103_r1/raw_fcs_repair_r1/board_acceptance_r2/board_result/RESULT.json。
- 0x918 寄存器语义：evidence/C10_RC2_VIDEO_DIAG_20261102/REGISTER_MAP.json + experiments/vision_video/vision_video_diag.sv。
- 真实 Graph74：evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/RESULT.json。

## 10. 16:30 后续现场窗口状态补充

- board_acceptance_r3：独立首错观测固件包已开始恢复流程；program.log 记录同一 d7cc4f41 位流配置成功且 DONE=1，但随后远端主机重启，在 RAM 固件/摄像头输入之前中断。它没有产生新的摄像头、NPU、OSD 或 HDMI 验收证据；不能算 PASS，也不能归因 FPGA 视频逻辑失败。
- board_acceptance_r4：RESULT.json 显示预检在板卡锁之前失败，shared_lock_acquired=false、board_programmed=false、submitted_frames=0。唯一报错为远端主机 if16 的板卡静态邻居项缺失（目标 169.254.82.2）；这是主机网络恢复问题，不是新的 FPGA 故障证据。
- R3 后最后一次确认的动作是 d7cc4f41 配置 DONE=1；远端主机重启后没有再次扫描，因此当前板上 SRAM 配置状态不再声称已确认。不得为确认状态而盲目重扫/重编程。
- 可以只读核对并恢复主机侧单条易失邻居项，但不得以此为由自动重启板测。当前审计指令要求停止新的 JTAG/UART/位流加载，继续离线分析。
- ACTIVE_PROGRESS.json 的 JSON updated_at 仍为 15:46，即使文件系统 mtime 已变为 16:26；必须修正字段与最新状态一致。

## 11. 后续离线核对补记（原始失败记录不变）

- 已保存的独立 r5 诊断记录也已结束，整体仍为 `FAIL_STOP_NO_RETRY`：38 帧发送，4 次真实完成/检测记录/OSD ACK，未检查逐层 CRC；第五次 OSD 前停在 `0x918=1`。它不能修改 r2 的零验收结果，也不是连续稳定或实体 HDMI PASS。
- r5 首错快照为 `914=0,918=1,91c=2,920=1,924=0,a58=2`，可确认该轮存在 staged CRC 错误，不能证明 PHY/采样/时序的物理根因，也不能反推 r2 缺失的计数。`frame_bad=330` 是事件数，不是丢失 330 帧。
- r5 短区间约 1.306 推理 FPS、USB-read 到 ACK 平均 0.965s；扫描 60Hz 与输入更新约 9.565FPS 是独立遥测，非实体显示验收。终态证据确认自身客户端退出、配置服务关闭、真实锁释放，无 Flash/SD 写入。
- 当前已修正 `evidence/ACTIVE_PROGRESS.json` 的实际状态及授权，停止新的板卡操作和 P&R；不因邻居项恢复而启动板测。详细 PHY/DDR/Face 可行性取舍只写在同一 `experiments/vision_async/ADR.md`，模型分析不等于 INT8 或 Face 实板资格。
