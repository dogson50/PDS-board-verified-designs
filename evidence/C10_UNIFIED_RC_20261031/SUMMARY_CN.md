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

两工具相同rearm激励通过3代、512B、4负向；与真实CPU同输入双帧148/126/8及原图→零图4→0的65份功能源码逐份核对，除哈希一致ROM路径外不变。原图完整数值Golden；零图仅metamorphic。应用入口CPU验证不等于Boot执行或BOARD。另以RC原CPU/Cache/Boot/UART从PC0x2000运行，134114周期/14取指burst后从物理TX独立解码`FREERTOS_BOOT`13字节；仅Boot前缀，尚非Boot→新应用装载，见`BOOT_PREFIX.json`。

Camera像素适配器全尺寸/色彩/非法调用/ASAN通过，但真实CPU证明视频CPU0x80000000仍经L1缓存，L2 bypass不足；fence后新帧192字节全部陈旧。原FAIL保留。隔离32KiB驱逐后备通过两次外部更新的实际CPU拷贝/独立读回及95040种PLRU初态检查，继而真实mtime/IRQ和FreeRTOS组件通过；仅适用CPU不写入的DMA视频缓冲。未链接RC，仍需生产不可变帧租约、保留缓冲、全帧成本、frame_id/generation匹配和NPU结果提交OSD，尚非Camera→NPU→HDMI闭环。前两项旧组件缺精确源快照，二进制/日志及SHA保留，后三项源快照完整，见`CAMERA_SOURCE_ARCHIVES.json`。

同一启用SD的FreeRTOS ELF/app/Boot bundle已构建，app143460B。ROM路径、旧卡模型缺CMD18及r3首次W2停滞均保留。后者是测试平台把W2缩为256字，32beat容量无法达到64beat阈值，非生产RC故障；两工具已复现并验证正式2048字容量完成2560B。恢复正式参数后，唯一`sd_full_fifo_r4`执行10799.953秒、退出124，按预算结束且不重跑。无DUT模型/Camera/Tensor预载，RC RTL/固件/Golden/原断言不变。

**同次SD→Full74未PASS。** 最后采样初始化68629540/72378368B、CRC12494336word、DMA8049/8049、AR/AW/B=12536584/12628945/12628944；PC0x84308190仍是scratch写零，0算子、无MODEL_READY或完整双帧标记。已记录的权重/Camera校验进度不能代替全模型终态。ELF三指令及相邻样本证明持续写入，约15.07994CPU周期/B、4B/AW；不是总线死锁或已证实算术错误，也不是最终内存快照。原始日志SHA `77893ab471c0bda54bae760742057503a9e9a45027ba07636184ec8ace1ecfa4`；见`SD_FULL_TERMINAL_DIAGNOSIS.json`、`DELIVERY.json.full_sd_terminal`。

**决策：KEEP统一架构与新物理候选，正式bitstream阻塞。** `IO_SIGNOFF.json`逐组列出DDR外部合同、RGMII RX假设PCB偏斜、TX pad时序、SD/HDMI板级界限及独立DRC缺口。内部正余量不能替代这些签核；不生成正式bitstream，不上板。

下一项唯一优先交付是统一RC的真实外部IO/独立DRC及最终STA签核，随后才能生成匹配bitstream。其后仍需Boot到正式应用、同次SD模型→Full74、Camera帧所有权/一致性/OSD集成和授权板级CPU/DDR/CoreMark/NPU演示；当前80类参考模型不是最终face checkpoint。历史V1板测不转授。清理报告`../EXPERIMENT_CLEANUP_REPORT_20261031_UNIFIED_RC.json`：0文件、0B，保留共享obj和全部成功/失败证据；原SD任务已退出，CPU175 GUI63304仍在。本地输入/诊断提交`fedbea8`，最终归档提交由Git历史记录。

复现：`experiments/vision_closure/release_candidate.py`按prepare→firmware→directed→synth→map_constraints→dev_map→place→route→route_optimize→sta；已有阶段禁止重跑。历史编译打包恢复及只读收集入口在脚本中显式分离。592项输入/固件/约束/ADF/报告SHA见`MANIFEST.json`、`DELIVERY.json`，Windows同文件大小写别名核对一致后合并；大型数据库保留在外部`vision_closure_r1/unified_rc1`。
