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

最终STA入口首次失败：视频寄存器经物理优化产生`opit_0_inv`对象，综合名称不能直接重新source；原日志保留，尚未签核新增边界。不重综合/Place/Route，下一步仅核对有效物理端点及显式报告。

真实CPU三帧Graph74/实际post→OSD已通过；实际W0/DDR/R0/hdmi_readout/OSD另经两工具逐像素通过，但该分层测试重放CPU记录。新的同次CPU/NPU/R0/HDMI测试正在执行，未PASS。静态模型SIM_ONLY；无同次SD、CAM0网络传输、BOARD或face模型资格。

入口：`py -3 experiments/vision_video/rc2.py verify`；各物理stage仅可执行一次，原始命令/预算/日志/ADF SHA见`RESULT.json`，源/Boot/固件/保护对象见`MANIFEST.json`。大型数据库保留于外部`vision_video_r1/rc2`，不覆盖RC1。外部IO、独立DRC、Boot到新应用、同次SD推理和最终face模型继续独立阻塞bitstream/上板。
