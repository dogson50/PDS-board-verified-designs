# 完整模型文件的真实 CPU/SD 跨簇读取

**KEEP：RTL_DDR_MODEL，裸机 CPU125/FatFs/SD 的 8KiB 窗口通过；不是整模型部署、FreeRTOS、NPU 或 BOARD PASS。** 不改生产 RTL、固件 CRC 或 Golden。三个用例复用同一个已编译 CPU/DDR 库和同一份 9808B Boot 固件。

| ModelSim 2020.4 | 正常 | BRESP 错误 | DDR 数据破坏 |
| --- | ---: | ---: | ---: |
| 耗时秒 | 153.063 | 110.297 | 113.328 |
| CPU 周期 | 6931578 | 5702131 | 5767775 |
| DMA start/done | 3/3 | 1/1 | 1/1 |
| DMA 目标 word / CPU 读回 word | 2048/2048 | 1024/0 | 1024/1024 |
| AXI AW/B/AR | 16/16/2048 | 8/8/0 | 8/8/1024 |
| 判定 | 字节、CRC、guard、EOF 全通过 | 固件拒绝 | 固件 CRC 拒绝 |

使用实际 18,342,912B MODEL.SEG，完整文件 SHA256 为 `8cbcaa957f1dd587ef6d115c99dfec93989d6439bc2e1277c2528b69890483cc`。64MiB FAT16 镜像含 4479 个隔簇分配的数据簇，独立遍历 FAT 并重建全文件 SHA 一致。真实 CPU 读取文件偏移 2,764,800 和 18,338,816 处的各 4096B；后者分成 6+2 扇区并跨不连续簇，CRC 分别为 `89c25646`、`139af9a4`。SD CMD/CRC7/DAT/CRC16、生产 AXI2SD/FIFO/writer/共享 DMA、DDR 与 CPU uncached 读回均参与，完成标记必须在写响应结束后出现。镜像全量核对是离线资格，RTL 实际只读这两个窗口。

## 首次失败与修复

r1 卡模型缺 CMD18；r2 监控误把生产 DMA 的 32B 行地址当逐 word 地址。r3 在尾部第 7168 字节首次出错，ModelSim 和 Verilator 只读观察均失败：错误已出现在 SD 接收字节，早于 W2/DDR，CRC 正确拒绝。根因是卡模型 CMD12 没有中止正在发送的旧块；随后 CMD18 接收到了旧 LBA 的零数据。r4 生成语法错误，vlog 虽退出 0，但日志有 Error，明确 FAIL。

r5 只在测试卡模型加入 generation 取消，逐 DAT 沿终止旧传输；r2 到 r5 加载的固件二进制 SHA 完全相同。没有吞掉错误、替换数据、修改正式控制器或放宽字节断言。r1～r4 日志、原始源码和 SHA 全保留；r3 Verilator 是失败诊断，不是跨工具 PASS，也不宣称周期一致。

## 交付边界与下一步

两个窗口写入固定测试区域 CPU `0x94020600/0x94021600`，是**传输测试的重定位样本**，不是正式模型逐地址映射。首窗口拼接的紧凑文件字节实际来自 C10 偏移 `0x04000000` 的512B、`0x04020000` 的2560B及`0x04040000`的1024B；其中的逻辑零洞没有在本窗口测试重建。尾窗口正式位置是`0x06d05800`。模型部署必须使用已有687段表恢复原地址与ZERO，不能将这8KiB直接作为完整模型的连续权重输入。

这次消除了原六个 LBA 卡模型不能访问完整文件及 CMD18/CMD12 的测试阻塞。现有生产 c10_payload 已支持 687 个 DATA/ZERO 段，逻辑 72,378,368B、CRC `ecb31740`；仍必须真实初始化并读回 54,035,456B ZERO。完整模型 CPU/FreeRTOS/SD 的全地址装载与随后 Full74 尚未完成，不能把本结果与旧 SIM_ONLY Full74 拼接为 PASS。Camera 每帧输入、scratch 和常驻权重所有权仍按原合同分别管理。

物理配置未变化：较优参照 LUT102318/FF100719/DRM392.5/LUTRAM9521/APM569，Place297.40%、82/21 个超100/200窗口。反馈 Folding 已 REJECT，不重试、未开新 EDA。Route/多角 STA/bitstream/BOARD 继续 PENDING。

复现入口：`py -3 tools/run_c10_native_model_card.py <prepare|build|run|archive> --revision r5`，run 分别指定 `--case nominal/bresp/corrupt`；已完成目录不可覆盖。RESULT.json 索引输入、固件、镜像、SD 命令序列及全部原始证据 SHA，PREPARED.json 保留范围和预算。外部 `experiments/deployment_r1/native_full_card_r1..r5` 与 CRC 共享编译库保留。
