# 时序、资源与功能验证

## P&R 与 STA

PDS ADS 2025.2 build 211867，器件 `PG2L200H-6-FBB676`，CPU/总线 170 MHz，normal、seed 5、strategy 0、fanout guide 64，NPU=0。RTL 和 STA 主约束与 D715 保持不变，仅把 hold 优化目标设为 cross-SRB=100 ps、clock-tree=50 ps。没有新增 false path、multicycle 或关闭 hold 检查。

| 检查 | 最差余量 |
|---|---:|
| CPU slow setup | +0.010 ns |
| DDR PHY 跨时钟 slow setup | +0.006 ns |
| 全局 slow/fast hold | +0.021 ns |
| recovery | +0.257 ns |
| removal | +0.164 ns |
| skew | +0.211 ns |
| minimum pulse width | +0.035 ns |

12 组 setup、hold、recovery、removal、skew 和 minimum pulse width summary 全部无失败端点，TNS/THS 均为 0。完整原始报告见 `evidence/reports/timing_summary.txt` 与 `.rtr.gz` 归档；实现数据库在 `evidence/database`。

## 板上频率与 CoreMark

下载的比特流 SHA256 为 `89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed`。JTAG 配置成功后，独立 QPC 时间基准测得 CPU 频率范围 170.204729–170.247939 MHz，中值约 170.226334 MHz。

CoreMark 在私有 DDR `0x84000000` 运行 10000 iterations，程序 CRC 与 native oracle 一致：

| 模式 | cycles | CoreMark/MHz | CRC |
|---|---:|---:|---|
| performance | 1,868,713,708 | 5.351274493 | seed/list/matrix/state/final 全通过 |
| validation | 1,877,820,794 | 5.325321794 | seed/list/matrix/state/final 全通过 |

这是板级工程实测，`official_submission=false`；不是官方认证分数，也没有把仿真 10 iteration 结果混入板上成绩。

## DDR stress

`0x86000000` 处 1 MiB 区域运行全 0、全 1、地址相关、反相四种 pattern，共四轮；执行 65536 次 L2 maintenance 并完成 readback，结果通过。实际记录见 `evidence/board/stress_board_r2/RESULT.json`。

## 缓存命中率仿真

ModelSim SE-64 2020.4 对冻结 CPU、真实 L2 RTL 和 AXI memory model 运行 10 iteration CoreMark。它用于理解缓存行为，不代表物理 DDR 或 P&R：

| 模式 | L1I | L1D load | L2 |
|---|---:|---:|---:|
| performance | 99.96796% | 99.99845% | 22.45763% |
| validation | 99.96971% | 99.99847% | 18.30357% |

L1D 统计只覆盖 load；L2 统计为 line lookup 的 hits/(hits+misses)，不是板上硬件性能计数器。完整 JSON、runner、testbench 和源哈希在 `evidence/cache_sim`。

## 资源和边界

本 D750 证据包以时序和板上功能为主，资源精确值以 `RESULT.json`、PDS 报告和实现数据库为准；不要用重新布局布线后的资源/时序替代已验证 bit 的证据。最小 setup 余量只有 6 ps，尚未做温压扫描、长时间 endurance 或 NPU-on 闭合。
