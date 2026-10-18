# D750 数据流与维护流程

![数据流图](dataflow.svg)

## 取指

1. PC 进入 branch predictor 和 L1 I lookup。
2. L1 I 命中时直接返回指令；未命中时，AXI 请求经过 CPU AXI 适配和 L2 bridge。
3. 私有 DDR 的 cacheable line 在 L2 中查找；L2 命中返回完整 32-byte line，未命中则由 line bridge 发起八拍 32-bit AXI 读。
4. Boot SRAM、MMIO 或 uncached 地址绕过 L1/L2 的 line 分配路径。

## 数据访问

load/store 经 LSU 进入 L1 D。命中在 CPU 时钟域内完成；缺失、脏 victim、写回和填充由 L2 状态机串行管理，保持 single outstanding line transaction。非缓存访问由 Dmemory subsystem 直接转发到 Boot SRAM、MMIO 或共享 DDR。

## 写回和替换

L2 使用 write-back/write-allocate。替换 victim 脏时先通过 line bridge 写回 DDR；写回失败时保留旧 dirty 状态，避免丢失数据；填充失败时不安装新 tag。L2 是 non-inclusive，L1 line 不被强制复制到 L2。

## 启动与 DMA

Boot SRAM 先执行加载器；DDR training 完成后，UART/XBI 或 SD 路径可将大于 Boot SRAM 的程序搬到 DDR。SD→DDR 使用 DMA W2，硬件 DDR 由 `DMA4DDR_ctrl_v1` 统一仲裁。共享 DMA 区标记为 uncached，软件负责避免 CPU 与 DMA 的隐式一致性冲突。

## L2 maintenance

L1 D 操作通过请求/完成/错误旁带通知 L2。板上 DDR stress 使用与 D750 ISA 兼容的流程：写入 1 MiB pattern，访问不相交的 256 KiB 区域驱逐 L1，执行 `fence.i` 排空写回，再通过 L2 maintenance CSR 发出 clean/invalidate 命令并轮询完成，最后从 DDR 读回校验。首版使用不支持的 `cbo.flush`，见 `evidence/board` 中保留的失败记录。
