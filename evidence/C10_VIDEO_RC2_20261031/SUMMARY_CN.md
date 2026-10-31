# RC2 视频集成交付

CPU125/NPU50、NPU=1，独立RC2保留全部CPU/Cache/DDR/外设；RC1源码、固件及优化ADF哈希保持不变。

| 指标 | 冻结RC1 | 视频RC2 |
|---|---:|---:|
| LUT / FF | 54726 / 47281 | 55672 / 49200 |
| DRM / APM / LUTRAM | 241.5 / 156 / 5501 | 241.5 / 156 / 5501 |
| Place最坏拥塞 | 281.28% | 279.47% |
| 超100% / 200%窗口 | 42 / 4 | 50 / 8 |
| 估计线长 | 746236 | 823868 (+10.4031%) |
| Route | 95112/95112 | 97569/97569，0未布线/过用 |

RC2一次Route288.782秒、Hold优化96.093秒。窗口/线长恶化，不宣称物理优化；新增真实视频功能仍具备实际布通能力。Boot INIT逐lane/地址解码和153管脚核对通过。

布线后Slow/Fast已报告的内部Setup/Hold、Recovery/Removal、MPW/skew零失败。CPU125/NPU50慢角Setup为+0.510/+0.897ns，快角Hold为+0.021/+0.031ns。视频10组CDC/owned bundle、22条原8ns/hold-only/skew约束由该routed ADF有效FDC逐端点转译，未改预算或物理实现。首次优化对象名错误及14条已证明的旧RAM别名启动诊断均保留；最终显式入口通过，默认GUI和外部IO/独立DRC不签核。见`TIMING.json`、`ROUTED_VIDEO_CONSTRAINTS.json`及`VIDEO_CDC_COVERAGE.json`。

同次真实D750/FreeRTOS→W0/DDR租约→NPU Graph74/post→CPU实读→OSD→生产R0/hdmi_readout三帧PASS，1970.156秒；222算子/189卷积、IRQ/EOI222、检测4/4/0，每帧921600像素通过，框像素7920/8192/0。连续INFERENCE_RUN固件另以2040.765秒完成三帧、三次rearm、第四次start等待新租约；CPU258319029/NPU103327612周期、AW=B398132。首轮bench复位态idle误判的FAIL保留；两工具合同及修bench后终态独立记录。原图完整数值Golden，RGB565/零图仅预处理独立参考和计算响应/协议资格；静态模型SIM_ONLY，无同次SD、CAM0网络传输、BOARD或face模型资格。

真实CPU首条坐标随原图/RGB565输入从(200,271,267,444)变为(199,275,266,443)，零图无检测；显示source_id依次1/2/3，空结果清框。像素经NPU直接DDR客户端，不经过CPU L1，无Cache别名或fence驱逐假设。功能里程碑本地提交`6b02d34`。

## 板级合同只读审计

已自主核查本地V1/CPU175/历史约束、厂商HMIC_S IP及公开原件。实际153管脚已核对；484封装/RTL8211E和1156封装板资料排除，未混用PCB参数。逐管脚、时钟、参数来源、匹配对象和SHA见`BOARD_IO_CONTRACTS.json`。

| 接口 | 已有依据与真实缺口 | 资格 |
|---|---|---|
| DDR | HMIC_S V1.15生成时钟/PHY位置与内部检查保留；实际颗粒后缀、676板修订及DQ/DQS/CK拓扑未核实 | 内部报告通过，外部PENDING |
| RGMII RX | RTL8211F Rev1.4 Table60和Linux寄存器证实ID合同；实际ID2/strap及±0.25ns PCB假设未确认 | PENDING |
| RGMII TX | TX-ID已在RTL配置，2ns典型延时不能重复叠加；当前缺TXC相关双沿output delay | BLOCKED |
| HDMI | MS7210 B/0 PDF13–14为SDR上升沿、setup0.879/hold0.22ns；实际RTL/网表同相，FDC却为`-invert` | BLOCKED |
| SD读 | SD协会v9.10 Figure6-13支持tOD≤14ns/tOH≥2.5ns；实际31.25MHz，PCB往返2ns假设未证实 | PENDING |
| SD CMD | 公开波形未给数值输入setup/hold；现有7/-3ns不能由卡输出参数推导 | PENDING |

HDMI旧报告的27端点正裕量使用了未实现的6.734ns半周期，不能签核。隔离只读诊断结束：实际同相clock存在，但Slow/Fast Setup/Hold均0/27输出端点，明确**覆盖FAIL，无实际相位WNS/TNS资格**；不把工具exit0当PASS，不继续盲试参数。全部失败、无路径报告及原件SHA见`HDMI_PHASE_AUDIT.json`。未修改RC2约束或启动新P&R。独立DRC仍未取得，不伪造PASS。

决策：**KEEP RC2功能/Route候选，BLOCK bitstream/上板**。下一项先在隔离约束副本从加载入口修正HDMI真实相位和clock-group关联，强制27端点Slow/Fast完整覆盖，再决定是否确需物理修复。RGMII TX/实际板卡PCB、同次SD→Full74、Boot到新应用、CAM0传输和最终face模型仍需各自验收，不能拼接独立PASS。

入口：`py -3 experiments/vision_video/rc2.py verify`及`delivery`只读核验；物理stage禁止重复。`DELIVERY.json`索引同源RTL、固件、Boot、ADF、原报告及IO资格。三份清理账本核对198文件/21,688,339逻辑字节，无重复计数；本次资料审计新增删除0。大型数据库保留于外部`vision_video_r1/rc2`，RC1/CPU175/V1不变。
