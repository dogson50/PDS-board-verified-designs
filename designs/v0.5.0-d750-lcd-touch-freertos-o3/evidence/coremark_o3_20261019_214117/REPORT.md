# 全应用 O3 第一版（历史）

该版本全应用 O3、DDR 执行和 staged UART 下载已在
evidence/board_20261019_220210 通过两轮 performance/validation CRC、
软件读回 CRC、测后 tick 恢复和 irq_faults=0 检查。最终 bundle 位于
candidate_fractional，身份和独立 cycles 复算见 RESULT.json。

该版计时区间屏蔽 MIE。用户随后要求测评中保留触摸和切页，已经由
evidence/coremark_interactive_20261019_221017 替代；此目录只保留历史证据。
当前活动软件和下载包见 evidence/SOFTWARE_RELEASE.json。
