# 上板前内存与接口约定

配置源：`competition/preboard-configs.json`。本约定冻结 CPU 侧地址和协议，
不假设 DDR 控制器、引脚、时钟或 PDS 器件已经确定。

## 两种配置

性能配置使用已验证的 `competition_top`：RV32IM、Machine mode、64 KiB TCM，
入口 `0x2000`，direct redirect 与 MUL E1 bypass 开启，predictor/DOT4 关闭。
UART/GPIO/timer 映射不变。这个配置可作为第一批上板对象。

应用配置使用 `top_cache_axi/src_v/riscv_top.v`，保持独立 I/D Cache。
它目前是接口规划，尚未与 competition 外设、共享 DDR、DMA 集成为完整顶层。
后续 `competition_cache` 应在外层添加互连，复用 CPU/cache 和外设实现。
DOT4 可以显式开启；默认仍关闭。不用应用配置替代性能配置的 CoreMark 结果。

## 最终地址图

所有边界均为包含端点的物理字节地址。

| 地址 | 内容 | 属性与当前状态 |
| --- | --- | --- |
| 00000000–0000ffff | TCM / 应用配置 boot SRAM | 性能配置已实现；cache 系统的 SRAM AXI target 待接入 |
| 10000000 / 10000004 | UART TX / STATUS | 已实现，uncached，仅数据访问 |
| 10000010 / 14 / 18 | GPIO OUT / IN / OE | 已实现，uncached |
| 10000020 / 24 | mtime low / high | 已实现，64-bit 计数器 |
| 10000028 / 2c | mtimecmp low / high | 已实现，64-bit 比较器 |
| 10000030 / 34 | timer control / status | 已实现，驱动 machine timer IRQ |
| 10010000–10010fff | accelerator control | 保留，未实现 |
| 10011000–10011fff | DMA control | 保留，未实现 |
| 80000000–80ffffff | cacheable DDR，16 MiB | 规划，映射 DDR offset 0 |
| 81000000–81ffffff | uncached DMA buffer，16 MiB | 保留，映射 DDR offset 16 MiB；没有 cacheable alias |

完整图要求至少 32 MiB 可用 DDR。若实际板卡容量不足，必须在软件启动时拒绝
超出物理容量的配置，不能让地址静默折返。更大 DDR 的扩展窗口另行版本化；
现有软件不依赖额外容量。weights、activation、workspace 的实际分配清单应由
模型导出决定，不能仅凭“模型小于 DDR”判定整机可容纳。

应用 cacheability 参数固定为 `MEM_CACHE_ADDR_MIN=0x80000000`、
`MEM_CACHE_ADDR_MAX=0x80ffffff`。`riscv_lsu.v` 使用 `>= MIN && <= MAX`。
当前 WSL cache workload 仍用 `0..ffffffff` 以复用低地址 ELF；这是验证配置，
不是上板配置。TCM 版本的 data-port mux 按 TCM 地址范围路由，不能将同名 cache
参数误当成其完整外设地址解码器。

## AXI 与需要补齐的模块

现有 I/D port 都是 32-bit data、4-bit ID 的独立 AXI burst master，line 为
32 bytes、refill/writeback 为 8 beats。顶层没有 AXI SIZE port，系统适配器需
固定 `ARSIZE=AWSIZE=2`。LOCK/PROT/CACHE/QOS 等侧带应在适配层明确定义。

| 缺口 | 接口约束 | 状态 |
| --- | --- | --- |
| I/D 共享 DDR arbiter | 前缀 master ID 或保存 response routing；两个 master 默认 ID 都为 0 | 本地系统集成待做 |
| 地址 decoder | boot SRAM、DDR、MMIO 分离；instruction port 访问 MMIO 必须报错 | 本地系统集成待做 |
| AXI burst → AXI-Lite MMIO | LEN=0 的 uncached 请求；保留独立 AW/W 握手及错误返回 | 本地系统集成待做 |
| DDR data-width adapter | 32-bit CPU beats 与控制器数据宽度转换，保持 byte strobe、LAST、backpressure | 依赖控制器接口 |
| DDR controller / CDC / reset | 等待 DDR 校准完成才释放 CPU；跨域使用真实异步通道 | 依赖板卡/PDS |
| boot image loader | SRAM/DDR 装载完成后启动；I/D cache reset 或明确失效 | 系统集成待做 |
| DMA / accelerator master | 接入同一 arbiter，以独立 ID 区分响应 | 仅保留窗口，不实现复杂 DMA |

现有 `dcache_mux` 根据 LSU cacheable 位选择 cache/uncached 路径，两条路径最终
汇入 D AXI。uncached 不意味着已经直连 competition 外设，外层 decoder/AXI-Lite
适配仍不可省略。ICache 对取指没有同样的 bypass 窗口；禁止从 MMIO 执行代码。
现有 peripherals 对未识别寄存器返回零/OKAY；未来系统 decoder 应对未分配的
窗口返回 DECERR，不能把所有外部访问都接到这个简单外设模块。

## Cache 与 DMA ownership

第一版使用独立 uncached buffer 窗口，CPU 与 DMA 通过明确 ownership 交接。
buffer 起始地址及长度按 32-byte line 对齐；避免同一物理内存同时存在 cached
和 uncached alias。CPU 发布任务前完成数据写入，再写 descriptor/doorbell；
完成中断后再读取结果。其 AXI ordering 必须在互连接入时做测试。

若后续允许 DMA 访问 cached buffer，必须补齐并验证 clean/invalidate 驱动。
源码存在非标准 cache CSR `0x3a0/0x3a1/0x3a2`（flush/writeback/invalidate），
它们占用了 PMP CSR 编号，因此默认 baseline 不支持 PMP。普通 FENCE 不能被
宣传为已验证的 DMA cache coherence。当前 dirty eviction 证据也不等于全部
cache maintenance 指令都经过验证。

Timer 有两条已有测试路径：core 的旧式 CSR mtimecmp/mcycle 路径，以及
competition 外设的 64-bit MMIO mtime/mtimecmp 输入。板级软件使用后者；它们
不等价于完整 CLINT/PLIC。外部中断为单路 MEIP，未来 DMA 中断聚合方案另行定义。

## 接入 DDR 后的首批门槛

1. reset/校准/装载顺序、boot SRAM 与 DDR 地址边界、未映射地址错误返回。
2. I/D 同时 miss 的仲裁、ID 返回、AW/W 分离、随机 backpressure、8-beat LAST。
3. 从 cache 顶层执行现有 UART/GPIO/timer 软件，证明 MMIO 确实 uncached。
4. DDR 实测带宽与 miss service cycles，随后重跑 CoreMark 和真实模型。
5. DMA ownership/缓存维护和传感器/显示链路完成后再测整机 latency/FPS。
