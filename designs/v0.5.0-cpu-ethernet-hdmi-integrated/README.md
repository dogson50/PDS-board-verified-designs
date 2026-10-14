# v0.5.0 B044 + C09 集成候选

B044以太网视频已接入C09 RV32IM、Cache/L2、UART、SD和唯一DDR3/共享DMA。正式源在 `project/snapshot/source`，父版本和R17保持原样。CPU/DDR/SD/Cache及CoreMark已实板通过；视频与物理HDMI验收PENDING，整体仍是未验证集成候选。

## 当前验收结果

| 项目 | 状态与证据 |
|---|---|
| RGMII→UDP/RGB565→W0→DMA→200/125 MHz AXI CDC→DDR功能模型→R0→HDMI | **PASS**：1280×720、921600个像素完全一致；[日志](evidence/sim/rtl_20261014_195151_540064_54732/tb_video_joint.log) |
| CPU/Cache/UART/SD 与视频并发 | **PASS**：CPU输出6661个UART字节；原生SD读取512字节正确；SD与视频重叠1771像素；DDR AW18485/AR20526；最多5个B响应在途 |
| 多突发写响应所有权与末响应SLVERR | **PASS**：80/17/16/1拍；修复AW=5/B=1时提前完成的问题；[日志](evidence/sim/rtl_20261014_190146_167330/tb_fdma_write_responses.log) |
| L2/AXI、Boot burst与字节使能、真实UART多版本重载 | **PASS**；见[验证矩阵](docs/verification.md) |
| R0以太网回传容量、器件ODDR原语仿真、逐包FCS/像素 | **PASS**：两帧1843200像素、2634包，FIFO4096最高占用182；[日志](evidence/sim/rtl_20261014_194245_521523/tb_r0_capacity.log) |
| 四帧环形缓冲、W0/R0读写重叠与CPU自检 | **PASS**：1280×240，三槽复用、1228800像素，UART5643字节；[日志](evidence/sim/rtl_20261014_201613_417229_37244/tb_video_multiframe.log) |
| 两帧完整720p、CPU/SD/W0/R0同时负载 | **PASS**：1843200像素一致，SD读取1440次，22427次W2握手与W0/R0重叠，UART8197字节；[日志](evidence/sim/rtl_20261014_201138_149548_43492/tb_video_multiframe.log) |
| CoreMark功能CRC与退休计数 | **PASS**：e9f5/e714/1fd7/8e3a/e714；484215 cycles、248230 retired |
| 一次迭代ModelSim CoreMark性能 | **INVALID**：仅作为功能CRC回归 |
| 实板CoreMark长测 | **PASS**：四次10000迭代、每次约24秒；Boot **2.07677** / DDR **2.07258 CoreMark/MHz**，与C09基线基本一致；[实板报告](docs/board_results.md) |
| 实板CPU/UART/SD/DDR/Cache/L2 | **PASS**：三次下载Done=1，SD自动DDR应用、L2维护及五项应用检查通过 |
| 最终r12完整PDS构建 | **完成**：综合、布局、布线、时序及新bitstream；[构建日志](evidence/build/pds_console_20261014_r12.log) |
| CPU 200 MHz及已报告的时序检查 | **PASS**：CPU setup +0.065 ns，ref125 +0.500 ns；Slow/Fast全部六类检查非负；[完整结论](docs/ppa.md) |
| 外部HDMI/RGMII TX接收器时序预算 | **PENDING**，尚未完成全板级IO签核 |
| 三轮复位与CPU/视频恢复 | **PASS**：61440个不同图案像素，每轮独立UART自检；[日志](evidence/sim/rtl_20261014_200124_035156_62292/tb_video_joint.log) |
| 真摄像头、物理HDMI、实板FPS/像素/压力 | **PENDING** |

## 构建与候选产物

本轮保留 CPU 200 MHz目标。r12使用28,005 LUT、26,723 FF、162/415个DRM物理网格。R0回传FIFO缩至4096像素，配合L2数据RAM独立同步读端口，较早期r3节省157个DRM网格。另缩短预测器和TX控制路径，并精确修正复位释放链的置位引脚约束。

当前选中r12：[候选Bitstream](evidence/build/c09_b044_integrated_candidate.sbit)，9,188,552字节。归档时404项RTL/IP/约束/构建输入与r12清单一致；旧r3/r6/r7/r8/r9保留作历史失败证据。

```text
SHA256 4b19f871c35c16441bc5ffaded6afb4028de71f528dd52b189aa1bf240bf8b58
```

[产物元数据](evidence/build/selected_build.json)标记已报告时序PASS、实板部分通过和CANDIDATE_UNVERIFIED。全量时序报告保留为 `.rtr.gz`，摘要/异常表的 `.db.gz` 是压缩XML。[架构与连接图](docs/architecture.md)、[验证矩阵](docs/verification.md)、[资源/时序](docs/ppa.md)、[实板成绩](docs/board_results.md)和[后续实板入口](docs/board_acceptance.md)提供完整交接。

## 重现

从本目录运行；PDS 2025.2 build211867，ModelSim SE-64 2020.4：

```powershell
py -3 tools/generate_repeating_sd_firmware.py
py -3 tools/run_rtl_regressions.py --jobs 8
py -3 tools/run_rtl_regressions.py tb_fdma_write_responses tb_branch_predictor_equivalence tb_r0_capacity tb_coremark_crc_smoke
py -3 tools/run_rtl_regressions.py --param WITH_SD=1 --param H=1280 --param V=720 --param PIPELINED_B=1 --param DDR_B_DELAY=200 tb_video_joint
py -3 tools/run_rtl_regressions.py tb_video_multiframe
py -3 tools/run_rtl_regressions.py --param H=1280 --param V=720 --param FRAMES=2 tb_video_multiframe
py -3 tools/run_rtl_regressions.py --param ROUNDS=3 --param H=1280 --param V=16 --param PIPELINED_B=1 --param DDR_B_DELAY=200 tb_video_joint
py -3 tools/run_rtl_regressions.py --param WITH_SD=1 --param SD_REPEAT=1 --param H=1280 --param V=720 --param FRAMES=2 tb_video_multiframe
$env:CANDIDATE_BUILD_NAME='pds_build_reproduce'
$env:PNR_SEED='2'
& A:\pango\PDS_2025.2-ads\bin\pds_shell.exe -file project\pds\run_candidate_pnr.tcl
py -3 tools/analyze_pds_timing.py pds_build_reproduce --prefix reproduce
py -3 tools/summarize_pds_acceptance.py pds_build_reproduce --prefix reproduce
```

PDS `max_threads=16`，工具实际阶段上限：布局16路、布线10路、时序4路、bitstream2路。独立ModelSim使用隔离库/TEMP多进程并行；串行阶段不会持续占满16线程。GUI工程110项输入路径已静态核对，完整构建证据来自上述Tcl流程。

`project/sim`为早期独立模型，不能当作真实RTL或实板PASS。真实测试在`project/tests`。只有1280×720是本候选目标；640宽附加测试发现4KiB突发跨界，未宣称支持其他几何。DDR PHY电气模型、长期连续压力及板级HDMI/RGMII输出时序预算仍需补充。

本轮按共享字节锁与独占串口流程完成三次易失下载及CPU实板检查，结束后释放锁并恢复Boot/SD自动APP。视频直连网口未就绪、UDP5001被占用，因此视频实板测试PENDING。在完整实板验收前不创建或推送verified tag，也不将候选发布为已验证版本。

冻结父版SHA256复核全部通过：C09共1142项、B044共320项，见[父版校验](evidence/PARENT_SHA256.json)。候选工程、Bitstream和证据已推送至GitHub main，初次上传提交为 `404afbc`，见[Git检查](evidence/GIT_PREFLIGHT.json)。未创建verified tag或Release。[交付状态清单](docs/delivery_status.md)逐项说明已完成和待完成项目。
