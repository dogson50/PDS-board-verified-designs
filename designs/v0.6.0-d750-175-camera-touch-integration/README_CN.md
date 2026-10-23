# v0.6 D750 + NPU + 摄像头/HDMI/LCD 整合候选

这是当前唯一的 v0.6 SoC 工程，已独立封存为 `feat/d750-soc125-host-yunet-v1`。用户已现场确认全部演示功能，并明确授权仅 V1 正常 Push 及通过审计的清理。验收设计冻结，不合并 main，不 Tag/Release，不启动 V2。演示已按授权停止并释放板卡锁；恢复入口见[运行说明](docs/LIVE_DEMO_125_CN.md)。保留历史 verified、v0.5 和175 MHz物理基线；下文带时间的状态为历史记录，以本段和根进度为准。

## 当前配置

- 当前阶段一冻结候选CPU/AXI/Boot/SD/UART：真实`cpu125_pll`，目标125 MHz；150 MHz因真实同域Setup/Recovery失败保留为对照。原175 MHz为受保护的独立CPU参考，不是当前SoC成绩。
- PF26 NPU：`ENABLE_NPU=1`，`npu50_pll` 为 50 MHz
- B044：RGMII/UDP CAM0、DDR视频DMA、HDMI；关闭PC诊断回传 `ENABLE_R0_RETURN=0`，保留DDR→HDMI的R0读通道。CPU Cache未削减。
- LCD/GT911/FreeRTOS：沿用 D750 LCD/触摸工程
- 人脸检测：远端 Windows USB 摄像头由 OpenCV 读取，YuNet 在主机运行并把框画进 RGB565 图像；FPGA NPU 的计算验证单独记录，不能把主机 YuNet 结果当作 NPU 推理

## 验证状态

**现场验收PASS，V1上传已另行授权**：用户对LCD触摸操作/切页、人脸移动跟随、离开消失/重入恢复和连续稳定性回复“以上功能均正常”。随后单独授权V1封存上传及安全清理；不是main发布授权。最终演示22,662帧、约10.06FPS、1,128次NPU Golden、698条触摸坐标，已安全停止。见`evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json`、`DEMO_STOP_HANDOVER.json`和[冻结产物](artifacts/soc125_field_accepted_20261023/README_CN.md)。

2026-10-23 00:40：当前125 MHz候选完整P&R、多角STA及CDC/IO定点审计PASS，已从原成功布线生成匹配bitstream，SHA256为`b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9`。CPU Slow Setup/Fast Hold +532/+25ps，DDR +484/+21ps，NPU +1248/+31ps。映射LUT83091.5、LUTRAM2857、DRM360.5/415、FF87735、APM261；Boot/NPU ROM静态初始化审计PASS。

**2026-10-23上午实板自动化结果**：用户恢复供电/JTAG后，相同bitstream完成实际下载、独立DONE检查、完整UART/XSD1加载及应用CRC、缓存/非缓存DDR stress、NPU INT8/raw GEMM/native DMA/真实FreeRTOS IRQ Golden。当前CPU测频中点125.010987 MHz，区间124.993254～125.028721 MHz。CoreMark Performance为5.390546746 CoreMark/MHz、673.877571 CoreMark/s，Validation为5.360303618 CoreMark/MHz，均11000次、超过16秒且CRC/tick/中断检查通过。配置为FreeRTOS交互系统，不能用这些数据宣称相对历史裸机的微架构提升。

`board-bringup-r11-gui-npu-video`完整90秒主机摄像头/YuNet/CAM0提交903帧、约9.85FPS，同时49次NPU Golden通过，CPU心跳及IRQ正常。LCD初始化、GT911 ID和SD字体CRC通过。后续同镜像现场演示由用户确认物理HDMI、动态画框和触摸操作正常；10:41快照持续1250秒、12508帧、约10.06FPS、624次NPU Golden、698条触摸坐标，无摄像头错误。原始自动化RESULT中当时的PENDING不回写，最终功能确认另存USER_FIELD_CHECK。主机YuNet和NPU计算分开记录；R0关闭，发送帧数本身不能证明FPGA接收或HDMI显示。证据见`evidence/soc125_hdmi180_20261023/`，[现场演示/恢复](docs/LIVE_DEMO_125_CN.md)和根目录`docs/ACTIVE_PROGRESS_CN.md`。

GUI r4修复旧GUI未知NPU IRQ及LUT/系数初始化遗漏；固件SHA256为`2e4d1ff2360787dce0614257657ce1e41ed71c7dc403663d10d6a28e9b7a0ab5`。不改历史v0.5源树。SD仍缺少`SYSTEM/VERSION.TXT`资源包，不能把FatFs FR_NO_FILE误说为版本号，也不能宣称完整图标/模型已加载；不写SD。现场已验收功能版本保持冻结，不自动恢复Scratchpad或追求175MHz；断电恢复及完整SD资源包仍PENDING。

当前冻结候选 `A:\PDS-D750-soc125-hdmi180-20261022-b4d128` 包含526个输入SHA256、精确SCF端点清单和PDS日志；名称hdmi180指像素转发时钟相位，CPU仍125 MHz。PDS仅支持一份SCF，CDC30条与慢速IO4条合并为唯一`soc_combined_review.scf`，34条映射检查0错误/0严重警告/0警告。最终STA告警已按真实默认路径、RAM写时钟引脚、同域端点总数及IO协议预算完成审查，不删除告警或修改报告；详情见精简证据中的`TIMING_COVERAGE_REVIEW_CN.md`。Scratchpad保持4x128，固定bank6/7自动卷积不支持；扩容暂停。

新候选四项NPU/DMA/视频子系统回归PASS。CPU/NPU/非缓存DDR真实UART回归也已PASS，34514304周期（含加载），覆盖缓存及非缓存128KiB DDR模型stress、NPU算术/raw GEMM/DMA/IRQ。GUI r2/r3采用真实SRAM串口、XSD1首尾包和主体DDR模型预装，检查全应用CRC与调度入口；GUI r4定点模型以测试跳板进入DDR，确认真实CPU/MMIO LUT/系数有效位及调度入口，237735 CPU周期。明确这些仿真不覆盖OS周期IRQ/物理外设；最新r11实板已实际完成完整传输/CRC及周期IRQ Golden。保留此前失败记录。

旧125 MHz综合日志也有Boot/NPU ROM打开失败，旧板测只保留阶段证据。当前Boot memh是FreeRTOS GUI，不含XBU1软件加载器，不能沿用旧CoreMark/XBU1流程。`tools/build_soc_bringup.py`生成DDR/NPU/测频程序；`tools/prepare_sram_loader_image.py`将低8KiB显式清零并保留0x2000入口。经真实UART流程的RTL回归和r11物理DDR基础板测已PASS；本轮现场视频/触摸功能验收也已PASS，发布授权仍PENDING。

## 启动主机端演示

在连接真实 USB 摄像头的远端 Windows 电脑上运行：

```powershell
python host/face_overlay_camera.py --camera 0 --target-ip 169.254.82.2 --target-port 5000 --bind-ip 169.254.188.46 --interface-mac A4-0C-66-16-EE-E1 --status-json .\face_overlay_status.json
```

上例为本次确认的Xiaojun主机：camera0、以太网2/if14、1Gbps、MAC A4-0C-66-16-EE-E1。原v0.2的if2/B0网卡身份不适用。发送前只读检查绑定IP、MAC、链路和板卡 `169.254.82.2 -> 02-00-00-00-56-40` 永久邻居。不得跳过实板链路检查。

本候选关闭UDP/5001诊断回传，已有YuNet模型无需重复下载。当前1280×720真实摄像头演示约10.06FPS，物理HDMI及动态人脸框已由用户现场确认；历史6.34FPS短测只是早期主机采集证据。恢复操作优先使用[现场演示/恢复](docs/LIVE_DEMO_125_CN.md)中的整体验证与保持器，不在现有演示持锁时重复启动发送器。

## 构建与板测

在本设计目录复现125 MHz功能候选（150模板文件名由冻结工具合法改写，实际PLL/FDC按125 MHz生成）：

```powershell
py -3 tools/prepare_soc150_candidate.py --source-list project/soc150_sources.json --cpu-hz 125000000 --output A:/PDS-D750-soc125-new
& A:/pango/PDS_2025.2-ads/bin/pds_shell.exe -f A:/PDS-D750-soc125-new/synth.tcl
# 确认资源合法、无初始化错误后，续同一综合网表：
$env:D750_SOC_CANDIDATE='A:/PDS-D750-soc125-new'
py -3 tools/generate_soc150_cdc_scf.py $env:D750_SOC_CANDIDATE
py -3 tools/generate_soc_protocol_io.py $env:D750_SOC_CANDIDATE
& A:/pango/PDS_2025.2-ads/bin/pds_shell.exe -f tools/prepare_soc150_map_cdc.tcl
# 确认map实际加载唯一合并SCF，constraint_check.ccr为34条约束0错误/0严重警告/0警告：
$env:D750_SOC_AFTER_CDC_MAP='1'
& A:/pango/PDS_2025.2-ads/bin/pds_shell.exe -f tools/resume_soc150_pnr.tcl
py -3 tools/run_frozen_modelsim.py A:/PDS-D750-soc125-new --output A:/PDS-D750-soc125-new/sim-r1
```

当前已有PDS进程时不要重复启动。基础约束为`main150_npu_d_strict.fdc`，SCF补充约束只覆盖已审查的具体CDC端点；保留同域数据、读地址/控制及同步器后级时序检查。Map DW的`save_constraints`只保存物理PCF，不能用它保存新增时序约束。旧`run_integration.tcl`/`main175_npu.fdc`保留作175 MHz路线参考。只有同一输入完成实现、完整时序覆盖审计及功能验证，才生成测试bitstream。共享锁、易失JTAG，禁止写Flash/SD。

板测使用`host/run_soc_bringup.py`，要求先有匹配且成功的易失JTAG记录及合格候选清单，不能跳过时序/固件哈希门禁。它检查DDR stress、真实NPU算术/raw GEMM/DMA/IRQ及QPC独立测频，不代替CoreMark、HDMI、LCD/GT911和整机并发验收；使用方法见`host/README_CN.md`。

## 发布门禁

PDS 或仿真 PASS 不等于整机通过。最终必须由用户在真实板卡前看到实时人脸画框并明确回复：

> 我确认 v0.6 实板人脸画框效果没问题，可以上传。

上述为实现阶段的历史门禁。用户已现场确认并随后明确授权V1独立分支正常Push及安全清理；main合并、Tag/Release仍禁止。未来功能修改仍需重新验证与对应授权。本轮设计保持冻结，不启动V2。
