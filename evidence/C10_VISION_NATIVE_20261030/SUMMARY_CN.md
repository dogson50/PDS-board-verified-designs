# 专用M16接原native DMA：74/63/4通过

原始RGB经原Camera/ingress及mirror，真实生成6,553,600B TILE4和1,228,800B resize，再经原共享DMA计算完整74图及生产post。没有TILE4或中间输出预载。63卷积RAW/Quant/Activation各15,097,600项、17,555,200B图输出及4条检测全部一致。只取得SIM_ONLY原始输入/静态模型与RTL_DDR_MODEL资格，MMIO提交来自C++，未宣称新固件执行、SD载入推理或实板。

| 实测项 | 结果 |
|---|---:|
| NPU周期 | 32,566,571 |
| 实际MAC | 4,371,456,000 |
| 物理DDR读/写字节 | 103,668,288 / 25,337,600 |
| AR / AW / B | 221,543 / 119,106 / 119,106 |
| endpoint LUT / FF / DRM / APM / LUTRAM | 29,205 / 17,024 / 77.5 / 152 / 4,183 |

50MHz仅逻辑独占DDR模型约0.6513s/帧、1.535FPS上界，实际MAC利用率约52.43%，不含CPU/视频并发或SD，非板级帧率。相对单时钟kernel31,900,342周期增加2.09%，口径新增原始预处理和生产native DMA/post重叠。AR221543提示原reader分段后命令仍多；预处理交错包导致AW82978，暂不另开优化候选。

RRESP/BRESP两负向均阻止op0可见、无任何RAW计算发布。桥两工具验证真实B后Fence ACK、半字/4KiB/Reset/背压；MMIO两工具四例marker一致。ModelSim声明顺序与退出文件首因、native K27物理padding未初始化首因均保留，没有修改Golden或吞掉响应。新固件仅隔离适配ID50313701与真实峰值256；执行资格待补。

完整SoC综合在单独隔离目录进行；CPU/Cache/Boot/DDR/SD/Camera/HDMI/以太网/触摸/PLL/FDC源SHA与冻结参照保持一致。当前本页模块资源不能代表SoC或Place收益。结果见`SOC_SYNTHESIS.json`及`PLACEMENT.json`（只在实际完成后生成）。

原始外部根：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_native_r1`；`NATIVE_r3_fault0.json`锁定所有输入与285.547秒完整执行日志SHA；`ENDPOINT_SYNTHESIS.json`锁定实际VM/SNR。复现入口`experiments/vision_native/run.py`与`soc.py`，已有目录不覆盖。
