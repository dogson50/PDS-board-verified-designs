# 连续帧 rearm 的真实 IRQ 控制器联测

KEEP 此项验证。CPU125/UI 与 NPU50 时钟下，将隔离 rearm 协调器接入生产 soc_irq_controller，保留端点原有两级 IRQ 同步结构。三代持续高电平完成事件均通过 pending、claim、EOI、局部双域 reset 和重新触发；DMA 未排空或 ISR 未 EOI 时禁止 reset，没有遗留 pending、active 或 level_hold。正式端点、IRQ 控制器和固件未改。

本测试的 NPU visible 条件由激励产生，不执行 CPU 指令或 NPU 计算，因此仅为 RTL 协议 PASS。实际两代 op0/op1 的数值与权重保持证据另见 C10_ACTUAL_PREFIX_REARM_20261030；二者不能拼成 FreeRTOS 两帧 Full74 PASS。下一项仍须接正式 rearm API、真实 ISR，以及 Camera/结果 generation 所有权。

复现入口：`py -3 tools/run_c10_frame_rearm_irq.py`。已有目录不可覆盖；源码 SHA、命令、日志和完成文件见 RESULT.json、ARCHIVE.json。ModelSim 正常退出并收到唯一完整完成标记才通过，无 PDS、STA、Bitstream 或 BOARD 资格。
