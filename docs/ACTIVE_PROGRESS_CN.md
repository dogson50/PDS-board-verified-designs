# D750 v0.6 SoC 当前进度

> 当前简报仅维护在 [ACTIVE_PROGRESS.json](../evidence/ACTIVE_PROGRESS.json)，任务与授权入口为 [ACTIVE_GOAL_CN.md](ACTIVE_GOAL_CN.md)。以下全部是保留的历史记录，不是当前执行状态。

## 历史：RC2真实绿色框通过，视频异常定位到完整帧交付边界

> 2026-11-02 当前覆盖：19:04自主受控易失板测授权有效，每次保持身份/电气依据/SHA/真实锁/空闲检查。目标图像首次实板op0 CRC失败，用户照片有图无框；输入诊断已定位TILE4首差`0x90560ed1`实际`3b`/期望`4b`，W0与resize全字节正确，prefix与捕获TILE4的独立计算全匹配。正在隔离验证尾段RAM映射修复，尚无非零框/OSD/连续摄像头PASS。入口为`ACTIVE_GOAL_CN.md`及`../evidence/ACTIVE_PROGRESS.json`，上方等待单次授权属于历史。

只读诊断原型现已完成并定向验证：真实收包/FCS→admission→W0/uiFDMA/AXI DDR模型→R0逐像素读回，正常两帧及丢包、坏CRC、FIFO溢出、真实abort ACK恢复、BRESP错误拒绝均PASS。四域锁存、MMIO背压、31次CDC捕获、缺时钟超时及迟到ACK拒绝通过；空R0描述符序号改为仅记录实际take，所有读数拒绝X/Z。隔离四文件overlay+新观察器，约3.2k FF仅静态估算；1940B固件只构建。原候选787文件不变，无新综合/P&R/板卡操作；仅提出一次诊断实现计划。实板根因尚未知，证据及复现见`../evidence/C10_RC2_VIDEO_DIAG_20261102/SUMMARY_CN.md`，当前无运行任务。

2026-11-02同一`fae3063e...`位流已通过实际CPU/MMIO像素域提交并显示绿色粗框，用户照片确认；不是NPU检测框。600帧彩条发送完成但显示黑屏，仍FAIL且未重复发送。只读3个视频缓冲后，0号缓冲前5760像素连续正确，首错为行4列640/字节23040，只有4个完整正确行。证明部分收包/W0写入，不证明整帧提交、R0扫描或完整RX通过；当前没有FCS/admission/W0错误计数的CPU出口，具体根因仍需最小只读诊断快照区分，不能据9个DMA块长度断言卡死。

冻结CDC/readout/OSD定向ModelSim921600有效像素/52736绿色像素/44次写入通过。实板仅UART加载SRAM诊断，无新FPGA配置/复位、P&R、Flash/SD写入或长仿真。61份原始证据分两份SHA索引保存，171项设计输入/321保护项及ADF/位流复核不变；串口关闭、真实锁释放，2156B只读固件已完成，绿色OSD保留。结论及下一项诊断见`../evidence/C10_RC2_HDMI_BOARD_20261102/SUMMARY_CN.md`。V1/RC1/原RC2及CPU175不变，不Push/Merge/Tag。

## 历史：V1健康及RC2首次实板UART/DDR冒烟通过

2026-11-02早间用户现场上电后，恢复显式历史私钥SSH，实时无活动Pango下载/串口占用任务。独立包上传新目录并核对SHA，原真实字节锁覆盖两次完整会话。V1唯一PG2L200H、DONE=1、真实921600 UART、128KiB cached/uncached DDR及原NPU微测试通过；独立QPC测量CPU124.994388–125.028172MHz，中值125.011280MHz。原runner退出0，用时84.062秒；未运行CoreMark长测。

在V1通过后取得用户独立RC2授权，新位流`fae3063e...`实际配置易失SRAM/DONE=1，原Boot下载839B到0x2000，真实CPU对0x90020000执行两种4KiB写入/读回，61B UART完整输出`RC2_SMOKE_BEGIN`及`RC2_SMOKE_PASS bytes=00001000 crc=48715463`；退出0、35.329秒。不是Graph74/SD/Camera/HDMI画框实板PASS，不把V1结果迁移给RC2。

用户确认HDMI接线，锁定/帧像素仍待验收。自己的配置服务/串口正常关闭，原字节锁释放且后探针FREE；保留成功RC2诊断态，未回滚、未写Flash/SD或改跳线。19份V1与13份RC2原始文件均与远端SHA一致，另归档6次传输及执行源，总56份原始证据；凌晨失败/离线包/全部冻结物理成果不变。本轮无新PDS/仿真/清理。证据`C10_RC2_BOARD_SMOKE_20261102/RESULT.json`、`SUMMARY_CN.md`；下一步优先RC2生产视频/HDMI基础验收。

## 历史：RC2本地位流与首测包完成；板卡操作暂停

2026-11-02最新授权下，直接从优化ADF `1af6bf51...`生成RC2 HDMI修复版SRAM位流：9,188,552B，SHA256 `fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d`。PDS退出0、67.64秒，仅Generate Bitstream；没有重综合/Place/Route。533项输入、321保护项、153管脚、实际Boot INIT与反相HDMI时钟身份通过，冻结候选787文件不变；资源仍55603LUT/48335FF/241.5DRM/156APM/5501LUTRAM，原Route96337/96337与27端点四组时序保持。

13条Map诊断按2011一条、2018四条、2009八条逐项归因，与已验收V1归一化FDC路径后相同；本次生成无Error/Critical。独立DRC没有已核实入口/PASS，不能用工具正常退出替代；RGMII/PCB和完整外部IO仍保留限定范围。help探索中的不支持命令错误另存，不当作位流失败，也不隐去。

独立首测包包括原V1、RC2、839B固件、预期UART/CRC、运行/回滚入口及一页现场清单，ZIP SHA `605ca33bb9266697413e219d2258693172e22f91afce1c044a06f5edff55fedd`。完整包SHA/ZIP CRC/AST及7项离线安全测试通过，未上传远端。原JTAG空链失败保持原件；今晚新增SSH/JTAG/UART/板卡配置均0、删除0。明早唯一等待现场确认安全上电/连接/跳线附件及释放；之后先已授权V1健康检查，失败即停，V1通过后单独申请RC2编程。证据：`C10_RC2_OFFLINE_DELIVERY_20261102/`。

## 历史：授权健康检查已实际扫描，目标JTAG无响应后停机

2026-11-02以历史私钥SSH成功，在原首字节独占锁下执行一次JTAG扫描。Cable II被识别，但目标器件为空，`JtagServer-0306`、配置shell退出1；不是SSH失败或锁冲突。没有重试、配置/复位FPGA、打开COM7或写Flash/SD。DONE未读，不是DONE=0；UART、128KiB DDR/CRC及原runner均NOT_RUN，不宣称本次健康PASS。

自己的配置服务96248已停止、锁释放；停止后只读SSH退出0，无配置进程/65420监听，远端GUI/MCP和本地CPU175 GUI63304保持。未重写原配置，无需回滚。现场暂时无法确认供电/J20/J24/附件状态；只需现场定位目标供电、JTAG连接及参考电压，不再索要通用资料或重复申请使用许可。故障排除前不重试。

原冻结V1/RC1/RC2及所有成功失败证据保持，RC2 Route96337/96337及HDMI27端点双角资格不变，无新位流。V1 PASS后继续RC2最终合法性/同源位流的条件尚未满足，无新PDS/仿真或缓存删除。真实失败及SHA：`C10_V1_HEALTH_20261102/RESULT.json`、`raw/scan.log`；旧预检记录保持历史身份。

## 历史：远端流程已恢复，申请冻结V1健康窗口

2026-11-02使用`id_ed25519_a800`限时SSH公钥认证退出0，远端Xiaojun/xj_desktop。两次首字节`LK_NBLCK`取得并立即释放，锁文件1B、size/mtime不变；锁文件存在不代表占板。最后无cdt_cfg_shell/cdt_js/openocd、65420无监听；PDS GUI51668/90092、MCP90928/69184及Quartus后台服务保留。队友read_banks8是离线模块综合，最终其Python/PDS子进程已退出，未发现活动占板者。

V1 bitstream `b4a55ebb...`、loader `007e65e8...`、qualified runner `605e1203...`远端SHA匹配归档，旧designs/host脚本较早，不调用。10/23 Cable II/PG2L200H/DONE=1、cached+uncached128KiB DDR和双模式CoreMark原日志已复核。V1为CPU125，不冒充CPU175/C10。当前只需用户/肖俊确认一次维护窗口及同一板安全供电/跳线附件未变，再实际扫描/易失配置/921600UART；本轮尚未执行，不要求新增通用板卡资料。

修复RC2的533输入、321保护项、13物理产物SHA通过；96337/96337 Route与27端点双角资格不变。2011/2018/2009共13条Map告警与验收V1相同（只归一化FDC路径），已完成继承归因，不是独立DRC PASS。RC2仍无位流，剩余工具最终合法性/位流诊断处置与同源SRAM镜像。证据与待授权命令：`C10_REMOTE_BOARD_RECOVERY_20261102`。无新PDS/仿真/板卡操作或清理，原物理数据库及CPU175 GUI不动。

## 历史：SD初始化成本

SD终态成本已从原日志只读量化：54,035,456B ZERO中scratch为22,401,024B、静态权重零洞为31,634,432B，Camera的2,764,800B为DATA。125MHz模型下逐字清零约6.519秒，全72,378,368B物理读回CRC约8.548秒；每次32B AXI仅服务4B有效字。该估计不是实板延迟，也没有Host profiler资格。保留全部初始化/CRC语义，不新增清零DMA，不重启10800秒仿真。复现`experiments/vision_video/sd_cost.py`，证据`C10_UNIFIED_RC_20261031/SD_INITIALIZATION_COST.json`。

## 历史：USB依据核对及首次测试准备

USB V1.2手册/CORE及BASE定位图是676设计依据，客户版SCH仅`07_JTAG_IO/08_FX0/09_FX1`，不是完整外围BOM/CORE DDR原理图。153实际绑定与候选FDC一致；USB例程独立对照128端口。DDR两处参考时钟IO标准差异已追溯到冻结已验收V1，本轮不改；IP几何/1000MT/s一致，现场颗粒未观察。

手册RTL8211F-CG与PCB尾部RTL8211E-VB未能关联到实际实例；E/F的PHY ID和延时寄存器不同。未取得可信TXC/TXD长度/ps，RGMII保持PENDING并排除首测。新增安全门禁：RC2 L6/L7的17个LCD/Touch脚为3.3V，而USB摄像头说明要求附件2.5V；必须现场核对J20/J24及附件，不能照搬跳线。

原Boot INIT→真实921600串行BREAK/PING/HALT→839B下载→RUN→CPU两遍4KiB uncached DDR读回PASS：2217091周期，ACK/NAK7/1，AW/AR/B2048/2048/2048，CRC48715463，61字节UART、物理数据/guard/B排空通过。31.718秒定向运行，仅修fixture两窗口和BREAK尾部空闲期；原两轮失败保留，生产RTL/Boot/固件不变。小包在外部`vision_video_r1/first_board_packet_20261101`，未上传/上板。

HDMI修复55603LUT/48335FF/241.5DRM/156APM、Route96337/96337及27端点四组全覆盖保持；无新PDS/P&R/Full74。独立DRC/最终合法性尚未闭合，无新bitstream。SSH/COM7/FTDI只读核验成功，远端有`i10c_p81_system_refresh.py measure`及PDS综合，不能认定空闲。新首测还需身份/电压、维护许可、合法性与同源位流；最终face模型不混入首测阻塞。证据`C10_BOARD_USB_20261101`，历史段落不代表当前RUNNING。清理0文件，RC1/原RC2/V1/CPU175保留，不Push/Merge/Tag。

## 历史：首次上板准备与HDMI最小物理修复

SSH只读登录肖俊电脑成功，sshd/Tailscale正常、CP210x COM7及FTDI设备Present/OK。远端仍有PDS/NPU Python进程，锁文件存在不代表可用；未扫描JTAG、打开UART、确认供电或取得占用者许可。远端V1 bitstream SHA与验收归档匹配；本地冻结V1分支526项源码/产物、独立CPU175 bitstream及RC2实际153管脚/IO标准/VCCIO已核验，当前C10源码快照不能用于重建V1。

HDMI同相故障诊断保留：27输出双角完整覆盖，原Hold最差−2.102/−1.692ns。唯一隔离`rc2_hdmi_centered_r1`实际反相转发时钟，两工具各两帧1843200像素采样/OSD通过，同相负向被拒绝；自己的综合/实际Boot INIT/Map/Place/Route/Hold优化及显式Slow/Fast STA已结束。55603LUT/48335FF/241.5DRM/156APM/5501LUTRAM，相对原RC2为−69LUT/−865FF；Place最坏279.47→258.06%，超100窗口50→44、超200窗口8→9、线长823868→738328（−10.383%）。Route原日志96337/96337、0未布线/过用，265.938秒；Hold优化91.515秒。27端点×四组正常rise-rise/6.734ns检查全部无失败：Slow Setup/Hold+5.549/+3.117ns、Fast+5.146/+4.591ns。CPU/NPU慢角Setup+0.513/+1.004ns、快角Hold+0.027/+0.021ns；全部已报告Setup/Hold/Recovery/Removal/MPW/skew无失败，视频/原CDC覆盖通过。14条旧综合RAM别名启动诊断与首次拒绝完整保留，只收集已完成报告，未重STA。IO仍含未经PCB确认的±0.5ns预算，不冒充外部正式签核。

RC2专用SRAM小程序：718964真实CPU周期、24次指令读突发，两个4KiB模式写入/uncached读回，AW/AR/B2048/2048/2048，UART61字节及独立CRC48715463、物理DDR逐字节/guard/B排空全部通过。只测试SRAM入口（仿真INIT安装诊断程序），没有测试实际UART下载、原Boot→新应用、SD/NPU或板卡。旧库优先级、临时目录和终止匹配失败均保留；最终正常$finish触发旧onbreak退出3，依唯一完成标记/全部断言/原日志零错误严格只读收集，不重跑以改变退出码，后续wrapper已修正。新程序位于外部`first_smoke_r1/smoke.bin`，禁止直接运行旧自动编程/旧NPU寄存器bring-up脚本。

结论KEEP HDMI物理修复版本；尚无新bitstream/BOARD资格。153脚绑定及配置VCCIO核验通过；6个RGMII TX实际常0，首次Boot/UART/DDR可排除网口、保持网线断开，RGMII正式签核仍PENDING。Map122条约束零诊断并非整个Map日志零critical，DeviceMap2011/2018/2009原件保留；Router合法性检查有证据，独立DRC入口仍未核实，不伪造PASS。当前真正待办为工具最终检查处置、实际板卡修订/DDR兼容性和维护窗口许可；SD/HDMI完整实板及face模型属于后续分级，不阻塞冻结V1健康检查。RC1/原RC2及CPU175 GUI63304不动，新增清理0文件/0B。证据`C10_RC2_BOARD_READINESS_20261031/DELIVERY.json`及`C10_RC2_HDMI_CENTERED_20261031`。

## 2026-10-31：同次真实CPU/NPU/R0/HDMI及连续控制通过

联合r2耗时1970.156秒，三帧222算子/189卷积、CPU实读检测4/4/0、IRQ/EOI222，真实R0 DDR读回及每帧921600像素画框通过。连续INFERENCE_RUN固件另以2040.765秒完成同样三帧、三次rearm，第四次CPU start等待新W0租约；CPU/NPU周期258319029/103327612、AW=B398132，未重启CPU/Cache/DDR或静态权重。原图完整数值Golden保留，RGB565/零图仅独立预处理参考及计算响应/协议资格。静态权重仍SIM_ONLY，无同次SD、CAM0网络/物理摄像头或BOARD资格。首轮bench复位态idle误判的FAIL原件保留，生产RTL未改。见`CPU_HDMI_JOINT_r2.json`、`CPU_HDMI_CONTINUOUS.json`。

板级资料已自主搜索本地已验证工程/历史/IP及公开厂商、Linux、SD协会原件，建立`C10_VIDEO_RC2_20261031/BOARD_IO_CONTRACTS.json`。676与484/1156板资料严格区分。SD官方波形支持14ns/2.5ns输出界限，仍缺真实PCB参数。HDMI约束`-invert`与当前源/综合网表同相输出不符，RGMII TX缺外部输出合同。只读诊断已结束：实际同相clock存在，但两角Setup/Hold均0/27 HDMI端点，明确覆盖FAIL而非Timing PASS；旧半周期正裕量无外部签核资格，失败和无路径原报告均保留。见`HDMI_PHASE_AUDIT.json`，未重P&R、未改RC1/RC2原件。

同源交付核验`rc2.py delivery`通过：联合/连续固件8项关键RTL与RC2快照、全部原物理artifact SHA及清理保留项一致。三账本合计198文件/21,688,339逻辑字节，实际删除清单/计数/字节一致，本次审计新增删除0；不占板、不生成bitstream。下一项先解决隔离HDMI真实clock/clock-group加载与27端点双角覆盖，再按实测决定物理修复，不能用补报告替代签核。

## 2026-10-31：RC2视频集成物理验证

RC1冻结不变。RC2独立综合、Boot INIT实际解码、153管脚及唯一Seed5/decon1 Place通过：55672 LUT、49200 FF、241.5 DRM、156 APM、5501 LUTRAM，相对RC1增加946 LUT/1919 FF。Place最坏281.28→279.47%，超100/200窗口42/4→50/8，线长+10.4031%，不宣称拥塞收益。唯一Route288.782秒，97569/97569网络全通、0未布线/过用；Hold优化96.093秒。自己的显式Slow/Fast Setup/Hold/Recovery/Removal/MPW/skew零失败，CPU/NPU慢角Setup+0.510/+0.897ns、快角Hold+0.021/+0.031ns。10组新增CDC逐物理端点覆盖通过；首次STA对象名失败与14条旧RAM别名诊断保留。外部IO/独立DRC未签核，无bitstream或板级资格。见`C10_VIDEO_RC2_20261031/SUMMARY_CN.md`。

真实W0→DDR→生产R0→hdmi_readout→OSD已经ModelSim/Verilator完成两种输入、三个完整720p raster逐像素检查，AW/B14400/14400、AR28800；检测记录为已保存CPU结果的MMIO重放，仅分层资格。同次CPU联合r1的原图Full74及实读4检测通过，但新增bench在rearm复位态误要求运行态idle而FAIL。两工具真实读写引擎/最终B/反压/两次rearm已证明正确合同；仅修bench观测与分阶段断言后，r2及连续固件终态均PASS，见上方最新里程碑。不改生产RTL，首次失败保留。

## 2026-10-31：真实CPU视频推理与OSD功能门禁通过

W0→DDR→租约→NPU预处理/Graph74→D750/FreeRTOS实读post→OSD三帧联合PASS：222算子/189卷积，检测4/4/0，IRQ/EOI222，1661.360秒；CPU/NPU周期250,921,625/100,368,650。原RGB888诊断帧保留完整数值Golden；RGB565及零图仅预处理独立参考和计算响应/协议资格。每帧OSD核对921600像素，空结果清框；实际`hdmi_readout`两帧1843200像素及RGB/DE/HS/VS对齐另经ModelSim/Verilator通过。静态权重仍SIM_ONLY，未包含真实R0 DDR显示读回、同次SD或BOARD。视频像素不经CPU L1，不再依赖驱逐后备。RC1保持冻结，RC2下一步只做自己的完整综合和必要物理实现。证据`C10_VIDEO_DDR_20261031/CPU_JOINT.json`、`READOUT_*.json`。

## 2026-10-31：视频DDR直读原型

RC1完整冻结。隔离`vision_video_r1`已完成两工具实际W0→AXI DDR→帧租约→共享DMA→新32bit reader→原letterbox/量化/TILE4的两帧验证，每帧921600视频像素、409600预处理像素、7200AW/B及3600AR，输入数据来自W0真实事务而非DDR预填。组件覆盖4KiB、背压、坏keep/last、读错/超时/非法bank、中途复位、延迟最终B和abort ACK。新增整帧sticky BRESP错误可拒绝中间burst失败；新8框OSD的裁剪/原子帧边界更新/空结果清框两工具通过，但尚非CPU/NPU真实结果连接。新增reader+lease+OSD模块PDS实测1277LUT/1309FF/0DRM/0APM/0LUTRAM。RC2仅准备隔离源码差异，未整机综合/P&R；原RGB888 Full74数值资格不自动转给RGB565图像。证据`C10_VIDEO_DDR_20261031`。

## 2026-10-31：统一交付候选有界冲刺收尾

**KEEP统一RC，Route及内部已报告双角检查通过；外部IO/独立DRC未签核，无bitstream/BOARD。** 本候选包含正确TXD、IRQ/CDC和生产rearm，资源54726LUT/47281FF/241.5DRM/156APM/5501LUTRAM，95112网络全通。592项同源输入/产物SHA及阶段资格见`C10_UNIFIED_RC_20261031/DELIVERY.json`，下方细节保留各自时间与验证范围。

原同次SD→Full74进程已按10800秒上限退出124，未重启或延长。最后样本CPU1775000000、PC0x84308190、初始化68629540/72378368B、CRC12494336word，DMA8049/8049、AR/AW/B=12536584/12628945/12628944；0算子、无MODEL_READY及双帧完成标记。ELF独立反汇编核对三条写零循环指令，相邻样本新增1657832B/414458AW，约15.07994CPU周期/B、4B/AW，证实仍有数据进展；不是最终内存快照、完整CRC或Full74 PASS，也不能据此宣称算术错误。原ROM/CMD18/测试W2容量首因及全部断言保留，详见`SD_FULL_TERMINAL_DIAGNOSIS.json`。

本轮清理0文件/0B，保留被复现入口引用的共享obj、Linux路径别名和全部物理数据库；计数/清单/释放量一致，报告`EXPERIMENT_CLEANUP_REPORT_20261031_UNIFIED_RC.json`。原sim/timeout均已退出，CPU175 GUI63304仍在。下一项优先完成统一RC的真实外部IO及独立DRC/最终STA，再生成匹配bitstream；不追加Route或新架构。Camera生产帧租约/L1一致性集成/全帧成本/OSD、同次SD Full74、Boot到新应用及最终face模型继续独立阻塞。

### 本轮里程碑与失败定位（以下RUNNING均为当时记录，以上方终态为准）

Boot新增真实执行前缀检查：ModelSim采用RC原CPU/Cache/Boot/UART与正式参数、复位PC`0x2000`，无应用预装；134114周期、14次取指burst后，从物理UART TX独立解码出13字节`FREERTOS_BOOT`，退出码0。28项未使用DMA端口的零常量位宽警告保留；首次测试声明、Unicode临时目录和正常finish退出码误判均归档，未修改RTL/ROM来绕过。仅补齐该Boot镜像能启动到UART的资格，不是Boot→新应用装载、完整NPU或BOARD。见`BOOT_PREFIX.json`。

SD外部合同补充定向证据：ModelSim复用当前RC的125MHz/PIPE1控制器，CMD6 CHECK/SWITCH、HS_STATUS选组1/无错误，实测pad周期32ns；DAT tOD=3ns及16ns两个假设点各完成512B逐字节独立文件对照。仅测试专用上电preclock64000→8，DUT源码不改；不是完整delay sweep、PCB延迟、CPU/DDR或BOARD资格，详见`SD_SAMPLING_WINDOW.json`。缓存后备同时明确只适用于CPU从不写入的DMA视频缓冲，不可把脏行驱逐当invalidate；正式RC仍未链接该组件。

缓存后备在隔离真实FreeRTOS任务中通过：706156 CPU周期、5次mtime tick、2次原因码11且实际指令为ECALL的合法调度调用；保留旧帧反例，两次192B新帧拷贝/CPU读回/独立物理字节/guard及全部B响应通过。使用原Kernel/port/启动与链接脚本，临界区内驱逐后MIE仍关闭且tick不变，退出后调度恢复。原监视器将合法ECALL误判的首次FAIL、头文件快照及编译失败均保留，未改固件/RTL来绕过异常。见`CAMERA_RTOS_PROBE.json`；不是正式RC Camera集成，host只提供64像素不可变帧租约，仍无真实生产者所有权、全帧性能、NPU/HDMI或BOARD资格。

隔离缓存后备新增真实mtime中断保护短测：196639 CPU周期，保留192B旧帧负例，MIE原为0时驱逐过程中timer到期但不进入ISR，显式恢复后正常处理；MIE原为1及非法参数返回也保持原状态。两次新帧分别8个新DDR beat、CPU读回/独立字节/guard及AW/B排空通过，共两次真实timer ISR。反汇编确认512次驱逐读循环无栈读写。证据`CAMERA_IRQ_PROBE.json`；仍是app-entry组件，未接FreeRTOS/正式RC，不代替不可变帧租约、全帧吞吐或Camera/HDMI资格。SD原进程已完成47212544B权重初始化并进入CPU CRC，未重启。

真实CPU小测发现视频缓存合同缺陷：`0x80000000`虽绕过L2，仍被L1缓存，不能称uncached；`0x90000000`映射另一个DDR区，不能当别名。原定向断言FAIL保留，暖缓存后更新物理视频复现192字节全旧且零新DDR读取，fence无效。隔离后备使用保留32KiB私有缓冲驱逐当前64组/4路/64B行L1，两次更新分别8个新DDR beat、192字节CPU拷贝/读回/独立字节及guard和AW/B排空PASS；95040种替换初态穷举通过。仅为当前RC的有条件软件组件，不是通用cache维护；尚未链接RC，要求独占帧/排除并发cache访问/预留buffer，未获全帧性能、Camera、OSD或BOARD资格。证据`CAMERA_CPU_COPY.json`、`CAMERA_CACHE_PROBE.json`、`CAMERA_EVICTION_PROBE.json`、`CAMERA_CACHE_POLICY.json`。

Camera格式审查纠错：CAM0线上RGB565在parser内已展开为32-bit`00RRGGBB`，DDR不是RGB565；NPU需要packed RGB888。隔离像素适配器以对齐字访问实现重排，1280×720/2,764,800字节、65536种源颜色、7项非法调用、guard、ASAN/UBSAN及RV32对象编译通过；完整拷贝需读3,686,400B、写2,764,800B，共1,612,800次CPU字访问，不是DDR事务实测（源端有L1行读取，旧全uncached预算不成立），尚未测全帧CPU性能。没有链接进当前RC，不能冒充真实Camera/显示PASS；仍缺原子帧租约、结果frame_id/generation和OSD提交。详见`CAMERA_PIXELS.json`、`CAMERA_DELIVERY_GAPS.json`。

同次SD联合验证新增定位：`sd_full_cmd18_r3`已完成真实CMD18/CMD12，但125M至150M CPU周期均停在`disk_read`的DMA状态轮询，初始化131072B、SD15扇区、DMA2/1、AW/B54097/54097。首因是仿真继承W2_BUFDEPTH=256，换算仅32个256-bit beat/5位占用计数，无法达到WFIFOdma首个64beat发起阈值；正式RC默认2048，不是生产RTL故障。ModelSim和Verilator同激励分别复现缩深度阻塞并验证正式深度完成2560B/64+16beat/顺序/掩码/背压。r3有序停止、日志与源码SHA保留；`sd_full_fifo_r4`只恢复测试平台W2正式容量并增加只读状态及1M CPU周期无进展失败检测，12:26启动，预算10800秒，当前未PASS。证据`SD_FIFO_CAPACITY.json`、`SD_FULL_FIFO_STALL.json`及`SD_FULL.json`。不重跑物理流程。

统一候选取得自己的完整综合与Boot INIT逐lane/地址解码PASS：54726 LUT、47281 FF、241.5 DRM、156 APM、5501 LUTRAM，相对正确管脚旧版增加335 LUT/422 FF，其余不变。唯一Seed5/decon1 Place最坏281.28%、超100/200窗口42/4、线长746236；Route264.047秒，95112/95112网络完成且0未布线/0过用，Hold优化93.078秒。新Slow/Fast已报告Setup/Hold/Recovery/Removal、MPW、skew均无失败，实际14 FIFO/32 Gray/IRQ及新增rearm首级覆盖通过；CPU/NPU慢角Setup+0.229/+0.876ns、快角Hold+0.021/+0.020ns。14条旧RAM综合别名启动诊断及收集器首次拒绝保留，仅收集已完成报告，未重Route/STA；最终显式mapped入口有效，默认GUI不签核。外部IO/独立DRC仍PENDING，未生成bitstream。

隔离`unified_rc1`整合正确TXD、IRQ和真实endpoint rearm；ModelSim/Verilator同激励验证三代排空/握手、延迟BRESP、背压、非法请求、超时和Reset均通过。启用真实SD的新FreeRTOS应用143460B，正在同次全SD模型→Graph74验证，尚非PASS。首次ROM路径失败、随后卡模型缺CMD18的失败均保留；后者发生在100M CPU周期后，22条SD命令/10扇区，非DUT功能错误结论。只更换为已通过完整装载、SHA一致的CMD18/CMD12卡模型；31.25MHz下1536B/两代多块读取、取消及CRC短测通过后，r3使用相同RC RTL、固件和所有断言启动，随后因测试平台W2容量问题停止，见上方新增定位。首次IDF依赖失败也保留。原`pin_repair_r2`数据库不变。CPU仿真应用入口与正式Boot复位向量差异已在manifest明确记录。当前权威证据为`C10_UNIFIED_RC_20261031/RESULT.json`与`SD_FULL.json`，下方记录为各自历史版本。

## 历史：正确管脚的新Route及真实CPU连续帧

四位TXD恢复历史板级E20/B21/C21/D21，独立FDC综合/Boot INIT、Seed5 Place、Route及Hold优化全部完成。整机54391LUT/46859FF/241.5DRM/156APM/5501LUTRAM不变；153个端口均绑定。Place最坏272.75→345.65%、超100/200窗口41/8→44/8、线长726245→771437，属于必要板级纠错，不宣称拥塞改善。Route287.312秒、94359/94359网络成功、最终0未布线；新优化ADF SHA `2e4754d795dc15204ab0ce882aafc6c5f1685d2f41cb1ec4421abef6cdc0e660`。

同一新数据库Slow/Fast Setup/Hold/Recovery/Removal、MPW和skew均零报告失败；CPU/NPU慢角Setup +0.551/+1.104ns，快角Hold +0.020/+0.033ns，DDR PHY最紧Setup/Hold +0.179/+0.021ns。打开数据库时14条旧SCF综合别名诊断保留；显式source映射后边界成功，实际报告核对14个数据FIFO、32个Gray边界及IRQ。首次严格收集拒绝后仅复用原报告收集，未重STA。仍有47/112项缺input/output delay及RGMII TX外部合同阻塞，**不是完整IO/STA签核，不生成bitstream**。该物理版本含IRQ修复、不含rearm。见`PIN_REPAIR.json`、`PIN_REPAIR_TIMING.json`、`PIN_REPAIR_CONSTRAINT_COVERAGE.json`。

隔离native rearm同输入两帧已通过完整Golden，随后原图→零图真实FreeRTOS双帧也最终通过：978.390秒、148算子/126卷积、CPU实读检测4→0、IRQ/EOI148，163,627,766 CPU周期/65,451,107 NPU周期；AR/AW/B=444540/238298/238298。原图943600组RAW/Quant/Activation保持完整独立Golden；零图只获metamorphic资格，不宣称独立数值Golden。帧间毒化Tensor，静态权重CRC不变且不重载，CPU/Cache/DDR/共享DMA不复位。全部RTL/固件/工作负载SHA复核，详见`DYNAMIC_TWO_FRAME.json`、`NATIVE_REARM_CPU.json`。新rearm RTL没有自己的综合/Route/STA；原始RGB为SIM_ONLY，非真实Camera、同次全SD模型或BOARD。

本轮结束无研发重任务运行，CPU175 GUI63304保留；本地物理里程碑`85e9135`。白名单清理只读复核222文件/4,901,623逻辑字节/5,545,984分配字节及176项保留SHA一致，不追加删除当前可复用缓存。下一项唯一优先工作是补齐真实PHY/板级/供应商IO合同并完成正确管脚候选的最终STA/DRC；不能用本轮报告零违例代替完整签核。

新IRQ版本完成整机综合、Boot INIT实际RAM解码及自己的Route：54391LUT、46859FF、241.5DRM、156APM、5501LUTRAM，相对原native减少325LUT/1118FF。唯一Seed5/decon1 Place最坏256.56→272.75%、超100/200窗口35/6→41/8，线长755841→726245；不宣称物理优化收益。新Route270.797秒、0未布线/0过用；一次真实Hold Optimize95.266秒后，显式加载精确CDC约束的Slow/Fast Setup/Hold/Recovery/Removal、脉宽与最大偏斜检查均零失败。CPU/NPU慢角Setup +0.275/+1.048ns，快角Hold +0.009/+0.015ns；DDR PHY快角Hold最差-0.829→+0.010ns，DDR慢角最紧Setup +0.042ns。没有改PHY相位、multicycle或频率。优化后ADF SHA `f69be0316a19600087fc47d46a2c5e218e734a8721e0d6aba1f10b47df4fd4e0`。

SCF精确综合对象96条约束通过Map零诊断，但外部Place仍带旧时序；最终STA会话明确source已验证CDC/IRQ约束，不假定持久化成功。现仍有47/112项缺input/output delay，RGMII TX及外部IO合同未闭合，故不是完整STA签核，不生成bitstream/不上板。精炼对照见`STA_CLOSURE_MATRIX.json`。真实FreeRTOS/FatFs→SD→1536B DATA/ZERO→native op0/op1及BRESP/CRC两负向全部通过；1024B实际SD数据+512B显式ZERO，CPU uncached读回CRC，其他模型/Bias/Camera仍SIM_ONLY。首轮跳过卡模型3ns事件的失败完整保留，只修host调度，无RTL/固件/Golden改动。见`SD_NATIVE_SUITE.json`。

真实D750/FreeRTOS native r3取得最终Full74软件PASS：74/63/4、943600组16通道RAW/Quant/Activation、4,371,456,000 MAC，CPU实际读取并核对4条检测；81,887,712 CPU周期、32,755,085 NPU周期，IRQ/EOI各74、mtime651，AW/B=119170/119170并排空。RRESP/BRESP由真实CPU拒绝且0算子完成，未豁免异常。资格为SIM_ONLY原始Camera/静态模型＋真实CPU/Cache/MMIO/native共享DMA/RTL_DDR_MODEL，不含SD同次装载或BOARD。

r1的op1_visible持续电平、r2的post_done保持电平分别造成真实IRQ风暴，原始失败日志与源码SHA保留。修复为注册IRQ源、二级同步、完成上升事件/错误一次置pending、W1C及ISR先冲刷源ACK再CLEAR/EOI；ModelSim/Verilator验证74事件、持续post电平、ACK竞争、错误与reset。没有修改Golden。证据`evidence/C10_VISION_CLOSURE_20261030/CPU_QUALIFICATION.json`。

原d3a2b9f Route ADF保持SHA不变。RGMII精确首级Gray约束与FIFO RAM来源8ns稳定边界在原数据库隔离重STA；保留同域rd_bin路径、第二级同步及真实RGMII pad采样。DDR PHY保留实例PHASE_SHIFT=2及真实Hold检查，已找到历史V1使用的route_optimize真实Hold修复选项，尚未给新RTL任何物理签核。所有新实现必须隔离并重新综合/INIT审计/实现。

## 已冻结结论：首个专用整机Route通过，KEEP架构，STA仍阻塞

唯一隔离Route实际完成：PDS报告routed successfully，最终0未布线、0重叠节点，Router约301秒、含shell307.672秒，峰值4745MB；预算45分钟未用满，不追加Route。真实route ADF SHA为`c28d61098f138eaf90db98c79b58548d15386b3cb0f948413f8d06aedb58f36c`。结果器错用`_rte.adf`后缀造成保守FAIL，原记录/执行脚本保留；按实际`_route.adf`、Route=OK、成功marker及最终0核正，不重跑工具。

同一份布线后数据库的slow/fast Setup/Hold/Recovery/Removal已提取。CPU125/NPU50同域最差Setup+0.446/+1.186ns，最小Hold+0.014/+0.013ns，Recovery/Removal均正；**全局STA不通过**：慢角Setup WNS/TNS=-0.978/-5.910ns，最差快角Hold=-0.896ns。违例落在RGMII Gray指针同步第一级、NPU IRQ/异步FIFO数据跨域和DDR PHY输出；不能笼统false path。工具还列出47个无input delay、112个无output delay项，需按PHY内部约束、异步/静态IO与真实外部时序逐项分类。没有改约束或生成bitstream。下一项只推荐本候选CDC/DDR/IO签核；新CPU固件执行、同次SD→新Full74、连续帧/真实画框及最终face模型仍是独立缺口。主证据`ROUTE_AUDIT.json`及`ROUTED_TIMING.json`。

同Seed5/decon1 Place完成，最坏拥塞297.40→256.56%（-13.73%）、超100/200窗口82/21→35/6，估计线长2499214→755841（-69.76%）；APM/DRM实际占位290/396→80/244。旧Window11/27坐标已无新Tile APM，但新Tile/source_map与接口区仍有6个>200%窗口。CPU/NPU慢角同域Setup粗估+0.756/+1.052ns，NPU比基线低0.347ns；跨域Hold、RGMII Setup与IO漏约束仍不能签核。依据本轮Pareto授权，20%最坏拥塞不是绝对否决条件：KEEP架构，执行唯一45分钟隔离诊断Route，每10分钟采样，连续两段未布线与overuse均改善不足1%且未布线>1000则止损。无Seed Sweep或重Place，不能将本判断当Route/STA PASS。

唯一整机综合442.625秒完成：LUT54716(-47602)、FF47977(-52742)、DRM241.5(-151)、APM156(-413)、LUTRAM5501(-4020)。141份非NPU源/约束与冻结基线相同，Boot INIT实际解码及lane/地址审计通过，RAM实例枚举等于报告241.5。新隔离FreeRTOS构建通过但未执行；正式源未替换。Route已通过但STA/bitstream/BOARD尚未验收。native功能提交30802cf，整机综合250a74d，同Seed物理门禁bb3022d。

安全清理已审计：仅已结束native r1/r2直接子86个.o/.d，3,416,440逻辑字节、3,653,632分配字节，ext4实测可用空间增加同额；68份保留文件/SHA再核对通过，未清理r3、可执行文件、PDS、Golden或冻结资产。不将ext4回收冒充Windows VHDX缩小。当前任务无运行进程，CPU175 GUI63304保持。

## 前一阶段：原始Camera/native DMA新Full74通过

隔离native endpoint复用原MMIO CDC、Camera reader/ingress、mirror、writer和post，已取得74/63/4完整通过；TILE4与中间Tensor无预载，原始RGB经真实预处理生成，7,782,400B逐地址核对。RAW/Quant/Activation全量、4条真实检测、4,371,456,000实际MAC、AW/B=119106/119106；RRESP/BRESP均fail closed。32,566,571 NPU周期，仅SIM_ONLY输入/静态模型及RTL_DDR_MODEL，不含真实CPU执行或SD加载。两工具MMIO异常/reset一致；endpoint模块实测29205LUT/17024FF/77.5DRM/152APM/4183LUTRAM。随后整机综合/Place见当前结论。原392.5DRM/297.40%物理参照不变。

首轮native原始失败是K27尾部432B经32B native读的16B物理补齐区未初始化，显式ZERO后全图通过；不修改Golden或读范围断言。ModelSim原reader/post的前置引用声明仅在隔离副本前移，表达式/时钟/状态不变；退出证据文件缺失首因亦保留，修复testbench正常退出标记后两工具通过。见`evidence/C10_VISION_NATIVE_20261030`。

## 前一阶段：专用M16新Graph74通过

新图kernel完成74/63/4，全部RAW/Quant/Activation和DDR输出相等，生产post读取DUT六个Head；无中间答案预载。31900342周期、118631472B图读写，post另1209600B，仅SIM_ONLY逻辑传输。22例非卷积两工具精确一致，ModelSim厂商APM验证Concat/op37/非激活Head及错误。图kernel真实PDS为12098LUT/3577FF/59.5DRM/135APM/0LUTRAM，Setup/Hold综合估计+1.071/+0.619ns。未接CPU/共享DMA/CDC/原始Camera，无新整机或物理资格，不投影SoC收益。ADR-04及证据`evidence/C10_VISION_GRAPH_20261030/RESULT.json`；下一项原接口适配，正式RTL不变。

## 前一阶段：四候选模块闭环，选择M16组合版进入图级适配

4项独立源码/两工具20例/一次真实PDS均完成。输出单读端口54DRM/163APM；递推AGU61.5DRM/144APM；组合M16为10970LUT/3333FF/54DRM/144APM，周期及DDR事务与冻结r1一致；M8为6674LUT/2405FF/54DRM/80APM，但高K片段慢44–75%，只保留面积备选。统一输出端口实际删除8个RAM实例/7.5DRM；M8输入Bank减半但深度加倍，物理RAM不减。综合Setup估计M16+1.594ns、M8+4.739ns，非STA。证据`evidence/C10_ROWTILE_PARETO_20261030/COMPARISON.json`。

依据新授权取消旧150APM硬筛选，采用ADR-03。下一阶段只推进组合M16的真实Concat、非卷积和post适配；正式RTL不变，无新Full74、整机PPA/Place/Route资格，不从模块差值投影整机。完整SD装载及旧Full74不重跑。

## 上轮结论：行复用通过模块验证，r1不进入整机

- 真实op0/2/7/9/68层形状、K27/32/288/2304及两项合成边界，共11例，两工具周期/DDR字节/事务/CRC完全一致；52480项独立RAW/Quant/Activation，12行环形复用、RRESP/BRESP/非法地址与中途reset恢复通过。仅模块逻辑传输/DDR行为模型，未接CPU/共享AXI/CDC，不能继承Full74或实板资格。
- PDS83.454秒：LUT11366、FF3354、DRM61.5、APM163、LUTRAM0；行Bank32DRM、权重14.5、输出两读副本15，均来自63个映射RAM实例。Setup综合估计+0.684ns，关键为stride2经地址APM到行RAM；128个MAC之外35个APM属于顶层算术。超过预设150APM，REJECT当前r1整机集成，保留行复用思路。未追加Full74/整机/Place/Route；原392.5DRM物理参照不变。
- 同口径修正预测：640单Tile约130.08MB/50200输入突发，320约36.80MB/21794输入突发；均不是当前C10实测流量或板级帧率。下一项仅做静态地址步进，避免已证实的运行时乘法和紧张RAM地址路径；最终模型/新布局及完整图适配尚待闭合。源码、SHA、复现入口、清理记录见`evidence/C10_VISION_ROWTILE_20261030/SUMMARY_CN.md`。缓存未删除；仅将1份2912005B仓库重复报告替为节选，完整外部原件SHA相同并保留，未宣称实际分配空间释放量。

## 上一阶段：K Replay交付候选REJECT，固定模型有界审查

r2 Full74 数值检查至74项后，最终因 region1 overlap=0 失败。只读复用编译库定位到393周期生产间隔；r3合法消费者背压已得到 overlap=31、pause884，原断言未豁免，但最后一次 Full74 以124超时退出，实际记录1173.890秒、仅op0..70，缺少终态及全部覆盖。明确 REJECT 交付资格，不认定为算术或物理反例，不再追加Full74/整机综合/Place/Route。模块实测LUT-7082/FF-32546/APM-257/LUTRAM+224/DRM0，整机PPA及完整周期差未知。证据 `evidence/C10_K_REPLAY_SCREEN_20261030/r2/DECISION.json`。正式RTL、fanout128物理基线和全部失败产物保留。

固定模型Vision SoC有界审查完成，未改正式RTL或新增EDA。赛题原文确认RV32I、至少三级流水线、冲突处理、UART/GPIO及CoreMark v1.0不少于10秒；不强制FreeRTOS。逐层对照独立oracle得到4,371,456,000 MAC，74项描述符关键字段一致；单16×16局部Tile预算约205MB/帧、149万短请求、1–1.54 FPS，整机228–260 DRM与APM≤220均未综合。当前80类bus.jpg权重缺最终人脸身份/精度资格，短请求和端口映射也未证明，因此KEEP方向、REJECT立即切换，不建原型。下一项只建议最终checkpoint/量化/类别独立复现。架构图、保留/舍弃、三个风险及门禁见`evidence/C10_VISION_SOC_LITE_REVIEW_20261030/SUMMARY_CN.md`；预算已用`py -3 tools/model_c10_vision_soc_lite.py --verify`只读重算及输入SHA核对。

### 上一阶段历史状态（以本节及机器进度为准）

- Whole-K Replay r2模块PDS47.422秒：LUT14151→7069、FF36572→4026、APM515→258、DRM0不变、LUTRAM0→224；VM逐层核对通过。厂商APM ModelSim和独立C++ Verilator均416包数值/复位/背压PASS；真实RGB/generic前端两工具各321→642向量逐bit一致、双Context及Bank复用PASS。ModelSim定向周期9127→18655，代价不隐藏；最终Full74已超时并REJECT交付资格，无整机/Place结果。原声明编译、双权重写激励、CRLF及host coroutine失败均保留，正式RTL不改，见`evidence/C10_K_REPLAY_SCREEN_20261030/SUMMARY_CN.md`。

- 08:39 full_model_cpu_r3正常结束，9036.968秒、3,145,554,319 CPU周期。真实SD DATA18,342,912B、实际ZERO54,035,456B，8049/8049次SD DMA完成；CPU读回18,094,592word，三分区CRC、全72,378,368B与guard通过，AW/B/AR=13,544,690/13,544,690/18,094,592。输入/固件/仿真二进制执行前后SHA及r1/r2首个失败归档，见`evidence/C10_FULL_MODEL_CPU_SD_20261030/SUMMARY_CN.md`。资格仅裸机CPU125/RTL_DDR_MODEL；FreeRTOS装载后Full74尚未执行，不能拼接旧SIM_ONLY PASS。
- 白名单核对后仅删除已结束r2直接子97个.o/.d，共1,539,296逻辑字节；ext4可用空间净增1,814,528B，不宣称Windows VHDX缩小。保留r3、全部可执行文件/库/生成源、Golden与PDS。删除清单、计数、字节及保留SHA见`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_FULL_MODEL.json`。

### 本轮执行记录

- full_model_cpu_r3已在10800秒/35亿周期预算内完整通过，没有重启或中断。权重、Camera种子、部署空洞均由真实DATA/ZERO写入并CPU CRC。后续仅运行一项重型任务；CPU175 GUI63304保留。
- r1诊断PC层级编译失败、r2有符号预算常量启动前失败均保留；r3仅修测试平台。运行输入锁定，当前不重启、不重复编译或执行第二项重任务。装载结束后先筛选唯一whole-K replay模块；若通过，再将只读DDR驻留观察并入新Full74，避免额外重复整图。若模块淘汰，则复用原动态编译库单独观察。22.4MB分区是部署空洞，并非graph74实际输出Tensor区；API兼容名SCRATCH不代表已证明每帧必须清零。
- 07:53权重分区47,212,544B已全部实际写入并由CPU读回CRC通过，未触碰Camera/scratch；现在继续Camera及scratch，整模型仍未PASS。唯一新whole-K replay计算模块的厂商APM ModelSim12.812秒通过416包逐bit对照及背压/复位/溢出；定向周期9127→18655，实际每feed峰值1024→512。只有模块RTL资格，Verilator/PDS/前端生命周期/新Full74均待验证，不能推导物理收益。生产RTL未替换。
- 08:27全部18,342,912B SD DATA与54,035,456B ZERO已真实写完，权重及Camera的CPU CRC均通过；最后部署空洞的CPU CRC仍运行，不提前记整模型PASS。f6e968c新增真实SoC IRQ控制器与隔离rearm联测，三代claim/EOI/持续电平重新触发及未排空拒绝reset通过；NPU IRQ为激励，FreeRTOS ISR和两帧Full74仍未验证。

## 2026-10-30：CPU/SD窗口跨工具逐周期一致并提速6.09倍

- 未修改生产RTL或固件。相同133632B正式地址DATA/ZERO窗口在Verilator33.203秒通过，ModelSim202.218秒；10434192 CPU周期、SD/AXI计数、CRC、全部字节和guard逐项相同。BRESP17.657秒、ZERO破坏32.859秒由真实CPU拒绝。O3正常31.031秒，收益有限，不再扫描编译参数。原始日志及O3首次日志命名说明见`evidence/C10_CPU_SIM_ACCELERATION_20261030/RESULT.json`。
- 此结果仅加速既有裸机RTL_DDR_MODEL资格，完整模型CPU/SD、FreeRTOS/NPU及BOARD仍PENDING。下一项使用无low20-bit混叠的全地址DDR模型，复用生产模型分区入口执行全量真实装载和CPU CRC；全部54,035,456B ZERO仍实际写入。两个ext4编译目录保留，无新EDA或Route。

## 2026-10-30：生产固件接入静态权重/Camera/scratch分区

- npu_service实际调用复用c10_payload的三个固定模型窗口：47,212,544B权重只在首次成功时装载，2,764,800B SD初始图与22,401,024B真实ZERO scratch分别CRC后才开放推理。正式execution_started/one-shot防护保留，未新增rearm或实时Camera API；生成表/分区CRC由冻结MODEL.BIN复现，未重建大文件。
- 同生产入口的实际FatFs宿主25.500秒逐字节覆盖72,378,368B，权重装载不碰帧区、再次Camera更新不碰权重/scratch，非法分区/权重CRC/Camera CRC拒绝；通用32项0.579秒PASS。新FreeRTOS构建12.765秒，App142484B、余116608B，ELF/bundle/SHA和链接边界通过；仅HOST/BUILD，新镜像完整CPU/SD/Full74仍PENDING。证据`evidence/C10_MODEL_LIFECYCLE_20261030/SUMMARY_CN.md`。
- 真实RTL正式地址DATA/ZERO窗口已提交392885f；当轮7个814480B对象清理及保留SHA核对PASS。当前分区阶段仅另7个benchmark对象列入白名单，完整卡镜像、编译库、RTL/软件/Golden/物理数据库保留。无新EDA/Route，物理参照及全部被拒结论不变。

## 2026-10-30：正式权重地址DATA/ZERO窗口通过

- CPU125/FatFs/真实SD引脚/共享DMA/DDR在正式权重地址展开133632B（3072B SD DATA＋130560B实际ZERO），202.218秒/10434192周期，CPU读回33408word CRC34a13157，AW/B/AR32646/32646/33408。BRESP106.984秒及清零后数据破坏201.375秒均被真实固件拒绝，不改RTL/Golden。完整18.34MB MODEL.SEG经有界seek读取，非重定位样本；只获得局部RTL_DDR_MODEL资格，不是整模型/FreeRTOS/NPU/BOARD。
- 32项loader及全72,378,368B实际FatFs宿主生命周期逐地址通过：权重独立装载保持Camera/scratch，再更新帧数据；新非预加载INFERENCE_RUN FreeRTOS构建PASS，App141716B、应用余117376B，该新镜像Full74仍PENDING。原日志、SHA、完成文件、metrics与链接界限已交叉核对，见`evidence/C10_SEGMENT_WINDOW_20261030/SUMMARY_CN.md`。
- 下一步接入已验证窗口API的应用生命周期，不省略ZERO、不把fence当Cache清理。原图/零图动态SIM_ONLY及实际两代op0/op1资格保持；正式endpoint仍one-shot。物理参照仍392.5DRM/569APM、Place297.40%，无新EDA或Route资格，全部被拒候选不重试。仅本轮7个benchmark对象进入白名单，保留共享仿真库及所有输入/成功失败证据。

## 2026-10-30：真实CPU访问完整模型文件的跨簇窗口通过

- CPU125执行正式FatFs/SDIO，经SD命令/数据引脚、共享DMA和DDR，对完整18,342,912B MODEL.SEG的实际权重区和尾部各读取4KiB；正常153.063秒、三次DMA、AW/B/AR=16/16/2048，CPU逐word读回CRC和全部8192B/guard/EOF通过。BRESP110.297秒、数据破坏113.328秒均被固件拒绝。同一9808B固件和已编译CPU/DDR库复用，非全模型/FreeRTOS/NPU/BOARD资格。
- 首次尾部错误经ModelSim及Verilator观察定位为卡模型CMD12未取消在途旧块；只修测试卡模型generation取消，生产RTL/固件/CRC/Golden不改。r1～r4失败、r5三项结果与完整FAT镜像SHA全部保留，见`evidence/C10_NATIVE_MODEL_CARD_20261030/SUMMARY_CN.md`。完整72,378,368B装载仍须真实写入54,035,456B ZERO并全量CPU CRC，不能拼接旧SIM_ONLY Full74宣布通过；本轮无新物理候选或EDA。
- 里程碑本地提交8e19700。白名单只清理r1～r5顶层10个start/main.o，共51,600逻辑字节；A盘窗口净增53,248B。删除清单、计数、字节、文件不存在及57项保留SHA独立复核通过，报告`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_NATIVE_CARD.json`。所有ModelSim共享库、r3失败Verilator对象/可执行文件、FAT镜像、固件、源码和成功/失败记录保留，不清理可复用库以制造释放量。

## 2026-10-30：装载CRC真实CPU加速通过

- 生产c10_payload仅将CRC改为对齐32bit实际uncached读回及1KiB查表：同CPU125/DDR下4KiB真实权重274426→65705周期、AXI AR4096→1024；实际CPU数据破坏仍拒绝。24项loader、独立oracle/边界、完整72,378,368B真实FatFs宿主逐字节及两负向通过，新FreeRTOS ELF/bundle构建和链接余量通过。没有新增整模型CPU/SD或Full74/BOARD资格；详见`evidence/C10_PAYLOAD_CRC_20261030/SUMMARY_CN.md`。
- 不追加已否证物理候选或EDA。下一项复用CPU/DDR编译库补文件后端完整SD卡容量，验证CPU通过真实SD引脚/FatFs读取完整MODEL.SEG的跨簇权重和尾部，不将小片段或宿主结果升级为全模型PASS。正式endpoint仍one-shot，完整两帧及Camera所有权PENDING。

## 2026-10-30：两行Folding唯一Place否证，停止物理投入

- Seed5/decon1、相同约束，646.922秒Place PASS；最坏297.40→491.58%（恶化65.2925%）、超100/200窗口82/21→87/18、线长2499214→2771840（+10.9085%）。REJECT，不Route、不重Place；正式RTL未替换，fanout128仍为较优物理参照。完整功能/综合提交842ceb4、680de28及旧失败全部保留。
- 综合APM569→313，但物理APM网格290→160、DRM网格396→395，CLMA24483→25756、CLMS7785→8372；净增LUT/FF和反馈MUX没有换来系统性布线余量。旧Window11相同坐标已定位Compute FF111→418，新最坏区域27→217。数值为已定位叶FF子集，不把替换单元全部FF算作净新增；重叠窗口不求和。
- Place粗估CPU/NPU同域Setup+0.591/+1.399→+0.445/+0.984ns，CPU→DDR fast Hold-1.687→-1.827ns，CPU→NPU reset Removal新增-0.502ns。NPU最差同域为post shift_q→retirement payload DB，互连粗估16.029/18.822ns；不是最终Router延迟或唯一拥塞根因证明。不改CDC/时序例外。
- 只读物理导出240秒超时，原失败保留；五份PCF命令已完成，16份时序XML完整解析并SHA核对，仅离线恢复，未重新调用PDS。SYN/placed ADF匹配，原项目导出前SHA未落盘的限制明确记录，不冒称干净工具退出或STA PASS。位置、路径、原始CGS/PLR/ADF/日志及复现入口见`evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md`。
- 真实动态双输入、FatFs/SD首层与两代op0/op1成果复用；完整模型SD/FreeRTOS、正式多帧API、Camera/scratch/ISR所有权仍PENDING。当前没有Route/STA/bitstream/BOARD候选，不追加无收益EDA。清理仍仅本轮已审计262个obj/180635411逻辑字节，全部PDS与失败证据保留。

## 2026-10-30：Folding整机综合及正确INIT通过（此前执行点）

- 整机PDS892.266秒：LUT113698（+11380）、FF124171（+23452）、DRM392.5/LUTRAM9521不变、APM313（-256）。实际RAM层级变化0组，未出现A-bank式补偿映射。综合网表13,354个Boot有效字、I/D数据lane与14bit地址顺序通过，包括0x2000和0xf0a4；CPU Cache和全部正式外设输入SHA保持。
- 综合估计CPU125/NPU50同域Setup为+0.592/+8.994ns，DDR/IO Hold等仍有估计违例，非真实STA。当前唯一Seed5/decon1 Place已开始，尚无新拥塞或Route资格。证据`evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SOC_SYNTHESIS.json`、BOOT_INIT_AUDIT.json、SOC_RAM_MAPPING.json、SOC_TIMING.json。
- 新旧Full74 ARCH17窗口写40,198,400B、读25,025,088B相同，AR43533相同；AW/B18440→18430，未用固定事务数伪造结果。仅此NPU状态窗口，不是全系统并发带宽证明。
- 白名单仅删除已结束r5的262个obj、180,635,411逻辑字节，计数/删除清单/字节/不存在/保留SHA一致；r4失败库/observer、r5可执行文件与生成源、全部PDS保留。清理提交ed4ade3，报告`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_FOLDED_FULL74.json`。功能里程碑842ceb4。

## 2026-10-30：两行Folding新Full74最终PASS（此前执行点）

- 592.343秒完成74/74、63卷积、4检测、各15,097,600个RAW/quant/activation及17,555,200字节DDR输出验证，全部原端口/生命周期/覆盖断言通过；region1 overlap=31。硬件9,393,234周期，相对基线5,336,941增加76.0041%；AW/B/AR=18430/18430/43533，不要求事务数量伪造为旧值。CPU/UI170、NPU100仅为此功能仿真时钟，不是目标CPU125/NPU50 STA。
- 前缀和完整回归复用同一可执行文件；新增有限SIM_ONLY消费者延迟仅补可达覆盖，不进入物理网表。正式RTL、Golden、固件、旧失败及fanout128不动。现在只获得一次同源整机综合资格，尚无新的整机资源、Place或Route；详见`evidence/C10_FOLDED_LOCAL_RETIREMENT_20261030/SUMMARY_CN.md`。

## 2026-10-30：实际Folding前缀覆盖通过（此前执行点）

- 仅阻塞output1包流的前缀88.734秒FAIL：51200包及op0～op2数值正确，但region1 overlap=0。复用同一失败编译库的只读观察53.125秒定位：两个retirement Bank已满，Tile41读完后231个NPU周期才开始Tile42写；失败及源码均保留。
- 根据实测间隔，仅在隔离SIM_ONLY消费者处双向门控valid/ready，将Tile41像素保持到Tile42真实写入；信用42<41+2不阻塞生产者。296周期有限延迟后，86.110秒前缀PASS，51200包与实际重叠覆盖通过；全部原断言保留。复用该可执行文件的一次1200秒Full74正在执行，未宣称完整PASS或整机资格。CPU/UI170、NPU100仅为该功能仿真时钟，目标仍CPU125/NPU50。
- 证据`evidence/C10_FOLDED_LOCAL_RETIREMENT_20261030`，入口`py -3 tools/run_c10_folded_local_consumer.py <stage> --retirement-trigger`。正式RTL、Golden、固件及fanout128物理参照不改；完整回归通过后才允许唯一同源整机综合/同Seed Place。

## 2026-10-30：真实CPU/FatFs/SD装载接实际C10 op0通过

- 新联合模型完成CPU/UI125、NPU50裸机指令→生产FatFs/c10_payload→原生SD引脚→共享DMA/DDR→1536字节uncached CRC→真实op0全量Golden→CPU输出CRC，179.125秒/6614386周期。文件跨非连续簇4→6，18条命令/6扇区，实际1024字节DATA+512字节ZERO；AW/B/AR=4211/4211/4719，全部1,638,400个RAW/quant/activation及DDR输出通过。Bias/其余模型/Camera仍SIM_ONLY，非整模型SD/FreeRTOS Full74/BOARD。
- 同一固件/模型BRESP143.719秒与已清零DDR破坏146.078秒均被拒绝，NPU启动0。首次elaborate诊断变量错误和首次执行监控误判私有取指04300000均保留；仅修正测试监控分类，未改正式RTL、地址、Golden或异常响应。源码、ELF/ROM/SHA、失败可执行文件及命令见`evidence/C10_FATFS_ACTUAL_OP0_20261030/SUMMARY_CN.md`。
- 三用例结束归档后仅清理r2的246个obj，176,434,930逻辑字节，逐文件删除/计数/字节/保留SHA一致。与此前rearm清理合计本次492文件、352,688,802逻辑字节；两个清理窗口A盘可用空间净增352,813,056字节（卷净变化含文件系统等影响，不等同文件长度），不重复计入更早清理。报告`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_FATFS_OP0.json`。无在途重任务，CPU175 GUI PID63304保留，无新EDA/Route。
- 当前交付判断REQUIRES_ARCHITECTURE_CHANGE：物理参照仍392.5DRM/569APM，Place297.40%，旧Route中止。两行Folding仍PAUSED，不能将74个数值markers替代最终覆盖PASS；不再延长已定位的全写hold激励。下一门禁为完整模型SD/FreeRTOS及完整两帧所有权，物理候选须先解决可达覆盖证明，再谈同源整机/Place/Route；旧成功与失败均复用。

## 2026-10-30：实际CPU两代op0/op1重入通过，背压前缀根因已定位

- CPU125/NPU50实际endpoint两代op0/op1通过，79.156秒；每代2,457,600个RAW/quant/activation与DDR全量Golden，CPU读取16word输出CRC，最终AW/B/AR=8562/8562/6898。CPU/Cache/DDR不复位，endpoint双域在MMIO/DMA排空后复位；47,212,544字节静态权重CRC保持bf804191且无AW覆盖。仅裸机、同原图、两算子、SIM_ONLY及验证专用GPIO supervisor，非FreeRTOS两帧74或正式rearm API。首次参考遗漏6,553,600字节预处理前缀的失败与修正均保留，见`evidence/C10_ACTUAL_PREFIX_REARM_20261030/SUMMARY_CN.md`。
- 复用Folding失败archive的只读观察4.313秒链接、56.031秒运行，五次采样确认全DDR写hold→op0/预处理mirror满→ingress pending消费者不齐→window1缺输入行→op1 tile20静默。停止该激励，不延长/扫参数，不把仿真背压链当物理唯一根因；Folding保持PAUSED，无新EDA资格。
- 仅清理成功rearm r2的246个可重建obj文件，176,253,872逻辑字节；保留生成源、sim、r1失败archive/observer、全部输入日志和PDS，清单/计数/字节/保留SHA一致。报告`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_ACTUAL_REARM.json`。下一项为FatFs实际SD装载接真实C10算子，不重复旧PASS。

## 2026-10-30：唯一因果前缀55.765秒止损，无新EDA资格

- 同源可见性控制解决了隔离canonical依赖问题，但不替代旧Full74覆盖失败。唯一新前缀编译78.157秒，op1 tile8起一次合法DDR写背压，50000UI周期后按预设fatal停止：fill/read tile20/20，源valid/ready0/1，retirement输出0/1，mirror仅01槽就绪、fill/read stripe1/0，NW/NR请求均0。未形成预期真实双槽饱和，不能延长或盲扫参数。
- 本次是前缀覆盖FAIL，不是算术FAIL或物理REJECT；未启动Full74、整机综合、Place、Route，无在途重任务。Folding仍PAUSED；先定位条带边界生产/Fence依赖及合理覆盖合同，禁止放宽原断言制造PASS。原图/零图动态SIM_ONLY、CPU/FatFs/SD片段与68文件281607107字节清理证据保持。入口`evidence/C10_FOLDED_CONSUMER_PRESSURE_20261030/SUMMARY_CN.md`。

## 2026-10-30：canonical最小复现及可见性控制（此前状态）

- 32包最小复现将默认Verilator失配缩至110ns首写包，ModelSim通过；同源仅加`--public-flat-rw`后通过。正式retirement/mirror/pool完整链在该控制下2.219秒通过204800输出/包，所有原数据与端口断言不变，功能/端口/重叠/stall/check/release计数匹配；两个绝对first_block观察时间戳差1拍单独保留，未声称周期等价。默认及-O0失败证据保留，见VISIBILITY_CONTROL.json。
- 已满足新的定向消费端证明，当前仅编译一次`full74_consumer_pressure_r3`因果前缀测试，不修改DUT/Golden/原断言：op1 tile8起一次有限DDR写背压，观察真实mirror/retirement饱和及实际生产者阻塞后释放；50000 UI周期不能达到则fatal，前缀200秒预算。仅前缀PASS后才有一次Full74运行资格；当前未获Full74/整机/Place资格，不扫描参数。

## 2026-10-30：retirement节奏证明通过，正式mirror链跨工具差异（此前状态）

- 新独立retirement定向测试在ModelSim/Verilator逐场景计数完全一致：204800输出、四场景，较慢生产且自由消费时overlap=0，有限消费背压时overlap=31。原物理Bank数据/冲突/端口监控不改；另覆盖无效mask与reset。仅修正TB同negedge取计数的1拍竞态，所有早期失败源码和日志保留。
- 接入正式H160/W160/G2 mirror及正式存储池后，ModelSim四场景204800输出/204800包通过，有限背压overlap=32；Verilator首像素失败，移位记分采样和唯一-O0对照均未解决。复用失败对象的只读harness证明输入非零而写RAM前canonical wd已为0；没有修改RTL、Golden或断言，不宣称编译器/RTL最终根因。详见`evidence/C10_RETIREMENT_MIRROR_20261030/SUMMARY_CN.md`。
- Folding继续PAUSED，无Full74/整机综合/Place资格；未启动新Full74/PDS/Route，不以局部覆盖替代旧Full74 FAIL。下一项为最小动态输入/静态canonical写束跨工具复现，不扫描DDR参数。原图/零图SIM_ONLY、真实CPU/FatFs/SD片段及隔离rearm既有资格保持；整模型实传/实际两帧/物理交付仍PENDING。
- 白名单仅清理已结束的独立retirement两套Verilator对象：68文件、281607107逻辑字节，删除清单/计数/字节/删除后不存在及保留SHA均核对通过。mirror故障对象、生成C++、链接库/可执行文件及全部PDS/Git/Golden保留；不重复计算此前清理。见`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_RETIREMENT.json`。

## 2026-10-30：新增真实CPU/FatFs/SD分段模型片段PASS

- 裸机CPU125执行生产FatFs/c10_payload，真实SD引脚跨非连续簇4→6，装入1024字节模型权重并实际清零后续512字节；1536次uncached读回CRC、完整字节及边界保护通过。106.656秒、5527162周期、18命令/6扇区、两次SD DMA、AXI AW/B/AR130/130/1536。BRESP101.063秒及ZERO破坏109.250秒均由真实固件拒绝。证据`evidence/C10_CPU_FATFS_SLICE_20261030/SUMMARY_CN.md`。
- r1 CPU已完成CRC但TB误把32bit写补齐至256bit的padding也计为有效ZERO word；r2按握手/WSTRB计数，保留128有效写、128命令及1024含padding word三项要求。实际加载BIN/Boot SHA相同，ELF容器SHA差异如实保留；不改正式RTL/固件/CRC。首错原始证据已归档。
- 本结果是裸机CPU/FatFs/SD/DDR模型片段，未执行NPU或完整模型，不能拼接旧op0/SIM_ONLY证明整模型FreeRTOS/BOARD。C10偏移0x04020600对应控制器0x14020600、CPU uncached0x94020600，已更正相关说明中的地址层级。
- 无在途重任务，CPU175 GUI PID63304保留。Folding仍因最终覆盖暂停，无整机综合/Place/Route；下一物理资格需要小规模retirement生命周期/并发证明，不能重扫DDR参数或放宽断言。完整模型实传、实际两帧推理、Route/STA/bitstream及板级检测仍PENDING。

## 2026-10-30：Folding有限验证暂停，保留覆盖失败（此前执行点）

- 模块APM515→259，代价LUT+11456/FF+23765；首轮新Full74在601.203秒完成74项数值及4检测检查后，最终region1重叠覆盖FAIL。唯一加强反压前缀117.562秒仍overlap=0，保留原断言和Golden，暂停候选，不进行整机综合/Place/Route；不是算术错误或物理REJECT结论。详见`evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md`。
- 动态双输入SIM_ONLY通过、分段全模型HOST/BUILD通过、三代rearm隔离验证通过；实际完整模型CPU/FatFs/SD传输和真正连续帧推理仍未通过。当前无重型任务；下一项为小范围CPU+真实FatFs+原生SD+分段DDR读回验证。
- 本阶段白名单删除40个已结束原型编译缓存，逻辑长度138866749字节；删除清单/字节/保留SHA核验一致。原始Full74失败缓存及全部物理数据库保留，CPU175 GUI PID63304不动。见`evidence/EXPERIMENT_CLEANUP_REPORT_20261030_PROTOTYPES.json`。

## 2026-10-30：连续帧协调器隔离验证通过（此前执行点）

- ModelSim/Verilator 双工具通过3代UI125/NPU50 drain/reset/release握手，覆盖DMA/MMIO/IRQ/NPU缺失、未消费结果和超时拒绝；正式endpoint未修改，实际两帧推理仍PENDING。权重常驻还须证明静态区无写及scratch每帧初始化，故障状态要求外部恢复。见`evidence/C10_FRAME_REARM_20261030/SUMMARY_CN.md`。
- 唯一计算候选是两行共享APM、Z反馈恢复虚拟累加状态；无K重放RAM，保留全部shadow和输出合同。完整Compute模块ModelSim定向416个输出对照通过，模块PDS进行中；尚无新Full74/整机/Place资格，不继承旧PASS。冻结fanout128物理参照不变。

## 2026-10-30：唯一Folding模块通过，运行新Full74

- 实际完整Compute PDS130.672秒：APM515→259、LUT14151→25607、FF36572→60337，DRM/LUTRAM仍0、shadow仍27648。综合估计Setup+10.761ns，不是STA。新增FF/MUX的物理代价未被证明可接受。
- 厂商APM单元双工具PASS、完整Compute416输出事务PASS；Full74编译81秒，保留全部原数值/协议断言执行中，尚无整机综合或Place。参见`evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md`。不因APM减少就宣称可布通。

## 2026-10-30：分段装载完成真实FatFs宿主验证及固件构建

- MODEL逻辑72,378,368字节/CRC ecb31740完全保持；687个DATA/ZERO段，SD文件18,342,912字节，54,035,456字节实际uncached清零，全部DDR读回CRC。复用原c10_payload，不放开地址检查，不预加载参考输出。
- 生产ff.c/diskio.c跨4478个碎片边界，完整逐字节重建PASS；DATA破坏和已清零scratch破坏均CRC拒绝。24项Loader检查PASS。新非预加载INFERENCE_RUN FreeRTOS ELF/App/Boot bundle构建PASS，App140948字节、链接和栈范围合法。这是HOST_REAL_FATFS＋BUILD，非整模型SD RTL/CPU执行/BOARD；详见`evidence/C10_SEGMENTED_DEPLOYMENT_20261029/SUMMARY_CN.md`。
- 动态双输入提交`e2e5ddd`。接下来隔离连续帧rearm验证及有限Folding成本原型；不重试serial-retire，不启动没有物理收益资格的新Route。

## 2026-10-30：动态双输入真实CPU Full74通过

- 复用同一模拟器/同一INFERENCE_RUN固件，原图512.188秒、全零rawcamera493.125秒均74/74、63卷积完成。原图保留全部独立数值Golden，CPU实际读回4条/24word检测；零图0候选/0检测，校验和579111→738701。零图仅输入响应、协议和CPU读回资格，不具有独立数值Golden。日志/源码/固件/输入SHA与复现命令见`evidence/C10_DEPLOYMENT_20261029/DYNAMIC_SUITE.json`。
- 两次硬件周期5335906/5335743，DDR AW/B/AR为18428/18428/43502与18428/18428/43500。仍为SIM_ONLY模型预加载，CPU/UI170、NPU100仿真；不能升级为SD完整模型、CPU125/NPU50 STA或BOARD。
- 下一步复用c10_payload的DATA/ZERO分段装载、实际DDR CRC及隔离连续帧rearm验证；最新授权允许此后选择唯一有物理依据的新结构候选。serial retirement保持REJECT，不重试、不继承旧Full74到新计算调度。

## 2026-10-29：真实SD权重op0与两项故障注入完整PASS（历史）

- 正常SD权重→CPU uncached CRC→C10实际op0 Golden 394.406秒PASS；新增BRESP 399.032秒、DDR数据破坏399.688秒均被真实CPU拒绝且NPU启动0。三项同一固件/可执行文件、原始SD引脚/共享DMA/DDR模型，日志与SHA见`evidence/C10_DEPLOYMENT_20261029/SD_WEIGHT_SUITE.json`。资格是512B裸机权重片段、其他资产SIM_ONLY，不是完整FatFs/FreeRTOS模型装载或BOARD。
- 当前唯一重任务为双实际输入INFERENCE_RUN模拟器编译；之后复用同一可执行文件运行原图/零图。原图保留完整数值Golden，零图仅输入响应与协议资格；未经最终完成标记和真实结果差异比对不记PASS。
- 串行retirement物理REJECT已本地提交`1bb2613`，不重Place、不Route、不追加第二个RTL候选。当前较优完整物理参照仍为fanout128，CPU125/NPU50/DRM392.5；Route/STA/bitstream/BOARD未通过。

## 2026-10-29：串行 retirement 唯一Place完成，物理REJECT（历史执行点）

- 同Seed5/decon1 Place 553.250秒PASS，正确Boot INIT及原CPU125/NPU50/Cache/外设不变。综合LUT102385/FF73140/DRM392.5/LUTRAM9521/APM569；Full74完整数值Golden通过，周期+5.7934%，DDR事务不变。
- 线长2499214→2193534（-12.231%），但最坏拥塞297.40→316.14%、超100/200窗口82/21→93/27；实际DRM/APM占位396/290未减。CPU/NPU同域粗Setup略好，跨域及CPU→DDR Hold未通过。**REJECT，不Route、不重Place；正式RTL未替换。** 同坐标宏/FF及几何证据见`evidence/C10_SERIAL_RETIRE_20261029/SUMMARY_CN.md`。现有较优物理参照仍为fanout128，不能称为可布通候选。
- P0继续同一SD权重可执行文件的BRESP/数据破坏两项负向验证；正常512B首层权重→CPU CRC→实际op0的1638400输出Golden已通过。随后执行已准备的INFERENCE_RUN原图/零图两输入测试，不继承旧固件PASS，不启动第二架构候选。
- 完成白名单清理562个缓存文件、446473942字节；逐文件SHA/删除清单/字节与保留证据SHA核验通过。原始成功/失败日志、生成C++/Makefile、模拟器及全部PDS数据保留，详见`evidence/EXPERIMENT_CLEANUP_REPORT_20261029_SERIAL_RETIRE.json`。

## 2026-10-29：真实SD首层权重→CPU CRC→C10 op0通过（历史执行点）

- 新增RTL_DDR_MODEL闭环394.406秒PASS：CPU执行现有sdio/c10_payload驱动，13条原生SD命令、1扇区/1次W2 DMA，将512B首层权重写入DDR-local0x14000000；CPU uncached0x94000000读取512字节并验证CRC后才启动C10，实际NPU AXI权重读取已观测，op0全部1638400个输出通过独立Golden。权重目标启动前毒化，其他摄像头/Bias/权重仍明确SIM_ONLY预加载；裸机单算子不是FatFs/FreeRTOS全模型或实板。
- 首次执行在CPU LBU0x94000000因旧仿真decoder/adapter仅支持word而Trap；正式综合及已通过SD测试早已支持byte。第二轮仅绑定这两个已验证正式文件，未修改正式RTL、地址或Trap语义。首次FAIL及最终PASS源SHA和日志保留在`deployment_r1/sd_weight_operator`，Git入口`evidence/C10_DEPLOYMENT_20261029/SD_WEIGHT_SUITE.json`。BRESP/破坏数据仍PENDING，不能提前标记整个suite通过。
- 当前唯一重任务是串行retirement的Seed5/decon1 Device Map→Place：复用正确INIT的原SYN ADF，不重综合、不启动Route。资源仍LUT102385/FF73140/DRM392.5/LUTRAM9521/APM569，只有真实Place对照才能判定去留。

## 2026-10-29：串行 retirement 整机综合与实际 Boot INIT 通过（历史执行点）

- 唯一整机综合808.344秒完成：LUT102385（+67）、FF73140（-27579）、DRM392.5/LUTRAM9521/APM569不变；实际shadow FF为0，逐层RAM实例增减为0。原CPU125/NPU50、ENABLE_NPU=1、Cache/PLL/FDC/全部外设保持同源。48个Boot RAM的13354个有效word、写位线及14bit地址静态解码通过，非仅文件存在。
- 综合估算CPU125/NPU50同域Setup为+0.785/+8.643ns；仍有RGMII跨域Setup、CPU→DDR Hold等未解决项，不等于STA PASS。实际收益是减少计算快照/控制/时钟通信，尚无Place收益，不能称为可布通候选。下一步仅允许一次Seed5/decon1 Place对照，不重跑综合。
- P0先推进真实512B首层权重的CPU→SD卡引脚→控制器→共享DMA→DDR→CPU CRC→实际op0 Golden。首次Verilator编译因不支持多级defparam失败，保留`deployment_r1/sd_weight_operator/compile_failure_r1`；隔离复制仅把INIT_PRECLOCKS默认64000改80以绑定既定测试参数，生产RTL和SD协议不变。修复后76.750秒编译通过，正在原生SD初始化，尚未执行PASS。

## 2026-10-29：真实装载接入，串行 retirement 通过模块门禁（历史执行点）

- 串行retirement新Full74已PASS，当前唯一重任务为 `serial_retire_r1/soc_synth_initialized` 整机综合。三模式定向对照416个结果逐位一致，含K1/2/33/2304、signed24溢出、背压、半途及阻塞输出复位。PDS模块101秒：FF36572→8915、LUT14151→13949、DRM0/APM515不变；删除shadow快照而保留APM累加状态，以禁止下一命令覆盖来换取27,657个FF净收益。整机收益、Place/Route均尚未证明。
- 新Full74保持全部74项数值Golden、四个检测和DDR AW/B/AR18440/18440/43533；硬件5336941→5646131周期（+5.7934%），运行519.203秒。首轮最终FAIL只因旧测试强制region1出现读写重叠；隔离修订改为该region必须零重叠，保留所有物理端口/数据/Phase/Fence断言，并新增输出存活期间禁止新命令/feed。旧FAIL与测试差异均保留，详见 `evidence/C10_SERIAL_RETIRE_20261029/FULL74_COMPARISON.json`。
- 当前源码构建的首份新固件已取得独立SIM_ONLY Full74 PASS：533.781秒、74/63/4、4371456000 products、硬件5336941周期、DDR AW/B/AR18440/18440/43533。它使用CPU/UI170、NPU100仿真时钟和DDR预加载，不是CPU125/NPU50物理、SD传输或板级资格。镜像身份和适用源码在 `evidence/C10_DEPLOYMENT_20261029/GOLDEN_SIM_RESULT.json`。
- 修复构建脚本曾固定引用r16旧npu_service的问题；现直接编译本分支服务，并在构建目录对冻结storage任务添加装载回调。GOLDEN_TEST/INFERENCE_RUN分离，真实输出解码、CRC未就绪禁止提交、错误/超时、one-shot拒绝均有单元测试；后者是假MMIO资格，不能冒充动态RTL。两输入CPU/RTL测试准备中。
- 新装载合同只加载MODEL.BIN：72378368字节，含5930704字节rawcamera/权重/Bias记录及66447664字节必需零洞。FEATURE/RGB是RTL输出/验证参考，已移出正式装载列表；现有DDR模型先毒化这两区，Full74再证明真实生成。原三文件及原始Golden保留，不沿用旧FAT镜像的LBA声明。
- 现有较优物理参照仍为fanout128的392.5 DRM、APM569，297.40%拥塞；没有新增Place/Route/STA/bitstream/BOARD。最新任务授权仅在新候选完整功能、整机资源及同Seed Place明显改善后，最多一次45–60分钟Route；下文旧“不授权新Route”仅作历史。

## 2026-10-29：共享DMA唯一候选在模块阶段REJECT

- 新增真实模块实验：one-hot写owner在CPU/SD/NPU并发、W背压、RRESP/BRESP注错、Fence和reset下与原版相同，38命令/161648检查PASS。实际SoC参数模块PDS：DRM25→25、LUT3976→4122、FF5575→5596、LUTRAM16/APM0不变；28.344/27.812秒。数据cone少一级但primitive399→512，Setup +1.132→+1.104ns，**REJECT**；没有新增Full74/整机综合/Place/Route，正式RTL未替换。
- 物理连线核对：三路FIFO→DMA mux的768条直接边全部定位，几何P95 187；Chain Writer→组合DMA→CDC FIFO的288bit路径端点P95 271。后者不是单网路长，部分mux精确位置仍缺失。不能以DMA55%层级占比认定首因；计算输入→APM较长通信及DRM/APM热点满占位应优先处理。简单2:1 Folding没有免费状态/缓冲收益，不直接砍半阵列。
- 较优完整SoC仍为fanout128：LUT102318、FF100719、DRM392.5、LUTRAM9521、APM569；Place297.40%/82个超限窗口，唯一旧诊断Route中止于28898未布线/81734过用。CDC、DDR Hold、IO、多角STA及bitstream/BOARD仍PENDING，512B CPU原生SD闭环仅RTL_DDR_MODEL。
- 源码/差异、协议日志、RAM映射、模块VM/ADF/SNR及物理输入SHA已归档；详细连线JSON保存在外部实验区。唯一结论入口`evidence/C10_DMA_OWNER_20261029/SUMMARY_CN.md`；清理仅本轮四个已结束ModelSim work库，56文件/5923727字节，逐文件清单与删除后不存在复核一致，见`evidence/EXPERIMENT_CLEANUP_REPORT_20261029_DMA_OWNER.json`，不累计历史收益。无在途重型任务，CPU175 GUI PID63304保留。
- 下一项：计算Tile状态/完整K调度与端口带宽的有界模型，判断能否真正减轻计算输入分发/局部宏密度，再选唯一原型；无新Route授权，不重复本轮已否证DMA选择逻辑。

以下为历史里程碑，旧“下一步”不代表当前活动任务。

## 2026-10-29：Operand Groups唯一Place结束，REJECT并恢复父候选

- Seed5/decon1、PLL/FDC相同，Device Map87.860秒、Place632.125秒。相对直接父基线fanout128：最坏拥塞297.40%→460.32%，>100窗口82→74，>200窗口21→19，估计线长2499214→2658536（+6.37%）；placer原始WNS -1240不变、TNS -7322→-6837。拥塞从西向转向更严重南向，不能只挑窗口数量或B端口距离下降宣布成功。
- 同一批B0/B1各352条几何连线P95从988降至471/399；1536新增FF全部定位，整机+302LUT/+1555FF，DRM392.5/LUTRAM9521/APM569不变。实际DRM占位396→395/415，仍缺乏局部余量；最坏新窗口RAM密度100%，另外两个严重热点RAM/APM均100%。固定坐标对照和覆盖率见Summary，不能以不同编号窗口直接比较。
- 新只读placed粗延迟报告：CPU125同域Setup +0.591→+0.799ns，NPU50 +1.399→+0.956ns；RGMII跨域 -0.891ns仍在，CPU→DDR快角Hold -1.687→-1.832ns。保留实际起终点、逻辑/估计布线延迟与报告SHA；不是最终多角STA。工程及placed ADF哈希未变。
- **REJECT**，仅撤下隔离候选，正式RTL从未替换；原正确INIT、fanout128、r17及新Full74证据全部保留。现有较优参照恢复fanout128：LUT102318/FF100719/DRM392.5/LUTRAM9521/APM569，仍未Route PASS。原40分钟诊断Route停止在28898未布线/81734过用，不能重试或冒充自然失败。
- 下一项优先共享DMA的256bit写数据选择与32bit掩码：映射394个组合primitive、3级深度上界，相关64扇出控制跨旧热点；先核对owner/take/BRESP/Fence，评估事务稳定的一热选择及局部弹性切分，不盲复制全阵列Operand。尚未修改或宣称已证明唯一拥塞因果。本轮不追加Seed、Place、Route或上板。
- 决策、原始证据和最短交付路径统一见`evidence/C10_OPERAND_GROUPS_20261029/SUMMARY_CN.md`。本阶段未删除PDS缓存/数据库；上一阶段已核对清理371文件386273047字节，未重复计入。本地提交，不Push、不动main/V1/CPU175。

以下为按时间保留的历史过程，不代表当前活动任务。

## 2026-10-29：Operand分组整机综合/INIT通过（历史）

- 整机综合948.266秒：LUT102620（相对fanout128 +302）、FF102274（+1555）、LUTRAM9521/DRM392.5/APM569不变，逐层级RAM增减均为0。实际512个pair的1024个B端口匹配256组驱动、每组4个pair，1536新增FF确实分担计算端口负载。
- 新网表48个Boot RAM的13354个有效word INIT、DIA位线及14bit读写地址全部通过静态解码/复制寄存器证明；镜像SHA仍`28792cac…e3c5`，VM SHA`28c6a2a0…1586b`，SYN ADF SHA`2cf86958…ac53`，无初始化文件失败。
- 综合估算CPU125/NPU50同域Setup +0.755/+8.499ns；仍有RGMII跨域Setup -0.123ns、CPU→DDR Hold -4.204ns等，不能声称多角STA PASS。完整估算表与原SNR SHA见`SOC_TIMING_ESTIMATE.json`。
- 仅对新SYN ADF做同Seed5/decon1一次Device Map和Place，Map87.860秒PASS，Place上限15分钟；不重综合、不改约束、不自动Route。原fanout128的40分钟中止证据保持独立。
- 新清理274个`.o/.d/.a/.gch`常规文件183520327字节，保留同源`obj/sim`、生成源码和Makefile；Windows进程及WSL fuser均确认未使用，逐文件SHA和删除后不存在复核。连同前一报告累计371文件386273047字节，不把PCF迁移或其他盘剩余变化计入收益。

## 2026-10-29：Operand分组新Full74通过，进入唯一整机综合

- 新编译97.953秒，运行560.141秒，Full74完整PASS；74/63/4、全部74项逐算子标记及最终标记与Boot端口合并基准逐字一致，run.log SHA也相同。硬件5333296周期、CPU5335458周期、DDR AW/B/AR=18406/18406/43447、17555200字节验证不变；没有额外DDR流量或计算周期。
- 这是使用r17真实CPU/FreeRTOS固件和共享DMA的SIM_ONLY功能资格，继承测试时钟CPU/UI170、NPU100，不能当CPU125/NPU50物理或实板验收。证据`evidence/C10_OPERAND_GROUPS_20261029/FULL74_COMPARISON.json`。
- 当前唯一重任务为`operand_groups_r1/soc_synth_initialized`：CPU125/NPU50、正确INIT/原Cache/全部外设/PLL/FDC，唯一替换Compute文件，原数据库不变。不自动Route；实际分组、资源和Boot INIT复核后才允许同Seed一次Place。

## 2026-10-29 18:00：诊断Route按预算中止，唯一Operand分组候选通过模块筛选

- CPU125/NPU50完整fanout128候选：LUT102318、FF100719、LUTRAM9521、DRM392.5等效、APM569。唯一诊断Route从原placed ADF直接运行2408.844秒，无综合/Map/Place重复；时钟网络布通，普通网络221133条，第38轮仍28898未布线、81734处过用。10/20/30分钟分别剩72264/51402/37336条，虽持续改善但未接近布通，按40分钟预算主动停止。不是自然Route FAIL或PASS，无最终STA/bitstream/BOARD。原VM/SYN ADF/placed ADF哈希不变。
- 工具`wait_on_tasks`超时仅警告且Tcl返回0，`stop_flow`未停止worker；先保存原日志/项目/拥塞数据，再核对独立控制台，仅向本次worker发Ctrl+C，CPU175 GUI PID63304未动。`Flow-0189`属于主动中断后果。完整实际脚本和控制证据见`evidence/C10_DIAGNOSTIC_ROUTE_20261029/RESULT.json`，不以框架退出码冒充自然路由失败。
- 真实几何连线中Operand→APM已定位1024/1536条边，P95距离958；APM→27648 shadow P95为238。B分发比局部shadow边更值得优先处理，但几何距离不是已布线路长或具体阻塞网因果。未证明四mesh有一半空闲，故不直接砍半APM。
- 唯一隔离B Operand四行分组候选：定向测试17命令、9673周期、512结果及反压/reset逐周期一致；模块PDS123.563秒，LUT14151→14267、FF36572→38108、DRM0/APM515不变，1536新增FF均保留。正在执行新Full74，不能继承旧计算PASS或预先宣称物理改善；若通过才一次整机综合和同Seed5/decon1 Place，不再Route。
- CPU→SD→DDR512B三项PASS及退出门禁已本地提交`c17a469`；资格仍为raw-LBA/RTL_DDR_MODEL，不是FreeRTOS/FatFs/完整payload/SD驱动C10或实板。已审计清理4个结束的ModelSim库、97文件、202752720字节，逐文件SHA与删除清单一致；物理数据库/Golden/原始失败/固件保留。详见本轮Summary与清理报告。下方按时间保存历史状态，不代表当前在途任务。

## 2026-10-29 17:13：CPU原生SD装载闭环通过，启动唯一诊断Route

- 新增CPU指令→生产`sdio.c`/`c10_payload_load_sd`→AXI2SD/native SD卡模型→共享DMA→DDR模型→CPU uncached逐字节CRC闭环：512B、LBA`0x123`、CPU地址`0x90400000`、DDR-local`0x10400000`，CRC`4811590c`。正常测试5307908周期，13条SD命令、1扇区、1次AW/B、512次CPU读回；BRESP注错及第17字节破坏均由真实软件拒绝。严格退出语义重跑三项均exit0且有独立完成标记；另4项退出门禁覆盖正常、fatal、缺标记、超时，异常均exit1。
- 初始阻塞属于测试平台绑定：r17私有应用复位CPU不适用于Boot测试，现绑定未修改的正式综合源集；32bit标记在真实CSR写入握手观测。测试专用`INIT_PRECLOCKS=80`替代板级64000，其余原生SD命令、数据、CRC未绕过；初始化仍约524万CPU周期。此资格是CPU/raw-LBA/RTL_DDR_MODEL，非FreeRTOS任务、FatFs、80MB、SD驱动C10推理或BOARD。
- 证据及复现：`evidence/C10_SD_CPU_PAYLOAD_20261029/SUMMARY_CN.md`。旧失败保留于外部实验`sd_cpu_payload_r1/diagnostics`，冻结V1驱动/loader未改。
- 最新用户授权覆盖此前20%Place门槛：正确INIT的fanout128候选已于17:13在`capture_fanout_r1/diagnostic_route_r1`从相同placed ADF直接启动一次Route；硬预算40分钟，按实际进展原生停止，不重新综合/Place、不改Seed/约束。资源仍LUT102318、FF100719、LUTRAM9521、DRM392.5、APM569；Route/STA/bitstream/BOARD结果尚未取得。CPU175 GUI PID63304保持。

## 2026-10-29 16:04：N34513唯一物理对照完成，局部改善不足以进入Route

- CPU125/NPU50、392.5 DRM正确INIT基线保持；本轮局部候选整机LUT102318（+190）、LUTRAM9521、APM569，RAM逐层级变化为0。N34513的27648个shadow CE从单驱动变为217驱动、每路最多128负载，Device Map仍保留复制，没有改运算、存储或周期合同。
- 唯一Placement567.906秒完成，Seed5/decon1/PLL/FDC不变；最坏拥塞338.68%→297.40%（降低12.1885%），超100%窗口66→82，估算线长2668819→2499214（-6.36%）。改善低于20%门槛且仍超过200%，故不Route、不再扫布局参数；这不是Route FAIL或STA PASS。
- 最坏新窗口为site`(522,1140)..(569,1217)`，报告贡献为共享DMA55%、compute26%、chain_writer17%，局部DRM/APM均100%。原高扇出是可改善因素，但并非全局拥塞的唯一成因；下次只读审计优先该数据通路与真实端口/连线，不能凭层级贡献直接强加floorplan。
- 布局内部WNS/TNS为`-1240/-7322`（原`-1249/-21458`，工具内部原始单位），不能换算成已布线多角Setup/Hold。现有CDC/RGMII、DDR Hold问题仍待真实物理STA，bitstream/BOARD仍PENDING。
- Boot增强位线检查首轮失败是检查器未识别综合器复制的写地址寄存器，保留原FAIL。r2逐项验证复制寄存器D/CLK/CE/复位/INIT/GRS与原版相同后，48个RAM的实际DIA位线、读写地址顺序及13354个有效word全部匹配；关键启动字`0x2000=8420e117`、`0xf0a4=aaaaaaaa`一致。3项检查器测试含6种错误复制注入均通过；不等于完整CPU网表或板测PASS。
- 所有SYN/placed ADF、VM、日志、输入SHA保留在隔离候选；归档与决策见`evidence/C10_CAPTURE_FANOUT_20261029/DECISION_CN.md`。当前无在途重型任务，CPU175 GUI PID63304未动；本轮已核对清理报告44个文件/1668557字节与实际删除一致，不再删除物理数据库。不Push、不上板、不改main/V1/CPU175。

## 2026-10-29 15:48：整机扇出分裂与RAM/INIT门禁通过，一次物理归因验证

- 唯一整机综合828.281秒PASS：DRM392.5/415保持，LUT102318（+190）、LUTRAM9521不变、FF100719（+220）、APM569不变；VM逐实例枚举所有RAM层级变化均为0，Boot仍48 DRM、64KiB逻辑地址不变。
- 实际SoC compute中27648个shadow寄存器分为217个CE驱动、最大128负载，原N34513全阵列单驱动已消除；没有用模块数字代替整机结果。48个Boot物理RAM的13354个有效word INIT位平面再次匹配原SHA`28792cac…e3c5`，日志无初始化文件失败。
- 综合估算CPU同域Setup+0.789ns、NPU50同域+8.496ns；原RGMII跨域Setup及CPU→DDR Hold等问题仍存在，不宣称STA通过。模块Setup/Hold估算+10.761/+0.619ns前后相同。
- 唯一`capture_fanout_r1/placement_r1`复用新SYN ADF`c6367d85…cb634`，Seed5/decon1/原PLL/FDC全部不变；Device Map6分钟、Place15分钟预算，不重新综合，不自动Route。只检验这项局部优化的物理效果；若最差拥塞改善不足20%或仍>200%，不进入Route，不继续布局参数试探。
- 本地里程碑`58bce8a`已保存正确INIT基线及模块证据；仍无Push/Tag/main修改/板卡操作。仅清理两个已终结ModelSim work库44个文件、1668557字节，删除清单/独立求和/实际不存在三项一致；所有PDS数据库、RTL/Golden/日志保留。

## 2026-10-29 15:37：N34513局部映射已改善，仅进行一次整机综合确认

- 正式392.5 DRM基线、原Placement与正确Boot INIT均保持；未启动新的Placement或Route。只读`-reg_net`导出27700个相关打包单元，分布跨9个粗区域；项目/原placed ADF哈希未变。导出含打包邻居，不能当作逐pin坐标或证明全部拥塞由此网造成。
- 实际综合网表`N34513`为1个组合LUT驱动27728个CE及1个逻辑输入。四组shadow各6912个寄存器，另64个mask和16个其他CE；属于跨全阵列快照捕获，不是clock/reset。
- 模块基线118.719秒：LUT13924、FF36563、DRM0、APM515；反相端`syn_maxfan128`114.343秒：LUT13925，快照CE仍27648单驱动，已淘汰，不进入整机。最后一个局部修订直接绑定正相capture_enable，112.797秒：LUT14151（+227，+1.63%）、FF36572（+9）、DRM/APM不变，27648个快照CE分为217驱动、每个最多128负载。
- 正相别名满足`capture_enable=~_GEN_11`，原if条件改为`~capture_enable`，保留空true/write-else结构；反向还原只涉及别名和条件，源码与原版逐字一致。ModelSim局部59049组0/1/X输入和快照更新PASS（capture730/hold46873/unknown11446）。此为局部控制资格，原74算子功能按等价语义复用，未声称新增Full74运行或物理PASS。
- 当前唯一重任务为`capture_fanout_r1/soc_synth_initialized`，复用正确INIT综合输入，仅替换上述局部compute文件；CPU125/NPU50、Cache、PLL/FDC、RAM和数据流不变。门禁为实际SoC扇出分裂仍成立、DRM≤395且INIT解码通过；尚未授权脚本自动Placement/Route。复现`py -3 tools/run_c10_capture_fanout.py --soc-synth`，已有目录禁止重复运行。

## 2026-10-29 15:23：布局扩散淘汰，保留392.5 DRM并聚焦N34513

- 正确INIT综合及原Placement保持：DRM392.5/415、LUT102128、LUTRAM9521、APM569；原最差拥塞338.68%、66个超限窗口，没有Route/STA/bitstream。
- 唯一decongestion1→3实验已完成，Place605.547秒、Device Map82.156秒。最差拥塞372.74%、67个超限窗口，WL2668819→2737831（+2.59%）；最差拥塞反而增加10.06%，按既定门槛淘汰，不再继续参数扫描或Route。输入为同一正确INIT ADF，原物理数据库和失败证据保留。
- `N34513`明确为compute快照输出寄存器的捕获使能，不是时钟或全局reset；Device Map同时报告27728个CE负载、27729总扇出。热点仍是compute/runtime/prefix互连，当前不继续Boot容量改造。
- 隔离`capture_fanout_r1`只对原`_GEN_11`添加PDS官方`syn_maxfan=128`属性；去除新增属性后源码逐字一致，RAM/计算/握手/周期/DDR语义均不改。先做同口径baseline/candidate模块综合，检查实际shadow CE负载分布；若仍>512或资源增加>2%，淘汰，不重跑Full74、整机综合或Placement。模块结果尚PENDING。
- 当前单一重任务为baseline模块综合，10分钟工具预算；PID63304 GUI保持，未访问板卡、未Push。最新用户要求已写入AGENTS/ACTIVE_GOAL。

## 2026-10-29 15:10：正确INIT的Placement完成，针对真实热点只测试布局扩散

- 正确INIT网表的Device Map82.515秒、Placement607.047秒均PASS；没有重跑综合、Route、STA或bitstream。最差估计拥塞338.68%、超100%窗口66个，与旧全零INIT的布局完全相同；不能因Placement通过就宣布可布线。
- 最差窗口site坐标`(324,318)..(371,359)`中，compute/runtime/prefix conv0贡献43%/28%/18%，DRM/APM局部100%；真实导出的该窗口为2个compute APM、1个runtime DRM，没有Boot RAM。另一个热点`(12,546)..(113,707)`为CPU core67%与compute31%，也没有Boot。计算阵列整体515 APM，runtime102 DRM，Boot进一步合并不作为当前主线。
- 已保存实际宏坐标PCF、逐严重窗口归因及映射高扇出。默认PDS导出仅包含group base，少16 DRM及1 APM的非base成员（主要Ethernet成组RAM），这些位置不虚构；NPU/Boot热点计数按已导出实例报告。总资源以原始VM/PLR完整报告为准。
- 布局内部估算WL2668819、WNS-1249/TNS-21458（原始内部单位），并非已布线多角STA。只读路径报告命令正常返回但未导出可见路径正文，不能把命令退出0当作Setup/Hold合格。综合报告的CDC/RGMII/Hold问题仍需后续检查。
- 唯一追加物理实验`placement_decon3_r1`复用同一正确INIT SYN ADF，单变量`plc_decongestion=1→3`、Seed5、CPU125/NPU50及全部源/约束不变；这是官方手册的布局扩散选项，不是Seed扫描。Device Map82.156秒PASS，Place预算15分钟进行中；若最坏拥塞改善不足20%或WL增加超过20%，淘汰。即便改善也不自动Route，仍须评估拥塞与真实时序。
- 冻结V1分支`4ba248f`的531个Git blob与本地4个交接二进制全部哈希通过，bitstream仍`b4a55e…a4b2e9`，UART loader921600。历史交接脚本在当前C10源码树运行会因有意不同的PLL失败，已保留失败记录并改用独立的冻结Git分支/产物只读检查，不改冻结V1。
- 远端Xiaojun主机密钥经已有DNS记录匹配，但批处理SSH认证失败；远端设备、串口及运行镜像仍PENDING。未占板、未打开串口、未扫描或下载；CPU175 GUI PID63304仍保留。

## 2026-10-29 14:47：初始化修复综合与实际INIT解码通过，单次Placement进行中

- `soc_synth_initialized_r1`已完成，906.222秒：DRM392.5/415、LUT102128、LUTRAM9521、FF100499、APM569，与此前诊断综合相同；实际VM实例枚举确认Boot80→48、整机净减17.5 DRM。64KiB容量、CPU Cache、PLL/FDC、AXI RTL与Full74来源均未变。
- Boot源文件及复制文件SHA256均为`28792cacd4e3b8fc0b0278017c2f88f9004f6ee1406317aa0e087fca2993e3c5`；日志无缺失初始化文件。依据厂商DRM模型解码48个RAM INIT，13354个有效地址（word2048..15401）全部位平面与源文件匹配，I镜像1份、D/merge镜像2份，非零位159343×3。资格为静态INIT内容匹配，不是网表连接等价或板测；3030个未提供word不据此声称已初始化。
- 新SYN ADF SHA256为`090989ca7fe0acb92c3648d89054e46c74c15ba2f1cbac0a9f4ed56592641990`，VM SHA256为`649b18a650f009e952c437555e9e8a3554324d5e7bb6126ff0834820857a6f05`。旧全零INIT VM/ADF和布局仍保留，禁止作为交付输入。
- 按用户最新指令复用这份正确初始化网表启动唯一`placement_initialized_r1`：Device Map82.515秒PASS、未重跑综合；Place单Seed5/15分钟预算进行中。启动器已强制校验INIT审计、VM、ROM和全部输入SHA；不会自动Route或生成bitstream。
- 综合时序仍是估计：CPU同域Setup+0.823ns、NPU50同域+8.494ns；RGMII跨域Setup及CPU→DDR Hold等违例未消失，不宣称STA PASS。下一步比较真实布局热点，再决定针对热点的一项物理改动；Boot进一步合并仅为备选，不因可省RAM而偏离实际热点。
- Rubber本机只读枚举仅COM3/COM4蓝牙串口；历史板卡在Xiaojun主机。已有DNS主机密钥匹配，但SSH批处理认证失败，远端当前JTAG/UART/配置状态保持PENDING；未打开串口、未扫描JTAG或下载。V1冻结bitstream与921600波特率记录待只读复核。PID63304保持不动。

## 2026-10-29 14:28：Placement完成但不Route，修复已证实的Boot初始化缺失

- 原SYN ADF的唯一Placement在622.719秒完成，峰值6032MB；没有重跑综合。布局后最差拥塞估计338.68%（原始367.36%）、66个窗口超过100%（原始62个），局部DRM/APM均100%；主要热点是shared/compute、runtime、prefix01和CPU相邻区域。资源减少已成立，但这份布局不进入Route，不能称可布通或STA PASS。
- 初始化静态审计得到48个Boot DRM全部INIT为零，原始Boot文件有13354个有效word、159343个1-bit。因而缺失文件不能当作普通警告忽略；保留原资源和布局证据，启动一次只修正Boot文件绑定的CPU125/NPU50综合，RTL/PLL/FDC/Cache/74算子均未修改。
- 新任务位于`experiments/boot_read_ports_r1/soc_synth_initialized_r1`，复现：`tools/run_c10_mirror_soc_synth.ps1 -Candidate A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1 -OutDir A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1 -Variant BootPorts -BindBootImage`。输出目录只能新建，不重复运行同一目录。
- 修复后的脚本记录Boot/silu/post表SHA，并将任何`Cannot open specified data file`判为失败；最终还要核验映射INIT内容，不能凭文件存在宣布初始化PASS。旧Full74功能结果复用，不因资源报告而重复高负载仿真。
- Device Map的工具动作PASS与包装器退出1分开保留；原因是已完成后stop_flow报“未运行”。新包装器捕获该返回并正常保存项目；Place退出0且状态OK。未启动Route/STA/bitstream/板测。原VM/ADF、r17、V1、CPU175和原始Golden均保留。

## 2026-10-29 14:14：Boot 读端口合并整机 DRM392.5，进入唯一 Placement 诊断

- 唯一 CPU125/NPU50 整机综合完成，耗时868.033秒、综合峰值11465MB：DRM392.5/415、LUT102128、LUTRAM9521、FF100499、APM569。相对原始410/107620/13396基线，净减17.5 DRM、5492 LUT、3875 LUTRAM，首次达到本轮DRM≤395探索门槛。
- 实际VM实例与资源报告逐项求和一致：Boot80→48，CPU+2、A+1、shared_weight_pages+10、RGB+1、fabric+0.5，抵消14.5 DRM。不能将模块-32写成整机-32。证据见`evidence/C10_BOOT_READ_PORTS_20261029/SOC_MAPPING_DELTA.json`。
- 复用原SYN ADF进行一次限时Placement；Device Map实际88秒完成且项目状态OK，包装脚本因对已结束流程调用stop_flow而退出1，保留原日志并修复包装器，不重跑映射。Placement预算15分钟、单Seed5、无自动Route/bitstream，不修改PLL/FDC或CPU Cache。
- 综合不是STA PASS：CPU同域Setup+0.823ns、NPU同域+8.494ns；仍有RGMII↔ref Setup违例和CPU→DDR Hold -4.204ns等，需要按实际CDC结构分类并完成物理STA。
- 新增初始化阻塞：综合明确报告`Cannot open specified data file 'snapshot/source/soc/boot_image.memh'`两次。当前资源/Placement诊断保留，但禁止生成交付bitstream；必须重新绑定并核验所有Boot物理镜像和NPU ROM。Full74仍为SIM_ONLY预加载资格，不能覆盖初始化缺失。
- Full74已PASS（484.14秒、74/63/4，周期和DDR事务与r17一致），不重复。Mirror已止损、paired-A900秒预算暂停、SD控制器512B冻结。只本地提交，不Push、不碰V1/CPU175/main、不占板。

## 2026-10-29 12:28：SD 控制器闭环通过，单 Stripe 容量候选验证中

- 实际FEATURE前512字节，SHA256 `dc15994394374ed3e90d250afd6cc3d8f228c5ed9a7d03e94f28bc197e85c1fc`，经独立卡模型CMD/DAT引脚、正式`sd_sectors_high`、`AXI2SD`及FIFO、生产writer、共享DMA4DDR/AXI进入DDR模型，再R2读回，CRC32 `4811590c`通过。13条SD命令、1扇区、AW/B/AR各1；BRESP故障由控制器CSR捕获，DDR第17字节篡改被读回检查检出。仅`RTL_SD_CONTROLLER_DDR_MODEL`，不是SD卡/PHY/实板PASS。测试平台原2ms预算不足以覆盖真实慢时钟初始化，后改100ms；扇区计数等独立卡最后tail边沿再采样。生产RTL未改。
- 既有2KiB writer闭环因测试平台变化重跑通过，仍512words/1524周期/CRC `5a19e07e`及两项负测试。Verilator5.020在裁剪inactive generate前解析层级名，runner现加入真实SD模块定义，没有伪造stub。
- 权重并发审计：generic预取双槽与chain双Context、Packet Queue已有同池复用；chain仍需1024+4096权重words，另四Packet页保持独立1R1W。仅关闭预取不能直接删除这些物理页，不实施无收益的Context删除。
- 隔离候选`experiments/single_stripe_r1`仅串行化generic A填充/读取，chain两个Context及双Stripe保留。32组lower A从512×72降为256×72，逻辑容量减少589824bit；紫光IP规则在宽度>36时仍选择36K，不能提前声称实际释放16DRM。相同端口测试在ModelSim2020.4与Verilator5.020中原版/候选均通过，28命令/15136次输入，含K2304、native K144、双Context chain及反压；原版23906周期，候选26104周期。该测试不含真实MAC输出。
- 候选CPU/FreeRTOS Full74运行中，复用r13平台及r17固件；首次隔离运行漏复制post两份ROM，已保存日志并停止，补ROM后复用同源程序，不重复编译。不将缺ROM运行称为RTL失败。随后才做PDS模块综合；若72bit端口使实际DRM无收益，立即淘汰，不做整机综合或P&R。
- 当前整机仍DRM410/415、LUT107620、LUTRAM13396、APM569；CPU125/NPU50及正式RTL/PLL/FDC/Cache未改。V1、CPU175、main、上游、r17保留，禁止Push/上板。

## 2026-10-29 11:32：SD AXI/DDR 闭环通过，暂停 Upper SPPF

- CPU125/NPU50、正式 RTL/Cache/PLL/FDC 未改。r17 的 CPU/FreeRTOS SIM_ONLY Full74 继续作为冻结功能基准；本轮未重跑它，也未启动 P&R 或占板。
- SD 新增真实链路：生产 `sd_dma_axis_writer` → `imports/b044/ddr` 的 W2/共享 DMA/AXI → 独立 DDR 行为模型 → R2 读回。实际 FEATURE payload 前 2048 字节（SHA256 `a7a0ff89196d7788ceb4f204840358c36c56b3131fb0cbadcdd146feeaa015da`），512 words、CRC32 `5a19e07e`、1524 周期、AW/B/AR 各4、W/R各64 beats 全部通过。另逐突发断言完整物理地址，防止稀疏 RAM 索引掩盖别名。证据：`evidence/C10_SD_AXI_DDR_20261029/RESULT.json`。
- 覆盖 source stall 5、AXI W stall 137、读回 stall 206、延迟 B 148 周期。stream_done 在526周期、DMA done在787，只有后者对应全部B返回。BRESP注错被捕获；篡改DDR第17字节导致第4个word读回失败，负测试通过。r1/r2保留了测试平台错误脉冲采样及`$finish`分支继续执行的修复过程；未修改生产DMA。此结果仅为RTL/AXI/DDR模型PASS，真实SD控制器、SD卡、DDR PHY、实板均PENDING。
- Upper SPPF：相同激励、相同SHA的testbench在ModelSim2020.4下baseline/lut16都PASS，边沿`s_re=c00c0003`、mirror数据正确。仅在两个隔离ModelSim副本前移已有q声明，正式RTL不动。Verilator5.020却输出`c0000000`；生成代码将动态读使能谓词放在settle函数中，关闭DFG仍异常，而无RAM/phase的最小generate表达式通过。已定位完整模块的工具调度差异，精确触发条件未定位，不能宣布RTL错误或跨工具等价。证据：`evidence/C10_UPPER_SPPF_SCREEN_20261029/DECISION.json`。
- PDS同口径模块实测：baseline DRM32/LUT3566/LUTRAM0/FF213；lut16 DRM16/LUT15172/LUTRAM9216/FF1365；耗时32.770/74.788秒。LUT包含LUTRAM。模块释放16DRM，增加11606总LUT及1152FF，仍保留全部32逻辑Bank。独立综合默认1MHz/未约束IO，不具备整机时序资格。候选暂停，不做其Full74、整机综合或P&R；整机仍DRM410/415、LUT107620、LUTRAM13396、APM569，没有新的资源收敛结论。
- join72正式淘汰：4.5DRM不变，LUT338→341；Full74到op22后240秒超时，仅记TIMEOUT，不是功能FAIL/PASS。源码、SHA和日志保留，不重跑。
- 本轮17个已终结缓存目录在无活动构建、无链接的白名单检查后清理，生成C++/头文件/Makefile等先归档并逐项SHA核验；本地恢复ZIP共2444073字节。汇总脚本在删除后因PowerShell统计OrderedDictionary报错，目录/归档审计已恢复，但删除前逐文件字节清单未落盘。因此实际释放字节与文件总数明确未知，不沿用旧报告或推算精确值。已修正为删除前持久化清单。报告：`evidence/EXPERIMENT_CLEANUP_REPORT_20261029_STORAGE.json`。两个根目录临时PDS已SHA核验归档至join72的`archived-root-projects`。
- 下一步主线转向减少真实容量/端口/并行资源，先证明mirror/retirement/runtime消费者同时存活和端口需求，扣除已有Phase共享，不继续RAM类型替换。SD下一门禁为真实控制器接入当前AXI/DDR测试。V1、CPU175（PID63304）、main、上游、r17与物理网表全部保留；禁止Push。
- SD闭环及故障注入已形成本地提交`19716b7`，源码/测试/关键日志/实际2KiB输入和复现入口一并保留；没有Push。

## 2026-10-28：P125 C10 整合进行中

- 用户已指定上游私有仓库 `dogson50/p125-npu-yolov8-d750`，固定正式main提交 `e0e73dcae506f75264b8a3015470fbe2234d2b66`；之前检查的公开NPU仓库不作为来源。
- 已从V1 `4ba248f` 在原工作树建立 `feat/d750-soc-p125-c10-integration`；V1分支与产物未改，禁止推送新候选。上游remote已设置不可推送地址。
- PDS `A:\pango\PDS_2025.2-ads\bin\pds_shell.exe` 和 ModelSim `A:\modletech64_2020.4\win64\vsim.exe` 均存在，开始时没有在途EDA进程。
- 上游资格：完整74正常DDR仿真5,329,783周期、4个检测结果、17,555,200校验字节；NPU100/UI170仅综合时序通过，LUT78,345/DRM228.5/APM565。不将这些数据宣称为新SoC、P&R或实板结果。
- 已精确提取49份生产RTL/3份ROM、源码/固件清单和接入说明（生产源码/ROM合计1,876,864字节）。当前审计MMIO与DMA/IRQ边界，首轮保持CPU125/NPU50，替换PF26后重新验证；尚未生成新bitstream或使用板卡。
- 下一步：完成源码哈希核对、同名模块去重、DDR/CDC/ROM适配及定向仿真，再运行整机综合和合法P&R/多角STA。

## 2026-10-28 进展：C10 综合完成，P&R 进行中

- 已完成队友正式 main `e0e73dcae506f75264b8a3015470fbe2234d2b66` 的 52 份生产 RTL/ROM 精确导入；正式顶层已使用 `p125_graph74_cpu_endpoint`，`ENABLE_NPU=1`，CPU125/NPU50、Cache、B044 Ethernet/DDR/HDMI、LCD/GT911 保持不变。
- PDS 综合真实完成（`A:/PDS-D750-p125-c10-integration-20261028/prj_tasks/syn_1/synthesize`）：LUT 107620/159800（67.35%），LUTRAM 13396/39500（33.91%），寄存器101026/319600（31.61%），DRM 410/415（98.80%），APM 569/740（76.89%）。综合时序 `soc_clk_125` Fmax 140.5086 MHz、综合 slack 0.883 ns；该数字不替代 P&R STA。
- ModelSim 定向回归：C10 精确 signed INT8 MAC PASS；V1 共享 DMA 在 128-beat 写、64-beat 读、AXI16 拆分、延迟 B/反压下 PASS。Verilator C10 MMIO/CDC/复位/阻塞 NR PASS；为兼容 Verilator，仅在未跟踪仿真副本把两处 postprocessor 数组清零改为 blocking assignment，PDS 源码未改。
- 旧 `software/npu_service.c` 的 PF26 寄存器访问已替换为 C10 ID/命令/状态一次性握手，graph74 图像/权重 DDR Golden 仍明确为 PENDING，不能把握手输出宣称为 NPU 推理 PASS。
- 当前真实 P&R 使用综合网表、125/50 MHz FDC 和引脚约束，未套用 PF26 专用 SCF；P&R、多角 Setup/Hold、Recovery/Removal、CDC/IO 和匹配 bitstream 均 PENDING。板卡未占用，禁止 Push。

## 2026-10-28 进展：C10 首轮 P&R 真实失败

- 首轮 P&R 已完整运行约 1 小时 55 分钟后由 PDS 终止，错误为 `Route-0039`/`Route-0008`：iteration time 超过 2000 秒，设计过度拥塞，不能完成 route。
- 最终 route 统计：225,403 条网络中仅 164,217 条成功，仍有 113,815 条未布线；`DRM 413/415 (100%)`、`CLMA 25,754/30,075 (86%)`、`CLMS 8,135/9,875 (83%)`。这不是 STA PASS，也没有生成 bitstream。
- 失败原始证据保存在 `evidence/C10_PNR_ROUTE_FAILURE_20261028.json`、候选目录 `prj_tasks/pnr_1/place_route/run_route.log`、`fail_route_nets.txt` 和 `partial_route.adf`。原始综合网表、P&R 输入和上游 RTL 未修改。
- 资源树显示 NPU 端的 `runtime(p125_graph74_frontend)` 使用约 91 DRM，`upper_sppf_storage` 32 DRM，`feature_storage` 30 DRM，`mirror_storage` 20 DRM；CPU/DDR/视频既有资源保持不变。下一轮只对 C10 可选后处理候选存储做单变量降压，先重新综合再决定是否重跑 P&R。
- 当前结论：C10 上游 RTL 的定向 MAC/DMA/MMIO 仿真仍有效，但完整 graph74 DDR Golden、P&R/STA、bitstream、实板和视频触摸并发均为 PENDING/FAIL，不能把上游仿真或 V1 实板结果移植为新 SoC PASS。

## 以下为已完成的 V1 阶段记录

更新：2026-10-23。以下为V1验收和封存记录，不是当前新候选的资格。

## 已完成

- 用户现场确认HDMI实时画面、动态人脸框移动/离开/重入、连续稳定性和LCD/GT911触摸切页。原话“以上功能均正常”及独立上传授权均已记录。
- V1分支`feat/d750-soc125-host-yunet-v1`已正常上传，首次远端提交`32426aac6037e38ac19a07c424e97366e53a8581`；最后文档/清理提交以`git rev-parse HEAD`及远端同分支查询为准。
- 原integration本地bc651ee、远端200b9a2均为V1祖先，无其他工作树占用；两端冗余引用已删除，恢复命令见审计清单。main远端5f7975f、本地主工作树c89dfba未改；未Tag/Release或force push。
- 交接目录：`designs/v0.6.0-d750-175-camera-touch-integration/artifacts/soc125_field_accepted_20261023`，包含最终sbit/PNR ADF、loader/GUI、元数据和完整SHA256。
- 验收设计未改：CPU125/NPU50、NPU=1、Scratchpad4×128、Cache不变、R0诊断回传关闭。CPU实测125.010987MHz；Performance/Validation 5.390546746/5.360303618 CoreMark/MHz，Performance673.877571 CoreMark/s。Windows YuNet负责检测/画框；FPGA NPU独立INT8/GEMM/DMA/IRQ Golden。
- 演示按授权STOP退出，共22,662帧、约10.06FPS、1,128次NPU Golden、2,257次CPU心跳、698条触摸事件；锁释放，远端runtime保留。
- 交接验证通过526项源输入及全部二进制/GUI CRC。发现Git换行转换后，为冻结区添加`-text`，使Git对象字节精确符合现场SHA；531个Git blob检查PASS。只是存储/换行属性修正，磁盘RTL/固件/bit未变；忽略换行的源文件差异为零。
- A盘19个旧实验已压缩保留输入、日志、有效ADF并核验SHA后移除；1,085项未跟踪诊断已完整归档。11份旧PDS缓存、55个ModelSim/Python库目录、151个qpg文件已清理。本轮净释放40,459,979,809字节（约37.681GiB），精确SHA和路径见`V1_CLEANUP_SUMMARY.json`及清理JSON。通用空目录删除被自动审批拦截，未执行，空目录保留。
- 旧snapshot/rtl目录联接导致清理别名触及37份目标文件，已从原字节归档全部恢复并移除冗余联接。再次526输入校验PASS，无遗失源文件；修复证据和新增祖先联接防护均保留。

## 保留与待确认

保留V1当前完整物理工程、175MHz CPU工作树/物理基线、main、历史verified、verify/merge-tmp工作树和远端runtime。`d750-release`虽无独有提交但队友使用未知，`hdmi-only-release`有独有提交；两者暂留。A盘lab历史目录和pds_build*来源/依赖未确认，不猜测删除。详细清单见`docs/V1_ARCHIVE_AND_CLEANUP_CN.md`。

## 限制

本版不是175MHz整机或板载NPU人脸识别。SD字体/FAT通过，但完整图标/模型包和SYSTEM/VERSION.TXT缺失；4-bank不支持固定bank6/7自动卷积，完整YOLO、断电恢复和更长可靠性仍未验收。历史失败过程可由原Git提交及本地归档恢复，不把原始RESULT的PENDING回写成PASS。

## 交接与下一步

运行`host/run_v1_demo.ps1 -Mode Verify`（路径以本设计目录为前缀）。板卡已交还队友；恢复演示前协调使用共享锁，再显式BoardTest/Demo。操作见设计`docs/LIVE_DEMO_125_CN.md`。

本轮仅同步V1最后的交接/清理提交并核对远端SHA；最终核验记录保存在`A:\PDS-D750-local-archive-20261023\V1_FINAL_REMOTE_CHECK.json`，不为嵌入自身提交号反复制造文档提交。封存结束后停止，不进入V2；未来功能更新另行验证和授权。
# 2026-10-28 最新执行覆盖：功能优先，性能后恢复

- 阶段一 CPU 先尝试 125 MHz，必要时可尝试 100 MHz 或更低的工程诊断频率；NPU 独立使用 50 MHz 或更低合法配置。CPU150/175 MHz 改为阶段二性能恢复目标，原 175 MHz CPU 和 V1 继续冻结只读。
- `A:/PDS-D750-p125-c10-post64-20261028` 已按限时策略停止。最后 route 第 60 轮为未布线 20,624、过用 51,503；PDS 记录 `Flow-0189`/exit `-1`，属于主动终止后的中止，不是 Route PASS，也不宣称自然 Route FAIL。详细 SHA 和路径见 `evidence/C10_POST64_ROUTE_STOP_20261028.json`。
- 下一步不再等待或重复该 P&R：建立逐模块 DRM/LUTRAM 存储表，优先验证 NPU runtime/frontend、upper SPPF、feature、mirror 的存储生命周期复用/分块/流式方案；先做完整 74 算子 Golden 和快速综合，再对资源余量合理候选进行限时 P&R。
- 新候选保持 `ENABLE_NPU=1`、CPU Cache、DDR、Ethernet/HDMI、LCD/GT911、FreeRTOS/UART/SD；不以删算子、缩小模型、断开 DMA/DDR 或虚假约束换取收敛。阶段一需完成真实 P&R/多角 STA/bitstream 后才能上板，所有旧 V1/独立 CPU 结果不能代替新 SoC 验收。
- 发布门禁不变：只允许本地提交，用户现场验收前禁止 Push、main 合并、Tag/Release 和删分支。

## 2026-10-28 进展：full74 nominal 已完成

- 从固定上游提交 `e0e73dcae506f75264b8a3015470fbe2234d2b66` 的 Git 对象恢复完整 `sim/deps` 输入到独立目录 `A:/PDS-D750-c10-golden-inputs-20261028`；没有复制或修改当前 SoC 工作树。
- 使用 C10 的 109 项编译清单、真实输入、CPU firmware、shared DMA 行为模型和当前 52 份生产 RTL 做 fresh full74 nominal。74/74 checkpoint、63 个卷积、4 个检测均通过，`raw32/quant/activated=15097600`，`useful=4371456000`，`peak=1024`。
- DDR 事务 `AW/B/AR=18404/18404/42172`，校验字节 `17555200`，CPU 周期 `5329519`、hardware cycles `5328679`，与固定上游周期门槛一致。证据：`evidence/C10_FULL74_GOLDEN_20261028.json`。
- ModelSim MAC/DMA 和 Verilator MMIO/CDC 回归也已重新 PASS。full74 仍是 endpoint + shared DMA 行为模型资格；完整 SoC P&R、STA、bitstream、厂商 DDR/外设并发和实板均保持 PENDING。
- 逐模块 DRM/LUTRAM 归因已保存于 `evidence/C10_RESOURCE_INVENTORY_20261028.json` 和 `docs/C10_RESOURCE_INVENTORY_CN.md`。当前不修改上游 RTL；下一步只审计 runtime 权重页/context 生命周期，形成一个可回退的 phase-exclusive B-pool 复用候选，再做快速综合。

## 2026-10-28 进展：A-bank 映射架构筛选完成

- `feature640` 已淘汰：full74 通过，但综合为 DRM `411/415`、LUT `116749`，STA 构图出现 `Memory alloc failed`/`Program Error Out`，未进入 P&R。
- `post64` 已按限时策略停止：第 60 轮仍有 `20624` 条未布线、`51503` 条过用网络；保存的中止证据不视为 Route PASS/自然 FAIL。
- A-bank 4/8-bank Block RAM/LUTRAM 四象限均完成真实 PDS 模块综合；4/8-bank 结果相同。Block RAM 为 `32 DRM/0 LUTRAM/0 LUT`，全 LUTRAM 为 `0 DRM/18432 LUTRAM/26644 LUT/2304 FF`，四种 RTL 合同仿真均 PASS。
- 受控混合候选 `abank4_hybrid2`（bank 0/2 LUTRAM）仿真 PASS，综合为 `16 DRM/9216 LUTRAM/13318 LUT/1152 FF`。它只保留为下一轮 full74 + 快速整机综合候选，尚未修改正式 C10 顶层。
- NPU100 独立 PLL/FDC 快速综合完成，但 NPU100→CPU125 Setup WNS `-0.736 ns`、NPU100 同域 `-0.055 ns`，DRM 仍为 `410/415`；不进入 P&R，50 MHz 仅作 Bring-up 对照。
- 证据：`evidence/C10_ABANK_MAPPING_20261028.json`、`evidence/C10_NPU100_SYNTHESIS_20261028.json`、`docs/NPU100_CLOCK_RECOVERY_CN.md`。当前完整 SoC P&R、STA、bitstream、实板仍为 PENDING，发布门禁和不 Push 规则不变。

## 下一步

对 `abank4_hybrid2` 先做真实 full74 nominal 和快速整机综合；若 DRM/LUT 余量和功能证据均合格，再做有限 P&R。若混合方案没有物理收益，则回到 runtime weight/context 生命周期复用分析；不再重复全 LUTRAM、MAX_CANDIDATES 或 post64 Seed 实验。

## 2026-10-28 进展：abankhybrid2 Full74 与整机综合已定案

- `A:/PDS-D750-p125-c10-abankhybrid2-r2-20261028` 的 fresh Full74 已完成，`74/74` 算子、`63` 个卷积和 `4` 个检测全部通过；`DDR AW/B/AR=18404/18404/42172`、校验字节 `17555200`、CPU 周期 `5329519`、hardware cycles `5328679`。这只证明候选 C10 endpoint + shared-DMA 行为模型语义正确，不包含 P&R、STA、bitstream 或实板资格。
- 同一候选整机 PDS 综合实际耗时 `15m13s`，峰值内存 `11765 MB`，资源为 LUT `115420/159800`、LUTRAM `18740/39500`、FF `101929/319600`、DRM `408.5/415`、APM `569/740`。相对 CPU125/NPU50 基线仅释放 `1.5 DRM`，但增加约 `7800 LUT` 和 `5344 LUTRAM`，DRM 仍为 `98.43%`，没有形成可信布线余量。
- 决策：`abank4_hybrid2` **REJECT_FOR_PNR**，不进入完整布局布线。原始输入、Full74 结果、综合日志和 SHA256 已记录在 `evidence/C10_ABANK_HYBRID2_SOC_SYNTHESIS_20261028.json`；不修改正式 C10 顶层。

## 2026-10-28 进展：C10 软件合同审计

- `npu_service.c` 的 C10 ID `0x50313700`、状态读取 `0x004`、启动/OP0 握手命令 `0x008=1/2` 与 `p125_graph74_cpu_endpoint.sv` 一致，IRQ 清除和 EOI 路径也存在。
- 当前驱动没有写入 `submit_op(0x02c)`，没有配置 graph74 描述符、DDR Golden 缓冲或结果校验，最终日志明确为 `SOC_NPU_C10_HANDSHAKE_PASS golden_pending`。因此软件资格是 **PARTIAL_ADAPTATION_ONLY**，不能宣称完整 graph74 NPU 或整机实板 PASS。审计见 `evidence/C10_FIRMWARE_CONTRACT_AUDIT_20261028.json`。

## 当前真实决策

- 保护冻结 V1、CPU175 物理基线、main 和上游 C10；不 Push、不合并、不启动 P&R 低收益候选、不占用板卡。
- 不再投入 B-pool P4/P5、全 LUTRAM、MAX_CANDIDATES 或 post64 Seed 扫描。下一项最高收益任务是基于现有 C10 MMIO/共享 DMA 合同补齐 graph74 软件描述符和 DDR Golden 校验路径，再做同源定向仿真和整机快速综合；只有 DRM 有明显余量且时序路径可解释时才进入限时 P&R。

## 2026-10-28 进展：C10 graph74 SoC 软件合同已补齐

- 已把上游 `sim/latest_c10/firmware/graph74_main.c` 的真实启动序列移植到 `software/npu_service.c`：C10 ID/启动、OP0/OP1 握手、13 项 post 配置、`2..73` 全部 graph operation 提交与完成确认均已覆盖。
- 驱动现在使用与上游字节一致的 `software/graph74.h`（74 项描述符，SHA256 `4435043847c82e99ba7ee12b2a9fc4e647102a23a7924ef77ade07ab5fdfe294`），并检查 4 个检测头、post Golden 字段、总 useful products 和硬件周期。
- 新增 `tools/audit_c10_firmware_contract.py`，静态合同审计为 `STATIC_PASS_BUILD_PENDING`；RISC-V 源文件语法检查在 WSL `riscv64-unknown-elf-gcc` 下 PASS，GUI 准备脚本已验证会携带 `graph74.h`。
- 这仍不是固件二进制、完整 SoC 仿真、P&R/STA、bitstream 或实板 PASS。当前 `build`、同源 CPU/NPU/DDR 回归、真实 DMA Golden、板测均为 `PENDING`；本机 Windows 默认路径未发现 RISC-V 工具链，后续复用 WSL/远端现有工具链完成完整构建。
- 证据：`evidence/C10_FIRMWARE_CONTRACT_IMPLEMENTED_20261028.json`。保护 V1、CPU175、main 和上游 C10；不 Push、不合并 main、不启动新的长时间 P&R。

## 2026-10-28 最新架构审计：P0 资源归因与 P1 软件边界

- 新增 `tools/audit_c10_architecture.py` 和 `evidence/C10_ARCHITECTURE_DECISION_20261028.json`。审计把原始/`abankhybrid2` 的 PDS RAM 映射、graph74 生命周期、C10 phase/Fence RTL 和上游 testbench 保护条件合并到同一份证据；当前为 `ARCHITECTURE_SCREEN_ONLY`。
- A-bank 从约 `31` 个 DRM 等效降到 `16`，但整机后打包只从 `410` 降到 `408.5`。同时 `GTP_DRM36K_E1` 为 `398→396`、`GTP_DRM18K_E1` 为 `24→25`，LUT `107620→115420`，LUTRAM `13396→18740`。补偿来自 `shared_weight_pages` 的自动 LUTRAM 替代/重打包、`prefix01`、CPU DDR 存储和新增控制状态；层级行数是归因证据，不是可相加的物理容量。因此 `abankhybrid2` 仍为 `REJECT_FOR_PNR`。
- RTL 静态证明已覆盖：op1 阶段关闭 packet pool，phase 切换要求 `pool_empty`，prefix/chain producer 互斥，packet merge 的 128-word 分块和 Fence，frontend 两 context 的不重叠地址，以及 testbench 对 prefetch drain、B Fence、packet 顺序和 phase reset 的检查。进一步核对确认，权重页/packet phase-exclusive 复用已经存在于正式 `p125_graph74_frontend.sv` 的 `shared_weight_pages`，不能重复计作新收益；它解释了当前逻辑合同，但没有额外可宣称的整机 DRM 释放。
- 最大的独立生命周期对象是 op0 产生的 `0x01140100/1,638,400 B`，其次是多处 `819,200 B` 与 `512,000 B` feature/post 缓冲。第二候选是受 Fence/ACK 保护的 feature/SPPF DDR 分层 ping-pong，理论收益更大但会改变 reader/backpressure/DDR 带宽，暂不先做。
- `npu_service.c` 已完成 74 项描述符提交、post 配置、4 个检测结果和 useful-products 检查的静态合同；但新审计明确显示它还没有软件 DDR 输入/权重/Bias/Tensor 装载，也没有 Cache flush/invalidate 或 DMA 一致性 API。因此当前软件资格仍为 `MMIO_DESCRIPTOR_CONTRACT_ONLY`，距离真实 CPU/FreeRTOS/Cache/共享 DMA/DDR 推理 PASS 还差固件镜像构建、动态数据装载、同源 SoC 仿真和实板验证。
- 当前没有足够余量进入真实 P&R：`408.5/415` DRM（98.43%）且 LUT/LUTRAM 已上升。由于 B-pool phase 复用已在正式 RTL 中，下一项最高收益改造改为 feature/SPPF 的 DDR 分层与受控 ping-pong；它风险更高，必须先做生命周期/带宽证明、模块回归和快速整机综合。只有实测 DRM 形成明显余量、DDR 事务与 Golden 不变，才允许一次有停止条件的 P&R。继续不 Push、不合并 main、不占板卡。

## 2026-10-29 进展：固件构建与 feature window 协议原型

- **P0 固件构建：PASS（未上板）**。在 Ubuntu-A 使用 `riscv64-unknown-elf-gcc 13.2.0` 完成 C10 FreeRTOS 应用、DDR loader 和 `XSFWDDR1` bundle。应用 ELF `132,804 B`，loader `1,576 B`，bundle `134,412 B`；应用地址 `0x84300000`，任务私有区 `0x84200000..0x8420ffff`，视频帧缓冲 `0x80000000..0x83ffffff`，graph74 payload 合同区 `0x01140100..0x021fac00`，当前静态地址检查无重叠。完整 SHA 与复现入口见 `evidence/c10_firmware_build_20261029/C10_FIRMWARE_BUILD_RESULT.json` 和 `tools/build_c10_firmware_wsl.py`。
- 固件构建只证明 ELF/loader/bundle 可生成，**不等于真实 NPU 推理 PASS**：当前没有动态输入/权重/Bias/Tensor 装载器，也没有 Cache clean/invalidate API；同源 CPU→MMIO→C10→共享 DDR→Golden 联合仿真和实板仍为 PENDING。
- 已把固件阻塞量化：graph74 描述符覆盖 `0x01140100..0x021fac00`，跨度 `17,541,889 B`；当前 loader 每包仅 `1024 B`，并且地址检查只允许写应用区 `0x84300000..0x8433ffff`，不能写 C10 payload 区。golden 目录中的 `rgb.mem=3,276,800 B`、`feature.mem=13,926,400 B`、`pairs.mem=3,225,600 B`、model/reference 文件均未进入 bundle。证据：`evidence/C10_FIRMWARE_DDR_PAYLOAD_GAP_20261029.json`。这是真实的动态推理阻塞，不用固定 detection 结果冒充 PASS。
- **P1 feature window 模型：完成并淘汰大规模重构**。正式 `feature_storage_pool` 为 4 bank、每 bank `1920×128 bit`、1R1W 同步读；graph74 的最大 context1 需求正好为 `1920 words/bank`，无 spill 不能缩深度，也不能删 bank。单 slot spill 模型新增约 `13,115,786 B`（819,737 个 AXI128 beat）DDR 流量，无法释放 20 DRM；完全绕过片上窗口会增加约 `75,212,800 B` 读流量并改变共享 DDR 仲裁。因此候选在 RTL 前淘汰，证据为 `evidence/C10_FEATURE_STORAGE_MODEL_20261029.json`。
- 已完成隔离 `c10_feature_window_probe`，验证四 bank 1R1W 写/同步读、响应反压、Fence ACK、同址读写保护、非法 phase 和 reset；Verilator 5.020 输出 `C10_FEATURE_WINDOW_PROBE_PASS ...`。这只是协议原型，不接入正式 fabric，也没有产生整机资源、P&R 或 bitstream 资格；机器证据见 `evidence/C10_FEATURE_WINDOW_PROBE_20261029.json`。
- 当前实测整机资源仍为基线 `DRM 410/415`（`abank4_hybrid2` 已拒绝，`408.5/415` 也没有足够布线余量），因此不启动长时间 P&R。下一项最高收益动作是补齐真实 DDR payload loader、Cache 维护和同源联合仿真；随后只对有实测资源余量的结构候选做一次整机快速综合。

## 2026-10-29 进展：r4f 保留、r12e 完成 CPU 驱动 Full74 联合仿真

- r4f 已结束并保留原始失败证据；首个故障是旧观察器在 C10 尚未产生可见提交时触发 stall watchdog，不修改正式 SoC RTL、FreeRTOS 或 Golden。当前没有在途仿真/P&R；受保护的 CPU175 PDS 进程 PID `63304` 未终止。
- r4f 纳入的 machine timer/IRQ RTL 另有隔离 `SOC_IRQ_LEVEL_REARM_PASS` 单元证据（`evidence/soc_irq_level_unit_20261029_RESULT.json`）；它只证明 IRQ level/rearm 局部合同，不能替代完整 FreeRTOS/SoC 验证。
- r12d 的 `op=1 got=a5 expected=07` 已定位为验收器顺序错误：同一条 FreeRTOS `0x91000000` 报告中，`check_visible(0)` 在检查 op0 快照后清空了共享 `0x17000000` 量化窗口，随后 op1 检查只能读到毒值。r12e 仅在 SIM_ONLY 观察器中延后该清理，正式 C10 RTL、地址语义、固件和 Golden 未改。
- r12e 首先完成 `CPU74_OP_PASS op=0` 和 `op=1`，随后 `op=2..73` 全部通过；真实 CPU 指令执行、FreeRTOS timer/IRQ/Trap 保护、C10 MMIO 提交、共享 AXI DDR 读写和量化/激活检查均在同一仿真中执行。最终标记为 `PASS P125_CPU74`，`ops=74`、`conv=63`、`detections=4`、`raw32/quant/activated=15097600`。
- r12e 事务与周期：CPU `5337056` 周期、硬件 `5334889` 周期、DDR `AW/B/AR=18410/18410/43440`、校验激活字节 `17555200`、预处理字节 `7782400`、`useful_products=4371456000`。完整证据为 `evidence/c10_freertos_sim_only_20261029_r12e/RESULT_CONTINUED.json`，详细运行日志为 `run_cont.log`。
- 该 PASS 的范围严格是 `SIM_ONLY`：Golden 输入、模型和参考结果由仿真预加载，尚未证明板载 DDR payload 装载、Cache clean/invalidate、P&R/多角 STA、bitstream 或实板运行；因此 P2 的板载数据链路和 P3 仍为 `PENDING`。
- 下一步最高收益动作：补齐合法的 C10 DDR payload transport 与 Cache/DMA 一致性路径，并用同一输入哈希做定向验证；在资源仍为 `DRM 410/415` 前不启动长时间 P&R。r4b/r4c/r4d/r4e/r4f 及 r12d/r12e 关键日志均先保留，清理只针对白名单确认可重建的终结缓存。

## 2026-10-29 进展：r13 固件纳入 payload 合同并完成 CPU 驱动 Full74

- 新增 `soc_address_map.h/.vh` 的 C10 payload 常量，以及 `software/c10_payload.c/.h`。API 对 C10 offset、512 B 对齐、1 GiB NPU 窗口、CPU uncached alias、LBA 溢出和 SD 8-sector 分段进行边界检查，并调用既有 `sdio_read_to_ddr()`；本轮没有放宽 UART loader，也没有修改 RTL 地址翻译。
- 新建 `evidence/c10_firmware_build_20261029_r13`，Ubuntu-A `riscv64-unknown-elf-gcc 13.2.0` 构建 PASS：ELF `132,628 B`、loader `1,576 B`、XSFWDDR1 bundle `134,236 B`。应用 SHA256 为 `a502c605d9a8d68682eebeed750b73462ecb31afed65a434bc3711938c73b62c`，bundle SHA256 为 `8930fb1c8d9ff55b7de89f8f7e361ab60abde0a8af0167ac7103c78d2e95db67`。`dynamic_ddr_payload_loader` 仅标记为 `API_COMPILED_NOT_INVOKED`，不能当作板载装载 PASS。
- r13 首轮包装器在 op22 附近达到 240 s 限时；复用已编译 `obj/sim` 延长执行后，CPU 指令驱动的 `74/74`、`63` 卷积、`4` 检测通过。最终 CPU `5,338,240` 周期、硬件 `5,336,001` 周期，DDR `AW/B/AR=18,412/18,412/43,444`，raw/quant/activated 均 `15,097,600`，证据为 `evidence/c10_freertos_sim_only_20261029_r13/RESULT_CONTINUED.json`。资格仍严格为 `SIM_ONLY_PRELOAD`，输入和模型由仿真 plusargs/DDR model 预加载。
- r14 仅重建固件以确认 map header 条件定义修复了 `SOC_BOOT_LIMIT_ADDR` 重定义；ELF/app/bundle SHA 与 r13 相同，日志只剩既有 RWX LOAD segment 与 LTO 串行警告，没有未定义引用、重定位或链接错误。证据为 `evidence/c10_firmware_build_20261029_r14/C10_FIRMWARE_BUILD_RESULT.json`；未重复 r13 Full74。
- 当前资源仍为 `DRM 410/415`、LUT `107620`、LUTRAM `13396`，没有合格的整机资源余量，因此没有启动 P&R。r13 的 420 个 Verilator obj 文件共 `227,447,460 B`，已结束且可重建，但本轮删除请求被系统安全策略拦截，缓存保留并列入待清理清单；r4f/r12e、Golden、V1、CPU175 和唯一 PDS 证据未动。
- 下一步最高收益动作：把已编译的 SD payload API 接入明确的 FAT/LBA 文件装载流程，加入文件 SHA/CRC、成功/失败标记和 uncached fence，再做最小真实装载仿真；在板载 payload 通过前不生成 bitstream、不进入实板验收。

## 2026-10-29 进展：FatFs payload 装载 API 已链接进固件

- `c10_payload_load_file()` 已加入正式 C10 FreeRTOS 源码：通过 FatFs `f_open/f_read` 读取 sector-aligned dense 文件，目标固定为 CPU uncached shared alias；逐块执行 `fence iorw`，检查文件大小，计算 CRC32，读错、长度错或 CRC 错均返回失败。文件名、预期 CRC 和自动调用仍未配置，避免把缺少板载包误报为成功。
- `soc_npu_init()` 保留该函数入口并输出 `SOC_C10_PAYLOAD_API_READY`，防止 `--gc-sections` 丢弃代码。r16 Ubuntu-A 构建 PASS，ELF `133,420 B`、app SHA256 `9a7da51ee3ff857a38e195926d308ff85041f382cb2b92764acea68be04c7b6c`、bundle SHA256 `9c45d7c10d0f1c974ad9cc751159496a9d6d1c363a9ea0e0b2c72b3b5e687a36`；`nm` 确认 `c10_payload_load_file` 符号位于 `0x843098dc`。证据：`evidence/c10_firmware_build_20261029_r16/C10_FIRMWARE_BUILD_RESULT.json`。
- r16 仍是 `BUILD_PASS_NOT_BOARD_TESTED`；没有重复 r13 Full74，因为 r16 只增加未调用的装载代码和初始化标记，r13 的 Full74 证据不能升级为板载 payload PASS。下一步是生成真实 FAT 文件/LBA/CRC 清单并接入受控启动路径，再做最小装载联合仿真。

## 2026-10-29 进展：r17 固件与 CPU 指令驱动 Full74 回归

- r17 RISC-V FreeRTOS 构建继续通过：ELF `699868 B`，应用 `133420 B`，XSFWDDR1 bundle `135028 B`。应用 SHA256 为 `f052866013d5c45d0da453cde5da71743d0fffd17617e232fec835a99d52d250`，bundle SHA256 为 `e9fc91045e91b2e0bc20d78f31bf0c95ec805651d3f670486067be721e21128c`。构建证据：`evidence/c10_firmware_build_20261029_r17/C10_FIRMWARE_BUILD_RESULT.json`。
- 直接复用 r13 已编译的 `obj/sim`，只替换 r17 应用 preload，避免重复 Verilator 编译。修正一次路径拼接和一次 preload 地址错误后，r17 已从 CPU 指令入口启动，日志出现真实 `CPU_MMIO_READ/WRITE`，无意外 Trap。
- Full74 同源回归通过：`CPU74_OP_PASS op=0..73`、`ops=74`、`conv=63`、`detections=4`，CPU `5335458` 周期、硬件 `5333296` 周期，DDR `AW/B/AR=18406/18406/43447`，`verified_bytes=17555200`。证据：`evidence/c10_freertos_sim_only_20261029_r17_reuse_corrected/RESULT.json` 和 `run.log`。
- 该结果严格标记为 `PASS_SIM_ONLY_FULL74`：图像、模型和参考结果仍由仿真 plusargs/共享 DDR preload 提供；FatFs/SD 动态装载、板载 DDR、P&R/STA、bitstream 和实板均保持 `PENDING`，不能升级为实板推理 PASS。
- 本轮 payload staging 已生成 3 个连续文件的 LBA/CRC manifest（总 `80,160,768 B`、`19,571` 个 DMA 命令），证据为 `evidence/c10_ddr_payload_manifest_20261029_fat/FAT_PAYLOAD_MANIFEST.json`；尚未创建 FAT 镜像或执行 SD 控制器装载。
- 对 staging 实体文件做了独立复核：三份源文件 SHA256、长度、CRC32、8-sector LBA 对齐/连续性、C10 offset 与 CPU uncached alias 均 PASS，证据为 `evidence/c10_ddr_payload_manifest_20261029_fat/STAGING_VERIFY_RESULT.json`。首次复核因 CRC 初值实现不一致得到 FAIL，修正验证器为生成器约定的 `zlib.crc32(data)` 后重测 PASS；这不是 payload 数据修改。
- Ubuntu-A 当前没有 `mformat/mcopy/mkfs.fat`，因此尚未生成 FAT 镜像、挂载 FatFs 或执行 SD 控制器读回；该项仍为 `PENDING`。

## 2026-10-29 清理审计

- r2/r3/r4b/r4c/r4d/r4e/r4f 及相关诊断目录均已登记状态、日志 SHA 和复现入口；r4f、r13/r17 当前证据和所有 Golden 输入保留。保护的 CPU175 PDS 进程 PID `63304` 未终止。
- 本轮对白名单中的已终结、可重建 Verilator `obj` 做了安全清理：删除 `36` 个目录、释放 `8,174,680,657 B`（约 `7.613 GiB`）。原始日志、失败原因、RESULT、源码/输入 SHA、r4f、r13 和 r17 目录均保留；完整清单记录在 `evidence/EXPERIMENT_CLEANUP_REPORT_20261029.json`。

# 2026-10-29 快速资源收敛：Mirror止损，成对A物理Bank筛选

- Boot端口候选Full74于484.14秒通过：74/63/4、17,555,200字节Golden，CPU5335458/硬件5333296周期，DDR AW/B/AR18406/18406/43447，均与r17一致。仍为CPU/UI170、NPU100功能模型资格，不是目标物理时钟验收。唯一CPU125/NPU50整机快速综合已启动，仅替换`soc_boot_sram.v`，没有混入Mirror或成对A候选。
- 后续加强的低成本定向测试把部分写数据改为异值，并在真正写RAM的边沿同时提交I/D同址读；ModelSim/Verilator均PASS，149写/580读，确认原有旧值语义。保存两版TB原始SHA；未改RTL，不重复Full74。当前仅对正式64KiB/32bit配置给出资格；新RAM实例的Boot初始化必须在bitstream前重新核对。

- 成对A rev2 Full74于900.016秒达到预算退出，完整记录op0..45，op46 PASS行因缓冲在退出时被截断；没有Golden错误证据，也没有完整PASS。Linux仿真PID1165867已不存在。封存源码、编译对象和日志，不立即重跑，不进入整机综合。
- 转向真实综合网表显示的Boot SRAM端口复制：原64KiB逻辑容量因I侧AR/next读、D侧AR/next读及merge读被推断为5份16-DRM镜像。隔离候选仅合并互斥AR/next读地址，保留真正独立merge读和镜像写，不改容量、CPU Cache、MMIO、DDR流量及AXI延迟。
- Boot定向ModelSim/Verilator逐周期一致，148写/578读、11个merge与读并发周期、字节写、W先于AW、末地址、非法地址、反压和Reset均通过。模块PDS实测80→48 DRM、LUT454→360、LUTRAM18不变、FF267→198，耗时13.362/9.726秒。候选估算Fmax312.0125MHz，仅模块综合资格。正在运行唯一一次同源SIM_ONLY Full74，未通过前不做整机综合。
- 白名单清理已完成：694个可重建缓存文件，释放528,910,956字节。独立复核文件数量、字节求和与删除路径不存在均PASS；保留所有sim可执行文件、Mirror/paired当前候选、PDS物理数据库、r17、Golden、V1和CPU175。报告`evidence/EXPERIMENT_CLEANUP_REPORT_20261029_CAPACITY.json`。

- Mirror单槽原Full74在532.563秒内完成，74/63/4及17,555,200字节Golden通过。此前op48日志停顿来自stdio缓冲，未重启。其功能测试继承r13 CPU/UI170、NPU100，不能作为CPU125/NPU50资格。
- Mirror模块20→12 DRM、LUT2260→2083；唯一整机综合882.969秒完成：DRM410→408.5、LUT107620→105424、LUTRAM13396→12004、APM569。综合仍有真实时序违例，不是STA PASS，不进入Placement/Route。
- 实际VM实例枚举显示：mirror -8 DRM，被CPU +2、A-bank +1、shared-weight +2、RGB +1、fabric +0.5抵消，净-1.5。原始网表/ADF保留，逐实例证据见`evidence/C10_CAPACITY_PORTS_20261029/MIRROR_MAPPING_DELTA.json`。停止Mirror单独路线，不重复综合。
- 新方案把32个256×72虚拟A行真正合成16个512×72物理Bank，compact读写分两拍，native两行18bit配对；保留双Context、全部权重/Packet端口及完整算子。隔离原型PDS实测32→16 DRM，LUT849→1348，尚非整机收益。
- frontend首版定向测试定位到odd行在第二拍误用提前更新的carry；只改隔离生成器，将carry延后到odd-half边沿更新。rev2 ModelSim/Verilator同激励均PASS：28 commands、15136 accepted、5058 stalls、44797 cycles；实际frontend模块PDS正在筛选，未通过资源门禁不运行Full74。
- SD真实控制器512B→DMA→DDR模型成果冻结，本轮不扩展文件系统。不Push、不占板，不修改V1/CPU175/main/上游。

