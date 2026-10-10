# v0.2.0 R0 以太网摄像头到 HDMI（B044）

这是 PGL200Pro / PG2L200H 开发板的 **B044 R0 实用验收版本**。
PC 端通过以太网发送 1280×720、RGB565 摄像头图像，板端接收后经过 W0 和 DDR，输出到物理 HDMI；同时板端将已接收的视频流回传到 PC 显示。

## 固化硬件

- 固件 ID：`0928B044`
- 顶层模块：`ethernet_video_hdmi_top`
- Bit 文件：`artifacts/build/ethernet_video_hdmi_top.sbit`
- Bit SHA256：`459a98e9f89b7e4ba9f0db7d75cf094521b1000edd25238bed3a82c4f5ba4540`
- 下载记录：`artifacts/evidence/programming.json`，Done=1
- PC 网卡：`169.254.82.148`
- 板卡网口：`169.254.82.2`

RTL、IP、约束、工程输入、时序审计和构建来源记录位于 `project/` 与 `artifacts/`。

## 一键运行

在 Windows PowerShell 中进入本目录后运行：

```powershell
& C:\Users\xj235\miniconda3\python.exe -u tools\run_camera_fpga_live_quality.py
```

脚本会：

1. 打开一次摄像头并关闭 DirectShow 自动曝光；
2. 根据当前场景校准并锁定曝光，默认增益为 0；
3. 使用轻度空间降噪，降低过曝和噪点；
4. 使用已验证的 native Winsock 发送器发送 UDP；
5. 打开 PC 端 `FPGA HDMI mirror` 接收窗口；
6. 同时驱动开发板物理 HDMI 输出。

停止方式：在窗口按 `Esc` 或 `q`，也可以在终端按 `Ctrl+C`。

参数示例：

```powershell
# 场景较亮时降低曝光
python tools\run_camera_fpga_live_quality.py --exposure -7

# 对比不使用空间降噪的传输效果
python tools\run_camera_fpga_live_quality.py --denoise none
```

程序采用有界帧队列，不会为每一帧创建文件；只保留状态信息和少量启动诊断图，避免内存和磁盘持续增长。

## 验收结果

使用同一份 B044 Bit 和已验证的 20 微秒发送节拍完成实测：

| 测试窗口 | 完整新帧 | 平均帧率 | 丢帧 | RGB565 像素差异 |
|---|---:|---:|---:|---:|
| 60.012 秒 | 1744/1800 | 29.0609 fps | 0.933 帧/秒 | 0 |
| 30 秒复测 | 857/900 | 28.5667 fps | 1.433 帧/秒 | 0 |

详细证据位于：

- `artifacts/evidence/native_camera_60s.json`
- `artifacts/evidence/native_camera_30s_repeat.json`
- `artifacts/evidence/reset_10fps_control.json`
- `artifacts/ACCEPTANCE.md`

本版本按“PC 实时窗口和开发板物理 HDMI 均可显示、约每秒丢 1～2 帧”的实用目标验收。严格零 FCS 错误、PVT 和外部 HDMI 采集等项目仍作为独立工程门槛保留，不改变本版本的 Bit 文件。
## 数据流走向图

下面的图展示一帧图像从 PC 摄像头、以太网、FPGA 接收与 DDR，到 HDMI 输出和 R0 回传 PC 的完整路径。

~~~mermaid
flowchart LR
    CAM[PC 摄像头<br/>1280×720] --> PRE[采集与预处理<br/>手动曝光 / 增益 / 轻度降噪]
    PRE --> PACK[RGB565 打包]
    PACK --> UDP_TX[UDP 发送器<br/>20 us packet-start period]
    UDP_TX --> PCNIC[PC 网卡<br/>169.254.82.148]
    PCNIC -->|以太网线| PHY[板端 PHY / RGMII<br/>169.254.82.2]
    PHY --> RX[GMII 接收与 CDC]
    RX --> FILTER[MAC 过滤 / FCS 监测]
    FILTER --> REASM[UDP 帧接收与重组]
    REASM --> W0[W0 准入]
    W0 --> LINK[视频链路]
    LINK --> DDRW[DDR 写入]
    DDRW --> DDR[(DDR3 帧缓冲)]
    DDR --> DDRR[DDR 读出]
    DDRR --> HDMI[HDMI 时序与输出]
    LINK --> R0[R0 accepted stream]
    R0 --> MIRROR[RGMII R0 回传]
    MIRROR --> PC_RX[PC 接收器<br/>FPGA HDMI mirror 窗口]
~~~

## 模块结构图

~~~mermaid
flowchart TB
    TOP[ethernet_video_hdmi_top]

    TOP --> NET[以太网接收与回传]
    NET --> RGMII[pgl_rgmii_rx<br/>gmii_rx_stage]
    NET --> CDC[gmii_packet_slot_cdc]
    NET --> MAC[gmii_mac_packet_filter<br/>gmii_fcs_monitor]
    NET --> UDP[pc_video_udp_rx]
    UDP --> ADMIT[pc_w0_admission]
    ADMIT --> LINK[ethernet_video_link]

    TOP --> MEM[DDR 视频缓存]
    MEM --> PACKER[dma_stream_packer]
    MEM --> DMA[DMA4DDR_ctrl_v1]
    MEM --> WFIFO[WFIFO_VIDEO / RFIFO_VIDEO]
    LINK --> MEM

    TOP --> DISP[HDMI 输出]
    DISP --> READ[hdmi_readout / hdmi_loop]
    DISP --> CTRL[ms7200_ctl / ms7210_ctl / ms72xx_ctl]
    MEM --> DISP

    LINK --> TAP[r0_mirror_tap]
    TAP --> RETURN[ethernet_r0_return]
    RETURN --> TX[pgl_rgmii_r0_mirror_tx]

    TOP --> CTRLPLANE[UART 诊断与启动控制]
    CTRLPLANE --> BRINGUP[pc_video_bringup_uart]
    CTRLPLANE --> DIAG[diag_uart_tx]
~~~

## 形象化系统架构图

~~~mermaid
flowchart LR
    subgraph PC[PC 主机]
        direction TB
        SENSOR[摄像头]
        QUALITY[曝光锁定<br/>轻度降噪]
        SENDER[RGB565 / UDP 发送]
        RECEIVER[UDP 接收与显示]
        UARTMON[UART 状态 / 固件 ID]
        SENSOR --> QUALITY --> SENDER
        RECEIVER --> WINDOW[FPGA HDMI mirror]
    end

    subgraph LINK[以太网数据平面]
        direction TB
        CABLE[千兆以太网链路]
        RXPATH[板端接收 / 帧重组]
        TXPATH[R0 回传]
        CABLE --> RXPATH
        TXPATH --> CABLE
    end

    subgraph FPGA[FPGA 板端]
        direction TB
        ACCEPT[W0 准入]
        BUFFER[DDR3 双向帧缓存]
        VIDEO[视频读出]
        R0PATH[accepted stream 镜像]
        UARTPORT[UART 诊断]
        RXPATH --> ACCEPT --> BUFFER --> VIDEO
        ACCEPT --> R0PATH --> TXPATH
    end

    subgraph DISPLAY[显示输出]
        direction TB
        HDMI[HDMI TX]
        MONITOR[物理 HDMI 显示器]
        VIDEO --> HDMI --> MONITOR
    end

    SENDER --> CABLE
    RXPATH --> ACCEPT
    R0PATH --> TXPATH
    TXPATH --> RECEIVER
    UARTPORT -.-> UARTMON
~~~

可编辑的 Mermaid 源文件保存在 diagrams/：

- diagrams/B044_data_flow.mmd
- diagrams/B044_module_structure.mmd
- diagrams/B044_architecture.mmd

这些图描述的是 B044 当前冻结实现：PC 端负责采集与预处理，FPGA 端负责以太网接收、W0 准入、DDR 缓存、HDMI 输出和 R0 回传。