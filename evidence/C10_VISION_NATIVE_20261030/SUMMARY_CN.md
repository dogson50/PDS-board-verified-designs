# 专用行复用Vision SoC：KEEP，Route通过，STA未签核

**决策：保留新架构，停止继续筛选PE/寄存器方案。首个完整候选已实际布通；下一项优先完成本候选CDC/DDR/IO时序签核，无bitstream或新板测资格。**

原始RGB经原Camera/ingress及mirror，真实生成6,553,600B TILE4和1,228,800B resize，再经原共享DMA计算完整74图及生产post。没有TILE4或中间输出预载。63卷积RAW/Quant/Activation各15,097,600项、17,555,200B图输出及4条检测全部一致。只取得SIM_ONLY原始输入/静态模型与RTL_DDR_MODEL资格，MMIO提交来自C++，未宣称新固件执行、SD载入推理或实板。

| 实测项 | 结果 |
|---|---:|
| NPU周期 | 32,566,571 |
| 实际MAC | 4,371,456,000 |
| 物理DDR读/写字节 | 103,668,288 / 25,337,600 |
| AR / AW / B | 221,543 / 119,106 / 119,106 |
| endpoint LUT / FF / DRM / APM / LUTRAM | 29,205 / 17,024 / 77.5 / 152 / 4,183 |

50MHz仅逻辑独占DDR模型约0.6513s/帧、1.535FPS上界，实际MAC利用率约52.43%，不含CPU/视频并发或SD，非板级帧率。相对单时钟kernel31,900,342周期增加2.09%，口径新增原始预处理和生产native DMA/post重叠。AR221543提示原reader分段后命令仍多；预处理交错包导致AW82978，暂不另开优化候选。

旧C10 Full74既有记录5,336,941周期，新native为32,566,571，相差27,229,630周期（约6.10倍）。旧CPU/FreeRTOS时钟与新C++提交/原始输入口径不同，不将该比值冒充CPU或板级延迟实测；但吞吐代价必须保留，本候选不具备640模型5FPS资格。129,005,888B实际DDR流量约0.02951B/MAC，短命令/视频并发仍是下一阶段性能风险。

RRESP/BRESP两负向均阻止op0可见、无任何RAW计算发布。桥两工具验证真实B后Fence ACK、半字/4KiB/Reset/背压；MMIO两工具四例marker一致。ModelSim声明顺序与退出文件首因、native K27物理padding未初始化首因均保留，没有修改Golden或吞掉响应。新固件仅隔离适配ID50313701与真实峰值256；执行资格待补。

完整SoC综合442.625秒PASS：54716LUT、47977FF、241.5DRM、156APM、5501LUTRAM；相对fanout128分别-47602/-52742/-151/-413/-4020。141份非NPU源/约束不变，包含CPU/Cache/Boot/DDR/SD/Camera/HDMI/以太网/触摸/PLL/FDC；Boot实际INIT解码及lane/address通过。RAM实例枚举等于241.5DRM，旧feature/SPPF/retirement/前端权重池由本地54DRM Tile和图/向量RAM替换，非理论加减。完整结果见`SOC_SYNTHESIS.json`、`BOOT_INIT_AUDIT.json`、`SOC_RAM_MAPPING.json`。

唯一同Seed5/decon1 Place383.875秒通过：最坏拥塞297.40→256.56%、超100/200窗口82/21→35/6、估计线长2499214→755841；APM/DRM实际占位290/396→80/244。旧Window11/27已无新Tile APM；新热点位于Tile/source_map及接口附近。原先瓶颈是分散的Compute/全局结果退休与大容量并发存储共同造成的宏列/互连需求，非单一DMA mux。此次用局部行复用、权重/部分和及窄输出替换旧体系，整机映射与Router提供了结构改造的证据，不能仅归功于APM减少。四候选实测表及端口/周期见`../C10_ROWTILE_PARETO_20261030/COMPARISON.json`。

唯一45分钟预算Route仅耗307.672秒（PDS主体约301秒），95,843条网络最终0未布线、0重叠节点，185轮后完成；原Place及CPU175未动。实际route ADF SHA：`c28d61098f138eaf90db98c79b58548d15386b3cb0f948413f8d06aedb58f36c`。执行器后缀误判的原始FAIL/源码归档，`postroute.py`按真实工具终态与数据库核正，无重跑。见`ROUTE_AUDIT.json`、`ROUTE.json`及外部`run_route.log`。

**STA未签核**：同一份已布线数据库slow/fast八类报告完整导出，CPU/NPU同域最差Setup+0.446/+1.186ns、Hold+0.014/+0.013ns，Recovery/Removal及MPW均正。全局慢角Setup WNS/TNS=-0.978/-5.910ns、快角Hold最差-0.896ns；RGMII指针第一级、NPU IRQ/DDR FIFO跨域和DDR PHY输出需逐端点处理。47个无input delay、112个无output delay项需区分PHY内部、静态/异步及真正外部合同；不添加笼统false path。全部原始时序/例外/clock interaction保留，见`ROUTED_TIMING.json`。

交付顺序：当前候选CDC/DDR/IO签核→同源bitstream及新CPU/固件回归→同次SD完整装载后新Full74→连续帧/Camera真实预处理与检测框→授权板级CPU/DDR/CoreMark/NPU/视频验收。80类参考模型没有face身份，新固件仅构建通过；旧CPU Full74和完整SD装载是独立资格，不能拼接为新整机PASS。原V1、CPU175及正式RTL保持。

白名单清理仅native r1/r2已结束直接子86个.o/.d：3,416,440逻辑字节、3,653,632分配字节，ext4观察增量同额；68份保留文件重哈希通过，不宣称Windows VHDX缩小。r3、所有可执行/生成源/库/失败日志和PDS数据库保留。记录为`../EXPERIMENT_CLEANUP_REPORT_20261030_VISION_NATIVE.json`及AUDIT。所有研发仅本地提交，未Push/Merge/Tag或占板。

原始外部根：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_native_r1`；`NATIVE_r3_fault0.json`锁定所有输入与285.547秒完整执行日志SHA；`ENDPOINT_SYNTHESIS.json`锁定实际VM/SNR。复现入口`experiments/vision_native/run.py`与`soc.py`，已有目录不覆盖。
