# CPU 驱动实际 endpoint 两代前缀

**PASS：两代 op0/op1，非两帧 Full74。** 实际 CPU125/NPU50 仿真，CPU、Cache、共享 DMA 与 DDR 全程不复位。每代实际计算并逐值核对 2,457,600 个 RAW/quant/activation，DDR 输出全量 Golden；第二代前毒化输出。CPU 实际 uncached 读取每代 16 个输出 word，CRC 正确。

运行 79.156 秒，编译 73.297 秒。两次 start、一次 endpoint UI/NPU 排空复位；最终 AXI AW/B/AR=8562/8562/6898。静态权重区 `[0x04000000,0x06d06800)` 的 47,212,544 字节前后 CRC 均为 `bf804191`，实际 AW 监控禁止覆盖。复位时 MMIO=0/0、AW=B，CPU/DDR 不复位；仅据此确认此前缀的权重保持，不推定完整图 scratch 生命周期。

资格限制：裸机 CPU，非 FreeRTOS ISR；两代同一原图、仅两个算子；模型和输入 SIM_ONLY。CPU GPIO marker 请求的是验证专用 supervisor，不是新增正式 MMIO/API。正式 endpoint 和 `npu_service.c` 仍 one-shot；完整两帧74算子、Camera 数据所有权、SD 整模型与板级资格仍 PENDING。

首次 r1 在首个 activation 失败，RAW/quant 正确。只读 observer 定位新 TB 未跳过 `connected_reference.bin` 的 6,553,600 字节预处理前缀；r2 仅修正参考 seek 与软件 CRC 取数位置，不改 DUT/Golden 或放宽断言。失败源码、日志、对象及 observer 保留，见 RESULT_R1_FAILURE.json。

RESULT.json 为实际运行结果，PREPARED.json 为源码/输入 SHA 和命令，ARCHIVE.json 索引编译、固件、ROM/Boot 与可执行文件。运行前未单独记录的 ROM/Boot SHA 明确标为运行后核对，不倒填为运行前证据。复现入口 `tools/run_c10_actual_prefix_rearm.py` 的 `prepare/compile/run/archive --correct-reference`；已有 PASS 不重跑。
