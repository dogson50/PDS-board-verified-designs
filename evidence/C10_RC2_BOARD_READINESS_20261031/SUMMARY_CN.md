# RC2 首次受控上板准备

**决策：KEEP 独立 HDMI 相位修复版本；没有生成或烧录新 bitstream。** 原 RC1、原 RC2 三帧联合仿真与物理数据库、V1、CPU175 均保留；本轮不重跑 Graph74、长 SD 仿真或 Seed。

## 已消除的技术阻塞

原 RC2 数据与转发时钟同相，历史 `-invert` 与实际电路不符。真实采样事件诊断覆盖全部27端点，Hold最差 Slow/Fast为−2.102/−1.692ns。隔离 `rc2_hdmi_centered_r1` 仅实际反相转发时钟，OSD仍正沿驱动；网表 LUT1 反相器和 FDC `-invert` 一致。MS7210公开SDR波形采用上升沿采样，setup/hold为0.879/0.220ns；原IO数值预算不变，未伪造反相或添加HDMI例外。

| 本候选实际布线后检查 | Slow | Fast |
| --- | ---: | ---: |
| HDMI Setup，27/27端点 | +5.549ns | +5.146ns |
| HDMI Hold，27/27端点 | +3.117ns | +4.591ns |
| CPU同域Setup/Hold | +0.513/+0.036ns | +2.227/+0.027ns |
| NPU同域Setup/Hold | +1.004/+0.032ns | +7.697/+0.021ns |

四组HDMI均为真实 `pix_clk → hdmi_pix_pad`、rise-rise、半周期6.734ns，无例外、TNS=0。全部已报告Setup/Hold/Recovery/Removal/MPW/skew、既有CDC和视频边界检查通过。14条旧综合RAM别名启动诊断导致的严格收集拒绝保留；显式routed名称入口正确加载，只收集已完成报告，没有重STA。IO仍包含未经PCB确认的±0.5ns预算，以上不是PCB正式签核。

资源为 **55603 LUT、48335 FF、241.5 DRM、156 APM、5501 LUTRAM**，相对原RC2为−69 LUT/−865 FF，其余不变。唯一同Seed5/decon1 Place：最坏279.47→258.06%，超100窗口50→44，但超200窗口8→9；线长823868→738328（−10.383%），不隐去局部恶化。Route原日志 **96337/96337**，0未布线/过用，265.938秒；Hold优化91.515秒。实际Boot INIT逐lane解码通过。优化ADF SHA256：`1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811`。

## 首次测试准备

- SSH可只读登录 `xj_desktop@xiaojun.tail1d9244.ts.net`。CP210x COM7和FTDI A/B设备Present/OK；远端PDS/NPU进程仍存在。尚未确认真实Cable II/JTAG链、板卡供电、921600新通信或占用许可，不能推断未上电。未打开UART、扫描JTAG、复位或占板。
- 旧CPU175 bitstream与独立验收SHA匹配，可作为CPU/DDR健康对照。优先使用已现场验收V1：526个冻结输入及产物、远端bit SHA均匹配；它的PASS不迁移给RC2。当前C10工作树不是V1源码快照，不能据此重建V1。
- 新RC2专用SRAM诊断，位于外部实验工作区的 `vision_video_r1/first_smoke_r1/smoke.bin`：真实CPU718964周期、24次取指突发，两个4KiB模式写入/uncached读回，AW/AR/B=2048/2048/2048。外部UART61字节、独立CRC `48715463`、物理DDR逐字节/guard/B排空全部通过。它仅获得组件仿真资格，诊断镜像通过仿真INIT安装；没有实际UART下载、原Boot→新应用、SD/NPU或BOARD资格。临时目录、库绑定和终止匹配失败均保留；正常完成被旧onbreak处理器返回3的原日志也保留，以唯一终态标记/全部断言/零错误严格只读收集，没有为改退出码重跑。
- 153个实际pad绑定、配置IO标准/VCCIO已核验；不等于新测供电轨。首次Boot/UART/DDR范围排除Ethernet，实际VM中6个TX输出全为0，维护时保持网线断开；RGMII正式签核仍PENDING。SD和HDMI分别升级测试，不把网口PCB偏斜或最终face模型当成旧镜像健康检查的前置条件。

## 剩余门禁与最短路径

**旧镜像健康检查**只待用户与占用者明确维护窗口许可，之后才可验证实际电源、Cable/JTAG、921600 UART和DDR。只使用已冻结且匹配板卡的镜像；不得写Flash/SD或覆盖非易失配置。

**新RC2 bitstream尚未放行**：需处理工具最终合法性/DRC资格，以及确认实际板卡修订与DDR/IO兼容性。Map的122条约束检查零诊断、Router零未布线/过用均有证据，但整个Map日志仍有DeviceMap2011/2018/2009历史同类critical诊断；没有独立DRC PASS。工具命令及本地手册未找到可核实的独立checker，不能虚构。HDMI相位和端点覆盖本身已不再是阻塞。

资料方面只向用户询问**目标核心板/底板型号与修订号丝印**：已检查本地、远端及公开676手册，仍不能确定该唯一身份。不同板型的DDR颗粒和PCB偏斜不混用。实际编程、复位、UART打开等占板操作需要用户和占用者批准；资料答复不构成该批准。

之后依次进行新RC2 Boot/UART/DDR、只读SD sector验证、HDMI视频，再进行真实SD模型/NPU多帧与外设竞争。最终face checkpoint/量化Golden和现场摄像头验收另列，80类参考模型不是人脸模型。

## 证据与复现

机器索引为本目录 `DELIVERY.json`；原始PDS/失败日志及测试镜像保存在外部 `A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/`。`rc2_hdmi_centered_r1`保存新候选全部物理阶段，`first_smoke_r1`保存组件测试及首次失败。仓库 `C10_RC2_HDMI_CENTERED_20261031`保存源/Boot/端点/STA/SHA索引。

只读复核入口：`py -3 experiments/vision_video/hdmi_centered.py hdmi_coverage`、`py -3 experiments/vision_video/board_readiness.py candidate`、`py -3 experiments/vision_video/first_smoke.py collect`、`py -3 experiments/vision_video/board_readiness.py closeout`。不要重新运行已完成物理阶段或smoke仿真。

本轮缓存清理 **0文件/0B**，删除清单为空。未Push/Merge/Tag，未自动编程；CPU175 GUI PID63304保留。
