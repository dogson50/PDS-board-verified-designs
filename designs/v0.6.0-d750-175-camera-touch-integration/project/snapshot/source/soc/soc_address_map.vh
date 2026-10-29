// SPDX-License-Identifier: BSD-3-Clause
// Common CPU/DDR address contract.
//
// CPU addresses are byte addresses.  The Pango DDR controller consumes a
// 30-bit byte address, so a CPU DDR address is translated exactly once by
// subtracting CPU_DDR_BASE_ADDR.  DMA4DDR_ctrl_v1 already produces the local
// DDR address and must not be translated again.
// 中文说明：CPU 使用 SoC 字节地址，DMA/NPU 使用 DDR 局部字节地址；唯一
// 的减基址动作发生在 CPU 32→256 桥，DMA 不得再次减基址。

`ifndef SOC_ADDRESS_MAP_VH
`define SOC_ADDRESS_MAP_VH

`define SOC_BOOT_BASE_ADDR       32'h00000000
`define SOC_BOOT_LIMIT_ADDR      32'h0000ffff
// 0x10000000-0x1000002b was the legacy DMA CSR/FIFO window.  It is now
// intentionally unmapped; a future peripheral subsystem owns its CSR decode.
`define SOC_MMIO_BASE_ADDR       32'h10000000
`define SOC_MMIO_LIMIT_ADDR      32'h1fffffff
`define SOC_UART_BASE_ADDR       32'h10000000
// Peripheral sub-windows inside the AXI MMIO range.  soc_interconnect
// validates the complete transaction against SOC_MMIO_*; the peripheral
// subsystem performs this second-level decode.
`define SOC_SD_BASE_ADDR         32'h10001000
`define SOC_LED_BASE_ADDR        32'h10002000
`define SOC_L2_MAINT_BASE_ADDR   32'h10004000
`define SOC_NPU_BASE_ADDR        32'h10003000
// PF26 offset -> dedicated noncached shared window. Translation is applied
// once in npu_shared_dma; CPU uses SOC_CPU_SHARED_BASE_ADDR + PF26 offset.
`define SOC_NPU_DDR_LOCAL_BASE   32'h10000000
`define SOC_NPU_OFFSET_LIMIT     32'h0fffffff

// ddr3_bist: CTRL_ADDR_WIDTH=28 and AXI_ADDR_SHIFT=2.
`define SOC_DDR_SIZE_BYTES       32'h40000000
`define SOC_CPU_DDR_BASE_ADDR    32'h80000000
`define SOC_CPU_DDR_LIMIT_ADDR   32'hbfffffff

// Existing video DMA W0/R0 uses local DDR offset 0.  Keep its frame-buffer
// carve-out non-cacheable from the CPU side.
`define SOC_VIDEO_DDR_LOCAL_BASE 32'h00000000
`define SOC_VIDEO_DDR_LOCAL_LIMIT 32'h03ffffff
`define SOC_CPU_SHARED_BASE_ADDR 32'h90000000
`define SOC_CPU_SHARED_LIMIT_ADDR 32'h9fffffff
// Explicit software-owned DMA buffers; original NPU addresses remain uncached.
// No aliases: CPU 0x98000000 maps to DDR-local 0x18000000, NPU offset 0x08000000.
`define SOC_DMA_CACHED_BASE_ADDR  32'h98000000
`define SOC_DMA_CACHED_LIMIT_ADDR 32'h9bffffff

// C10 graph payload transport windows. Descriptors carry offsets; the
// shared DMA translates them once to local DDR and the CPU uses the uncached
// alias. These are address-contract constants, not a board-load claim.
`define SOC_C10_FEATURE_OFFSET   32'h00400000
`define SOC_C10_FEATURE_BYTES    32'h00640000
`define SOC_C10_RGB_OFFSET       32'h02400000
`define SOC_C10_RGB_BYTES        32'h0012c000
`define SOC_C10_MODEL_OFFSET     32'h02800000
`define SOC_C10_MODEL_END_OFFSET 32'h06d06800
`define SOC_C10_LOCAL_BASE_ADDR  32'h10000000
`define SOC_C10_CPU_ALIAS_BASE   32'h90000000

// The CPU private cacheable window is deliberately separate from the shared
// DMA/NPU window.  It can be changed by the cpu_subsystem parameters, but the
// software-visible map remains one-to-one with physical DDR.
`define SOC_CPU_PRIVATE_CACHE_BASE 32'h84000000
`define SOC_CPU_PRIVATE_CACHE_LIMIT 32'h8fffffff

`define SOC_DDR_AXI_ADDR_WIDTH   30
`define SOC_DDR_AXI_DATA_WIDTH  256
`define SOC_DDR_AXI_ID_WIDTH    8
`define SOC_DDR_AXI_SIZE        3'd5

`endif
