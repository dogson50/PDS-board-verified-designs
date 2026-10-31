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

布线后Slow/Fast的Setup/Hold、Recovery/Removal、MPW/skew已报告零失败。CPU125/NPU50慢角Setup为+0.510/+0.897ns，快角Hold为+0.021/+0.031ns。视频10组CDC/owned bundle、22条原8ns/hold-only/skew约束由该routed ADF有效FDC逐端点转译，未改预算或物理实现。首次优化对象名错误及14条已证明的旧RAM别名启动诊断均保留；最终显式入口通过，默认GUI和外部IO/独立DRC不签核。见`TIMING.json`、`ROUTED_VIDEO_CONSTRAINTS.json`及`VIDEO_CDC_COVERAGE.json`。

真实CPU三帧Graph74/实际post→OSD已通过；实际W0/DDR/R0/hdmi_readout/OSD另经两工具逐像素通过，但该分层测试重放CPU记录。同次CPU/NPU/R0/HDMI首次失败在bench错误要求rearm后的复位态满足运行态idle；两工具真实reader/writer/rearm已证明正确分阶段合同。仅修bench的第二次有界联合验证正在执行，未PASS。静态模型SIM_ONLY；无同次SD、CAM0网络传输、BOARD或face模型资格。

入口：`py -3 experiments/vision_video/rc2.py verify`；各物理stage仅可执行一次，原始命令/预算/日志/ADF SHA见`RESULT.json`，源/Boot/固件/保护对象见`MANIFEST.json`。大型数据库保留于外部`vision_video_r1/rc2`，不覆盖RC1。外部IO、独立DRC、Boot到新应用、同次SD推理和最终face模型继续独立阻塞bitstream/上板。
