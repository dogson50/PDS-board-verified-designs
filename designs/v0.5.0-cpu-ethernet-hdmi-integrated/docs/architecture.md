# 集成架构与边界

本候选采用 C09 的唯一 DDR3 IP、共享 DMA 和 RV32IM/L1/L2/UART/SD。B044 仅提供以太网收发与视频适配。正式源为 `project/snapshot/source`；历史 `snapshot/source/ethernet` 排除出构建。父版本不修改。

## 时钟与数据流

| 域 | 频率 | 功能与跨域方式 |
|---|---:|---|
| soc_clk_200 | 200 MHz | CPU、L1/L2、Boot SRAM、UART、SD、共享 DMA |
| DDR UI | 125 MHz | 原生 DDR 控制器；通过完整 256 位 AXI 五通道 FIFO 桥连接 soc |
| ref_clk | 125 MHz | B044 解包、W0 像素、帧准入、RGMII 回传 |
| recovered RX | 外部 PHY | IDDR、FCS、packet-slot CDC；本地复位释放 |
| pix_clk | 74.25 MHz | R0 消费与 HDMI timing；读请求以 toggle 同步到 soc |

RGMII → 完整包 FCS/CDC → CAM0/UDP RGB565 parser → pc_w0_admission → W0 异步 FIFO → 共享 DMA → AXI CDC → DDR → R0 FIFO → HDMI。R0 回传仅观察 HDMI 接受的像素，不能反压 HDMI；4096 像素 FIFO、12 周期帧间隔已用两帧 720p 逐包/FCS/像素检查。

```mermaid
flowchart LR
  PHY["RGMII RX / 恢复时钟"] --> CRC["FCS + packet-slot CDC"]
  CRC --> UDP["125 MHz UDP / RGB565 / 帧准入"]
  UDP --> W0["W0 异步 FIFO"]
  W0 --> DMA["200 MHz 共享 DMA / 仲裁 / AXI 响应"]
  CPU["200 MHz RV32IM / L1 / 64 KiB L2"] <-->|"W1 / R2 / R3"| DMA
  CPU --> UART["UART Loader / MMIO"]
  CPU --> SD["SD 命令 / 数据控制"]
  SD -->|W2| DMA
  DMA <--> CDC["256 位 AXI CDC / 200 ↔ 125 MHz"]
  CDC <--> DDR["唯一 DDR3 Controller / PHY / 外部 DDR"]
  DMA --> R0["R0 FIFO / 已提交帧描述符"]
  R0 --> HDMI["74.25 MHz HDMI"]
  R0 --> TX["接受像素镜像 / FIFO4096 / UDP / RGMII TX"]
```

W0 源时钟为 ref_clk，不能接 pix_clk。三槽写环仅在该帧每个 AXI 写突发的 B 响应全部收齐后前进；不完整帧重启必须等待在途写结束和 FIFO 清空/复位确认。HDMI 的读缓冲来自已提交槽。帧号由 R0 描述符输出。测试采用 1280×720；改变宽度必须重新检查 FDMA 的 4 KiB 边界，640 宽的附加实验已发现跨界，不能作为受支持模式。

## 地址与通道

| CPU 地址 | 所有权 |
|---|---|
| 0x80000000–0x83ffffff | 视频/保留窗口，不进入 CPU 私有 Cache |
| 0x84000000–0x8fffffff | CPU 私有 Cache/L2 区 |
| 0x90000000 起 | 共享 DMA 区；SD 联合测试目的地址 0x900f0000 |
| 0x10000000 / 0x10001000 | UART / SD MMIO |

物理 DDR 地址由 C09 地址映射转换。W0/R0 专用视频，W1 为 CPU 写、W2 为 SD 写、R2/R3 为 CPU 数据/指令读。保留字节写使能、AXI 错误返回和轮询仲裁；NPU 在当前候选禁用。

三个视频槽的 DDR 本地起址为 `0x00000000 / 0x01000000 / 0x02000000`，每槽步长16 MiB；720p内部像素为32位，每帧占3,686,400字节。仿真将每槽前4 MiB分别映射至模型的三个独立区域，CPU私有区与共享区另行映射，地址越界直接FAIL。

## 仿真覆盖与限制

联合测试实例化真实 CPU/Cache、UART、SD 命令与数据引脚、B044 RGMII 原语/CRC/CDC/parser、帧准入、DMA、200→125 MHz AXI CDC、R0 和 HDMI。DDR 由带停顿的字节存储模型替代，检查 burst 对齐/4 KiB 边界/最后一拍，延迟 B 响应。CPU 执行私有/共享内存读写比较并在 UART 输出 J，以 MMIO 发起原生 SD 读取；SD 模型检查命令 CRC7、提供 CMD6 状态和数据 CRC16。

这不是 DDR PHY 电气仿真或完整封装顶层仿真。SD 仅将上电前空闲从 64000 缩短到 80 拍，其余时钟比与命令过程保持。联合测试 FIFO 深度与板上部分 CPU 通道默认值不同。两帧完整720p强化测试包含连续SD读取，四帧1280×240三槽复用和三轮复位测试关闭SD；CPU均持续执行内存自检。多帧测试等待测试ID显示以保证全部帧被核对。长时间实板压力、真实FPS或摄像头画面仍为PENDING。

## 时序优化

r7 将 L2 全量维护的脏位判定与 BRAM 读取分为两个周期；Boot SRAM 用已登记的逐字写地址；分支预测器训练索引使用已匹配的 pending PC，避免晚到执行 PC 穿过读/比较/写选择。其前提由 resolve_match 的完整 PC 相等保证，并以随机等价测试检查所有输出和表项。

跨域事件首级使用 PAP_ASYNC_REG 与保留属性，避免映射为移位存储器；约束只针对首级施加传输上界和 hold 例外。IO 原语连续采样/串行化，由 fabric 的有效位与包状态复位；TXC 在复位期间保持连续时钟。外部 PHY/HDMI 时序与物理链路仍需实板验收。

r9 的 `video_event_meta` 使用层级正则选择首级cell；PDS会同时把该cell的复位C引脚纳入max-delay/hold例外，不能描述成只匹配D引脚。第二级和普通复位叶节点不在此集合。原生AXI桥继承约束仍有同域max-delay警告；需结合完整例外表审查，不能仅凭no_clock=0签署全域/板级时序。

共享 uiFDMA 以独立 AW/B 在途计数保持写事务所有权；测试专门延后全部响应并让最后一个返回 SLVERR，防止最后 W 后首个 B 被误认成完成。

r12将L2每个数据way改为独立、每拍同步读，读set在请求接收或维护扫描前进时登记，保持原有请求周期。有效BTB项直接比较原始tag以减少初始化门控；TX payload字节寄存器每拍更新，serializer只在payload期间消费。sfifo复位入口精确匹配异步置位P引脚，并核对映射后的RS端点。

强化联合测试中，CPU不断执行缓存/共享区自检，并经MMIO轮询SD busy/error、重复读取LBA4。两帧720p期间有22427次真实W2握手与W0/R0同时活动，最后一份512字节SD数据和全部1843200个显示像素正确。该负载仍是功能仿真；实板与长期耐久验收PENDING。
