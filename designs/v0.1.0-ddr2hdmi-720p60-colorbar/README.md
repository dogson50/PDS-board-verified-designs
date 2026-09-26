# v0.1.0 — DDR-to-HDMI 720p60 Colorbar

- 状态：✅ 上板验证通过
- 验证日期：2026-09-26
- FPGA：紫光同创 Logos2 PG2L200H-6FBB676
- 顶层：`colorbar2hdmi_ddr_test`
- 输出：HDMI 1280×720 @ 60 Hz 彩条
- 复位：KEY0，低有效

## 数据通路

```text
Colorbar 32-bit pixel stream
  -> 32/256-bit write FIFO
  -> DMA4DDR_ctrl_v1 / uiFDMA
  -> Logos2 HMIC_S DDR3 AXI interface
  -> DDR3
  -> DMA read channel R0
  -> 256/32-bit read FIFO
  -> HDMI active video
```

## 本版关键修复

1. `source/ddr/sfifo.v`
   - 将 256→32 位读路径改成双 256-bit 缓存和预取结构；
   - 消除每 8 个像素后的固定等待气泡；
   - 下游暂停时保持输出，恢复后保持数据顺序。

2. `source/ddr/RFIFO_VIDEO.v`
   - `tvalid` 只由 FIFO 非空决定；
   - 仅在 `tvalid && tready` 时 pop，并推进坐标、`tuser`、`tlast`。

3. `source/ddr/DMA4DDR_ctrl_v1.v`
   - 来源于 `dogson50/ddr-multichannel-dma`；
   - 将默认 AXI 数据宽度由 128 bit 适配为 HMIC_S 的 256 bit；
   - AXI ID 宽度参数化并适配为 8 bit；
   - AXI 数据、WSTRB 和读数据端口随参数变化。

4. `source/colorbar2hdmi_ddr_test.sv`
   - 修正 KEY0 低有效复位极性；
   - 修正 DDR `mem_dm` 顶层端口方向。

5. `colorbar2hdmi_ddr_test.fdc`
   - 恢复 DDR PHY multicycle path 和 clock uncertainty 约束。

## 验证结果

### FIFO 定向仿真

```text
PASS: 256 pixels transferred in 256 consecutive read clocks
SFIFO_UNPACK_TB PASS: continuous and stalled transfers are correct
```

### DMA + AXI BRAM 行为仿真

```text
DMA_AXI_BRAM: pixels=256 bubbles=0 errors=0
DMA_AXI_BRAM_TB PASS
```

### Post-route 时序

```text
Slow setup WNS = +0.107 ns
Slow hold  WHS = +0.053 ns
Failing endpoints = 0
```

## 最终 bitstream

```text
artifacts/colorbar2hdmi_ddr_test_dma_fix_final_20260925_234038.sbit
SHA256: 574F3312C67E6DDBC167C6666E6FF8C5F30944BE24D98E0DDD66F56EF9D58408
```

## 目录

- `project/`：PDS 工程、RTL、约束和工程使用的 IP 文件；
- `simulation/`：定向 testbench 和 PASS 日志；
- `artifacts/`：最终 bitstream、构建日志和时序报告；
- `media/`：上板图片/视频说明。

## DDR DMA 来源与许可

`project/source/ddr/DMA4DDR_ctrl_v1.v` 及相关 DMA RTL 基于：

```text
https://github.com/dogson50/ddr-multichannel-dma
```

上游 Covered Source 使用 CERN-OHL-P-2.0，原有 SPDX、Copyright 和 Source Location 声明均保留。本版本的主要增量是 Logos2 HMIC_S AXI 接口适配、`sfifo` 连续吞吐改进以及 `RFIFO_VIDEO` 握手修复。

`uiFDMA.v` 和 PDS 生成 IP 不属于上述上游仓库的 Covered Source；当前仓库为团队私有上板归档。在将仓库改为公开之前，应单独复核这些文件的许可和再分发条件。
## 上板实拍

![DDR-to-HDMI 720p60 彩条上板实拍](media/hdmi-colorbar-output.jpg)

上板演示视频作为 `v0.1.0` Release 附件保存：

```text
v0.1.0-ddr2hdmi-720p60-colorbar-demo.mp4
```

图片和视频校验值见 [`media/README.md`](media/README.md)。

