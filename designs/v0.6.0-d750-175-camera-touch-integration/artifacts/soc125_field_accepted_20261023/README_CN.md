# v0.6 阶段一现场验收功能版本

**V1独立封存更新**：用户随后明确授权仅`feat/d750-soc125-host-yunet-v1`上传及审计清理，不合并main、不Tag/Release、不启动V2。下文的未授权/运行中状态是原始冻结时刻记录。当前演示已按用户授权停止，板卡锁释放；最终22,662帧、约10.06FPS、1,128次NPU Golden和698条触摸事件。补齐`LOADER_IMAGE.json`和`selected_build.json`用于现有板测器，绝对路径仅作来源记录；二进制字节不变。原始清单中的历史PENDING/未授权字段不回写，当前授权见`V1_ARCHIVE_MANIFEST.json`。运行入口与恢复命令见`../../docs/LIVE_DEMO_125_CN.md`。

2026-10-23，用户确认物理FPGA HDMI实时画面、人脸框移动跟随/离开消失/重入恢复、连续观察无明显花屏卡死及LCD触摸操作/切页正常，原话为“以上功能均正常”。**该回复不授权上传，本目录仅本地归档，禁止Push、main合并、Tag/Release和删分支。**

这是CPU125/NPU50、`ENABLE_NPU=1`、Scratchpad4×128的完整SoC阶段一版本，CPU Cache未削减。实际CPU约125.010987MHz，不能称为175MHz整机。人脸检测和画框在Windows YuNet运行，图像经B044 Ethernet、FPGA DDR和HDMI输出；FPGA NPU另行完成真实计算Golden。

## 匹配产物

唯一机器可读清单：[ACCEPTED_MANIFEST.json](ACCEPTED_MANIFEST.json)。其中记录完整SHA256、文件大小、源码冻结提交、526项源文件审计及证据位置。

| 文件 | 用途 |
| --- | --- |
| `d750_b044_lcd_touch_integration.sbit` | 已通过P&R/多角STA、CDC/IO审查并用于现场演示的易失配置 |
| `d750_b044_lcd_touch_integration_pnr.adf` | 生成上述bitstream的最终布线数据库副本 |
| `loader.bin` | CPU基础Boot、DDR、NPU Golden及独立测频程序，按SRAM地址0加载 |
| `gui125_r4.bin` | `XSFWDDR1`封装的SRAM加载器和DDR GUI应用，含FreeRTOS、LCD/触摸、CoreMark及周期NPU IRQ Golden |

原物理候选和175MHz成功数据库均未修改。RTL、PLL、FDC和ROM仍在本设计`project/`；冻结输入清单见`../../evidence/soc125_hdmi180_20261023/INPUT_MANIFEST.json`。源码与清单的`source_sha256`一致，冻结后的频率/路径改写由`staged_sha256`记录，不强行把模板文本当成最终频率。

## 已通过与限制

- 完整P&R、多角STA和CDC/IO定点审查；CPU Setup/Hold +532/+25ps、DDR +484/+21ps、NPU +1248/+31ps；Boot/NPU ROM初始化审计通过。
- 易失JTAG/DONE、UART/XSD1完整加载及CRC；缓存/非缓存DDR各128KiB、两模式stress通过。
- NPU signed INT8/LUT/移位/饱和、16×16×64 raw GEMM、native channels1/8/16、DDR DMA及实际FreeRTOS IRQ Golden通过。
- CoreMark双模式各11000次且超过16秒；Performance 5.390546746 CoreMark/MHz、673.877571 CoreMark/s，Validation 5.360303618 CoreMark/MHz。是GUI/FreeRTOS交互负载下的结果，不据此宣称对历史裸机的微架构提升。
- 用户现场视频/动态人脸框/LCD触摸验收通过；10:41自动化快照为1250秒、12508帧、约10.06FPS、624次NPU Golden、698条触摸事件、无摄像头错误。发送统计与用户目视确认分别保留。
- SD FAT及字体CRC已通过，完整SD图标/模型包缺失；固定bank6/7自动卷积不适用于4-bank，未验证完整YOLO网络。断电恢复、更长时间可靠性和175MHz性能恢复仍PENDING。

## 启动与发布

遵循[现场演示与恢复](../../docs/LIVE_DEMO_125_CN.md)。远端当前演示持共享锁和COM7，切勿并行JTAG或发送器；停止须使用既有`STOP`流程。只允许易失配置，不写Flash/SD。

自动化原始RESULT和演示状态中当时的PENDING不回写，现场用户确认独立保存在`../../evidence/soc125_hdmi180_20261023/USER_FIELD_CHECK_20261023.json`。等待用户单独明确允许上传后，再核对待发布提交与本清单一致；关键功能文件改变需重新验证和批准。历史分支清理在正式发布后另行审计并请用户确认。
