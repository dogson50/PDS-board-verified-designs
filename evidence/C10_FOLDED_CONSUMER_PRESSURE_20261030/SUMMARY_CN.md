# Folding 因果背压前缀：按预算停止

新增只读依赖观察已定位该激励的阻塞链，入口`dependency_observer/DIAGNOSIS.json`。复用原失败RTL archive，链接4.313秒、观察56.031秒，原模拟器/库/失败日志SHA保持；不重新编译RTL。10000至49980个hold周期的五次采样完全一致：DDR WREADY停在op0输出`0x011431a0`，writer及output0满；两个preprocess mirror均ready=11、load/execute stripe4/2，ingress valid/ready为110/001、camera为1/0。正式ingress必须等全部pending消费者接收后才能emit；window1仅载入8行，下一个tile_y4没有ready_rows，所以op1生产者在tile20静默。不是延长等待能解决的覆盖缺口，也不能据此宣称算术错误或FPGA物理根因。停止整条写通道hold方向，Folding仍暂停。

结论：**FAIL_ACTUAL_CONSUMER_PREFIX_COVERAGE，55.765秒停止；不运行Full74、整机综合、Place或Route。** 不是算术错误或物理REJECT。正式RTL、Golden和全部原断言保持。

独立retirement/mirror双槽背压已取得同源ModelSim及Verilator可见性控制的功能资格，详见`../C10_RETIREMENT_MIRROR_20261030/VISIBILITY_CONTROL.json`。默认Verilator与-O0首写包错误仍保留；未修改生产编码器。

此次不是再次扫描DDR等待比例，而是唯一一次因果激励：op1 tile8开始有限DDR WREADY阻塞；只有实际mirror双槽已满、retirement消费端阻塞且真实生产者也阻塞时才释放，最多50000个UI周期。只改变仿真DDR模型的合法写背压，CPU写及读通道保持原协议，无force、无替代响应。编译78.157秒，原计划前缀200秒；在内部上限提前fatal。

| 首个停止状态 | 实测 |
| --- | --- |
| 持续阻塞UI周期 | 50000 |
| retirement fill/read tile | 20 / 20 |
| 输入valid / ready | 0 / 1 |
| retirement输出valid / ready | 0 / 1 |
| mirror ready bank | 01，仅一个槽 |
| mirror fill/read stripe | 1 / 0 |
| NW/NR request | 0 / 0 |

该写通道激励使生产者先在条带边界静默，未触发预期双槽/双retirement Bank饱和。因此“延长/增加平均DDR写等待就一定覆盖region1重叠”没有依据。新增只读观察已证明上游全局写背压经预处理mirror和ingress阻断输入行的具体依赖；不能据此断言共享DMA死锁，也不能证明所有合法系统激励都不可能重叠。停止该激励，后续须有独立可达的覆盖合同；禁止继续盲扫等待参数或放宽旧覆盖断言。

此前Folding全74数值已完成但最终覆盖FAIL，本次前缀也不构成Full74 PASS。候选模块APM-256，LUT+11456、FF+23765，DRM/LUTRAM不变；没有整机或物理收益测量，不进入下一EDA阶段。冻结CPU125/NPU50、392.5DRM完整参照保持，旧Route中止和全部数据库保留。

复现入口`tools/run_c10_folded_consumer_pressure.py`，阶段prepare→compile→probe；失败后run阶段明确拒绝。PREPARED含全部RTL/固件/输入SHA及精确命令，testbench.patch/ddr.patch显示仅增加激励与观察。原始RESULT、日志及DECISION保留。测试时钟沿用CPU/UI170、NPU100仿真环境，不能冒充CPU125/NPU50物理STA或BOARD。
