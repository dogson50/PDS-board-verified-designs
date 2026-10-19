# D750 L2 地址与填充 trace 初步结果

本记录来自 `tools/run_l2_trace.py` 的 testbench-only monitor。RTL、CoreMark 固件和统计窗口未改动；performance 与 validation 的 CRC、总周期均与基线完全一致。原始 CSV 保存在独立实验目录 `A:/PDS-D750-lab-20261019/l2_trace/`，没有写入发布工程。

## 已观察到的事实

| 项目 | performance | validation |
|---|---:|---:|
| L2 request | 472 | 448 |
| L2 miss | 366 | 366 |
| 不同 miss line | 366 | 366 |
| 重复 miss | 0 | 0 |
| miss latency | 26 cycles（全部） | 26 cycles（全部） |
| miss line 最小地址 | `0x840002c0` | `0x840002c0` |
| miss line 最大地址 | `0x84fffee0` | `0x84fffee0` |
| 相邻 32B line 的相邻 miss 次数 | 295/365（80.82%） | 289/365（79.18%） |
| 最长连续相邻 run | 30 lines | 18 lines |

地址跨度接近整个 16 MiB DDR 窗口，说明 miss 同时包含线性代码/数据段和跨区域访问；约 80% 的相邻 miss 对说明存在可研究的 stream 形状，但它不能单独证明硬件预取会有收益。由于窗口内没有重复 line，扩大 L2 容量或 way 的直接收益仍没有证据支持。

## 对下一轮 trace 的补充

旧脚本存在字段定义缺陷：`first_r,last_r` 实际不是握手时间；AXI 事件要求 miss 与 AR 同拍，可能漏掉全部 burst；旧产物的 I/D owner 也不能使用。上述地址和 hit/miss 总数须由新的握手 trace 交叉核验。新的 `tools/run_axi_fill.py` 独立记录实际 AR、首/末 R、I/D owner 和计时前/计时中/计时后阶段，原始旧结果保留供审计。后续还要增加：

- 每个 miss 的 critical-word offset、首个返回 beat 和最后一个返回 beat；
- line fill 是否被 CPU 请求完整暴露，以及 I/D outstanding 的重叠区间；
- warm-up、steady-state、CoreMark 算法阶段和更长迭代的分组统计；
- prefetch candidate 的准确率、覆盖率、late 率和污染率。

在这些字段完成前，不能把相邻 line 比例直接换算成 CoreMark 加速，也不能宣称 critical-word-first、MSHR 或预取已经有效。
