# 统一交付候选 RC1

CPU125/NPU50、ENABLE_NPU=1，正确TXD、IRQ/CDC与生产rearm在同一隔离源码中整合；保留CPU/Cache/DDR/SD/视频/以太网/LCD/Touch。原成功数据库未覆盖。

| 项目 | 正确管脚旧版 | 统一RC1 |
|---|---:|---:|
| LUT / FF | 54391 / 46859 | 54726 / 47281 |
| DRM / APM / LUTRAM | 241.5 / 156 / 5501 | 241.5 / 156 / 5501 |
| Place最坏 / >100% / >200% | 345.65% / 44 / 8 | 281.28% / 42 / 4 |
| 估计线长 | 771437 | 746236 |
| CPU/NPU慢角Setup | +0.551/+1.104ns | +0.229/+0.876ns |
| CPU/NPU快角Hold | +0.020/+0.033ns | +0.021/+0.020ns |

RC1综合454.531秒、Place414.562秒、Route264.047秒、Hold优化93.078秒、STA90.406秒。Boot真实RAM INIT/lane/地址解码PASS；153端口全部正确绑定；95112/95112网络成功，最终0未布线/0过用。优化ADF SHA：`f8ab6dba19cde3d14f8d084fcc862c9d786af565af9c899f51241a85131aea0f`。

Slow/Fast已报告Setup/Hold/Recovery/Removal、MPW及skew无失败；实际14 FIFO、32 Gray、IRQ与rearm request/ack首级覆盖通过。14条旧RAM综合别名诊断保留，最终显式mapped约束入口有效，默认GUI约束不签核。Route日志格式导致的首次收集FAIL也完整保留，仅修收集，不重跑物理任务。

两工具相同rearm激励通过3代、512B、4负向；与真实CPU同输入双帧148/126/8及原图→零图4→0的功能源码逐份核对，除哈希一致ROM路径外不变。原图完整数值Golden；零图仅metamorphic。应用入口CPU验证不等于Boot执行或BOARD。

Camera像素适配器全尺寸/色彩/非法调用/ASAN通过，但真实CPU证明视频CPU0x80000000仍经L1缓存，L2 bypass不足；fence后新帧192字节全部陈旧。原FAIL保留。隔离32KiB驱逐后备通过两次外部更新的实际CPU拷贝/独立读回及95040种PLRU初态检查；不改RC，需独占帧、保留缓冲和全帧性能验证，尚非Camera→NPU→HDMI闭环。见`CAMERA_*PROBE.json`及`CAMERA_CACHE_POLICY.json`。

同一启用SD的FreeRTOS ELF/app/Boot bundle已构建，app143460B。ROM路径、旧卡模型缺CMD18及r3首次W2停滞均保留。后者是测试平台把W2缩为256字，32beat容量无法达到64beat阈值，非生产RC故障；两工具已复现并验证正式2048字容量完成2560B。`sd_full_fifo_r4`恢复这一正式参数、增加只读状态及1M CPU周期无进展失败检测，继续无DUT模型/Camera/Tensor预载的全SD模型→两帧Graph74；RC RTL、固件、Golden和原断言不变，10800秒上限，终态以`SD_FULL.json`为准。

**决策：KEEP统一架构与新物理候选，正式bitstream阻塞。** `IO_SIGNOFF.json`逐组列出DDR外部合同、RGMII RX假设PCB偏斜、TX pad时序、SD/HDMI板级界限及独立DRC缺口。内部正余量不能替代这些签核；不生成正式bitstream，不上板。

复现：`experiments/vision_closure/release_candidate.py`按prepare→firmware→directed→synth→map_constraints→dev_map→place→route→route_optimize→sta；已有阶段禁止重跑。历史编译打包恢复及只读收集入口在脚本中显式分离。完整输入/固件/约束/ADF/报告SHA见`MANIFEST.json`、`DELIVERY.json`；大型数据库保留在外部`vision_closure_r1/unified_rc1`。
