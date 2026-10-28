# D750 SoC 与 NPU 的 DDR 集成边界

ARCH67 的 NPU 不包含物理 DDR 控制器。板级 SoC 只保留一个
`DMA4DDR_ctrl_v1` 实例，由它的 `uiFDMA` 子模块产生唯一的 AXI4 Full
`AW/W/B/AR/R` 主接口，连接 DDR IP。NPU 通过专用的原生 NW/NR 接口接入
这个控制器；CPU、SD 和视频通道继续使用同一个控制器的 AXIS/流端口。

```text
NPU npu_soc_endpoint
  └─ npu_shared_dma / reader / CDC
       └─ NW (256-bit write), NR (256-bit read)
            └─ SoC DMA4DDR_ctrl_v1 (唯一物理 DMA owner)
                 └─ uiFDMA
                      └─ AXI4 Full AW/W/B/AR/R + DDR CDC
                           └─ DDR IP
```

这里的接口不是同一种协议：

| 层次 | 接口 | 用途 |
| --- | --- | --- |
| NPU ↔ SoC DMA | NW/NR | 256-bit 原生分块读写；带地址、beat 数、Grant/Take、Done、Error、Pending-B |
| CPU/SD ↔ SoC DMA | W1/W2/R2/R3 | 32-bit AXIS 数据流和命令寄存器 |
| SoC DMA ↔ DDR IP | AXI4 Full | 物理 AW/W/B/AR/R，包含 burst、Last、RESP 和 CDC |

因此不能在 NPU 内再次例化 `DMA4DDR_ctrl_v1` 或 `uiFDMA`，也不能把 NW/NR
直接改成 CPU 的 32-bit AXIS。这样会增加第二个物理 master、重复 CDC/FIFO，
并破坏现有的 CPU/NPU 共享仲裁和 Fence 语义。

实际板级顶层
`D750_NPU_YOLO_20261018/snapshot/source/colorbar2hdmi_ddr_test.sv`
已经满足这条边界：`g_npu` 中例化 `npu_soc_endpoint`，随后唯一的
`u_dma` 例化 `DMA4DDR_ctrl_v1`，并将 `.I_NW_req(nw_req_o)` 和
`.I_NR_req(nr_req_o)` 接到 NPU。该顶层还通过 `axi32_async_cdc` 将唯一的
M_AXI 接口接到 DDR IP，CPU 的 W1/R2/R3 和视频 W0/R0 仍然共享它。

## 仿真边界

仓库的 `bench/tb_graph74.sv` 是快速完整 74 算子回归入口。它使用
`shared_dma_fixture` 实例化一次与板级 DMA 相同 NW/NR 仲裁语义的
`DMA4DDR_ctrl_v1`，同时保留 CPU W1/R2 流。这个 fixture 是可替换的 DDR
模型，不是 NPU 内部的第二个控制器；真实厂商 DDR IP 和板级视频/SD 外设不
进入 Verilator full74，以保持回归速度和可复现性。

每次运行前，`run_arch67_nominal.py` 会检查这个边界。也可以单独执行：

```powershell
python .\sim\soc_boundary\check_soc_dma_boundary.py `
  --soc-root E:\PDS_CPU\D750_NPU_YOLO_20261018 `
  --write-report evidence\ARCH67_SOC_DMA_BOUNDARY.json
```

不传 `--soc-root` 时，脚本只审计仓库内的 bundled full74 边界，并把真实板级
检查标为 pending。脚本会拒绝以下错误：ARCH67 编译清单带入旧的
`npu_ddr_stream_adapter.sv`、NPU shared DMA 出现 AXI master、测试平台出现
多个 DMA owner、NW/NR 未连接，或板级顶层出现多个 `DMA4DDR_ctrl_v1`。

## 当前证据边界

- 结构审计可以证明 DMA owner、端口连接和源快照身份。
- bundled full74 nominal 可以证明 NW/NR 与 CPU AXIS 在共享 DMA 模型下的功能、
  Fence、反压和 5,329,783 拍基线。
- 它不等同于完整板级 SoC 仿真，也不替代真实 DDR IP、外设并发、PDS 综合或
  布局布线。板级 50/100 MHz 验证仍需在 D750 工程中单独执行。
- 压力档按照当前研发策略保持 pending。
