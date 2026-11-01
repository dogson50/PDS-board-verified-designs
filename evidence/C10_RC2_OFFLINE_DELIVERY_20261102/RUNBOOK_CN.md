# 受控V1健康检查与RC2首次测试

今晚全部离线；不SSH、不扫描、不打开串口。包内两个位流严格分离：`v1/d750_b044_lcd_touch_integration.sbit`为10/23验收V1（SHA `b4a55ebb...`）；`rc2/rc2_hdmi_centered.sbit`为新C10 HDMI修复版（SHA `fae3063e...`）。完整SHA见`MANIFEST.json`。原V1 runner字节不改，包装入口只将UART事务重试上限设为1，不改变线协议、固件或验收条件。

独立包位于：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/rc2_offline_delivery_20261102/first_board_package`。含两个位流、V1原runner/loader/元数据、原公共工具、RC2 839B诊断及源码、完整预期UART、153脚合同、Boot/位流证据、本清单和现场清单。未上传远端，不覆盖历史目录。

## 默认入口：纯离线预检查

在包目录内运行；只读本地文件/AST/工具路径，不导入硬件驱动、不调用SSH/JTAG/UART/锁：

```powershell
py -3 -B board_handoff.py precheck --pds-bin A:/pango/PDS_2025.2-ads/bin
```

肖俊电脑的工具位置为`D:/pango/PDS_2025.2-ads/bin`，Python为`C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe`。依赖pyserial3.5；串口固定唯一CP210x VID10C4/PIDEA60/serial0001、COM7、921600、8N1、无流控、DTR/RTS=False。包内默认命令为precheck，任何板卡阶段没有显式授权/现场参数都会在硬件导入之前拒绝。

## 明早转移与V1

现场确认后才恢复SSH。用`id_ed25519_a800`及严格主机密钥校验；先确认目标新目录不存在，再SCP整包到`C:/Users/xj_desktop/c10_rc2_first_board_20261102`，已存在则停止，不覆盖。上传后在远端包目录执行纯预检，确认全文件SHA。此前3:35扫描失败日志不动。

```powershell
$py = 'C:/Users/xj_desktop/AppData/Local/Programs/Python/Python312/python.exe'
& $py -B board_handoff.py precheck
# 仅在现场已确认安全/空闲且执行已授权V1窗口时：
& $py -B board_handoff.py v1-health --onsite-confirmed --authorize-v1-sram --output C:/Users/xj_desktop/v1_health_20261102_morning_r1
if ($LASTEXITCODE -ne 0) { throw 'STOP: preserve logs; no retry' }
```

入口全程持原首字节排他锁；拒绝未知现存配置服务、不杀其他进程。原runner先检查唯一PG2L200H，再易失配置、扫描DONE=1、下载V1 loader和验收。每个配置命令最多120秒，UART等待30秒；时钟测量约40秒，整体维护窗口10分钟。JTAG失败立即停止，不自动换镜像。

V1必要证据：`scan.log`、`program.log`、`post_program_scan.log`、`jtag_boot.uart`、`bringup.uart`、`clock_*.uart`、`RESULT.json`。UART必须含`SOC_BRINGUP_BEGIN`、`DDR_CACHED_RW_PASS bytes=00020000 patterns=2`、`DDR_STRESS_PASS bytes=00020000 patterns=2 uncached_address=90020000`、`CLK_PROBE_READY`，以及原NPU微测试标记；最终退出0、DONE=1、DDR/CPU时钟及锁释放均通过。V1不是C10/CPU175，未运行CoreMark长测。

## 单独授权后：RC2 SRAM / UART / DDR

V1健康PASS后先报告真实日志，再请求RC2编程授权。只有收到该授权才执行；入口要求两小时内成功V1结果，不能用10/23历史记录替代：

```powershell
& $py -B board_handoff.py rc2-smoke --onsite-confirmed --authorize-rc2-sram --v1-result C:/Users/xj_desktop/v1_health_20261102_morning_r1/RESULT.json --output C:/Users/xj_desktop/rc2_smoke_20261102_morning_r1
if ($LASTEXITCODE -ne 0) { throw 'STOP: preserve logs; no retry or automatic rollback' }
```

新位流只通过JTAG写易失SRAM；原Boot协议将`rc2/smoke.bin`的839B下载到SRAM `0x2000`，真实CPU对`0x90020000`执行两种4KiB uncached DDR模式并计算读回CRC。必需UART：

```text
RC2_SMOKE_BEGIN
RC2_SMOKE_PASS bytes=00001000 crc=48715463
```

这是RC2 CPU/UART/4KiB DDR冒烟，不等于128KiB V1健康、SD、Graph74或检测演示。HDMI首测由现场观察显示器是否锁定720p60、无抖动/失锁，并保留照片/显示器信息；无已完成视频帧时黑屏内容不能算画框PASS。CPU诊断不注入静态Golden框、不启用旧主机推理。HDMI27端点双角时序来自该位流的同源已布线ADF，PCB裕量资格仍按合同限定；Ethernet输出常0/网线断开，不宣称RGMII签核。

## 失败保护与回滚

任何链型、DONE、UART、CRC、TRAP、超时或占用异常：不重试、不继续下一阶段，保存全部原始日志。未写新位流时无需回滚；成功V1后按约定保留V1诊断态。RC2写入后若需恢复，先由现场确认供电/连接安全，并明确同意回滚；无自动回滚，不对故障JTAG循环操作。

```powershell
& $py -B board_handoff.py rollback-v1 --onsite-confirmed --authorize-v1-rollback --output C:/Users/xj_desktop/v1_restore_20261102_morning_r1
if ($LASTEXITCODE -ne 0) { throw 'STOP: preserve restore evidence; no retry' }
```

回滚复用包内SHA匹配V1和原qualified runner，重新验证DONE/UART/DDR；仍仅易失SRAM，绝不写Flash/SD。测试结束采集整个新输出目录及每文件SHA到独立本地目录；保留远端原件，不删除锁文件或其他人的日志。独立DRC没有已核实的命令/PASS，本次位流生成成功不升级其资格。最终face模型及完整SD/Camera演示不阻塞上述限定冒烟，也不冒充已完成。
