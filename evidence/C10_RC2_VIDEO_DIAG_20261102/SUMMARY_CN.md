# RC2完整视频帧：只读诊断已验证，实板根因待测

结论：**KEEP诊断原型，可进入唯一一次隔离实现；本轮没有综合、P&R或板卡操作。** 原`fae3063e...`位流、`1af6bf51...`ADF及冻结候选787文件SHA不变。实板仍只有前5760像素正确，不能据此判定DMA故障，也未实测“零commit”。

```mermaid
flowchart LR
  A[PHY/RGMII] --> B[原始/Stage FCS]
  B --> C[Packet Slot CDC / CRC门控]
  C --> D[CAM0顺序与完整帧检查]
  D --> E[Admission / Abort与真实ACK]
  E --> F[W0 FIFO / Native DMA / AXI BRESP]
  F --> G[无写错误的整帧Commit]
  G --> H[R0描述符与实际Take]
  H --> I[Readout / OSD / MS7210]
```

已确认绿色OSD到物理HDMI可见；部分DDR写入到完整帧交付是当前最窄**已测异常边界**。839B基础固件不提供视频，也不阻止自动R0；R0要求真实干净W0 commit。发送完成不证明任何后续节点通过。

| 快照域/偏移 | 实际观察信号及原RTL |
|---|---|
| RXC / `0x900` | `ethernet_video_link`原始/Stage FCS；`gmii_packet_slot_cdc.storage_drop_count`。后者原来没有接出。 |
| Parser125 / `0xa00` | Post/Gated FCS、MAC丢弃、`pc_video_udp_rx`包/像素/帧错/尾帧/Frame ID；`pc_w0_admission.debug_word/abort_toggle`；W0写侧占用/EOF像素数。 |
| Core125 / `0xb00` | `DMA4DDR_ctrl_v1`原生W0 take/busy/request/owner、活动bank地址、AW/B/BRESP；`WFIFO_VIDEO`实际整帧done/error、abort ACK、完成描述符数。 |
| Pixel / `0xc00` | `RFIFO_VIDEO`真实valid&&ready、首像素take、请求高电平周期、背压、最后有效take对应序号；HDMI初始化/DDR失败单bit同步。 |

全部为CPU `0x10003000`内偏移；[寄存器与真实源码行/SHA](REGISTER_MAP.json)。读`0x800`只触发观察器快照，`0x804`忙/有效/失败，`0x808`代次，`0x80c`四域ACK，`0x814`保留超时域。各域锁存并保持，ACK两级同步后额外等待；全部到齐才开放数据。源域缺时钟1ms超时并锁定失败，迟到ACK不翻为PASS。计数不清除、不影响数据通路；各域时间戳不能作精确全局排序，必须读发送前后同一复位epoch的差值。

验证：真实收包/FCS/门控/admission/W0/uiFDMA/AXI DDR模型/R0/MMIO CDC，1280×4短窗口，保留真实行宽、2048像素FIFO及80-beat描述符。正常两帧逐像素读回，bank0→1、序号1→2；每帧5120像素、640 native beats、40 AW/B、5120实际R0 take。丢包、坏CRC、FIFO溢出均准确诊断并经真实ACK恢复；注入5个BRESP错误，只产生失败完成、无干净commit及R0 take。31次独立CDC锁存、忙时重复触发拒绝、缺RX时钟/迟到ACK/复位通过。**无未知值放行**：读完后空描述符头无效，观察器已改为保留真正接受像素时的序号；早期失败原件保留。见[结果与限制](RESULT.json)、[22份原件与外部250文件索引](INDEX.json)。60条仿真警告已逐类核对为旧fixture常量宽度/未用输出，不隐藏或等同PDS签核。

最小改动：新增`vision_video_diag.sv`；隔离修改Top、Ethernet wrapper、DMA观察输出、endpoint只读解码四文件，差异见[overlay.patch](overlay.patch)。未修改FIFO、仲裁、包解析、commit、R0或HDMI相位。静态估算约3.2k FF及计数/读MUX LUT，无新增功能RAM/APM；**不是综合实测**。1940B快照固件已构建，SHA `fbde052808f2cc690d20eafc47337ef318f8f9cb0b0e74a1f26a1b9774359072`；未执行CPU/实板资格。离线UART解码器会拒绝超时、截断、重复地址及跨复位/饱和差值。

下一次唯一实现方案：新`rc2_video_diag_r1`仅应用该overlay，完整复制同源Boot/ROM/PLL/FDC及输入清单；先一次综合核对宏资源、约3.2k FF增量与MMIO路径，再沿用Seed5/decon1做一次Place/Route。预算综合20分钟、Place15分钟、Route30分钟；资源异常、工具错误、10分钟无进度或违例无法合法收敛立即保存并停止，不扫Seed。审核快照bundle实际稳定路径/新同步器、CPU/NPU Slow/Fast和HDMI27端点四组覆盖、153引脚、Boot INIT及独立合法性边界；新位流使用新报告和SHA，不能继承旧RC2资格。**这只是计划，本轮不执行。**

下一次实板条件：新位流通过上述核验后另行申请易失配置许可；持真实字节锁，先读基线，再仅发一帧已知Frame ID/1317个CAM0包，停发后取快照。计数链PASS要求921600接纳像素、1次干净commit、115200 native beats、7200 AW/B、零FCS/存储/顺序/溢出/BRESP故障、R0至少921600 take及有效序号；可见八色条纹才算画面PASS。任一失败即保存快照并停止，不循环发帧；按上图最早异常边界定位，不先改DMA。若工具链计数完整仍黑屏，继续核对实际R0像素到Readout，不宣称显示PASS。超时、无ACK、串口异常立即停，保留原件；冻结旧位流可作授权回滚，不写Flash/SD。

复现：`py -3 experiments/vision_video/video_diag.py --attempt <新编号>`；仿真日志解码示例：`py -3 experiments/vision_video/video_diag_decode.py <video_diag_r8/snapshots_uart.txt> --before 0 --after 1 --pixels 5120`。不连接SSH/JTAG/UART。
