# 架构和关键改动

## 数据路径

电脑 HDMI 输入先由 MS7200 接收器解码为 RGB 并产生 W0 时序。`hdmi_in_w0_adapter.sv` 把接收流转换为内部视频接口，DDR DMA 模块按帧写入和读出缓存，`hdmi_readout.sv` 按 720p60 时序送给 MS7210 TX。CPU、LCD、GT911 和 UART 使用独立 SoC 外设通道，不参与像素时钟域的握手。

## TX 初始化修复

`ms72xx_ctl.v` 同时实例化 RX 控制器 `ms7200_ctl.v` 和 TX 控制器 `ms7210_ctl.v`。旧连接要求 RX FSM 先报告 `init_over`，但输入锁定未完成时该信号一直为 0，TX 因此无法开始。当前实现：

```verilog
// HDMI 输入采用固定 720p EDID；TX 初始化不能等待 RX 锁定。
assign init_over_rx = 1'b1;

// RX FSM 的完成信号不再驱动共享选择器，避免多驱动和启动死锁。
.init_over       (/* RX init bypassed */),
```

共享 I2C 选择仍由 `init_over_rx` 和 TX `init_over` 控制，TX 配置完成后才释放选择器。这个修复不改变视频帧缓存协议，也不启用以太网或 R0。

## 时序和验证

时序证据位于 `evidence/TIMING.rtr`，报告为 `Design Summary : All Constraints Met.`。远程下载证据分别记录本地/远端 bit SHA、PDS Done bit、CPU UART 下载返回码和 8 秒 UART 原始记录；摄像头检查只证明电脑源和显示路径，物理显示器仍需人工验收。

