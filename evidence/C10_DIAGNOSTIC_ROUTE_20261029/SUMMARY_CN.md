# 本轮真实交付与物理决策

CPU指令驱动生产SD软件，经原生SD控制器/卡引脚模型、共享DMA、DDR模型到uncached CRC，512B正常及BRESP/数据破坏拒绝均通过，提交`c17a469`。见[SD证据](../C10_SD_CPU_PAYLOAD_20261029/SUMMARY_CN.md)。此为raw-LBA/RTL_DDR_MODEL资格，不是FatFs、完整payload、SD→C10或实板。

唯一诊断Route直接复用正确INIT、fanout128的placed ADF，耗时2408.844秒；时钟网络完成，普通网络221133条，第38轮仍28898条未布线、81734处过用，按40分钟预算主动中止。不是自然Route FAIL或PASS。10/20/30分钟剩余网络为72264/51402/37336。原数据库SHA保持；无最终STA/bitstream/BOARD。

候选LUT102318、FF100719、LUTRAM9521、DRM392.5等效、APM569；405个DRM primitive占396个物理grid，不能混淆数量口径。Place最坏338.68%→297.40%，超100%窗口66→82、超200%窗口24→21、估算线长2668819→2499214。局部改善未解决全局竞争。

Router原始pre-route估算WNS/TNS为-963/-5589、WHS/THS为-1797/-2227397，单位保留工具原值，不能当最终多角STA。此次中断未导出具体blocked-net名单；不能从窗口模块占比捏造网络根因。原始拥塞与阶段、输入SHA、停止过程见[RESULT](RESULT.json)、[实际Tcl](actual_route.tcl)、[Router日志](run_route.log)、[控制台中断审计](CONSOLE_INTERRUPT.json)。`wait_on_tasks`超时返回0、`stop_flow`未停止worker的实际过程全部保留，最终仅对核对过的独立worker控制台发Ctrl+C；CPU175 GUI PID63304保留。

目前首选处理远距离B Operand分发：已定位1024/1536条Operand→APM边，几何P95为958，而27648条APM→shadow边P95为238；位置覆盖不完整且不是布线路长。唯一四行分组同沿寄存器候选增加1536FF、116LUT，模块DRM0/APM515不变、定向周期精确一致，新Full74已PASS且全部算子/周期/DDR与基准相同，整机综合进行中。四mesh同时有效，未证明可直接2:1 Folding。见[连线证据](../C10_PHYSICAL_ARCHITECTURE_20261029/CONNECTIVITY.json)及[候选结果](../C10_OPERAND_GROUPS_20261029/SUMMARY_CN.md)。模块映射不代表整机物理收益。

下一步仅按新Full74→一次整机综合/INIT审计→同Seed一次Place检验该候选；本轮Route授权已用完，不重复Route。完整payload/FatFs、真实SD卡/DDR PHY、摄像头预处理和真实NPU检测画框仍待验证。没有Route/完整STA前不生成交付bitstream，不上板、不Push。

清理见[报告](../EXPERIMENT_CLEANUP_REPORT_20261029_DELIVERY.json)：仅4个已结束ModelSim库，97文件、202752720字节；逐文件SHA、删除清单与计数一致。PCF迁移外部归档不计作释放空间，所有关键物理数据库与原始输入保留。
