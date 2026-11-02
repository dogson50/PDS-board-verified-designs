# RC2实板HDMI分段定位

**结论：同一RC2已显示真实绿色粗框；完整DDR视频仍FAIL。第一异常边界是部分W0数据落地到完整帧交付/R0扫描，尚不能归因为某一个PHY或DMA错误。**

- 位流仍为`fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d`，ADF仍为`1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811`。没有新配置、复位、综合、Place或Route。
- 839B程序仅执行UART/DDR冒烟，不产生视频，也不启动NPU。R0由像素帧请求自动触发，但`RFIFO_VIDEO.v:179`要求成功W0整帧提交；不需要839B另写启动寄存器。
- 一次彩条发送600帧/790200包完成，发送器退出0、NIC错误无新增；用户反馈黑屏，**画面FAIL**。发送完成不等于FPGA接收成功，未重复发送。
- 1194B SRAM诊断经原UART loader运行，实际读回OSD帧ID`48444d31`、generation1、status0。用户照片可见黑底绿色粗框，证明CPU→MMIO→像素域提交→OSD→实际HDMI可见画面。框为诊断数据，不是NPU检测结果；不签核全RGB、DDR视频或长期稳定性。照片仅存对话，未取得原图字节，不编造SHA。
- 定向ModelSim使用冻结CDC/readout/OSD，完整921600有效像素、52736绿色像素及44次写入通过；是寄存器BFM组件测试，不是CPU/DDR/PHY联合仿真。
- 首次静态DDR采样72字，0号缓冲首行8色中心全部正确，其余样点不完整。随后唯一一次边界诊断只读3个缓冲共2764800像素：0号缓冲前5760像素连续正确，首个错误在第4行、第640列（从0计数），DDR字节偏移23040，实际`02242826`、预期`000000ff`。完整正确行只有4行；另外两缓冲从首像素即不匹配。5760恰等于9个640像素FDMA块的长度，但**没有测得9次真实descriptor完成，不能据此断言DMA卡死**。

**已证实与未证实**

部分输入确实经过接收/W0到达DDR，物理HDMI也能出可见框；整条链路不是完全静默。仍未区分RGMII/FCS丢包、packet slot/admission中止及恢复、FIFO溢出、W0/FDMA/BRESP错误。R0是否曾接到提交、实际take数量未读到，不能把“当前视频缓冲不完整”改写成“实测commit计数为0”。`0x0b0=1`仅证明视频输入启用、未获NPU租约，不证明W0没有帧。

当前顶层已有相关诊断线，但没有CPU MMIO出口；模糊LED照片不用于认定LED6状态。下一项只做最小只读诊断快照接口，覆盖raw/post-slot FCS、包/丢弃计数、admission abort/ACK、W0进度/提交/错误、最终BRESP及R0 take，并先定向验证丢包、溢出、abort恢复和响应错误。**本轮不新增物理构建，不重编程板卡，不先改数据通路。**

Cache范围：两次DDR诊断期间发送已停止，没有视频写入；第一次冷读，第二次读取同一静态内存时段。它们不依赖虚假的`0x800/0x900`别名或fence失效缓存，也不是生产视频Cache一致性证明。

**复现与保存**

源码在`experiments/vision_video/hdmi_{osd_diagnostic,video_probe,video_boundary}.*`及相关board脚本；板卡脚本会操作UART或发送网络，语法检查只能用AST，不可直接运行。仿真入口`py -3 experiments/vision_video/hdmi_osd_diagnostic.py`有独立目录保护，不覆盖本次产物。

`RESULT.json`是当前结论；`RAW_INDEX.json`保留最初46份文件，`BOUNDARY_INDEX.json`另存15份边界证据，全部SHA核对。冻结候选171项设计输入、321保护项及ADF/位流重新核验不变。外部完整数据库仍在原实验工作区，远端原始日志未动。

终态：原RC2位流保留，CPU完成2156B只读诊断后停在固件循环，绿色OSD保留；COM7关闭，真实字节锁释放。未回滚、未写Flash/SD、未改跳线，未干预CPU175或队友。V1/RC1/原RC2和既有基础冒烟记录保持独立身份。
