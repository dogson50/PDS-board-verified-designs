# D750 NPU=1 整合候选：DMA 配置与 Boot 镜像复核（2026-10-22）

本次对照验证针对 `npu125_strict_seed3`，没有修改冻结 bitstream、main 或历史 verified 工程。

## DMA 对照仿真

为避免旧 testbench 同名顶层被 ModelSim 复用，新增唯一顶层 `tb_cpu_npu_dma0`，显式设置 `CPU_CACHE_DMA_ENABLE(0)`。ModelSim 编译和运行均通过：

```text
CPU_NPU_PASS cycles=168208 ctrl_writes=31 ctrl_reads=19 irq_cycles=10000
DDR_R=1056 DDR_W=575 legacy_grants=1620 npu_grants=11
Errors=0
```

证据：`evidence/sim/modelsim_cpu_npu_dma0_20261022b/`。这条结果说明 DMA=0 本身不会导致 CPU/NPU 固件回归失败；此前出现的 2,000,000 周期超时是误加载旧 `tb_cpu_npu` 顶层造成的，不能作为 DMA=0 失败证据。

## Boot 镜像匹配

当前整合工程的 `project/snapshot/source/soc/boot_image.memh` 与历史 v0.5 的 `boot_exact.bin` 不同：

| 项目 | SHA256 | 字节数 |
|---|---|---:|
| 当前 memh 提取的 Boot SRAM 镜像 | `26b065719241beaad8a2137307d9586c8f6f8c27dbe26f89d05851f45b8574a9` | 53416 |
| 历史 v0.5 `boot_exact.bin` | `6a75e2c954fd2309603d975738323a3ffb1c258687672da1e55692f06d4e2170` | 57344 |

使用历史 Boot 镜像时，板上只证明了 `XINGSHU_BOOT_V1 READY`，随后第一条 XBU1 DDR 命令被拒绝；这不能证明当前整合版的 DDR/CoreMark 路径失败。已加入 `tools/extract_boot_image.py`，并生成匹配当前 memh 的临时镜像：

`evidence/board_npu125_seed3/coremark_probe_currentboot/boot_current.bin`

该镜像仍需在板卡 COM7 恢复后，用同一共享锁流程重新执行 Boot、XBU1、DDR stress 和 CoreMark。当前机器此刻未枚举 COM7，因而本轮没有把未执行的实测标为通过。

## 当前验收边界

- PDS、bitstream、CPU/NPU/共享 DMA 仿真：已有证据通过。
- DMA=0 CPU/NPU 对照仿真：本轮新通过。
- 匹配当前整合版 Boot 的板级 DDR/CoreMark：待 COM7 恢复后执行。
- NPU 实际任务、USB 摄像头到 HDMI、LCD/GT911 并发和长时间稳定性：仍待实板验证。
