# D750 当前生效规则

## 2026-11-02 当前：完整Graph74单帧实板已PASS，三帧基线冻结

- 诊断位流39f00f93...已按授权配置一次，真实完整720p单帧的1317包、921600像素、1440分块、7200 AW/B、clean commit、DDR逐像素/CRC及R0取数均通过；用户确认彩条可见。证据`evidence/C10_RC2_VIDEO_BOARD_20261102/`。
- 原始runner FAIL/退出1保持：网络Frame ID0与本地commit序号1独立，原判据混淆，已仅修复主机判据并通过7项离线回归；旧600帧/5760像素失败的历史根因未证明，不升级持续视频资格。
- 单帧成果已提交61c29c6/4c7f059。本次另获授权的三帧已PASS：同一39f00f93...重装一次，3032B只读固件，网络ID0/1/2、本地序号1/2/3、bank0/1/2全帧像素/CRC/commit/R0检查正确，故障增量0。证据`evidence/C10_RC2_VIDEO_THREE_FRAME_20261102/`，58份远端文件SHA核对。会话授权已消耗，串口/配置服务关闭，真实锁释放；下一板测须新授权。不含持续10FPS、bank2→0回绕或故意丢包实板资格，不重P&R、不写Flash/SD。
- 真实CPU→NPU op0/op1已PASS：162201600次MAC，2457600B全部输出逐字节Golden一致，3675293个NPU计数周期（含预处理），权重/预处理CRC及IRQ领取清除通过；证据`evidence/C10_RC2_NPU_PREFIX_BOARD_20261102/board_r2/`。首次主机网卡查询超时、零输入/零NPU启动的FAIL独立保存在board_r1。两次授权已消耗，不重复prefix或视频。保持CPU125/NPU50，不提频、不增PE、不改架构、不重P&R、不Push/Merge/Tag。
- 完整Graph74另获单次授权并实板PASS：CPU加载3169088B真实权重/Bias、4367段读回CRC正确，真实CAM0/W0输入，74层CRC全部一致、六个检测头1209600B逐字节一致，4371456000次MAC及实际后处理零检测与彩条Golden一致。证据`evidence/C10_RC2_NPU_FULL74_BOARD_20261102/board_r1/`，49份远端文件SHA核对。36505911活动周期不是生产FPS；不授予SD/face/连续rearm/非零框资格。未改RTL/位流，授权已消耗，锁释放、串口/配置服务关闭，保留N74_PASS。下一任务为真实目标参考图像→NPU非零检测→OSD，先离线准备再单独授权板测。face缺件不阻断参考模型。精简入口为`docs/ACTIVE_GOAL_CN.md`及`evidence/ACTIVE_PROGRESS.json`；长历史及下方阶段不是当前授权。

## 历史：唯一诊断镜像及完整单帧授权（已执行）

- 用户已明确授权SHA `39f00f93593ebde974316a585573b2cc1737592247355489450527edae13f32b`的一次JTAG易失配置及一次720p诊断；先实时排除占用并取得原真实字节锁，全程持锁，不再重复申请同一许可。
- 使用冻结3444B诊断固件、四域快照及一次停流冷DDR读回。任一关键失败立即停止新的板卡写入，保留现场，继续离线定位、最小修复及针对性验证；第二个镜像上板仍须新授权。
- 不写Flash/SD、不改跳线、不杀队友进程；保护冻结镜像和历史证据。下方“等待授权”均为历史状态，不覆盖本条授权。

## 2026-11-02 最新授权：RC2完整720p视频连续收敛

- 最终门禁为真实Ethernet完整1280×720帧、DDR逐像素正确、干净W0 commit、R0完整读取及HDMI正确彩条；局部仿真、诊断完成或提交均不是最终完成。
- 从45498ee继续，将定向测试扩展至至少1280×10，使用真实CAM0/FCS/1400B载荷，核查第9→10个640像素分块和固定tready的溢出/abort契约。有可复现缺陷则最小修复；否则继续隔离诊断SoC的一次综合、Seed5/decon1 Place/Route、Hold优化、双角STA、Boot INIT/153脚/SHA及独立位流，不因下方历史“不执行EDA”提前停止。
- 安全离线工作连续执行，最多一个重型任务；新镜像物理合格后请求一次明确易失配置授权，未经许可不配置板卡、不写Flash/SD。保护冻结RC2/RC1/V1/CPU175 GUI63304、队友及全部证据；不重复基础健康/NPU/长模型测试，不Seed Sweep，不Push/Merge/Tag。
- 下面各阶段均为历史记录；只有完整视频实板PASS或需要新编程授权/现场独占信息的真实阻塞才结束当前推进。
- 当时离线门禁已完成；随后已执行一次授权配置和单帧实板测试，最新结果以上节及`evidence/C10_RC2_VIDEO_BOARD_20261102/`为准。原离线物理证据`evidence/C10_RC2_VIDEO_CONVERGENCE_20261102/timing_repair_r1/`不覆盖。

## 2026-11-02 当前：实板绿色OSD通过，完整视频帧失败

- 同一RC2位流`fae3063e...`经1194B UART固件提交绿色粗框，用户照片确认实际画面；这是诊断框，不是NPU检测框或完整DDR视频PASS。
- 彩条600帧发送完成但画面黑屏，保留FAIL，不再重复发送。只读DDR诊断确认0号缓冲前5760像素正确，首错字节23040，只有4个完整正确行；未测得FCS、W0 commit或R0 take计数，禁止把边界对齐推断成具体根因。
- 隔离只读诊断快照已通过真实收包/FCS/admission/W0/AXI DDR模型/R0/MMIO CDC定向验证，含丢包、溢出、abort恢复、BRESP错误及缺时钟超时；实板根因仍未测得。证据`evidence/C10_RC2_VIDEO_DIAG_20261102/`；仅提出一次同Seed5/decon1诊断实现计划，本轮未执行综合/Place/Route或板卡操作，不自动沿计划启动EDA。
- 原RC2/RC1/V1/CPU175保持；板卡串口关闭、真实字节锁释放，CPU为完成后的只读快照固件。只本地提交，不Push/Merge/Tag，不恢复旧Goal。

## 历史：V1健康检查及新RC2首次实板冒烟通过

- 用户现场上电后授权按计划执行，实时SSH/进程/串口身份通过；独立包上传新目录，SHA预检通过。V1全程持原真实字节锁，唯一PG2L200H、易失配置/DONE=1、UART、128KiB cached/uncached DDR及原NPU微测试通过，CPU实测约125.011MHz。
- 用户另行明确授权RC2后，`fae3063e...`实际易失配置/DONE=1，原Boot下载839B程序、两种4KiB uncached DDR及CPU读回CRC `48715463`通过；不是V1结果迁移，不等于SD/Graph74/Camera/人脸实板通过。
- 用户确认HDMI接线，但显示器720p60锁定/像素/画框尚未确认。独立DRC及完整外部IO资格不因冒烟升级。
- 两次会话正常退出0；原始32个板卡文件及6次传输记录归档校验，自己的配置服务/串口均关闭，字节锁释放并探针验证FREE。保留成功RC2诊断态，未回滚；未写Flash/SD、未改跳线或干预队友GUI。
- 当前证据：`evidence/C10_RC2_BOARD_SMOKE_20261102/`；凌晨空链失败及离线位流包原件保持。后续优先验证RC2生产视频/HDMI，再推进SD模型/NPU实板；本次不追加未授权应用、P&R或板卡操作。仅本地提交，不Push/Merge/Tag，保护CPU175 GUI63304及所有冻结资产。

## 历史：2026-11-02 RC2离线位流及首测包完成，等待现场确认

- 最新用户授权覆盖旧“V1通过后才生成位流”的顺序：今晚已在独立目录从冻结优化ADF生成SRAM位流，不再连接SSH/JTAG/UART，不复位/编程板卡；不重综合/Place/Route/长仿真。
- HDMI修复候选ADF `1af6bf51...`不变；新位流SHA256 `fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d`，PDS退出0，仅执行Generate Bitstream。533输入、321保护项、153管脚及Boot INIT身份核验通过，冻结候选787个文件不变。
- 13条继承Map诊断已逐条处置，与已验收V1一致；没有可核实的独立DRC PASS，不把位流生成成功升级为外部IO正式签核或BOARD PASS。
- 完整独立首测包/ZIP及离线预检、7项安全测试已通过，证据：`evidence/C10_RC2_OFFLINE_DELIVERY_20261102/`。今晚历史JTAG失败原件不覆盖，没有新增板卡操作。
- 明早只待用户确认同一已验收板供电/指示、JTAG方向及参考连接、J20/J24/附件安全且已释放；之后按已有授权执行持锁V1单次扫描/易失配置/UART/DDR。扫描失败立即停止，不循环；V1通过后单独请求RC2编程授权。
- 保护V1/RC1/原RC2/修复RC2和CPU175 GUI63304；只本地提交，不Push/Merge/Tag或清理冻结资产。不恢复旧Goal。

## 历史：2026-11-02 授权健康检查在JTAG失败后停止

- 用户已授权限定V1易失JTAG/UART/DDR窗口，不再申请同一使用许可。已用历史私钥SSH成功，持原真实字节锁执行唯一一次扫描；Cable II识别，但无FPGA器件，`JtagServer-0306`、退出1。
- 异常即停，无重试、配置、FPGA复位、COM7打开或Flash/SD写入；DONE未读，UART/DDR均NOT_RUN。自己的配置服务已停止、锁已释放，原配置未重写，无需回滚。
- 现场暂时无法确认供电/J20/J24/附件状态；当前唯一硬阻塞是目标JTAG链无响应及其现场原因待核实，不推定板卡未上电，不归因SSH或永久锁文件。现场检查前禁止重试。
- RC2原Route/HDMI27端点资格保留；V1 PASS后推进RC2最终合法性及同源位流的条件未满足，本次不新开PDS/长仿真。证据：`evidence/C10_V1_HEALTH_20261102/`。仅本地提交，保护CPU175 GUI63304和所有冻结资产，不Push/Merge/Tag。

## 历史：2026-11-02 恢复已验收远端流程

- 最新用户任务覆盖下方历史阶段；不恢复旧Goal，不重综合/P&R/长仿真。SSH显式使用`~/.ssh/id_ed25519_a800`。
- 永久锁文件存在不是占板。当前两次首字节非阻塞探针均取得并立即释放；无活动Pango下载器，队友离线综合不是板测。实际操作仍须持同一锁，不删锁、不杀队友进程、不擅自打开COM7。
- V1位流/loader/qualified runner远端SHA匹配10/23验收，CPU125/NPU50，不是独立CPU175。用户及现场维护许可后才扫描/易失配置/UART，不用RC2网口PCB/face模型阻塞V1检查。
- RC2仍无位流；继承Map告警已逐条对照V1，不冒称独立DRC PASS，也不因未找到独立命令推定板卡不可用。保护冻结源/ADF/CPU175 GUI63304，只本地提交，不Push/Merge/Tag。
- 当前结论与待授权命令：`evidence/C10_REMOTE_BOARD_RECOVERY_20261102/`。

## 历史：2026-11-01 USB原始板卡资料与首次上板准备

- `E:/PGL200H_raw`只读；只保存选中文件路径/SHA与必要结论，不在U盘编译、不批量复制入Git。
- 保留`c665d5a`的HDMI实际反相候选、96337网络Route及27端点双角资格，不重跑P&R/Graph74/长SD。当前合同见`evidence/C10_BOARD_USB_20261101/BOARD_IO_CONTRACTS.json`。
- 客户版SCH不等于完整底板/CORE电路；RTL8211E库字符串不等于实装PHY；未解码PCB走线时不得填写长度/ps。资料修订不等于现场板修订。
- RC2在L6/L7有17个3.3V引脚；现场J20/J24、附件和实际VADJ必须一致，USB摄像头说明的2.5V不可直接混用。资料核验不授权改跳线。
- 原Boot→真实UART下载→CPU uncached DDR组件短测已PASS，未BOARD。远端队友任务/锁仍在；JTAG扫描、UART打开、复位/编程需用户和占用者共同许可。只本地提交，保护CPU175 GUI63304，不Push/Merge/Tag。
- 下方阶段为历史，不恢复旧Goal；首测步骤见`evidence/C10_BOARD_USB_20261101/FIRST_TEST_CN.md`。

## 历史：2026-10-31 首次受控上板准备

- 优先只读恢复肖俊SSH、核查设备/占用/冻结归档，禁止RDP、自动编程、复位、UART打开发送或覆盖板卡状态；实际操作需用户及占用者许可。
- RC2联合/连续仿真与原物理数据库保留；不重跑长仿真/Seed。先在隔离约束入口解决HDMI实际相位及27端点Slow/Fast覆盖，确需物理改变才新建候选。
- 首次Boot/UART/DDR/SD冒烟与最终Camera/NPU/face演示分级，未签核RGMII不得标PASS，也不阻塞独立准备。只本地提交，不Push/Merge/Tag。
- 当前隔离`rc2_hdmi_centered_r1`实际反相HDMI时钟，已完成自己的Route96337/96337和27端点双角Setup/Hold；原RC1/RC2不覆盖，不重复实现。专用SRAM/UART/DDR短测仅组件仿真PASS，实际串口下载/板测未执行；不复用旧bring-up脚本访问旧NPU偏移。

## 2026-10-31 最新授权：真实视频与检测显示交付

- 用户已取消旧长期Goal；下方历史阶段不构成重新执行授权。当前仅按最新4–6小时任务推进视频DDR→NPU格式/地址适配、生产帧所有权与真实post→OSD。
- RC1冻结保留，不重跑10800秒SD实验、不重设Tile/Seed；SD终态已归档，只补初始化成本判断。新增功能在独立RC2验证、综合及必要实现，不继承RC1物理资格。
- NPU直接读视频DDR，禁止将CPU fence当Cache invalidate或假定0x80000000/0x90000000互为别名。保护原资产/CPU175 GUI63304，只本地提交，不占板。
- 板级资料缺口先自主核查本地已验证工程/IP、同版本板卡资料及公开原始数据手册；不可混用板卡引脚/走线。仅对检索后仍依赖现场独占资料的单个具体缺口询问用户。已布线数据库优先只读审计，不因约束调查重P&R。

## 2026-10-31 当前授权：唯一统一交付候选

- 最新附件9c55f8f5授权4–6小时收敛：正确TXD、IRQ/CDC、已验证native计算和生产rearm在隔离`unified_rc1`整合，取得自己的综合、Place、Route及Slow/Fast报告；不搜索新NPU架构。
- 不覆盖`pin_repair_r2`或其ADF；复用哈希一致的双帧功能资格，仅补变更边界。外部IO/独立DRC未闭合不得标正式bitstream；同次SD全模型→Full74只允许在统一候选门禁后进行一次有意义执行。
- CPU125/NPU50、全部外设和Cache保留。至多一个重型任务，保护CPU175 GUI63304、V1/main/Touch/上游/Golden及所有证据；仅本地提交，不Push/Merge/Tag/上板。

## 2026-10-30 当前授权：native SoC STA 与真实 CPU 闭环冲刺

- 最新附件 a3e937be 授权约4–6小时连续交付收敛，替代下方已结束的架构筛选范围。不再搜索 Tile/PE 架构，不重复9037秒全模型装载。
- 锁定 d3a2b9f 的真实 Route PASS 数据库与 SHA；CDC/DDR/IO 先读原报告，纯约束在隔离副本重STA，RTL修复先定向验证，合并合格修复后才必要重实现。旧Route不能签核新RTL。
- 同步推进真实D750/FreeRTOS对native endpoint的MMIO/IRQ、op0与Graph74，不将C++提交或独立SD装载拼成同次CPU/SD推理PASS。
- 至多一个重型PDS/仿真；保护CPU175 GUI63304、V1/main/上游/Touch/Golden及所有原始物理证据；只本地提交，不Push/Merge/Tag/上板。

## 2026-10-30 当前授权：有界多候选架构收敛

- 最新用户附件授权4–6小时有界收敛：廉价模块候选可多个，独立快照、两工具数值/协议验证和真实PDS映射后作Pareto筛选；旧“唯一原型/150APM硬上限”不再适用。保护原r1证据，不重复其综合或已REJECT的旧实验。
- 最多保留2–3项进入真实图级功能/完整SoC综合，最多1–2项同约束同Seed Place；通过全部门禁且系统物理改善的一个新候选，可执行一次45–60分钟有停止条件Route。不能从模块加减推导整机PPA，不能跳过完整图验证。
- 隔离候选允许重构NPU数据流/存储/调度，正式CPU/Cache/Boot/外设不改；CPU125/NPU50、参考640 Graph74合同保持。只本地提交，不Push/Merge/Tag/上板，不碰CPU175 GUI63304。

## 2026-10-30 上轮授权：数据流特化原型与真实模块映射

- 用户已授权在隔离工程实现唯一局部数据流原型，覆盖上一轮“不建原型”的限制。冻结Graph74/80类权重仅为参考工作负载，缺最终人脸checkpoint不能停止架构工程，也不能冒充最终人脸识别。
- 比较单Tile、少量Tile与高并行度的数据复用/DDR/端口/吞吐，优先验证整条带状突发、环形行缓存、局部M16/N16计算与输出聚合；不重试已REJECT候选，不修改正式RTL。
- 顺序为独立数值及两工具定向→一次模块PDS；未完成新Full74及整机映射不得Place，不自动Route/Seed Sweep。每次仅一个重型任务，CPU175 GUI63304保护。
- 保留CPU/Cache/Boot/全部外设、V1/main/上游和所有证据；只本地提交，不Push/Merge/Tag/上板。缓存仅白名单/SHA/占用检查后清理。

> **架构基线入口**：开发、评审或改变 C10/专用 Vision SoC 的模型、计算数据流、存储、固件接口、时钟和物理结构前，必须先阅读根目录 [ARCHITECTURE.md](ARCHITECTURE.md)。该文件区分硬约束、候选假设与实际验证资格；有充分新证据时应按其 ADR 机制修订，不能凭单次实验随意转向，也不能把它当成新的长期任务授权。当前明确任务范围和保护规则仍然有效。

## 2026-10-30 当前范围：固定模型 Vision SoC 有界架构审查

- K Replay唯一最终Full74已超时，交付候选REJECT，不是已证实算术或物理失败；不再重跑该候选Full74/整机综合/Place/Route，保留原断言和失败产物。
- 用户随后授权约30分钟系统架构评估，覆盖下方“仅K Replay”范围。结论KEEP专用化方向、REJECT立即替换正式SoC；当前80类bus.jpg权重没有最终人脸资格，局部Tile的短请求/端口/整机PPA仅为预算。见`evidence/C10_VISION_SOC_LITE_REVIEW_20261030/SUMMARY_CN.md`。
- 本轮不改正式RTL、不建原型或新重型EDA，不Push/Merge/Tag/上板。唯一建议下一任务是冻结并独立验证最终模型、量化与类别合同；不把它自动扩展为开放式长期Goal。
- CPU175 GUI PID63304、V1/main/上游C10/Touch/Golden和全部证据保持保护。下方旧Route授权及进行中状态仅属历史，不恢复执行。

## 2026-10-30 已结束范围：仅收敛 Whole-K Replay

- 用户已取消开放式长期任务。本轮只完成 Whole-K Replay 的失败归因、最后一次同源 Full74、一次整机综合及唯一 Seed5/decon1 Place，随后明确 KEEP_FOR_ROUTE 或 REJECT 并结束。
- 不启动 Route、第二个候选、装载/Camera/提频实验或 Seed Sweep；旧 Route 授权不适用。成功候选仅交付下一轮45–60分钟 Route 方案。
- 保留 full74_r2 最终覆盖失败；局部消费者背压补测已获得真实 region1 overlap，不删除原断言。新 Full74 失败、资源不合法或无物理收益立即止损。

## 2026-10-30 最新覆盖：两行反馈Folding物理止损

- 两行APM Z反馈Folding新Full74及整机综合/Boot INIT通过，但唯一Seed5/decon1 Place最坏297.40→491.58%、线长+10.9085%、超100窗口82→87，明确REJECT；不重Place、不Route、不扫描参数，不以APM569→313冒充物理收益。
- 正式RTL未替换，继续保留fanout128的392.5 DRM物理参照及全部成功/失败数据库。位置与粗延迟路径证据见`evidence/C10_FOLDED_MAC_FEEDBACK_20261030/SUMMARY_CN.md`；只读导出240秒超时按失败保留，已有完整PCF/XML仅离线校验解析，不记为干净工具退出或STA PASS。
- 动态双输入Full74为SIM_ONLY；CPU/FatFs/真实SD到实际op0仅1536B DATA/ZERO资格。整模型SD/FreeRTOS、正式重入与两帧/Camera所有权仍待验证。后续先推进真实部署缺口，不追加无证据EDA；其余保护和本地提交限制不变。

## 2026-10-29 最新覆盖：动态双输入、分段部署与连续帧

- serial retirement已REJECT，不重试。完成当前原图/零图真实CPU双输入测试，原图保留全部数值Golden，零图仅输入响应与协议资格。
- 复用c10_payload实现显式DATA/ZERO分段SD装载，保持逐地址DDR内容及读回CRC；静态权重、每帧Camera和scratch分别管理。禁止跳过未证明可省的DDR初始化，fence不替代Cache维护。
- 本条覆盖旧“不追加第二个架构候选”：动态与装载链路完成后，可基于真实网表/宏位置/通信及吞吐模型选择唯一新结构候选，按定向→模块综合→Full74→整机综合→同Seed Place；只有系统性物理改善才允许限时Route。禁止重试已REJECT方案或凭FF减少选型。
- 先隔离设计/验证多帧drain、UI/NPU双域reset/rearm、IRQ和数据所有权，不直接改正式endpoint。CPU125/NPU50、ENABLE_NPU=1、74算子、Cache及全部外设保留；其他保护和本地提交限制继续生效。

## 2026-10-29 历史执行点：serial retirement物理止损

- 串行retirement模块/Full74/整机综合PASS，但唯一Seed5/decon1 Place最坏297.40→316.14%、超100/200窗口82/21→93/27，线长虽降12.231%仍REJECT；不重Place、不Route、不将FF减少冒充宏密度改善。正式RTL未替换，保留fanout128物理参照与全部数据库。
- 当时未追加第二个架构候选；最新授权以上节为准。SD首层权重正常/两负向已PASS，双实际输入INFERENCE_RUN正在执行；未通过项按实际状态记录。原图有独立数值Golden，零图仅输入响应/协议验证，不冒充数值Golden或BOARD。
- 已清理的562个文件仅为serial_retire已结束ModelSim/Verilator缓存，保留可执行文件/生成源/全部PDS及原始失败。其他保护和本地提交限制继续生效。

## 2026-10-29 当前任务覆盖：模型装载与架构/PPA收敛

- 最新用户附件授权约4–6小时连续研发：P0真实SD/DDR模型装载、CPU执行及GOLDEN_TEST/INFERENCE_RUN分离；同步建立Compute Tile/累加状态/通信与带宽模型，最多一个有证据支持的RTL候选。保护全部既有基线，禁止重试Operand Groups及DMA one-hot owner。
- 顺序：定向功能/故障注入→模块PDS→新Full74→一次整机综合→同Seed同约束一次Place。CPU125/NPU50、NPU=1、Cache/全部外设/74算子不变；DRM≤385为探索目标，不能冒充实测收益。
- 覆盖下方旧“不授权新Route”：新候选通过所有前级且有明确系统性物理收益后，授权最多一次45–60分钟Route，每10分钟记录，停滞/不可恢复错误保全证据后停止。不得直接重跑旧fanout128、Seed Sweep或以低频掩盖Hold/CDC/IO。未获Route资格不启动。
- 软件装载、动态输入测试不得无限后延。SIM_ONLY预加载、RTL_DDR_MODEL、SYNTHESIS、PLACE、ROUTE、STA、BITSTREAM、BOARD分别记录。原endpoint是否可重复推理必须实际核查。
- 只本地Conventional Commit；不Push/main合并/Tag/删成功版本/上板，保留CPU175 GUI PID63304。白名单清理先归档、SHA和占用检查。

## 2026-10-29 当前覆盖：共享DMA候选已REJECT

- Operand Groups已REJECT并本地提交1d5942d；保留全部成功/失败证据，禁止重试该方案。
- 唯一事务级one-hot DMA写owner候选定向协议PASS，实际SoC配置模块DRM25不变、LUT+146、FF+21、综合Setup略退，已REJECT。正式RTL未替换，不再对其运行Full74/整机综合/Place。结论见`evidence/C10_DMA_OWNER_20261029/SUMMARY_CN.md`。
- 继续以capture_fanout_r1/soc_synth_initialized为较优物理参照。DMA层级占比不是主因证明；下一项针对计算输入到APM的真实远距离通信及宏聚集，先建立有约束Tile分时的状态/端口/带宽模型，禁止直接砍半阵列或重试Operand Groups。
- 后续仍限一个有证据支持的隔离候选：模块功能及故障注入→模块PDS→Full74→一次整机综合→同Seed5/decon1一次Place。前级无净收益立即停止；本轮DMA已止损，不追加EDA。下方旧任务范围仅作历史记录。
- 不授权新Route、Seed Sweep、Push、main合并、Tag或上板。CPU125/NPU50、NPU=1、Cache/全部外设与74算子不变；保护CPU175 GUI PID63304。

## 2026-10-29 当前收尾覆盖：Operand Groups唯一Place

- 本轮仅完成已有Operand Groups的Seed5/decon1 Place比较及KEEP/REJECT，不追加Seed、布局参数或Route。此前唯一40分钟Route授权已使用且中止，不能继承为再次运行许可。
- Operand Groups因全局拥塞和线长回退撤下；保留隔离源码、Full74、综合网表和placed ADF，正式RTL从未替换，无需回滚证据提交。工作候选恢复`capture_fanout_r1/soc_synth_initialized`，原正确INIT的392.5 DRM基线保持冻结。
- 下一项优先研究共享DMA的256bit数据选择/32bit字节掩码与Compute/Chain Writer交界的真实连线。先证明端口、握手和物理范围，再选择单变量原型；不能根据层级占比断言唯一成因。
- 本轮最终比较见`evidence/C10_OPERAND_GROUPS_20261029/SUMMARY_CN.md`；Place、粗延迟估算、最终Route/STA和BOARD资格必须分开。禁止Push、main合并、Tag、上板，保护CPU175 PID63304及全部既有证据。

## 2026-10-29 历史执行规则（当前收尾规则优先）

- 最新用户授权覆盖旧“不Route”门禁：CPU→SD→DDR正常/写响应错误/破坏数据三项验证后，允许对正确INIT且已Place的fanout128候选进行唯一一次隔离诊断Route。硬预算40分钟；每10分钟归档实际未布线/DRC/阶段，连续两个采样段改善不足1%且剩余超过1000网络或出现不可恢复错误则原生stop_flow停止。不得重综合、重Place或改Seed/约束，不干扰CPU175 GUI PID63304。结果必须区分中止、Route FAIL与Route PASS；若成功继续真实STA门禁，禁止自动上板或发布。
- 当前授权：使用已有placed ADF/网表定位Window11/1/27真实连线；先评估Compute局部2:1 Folding，仅在并发生命周期、代价和收益可信时选择一个隔离原型。禁止重扫Seed/decon/fanout；若物理架构门禁不成立，转向真实SD payload最小CRC/读回闭环。该条覆盖下方仅限N34513的旧任务范围。
- N34513历史Place筛选：392.5 DRM不变，最坏拥塞338.68%→297.40%、超限窗口66→82。旧20%筛选门槛已被本轮唯一诊断Route授权覆盖；禁止重复该Place或参数扫描，保留原正确INIT基线及隔离优化证据。
- 依据实际连线选择唯一数据通路候选。优先检查远距离Operand分发，不盲目砍半512个APM；局部副本不得增加计算延迟或改变74图合同，必须验证映射及上游扇出代价。
- 当前交付目标为 CPU125/NPU50、完整74算子 SoC；性能恢复不能阻塞首次物理实现。
- 筛选顺序固定为：模块功能 → 模块 PDS 综合 → Full74 → 唯一一次整机快速综合 → Placement → 受控 Route。无可信物理 RAM 收益的候选不再运行 Full74。
- 首轮探索目标为整机 DRM≤395/415，是否 Route 仍由实际 Placement/拥塞决定；资源或综合 Fmax 不等于 STA PASS。
- 同时最多一个高负载仿真或 PDS 任务；Full74 默认上限900秒，不重复启动、无进展不无限延长。A单Stripe、join72、abankhybrid2 和 upper-SPPF lut16 已止损，不重复筛选。
- SD 控制器→DMA→DDR模型512B成果冻结，本阶段不扩展文件系统。只做本地提交及白名单缓存清理，不 Push、不动main/V1/CPU175、不占板。

## 2026-10-28 最新覆盖：功能优先与限时 P&R

- 阶段一首先获得功能真实、资源合法、时序通过、可上板的 `ENABLE_NPU=1` 完整 SoC；本条覆盖此前的 CPU150/175 硬门槛和“必须等待每次 P&R 自然结束”规则。
- CPU 先尝试 125 MHz，必要时可尝试 100 MHz 或更低的诊断频率；NPU 独立使用 50 MHz 或更低合法配置。100 MHz 及以下只能标为工程验证候选，CPU150/175 MHz 改为阶段二性能恢复目标。
- DDR PHY、Ethernet、HDMI、RGMII、SD 等接口按各自真实协议约束配置，不能因 CPU 降频而盲目修改。
- P&R 采用限时、分级流程：先做 RTL/功能/资源筛选，再对资源余量合理的候选运行完整 P&R。高拥塞候选在保存日志、输入和哈希后可有序终止；中途结果不得宣称 Route/STA PASS。
- 优先做 NPU 存储生命周期复用、RAM 映射、分块和流式处理等大收益优化，保持完整 74 算子和真实检测语义；不得通过删算子、预加载 Golden、断开 DMA/DDR 或虚假时序例外制造收敛。
- 保留原 175 MHz CPU、冻结 V1、main 和上游 NPU 不变。当前分支仅允许本地研发与提交，用户现场验收前禁止 Push、main 合并、Tag/Release 和删分支。

开始或恢复工作先读 `docs/ACTIVE_GOAL_CN.md`、`docs/SOC_FIRST_BRINGUP_POLICY_CN.md`、`docs/ACTIVE_PROGRESS_CN.md`、`evidence/ACTIVE_PROGRESS.json` 和设计内发布门禁。

## 2026-10-28 当前任务覆盖规则

用户已授权把队友 `dogson50/p125-npu-yolov8-d750` 的优化 NPU 接入现有 SoC。当前工作树仍为 `A:\PDS-D750-175-camera-touch`，开发分支为 `feat/d750-soc-p125-c10-integration`。冻结 V1 分支、交接产物和原物理工程保持不变；下文“仅封存、不开发”的限制属于已完成的上一阶段。

- 固定上游正式 C10 提交 `e0e73dcae506f75264b8a3015470fbe2234d2b66`，不得拼接不同候选分支冒充已接受配置。
- 首轮保持 CPU125/NPU50、CPU Cache、Ethernet/DDR/HDMI/LCD/GT911/UART/SD，使用同一个物理 DMA owner，先验证接口、资源、功能和真实 P&R/多角 STA。
- 新候选所有验收重新记录；上游完整74仿真/综合、V1实板资格不能继承为新SoC PASS。
- 仅本地研发与提交；新版本未经用户现场验收及独立上传授权，禁止 Push/main合并/Tag/Release/删分支。不占用队友板卡；上板需先检查既有共享锁。

## 历史已完成任务：V1 独立封存与审计清理

- 工作树 `A:\PDS-D750-175-camera-touch`，分支 `feat/d750-soc125-host-yunet-v1`；不复制工程、不创建空 V2 分支。
- 用户已现场确认视频、人脸动态框、触摸及连续稳定性，并授权仅 V1 正常 Push。允许审计后清理完全覆盖、无独有成果、无队友依赖的旧分支和可重建临时文件；不得因旧的“等待上传授权”记录重复索要批准。
- 冻结 CPU125/NPU50、NPU=1、Scratchpad4×128、Cache 未削减、R0 诊断回传关闭的验收版。只整理文档、交接工具与证据，不修改已验收 RTL/PLL/FDC/固件/bitstream，不运行性能实验或 V2 开发。
- 人脸检测运行在 Windows YuNet，FPGA NPU 独立真实计算。不能宣传为板载 NPU 人脸识别。
- 远端演示已按用户授权停止，锁已释放；保留远端 runtime，不重新占用队友板卡，不写 Flash/SD。
- 禁止 main 合并/修改/重置、Tag/Release、force push、`git reset --hard`、`git clean -fdx`、未经审计的批量递归删除。
- 保护原 175 MHz 物理工程、`A:\PDS-D750-CPU-work`、历史 verified、队友项目及 `A:\PDS-D750-verify`、`A:\PDS-D750-merge-tmp`。无法确认独有价值或使用人的分支/目录保留并列明。
- 删除前检查 Git 跟踪、提交可达性、工作树占用、文件依赖和活动进程。仅白名单清理；必要输入/失败原因/关键日志先归档并校验 SHA256。
- 中文 README 与记录，Conventional Commits。本轮授权不覆盖未来功能更新；影响功能的变化必须重新验证并获得批准。

历史性能恢复策略见 `docs/CPU_FIRST_NPU_AREA_POLICY_CN.md`，不属于本轮执行范围。
# 2026-10-28 最新执行覆盖：C10 SoC CPU 频率门槛

- 当前 C10 完整 SoC 的 CPU 目标频率为 **175 MHz**，正式交付最低接受 **150 MHz**；低于 150 MHz 只能作为诊断实验，不能作为新版 SoC 交付候选。
- NPU 时钟独立评估，不得用 NPU 频率替代 CPU 频率门槛。保持 `ENABLE_NPU=1`、CPU Cache、DDR、Ethernet/HDMI、LCD/GT911、FreeRTOS/UART/SD 和完整 graph74 语义。
- 正在运行的 post64 P&R 必须接续完成；`MAX_CANDIDATES=64` 仅为资源/物理实验，必须补做完整 74 算子和候选筛选验证，不能以功能缩水换取收敛。
- 先做真实 P&R/多角 STA，再评估存储复用、RAM 映射和 CPU150/175 物理方案；不得使用虚假 false path、multicycle 或未约束路径制造 PASS，不得盲扫 Seed。
- 新候选仍只允许本地提交，用户现场验收前禁止 Push、合并 main、Tag/Release 和删除分支；冻结 V1、main、原 175 MHz CPU 物理基线和上游仓库保持不变。

## 2026-10-28 最新执行指令：功能真实优先，允许降频并限时 P&R

- 本节覆盖本文件此前关于“CPU 最低 150 MHz”和“必须等待 P&R 自然结束”的旧规则。阶段一目标是尽快得到 `ENABLE_NPU=1`、资源合法、真实 STA 通过且可上板运行的完整 C10 SoC。
- CPU 首选 125 MHz，必要时可使用 100 MHz 或更低的工程诊断频率；NPU 独立使用 50 MHz 或更低的合法时钟。低于 150 MHz 的候选必须明确标为阶段一功能/诊断版本，不得冒充性能定版；CPU150/175 MHz 仅在整机功能成立后恢复。
- DDR PHY、Ethernet、HDMI、RGMII、SD 等接口时钟继续遵守各自真实协议约束。不得用虚假 false path、multicycle、删约束或删减 graph74 语义制造收敛。
- 高拥塞 P&R 必须保存日志、输入、约束和哈希后限时有序停止；停止点不得写成 Route/STA PASS，也不得生成正式 bitstream。先做 RTL、完整 graph74 Golden、快速综合和资源归因，仅让有合理余量的候选进入完整 P&R。
- 保护冻结 V1、main、原 175 MHz CPU 物理基线和上游 C10；本分支在用户现场验收前只允许本地修改/提交，禁止 Push、合并 main、Tag/Release 和删除分支。

