# D750 v0.6 SoC 当前进度

更新时间：2026-10-23。以下最新断点优先于后面的历史记录。

## V1独立封存与安全清理（当前）

用户已现场确认并另行明确授权仅V1正常Push及审计清理。当前分支`feat/d750-soc125-host-yunet-v1`，起点为已验收bc651ee；不合并main、不Tag/Release、不启动V2，不改验收设计。远端演示通过STOP正常退出，锁已释放，runtime保留供恢复。终态22,662帧、约10.06FPS、1,128次NPU Golden、2,257次CPU心跳、698条触摸事件。

已补齐交接loader元数据、匹配selected_build、默认不碰硬件的恢复包装器。离线交接检查PASS：526项已跟踪源输入、bit/ADF/固件SHA、GUI bundle CRC及依赖一致。不会重复下载模型、重新PDS或占用队友板卡。

接续顺序：完成文档/交接提交→仅Push V1并核对远端→删除完全覆盖的旧integration引用→白名单归档清理旧实验/未跟踪诊断及缓存→记录释放字节与最终分支。保留/删除清单见`docs/V1_ARCHIVE_AND_CLEANUP_CN.md`。下文旧“等待上传/演示运行中”是历史快照，不覆盖本轮授权。

## 10:44 用户现场视频与触摸验收通过，冻结功能版本，等待单独发布授权

- 用户对LCD触摸操作/切页、人脸移动跟随、离开消失/重入恢复、连续无明显花屏或卡死回复：**“以上功能均正常”**。连同此前HDMI实时画面确认，现场功能验收标记PASS；问题明确不包含GitHub上传授权，`github_push_allowed=false`保持不变。不再要求用户重复验收同样项目。
- 冻结CPU125/NPU50、NPU=1、Scratchpad4×128、CPU Cache不变、R0诊断回传关闭的同一候选。实际CPU125.010987MHz；CoreMark Performance/Validation分别5.390546746/5.360303618 CoreMark/MHz，Performance 673.877571 CoreMark/s。175MHz仍仅为历史独立CPU基线，本轮不启动性能实验或改动验收版本。
- 现场记录：`designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json`。10:41:45原始演示快照已取回：持续1250秒、12508帧、约10.06FPS、624次NPU Golden、1248次CPU心跳、698条触摸坐标，摄像头错误为空。主机发送统计与用户物理HDMI确认分别保留。
- 唯一本地交付产物：`designs/v0.6.0-d750-175-camera-touch-integration/artifacts/soc125_field_accepted_20261023/`，保存匹配sbit、最终PNR ADF、SRAM loader、GUI r4 bundle及验收清单。526项仓库输入再次逐一核对SHA256和Git跟踪，全部PASS；原物理工程及175MHz基线不变。
- 只删除14个已审计、无Git跟踪、无在途进程的ModelSim `work/`缓存子目录，共230202066字节；保留父目录诊断源码/日志、所有成功物理数据库及历史失败摘要，清单见同证据目录`CACHE_CLEANUP_20261023.json`。未进行全库清理或分支删除。
- 仍有已知限制：SD字体/FAT读通过但`SYSTEM/VERSION.TXT`及完整资源包缺失；4-bank不支持固定bank6/7自动卷积，未验证完整YOLO网络；本轮现场观察不是无限时长可靠性认证，断电恢复/完整资源包另列PENDING。人脸检测为Windows YuNet，FPGA NPU独立实算。
- 远端PID12736/live-demo-r2继续保持同一演示及共享锁/COM7，不重新JTAG、不写Flash/SD。接下来只等待用户明确“可以上传”，再核对验收产物与发布代码；授权前禁止Push/main合并/Tag/Release/删分支。分支清理仍需发布后另行提交审计清单并获确认。

## 10:33 用户确认 HDMI 实时画面和人脸框正常，继续触摸/动态现场验收

- 用户原话：**“HDMI 实时画面和人脸框正常，继续现场检查触摸”**。已记录为物理FPGA HDMI实时视频及人脸框的初步现场PASS，不再仅有主机发送证据。
- 尚待用户明确确认：移动跟随、离开消失/重入恢复、连续画面稳定、LCD实际触摸界面操作。已发起对应现场检查问题；这次反馈不是GitHub上传授权，禁止Push/main合并/Tag/Release/删分支。
- 同一镜像持续演示仍为远端PID12736/live-demo-r2。10:32:27自动化快照：运行692秒、6898帧、5158帧检测到人脸、346次NPU Golden、691次CPU心跳、298条真实触摸坐标，无错误。物理触摸坐标不等于界面可见操作通过。
- 本地提交`0915c3cd6953d825efa07cd9b6787b88fd71d40c`已保全匹配源码、NPU固件修复、复现工具与精简实板证据。526项源文件与冻结PDS清单全部匹配。演示运行期间不改关键RTL/PLL/FDC/固件，不重新配置板卡。
- 现场记录见`designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json`。等待现场反馈即可，当前不是PDS/SSH/供电阻塞，更不是整机正式交付完成。

## 10:25 自动化实板链路通过，持续演示已运行，等待用户物理 HDMI 验收

- r11完整自动化测试退出0；同一合格bitstream和GUI r4：真实易失JTAG/DONE、UART完整加载/CRC、Boot、缓存/非缓存DDR stress、NPU INT8/raw GEMM/native DMA/RTOS IRQ Golden及CoreMark双模式PASS。CPU独立测频中点125.010987MHz，界限124.993254～125.028721MHz。
- r11 Performance：11000次、2040609333周期、16324ms，5.390546746 CoreMark/MHz、673.877571 CoreMark/s；Validation：11000次、2052122563周期、16416ms，5.360303618 CoreMark/MHz。CRC、时间和IRQ/tick通过。r10/r11两次新鲜配置均通过，数据对应FreeRTOS交互负载，不是历史175MHz裸机版本。
- r11真实摄像头主机提交903帧/约9.85FPS，90秒期间49次NPU Golden，心跳持续且irq_faults=0。此轮当时无人脸，不把发送成功当成FPGA接收/物理HDMI PASS。r8/r9/r10失败原因和原始证据均保留，r10主机JSON竞争已通过r11复测解决。
- 当前唯一持续演示：Xiaojun Windows，WMI独立进程 **PID12736**，目录 `C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1/live-demo-r2`。状态`READY_FOR_USER_VIEW_NOT_ACCEPTED`，持共享锁和COM7，无活动PDS/JTAG/ModelSim。SSH普通Start-Process会随会话结束而退出，先前live-demo-r1为空，不是有效演示。
- 10:24:52快照：2319帧、1715帧检测到人脸、52次人脸有/无切换、约10.05FPS；118次NPU Golden、236次CPU心跳、211条真实GT911触摸坐标，无错误。**仍未确认物理HDMI显示、人脸跟随效果和LCD可见界面响应，也未取得发布批准。** 已通过异步问题请求用户现场观察，等待反馈期间保持演示，不重新配置板卡。
- 优雅停止：在远端创建上述`live-demo-r2/STOP`文件；摄像头进程停止后释放锁。不要另开JTAG、发送器或清理该目录。操作/恢复说明：`designs/v0.6.0-d750-175-camera-touch-integration/docs/LIVE_DEMO_125_CN.md`。
- 原175MHz工程、main、历史归档不变，未Push、合并、Tag/Release或删除分支。SD完整图标/模型包缺失和4-bank固定bank6/7自动卷积限制仍如实保留。当前仅可进行证据/文档整理；下一步由用户现场确认或反馈显示问题后继续定点修复。

## 10:16 新 SoC CoreMark 双模式实板通过，修复主机状态文件竞争后继续视频

- r9 完整实板 UART/DDR 应用 CRC、LCD/GT911 初始化和周期 NPU IRQ/Golden PASS，10项 NPU 任务均正确、irq_faults=0；其 CoreMark 测试器因字符串/bytes 比较错误退出，已修复并添加回归（4项测试 PASS）。
- r10 新鲜易失 JTAG/Boot/DDR/NPU/测频、GUI 和 CoreMark Performance/Validation 实板 PASS。实际 CPU 中点 125.011049 MHz（界限124.994727～125.027371 MHz）。Performance 11000次、2040945653周期、16327ms、5.389658458 CoreMark/MHz、673.766859 CoreMark/s；Validation 11000次、2052069478周期、16416ms、5.360442284 CoreMark/MHz。两模式CRC及实际tick/中断检查通过，不能据此宣称175MHz整机或标准裸机性能提升。
- r10 真实USB/YuNet/B044发送101帧、约9.94FPS，NPU/FreeRTOS并发正常，但主机状态JSON原子替换被读取者短暂锁住，WinError5导致提前退出，90秒稳定性FAIL、物理HDMI仍PENDING。增加最多140ms的有界重命名重试，不掩盖永久权限故障。
- 当前唯一重测 `board-bringup-r11-gui-npu-video`，session67065；相同bitstream和r4固件，只修主机测试/状态输出。完整验证后转现场演示保持，不再新增PDS/CDC/性能实验；GitHub上传门禁不变。

## 10:08 NPU 初始化修复定点仿真通过，实板 r9 在途

- r3 GUI ModelSim 已 PASS；r8 实际完整 UART/XSD1 加载、DDR 应用 CRC 和 FreeRTOS IRQ 服务正常，`irq_faults=0`，但周期 NPU Golden FAIL：`native=0x0e`。原因已定位为固件误解 `0x304`：该寄存器清除 LUT/系数有效位，并非 LUT 旁路开关。r8 未进入 CoreMark 和摄像头测试，不能标记整机通过。
- r4 固件已补全 256 项恒等 LUT 与 16 组系数初始化，读取 `0x220==0x1ffff` 后才报告 CONFIG_READY。bundle SHA256 `2e4d1ff2360787dce0614257657ce1e41ed71c7dc403663d10d6a28e9b7a0ab5`，冻结源码位于 `A:/PDS-D750-soc125-hdmi180-20261022-b4d128/gui125-runtime-r4`。
- 新鲜定点 ModelSim PASS：237735 CPU 周期，7664 DDR 读拍，真实 CPU/MMIO 确认 LUT/系数就绪和 FreeRTOS 入口。`sim-gui-config-r4/RESULT.json` 明确采用测试 SRAM 跳板和 DDR 模型预装，不覆盖完整 UART/CRC、OS 周期任务/ISR或实板；这些由下一轮板测实际执行。
- 当前唯一板测 `board-bringup-r9-gui-npu-video`，exec session38293，远端共享锁已取得；使用原合格 bitstream，不重跑 PDS。依次基础 Boot/DDR/NPU/测频→r4完整UART加载/CRC/IRQ Golden→CoreMark 双模式→90秒真实USB YuNet发送与CPU/NPU/GUI并发。
- 物理 HDMI、实际触摸、现场人物进出画面和用户验收仍 PENDING。SD 字体/FAT已通过，SYSTEM/VERSION.TXT 缺失仍保留为真实限制，不写SD。无 Push、main合并、Tag/Release或分支删除。

## 09:51 修复真实 GUI/NPU 中断整合缺口，固件回归在途

- r7实际UART/XSD1完整传输127696B DDR应用，应用CRC、FreeRTOS、LCD、GT911 ID和SD字体CRC均PASS；GUI旧ISR只认识IRQ0/2，将遗留NPU IRQ1当作未知源，irq_faults=1并屏蔽MEIE，因此整轮明确FAIL，未运行CoreMark。原始日志已保存。
- 只在v0.6新增`software/npu_service.c/.h`，由`tools/build_soc_gui.py`叠加至历史GUI副本，不改历史v0.5和当前已通过P&R的RTL/IP。源端读取/保存完成状态、清NPU完成源、清聚合IRQ并EOI；加入周期性64B INT8 DDR DMA Golden任务，要求真实OS ISR通知完成，避免仅清遗留IRQ后宣称完整NPU并发成功。
- r3 GUI已构建，bundle SHA256`aadeffbe21f6a0e43ce5795eb888e9b463acd1375f2ea2a65a3aca6eb4dcdd2d`。唯一ModelSim session11016，`A:/PDS-D750-soc125-hdmi180-20261022-b4d128/sim-gui-npuirq-r3`：验证相同冻结RTL、真实SRAM UART/XSD1边缘包和DDR应用CRC/启动。主体DDR预装，不把此回归冒充OS IRQ实测；OS NPU IRQ/Golden在下一次实板专门检查。
- `SYSTEM_VERSION_OPEN=00000004`是FatFs `FR_NO_FILE`，不是SD资源版本4。SD字体/FAT读已通过，但`SYSTEM/VERSION.TXT`资源包缺失造成STORAGE_ERROR=0x600；保留原错误，不写SD、不声称所有资源/模型已加载。LCD可用固有布局与字体，模型UI不作为NPU推理证据。
- 当前无活动板测，r7锁已释放；ModelSim通过后用同一合格bitstream继续r8，运行Boot/DDR/NPU/测频、修复后的GUI服务、CoreMark，再真实摄像头和物理HDMI。无新PDS/CDC/性能实验，无Push。

## 09:40 新候选首次实板 Boot/DDR/NPU/测频通过，推进 GUI/CoreMark

- `board-bringup-r6`退出0；同一合格bitstream完成易失JTAG及下载后独立DONE=1。真实UART地址0加载16193B镜像，缓存与非缓存0x90020000各128KiB两模式DDR stress PASS。
- NPU真实硬件：64项signed INT8乘法/移位/饱和/LUT Golden、16×16×64 raw GEMM Golden（DDR读2048B/写1024B，NPU计数0x3f1周期）、native channels1/8/16及共享DMA/IRQ pending PASS。pending证据不等于完整OS中断服务或完整网络推理。
- CPU64位mcycle对Windows QPC实测上下界124.995364～125.026060MHz，中点125.010712MHz；计数跨度5001269713，超过32位回卷。不是175MHz，不用历史CoreMark替代本轮结果。
- 原始证据已取回`designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/board-bringup-r6/`。r4退出等待超时、r5缺失package_firmware依赖的失败证据保留；修复板测脚本，不修改RTL/PLL/FDC/bitstream。
- 当前唯一板测`board-bringup-r7-gui`，exec session30797：同锁重验Boot/DDR/NPU/测频后实际UART/XSD1加载已回归GUI125 r2，再跑LCD/GT911服务及CoreMark双模式。摄像头/物理HDMI、触摸事件、并发/复位和用户现场验收仍PENDING。未Push。

## 09:35 用户已恢复供电/JTAG，接续实板而非重做 PDS

- 用户确认板卡已通电、JTAG已接好。远端if14为Up/1Gbps，r4扫描实际识别PG2L200H；此前零器件硬件阻塞已解除，主目标恢复ACTIVE。
- r4配置日志09:27:59记录`cfg_program succeed, 8.1`，但主机配置shell退出等待120秒超时，尚未进入UART功能测试。不能把命令成功或下载前DONE=1冒充本次下载资格/CPU/DDR/NPU PASS。
- 保留r4原始日志，修复runner将配置输出直接保存文件并隔离stdin，增加下载后的独立DONE扫描；准备同bitstream/loader受控重测r5。无新综合/P&R/CDC实验，无Push/Flash/SD写入。
- r4共享锁已释放、自建配置服务已退出；当前尚无新SoC实板PASS。后续顺序仍为Boot/DDR/NPU Golden/测频→GUI/CoreMark→真实USB YuNet/B044/HDMI及LCD/GT911并发→用户现场验收。

## 00:48 硬件阻塞复核结束，停止自动重试

- 本轮只读确认远端板卡网卡仍`Disconnected / 0 bps`、无其他JTAG下载器活动；随后共享锁内运行`board-bringup-r3`。全新配置服务仍报`JtagServer-0306: No devices were detected`，没有开始下载。共享锁已释放，自建服务已退出，不写Flash/SD。
- 相同硬件阻塞已跨连续三轮目标执行复现，全部可独立推进的构建、时序资格、bitstream和远端部署准备已完成；后续CPU/DDR/NPU/CoreMark/视频/触摸实测均需要真实板卡可访问。线程目标标记BLOCKED，而非COMPLETE或整机PASS，等待用户现场恢复供电/JTAG/以太网后继续。未发起额外CDC诊断、综合或性能实验，未Push。
- 新原始证据：`designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/board-bringup-r3/`。不再自动重复零器件扫描；恢复后输出目录使用`board-bringup-r4`，保持原bitstream和loader不变。

## 00:46 远端部署预检完成，板卡物理连接仍待恢复

- 上一轮属于实际进展：完成约束覆盖资格、生成匹配bitstream并执行了两次真实JTAG扫描。本轮未重复PDS或JTAG；只读远端检查发现板卡专用以太网if14为`Disconnected / 0 bps`，进一步确认当前存在物理连接/供电阻塞，不能归因于Git或PDS。
- 远端GUI125/CoreMark固件、YuNet模型、B044 native发送器、摄像头脚本、网卡守卫和正式测试bitstream均存在，SHA256与本地冻结/仿真记录一致。主机`169.254.188.46/16`及板卡永久邻居`169.254.82.2 -> 02-00-00-00-56-40`保留正确，未修改网卡设置。
- 证据`evidence/soc125_hdmi180_20261023/REMOTE_RUNTIME_PREFLIGHT.json`（位于v0.6设计目录）。仅为远端部署检查，不是摄像头采集、FPGA运行或HDMI验收。远端另有队友NPU综合任务，未干预。
- 现场供电/JTAG/Ethernet确认问题仍未回复；不连续重试同一零器件扫描，不启动新性能实验。硬件恢复后直接接续下方`board-bringup-r3`。整机目标保持未完成，禁止Push。

## 00:42 匹配 bitstream 完成，实板被 JTAG 零器件阻塞

- CDC/IO定点审计PASS后，已停止额外诊断。PDS bitstream session84738结束exit0，未重综合/布局布线，原`_pnr.adf`哈希未变；`selected_build.json`生成前逐一核对526个冻结输入、STA报告、ROM初始化、三组新鲜RTL证据和实际仿真loader哈希。
- 合格SRAM bitstream：`A:/PDS-D750-soc125-hdmi180-20261022-b4d128/prj_tasks/pnr_1/generate_bitstream/d750_b044_lcd_touch_integration.sbit`，9188552B，SHA256 `b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9`。CPU125/NPU50/NPU1/4x128/Cache不变/R0off。
- 远端独立目录`C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1`已具备匹配bitstream、selected_build、loader及测试入口。共享锁/UART独占均实际取得，两次新配置服务扫描均报`JtagServer-0306: No devices were detected`，仅识别USB Cable II。该下载器标识与历史成功记录一致，不能用COM7存在推断FPGA已供电。两次均没有开始下载；共享锁已释放，测试自建服务已关闭，不写Flash/SD。
- 需要用户现场检查FPGA主电源/JTAG连接；已发异步问题，尚未得到本轮回复。不是PDS/网络/权限阻塞。全部新SoC实板项目继续PENDING，不得宣称Boot/CoreMark/测频/NPU/视频PASS。
- 精简证据：`designs/v0.6.0-d750-175-camera-touch-integration/evidence/soc125_hdmi180_20261023/`，包括原始失败扫描与RESULT；大型物理数据库和完整rtr保留在原候选目录，未删除。禁止Push。
- 本轮证据及复现工具已本地提交`7e4540c`，当前相对上次审计的远端跟踪分支ahead16；没有Push。尚未提交的RTL/实验保持原状，本次没有混入其他候选代码。

### 硬件恢复后的精确下一步

通过既有SSH登录Xiaojun后，在PowerShell执行（输出目录必须为新名字，保留r1/r2失败证据）：

```powershell
Set-Location C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1
& C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe -u run_soc_bringup.py loader.bin --selected-build selected_build.json --bitstream d750_b044_lcd_touch_integration.sbit --pds-bin D:/pango/PDS_2025.2-ads/bin --tools C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.5.0-d750-lcd-touch-freertos-o3/tools --output board-bringup-r4 --timeout 120
```

该入口先锁定、校验、扫描，再安全易失下载并测试Boot/物理DDR/NPU Golden/测频。通过后接续已有`gui125-runtime-r2`加载与CoreMark，再真实USB YuNet→Ethernet→DDR→HDMI与触摸并发。不得重跑P&R或扩展本次CDC审计。

## 00:37 定点审计完成，直接复用 125 MHz 布线生成 bitstream

- CDC/IO 定点审计 PASS：原始及隔离 RAM/CLK 审计多角检查均通过，CPU/DDR/NPU 同域端点数量分别 104202/35827/179308，数量和 WNS 保持不变；无新增读地址/控制豁免。B 的旧例外 STA-3015 并不造成漏检，原始默认 STA 保留 8 条实际 B payload 路径且通过，实际 RAM 时钟引脚审计也通过。
- SD CMD/四条 DAT 输入、HDMI 27 路输出和慢速 IO 均有报告证据；专用 DDR PHY、差分参考负端、异步复位、关闭后的常量 TX 分类见候选 `TIMING_COVERAGE_REVIEW_CN.md` 与 `TIMING_COVERAGE_REVIEW.json`。保留警告原文，不宣称板测通过。
- 不再追加诊断、综合或 Seed 扫描。唯一 PDS 为 bitstream session84738，读取原始 `_pnr.adf`，哈希 `79c9c651b82499b2ed731da7af6e3a7abce5d40c5f019edaf68919c7ad89df52` 未变。日志 `A:/PDS-D750-soc125-hdmi180-20261022-b4d128/bitstream_stdout.log`。
- 远端 SSH/COM7/PDS config 工具可用，无活动 JTAG downloader。bitstream 完成后核对输入和固件哈希，建立 selected_build，再使用已有共享锁进行易失 JTAG、Boot、DDR/NPU Golden 与测频。
- 当前仍无本轮实板 PASS；CoreMark、视频 HDMI、触摸并发及用户现场验收 PENDING。125 MHz 为阶段一功能目标，175 MHz 和 NPU 吞吐恢复延后；禁止 Push。

## 00:20 接续：完整实现报告通过，约束覆盖仍在审查

- `A:/PDS-D750-soc125-hdmi180-20261022-b4d128` 的完整 P&R session43988 已结束，exit0；原始多角报告 Setup/Hold/Recovery/Removal、pulse/skew 均未见失败组。CPU Slow Setup +0.532ns、Fast Hold +0.025ns、Slow Recovery +0.616ns；DDR同域 +0.484/+0.021ns；HDMI27输出Slow/Fast Setup +5.548/+5.145ns、Hold +3.119/+4.592ns。
- **暂不放行 bitstream**：B响应payload两条STA-3015无路径，同域SDC-2040及未约束IO警告仍需真实覆盖审查。`STA_SUMMARY.json`的reported_checks_status=PASS不等于timing_coverage_status=PASS。
- `FIFO_REPORTED_TIMING_AUDIT.json`检查原始报告：396条FIFO读地址到捕获逻辑路径仍计时，20条所列payload例外均由RAM/CLK启动，未发现读地址/控制例外。该检查受max_path限制，不单独作为全覆盖证明。
- 只读审计session96895已结束：dump_net_path拒绝该实例名，未导出连接；首次export_timing_constraint因COMPILE上下文查找失败，后续命令被工具错误状态跳过。失败日志保留。显式指定routed ADF的网表导出session44555正在运行，未修改原175MHz物理工程。
- 新鲜回归均结束：四项子系统PASS；真实UART加载+缓存及非缓存128KiB DDR模型stress+NPU算术/raw GEMM/DMA/IRQ PASS，34514304周期；GUI模型预装主体镜像、全镜像CRC、DDR取指和FreeRTOS入口PASS，范围不含完整串口应用传输、LCD/触摸或板测。
- 第一次约束诊断session28701已结束；`-through RAM单元`会把CLK端点包含为through节点，产生STA-3013，明确弃用。下一轮仅使用实际RAM写时钟引脚，保留读地址/控制同域检查；不重综合、不扫Seed、不扩容。
- 当前无合格bitstream，新SoC所有实板/实际频率/CoreMark/HDMI/触摸和用户验收仍PENDING。禁止Push。

## 23:55 接续：合法合并 SCF 实现与新 GUI 启动通过

- 唯一PDS session43988，候选`A:/PDS-D750-soc125-hdmi180-20261022-b4d128`，已完成布局并进入布线。实际仅加载唯一`soc_combined_review.scf`，映射34条、0错误/0严重警告/0警告；最终多角STA仍PENDING。
- `sim-gui-preload-r2/RESULT.json` PASS：同候选GUI125 r2包SHA256 `3939db1f250335e2984cef006a4ea19e88d9b492c08967eee05a21eaa2ca9a31`，真实SRAM UART加载、XSD1首尾包、127696B全应用CRC、126772个DDR取指周期和FreeRTOS调度入口；总21695888周期含加载。主体应用预装DDR模型，**不证明完整UART传输、LCD/GT911或实板**。
- 旧`io-r2/sim-gui-uart-r4`完整GUI串口传输回归因2400秒超时结束（exit124），保留部分ACK及失败日志，不冒充成功或硬件功能错误。
- 新候选`sim-subsystems-r1/RESULT.json`四项endpoint/NPU SoC/共享DMA/视频DMA均PASS。CPU+NPU/非缓存DDR真实UART回归session98288正在运行，复用同输入编译库，不复用旧候选PASS。固件仍为已冻结128KiB双窗口stress和NPU Golden程序。
- 远端SSH实际可用，JTAG/UART尚未操作。等待最终STA与CDC/IO覆盖审查后才生成匹配bitstream、共享锁易失JTAG。禁止Push。

## 23:38 接续：发现单 SCF 限制，合并 CDC 与慢速 IO 后重映射

- HDMI 反相新候选综合与 map 已完成，Boot/NPU ROM 静态 INIT 审计 PASS；map 资源 LUT83091.5、LUTRAM2857、DRM360.5、FF87735。尚无合格新 STA 或 bitstream。
- 复核 map 日志发现 `PhysicalConstraintEditor-4040: Only one .scf file can be added`：新增 protocol IO SCF 替换了 CDC SCF，实际只加载4条约束。这是无效映射，不作为时序证据；已停止本人刚启动的 session38200 布局进程树，保留日志，避免浪费完整 P&R。
- `prepare_soc150_map_cdc.tcl`改为将 CDC30条与IO4条合并成唯一`soc_combined_review.scf`，从同一已完成综合续map/P&R，无需重复综合。必须检查34条接受情况及最终端点覆盖。
- 映射只读查询已确认B通道4个真实RAM与2个反相捕获FF，不能声称优化消失；移除本工具不支持的`get_object_name`，最终仍需核对STA中的B源告警。
- GUI双级UART回归session90501仍在运行，约98M周期，正在传输127184B应用；不是卡死或实板PASS。GUI125 r2运行包已构建，修正日志CPU频率并增加LCD至少100ns保持间隔，尚未回归/板测。
- CPU125/NPU50/NPU1/4x128/Cache/R0off不变，不扩容、不扫Seed、不Push。新SoC全部实板及用户现场确认仍PENDING。

## 23:22 接续：125 MHz 已取得最终 STA，正在修复 HDMI 真实 Hold

- `soc125-accfix.../io-r2`完整P&R已结束，`STA_SUMMARY.json`为FAIL，不能生成合格bitstream。CPU同域Slow Setup +459ps、Fast Hold +27ps、Slow Recovery +727ps；104653个CPU同域Setup/Hold端点保留。
- 剩余：HDMI27输出Slow/Fast Hold -2.568/-1.584ns；CPU→DDR FIFO payload两个反相寄存器Hold最差-1.389ns。HDMI捕获时钟已传播到真实输出pad，不能删掉IO检查。另有B通道两条SCF无有效起点，必须检查映射结构，不能忽略告警。
- 新候选`A:/PDS-D750-soc125-hdmi180-20261022-b4d128`于23:16进入综合，session92340。名称hdmi180表示HDMI转发时钟相位180度，**不是CPU180MHz**。CPU125/NPU50/NPU1/4x128/Cache/R0off保持；实际RTL将pixclk_out反相，FDC同步使用-invert。预计半周期窗口同时解决HDMI Hold并保留Setup，必须以新多角STA确认。
- FIFO补充SCF改用精确RAM单元起点→真实接收时钟，覆盖packing产生的反相捕获FF；仅RAM写时钟payload启动路径豁免异步Hold，rd_bin→RADDR、CE及同域仍计时。新SCF尚未映射或完成STA，不宣称生效。
- 新真实UART→CPU/非缓存DDR模型/NPU回归PASS：`io-r2/sim-uncached-uart-r1/RESULT.json`，34514304周期（含UART传输），DDR_R82953/W75106、NPU grants19。保留缓存测试并新增0x90020000非缓存128KiB双模式stress；不是物理DDR或实板PASS。
- GUI双级UART/XSD1→DDR取指回归session90501仍运行；不重复启动。新SoC合格bitstream、全部实板、CoreMark、真实HDMI人脸画框和触摸并发仍PENDING。当前只做最小Hold修复与IO/CDC审查，不扩容Scratchpad、不扫Seed、不Push。

## 23:06 接续：125 MHz 完整布线完成，正在修复 Hold 并等待最终多角 STA

- 当前唯一PDS：`A:/PDS-D750-soc125-accfix-20261022-b4d128/io-r2`，exec session40749，已完成综合、CDC SCF映射、布局和布线，正在route_optimize。最终STA仍PENDING；不以布局估算或流程返回值宣称合格。
- 综合资源：LUT82980、LUTRAM2867、DRM360.5/415、FF88100、APM261；map后LUT82918、LUTRAM2857、FF87919，分别对应不同阶段，不混用。Boot80个DRM及NPU3张表/94个具名ROM静态INIT审计PASS。证据`BOOT_NPU_ROM_INIT_AUDIT.json`。
- `RTL_EQUIVALENCE_AUDIT.json`核对526个输入与综合选项，只有初始FDC变化；RTL/IP/PLL/ROM与父125候选五项PASS回归一致。io-r2 manifest SHA256 `d0a51aa399725392fe019c140f32809c8150bad8fb10f88043155341cec2e9b2`。这只允许引用同一RTL的子系统结果，不继承STA或实板资格。
- 新真实UART→SRAM二级loader→XSD1→DDR GUI回归正在运行，session90501，`sim-gui-uart-r4`。首轮测试监视器误用SV的CR/LF字符串匹配，r3逐字节证据证明二级loader实际输出完整READY；r4已改为显式0x0d/0x0a，目前进入DDR应用传输。保留失败日志，不把监视器错误说成硬件故障。GUI bundle已有1620B SRAM loader和127184B DDR应用，不需要新造协议。
- 修正板测固件覆盖缺口：原128KiB stress位于私有缓存窗口，不能单独证明物理DDR；新增非缓存`0x90020000`两种模式读写，保留`0x84400000`缓存访问和NPU Golden。远端构建PASS，新固件SHA256 `9e547d3ae62253e9b42328758ba11e38bac134011b8deb24339a58b655c9e6dc`，地址0加载包SHA256 `007e65e8170141e34a2eab55e96acad3d3ec7cafa88032b728ae7193491bf23d`。新真实UART/CPU/NPU回归session90666，`sim-uncached-uart-r1`，结果待完成。
- 远端Windows SSH只读预检成功，COM7与JTAG工具存在，未见活动下载器；未取锁、未配置板卡。无合格新bitstream，所有新SoC实板验收仍PENDING。后续必须先审查CPU/DDR/CDC/HDMI/SD等完整覆盖，再生成bitstream；不Push。

## 22:46 接续：125 MHz 综合已换用初始 HDMI FDC，保留真实时序门禁

- 唯一在途 PDS：`A:/PDS-D750-soc125-accfix-20261022-b4d128/io-r2/synth.tcl`，exec session26245，父/综合子 PID91364/103736（恢复时重新查询）。正在 tech-mapping phase 2。最大16线程，不重复启动；无在途 ModelSim。
- 父目录125候选综合资源合法：LUT82980、LUTRAM2867、DRM360.5/415、FF88100、APM261；五项冻结RTL回归和Boot/NPU ROM静态INIT审计PASS。它第一次HDMI SCF映射失败：wrapper pin在map阶段不可查询、同名clock group不能覆盖，保留原始失败日志。
- `io-r2`仅修订初始FDC：在异步组之前定义HDMI转发时钟`hdmi_pix_pad`，与`pix_clk`放同一组，加入MS7210数据手册Setup/Hold及0.5ns板级偏斜预算。最终必须看到27个像素输出端点和实际pad clock latency；预算待PCB/实测核对，不能以约束文本代替覆盖或板测。
- 生成CDC SCF时使用RAM单元起点，不加载失败的HDMI SCF。映射脚本遇到该失败文件将明确拒绝，避免自动继承。新映射/STA仍需证明RAM payload边界有效、读地址/CE与CPU同域计时保留。
- 150MHz真实Setup/Recovery失败保持原结论；Recovery源和终点都属于core_clk，不允许用异步CDC例外隐藏。125MHz完整P&R尚未执行，无合格新bitstream、无新板测。
- 125MHz FreeRTOS/LCD GUI已在真实远端Windows工具链编译：`C:/Users/xj_desktop/d750_v06_runtime_20261022/gui125-runtime-r1/GUI_BUILD_RESULT.json`，binary SHA256 `d8c82f2a7fd91156a7a3092f435d2b15bd0f1343715f78ba761d5962b2f6aa9b`。链接地址0x84300000，不能通过仅支持64KiB SRAM的硬件loader直接运行；DDR二级加载、CoreMark、LCD/触摸板测仍PENDING。
- HEAD仍为98815cc，本地ahead15，未Push。下一步：完成io-r2综合/INIT审计→仅CDC SCF→完整P&R/多角STA与IO覆盖→全部合格后匹配bitstream和共享锁板测。不扩大Scratchpad、不扫Seed、不削Cache。

## 22:24 接续：150 MHz 真实 STA 失败，125 MHz 完整功能候选进入综合

- 当前 HEAD `98815cc`，开发分支本地领先已记录远端15个提交；未Push。继续遵守现场验收门禁，不操作main或历史分支。
- `soc150-accfix-20261022-b4d128`完整P&R结束，STA **FAIL**：Slow CPU→DDR Setup -1.310ns、DDR→CPU Setup -1.846ns、Fast CPU→DDR Hold -1.394ns、CPU同域Setup -0.817ns/1053失败端点、Recovery -0.484ns/52失败端点。资源合法不代表时序或实板通过；原始`STA_SUMMARY.json`和物理数据库保留。
- 独立已布线副本`A:/PDS-D750-soc150-cdc-cell-20261022-r1`诊断结束：按实际RAM单元选择8ns payload边界后，仅剩CPU同域Setup/Recovery违例，CPU同域102974端点保留。原WCLK引脚SCF没有映射到拆分后的RAM CLK，B通道还有SDC-2039。`STA_CELL_DIAGNOSTIC.json`仅为诊断结果，IO覆盖仍PENDING，不能生成合格bitstream。SCF生成器已改为RAM单元起点，待新映射/P&R证实。
- 真实CPU125/NPU50/NPU=1、4x128、Cache不变、R0诊断回传关闭候选已冻结到`A:/PDS-D750-soc125-accfix-20261022-b4d128`。使用真实cpu125 PLL/FDC与125MHz UART/SD时基；SD实际分频为CPU/4（31.25MHz），此前150MHz FDC的除3已在开发模板修正为除4。冻结输入manifest SHA256 `f04d169c547afdbc2e51c44fc59521bc0c3aca9818383c9bcdbb33cb7555740e`。
- 125MHz五项子系统ModelSim **PASS**，含冻结GUI Boot的真实串口RX/CRC/字节AXI加载、CPU/NPU Golden、128KiB DDR模型stress、共享DMA及视频DMA。CPU测试25852187周期包含UART传输，不是CoreMark；物理DDR、LCD/触摸、整机与实板仍PENDING。证据`sim-full/RESULT.json`，loader SHA256 `593111a74327377b91c7252ae89ec6353f08a7b8db9afa3a929c5894891415a4`。
- 当前唯一PDS：125MHz候选`synth.tcl`，exec session36617，父/compile子PID75308/99820（恢复时重新查询），日志`synth_stdout.log`，最大16线程。150诊断和ModelSim均已结束，禁止重复启动。下一步综合资源/初始化审计→修正SCF映射→完整P&R/多角STA与IO覆盖审查→匹配bitstream→共享锁易失JTAG。
- 尚无合格新bitstream。本轮没有SoC板测，CPU频率/CoreMark、物理DDR、NPU实算、USB→YuNet→Ethernet→DDR→HDMI、触摸并发和现场验收全部PENDING。Scratchpad扩容与Seed扫描暂停，4-bank固定bank6/7自动卷积限制继续保留。

## 21:56 接续：加速现有实现，补齐板测准备

- 唯一PDS仍为accfix 4x128/CPU150/NPU50完整实现，session68352，父/route子PID53420/87308（恢复时重新查询）。布局成功；普通网络已完成布线，常量网络正在收尾，尚无最终STA。Windows高性能电源计划，PDS最大16线程，实际router启用10进程；现有PDS优先级AboveNormal，不并发启动第二组PDS抢内存。
- `BOOT_NPU_ROM_INIT_AUDIT.json`静态审计PASS：80个Boot DRM、3张冻结NPU表、94个具名映射ROM实例无未知INIT；4096项Upsample除法/余数表逐项匹配。表路径在冻结输入内、哈希与manifest一致。此结果不证明映射连线等价或实板计算。
- `host/run_soc_bringup.py`改为同一共享锁内完成匹配`.sbit`易失JTAG、DONE检查、UART加载、DDR/NPU及测频，避免两次取锁之间被其他任务重新配置；增加时钟/CDC/IO覆盖审查门禁，禁止用报告内部PASS替代完整覆盖审查。三项无硬件边界测试PASS：未审查时序、异常JTAG链、无DONE均拒绝继续。修复中文临时目录Tcl编码问题。真实板测仍PENDING。
- 远端XIAOJUN SSH和配置工具只读预检PASS，未见活动下载器；未取锁或配置板卡。下一步等待真实多角STA，审计新SCF继承及同域/IO覆盖，再生成匹配bitstream并执行板测。未Commit、未Push。

## 21:34 接续：精确 SCF 已进入真实实现

- 累加修复版4x128综合PASS_RESOURCE：82896 LUT、2867 LUTRAM、360.5/415 DRM、86844 FF、261 APM，0 latch。Boot DRM静态INIT审计PASS（80实例，无X/Z，I/D平面分布一致）；不代表实板正确。
- 已查明PDS约束保存失败原因：Map DW的`save_constraints`仅保存物理PCF，本次输出空PCF；不保存新增时序约束。该失败副本已经由合法重新dev_map恢复，不复用空PCF。工具证据和官方手册UG990002第104页、UG990202第208-210页支持改用SCF。
- 新工具`tools/generate_soc150_cdc_scf.py`从PDS结构化综合网表解析实际实例和端口，生成显式端点SCF。保持已审查的8ns FIFO payload、4ns Gray、2ns skew及首级同步器/异步复位范围；RAM源只选WCLK，不豁免读地址/控制。SCF不使用DW诊断脚本的循环/proc/正则查询，避免SCF有限解析器误解。
- `accfix.../cdc_map_scf_r4_stdout.log`确认30条约束0错误/0严重警告/0警告，PCF恢复有效，映射ADF已生成。端点明细与哈希见`CDC_SCF_ENDPOINTS.json`。此前脚本重试和失败日志保留，不能把返回成功当成约束生效。
- 当前唯一PDS为完整P&R/多角STA，exec session68352，父/placement子PID53420/101436（恢复时重新检查），日志`accfix.../pnr_scf_stdout.log`。`D750_SOC_AFTER_CDC_MAP=1`跳过已审计的map，保留16线程、seed5及既有实现选项。尚未取得新STA结果或合格bitstream。
- 新增`host/run_soc_bringup.py`供真实Windows板测：复用已有访问锁/UART Loader，地址0和256B包匹配RTL回归；检查匹配bitstream记录、DDR stress、NPU算术/raw GEMM/DMA/IRQ标记及Windows QPC独立测频。只完成语法/CLI检查，实际板测仍PENDING。CoreMark、HDMI、触摸及现场确认不由该脚本代替。
- 下一步取得真实STA并核对约束覆盖，再推进匹配bitstream和板测；Scratchpad扩容仍待物理A/B，不提前改变正式默认。现场验收前禁止Push。

## 21:10 接续：累加仲裁修复与映射阶段 CDC 约束实验

- 当前唯一 PDS 为 `A:/PDS-D750-soc150-accfix-20261022-b4d128/synth.tcl`，exec session36409，父/子 PID74884/97248（恢复时重新查询）。CPU150/NPU50 MHz、NPU=1、4x128、R0诊断回传关闭、CPU Cache未削减；包含Boot写入流水化与NPU累加仲裁修复。Windows已经是高性能电源计划，PDS最大16线程；不并发启动第二组完整实现争抢内存。
- 同等K192分块测试发现旧RTL在第二块`accumulate=1`时死锁：非shadow A读口在没有实际A请求时仍阻塞累加读。修复仅在真实A请求存在时保留A优先级，无A请求时让累加读通过。三配置Golden及五项子系统ModelSim全部PASS，证据`accfix.../scratchpad-equal-k-r1/RESULT.json`、`sim-full/RESULT.json`；旧失败日志保留。
- K192端到端NPU周期：4x128分块1700、8x128分块1700、4x256同样分块1702、4x256直接1427；DDR读/写均6144/1024B。4x256直接计算相对4x128分块减少约16.06%周期，**仅DDR模型仿真，不是实板吞吐提升**。K64三者仍791周期；正式默认仍4x128，未选赢家。
- 新候选冻结清单SHA256：`d33adcb8935541a75fdf50a125fd6776976978c8b18e25f208717a467093be2d`。五项回归CPU测试30465477周期包含真实UART传输，不是CoreMark性能。新候选综合/P&R/STA、bitstream及全部SoC板测仍待完成。
- Bootstage对照综合结束：LUT83137、LUTRAM2867、DRM360.5、FF86857、APM261，未P&R。此前三配置资源对照属于累加仲裁修复前，不能冒充新RTL的物理对照。
- CDC路由工作区`save_constraints`后，新进程读取保存ADF报`E: carry inst is not placed.`，日志`A:/PDS-D750-soc150-cdc-workspace-20261022-r1/resta_saved_adf_stdout.log`。该方法失败，仅影响诊断副本，原物理工程未修改。
- 下一条执行链：综合完成后，设置`D750_SOC_CANDIDATE=A:/PDS-D750-soc150-accfix-20261022-b4d128`，运行`designs/v0.6.0-d750-175-camera-touch-integration/tools/prepare_soc150_map_cdc.tcl`；确认映射阶段补充约束全部非空、导出正确并保存成功，再设置`D750_SOC_AFTER_CDC_MAP=1`运行`tools/resume_soc150_pnr.tcl`。必须验证新进程继承约束及真实多角STA，不能沿用路由诊断PASS。
- 无合格新bitstream，不能上板冒险。现场人脸画框验收及上传门禁保持不变；本轮未Commit、未Push，main及原175MHz物理基线未改动。

## 20:48 接续：Boot SRAM 修复综合与 CDC 精确诊断

- 已确认没有遗留 PDS/ModelSim 进程；CDC r6 诊断结束、exit0。`A:/PDS-D750-soc150-cdc-workspace-20261022-r1/STA_DIAGNOSTIC_R4.json`仅剩 Slow Setup：CPU -0.809ns/781端点、DDR PHY -0.038ns/2端点、RGMII RX -0.090ns/1端点。CPU同域覆盖仍为102856端点。无空集合、SDC-2040或STA-3006告警；IO未约束告警仍待审计。该报告是原物理数据库的诊断重STA，不是新P&R、合格bitstream或板测。
- 原4x128综合/P&R失败基线已保留，不覆盖。新`A:/PDS-D750-soc150-bootstage-20261022-b4d128`仅改变Boot SRAM字节写合并：合并结果先寄存再写入I/D两份RAM，BVALID在真正写入后产生；CPU核心、Cache、PLL、Scratchpad和视频参数不变。
- 新候选五项ModelSim PASS，包括真实UART RX/CRC/字节AXI加载、两份SRAM镜像校验、DDR模型stress、CPU+NPU Golden、共享DMA和视频DMA。证据`bootstage.../sim/RESULT.json`；总30465477周期包含UART传输，不是CoreMark。物理DDR及板测PENDING。
- 当前唯一PDS为`bootstage.../synth.tcl`，exec session40503，日志`synth_stdout.log`。恢复时先核对进程，禁止重复启动。综合后先查询约束持久化入口，再执行完整P&R及多角STA。
- Scratchpad正式默认仍4x128；8x128、4x256只有RTL和综合资源比较，尚无P&R或同任务加速结论，不提前选赢家。现场验收前禁止Push。

## 20:28 修复版基线物理结果与工具入口

- 修复版4x128完整综合、P&R、多角STA已结束，session78904 exit0；工具流程完成不等于时序合格。新`b4d128/STA_SUMMARY.json`确认最差Setup -1.733ns、Hold -1.485ns、Recovery -1.518ns，CPU同域Setup -0.809ns。未生成合格bitstream，板测仍PENDING。
- CPU最差路径为Boot SRAM读改写合并后跨RAM复制，约75.4%数据延迟来自布线；另有CPU核心旁路路径。DDR FIFO payload、B044/W0 Gray首级和复位链跨域约束须实际生效后重审；DDR PHY另有-38ps、RX同域另有-90ps真实Setup违例，不能用CDC例外掩盖。
- PDS实际支持`open_design -action route_optimize`，在载入工作区后`get_cells/get_pins/export_timing_constraint/save_adif/report_path_timing`可用；`open_dw/open_rce`不在Shell命令集中，给`open_design`传`-file/-shell_mode`组合触发Wrong option data type崩溃。失败日志保留。新诊断副本`A:/PDS-D750-soc150-cdc-workspace-20261022-r1`补齐冻结input与rtp.adf，只操作副本。
- 当前唯一PDS为诊断`apply_constraints.tcl`，session27239；等待导出有效约束及重STA，尚未宣称补充CDC约束生效。
- 远端SSH只读预检PASS，主机Xiaojun、COM7存在。未取板锁、未下载、未修改现有演示；远端另有NPU综合进程，不干预。

## 20:16 接续检查

- 唯一PDS父PID100848、route子PID47948，正在完成修复版4x128完整布线；未重复启动，尚无最终STA结论。
- 真实UART回归已结束且PASS：`b4d128/sim-real-uart-r2/RESULT.json`。从冻结GUI Boot出发，实际921600串口RX、BREAK/PING、256B分包、CRC及字节AXI写入均经过仿真；没有预填充SRAM或删去CPU断言。`CPU_NPU_PASS cycles=30449839`，包含串口传输，不是CoreMark或纯程序周期。随后128KiB DDR模型stress、native算术及raw LOAD/GEMM/STORE独立Golden通过；物理DDR、实板、完整SoC仍PENDING。
- SRAM安全加载包地址为0，包内保留0x2000程序入口；低8KiB由加载器显式写零，SHA256 `a06dea3450044adea92f01e012153eadd29f78ef6375476884563b8a4a3a8ba1`。旧失败和诊断填充证据保持不变。
- 继续取得4x128最终多角STA并定位真实CDC/CPU路径；扩容候选未P&R，不提前选正式配置。发布门禁保持生效。

## 20:10 当前运行与新证据

- 三组综合均已完成且资源合法：4x128为83135 LUT/2867 LUTRAM/360.5 DRM，8x128为85120/2958/386.5，4x256为83543/2967/360.5；详细单参数审计与Golden比较见`designs/v0.6.0-d750-175-camera-touch-integration/docs/SCRATCHPAD_AB_20261022_CN.md`。正式默认仍4x128，未选最终配置。
- 唯一PDS为修复后4x128完整P&R：exec session78904，父PID100848，place子PID101780（恢复时重新检查），日志`b4d128/pnr_stdout.log`。保留正在运行的工程，不重复启动。
- ModelSim session13652已完成，exit0；真实UART加载及后续CPU/NPU Golden PASS，准确范围见20:16记录。
- Boot DRM静态INIT审计PASS，证据`b4d128/BOOT_DRM_INIT_AUDIT.json`；只证明初始化参数无X/Z、I/D平面分布一致，不是AXI/CPU/整机验证。单独抽取网表仿真因跨模块优化接口变化不可用，失败日志保留。
- CDC DW诊断：本机Shell与GUI脚本入口均返回`invalid command name open_dw`；直接DW调用未产生有效报告。所有诊断均未修改原物理数据库，未宣称补充约束生效。当前先取得修复4x128真实P&R/STA基线，再继续约束与CPU路径修复。

## 最新断点：修复版资源合法，8x128 综合进行中

- 修复版 `A:/PDS-D750-soc150-fifo-fix-20261022-b4d128` 综合完成：LUT 83135/159800、LUTRAM 2867/39500、DRM 360.5/415、FF 86826、APM 261，无缺失初始化错误；尚未 P&R。
- 唯一运行 PDS 为 `b8d128/synth.tcl`，exec session31523，父/子PID 87464/23064（恢复时重新检查）。4x256尚未综合。正式默认仍4x128，最终配置未选择。
- D420 trace显示有效提交仍在raw_command轮询，而推测取指进入未初始化低地址SRAM并传播X。空闲SRAM分别填0和FFFFFFFF后，两次CPU+NPU/DDR模型/算术与raw GEMM Golden均PASS，完全相同3024763周期。证据：`b4d128/sim-rawgemm128k-fill0/RESULT.json`、`sim-rawgemm128k-fillff/RESULT.json`；所有CPU断言保留。两次为诊断填充镜像，不能冒充真实Boot/Loader状态回归或实板PASS。
- 直接`add_constraint`再`report_timing -input_db_file`未使补充CDC约束生效，独立重STA结果未变；这是方法失败，不是时序改善。已准备`A:/PDS-D750-soc150-cdc-dw-20261022-r1/launch.tcl`，待PDS空闲后尝试官方DW方式显式加载约束，必须检查集合非空、约束导出及目标路径。
- 旧`meminit-r1`已布线但STA失败且未包含FIFO修复，仅作不可覆盖的物理/CDC诊断对照；无合格新bitstream，全部整机板测PENDING，禁止Push。

## 19:32 排障记录：深层 CPU+NPU 回归触发 D420

- 新 raw GEMM SRAM 固件已远端编译，CPU 实际执行到约261万周期时触发 `D420 equality state mismatch E2 lane1 feed0 RS1`。证据：`A:/PDS-D750-soc150-fifo-fix-20261022-b4d128/sim-rawgemm128k-r2/RESULT.json` 及 `cpu_npu.log`。该新回归为 **FAIL**，不得用先前较短回归 PASS 替代；未删除断言、未上板。
- 正在增加只读半周期 trace，定位流水级 ready、寄存器号、比较状态与实际 hazard 使用条件。先查明是否为真实功能风险，再推进新固件板测。
- Scratchpad 扩展 Golden 证据更新为 `scratchpad-ab-r3/RESULT.json`，三配置覆盖 raw GEMM、ADD、COPY、Upsample、MaxPool、INT32 ReLU及越界拒绝。模型范围内 PASS，不是整机/实板结论。
- 修复后4x128综合约19:30完成计算阶段，等待父进程保存最终结果；PDS继续串行。下一项为已布线基线的独立 CDC 约束诊断重STA，不修改原数据库。

## 最新实测：基线 P&R 完成但 STA FAIL，Scratchpad 参数化缺陷已修复

- `soc150-meminit-20261022-r1` 已完成 route/route_optimize/多角 STA，session35469 已结束。资源合法，但 STA **FAIL**：Slow Setup 最差 -1.739 ns，Fast Hold 最差 -1.360 ns，Slow Recovery -1.510 ns；CPU 同域 Setup -0.853 ns。报告在候选 `prj_tasks/pnr_1/report_timing/*.rtr`，精简解析 `STA_SUMMARY.json`。保留全部冻结输入与物理数据库，不生成正式 bitstream。
- 新增真实端到端 raw LOAD/GEMM/STORE 测试，发现缩减 BANK_W/ADDR_W 后 FIFO 拼接变窄、固定解码字段未变，tag 0x35 变为 0x0d。已在 v0.6 `bbl_npu_r3_core.sv` 修复：描述符验证和队列拼接保持3位bank/8位row，参数端口仅在验证后收窄；补充128深度 IM2COL 源边界检查。
- 修复候选 `A:\PDS-D750-soc150-fifo-fix-20261022-b4d128` 五项子系统 ModelSim PASS；单元及 MMIO/CDC/DMA+DDR模型 A/B Golden 全部 PASS，证据 `scratchpad-ab-r2/RESULT.json`。这不是实板或整机 PASS。
- 同一 K64 GEMM 三配置均791 NPU周期、DDR读2048B/写1024B；单元计算均167周期，没有测得扩容加速。4x256可直接执行K192（1427端到端周期），4x128/8x128按边界拒绝；8x128可执行现有固定bank6/7的1x1卷积（217周期，Golden PASS），两种4bank配置明确不支持该自动调度。不能提前定型8x128。
- 越界bank、row及末行跨界均验证拒绝且无DDR流量；非法描述符的core状态码为1，依赖错误为3，测试按实际协议区分。
- 已冻结同修复的 `...-b8d128` / `...-b4d256`；CPU150/NPU50、PLL/FDC、Cache、视频和综合选项相同，只改BANKS或DEPTH。正式源仍4x128。
- 当前唯一PDS为修复后4x128综合，exec session1797，日志 `...-b4d128/synth_stdout.log`。PDS继续串行；资源结果出来后进行受控资源对照。先审计真实CDC路径与CPU分支→L1I RAM路径，再修物理约束，不扫Seed、不制造时序豁免。
- 所有当前SoC板测、CoreMark、HDMI人脸画框、LCD/GT911并发、用户现场确认仍PENDING。禁止Push。

## 最新断点：冻结 SoC150 / NPU50 / NPU=1

- 恢复时 HEAD `710f67e`，领先缓存远端 14 个提交；禁止 Push 的门禁继续生效。
- 当前策略为完整 SoC 功能优先；原175 MHz CPU、main和历史工程只读。
- nativepacked8 综合仍超限：LUT183285、LUTRAM87299、DRM414.5。
- 已发现实际150 MHz顶层默认开启R0诊断回传，FIFO为524288×18。阶段一关闭 ENABLE_R0_RETURN，备用R0_FIFO_ADDR_WIDTH=16；保留摄像头RX、DDR→HDMI、CPU Cache、NPU=1。
- R0off 初步综合LUT74280/LUTRAM2545/DRM331.5，但发现Boot/NPU ROM初始化文件打开失败，**不具备正式资格**。已停止本轮据此启动的P&R，保留日志。旧 pds_synth_npu125.log 也有同类警告，旧板测仅保留阶段证据。
- 新工具 tools/prepare_soc150_candidate.py 冻结526个输入和SHA256，只在副本改Boot/NPU ROM绝对路径。
- 唯一在途物理候选：`A:\PDS-D750-soc150-meminit-20261022-r1`，工程SOC150_NPU1.pds；CPU PLL/FDC150 MHz、NPU50 MHz、NPU=1、R0诊断关闭、CPU Cache未削减。
- 初始化修复后的综合已完成：LUT 81420/159800、LUTRAM 2569/39500、DRM 360.5/415、寄存器86403、APM261；新日志未发现Boot/NPU ROM打开失败。
- P&R正在运行：exec session35469，入口tools/resume_soc150_pnr.tcl，日志pnr_stdout.log；seed5/decongestion1/refine50/16线程。已完成placement并进入routing，最终多角STA仍PENDING，禁止重复启动。
- 本轮冻结RTL五项ModelSim PASS：endpoint、NPU SoC、CPU+NPU、共享DMA、视频DMA。证据 `A:\PDS-D750-soc150-meminit-20261022-r1\sim-r2\RESULT.json`。DDR用模型，不是整机/实板PASS；第一次库路径失败保留在sim。
- 新SRAM板测固件128KiB版本回归PASS：2394332周期、DDR_R17140/W8767、NPU grants11、IRQ10210周期。证据sim-bringup-128k/RESULT.json；1MiB版仅编译，先前仿真超时，不冒充实板压力测试。
- 新增带算术Golden的128KiB板测固件回归PASS：2530847周期、MMIO写343/读27、DDR_R17157/W8800、NPU grants13；包含64个有符号INT8乘法/移位/饱和/LUT结果和NPU IRQ pending检查。证据sim-bringup-arithmetic128k/RESULT.json；不是实板PASS。
- GUI150构建PASS（未板测）：tools/build_soc_gui.py仅在独立副本中适配150MHz时基和NPU1/主机YuNet标识；历史v0.5触摸源码未修改。远端gui150-r1/GUI_BUILD_RESULT.json，二进制SHA256为5bb6e5eca8bd1465e70a293b8df2b7d3053c821157d020cffd2ec01ee92ebdb8。
- DDR地址已核对：视频local0..0x03ffffff，NPU偏移由后端加0x10000000，CPU shared0x90000000与视频不重叠。测试私有地址从与GUI帧缓冲重叠的0x84060000迁至0x84500000。
- 用户新增Scratchpad对照要求已写入ACTIVE_GOAL：先保住4x128基线，后续只改一个参数比较8x128和4x256，不预设胜者、不耽误整机板测；原生tensor测试不访问该scratchpad，不能用它声称扩容提升。
- 已查明冻结Boot实际是FreeRTOS GUI，含XINGSHU_GUI_READY而不含XBU1/XSBI加载器。旧脚本等待XINGSHU_BOOT_V1 READY的流程不适用。新增build_soc_bringup.py通过硬件SRAM loader直接加载0x2000，保留NPU Golden/DMA并增加DDR stress、trap输出和mcycle测频；尚未板测。
- 远端SSH、COM7、USB摄像头、cv2、GCC和JTAG工具可用。实际网卡为169.254.188.46、MAC A4-0C-66-16-EE-E1、1Gbps；板卡169.254.82.2。已按现有MAC仅设置ActiveStore邻居，未改IP/路由。运行包C:/Users/xj_desktop/d750_v06_runtime_20261022。
- 远端真实USB摄像头短测完成（无人脸、未发板卡视频）：1280x720约6fps，未证明人脸跟踪/HDMI。修复YuNet置信度列错误（使用第14列而不是关键点坐标），网卡guard通过。摄像头探针已退出，未占用板卡。
- 下一步：确认资源/初始化 → 从本轮综合网表续P&R/多角STA → 匹配bitstream → 共享锁远端实板Boot/测频/DDR/CoreMark/NPU → 真实USB摄像头YuNet/HDMI与触摸并发 → 用户现场确认。
- 完整顶层Boot/触摸回归、P&R/STA、匹配bitstream及所有当前SoC实板验收仍PENDING；不继承独立175 MHz成绩。

## 以下为旧实验历史（不代表当前状态）

## 已完成

- 工作树：`A:\PDS-D750-175-camera-touch`；分支：`feat/d750-175-camera-touch-integration`。
- 本地 HEAD：`92aa60c`；相对远端领先 13 个提交。现场验收前禁止 GitHub push、合并 main、Tag、Release 和删除分支。
- 已确认工具：`A:\pango\PDS_2025.2-ads\bin\pds_shell.exe`、`A:\modletech64_2020.4\win64\vsim.exe`。
- 顶层保持 `ENABLE_NPU=1`；CPU/NPU、NPU endpoint、共享 DMA、视频 DMA/LCD/触摸的既有仿真证据保留。
- NPU=1/175 MHz 综合资源失败：LUT 208432/159800（130.43%）、LUTRAM 104185/39500（263.76%）、DRM 414.5/415（99.88%）；未进入 P&R。
- 旧 `npu150d` 已淘汰：脚本为 150 MHz FDC，但顶层实际使用 `cpu175_pll`，其资源数字不具备正式资格。

## 最近实验

- `A:\PDS-D750-pds-scratch-150-fix2-20261022` 是 PLL/FDC 修正后的 NPU=1/150 MHz 候选。
- 顶层 `colorbar2hdmi_ddr_test_150.sv` 使用 `cpu150_pll`，UART/SD 参数为 150 MHz，约束为 `main150_npu_d_strict.fdc`。
- Compile PASS，但 synthesis FAIL_RESOURCE：LUT 208952/159800（130.76%）、LUTRAM 104185/39500（263.76%）、DRM 414.5/415（99.88%）。P&R 未启动。
- 证据日志：`A:\PDS-D750-pds-scratch-150-fix2-20261022\stdout.log`。

## 当前判断

降低 CPU 频率没有解决面积问题：150 MHz 与 175 MHz 的 NPU=1 综合 LUTRAM 均约 104k，瓶颈来自 NPU 存储和并行结构映射，而不是 CPU 时序。CPU L1/L2、175 MHz 物理基线和真实时序约束保持不变。

## 下一步

1. 按综合层级定位 NPU scratchpad bank、mesh accumulator、IM2COL/window、weight/activation/cache 和 post-processing RAM 的重复实例。
2. 选择单一受控 RTL 面积实验，允许降低 NPU 并行度、缓存规模或吞吐，但保持 ENABLE_NPU=1、Golden 结果、DMA/MMIO/IRQ 接口和 CPU Cache 不变。
3. 先运行与正式配置一致的 ModelSim/NPU Golden 回归，再重新综合比较 LUT/LUTRAM/DRM/APM。
4. 只有资源进入器件容量后，才执行完整 P&R、多角 STA、匹配 bitstream 和共享板卡验证。
5. 最终仍需同一候选完成 CPU/DDR/CoreMark、NPU 真实计算、USB 摄像头→Ethernet→DDR→HDMI、LCD/GT911 并发，并等待用户现场确认；确认前不上传 GitHub。

## 状态

- PDS/bitstream：PENDING（当前两个候选均资源失败）。
- FPGA CPU/DDR/CoreMark：PENDING。
- FPGA NPU 实际计算：PENDING。
- USB 摄像头到物理 HDMI 人脸画框：PENDING。
- LCD/GT911 与 CPU+NPU+视频并发：PENDING。
- 原始 175 MHz CPU PDS 数据库和历史 verified 工程保持只读。
