# v0.6 D750 + NPU + 摄像头/HDMI/LCD 整合候选

这是当前唯一的 v0.6 SoC 整合工程。它在本地 `feat/d750-175-camera-touch-integration` 分支开发，保留历史 verified 工程、main、v0.5 和独立 175 MHz CPU 物理基线。

## 当前配置

- 当前阶段一冻结候选CPU/AXI/Boot/SD/UART：真实`cpu125_pll`，目标125 MHz；150 MHz因真实同域Setup/Recovery失败保留为对照。原175 MHz为受保护的独立CPU参考，不是当前SoC成绩。
- PF26 NPU：`ENABLE_NPU=1`，`npu50_pll` 为 50 MHz
- B044：RGMII/UDP CAM0、DDR视频DMA、HDMI；关闭PC诊断回传 `ENABLE_R0_RETURN=0`，保留DDR→HDMI的R0读通道。CPU Cache未削减。
- LCD/GT911/FreeRTOS：沿用 D750 LCD/触摸工程
- 人脸检测：远端 Windows USB 摄像头由 OpenCV 读取，YuNet 在主机运行并把框画进 RGB565 图像；FPGA NPU 的计算验证单独记录，不能把主机 YuNet 结果当作 NPU 推理

## 验证状态

2026-10-23 00:40：当前125 MHz候选完整P&R、多角STA及CDC/IO定点审计PASS，已从原成功布线生成匹配bitstream，SHA256为`b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9`。CPU Slow Setup/Fast Hold +532/+25ps，DDR +484/+21ps，NPU +1248/+31ps。映射LUT83091.5、LUTRAM2857、DRM360.5/415、FF87735、APM261；Boot/NPU ROM静态初始化审计PASS。

**当前阻塞为实板JTAG器件扫描失败**：两次独立配置服务均识别USB Cable II，但未检测到FPGA器件。SSH/COM7/共享锁正常，未进行JTAG下载，不写Flash/SD。需要现场确认板卡主电源与JTAG连接。CPU实际频率、Boot/物理DDR/NPU/CoreMark/视频HDMI/触摸仍PENDING，不是整机PASS。精简证据见`evidence/soc125_hdmi180_20261023/`，准确接续命令见根目录`docs/ACTIVE_PROGRESS_CN.md`。

当前冻结候选 `A:\PDS-D750-soc125-hdmi180-20261022-b4d128` 包含526个输入SHA256、精确SCF端点清单和PDS日志；名称hdmi180指像素转发时钟相位，CPU仍125 MHz。PDS仅支持一份SCF，CDC30条与慢速IO4条合并为唯一`soc_combined_review.scf`，34条映射检查0错误/0严重警告/0警告。最终STA告警已按真实默认路径、RAM写时钟引脚、同域端点总数及IO协议预算完成审查，不删除告警或修改报告；详情见精简证据中的`TIMING_COVERAGE_REVIEW_CN.md`。Scratchpad保持4x128，固定bank6/7自动卷积不支持；扩容暂停。

新候选四项NPU/DMA/视频子系统回归PASS。CPU/NPU/非缓存DDR真实UART回归也已PASS，34514304周期（含加载），覆盖缓存及非缓存128KiB DDR模型stress、NPU算术/raw GEMM/DMA/IRQ。GUI125 r2通过真实SRAM串口加载、XSD1首尾包、全应用CRC、DDR取指及FreeRTOS调度入口；主体应用预装在DDR模型中，不能作为完整UART传输或实板PASS。此前完整GUI串口传输因执行时限结束，失败证据保留。

旧125 MHz综合日志也有Boot/NPU ROM打开失败，旧板测只保留阶段证据。当前Boot memh是FreeRTOS GUI，不含XBU1软件加载器，不能沿用旧CoreMark/XBU1流程。`tools/build_soc_bringup.py`生成DDR/NPU/测频程序；`tools/prepare_sram_loader_image.py`将低8KiB显式清零并保留0x2000入口。经真实UART流程的RTL回归已PASS，物理DDR及板测仍PENDING。

## 启动主机端演示

在连接真实 USB 摄像头的远端 Windows 电脑上运行：

```powershell
python host/face_overlay_camera.py --camera 0 --target-ip 169.254.82.2 --target-port 5000 --bind-ip 169.254.188.46 --interface-mac A4-0C-66-16-EE-E1 --status-json .\face_overlay_status.json
```

上例为本次确认的Xiaojun主机：camera0、以太网2/if14、1Gbps、MAC A4-0C-66-16-EE-E1。原v0.2的if2/B0网卡身份不适用。发送前只读检查绑定IP、MAC、链路和板卡 `169.254.82.2 -> 02-00-00-00-56-40` 永久邻居。不得跳过实板链路检查。

先用确定性RGB565帧检查CAM0/5000和板端DDR/HDMI统计，再切换真实摄像头；本候选关闭UDP/5001诊断回传。已有YuNet模型无需重复下载。真实摄像头短测74帧/11.67秒、1280×720、无错误、当时无人脸；仅证明主机采集/推理执行，不是画框或HDMI验收。6.34fps还需要定位。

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

在这句话之前禁止任何 GitHub push、main 合并、Tag 或 Release。当前只允许本地修改、仿真、PDS、易失板测和本地 commit；验收后若修改影响功能的文件，必须重新验收。
