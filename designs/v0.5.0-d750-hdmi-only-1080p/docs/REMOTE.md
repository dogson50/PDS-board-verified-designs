# 可选远程操作

板卡、USB 摄像头、HDMI 输入线仍全部接在台式机上。本版本的正式执行入口是台式机本地 `run_local.ps1`，不含作者的 SSH 主机、用户名或固定主屏型号。

最简单的方法：用 ToDesk/其他远程桌面进入台式机的**实际工作桌面**，在该桌面 PowerShell 按 [TEAM_GUIDE.md](TEAM_GUIDE.md) 执行 `run_local.ps1`。摄像头窗口只在 FPGA 扩展输出上，主工作屏继续使用。不要把 FPGA 输出设为主屏或镜像工作屏。

## 需要 SSH 自动触发时

SSH 后台会话通常不能正确显示摄像头 GUI。应先在台式机交互桌面配置本地环境和显示模式，手动运行成功，然后创建一个使用当前已登录用户的交互式计划任务：

```powershell
# 在台式机的交互式 PowerShell 执行；替换成本机解压目录。
$project = 'D:\FPGA\hdmi-only'
$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
  -Argument ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $project 'run_local.ps1') + '"')
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
  -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName 'PDS_HDMI_LocalDemo' -Action $action `
  -Principal $principal -Settings $settings
```

客户端先核对**该台式机本身**的 SSH 主机指纹。可在台式机查看 `C:\ProgramData\ssh\ssh_host_ed25519_key.pub` 的 SHA256 指纹，再与客户端 `ssh-keyscan` 获取的 ED25519 公钥指纹比较；匹配后才写入客户端 known_hosts。不要照搬另一台电脑的指纹，不要使用 `StrictHostKeyChecking=no`。

SSH 已配置且指纹已固定后，从客户端触发已注册的任务：

```powershell
ssh -o StrictHostKeyChecking=yes user@desktop "schtasks /Run /TN PDS_HDMI_LocalDemo"
```

这个返回只代表任务触发成功。必须继续查看台式机本次 `runs/<时间>/RESULT.json` 和板卡实际屏幕；任务的摄像头子进程会持续运行，计划任务可能保持 Running。使用台式机 `run_local.ps1 -StopCamera` 协作停止摄像头，确认任务结束后再重新启动。

台式机必须已登录交互桌面，摄像头隐私权限必须允许 Python 访问。Git/SSH 认证凭据不放在仓库中。所有访问该板卡的脚本使用同一个 `lease_path`，本地入口与现有远程 board lease 格式兼容。

作者原有远控流程已在 D7500003 上验证：固定 SSH 指纹、共享 board guard/lease、远端 bit 哈希比对、Done 位、UART 原始记录和摄像头源检查；随后用户确认板卡 HDMI 摄像头画面正常。该结果记录在 `evidence/HARDWARE_CHECK.json`，与本地入口的测试记录分别保留。
