# 历史快照：RC2三帧后、NPU实板授权前；不是当前目标或授权

2026-11-02：真实单帧最终门禁已通过，用户确认彩条可见；1317包/921600像素/1440分块/7200 AW与B、clean commit、全帧DDR CRC `1a0dabc3`及R0取数有同次原始证据。原始runner FAIL保留，修复仅限网络ID0与本地commit序号1独立的主机判据；7项离线回归通过。旧600帧/5760像素失败仍保留，不能宣称根因闭环或持续视频可靠性。

单帧成果已提交61c29c6/4c7f059，随后用户授权的三帧会话已PASS：同一位流重装一次，ID0/1/2分别提交到bank0/1/2，每帧921600像素全匹配，CRC为1a0dabc3/6144d529/56a4c0a3；clean commit及稳定R0读取各三次，错误增量0。58份远端文件SHA核对，串口/配置服务关闭，真实锁释放，授权已消耗。证据`../evidence/C10_RC2_VIDEO_THREE_FRAME_20261102/RESULT.json`。仅为ACK门控好帧，未验证持续10FPS、bank2→0回绕或故意丢包恢复。继续离线准备最小CPU→NPU真实权重数值Golden计算，再请求新板测授权；保持CPU125/NPU50，不重P&R/提频/增PE，不Push/Merge/Tag。下方均为历史。

## 历史：完整720p单帧收敛授权及离线准备

2026-11-02最新授权：诊断位流39f00f93...已获一次易失配置和一次完整720p发送许可。实时占用/真实字节锁及原硬件条件核对后直接执行冻结包，不重复基础健康测试。失败停止新的板卡写入并继续离线修复；下一镜像再上板需新许可。完整视频最终门禁不变，下方等待授权为历史状态。

最新授权覆盖下方历史“不执行EDA/会话结束”：从45498ee扩展至少1280×10真实包/FCS/1400B载荷定向测试，定位第9→10个640像素块及固定tready/溢出/abort契约。复现则最小修复并回归；未复现则继续唯一隔离诊断SoC综合、Seed5/decon1 Place/Route、Hold优化、双角STA、Boot INIT、153脚、同源SHA和独立位流。安全离线阶段连续执行，不重复基础健康/长模型/无依据Seed实验。

最终门禁：真实Ethernet1280×720完整帧→DDR正确→干净W0 commit→R0全帧→HDMI正确彩条。局部PASS和诊断交付均非整体完成。新诊断位流合格后请求明确易失配置授权；未获准不改板卡、不写Flash/SD，保护冻结RC2/V1/CPU175/队友与原证据，只本地提交。

当前实况：扩展1280×10正常/故障及两帧逐像素验证已PASS，无需重跑。诊断修复版在隔离`rc2_video_diag_r1/timing_repair_r1`完成100033/100033 Route、Hold优化、双角全部时序检查和HDMI27×4覆盖。CPU/NPU Slow Setup余量0.354/0.293ns，153脚/Boot身份匹配；独立位流SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`及3444B诊断固件已打包预检。独立DRC及完整外部I/O签核未证明。当前无运行EDA、无新编程授权；申请一次易失配置后，持真实锁等待链路就绪，仅发Frame ID=0的一帧完整720p并保留快照/冷DDR读回，再确认真实画面。先前输出隔离错误及三个中间ADF损失已明确归档，冻结资产不受影响；首个诊断失败报告保持。证据见`evidence/C10_RC2_VIDEO_CONVERGENCE_20261102/`及其`timing_repair_r1/RESULT.json`，不重开旧实验。

## 历史：45498ee诊断原型

同一RC2位流已显示用户照片确认的绿色诊断框；彩条经网络发送后仍黑屏，完整视频FAIL。只读DDR证明0号缓冲前5760像素正确、后续不完整，首次异常边界在部分W0写入到完整帧交付/R0扫描。当前并未读取到commit/FCS/overflow计数，不把假设写成根因。优先准备最小只读接收/admission/W0/BRESP/R0快照及故障定向验证；本轮不新综合/Place/Route或重编程，不重复发彩条/基础冒烟/长模型仿真。

该有界任务已完成诊断RTL及定向验证：真实1280×4包/FCS/admission/W0/AXI DDR/R0、连续两帧、丢包/坏CRC/溢出/abort恢复/BRESP错误，以及四域快照、超时和未知值拒绝均通过。仅隔离overlay和1940B构建固件，未改正式数据通路或现有位流；[一页结论及唯一下一次实现/板测计划](../evidence/C10_RC2_VIDEO_DIAG_20261102/SUMMARY_CN.md)。实板第一故障点仍须新诊断镜像实测，不因仿真PASS升级。当前无运行实验，计划不是自动EDA或上板授权。

成功/失败原件、SHA、脚本及范围见`../evidence/C10_RC2_HDMI_BOARD_20261102/RESULT.json`和`SUMMARY_CN.md`。当前会话结束，原RC2位流及绿色OSD保持，CPU2156B只读固件完成，COM7关闭、锁释放。只本地提交，保护所有冻结成果和队友；后续仍需真实视频完整帧，再推进SD/NPU实板，不恢复旧长期Goal。

## 历史：2026-11-02 V1健康检查与新RC2 UART/DDR实板通过

用户现场上电并要求按计划执行后，SSH/占用/串口身份和独立包SHA核验通过。冻结V1在真实排他锁下完成唯一PG2L200H识别、易失配置/DONE=1、真实UART及128KiB cached/uncached DDR、原NPU微测试，实测CPU约125.011MHz。V1退出0后，用户另行授权RC2易失配置及UART/DDR首测；新位流`fae3063e...`DONE=1，839B程序经原Boot下载运行，两种4KiB uncached DDR读回/CRC `48715463`PASS。新RC2首次实板资格成立，但范围仅限Boot/UART/4KiB DDR。

用户确认HDMI已接线，尚未确认显示器720p60锁定；无视频帧源，不能认定画框或HDMI完整功能PASS。未运行SD、Graph74、Camera或人脸模型实板验收；独立DRC/完整外部IO亦未升级。会话已结束，配置服务/串口关闭、字节锁释放，当前保留成功RC2诊断态，不自动回滚或追加新测试。

原始板卡32文件及全部传输/脚本SHA归档见`../evidence/C10_RC2_BOARD_SMOKE_20261102/`；凌晨空链失败、冻结V1/RC1/原RC2/CPU175及离线包均保留。下一项最直接任务为RC2生产视频/HDMI实板验证，再进入真实SD模型装载与NPU推理。本轮只收尾本地提交，不Push/Merge/Tag或追加EDA。

## 历史：2026-11-02 RC2独立SRAM位流与完整首测包已就绪

按最新授权完成纯本地准备，不恢复旧Goal，不再SSH/扫描/打开COM7，不重跑综合/Place/Route或长仿真。冻结HDMI修复ADF SHA `1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811`生成9,188,552B SRAM位流，SHA `fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d`；PDS退出0，只有Generate Bitstream。Boot/153脚/CPU125/NPU50及输入身份核对通过，原候选787个文件未变。13条继承Map诊断已处置，独立DRC未证明，外部IO和BOARD资格不升级。

独立交付包包含冻结V1与新RC2位流、qualified原runner、839B UART/DDR固件、SHA清单、日志/回滚入口及一页现场清单。全部文件/ZIP哈希、语法和7项离线安全检查PASS。入口、证据及限制见`../evidence/C10_RC2_OFFLINE_DELIVERY_20261102/SUMMARY_CN.md`及`RUNBOOK_CN.md`。今晚没有新增远端/板卡操作或删除。

下一项唯一现场节点：用户确认同一已验收板已安全上电，指示、JTAG及参考连接、J20/J24/附件状态安全且板卡已释放。随后执行已授权V1持锁单次扫描/易失配置及UART/DDR健康检查，任何异常立即停。V1通过后再单独请求RC2编程授权；不把旧V1或仿真PASS转给新RC2。不Push/Merge/Tag，不碰CPU175/V1/原物理数据库。

## 历史：2026-11-02 真实扫描失败，等待现场排除目标链路故障

用户已授权限定V1健康检查。SSH成功、真实字节锁取得，唯一一次`cfg_scan_chain`识别Cable II但无FPGA，`JtagServer-0306`退出1，按异常立即停止条件结束。没有配置/复位FPGA、没有打开UART或执行DDR；DONE未知。自己的配置服务停止、锁释放，未改写原配置，无需回滚。

现场目前无法确认原供电/J20/J24/附件状态。下一项唯一现场动作是检查目标板供电、JTAG连接/参考电压和原安全配置，不能把未知原因直接称为板卡未上电。排除前不重试，不再询问相同使用许可。证据见`../evidence/C10_V1_HEALTH_20261102/`。

RC2自己的Route及HDMI27端点资格完整保留，仍无位流/BOARD。用户要求V1通过后推进RC2合法性和同源位流，条件未满足，本轮不新开实现任务。不恢复旧Goal，不Push/Merge/Tag，不动CPU175/V1或队友进程。

## 历史：2026-11-02 恢复10/23实际验收流程

SSH显式历史私钥认证PASS，两次真实首字节锁均空闲并释放；无活动Pango下载器，最后保留PDS GUI、MCP及Quartus后台服务。队友read_banks8是离线综合且已结束，不作为占板阻塞。V1位流/loader/qualified runner远端SHA匹配10/23验收。

下一项唯一现场任务是一次不超过10分钟的V1易失JTAG/UART/DDR窗口：用户批准，现场确认同一已验收板、供电跳线附件未变且已释放。无需face模型/RGMII完整签核，不擅自扫JTAG/开COM7。RC2仍需工具最终合法性处置及同源位流，不能用V1代替。结论及命令见`../evidence/C10_REMOTE_BOARD_RECOVERY_20261102/`。不恢复旧Goal，不重跑P&R/长仿真。

## 历史：2026-11-01 USB资料核验与首测准备

以用户USB任务为准，不恢复历史Goal。V1.2手册/定位图及原例程支持676设计与128端口对照；客户版SCH仅三页连接器电路，不是完整BOM。E/F实装及完整PCB偏斜尚不能由字符串确定。现场唯一资料请求收敛到CORE/BASE修订、PHY/DDR顶标及J20/J24/附件电压确认，不再索要通用接口手册。

HDMI修复版本自身Route/27端点双角资格保留，原RC1/RC2不变。新增原Boot→真实UART下载839B→CPU两遍4KiB DDR/CRC组件PASS，未板测。远端队友PDS任务仍在，JTAG/供电/921600通信未确认。旧冻结V1可在许可维护窗口先健康检查；新RC2还需现场身份/VADJ确认、最终合法性处置及同源位流。不因未签RGMII或缺face模型阻塞这一级。只本地提交，不Push/Merge/Tag/占板。

当前结论及命令：`../evidence/C10_BOARD_USB_20261101/SUMMARY_CN.md`、`FIRST_TEST_CN.md`。下方均为历史。

## 历史：2026-10-31 首次受控上板准备

最新用户指令优先SSH只读设备/占用/冻结产物核验，以及RC2真实HDMI采样时序；不恢复历史Goal，不重跑联合长仿真或NPU架构实验。远端SSH、COM7/FTDI与冻结V1二进制已核对；JTAG/供电/串口现场通信及占用者许可尚未确认，禁止编程、复位或打开UART。

原RC2同相HDMI的实际采样事件已取得27端点×Slow/Fast Setup/Hold完整诊断，Hold最差−2.102/−1.692ns。唯一隔离`rc2_hdmi_centered_r1`实际反相输出时钟，保持OSD正沿和原IO数值合同；两工具各两幅完整720p采样/画框通过，同相负向被拒绝。自己的综合/Boot INIT/Seed5 Place/Route96337条全通/双角STA完成：55603LUT、48335FF、241.5DRM、156APM；HDMI四组各27端点全部覆盖，Slow Setup/Hold+5.549/+3.117ns、Fast+5.146/+4.591ns。独立SRAM小程序也通过真实CPU/UART/DDR短测，未执行板载下载。KEEP修复版本，保留原RC1/RC2；不再重P&R。未生成bitstream：最终合法性检查处置、实际板卡/DDR兼容性和外部IO正式签核仍分级PENDING。实际编程及任何占板操作仍需用户和占用者许可；优先冻结V1健康检查，不将其PASS迁移给RC2。结论见`../evidence/C10_RC2_BOARD_READINESS_20261031/SUMMARY_CN.md`。

## 历史：2026-10-31 真实视频DDR与检测框连接

本轮授权替代已结束的统一RC冲刺，不恢复长期Goal。保留RC1 Route/双角内部资格和SD超时终态；不重跑全量SD仿真。优先在隔离工程实现视频32bit像素→NPU RGB语义、完成帧租约/跨域ACK及真实post→显示边界OSD。定向像素/协议与模块映射合格后才建立独立RC2综合/必要P&R，RC1不覆盖。外部IO/DRC及最终face模型继续如实标为阻塞；不操作板卡。

最新终态：RC2自己的Route/内部已报告双角检查、同次真实CPU/W0/NPU/post/R0/HDMI三帧及连续控制固件通过；第四次start等待新帧租约。静态权重SIM_ONLY，不能继承独立SD装载资格。同源交付核验及板级约束自主调查已完成本轮收集：HDMI真实同相与FDC反相冲突，实际相位只读STA缺全部27端点，覆盖FAIL；RGMII TX缺输出合同，真实PCB与独立DRC未闭合。保留RC1/RC2原件，无新P&R或正式bitstream。下一项先在隔离约束副本修正HDMI clock/clock-group加载并取得27端点双角覆盖，不恢复旧Goal。

## 历史已结束：2026-10-31 同源统一候选交付收敛

最新附件9c55f8f5覆盖下方旧“仅IO优先”：在独立`vision_closure_r1/unified_rc1`整合正确TXD、IRQ/CDC和已验证rearm，复用哈希一致的CPU双帧资格，补定向验证后完成本候选综合、Boot INIT审计、Seed5/decon1 Place、Route、Hold优化及双角STA。同步有界补外部IO/DRC证据；随后推进同次FreeRTOS/SD全模型→Full74。旧Route不签核新rearm；应用入口CPU仿真不等于Boot执行PASS。预算4–6小时，不重开架构筛选、不上板、不发布。

本轮有界冲刺已收尾，保留统一RC：54726LUT/47281FF/241.5DRM/156APM，95112网络全部布通，显式mapped约束入口的双角已报告检查零失败；外部IO/独立DRC仍阻塞bitstream。真实Boot从PC0x2000到UART前缀通过，但不等于Boot装载新应用。功能源码与真实CPU双帧资格逐份核对；原图数值Golden、零图仅metamorphic。

唯一同次FreeRTOS全模型SD→Full74执行按10800秒上限结束，退出124：最后样本初始化68629540/72378368B，PC0x84308190在真实scratch逐字清零循环，DDR持续推进、0算子；未到完整CRC/READY，不是联合PASS，也未证明算术错误。未重启、未放宽ZERO/CRC或断言。终态、ELF诊断及592项SHA见`C10_UNIFIED_RC_20261031/DELIVERY.json`。共享obj/全部证据保留，本轮清理0文件/0B，无研发重任务残留，CPU175 GUI63304保护。

下一项交付优先闭合统一RC的外部IO合同与独立DRC/最终STA，再形成bitstream候选；不重开架构或盲目P&R。Camera视频L1一致性已有真实陈旧反例及隔离FreeRTOS驱逐组件验证，仍缺生产帧租约、全帧成本、RC集成与结果到HDMI；最终face模型和BOARD未通过。完整一页结论见`../evidence/C10_UNIFIED_RC_20261031/SUMMARY_CN.md`。下方所有旧范围保持历史身份。

## 历史授权：已布通 native SoC 的 STA 与真实 CPU 执行闭环

最新附件 a3e937be 授权4–6小时连续冲刺。冻结 d3a2b9f 的原始Route数据库和输入；先核查CDC、DDR PHY和IO时序，在隔离副本验证合法约束，定向验证必要RTL修复，再决定合并后的一次重实现。同步推进真实D750/FreeRTOS→native MMIO/IRQ→实际op0→Graph74。仅在实际需要时升级同次SD全量装载；不重复已完成长实验或架构搜索。新RTL不得继承旧Route/STA，全部资格分别记录。下方多候选授权与结束状态为历史。

本轮里程碑：注册IRQ和正确TXD板脚各完成必要独立重实现；当前54391LUT/46859FF/241.5DRM/156APM的正确管脚版本Route PASS，显式约束下双角全部已报告检查无违例，外部IO/DRC尚未签核。真实FreeRTOS单帧Full74、SD片段→op0/op1及故障拒绝、同输入双帧Golden和原图/零图双帧metamorphic均通过，资格分开。新的rearm RTL尚无物理资格，同次全SD模型→Full74和真实Camera/HDMI/BOARD仍未完成。下一项只优先闭合真实外部IO时序合同，不能借新架构或重复长实验绕过。当前证据`../evidence/C10_VISION_CLOSURE_20261030/SUMMARY_CN.md`。

## 历史任务：有界多候选模块筛选，择优推进图级与整机

本轮有界收敛已完成：四候选筛选→原始Camera/native DMA新74/63/4→完整SoC综合/正确INIT→唯一同Seed Place→唯一Route。整机54716LUT/47977FF/241.5DRM/156APM/5501LUTRAM，141份非NPU源/约束SHA保持。Place最坏297.40→256.56%，超100/200窗口82/21→35/6，线长-69.76%。实际Route307.672秒完成，0未布线、0重叠节点，原物理参照不动。KEEP专用行复用架构；全局STA未签核，慢角Setup WNS/TNS=-0.978/-5.910ns、最差快角Hold=-0.896ns，需逐端点解决CDC、DDR PHY及IO合同。CPU/NPU同域Setup最差+0.446/+1.186ns、Hold最小+0.014/+0.013ns。当前不追加Route/Place、无bitstream/上板。下一项最高优先级为本候选的CDC/DDR/IO时序签核，随后才推进新固件执行和同次SD全图。32.566571M周期为独占DDR模型，不是板级吞吐；同次SD推理/连续帧及最终face模型均待验证。证据`../evidence/C10_VISION_NATIVE_20261030`。

最新附件授权4–6小时架构收敛，替代旧唯一候选及150APM单指标筛选。复用r1冻结fixture，以独立快照比较输出单读端口、递推AGU及局部Tile宽度，先两工具数值/协议再真实PDS；按资源、吞吐、DDR与验证成本筛选，不凑候选数。保留最多2–3项进入图级/整机，合格后最多1–2次同Seed Place；仅一个全部门禁通过的新候选允许45–60分钟限时Route。不重跑完整SD装载或旧REJECT方案，正式RTL和冻结资产不变。

## 上轮结论：行复用已获RTL证据，r1实现不进入整机

唯一隔离原型`experiments/vision_rowtile`已完成真实层边界回放：ModelSim厂商APM与Verilator的11例、周期/事务/CRC一致，独立RAW/Quant/Activation检查52480项，包含12行环形复用、K27/32/288/2304、边界、反压、复位及三项负向。一次模块PDS实测LUT11366、FF3354、DRM61.5、APM163、LUTRAM0，50MHz综合Setup+0.684ns。163APM超过预先声明150上限，明确REJECT_R1_FOR_SOC_INTEGRATION；保留行复用方向，不追加综合/Full74/Place/Route。

下一项仅针对真实网表定位到的35个非MAC APM及RAM地址关键路径：用逐层生成的静态步进/偏移替代运行时几何乘法，保持已验证数据通路与Golden。之后才复核模块映射，不能直接继承整图资格。推荐320 YOLOv8n person方向先复用现有80类权重；新尺寸Golden、布局、校准和精度均待验证，最终人脸checkpoint仍未取得。原640模型继续作参考。详情见`../evidence/C10_VISION_ROWTILE_20261030/SUMMARY_CN.md`。

原SoC仍为CPU125/NPU50、NPU=1、DRM392.5/APM569、Place297.40%，没有新的整机PPA或Route/STA/bitstream/BOARD资格。K Replay及全部被否决候选不重试。完整CPU/FatFs/SD/DDR装载和动态Full74属于两个独立通过项，同次装载后Full74仍未完成。下方旧范围仅为历史。

### 已结束的 K Replay 有限任务

用户已取消开放式长期 Goal。只接续现有候选：保留 r2 Full74 最终覆盖失败，复用 r3 编译产物完成唯一一次补充 Full74；功能合格后一次整机综合及一次同 Seed5/decon1 Place。明确 KEEP_FOR_ROUTE 或 REJECT 后结束，本轮不运行 Route、不追加候选、不重复完整模型装载。下方旧执行范围与 Route 授权不再适用于本轮。

首因已观察：r2 region1 low/high=720/720、reads=2880、holds=24401、checks=27281、overlap=0；tile41 读空至 tile42 首写相隔393个 NPU 周期。原并发覆盖用于验证配对 RAM 同时读写，并非要求每种调度自然重叠。r3 仅在仿真下游施加有界合法背压，前缀得到 overlap=31，所有原端口/数值/并发断言保留；不将前缀 PASS 当作 Full74 PASS。

### 上一阶段历史记录

2026-10-30全量正常装载已通过：CPU125执行生产c10_payload分区入口、真实FatFs/SD控制器及共享DMA，实际SD传输18,342,912B、CPU清零54,035,456B、uncached读回18,094,592word；三分区CRC、72,378,368B逐地址比较及guard全部通过，9036.968秒。DUT DDR从A5开始，无预加载或低地址混叠。证据`../evidence/C10_FULL_MODEL_CPU_SD_20261030/SUMMARY_CN.md`。这只获得BAREMETAL/RTL_DDR_MODEL资格，完整FreeRTOS→SD→C10 Full74与BOARD仍PENDING。

已结束的完整K重放保留现有A/B Bank，通过两个物理Tile依次执行四个逻辑Tile；模块PDS及两工具定向通过，但最终Full74超时，未取得整机/Place资格，交付候选REJECT。正式RTL不替换、不再重跑、不由FF/APM推导物理改善。部署空洞不与实际Tensor区混淆，首次初始化保持全量实际ZERO。入口`../evidence/C10_K_REPLAY_SCREEN_20261030/SUMMARY_CN.md`。

最新正式地址DATA/ZERO窗口已通过并提交392885f：CPU125/FatFs/SD/共享DMA在0x04000000展开133632B，实际清零130560B并CPU全量读回CRC；BRESP及ZERO破坏均拒绝。生产npu_service随后接入权重/Camera/scratch固定分区，使用同一c10_payload入口；全72.38MB实际FatFs宿主生命周期/负向及新142484B FreeRTOS构建通过，仍不是整模型CPU/SD或新镜像Full74。见`../evidence/C10_MODEL_LIFECYCLE_20261030/SUMMARY_CN.md`。后续补全量实际软件执行与正式两帧所有权，保持endpoint one-shot边界，不省略真实初始化、不重跑旧PASS或被拒物理方案。

真实CPU125/FatFs/SD现在也通过完整18,342,912B MODEL.SEG的权重/尾部两个4KiB窗口、跨簇与EOF及BRESP/CRC负向。卡模型CMD18/CMD12旧块取消错误已定位并修复，生产RTL及加载固件不改；证据`../evidence/C10_NATIVE_MODEL_CARD_20261030/SUMMARY_CN.md`。这只增加RTL_DDR_MODEL窗口资格，不是完整72MB装载；54,035,456B ZERO仍需真实初始化和读回。复用现有c10_payload及编译缓存，不重复旧Full74或被拒物理方案。

原图/零图CPU/FreeRTOS Full74已通过SIM_ONLY输入响应验证：原图保留独立数值Golden，零图没有独立数值Golden。生产c10_payload分段全模型在真实FatFs宿主及RISC-V构建中通过；新增CPU125执行真实FatFs/SD引脚/共享DMA的1536字节首层DATA/ZERO装载后，实际C10 op0全量Golden和CPU输出CRC通过；BRESP/ZERO破坏均阻止启动。仅裸机/局部载入，其余模型及Camera预加载，不能合成为整模型FreeRTOS SD PASS。实际endpoint两代op0/op1也已通过Golden及静态权重保持；仅验证专用supervisor，非正式重入API。正式endpoint仍one-shot；完整两帧FreeRTOS、scratch所有权与整模型SD装载/实板资格待验证，不重复已通过测试。

serial-retirement及两行APM反馈Folding均已物理REJECT，不重试。Folding新Full74全部原断言通过，整机LUT113698/FF124171/DRM392.5/LUTRAM9521/APM313、正确Boot INIT通过，但唯一Seed5/decon1 Place646.922秒后最坏297.40→491.58%、线长+10.9085%、超100窗口82→87；CPU/NPU同域Setup及CPU→DDR Hold部分恶化，并新增复位Removal粗估违例。不Route，正式RTL未替换。继续冻结fanout128物理参照，优先补整模型真实SD/FreeRTOS与正式重入/Camera所有权；后续架构须减少累加状态及互连代价，不能重复靠减APM或FF选型。证据见`../evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md`。

## 最新覆盖：完整模型装载、动态结果与物理收敛

依据用户本轮附件，先将已有c10_payload装载器接入真实应用，校验全部输入/权重/常量的地址、CRC及所有权，分离GOLDEN_TEST与INFERENCE_RUN，推进CPU→装载→C10→真实后处理输出。并行开展轻量Compute Tile/累加状态/带宽模型，最多一个隔离RTL候选。旧SIM_ONLY或V1资格不能继承为实板推理。

通过模块功能、模块综合、新Full74、整机综合后才做一次同Seed Place；明显物理收益成立时，本轮新增最多一次45–60分钟Route授权，覆盖下方旧禁令。探索DRM≤385，保护CPU125/NPU50与完整外设，不扫Seed、不重试两项已拒绝候选。后续才恢复CPU150/175和NPU100。不Push、不合并main、不Tag、不占板。

## 最新执行范围：DMA候选止损，转计算区通信与宏密度

Operand Groups以1d5942d收尾并REJECT。本轮唯一one-hot DMA写owner原型定向协议PASS，但实际SoC配置模块DRM25不变、LUT+146、FF+21、Setup略退，已REJECT；不运行新Full74、整机综合、Place或Route。正式RTL未改。结果见`evidence/C10_DMA_OWNER_20261029/SUMMARY_CN.md`。

DMA真实FIFO→mux及writer→CDC连线较局部，尚不能证明它是首要阻塞。下一项优先对计算输入分发和APM/DRM局部密度建立有约束Tile分时模型，核实累加状态、端口、重读流量与吞吐；不得再盲目增加Operand副本或直接砍半PE。后续仍按模块功能/故障注入→模块综合→新Full74→一次整机综合→同Seed5/decon1一次Place推进，无前级净收益即止损。当前无新Route授权，不Push、不合并main、不上板。以下为历史执行点，当前以本节为准。

## 当前执行点：Operand Groups撤下，聚焦共享DMA互连

CPU125/NPU50、ENABLE_NPU=1、完整74算子及全部原外设不变。Operand Groups唯一Seed5/decon1 Place已完成，全局最坏拥塞297.40%→460.32%、估计线长2499214→2658536；撤下该隔离候选，保留Full74/资源/原始物理证据。正式RTL未替换，继续以fanout128作为现有较优物理参照，原正确Boot INIT的392.5 DRM基线保持冻结。

下方旧Route授权已执行完毕，不是新的许可。共享DMA写选择的唯一候选现已完成并否证。最短交付顺序为：改善计算区通信/宏聚集→同源功能/资源及一次Place资格→获准的受控Route→真实多角STA/CDC/IO→同源bitstream→授权板测。真实SD/FreeRTOS完整payload与摄像头预处理/检测框路径仍须补齐，不能用SIM_ONLY替代。

## 2026-10-29 历史执行要求（本轮已完成，非新增授权）

最新授权：先完成CPU指令→生产SD驱动→真实SD控制器→共享DMA/DDR模型→CPU uncached CRC的512B正常、BRESP、破坏数据测试；严格记录退出码与FAIL。随后对正确INIT的fanout128已Place候选做一次40分钟上限诊断Route，不再以20%拥塞改善作为绝对禁令。不重跑综合/Place，不扫Seed；连续两段10分钟改善不足1%且未布线>1000或不可恢复错误时原生停止，保存中止证据。结合真实Router选择唯一结构改造；不Push、不占板。

本轮先基于现有网表/placed ADF证明Window11/1/27具体互连瓶颈，再评估Compute Folding的状态、端口和周期代价；最多一个隔离候选，执行模块验证→模块PDS→新Full74→整机综合→同Seed单次Place门禁。没有可信收益不进入EDA，改补SD payload功能闭环；保护正确INIT基线，不重复已有布局参数或扇出扫描。

N34513局部优化已完成唯一物理对照：整机392.5 DRM不变，217个shadow CE驱动、每路最多128负载；最坏拥塞降低12.1885%至297.40%，超限窗口66→82。未过预设门槛，不Route、不再重复布局参数实验；原正确INIT基线及候选证据保留。下一次行动先使用已有网表与物理报告核查共享DMA/compute/chain_writer热点，不能未经连线归因继续重型布局。

最新收敛点：保留正确Boot INIT、DRM392.5/415基线；decongestion1→3已使拥塞338.68%恶化到372.74%，淘汰且不Route。当前只针对实测`N34513`约27729负载的compute快照控制网做物理归因和局部优化，禁止继续无证据布局试探。

保持 CPU125/NPU50、完整74算子和原 CPU Cache/外设。优先删除实际独立 RAM Bank，允许明确测量的 NPU 吞吐代价。首轮探索目标为整机 DRM≤395/415，之后依据 Placement 的 DRM/APM占位、拥塞和时序决定是否运行有停止条件的 Route。

实验顺序：模块功能 → 模块 PDS 综合 → Full74 → 一次整机快速综合 → Placement → Route。先综合淘汰零物理收益候选；同时最多一个高负载任务。Full74上限900秒，无进展时保全诊断后有序停止，不无限续跑。A单Stripe（102 DRM不变）正式淘汰，禁止重复已拒绝方案。

冻结512B真实SD控制器到DDR模型闭环；不扩展文件系统细节。继续保护r17、V1、CPU175、main及上游C10，只本地提交，不Push、不合并、不Tag、不占板。以下V1封存及旧频率规则为历史记录，当前研发以本节与AGENTS为准。

## 2026-10-28 当前目标：接入优化 P125 C10 NPU

用户已明确授权接入 `https://github.com/dogson50/p125-npu-yolov8-d750`。以下新目标覆盖下文已完成的 V1 封存阶段限制。

1. 保护冻结 V1 分支 `feat/d750-soc125-host-yunet-v1`（`4ba248f`）、验收二进制和原 CPU175 物理基线，不修改 main。
2. 在现有工作树的 `feat/d750-soc-p125-c10-integration` 开发；不复制完整工程。正式上游固定为 `e0e73dcae506f75264b8a3015470fbe2234d2b66` / `c10_geometry_precompute`，精确采用49份生产RTL及配套ROM，不混入ARCH67或独立候选。
3. 首轮维持 CPU125/NPU50、CPU Cache 与完整外设。核对 MMIO、IRQ、NW/NR、共享DMA、DDR地址和Fence、CDC/复位、ROM及Boot。确认旧PF26接口/固件差异，必须适配而非仅替换文件。
4. 上游已有同源完整74正常档Golden与综合时序，但压力档、P&R、整机及实板仍未验收。新SoC从PENDING开始，完成相关ModelSim回归、真实资源分析、P&R/多角STA，合格后再生成bitstream、共享锁易失JTAG和实板验证。
5. 复用B044视频、LCD/GT911和既有CPU/DDR；保留一个物理DMA owner。不得删功能、伪造异步时序豁免或将主机YuNet冒充NPU推理。
6. 新版需重新通过 CPU/DDR/CoreMark、NPU真实计算及Golden、视频/触摸并发和用户现场验收。本轮只授权本地研发与提交，禁止Push/main合并/Tag/Release/删历史分支。

## 已完成的 V1 封存阶段记录

更新：2026-10-23。以下内容为历史阶段记录，不是当前开发禁令。

## 已验收版本

CPU125/NPU50、`ENABLE_NPU=1`、Scratchpad4×128、CPU Cache 未削减、R0 UDP 诊断回传关闭。CPU 实测125.010987 MHz，Performance 5.390546746 CoreMark/MHz、673.877571 CoreMark/s。Windows YuNet 检测/画框，经 B044 Ethernet→FPGA DDR→物理 HDMI 显示；FPGA NPU 另行执行真实计算及 Golden。

用户已回复“HDMI 实时画面和人脸框正常，继续现场检查触摸”，随后对触摸切页、动态框跟随/离开/重入和连续稳定性回复“以上功能均正常”。原始记录保留于设计 evidence 的 `USER_FIELD_CHECK_20261023.json`。`bc651eec2a025d032d32694437caea03b991dbbf` 是已冻结验收提交。

## 本轮授权与顺序

1. 在现有工作树 `A:\PDS-D750-175-camera-touch` 封存源码、固件、PLL/FDC、最终 ADF、sbit、参数、SHA256 与现场证据。
2. 使用独立分支 `feat/d750-soc125-host-yunet-v1`，完成交接元数据、中文 README、恢复工具及本地复现检查；不复制工程。
3. 仅正常 Push V1，核对远端 SHA。main 不变，不创建 Tag/Release，不 force push。
4. 审计独有提交、可恢复性、工作树占用与队友依赖。完全被 V1 覆盖且已保全的原 integration 分支可以删除；不明依赖/独有成果/受保护分支保留并列出。
5. 白名单清理可重建 ModelSim/PDS 缓存、重复临时项目；必要输入、失败原因和关键证据先归档并校验。保护历史 verified、原175 MHz物理成果与队友项目。
6. 记录最终远端分支、工作树、归档路径/哈希、删除清单、释放字节和待人工决定项目。

用户已明确允许停止远端演示供队友用板。演示已通过 STOP 流程退出、共享锁释放；保留运行目录，不重新抢占板卡。

## 禁止事项

不修改主仓库 `A:\PDS-board-verified-designs` main，不删除他人在用分支、未归档独有成果、受保护历史基线。不使用 `git clean -fdx`、`git reset --hard`、force push 或未经审计的批量删除。不修改验收 RTL/PLL/FDC/固件/bitstream。不得把主机 YuNet 宣传为 FPGA NPU 人脸识别。

历史参考：`A:\PDS-D750-lab-20261020\real175-seed2-decon0-route-h20-10` 及 `A:\PDS-D750-CPU-work\experiments\d750-baseline-20261019\evidence\fmax_20261020` 必须保留。

## 完成标准

V1 远端分支正常上传并核验，验收二进制哈希不变，交接检查通过；安全清理真实执行且可恢复；报告少量暂留项目。main 不合并，V2 不启动。下一轮功能更新需新的验收与上传授权。
# 2026-10-28 最新覆盖：功能优先，性能后恢复

阶段一的最高优先级是获得功能真实、资源合法、时序通过并可上板运行的完整 C10 SoC。CPU 首先尝试 **125 MHz**，必要时可尝试 **100 MHz 或更低的诊断频率**；NPU 时钟独立使用 50 MHz 或更低的合法配置。100 MHz 及以下只能作为工程验证候选，不能冒充高性能定版。CPU150/175 MHz 改为阶段二的性能恢复目标，原 175 MHz CPU 物理成果继续只读保留。

接下来的顺序是：先完成资源归因和完整 graph74 语义/Golden 验证，再以资源余量合理的候选运行限时 P&R、完整多角 STA、bitstream 和实板。任何存储复用、RAM 重映射、缓冲分时或物理约束都必须单变量、可回退并经 RTL/Golden/资源/P&R 验证。高拥塞 P&R 在保全日志、输入、约束和哈希后可以有序停止，不得把中途结果冒充 Route/STA PASS。

阶段一必须保持 `ENABLE_NPU=1`、CPU Cache、DDR、Ethernet/HDMI、LCD/GT911、FreeRTOS/UART/SD 和完整 74 算子语义；不得通过删功能、缩小合法输入、断开真实 DMA/DDR、虚假 false path/multicycle 或未约束路径取得假 PASS。V1、main、原 175 MHz CPU 物理基线及上游 C10 源码不得修改，当前分支在现场验收前禁止 Push、合并 main、Tag/Release 和删分支。

## 2026-10-28 最新执行覆盖：停止低收益 P&R，先做功能和资源闭环

本节覆盖此前“CPU 最低 150 MHz”和“必须等待每次 P&R 自然结束”的规则。阶段一先取得真实可运行的完整 C10 SoC：CPU 首选 125 MHz，必要时允许 100 MHz 或更低的工程诊断频率；NPU 独立为 50 MHz 或更低合法配置。低于 150 MHz 的结果只能标为功能/诊断候选，CPU150/175 MHz 放到整机功能通过后的性能恢复阶段。

当前 post64 已在保全日志、输入、约束和 SHA256 后有序停止，不能继续消耗时间等待自然失败。下一步优先建立 DRM/LUTRAM 分模块清单，完成完整 graph74 Golden 语义验证，再对资源有明显余量的单变量存储复用/分块候选做快速综合；只有候选通过资源筛选才进入限时 P&R、STA、bitstream 和实板。

完整功能合同不变：`ENABLE_NPU=1`、CPU Cache、DDR、Ethernet/HDMI、LCD/GT911、FreeRTOS/UART/SD、真实 DMA/DDR 和完整 74 算子语义必须保留。新版本所有等级（RTL、综合、P&R、STA、bitstream、实板）分别记录，V1/独立 CPU/上游仿真不能代替新 SoC 验收。用户现场验收前禁止 Push、main 合并、Tag/Release 和删除分支。

