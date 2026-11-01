# 冻结V1健康检查：历史执行计划

2026-11-02后续状态：用户已授权；实际唯一一次扫描识别Cable II但无FPGA，`JtagServer-0306`退出1，按异常停止，未配置/开UART。服务与锁已释放。现场暂不能确认安全配置，禁止直接重跑下列历史命令；真实终态见`../C10_V1_HEALTH_20261102/RESULT.json`。

范围：10/23已验收CPU125/NPU50的易失JTAG、UART、128KiB DDR和原loader微测试，不是C10或独立CPU175验收。预算10分钟，只运行一次，不写Flash/SD，不改跳线，不停GUI/MCP。

用户批准窗口，肖俊确认同一板、安全供电/Bank电平/跳线/附件未变且无人占板。允许覆盖当前易失配置、结束保留V1诊断态；如要恢复其他使用者的当前镜像，先确定回滚文件/SHA并纳入授权，不能从未知FPGA状态推导回滚。无需新增通用PCB文件。

执行前用历史私钥重新核SSH、实时进程、USB和65420归属。COM7必须是唯一`VID10C4/PIDEA60/serial0001`，不以FTDI COM8/9替代。不删永久锁文件；原runner会在整个JTAG/UART会话持首字节锁，若冲突立即退出。出现其他下载/串口任务或未知配置服务就停止，不杀进程。

以下在肖俊SSH会话内、获准后执行；不上传或改写原脚本，输出目录唯一：

```powershell
$q = 'C:\Users\xj_desktop\d750_v06_runtime_20261022\soc125-hdmi180-qualified-r1'
$tools = 'C:\Users\xj_desktop\d750_v06_runtime_20261022\designs\v0.5.0-d750-lcd-touch-freertos-o3\tools'
$expected = @{
  'd750_b044_lcd_touch_integration.sbit' = 'b4a55ebb7e06d7176e6a20d9362d78fe4471b2e851bf4ecfb7f4f5e053a4b2e9'
  'loader.bin' = '007e65e8170141e34a2eab55e96acad3d3ec7cafa88032b728ae7193491bf23d'
  'LOADER_IMAGE.json' = '40f8f5ff96460f4593ee9cf7db94ad7d29a4a3224e14b086f3bca602df676498'
  'selected_build.json' = '11f491ebfe0f6364cfff95bb3c3f75e12ed89000eae102145ed650c348a02505'
  'run_soc_bringup.py' = '605e1203ee895b898053bb1bdba59049e8ee6c95d6d4935c16d194995548e99a'
}
foreach ($name in $expected.Keys) {
  if ((Get-FileHash -LiteralPath (Join-Path $q $name) -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected[$name]) { throw "STOP: SHA mismatch $name" }
}
$out = Join-Path 'C:\Users\xj_desktop' ('v1_health_' + (Get-Date -Format yyyyMMdd_HHmmss))
& 'C:\Users\xj_desktop\AppData\Local\Programs\Python\Python312\python.exe' -B `
  "$q\run_soc_bringup.py" "$q\loader.bin" `
  --selected-build "$q\selected_build.json" `
  --bitstream "$q\d750_b044_lcd_touch_integration.sbit" `
  --pds-bin 'D:\pango\PDS_2025.2-ads\bin' --tools $tools `
  --output $out --timeout 30 --bench-rounds 0
if ($LASTEXITCODE -ne 0) { throw "STOP: preserve $out; no automatic retry" }
```

原runner在打开921600 UART前设置DTR/RTS=False。仅在配置服务未开时启动自己的隐藏`cdt_js`；先扫描且必须仅一个PG2L200H，再配置已核SHA的`.sbit`并复扫DONE=1。没有GUI/Camera参数，不启动旧主机视频或CoreMark长测。

必需原始记录：`scan.log/program.log/post_program_scan.log`链型和DONE=1；`bringup.uart`包含`SOC_BRINGUP_BEGIN`、`DDR_CACHED_RW_PASS bytes=00020000 patterns=2`、`DDR_STRESS_PASS bytes=00020000 patterns=2 uncached_address=90020000`、`CLK_PROBE_READY`。冻结loader也执行原有NPU微测试，不是C10 Graph74。CPU时钟约125MHz。退出0且`RESULT.json`中的DONE、required tests及锁释放均通过，才判本次V1健康PASS。

每次配置shell上限120秒、UART等待30秒、时钟探针约40秒，整体不超过10分钟。不符链型/DONE、CRC/DDR/TRAP失败立即止损留证，不自动换镜像或重试。超出维护窗口不发新操作，保留部分日志并停止自己的会话；硬件电流/温度异常交现场处理，不自动断电。只关自己启动的服务/串口并释放自己的锁。

如授权要求恢复其他镜像，持同一锁按相同扫描/易失配置/DONE流程恢复已批准SHA；否则按约定保留V1诊断态。RC2仍需自己的位流和独立实际编程授权，不能给V1改名代替。
