# v0.5.0 B044 + C09 集成候选

B044 以太网视频已接入 C09 RV32IM、Cache/L2、UART、SD 和唯一 DDR3/共享 DMA。正式源在 `project/snapshot/source`；父版本和 R17 保持原样。本版本是未验证候选，实板验收全部 PENDING。

## 当前验收结果

| 项目 | 状态与证据 |
|---|---|
| RGMII→UDP/RGB565→W0→DMA→200/125 MHz AXI CDC→DDR功能模型→R0→HDMI | **PASS**：1280×720、921600个像素完全一致；[日志](evidence/sim/rtl_20261014_190247_927667/tb_video_joint.log) |
| CPU/Cache/UART/SD 与视频并发 | **PASS**：CPU输出6661个UART字节；原生SD读取512字节正确；SD与视频重叠1771像素；DDR AW18485/AR20526；最多5个B响应在途 |
| 多突发写响应所有权与末响应SLVERR | **PASS**：80/17/16/1拍；修复AW=5/B=1时提前完成的问题；[日志](evidence/sim/rtl_20261014_190146_167330/tb_fdma_write_responses.log) |
| L2/AXI、Boot burst与字节使能、真实UART多版本重载 | **PASS**；见[验证矩阵](docs/verification.md) |
| R0以太网回传容量、器件ODDR原语仿真、逐包FCS/像素 | **PASS**：两帧1843200像素、2634包，FIFO4096最高占用182；[日志](evidence/sim/rtl_20261014_184725_100610/tb_r0_capacity.log) |
| 四帧环形缓冲、W0/R0读写重叠与CPU自检 | **PASS**：1280×240，三槽复用、1228800像素，UART5643字节；[日志](evidence/sim/rtl_20261014_192729_586493/tb_video_multiframe.log) |
| 两帧完整720p、W0/R0读写重叠与CPU自检 | **PASS**：1843200像素全部一致，714886次重叠采样，UART4523字节；[日志](evidence/sim/rtl_20261014_192631_612004/tb_video_multiframe.log) |
| CoreMark功能CRC与退休计数 | **PASS**：e9f5/e714/1fd7/8e3a/e714；484215 cycles、248230 retired |
| 正式CoreMark性能分数 | **INVALID**：一次迭代不足10秒，不作为正式性能或实板成绩 |
| 最终r9完整PDS构建 | **完成**：42,923条网络全部布通，新bitstream已生成；[构建日志](evidence/build/pds_console_20261014_r9.log) |
| CPU 200 MHz及全域时序 | **FAIL**：CPU setup −1.189 ns，ref125 setup −0.314 ns，recovery最差−2.288 ns；[完整结论](docs/ppa.md) |
| 真摄像头、物理HDMI、实板FPS/像素/压力 | **PENDING** |

## 构建与候选产物

本轮保留 CPU 200 MHz目标。r9使用28,038 LUT、26,717 FF、177/415个DRM物理网格。R0回传FIFO缩至4096像素，较早期r3节省142个DRM网格。另分离L2维护判定、登记并复制Boot SRAM写地址、缩短分支预测器训练路径，并保留跨域同步器。

当前选中r9：[候选Bitstream](evidence/build/c09_b044_integrated_candidate.sbit)，9,188,552字节。归档时404项RTL/IP/约束/构建输入与r9清单一致；旧r3/r6/r7/r8只作历史失败证据。

```text
SHA256 d0d65025ba96f22220d829e21a94868d37ace3f14beecb6729a560a7297cd892
```

[产物元数据](evidence/build/selected_build.json)明确标记时序FAIL、实板PENDING和CANDIDATE_UNVERIFIED。全量时序报告保留为 `.rtr.gz`，摘要/异常表的 `.db.gz` 是压缩XML。[架构与连接图](docs/architecture.md)、[验证矩阵](docs/verification.md)、[资源/时序及下一步](docs/ppa.md)、[后续实板入口](docs/board_acceptance.md)提供完整交接。

## 重现

从本目录运行；PDS 2025.2 build211867，ModelSim SE-64 2020.4：

```powershell
py -3 tools/run_rtl_regressions.py --jobs 8
py -3 tools/run_rtl_regressions.py tb_fdma_write_responses tb_branch_predictor_equivalence tb_r0_capacity tb_coremark_crc_smoke
py -3 tools/run_rtl_regressions.py --param WITH_SD=1 --param H=1280 --param V=720 --param PIPELINED_B=1 --param DDR_B_DELAY=200 tb_video_joint
py -3 tools/run_rtl_regressions.py tb_video_multiframe
py -3 tools/run_rtl_regressions.py --param H=1280 --param V=720 --param FRAMES=2 tb_video_multiframe
$env:CANDIDATE_BUILD_NAME='pds_build_reproduce'
$env:PNR_SEED='2'
& A:\pango\PDS_2025.2-ads\bin\pds_shell.exe -file project\pds\run_candidate_pnr.tcl
py -3 tools/analyze_pds_timing.py pds_build_reproduce --prefix reproduce
py -3 tools/summarize_pds_acceptance.py pds_build_reproduce --prefix reproduce
```

PDS `max_threads=16`，工具实际阶段上限：布局16路、布线10路、时序4路、bitstream2路。独立ModelSim使用隔离库/TEMP多进程并行；串行阶段不会持续占满16线程。GUI工程110项输入路径已静态核对，完整构建证据来自上述Tcl流程。

`project/sim`为早期独立模型，不能当作真实RTL或实板PASS。真实测试在`project/tests`。只有1280×720是本候选目标；640宽附加测试发现4KiB突发跨界，未宣称支持其他几何。DDR PHY电气模型、长期连续压力及板级HDMI/RGMII输出时序预算仍需补充。

本轮未连接或占用远端板卡。之后必须先检查占用并取得共享锁。在完整实板验收前不创建或推送verified tag，也不将候选发布为已验证版本。

冻结父版SHA256复核全部通过：C09共1142项、B044共320项，见[父版校验](evidence/PARENT_SHA256.json)。GitHub远端main只读检查因443连接失败未完成，见[Git检查](evidence/GIT_PREFLIGHT.json)；本轮仅做本地提交。
