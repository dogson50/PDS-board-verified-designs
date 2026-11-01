# 首次受控测试步骤（尚未执行）

先由现场确认CORE/BASE修订、PHY/DDR顶标、J20/J24及附件电压，用户和占用者共同批准维护窗口。当前远端队友任务及锁仍在，**禁止代删锁、暂停队友任务或执行下面的占板步骤**。跳线/附件仅由现场按正确断电流程处理。

本地小包：`A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1/first_board_packet_20261101`，含839B诊断、生产UART工具/依赖、预期输出、扫描/冻结V1配置Tcl及SHA，**不含RC2位流，未上传、未执行**。批准后放入肖俊新目录`C:/Users/xj_desktop/rc2_first_smoke_20261101`，核对MANIFEST，不覆盖原目录。

## 离线复核（不占板）

Rubber仓库中执行，只收集已保存结果，不重仿真/P&R：

```powershell
py -3 experiments/vision_video/uart_boot_smoke.py collect
py -3 experiments/vision_video/usb_board_audit.py finalize
```

远端已存在的V1回滚镜像，只读核对：

```powershell
$oldBit = 'C:\Users\xj_desktop\d750_v06_runtime_20261022\soc125-hdmi180-qualified-r1\d750_b044_lcd_touch_integration.sbit'
if ((Get-FileHash -LiteralPath $oldBit -Algorithm SHA256).Hash.ToLowerInvariant() -ne 'b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9') { throw 'STOP: rollback SHA mismatch' }
```

该镜像是已现场验收V1 CPU125；独立CPU175也有冻结SHA资格，都不是RC2成绩。不能推定当前板正在运行V1，维护前须由占用者指定恢复其原状态的镜像/SHA。远端未归档完整`run_v1_demo.ps1`，不能假称可直接Verify；不从当前C10树重建V1。

## 获准维护窗口后的硬件健康检查

先现场确认电源/电平/附件，原占用者按其流程释放共享锁。PDS工具在`D:/pango/PDS_2025.2-ads/bin`，每步输出保存到新的日志目录。

服务未启动时，只在获准窗口以隐藏窗口启动`cdt_js.exe -port 65420 -work_dir <新日志目录>`；不能借用占用者未释放的服务。小包已含下方两个Tcl入口，先执行扫描：

```powershell
Set-Location 'C:\Users\xj_desktop\rc2_first_smoke_20261101'
New-Item -ItemType Directory .\logs_scan -ErrorAction Stop
& 'D:\pango\PDS_2025.2-ads\bin\cdt_cfg_shell.exe' -file .\scan.tcl -work_dir .\logs_scan *> .\logs_scan\console.log
if ($LASTEXITCODE -ne 0) { throw 'STOP: scan failed' }
```

```tcl
cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_disconnect
exit 0
```

只允许单个PG2L200H；设备不符/掉线立即停止。确认后且**配置已获许可**，按以下Tcl仅配置易失JTAG SRAM，不写Flash/SD：

```tcl
cfg_connect -ip 127.0.0.1 -port 65420
cfg_scan_chain
cfg_assign_file -file {C:/Users/xj_desktop/d750_v06_runtime_20261022/soc125-hdmi180-qualified-r1/d750_b044_lcd_touch_integration.sbit} -device_index 0
cfg_reset_fpga -device_index 0
cfg_program -device_index 0
cfg_scan_chain
cfg_disconnect
exit 0
```

实际入口为`cdt_cfg_shell.exe -file .\program_frozen_v1.tcl -work_dir .\logs_v1`，先新建`logs_v1`并记录console.log，禁止覆盖旧日志。Tcl包裹catch/退出码；仍须人工审核链型号及真实DONE，不能仅看退出0。

需真实DONE=1、UART和DDR健康记录，PDS退出0不算BOARD PASS。禁止对RC2运行旧`run_soc_bringup.py`主流程，内含旧NPU偏移及自动编程。

## 新RC2 CPU/UART/DDR首测

**当前没有RC2 sbit，不能现在执行。** 先完成最终合法性处置、实际VADJ/DDR兼容确认，再从独立HDMI修复ADF生成并核对位流。优化ADF SHA `1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811`；不能拿V1或原RC2位流改名替代。

新RC2配置且DONE=1后，获准COM7执行以下命令。它会发BREAK/HALT、改SRAM并RUN，**属于占板操作**；COM8/9 FTDI不能代替COM7：

```powershell
Set-Location 'C:\Users\xj_desktop\rc2_first_smoke_20261101'
if ((Get-FileHash .\smoke.bin -Algorithm SHA256).Hash.ToLowerInvariant() -ne '2373aa59688c06038bbf8dda526bd070c588d511a4af8c40b5adbf2b93ca45e5') { throw 'STOP: diagnostic SHA mismatch' }
py -3 .\uart_download.py COM7 .\smoke.bin --baud 921600 --address 0x2000 --chunk 256 --monitor-seconds 10 --expect-text 'RC2_SMOKE_PASS bytes=00001000 crc=48715463' *> .\uart_first.log
if ($LASTEXITCODE -ne 0) { throw 'STOP: preserve UART log; no automatic retry' }
```

预期UART为`RC2_SMOKE_BEGIN`及`RC2_SMOKE_PASS bytes=00001000 crc=48715463`。仅对CPU地址`0x90020000..0x90020fff`两种模式写入/uncached读回，不假设其他cache alias。4KiB CRC不签全部DDR容量、SD/NPU/HDMI。

## 停止与回滚

电流/温度异常、JTAG型号不符、DONE非1、UART无ACK/CRC错误、DDR FAIL/TRAP或10秒无终态，停止后续步骤，保留日志及SHA，不循环下载。硬件异常由现场安全处理，不由软件擅自断电。

维护许可包含回滚时，按同一流程恢复已核SHA的V1及约定状态；否则先报告，不突然覆盖队友新状态。只关闭自己启动的服务/串口，按约定释放自己的锁，不杀原PDS/NPU任务。首次排除Ethernet并断网线；HDMI基础视频、SD只读sector、SD模型/NPU、Camera动态画框逐级验收。
