# NPU125 seed3 板级预检（2026-10-22）

- 共享锁：已获取并释放；未检测到其他下载器。
- UART：COM7，唯一 CP210x 端口，已独占打开。
- JTAG：扫描识别 `PG2L200H`，扫描前和配置后 `done bit = 1`。
- 配置：`configuration_tcl.log` 记录 `cfg_assign_file`、`cfg_reset_fpga`、`cfg_program succeed`、`cfg_disconnect succeed`。候选 bitstream SHA256 与本地清单一致。
- 自动包装脚本：在配置命令完成后等待 `cdt_cfg_shell` 进程退出超时（120 s），所以包装器返回失败；这不等同于 `cfg_program` 失败，但不把它记为完整板级 PASS。
- UART Boot：配置后 20 秒收到 0 字节，尚未取得 Boot/DDR/NPU 输出。
- 未写入 Flash/SD。NPU 任务、DDR stress、CoreMark、USB 摄像头/HDMI、LCD/触摸并发均仍待验证。
