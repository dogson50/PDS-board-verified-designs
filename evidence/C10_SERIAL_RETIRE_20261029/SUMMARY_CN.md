# 串行 retirement：模块与Full74通过，整机物理收益待测

唯一改动是下一command必须等待32个retirement beat全部接受；保留原512个MAC pair、完整精度和APM累加器，以稳定的已提交累加器输出替代1024×27bit物理shadow快照。Mask/Tag/Mode快照、原三周期drain、Fence、AXI/DMA/CDC和固件合同不变。无新增RAM或DDR事务。

固定输入源SHA `356cb5a2…59f5f7`，候选SHA `5ee3555d…8b6007`。生成器精确检查1024份绑定，反向变换逐字重现冻结源；只有声明前移、快照别名化/删除赋值、command-ready增加输出存活条件。原正式RTL未替换。

| 层级 | 冻结基线 | 串行候选 | 资格 |
| --- | ---: | ---: | --- |
| 模块 LUT | 14151 | 13949 | PDS实际综合 |
| 模块 FF | 36572 | 8915 | 净减27657，shadow FF确为0 |
| DRM / LUTRAM / APM | 0 / 0 / 515 | 0 / 0 / 515 | 未增加容量或计算宏 |
| 模块 Setup / Hold | +10.761 / +0.619ns | +10.761 / +0.619ns | 综合估算；模块输出无外部捕获时序，非整机STA |
| Full74硬件周期 | 5336941 | 5646131 | +5.7934%，SIM_ONLY CPU/UI170、NPU100 |
| DDR AW / B / AR | 18440 / 18440 / 43533 | 相同 | 实际事务计数 |
| 数值/检测 | 74 / 63卷积 / 4检测 | 相同 | 全部15097600 raw/quant/act与17555200可见字节Golden |

定向ModelSim为独立握手的原版/候选对照，416个输出全位相同，覆盖三模式、部分shape、K1/2/33/2304、正负signed24溢出、背压及两类复位。有限序列12项suite为9127→9464周期；不是完整模型吞吐估计。

首轮Full74已完成全部数值/检测检查，在最终覆盖报告因region1没有旧版要求的读写重叠而FAIL，原始日志保留。新调度有意取消该并发：隔离测试仅把region1覆盖要求改为零重叠，region0仍要求重叠，保留所有端口/数据/Phase/Fence语义断言，并新增全程command/feed排他检查。修订后的Full74编译78.969秒、运行519.203秒，完整PASS。不能把首轮FAIL抹去或继承成未修改测试的PASS。

整机综合在外部 `serial_retire_r1/soc_synth_initialized`，808.344秒完成：LUT102385（+67）、FF73140（-27579）、DRM392.5/LUTRAM9521/APM569不变。实际shadow FF为0，逐层RAM映射完全不变。48个Boot RAM的13354个有效word、写入位线及地址顺序通过实际INIT解码；原CPU125/NPU50、完整Cache/74图/外设、原PLL/FDC/ROM不变。综合估算CPU/NPU同域Setup+0.785/+8.643ns；跨域/DDR Hold问题仍在，非STA PASS。

DRM目标≤385尚未达到；继续的理由是实测减少计算区27579个FF及其捕获/时钟通信，而非将模块数字相加。尚待唯一同Seed5/decon1 Place判断拥塞、线长、宏局部密度及实际路径。前述模块FF减少27657与整机净减少27579的差异是跨层优化代价，已保留实际网表，不能忽略。

**当前决策：KEEP_FOR_SINGLE_SAME_SEED_PLACE，不是物理KEEP。** 整机资源/INIT门禁已满足；Place无系统性改善则REJECT，不Route。若明显改善，最多一轮45–60分钟有界Route，仍须真实多角STA/CDC/IO、bitstream及授权板测。

复现入口：`tools/run_c10_serial_retire.py` 的 prepare、simulate、synth、serial_full74_tb、archive_full74、soc_synth；Full74使用 `run_c10_single_stripe.py`，实际命令/全部源SHA保存在归档RESULT。PDS后处理曾因过宽正则停滞，已仅停止确认无PDS子进程的本次Python统计器，复用完成的网表归档；PDS未重复执行，恢复记录的退出码为未知，依据完成日志/SNR/VM记录综合资格。
