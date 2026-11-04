// SPDX-License-Identifier: BSD-3-Clause
// CPU D-side AXI one-to-two router facade.
//
// soc_axi_addr_decoder classifies AW and AR independently. The single
// soc_axi_master_mux instance below owns transaction state and routes each
// complete AXI transaction to storage or MMIO. The CPU I-side path bypasses
// this fabric and is handled by Imemory_subsystem.
`include "soc_address_map.vh"

module soc_interconnect #(
    parameter [31:0] BOOT_BASE_ADDR = 32'h00000000,
    parameter [31:0] BOOT_LIMIT_ADDR = 32'h0000ffff,
    parameter [31:0] DDR_BASE_ADDR = `SOC_CPU_DDR_BASE_ADDR,
    parameter [31:0] DDR_LIMIT_ADDR = `SOC_CPU_DDR_LIMIT_ADDR,
    parameter [31:0] MMIO_BASE_ADDR = `SOC_MMIO_BASE_ADDR,
    parameter [31:0] MMIO_LIMIT_ADDR = `SOC_MMIO_LIMIT_ADDR
) (
    input wire clk_i, input wire rst_i,
    input wire cpu_d_awvalid_i, output wire cpu_d_awready_o,
    input wire [31:0] cpu_d_awaddr_i, input wire [3:0] cpu_d_awid_i,
    input wire [7:0] cpu_d_awlen_i, input wire [2:0] cpu_d_awsize_i,
    input wire [1:0] cpu_d_awburst_i, input wire cpu_d_awlock_i,
    input wire [3:0] cpu_d_awcache_i, input wire [2:0] cpu_d_awprot_i,
    input wire [3:0] cpu_d_awqos_i, input wire [3:0] cpu_d_awregion_i,
    input wire cpu_d_wvalid_i, output wire cpu_d_wready_o,
    input wire [31:0] cpu_d_wdata_i, input wire [3:0] cpu_d_wstrb_i,
    input wire cpu_d_wlast_i, output wire cpu_d_bvalid_o,
    input wire cpu_d_bready_i, output wire [1:0] cpu_d_bresp_o,
    output wire [3:0] cpu_d_bid_o,
    input wire cpu_d_arvalid_i, output wire cpu_d_arready_o,
    input wire [31:0] cpu_d_araddr_i, input wire [3:0] cpu_d_arid_i,
    input wire [7:0] cpu_d_arlen_i, input wire [2:0] cpu_d_arsize_i,
    input wire [1:0] cpu_d_arburst_i, input wire cpu_d_arlock_i,
    input wire [3:0] cpu_d_arcache_i, input wire [2:0] cpu_d_arprot_i,
    input wire [3:0] cpu_d_arqos_i, input wire [3:0] cpu_d_arregion_i,
    output wire cpu_d_rvalid_o, input wire cpu_d_rready_i,
    output wire [31:0] cpu_d_rdata_o, output wire [1:0] cpu_d_rresp_o,
    output wire [3:0] cpu_d_rid_o, output wire cpu_d_rlast_o,

    // Storage endpoint: Dmemory_subsystem.
    output wire mem_axi_awvalid_o, input wire mem_axi_awready_i,
    output wire [31:0] mem_axi_awaddr_o, output wire [3:0] mem_axi_awid_o,
    output wire [7:0] mem_axi_awlen_o, output wire [2:0] mem_axi_awsize_o,
    output wire [1:0] mem_axi_awburst_o, output wire mem_axi_awlock_o,
    output wire [3:0] mem_axi_awcache_o, output wire [2:0] mem_axi_awprot_o,
    output wire [3:0] mem_axi_awqos_o, output wire [3:0] mem_axi_awregion_o,
    output wire mem_axi_wvalid_o, input wire mem_axi_wready_i,
    output wire [31:0] mem_axi_wdata_o, output wire [3:0] mem_axi_wstrb_o,
    output wire mem_axi_wlast_o, input wire mem_axi_bvalid_i,
    output wire mem_axi_bready_o, input wire [1:0] mem_axi_bresp_i,
    input wire [3:0] mem_axi_bid_i,
    output wire mem_axi_arvalid_o, input wire mem_axi_arready_i,
    output wire [31:0] mem_axi_araddr_o, output wire [3:0] mem_axi_arid_o,
    output wire [7:0] mem_axi_arlen_o, output wire [2:0] mem_axi_arsize_o,
    output wire [1:0] mem_axi_arburst_o, output wire mem_axi_arlock_o,
    output wire [3:0] mem_axi_arcache_o, output wire [2:0] mem_axi_arprot_o,
    output wire [3:0] mem_axi_arqos_o, output wire [3:0] mem_axi_arregion_o,
    input wire mem_axi_rvalid_i, output wire mem_axi_rready_o,
    input wire [31:0] mem_axi_rdata_i, input wire [1:0] mem_axi_rresp_i,
    input wire [3:0] mem_axi_rid_i, input wire mem_axi_rlast_i,

    // Peripheral endpoint: MMIO/UART.
    output wire periph_axi_awvalid_o, input wire periph_axi_awready_i,
    output wire [31:0] periph_axi_awaddr_o, output wire [3:0] periph_axi_awid_o,
    output wire [7:0] periph_axi_awlen_o, output wire [2:0] periph_axi_awsize_o,
    output wire [1:0] periph_axi_awburst_o, output wire periph_axi_awlock_o,
    output wire [3:0] periph_axi_awcache_o, output wire [2:0] periph_axi_awprot_o,
    output wire [3:0] periph_axi_awqos_o, output wire [3:0] periph_axi_awregion_o,
    output wire periph_axi_wvalid_o, input wire periph_axi_wready_i,
    output wire [31:0] periph_axi_wdata_o, output wire [3:0] periph_axi_wstrb_o,
    output wire periph_axi_wlast_o, input wire periph_axi_bvalid_i,
    output wire periph_axi_bready_o, input wire [1:0] periph_axi_bresp_i,
    input wire [3:0] periph_axi_bid_i,
    output wire periph_axi_arvalid_o, input wire periph_axi_arready_i,
    output wire [31:0] periph_axi_araddr_o, output wire [3:0] periph_axi_arid_o,
    output wire [7:0] periph_axi_arlen_o, output wire [2:0] periph_axi_arsize_o,
    output wire [1:0] periph_axi_arburst_o, output wire periph_axi_arlock_o,
    output wire [3:0] periph_axi_arcache_o, output wire [2:0] periph_axi_arprot_o,
    output wire [3:0] periph_axi_arqos_o, output wire [3:0] periph_axi_arregion_o,
    input wire periph_axi_rvalid_i, output wire periph_axi_rready_o,
    input wire [31:0] periph_axi_rdata_i, input wire [1:0] periph_axi_rresp_i,
    input wire [3:0] periph_axi_rid_i, input wire periph_axi_rlast_i
);
    wire [1:0] aw_target, ar_target;
    wire aw_legal, ar_legal;
    // The router distinguishes only storage versus MMIO, and gates this
    // choice with legal. A legal MMIO request is exactly one word. Keep
    // Boot/DDR priority for overlapping parameter windows.
    function word_in_window;
        input [31:0] addr, base_addr, limit_addr;
        begin
            word_in_window = 1'b0;
            if ((limit_addr >= 32'd3) && (addr >= base_addr) &&
                (addr <= limit_addr-32'd3)) word_in_window = 1'b1;
        end
    endfunction
    wire aw_mmio = (cpu_d_awlen_i == 0) &&
        !word_in_window(cpu_d_awaddr_i, BOOT_BASE_ADDR, BOOT_LIMIT_ADDR) &&
        !word_in_window(cpu_d_awaddr_i, DDR_BASE_ADDR, DDR_LIMIT_ADDR) &&
         word_in_window(cpu_d_awaddr_i, MMIO_BASE_ADDR, MMIO_LIMIT_ADDR);
    wire ar_mmio = (cpu_d_arlen_i == 0) &&
        !word_in_window(cpu_d_araddr_i, BOOT_BASE_ADDR, BOOT_LIMIT_ADDR) &&
        !word_in_window(cpu_d_araddr_i, DDR_BASE_ADDR, DDR_LIMIT_ADDR) &&
         word_in_window(cpu_d_araddr_i, MMIO_BASE_ADDR, MMIO_LIMIT_ADDR);
    wire [1:0] aw_route_target = aw_mmio ? 2'd2 : 2'd0;
    wire [1:0] ar_route_target = ar_mmio ? 2'd2 : 2'd0;


    soc_axi_addr_decoder #(
        .BOOT_BASE_ADDR(BOOT_BASE_ADDR), .BOOT_LIMIT_ADDR(BOOT_LIMIT_ADDR),
        .DDR_BASE_ADDR(DDR_BASE_ADDR), .DDR_LIMIT_ADDR(DDR_LIMIT_ADDR),
        .MMIO_BASE_ADDR(MMIO_BASE_ADDR), .MMIO_LIMIT_ADDR(MMIO_LIMIT_ADDR)
    ) u_aw_decoder (
        .addr_i(cpu_d_awaddr_i), .len_i(cpu_d_awlen_i),
        .size_i(cpu_d_awsize_i), .burst_i(cpu_d_awburst_i),
        .target_o(aw_target), .legal_o(aw_legal)
    );

    soc_axi_addr_decoder #(
        .BOOT_BASE_ADDR(BOOT_BASE_ADDR), .BOOT_LIMIT_ADDR(BOOT_LIMIT_ADDR),
        .DDR_BASE_ADDR(DDR_BASE_ADDR), .DDR_LIMIT_ADDR(DDR_LIMIT_ADDR),
        .MMIO_BASE_ADDR(MMIO_BASE_ADDR), .MMIO_LIMIT_ADDR(MMIO_LIMIT_ADDR)
    ) u_ar_decoder (
        .addr_i(cpu_d_araddr_i), .len_i(cpu_d_arlen_i),
        .size_i(cpu_d_arsize_i), .burst_i(cpu_d_arburst_i),
        .target_o(ar_target), .legal_o(ar_legal)
    );

    soc_axi_master_mux u_cpu_d_router (
        .clk_i(clk_i), .rst_i(rst_i),
        .cpu_awvalid_i(cpu_d_awvalid_i), .cpu_awready_o(cpu_d_awready_o),
        .cpu_awaddr_i(cpu_d_awaddr_i), .cpu_awid_i(cpu_d_awid_i),
        .cpu_awlen_i(cpu_d_awlen_i), .cpu_awsize_i(cpu_d_awsize_i),
        .cpu_awburst_i(cpu_d_awburst_i), .cpu_awlock_i(cpu_d_awlock_i),
        .cpu_awcache_i(cpu_d_awcache_i), .cpu_awprot_i(cpu_d_awprot_i),
        .cpu_awqos_i(cpu_d_awqos_i), .cpu_awregion_i(cpu_d_awregion_i),
        .cpu_wvalid_i(cpu_d_wvalid_i), .cpu_wready_o(cpu_d_wready_o),
        .cpu_wdata_i(cpu_d_wdata_i), .cpu_wstrb_i(cpu_d_wstrb_i),
        .cpu_wlast_i(cpu_d_wlast_i), .cpu_bvalid_o(cpu_d_bvalid_o),
        .cpu_bready_i(cpu_d_bready_i), .cpu_bresp_o(cpu_d_bresp_o),
        .cpu_bid_o(cpu_d_bid_o), .cpu_arvalid_i(cpu_d_arvalid_i),
        .cpu_arready_o(cpu_d_arready_o), .cpu_araddr_i(cpu_d_araddr_i),
        .cpu_arid_i(cpu_d_arid_i), .cpu_arlen_i(cpu_d_arlen_i),
        .cpu_arsize_i(cpu_d_arsize_i), .cpu_arburst_i(cpu_d_arburst_i),
        .cpu_arlock_i(cpu_d_arlock_i), .cpu_arcache_i(cpu_d_arcache_i),
        .cpu_arprot_i(cpu_d_arprot_i), .cpu_arqos_i(cpu_d_arqos_i),
        .cpu_arregion_i(cpu_d_arregion_i), .cpu_rvalid_o(cpu_d_rvalid_o),
        .cpu_rready_i(cpu_d_rready_i), .cpu_rdata_o(cpu_d_rdata_o),
        .cpu_rresp_o(cpu_d_rresp_o), .cpu_rid_o(cpu_d_rid_o),
        .cpu_rlast_o(cpu_d_rlast_o), .aw_target_i(aw_route_target),
        .aw_legal_i(aw_legal), .ar_target_i(ar_route_target),
        .ar_legal_i(ar_legal),

        .storage_awvalid_o(mem_axi_awvalid_o), .storage_awready_i(mem_axi_awready_i),
        .storage_awaddr_o(mem_axi_awaddr_o), .storage_awid_o(mem_axi_awid_o),
        .storage_awlen_o(mem_axi_awlen_o), .storage_awsize_o(mem_axi_awsize_o),
        .storage_awburst_o(mem_axi_awburst_o), .storage_awlock_o(mem_axi_awlock_o),
        .storage_awcache_o(mem_axi_awcache_o), .storage_awprot_o(mem_axi_awprot_o),
        .storage_awqos_o(mem_axi_awqos_o), .storage_awregion_o(mem_axi_awregion_o),
        .storage_wvalid_o(mem_axi_wvalid_o), .storage_wready_i(mem_axi_wready_i),
        .storage_wdata_o(mem_axi_wdata_o), .storage_wstrb_o(mem_axi_wstrb_o),
        .storage_wlast_o(mem_axi_wlast_o), .storage_bvalid_i(mem_axi_bvalid_i),
        .storage_bready_o(mem_axi_bready_o), .storage_bresp_i(mem_axi_bresp_i),
        .storage_bid_i(mem_axi_bid_i), .storage_arvalid_o(mem_axi_arvalid_o),
        .storage_arready_i(mem_axi_arready_i), .storage_araddr_o(mem_axi_araddr_o),
        .storage_arid_o(mem_axi_arid_o), .storage_arlen_o(mem_axi_arlen_o),
        .storage_arsize_o(mem_axi_arsize_o), .storage_arburst_o(mem_axi_arburst_o),
        .storage_arlock_o(mem_axi_arlock_o), .storage_arcache_o(mem_axi_arcache_o),
        .storage_arprot_o(mem_axi_arprot_o), .storage_arqos_o(mem_axi_arqos_o),
        .storage_arregion_o(mem_axi_arregion_o), .storage_rvalid_i(mem_axi_rvalid_i),
        .storage_rready_o(mem_axi_rready_o), .storage_rdata_i(mem_axi_rdata_i),
        .storage_rresp_i(mem_axi_rresp_i), .storage_rid_i(mem_axi_rid_i),
        .storage_rlast_i(mem_axi_rlast_i),

        .periph_awvalid_o(periph_axi_awvalid_o), .periph_awready_i(periph_axi_awready_i),
        .periph_awaddr_o(periph_axi_awaddr_o), .periph_awid_o(periph_axi_awid_o),
        .periph_awlen_o(periph_axi_awlen_o), .periph_awsize_o(periph_axi_awsize_o),
        .periph_awburst_o(periph_axi_awburst_o), .periph_awlock_o(periph_axi_awlock_o),
        .periph_awcache_o(periph_axi_awcache_o), .periph_awprot_o(periph_axi_awprot_o),
        .periph_awqos_o(periph_axi_awqos_o), .periph_awregion_o(periph_axi_awregion_o),
        .periph_wvalid_o(periph_axi_wvalid_o), .periph_wready_i(periph_axi_wready_i),
        .periph_wdata_o(periph_axi_wdata_o), .periph_wstrb_o(periph_axi_wstrb_o),
        .periph_wlast_o(periph_axi_wlast_o), .periph_bvalid_i(periph_axi_bvalid_i),
        .periph_bready_o(periph_axi_bready_o), .periph_bresp_i(periph_axi_bresp_i),
        .periph_bid_i(periph_axi_bid_i), .periph_arvalid_o(periph_axi_arvalid_o),
        .periph_arready_i(periph_axi_arready_i), .periph_araddr_o(periph_axi_araddr_o),
        .periph_arid_o(periph_axi_arid_o), .periph_arlen_o(periph_axi_arlen_o),
        .periph_arsize_o(periph_axi_arsize_o), .periph_arburst_o(periph_axi_arburst_o),
        .periph_arlock_o(periph_axi_arlock_o), .periph_arcache_o(periph_axi_arcache_o),
        .periph_arprot_o(periph_axi_arprot_o), .periph_arqos_o(periph_axi_arqos_o),
        .periph_arregion_o(periph_axi_arregion_o), .periph_rvalid_i(periph_axi_rvalid_i),
        .periph_rready_o(periph_axi_rready_o), .periph_rdata_i(periph_axi_rdata_i),
        .periph_rresp_i(periph_axi_rresp_i), .periph_rid_i(periph_axi_rid_i),
        .periph_rlast_i(periph_axi_rlast_i)
    );
endmodule
