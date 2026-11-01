# 冻结V1健康检查：JTAG未发现目标器件，已停机

2026-11-02已按授权实际执行一次扫描，不是只读准备报告。历史私钥SSH认证成功，原`board_access_guard.exclusive()`取得真实首字节锁并在扫描期间持有；永久锁文件未删除。没有其他活动Pango下载器，COM7身份匹配，但尚未打开，不能据此宣称串口空闲或通信通过。

`cfg_scan_chain`识别到`USB Cable II/fffffffffffffffe`，随后报`JtagServer-0306`，未发现任何目标器件，退出1；扫描次数1，无重试。准确故障边界是扫描没有目标响应，现有证据不能区分板卡供电、目标参考电压、连接或工具/下载器通信问题，不能直接写成“板卡未上电”。服务日志另有`JtagServer-0612`客户端socket错误；探针有连接即关闭的就绪检查，但尚未证明这些错误的归因，不忽略或据此自动重试。同一已验收PG2L200H身份也未获得扫描确认。现场目前无法确认供电、J20/J24和附件状态。

| 项目 | 本次真实状态 |
| --- | --- |
| SSH | PASS；操作退出1来自远端扫描失败，停止后的只读SSH退出0 |
| Cable II / FPGA | Cable识别；FPGA列表为空，FAIL |
| DONE | UNKNOWN，未读取；原JSON的`done_bit_1=false`不等于DONE=0 |
| 易失配置 / UART / 128KiB DDR+CRC | 全部NOT_RUN，没有UART输出，不宣称健康PASS |
| 清理 / 回滚 | 自建服务96248停止、锁释放、65420无监听；未编程/复位FPGA，无需镜像回滚 |

原10/23冻结V1的位流SHA`b4a55ebb...`、qualified-r1 runner`605e1203...`仍保留，CPU125/NPU50，不是CPU175或C10。原FPGA配置未重写，但没有读回识别其当前内容。未写Flash/SD、未改跳线、未杀队友进程。两侧PDS GUI及RC1/RC2/CPU175冻结成果未动。

唯一现场下一步：检查已验收目标板的供电、JTAG插头/方向及目标参考电压，并确认原J20/J24/附件电压状态；在此之前不扫描重试、不配置、不打开UART。不再索要通用PCB资料或重复询问使用许可。

RC2 HDMI修复候选仍为55603 LUT / 48335 FF / 241.5 DRM / 156 APM，自己的96337/96337 Route及HDMI 27端点四组时序资格保留；无RC2位流或BOARD资格。V1通过后再闭合最终工具合法性/位流诊断并生成同源独立SRAM镜像，RC2实际编程仍需单独授权；不重跑P&R。

原始远端：`C:/Users/xj_desktop/v1_health_scan_20261102_r1`。外部完整本地副本：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/board_health_20261102/scan_r1`。本目录`raw`保存逐字节日志及原始JSON，索引/SHA见`RESULT.json`。保留失败证据，不覆盖前一阶段`C10_REMOTE_BOARD_RECOVERY_20261102`，本次无缓存删除。
