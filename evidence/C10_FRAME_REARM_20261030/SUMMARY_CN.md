# 连续帧重入：隔离控制器验证

结论：ModelSim 与 Verilator 均通过三代重入握手和负向测试。仅为双时钟协调器原型，未接入正式 C10，不是两帧真实推理 PASS。源码、工具命令、日志 SHA 见 RESULT.json。

正式 endpoint 的 UI `ui_go`、NPU `started` 及软件 `execution_started` 均存在一次启动状态；只改软件 start 或只复位一个时钟域不可行。

最小接入方案：

1. CPU 复制本帧检测记录并标记结果已消费，关闭新提交；下一帧摄像头使用另一帧缓冲，推理期间禁止改写当前输入。
2. NPU 接收同步的 quiesce 电平，停止新请求；等待所有 AXI AW/W/B、AR/R、共享 DMA Fence、MMIO 响应排空，并清除/屏蔽旧 IRQ。不得复位共享 DMA 来丢弃响应。
3. 仅复位 endpoint UI/NPU、post 与片上缓存状态；不复位 CPU、DDR、SD、视频。NPU 域确认足够复位时钟后同步释放，UI 收到释放确认才增加 generation 并开放下一帧。
4. 软件清除一次执行状态、重新配置 graph/post；结果附 generation，旧 IRQ 不得被解释为新完成。超时 fail-closed，保留错误及 DDR；本原型 FAULT 需要外部恢复，不宣称自动取消任意在途 AXI。

静态权重/Bias 的 C10 偏移 `[0x04000000,0x06d06800)`对应 DDR 控制器地址 `[0x14000000,0x16d06800)`，原则上可常驻，endpoint 复位后片上权重缓存必须重装。尚须真实两帧监控证明该区无写入、CRC 未变，不能现在省略所有初始化。Camera 的 C10 偏移 `[0x02800000,0x02aa3000)`对应控制器地址 `[0x12800000,0x12aa3000)`，每帧更新；偏移其后到 `0x04000000` 含可变 scratch/panel，不是静态模型。须逐消费者证明每帧读前已写，或显式清零。

已测：三代成功、DMA/MMIO/IRQ 分阶段 drain、NPU 静默确认、未消费结果拒绝、缺失 DMA/NPU 确认超时且不伪造 reset/done、跨 UI125/NPU50 时钟释放。未测：实际 endpoint 两帧数值、DDR 权重保持、摄像头并发及板级 IRQ。正式 RTL 未修改。

复现：`py tools/run_c10_frame_rearm.py`，使用新的隔离目录；原目录禁止覆盖，现有输入不变时直接核对 RESULT.json 与日志，无需重跑。
