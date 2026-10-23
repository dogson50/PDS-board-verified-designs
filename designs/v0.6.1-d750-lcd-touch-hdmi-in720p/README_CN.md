# 中文交付说明

本版本面向队友复现和上板，不要求使用远程台式机。每个发布版本使用独立 Git 分支和独立 `designs/vX.Y.Z-*` 目录；请不要把新 bit、历史日志或个人临时脚本直接放进 `main`。

## 下载顺序

先下载 FPGA bit，再用 UART 下载 CPU 固件。CPU 固件是 `XSFWDDR1` 封装，不能当作裸 Boot SRAM 镜像直接写入。下载工具会先把小型加载器写入 SRAM，再把应用写入 CPU 私有 DDR，并检查分包 CRC 和整包 CRC。

## 板卡占用

下载和 UART 采集必须持有项目已有的 board guard/lease。发现 JTAG、COM7 或 PDS 进程忙时等待，不终止队友任务，也不绕过共享锁。禁止写启动 Flash/SD；本版本只验证 FPGA SRAM、Boot SRAM 和 CPU 私有 DDR。

## HDMI 检查

电脑输出固定为 1280x720@60Hz。显示器应连接开发板 HDMI TX，摄像头预览窗口应位于电脑的物理 HDMI 输出。若使用 ToDesk 虚拟屏，可能只能看到桌面而不是物理 HDMI 信号，不能据此判定 FPGA HDMI TX 失败。

## 证据要求

提交问题时请同时提供：`evidence/RELEASE.json`、PDS 下载日志、UART 原始记录、bit SHA256 和屏幕现象。缺少 IDEN 时要按照 manifest 的 UART 协议判断；本版本协议声明为 `none`，因此没有 IDEN 不代表 JTAG 下载失败。

