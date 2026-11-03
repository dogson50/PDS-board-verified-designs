// SPDX-License-Identifier: BSD-3-Clause
// Single-core unified L2 AXI adapter.
//
// The CPU keeps its two AXI master ports at the boundary of cpu_subsystem.
// This block is inserted immediately after that boundary.  A cacheable
// eight-beat line request from either I or D enters one unified line cache;
// one-beat accesses (Boot SRAM, MMIO, shared DMA buffers) bypass transparently.
// The line cache memory side uses the D storage endpoint, because that endpoint
// has both R2 and W1 streams.  I downstream remains available for uncached I
// accesses such as Boot SRAM.  Only one transaction is accepted at a time;
// every VALID channel is held until its corresponding READY handshake.
`timescale 1ns/1ps

`include "soc_cache_regions.vh"
module l2_axi_unified #(
    parameter [31:0] CACHE_MIN = 32'h82000000,
    parameter [31:0] CACHE_MAX = 32'h8fffffff,
    parameter CACHE_DMA_ENABLE = 0,
    parameter CHECK_EXECUTE = 0,
    parameter [3:0]  L2_AXI_ID = 4'h6,
    parameter integer L2_SET_BITS = 10
) (
    input wire clk_i,
    input wire rst_i,

    // CPU I AXI slave-facing side (inputs from cpu_subsystem).
    input wire s_i_awvalid_i, output wire s_i_awready_o,
    input wire [31:0] s_i_awaddr_i, input wire [3:0] s_i_awid_i,
    input wire [7:0] s_i_awlen_i, input wire [2:0] s_i_awsize_i,
    input wire [1:0] s_i_awburst_i, input wire s_i_awlock_i,
    input wire [3:0] s_i_awcache_i, input wire [2:0] s_i_awprot_i,
    input wire [3:0] s_i_awqos_i, input wire [3:0] s_i_awregion_i,
    input wire s_i_wvalid_i, output wire s_i_wready_o,
    input wire [31:0] s_i_wdata_i, input wire [3:0] s_i_wstrb_i,
    input wire s_i_wlast_i,
    output wire s_i_bvalid_o, input wire s_i_bready_i,
    output wire [1:0] s_i_bresp_o, output wire [3:0] s_i_bid_o,
    input wire s_i_arvalid_i, output wire s_i_arready_o,
    input wire [31:0] s_i_araddr_i, input wire [3:0] s_i_arid_i,
    input wire [7:0] s_i_arlen_i, input wire [2:0] s_i_arsize_i,
    input wire [1:0] s_i_arburst_i, input wire s_i_arlock_i,
    input wire [3:0] s_i_arcache_i, input wire [2:0] s_i_arprot_i,
    input wire [3:0] s_i_arqos_i, input wire [3:0] s_i_arregion_i,
    output wire s_i_rvalid_o, input wire s_i_rready_i,
    output wire [31:0] s_i_rdata_o, output wire [1:0] s_i_rresp_o,
    output wire [3:0] s_i_rid_o, output wire s_i_rlast_o,

    // CPU D AXI slave-facing side (inputs from cpu_subsystem).
    input wire s_d_awvalid_i, output wire s_d_awready_o,
    input wire [31:0] s_d_awaddr_i, input wire [3:0] s_d_awid_i,
    input wire [7:0] s_d_awlen_i, input wire [2:0] s_d_awsize_i,
    input wire [1:0] s_d_awburst_i, input wire s_d_awlock_i,
    input wire [3:0] s_d_awcache_i, input wire [2:0] s_d_awprot_i,
    input wire [3:0] s_d_awqos_i, input wire [3:0] s_d_awregion_i,
    input wire s_d_wvalid_i, output wire s_d_wready_o,
    input wire [31:0] s_d_wdata_i, input wire [3:0] s_d_wstrb_i,
    input wire s_d_wlast_i,
    output wire s_d_bvalid_o, input wire s_d_bready_i,
    output wire [1:0] s_d_bresp_o, output wire [3:0] s_d_bid_o,
    input wire s_d_arvalid_i, output wire s_d_arready_o,
    input wire [31:0] s_d_araddr_i, input wire [3:0] s_d_arid_i,
    input wire [7:0] s_d_arlen_i, input wire [2:0] s_d_arsize_i,
    input wire [1:0] s_d_arburst_i, input wire s_d_arlock_i,
    input wire [3:0] s_d_arcache_i, input wire [2:0] s_d_arprot_i,
    input wire [3:0] s_d_arqos_i, input wire [3:0] s_d_arregion_i,
    output wire s_d_rvalid_o, input wire s_d_rready_i,
    output wire [31:0] s_d_rdata_o, output wire [1:0] s_d_rresp_o,
    output wire [3:0] s_d_rid_o, output wire s_d_rlast_o,

    // Existing I storage endpoint (transparent Boot/uncached path).
    output wire m_i_awvalid_o, input wire m_i_awready_i,
    output wire [31:0] m_i_awaddr_o, output wire [3:0] m_i_awid_o,
    output wire [7:0] m_i_awlen_o, output wire [2:0] m_i_awsize_o,
    output wire [1:0] m_i_awburst_o, output wire m_i_awlock_o,
    output wire [3:0] m_i_awcache_o, output wire [2:0] m_i_awprot_o,
    output wire [3:0] m_i_awqos_o, output wire [3:0] m_i_awregion_o,
    output wire m_i_wvalid_o, input wire m_i_wready_i,
    output wire [31:0] m_i_wdata_o, output wire [3:0] m_i_wstrb_o,
    output wire m_i_wlast_o,
    input wire m_i_bvalid_i, output wire m_i_bready_o,
    input wire [1:0] m_i_bresp_i, input wire [3:0] m_i_bid_i,
    output wire m_i_arvalid_o, input wire m_i_arready_i,
    output wire [31:0] m_i_araddr_o, output wire [3:0] m_i_arid_o,
    output wire [7:0] m_i_arlen_o, output wire [2:0] m_i_arsize_o,
    output wire [1:0] m_i_arburst_o, output wire m_i_arlock_o,
    output wire [3:0] m_i_arcache_o, output wire [2:0] m_i_arprot_o,
    output wire [3:0] m_i_arqos_o, output wire [3:0] m_i_arregion_o,
    input wire m_i_rvalid_i, output wire m_i_rready_o,
    input wire [31:0] m_i_rdata_i, input wire [1:0] m_i_rresp_i,
    input wire [3:0] m_i_rid_i, input wire m_i_rlast_i,

    // Existing D storage endpoint.  Unified L2 line traffic uses this port.
    output wire m_d_awvalid_o, input wire m_d_awready_i,
    output wire [31:0] m_d_awaddr_o, output wire [3:0] m_d_awid_o,
    output wire [7:0] m_d_awlen_o, output wire [2:0] m_d_awsize_o,
    output wire [1:0] m_d_awburst_o, output wire m_d_awlock_o,
    output wire [3:0] m_d_awcache_o, output wire [2:0] m_d_awprot_o,
    output wire [3:0] m_d_awqos_o, output wire [3:0] m_d_awregion_o,
    output wire m_d_wvalid_o, input wire m_d_wready_i,
    output wire [31:0] m_d_wdata_o, output wire [3:0] m_d_wstrb_o,
    output wire m_d_wlast_o,
    input wire m_d_bvalid_i, output wire m_d_bready_o,
    input wire [1:0] m_d_bresp_i, input wire [3:0] m_d_bid_i,
    output wire m_d_arvalid_o, input wire m_d_arready_i,
    output wire [31:0] m_d_araddr_o, output wire [3:0] m_d_arid_o,
    output wire [7:0] m_d_arlen_o, output wire [2:0] m_d_arsize_o,
    output wire [1:0] m_d_arburst_o, output wire m_d_arlock_o,
    output wire [3:0] m_d_arcache_o, output wire [2:0] m_d_arprot_o,
    output wire [3:0] m_d_arqos_o, output wire [3:0] m_d_arregion_o,
    input wire m_d_rvalid_i, output wire m_d_rready_o,
    input wire [31:0] m_d_rdata_i, input wire [1:0] m_d_rresp_i,
    input wire [3:0] m_d_rid_i, input wire m_d_rlast_i,

    // Explicit L2 maintenance sideband.  The CPU emits a token only after
    // its private L1 D-cache has completed the corresponding operation.
    input wire maint_valid_i, output wire maint_ready_o,
    input wire [1:0] maint_cmd_i, input wire [31:0] maint_addr_i,
    output wire maint_done_o, output wire maint_error_o
);

    localparam [3:0] ST_IDLE       = 4'd0,
                     ST_L2_REQ     = 4'd1,
                     ST_L2_WAIT    = 4'd2,
                     ST_LINE_R     = 4'd3,
                     ST_LINE_B     = 4'd4,
                     ST_D_COLLECT  = 4'd5,
                     ST_D_BYP_W    = 4'd6,
                     ST_D_BYP_B    = 4'd7,
                     ST_I_BYP_R    = 4'd8,
                     ST_D_BYP_R    = 4'd9;

    reg [3:0] state_q /* synthesis syn_useenables = 0 */;
    reg line_owner_q;       // 0=I read, 1=D read/write
    reg line_write_q;
    reg [31:0] line_addr_q;
    reg [255:0] line_wdata_q;
    reg [31:0] line_wstrb_q;
    reg [3:0] line_id_q;
    reg [3:0] line_beat_q;
    reg line_error_q;

    reg dw_aw_seen_q;
    reg [31:0] dw_awaddr_q;
    reg [3:0] dw_awid_q;
    reg [7:0] dw_awlen_q;
    reg [2:0] dw_awsize_q;
    reg [1:0] dw_awburst_q;
    reg [2:0] dbyp_wbeat_q;
    reg dw_awlock_q;
    reg [3:0] dw_awcache_q;
    reg [2:0] dw_awprot_q;
    reg [3:0] dw_awqos_q, dw_awregion_q;
    reg [3:0] dw_wcount_q;
    reg dw_wlast_q;
    wire [255:0] dw_wdata_q;
    wire [31:0] dw_wstrb_q;
    reg dbyp_aw_sent_q;
    reg dbyp_w_sent_q;
    reg dw_bypass_error_q;
    reg [1:0] byp_rresp_q;
    reg [3:0] byp_rid_q;
    reg [1:0] byp_bresp_q;
    reg [3:0] byp_bid_q;

    // Retain non-cacheable AR payloads after the CPU-side handshake.  A
    // downstream AXI slave may hold ARREADY low, and the CPU is then free to
    // drop its VALID only after the handshake; forwarding the source wires in
    // the response state would lose the request.
    reg        ibyp_ar_seen_q;
    reg [31:0] ibyp_araddr_q;
    reg [3:0]  ibyp_arid_q;
    reg [7:0]  ibyp_arlen_q;
    reg [2:0]  ibyp_arsize_q;
    reg [1:0]  ibyp_arburst_q;
    reg        ibyp_arlock_q;
    reg [3:0]  ibyp_arcache_q;
    reg [2:0]  ibyp_arprot_q;
    reg [3:0]  ibyp_arqos_q, ibyp_arregion_q;
    reg        dbyp_ar_seen_q;
    reg [31:0] dbyp_araddr_q;
    reg [3:0]  dbyp_arid_q;
    reg [7:0]  dbyp_arlen_q;
    reg [2:0]  dbyp_arsize_q;
    reg [1:0]  dbyp_arburst_q;
    reg        dbyp_arlock_q;
    reg [3:0]  dbyp_arcache_q;
    reg [2:0]  dbyp_arprot_q;
    reg [3:0]  dbyp_arqos_q, dbyp_arregion_q;

    wire i_exec_error_w = CHECK_EXECUTE && !`SOC_PMA_EXEC(s_i_araddr_i, CACHE_MIN, CACHE_MAX);
    wire i_line_w = (s_i_arlen_i == 8'd7) && (s_i_arsize_i == 3'd2) &&
                    (s_i_arburst_i == 2'b01) && (s_i_araddr_i[4:0] == 0) &&
                    `SOC_PMA_L2(s_i_araddr_i, CACHE_MIN, CACHE_MAX, CACHE_DMA_ENABLE);
    wire d_line_r_w = (s_d_arlen_i == 8'd7) && (s_d_arsize_i == 3'd2) &&
                      (s_d_arburst_i == 2'b01) && (s_d_araddr_i[4:0] == 0) &&
                      `SOC_PMA_L2(s_d_araddr_i, CACHE_MIN, CACHE_MAX, CACHE_DMA_ENABLE);
    wire d_write_start_w = (state_q == ST_IDLE) && (s_d_awvalid_i || s_d_wvalid_i);
    wire d_write_line_w = dw_aw_seen_q && (dw_awlen_q == 8'd7) &&
                             (dw_awsize_q == 3'd2) && (dw_awburst_q == 2'b01) &&
                             (dw_awaddr_q[4:0] == 0) &&
                             `SOC_PMA_L2(dw_awaddr_q, CACHE_MIN, CACHE_MAX, CACHE_DMA_ENABLE);
    wire d_write_complete_w = dw_aw_seen_q && dw_wlast_q;
    wire d_write_line_complete_w = d_write_complete_w && d_write_line_w &&
                                   (dw_wcount_q == 4'd8);

    // A line request is held until l2_cache_core accepts it.  Full-line D
    // writebacks carry byte strobes for each of the eight beats.
    wire l2_req_valid_w = (state_q == ST_L2_REQ);
    wire l2_req_ready_w;
    wire l2_req_write_w = line_write_q;
    wire [31:0] l2_req_addr_w = line_addr_q;
    wire [255:0] l2_req_wdata_w = line_wdata_q;
    wire [31:0] l2_req_wstrb_w = line_wstrb_q;
    wire l2_rsp_valid_w;
    wire l2_rsp_ready_w = (state_q == ST_L2_WAIT);
    wire [255:0] l2_rsp_data_w;
    wire l2_rsp_error_w;
    wire l2_mem_req_valid_w;
    wire l2_mem_req_ready_w;
    wire l2_mem_req_write_w;
    wire [31:0] l2_mem_req_addr_w;
    wire [255:0] l2_mem_req_wdata_w;
    wire l2_mem_rsp_valid_w;
    wire l2_mem_rsp_ready_w;
    wire [255:0] l2_mem_rsp_data_w;
    wire l2_mem_rsp_error_w;
    wire l2_busy_w;

    l2_cache_core #(.SET_BITS(L2_SET_BITS)) u_l2_core (
        .clk_i(clk_i), .rst_i(rst_i),
        .req_valid_i(l2_req_valid_w), .req_ready_o(l2_req_ready_w),
        .req_write_i(l2_req_write_w), .req_addr_i(l2_req_addr_w),
        .req_wdata_i(l2_req_wdata_w), .req_wstrb_i(l2_req_wstrb_w),
        .rsp_valid_o(l2_rsp_valid_w), .rsp_ready_i(l2_rsp_ready_w),
        .rsp_rdata_o(l2_rsp_data_w), .rsp_error_o(l2_rsp_error_w),
        .mem_req_valid_o(l2_mem_req_valid_w), .mem_req_ready_i(l2_mem_req_ready_w),
        .mem_req_write_o(l2_mem_req_write_w), .mem_req_addr_o(l2_mem_req_addr_w),
        .mem_req_wdata_o(l2_mem_req_wdata_w), .mem_rsp_valid_i(l2_mem_rsp_valid_w),
        .mem_rsp_ready_o(l2_mem_rsp_ready_w), .mem_rsp_rdata_i(l2_mem_rsp_data_w),
        .mem_rsp_error_i(l2_mem_rsp_error_w),
        .maint_valid_i(maint_valid_i), .maint_ready_o(maint_ready_o),
        .maint_cmd_i(maint_cmd_i), .maint_addr_i(maint_addr_i),
        .maint_done_o(maint_done_o), .maint_done_ready_i(1'b1),
        .maint_error_o(maint_error_o), .busy_o(l2_busy_w), .hit_event_o(), .miss_event_o(),
        .writeback_event_o()
    );

    // The bridge emits one AXI burst for each complete L2 line.  Its memory
    // side is selected onto m_d; bypass states below never overlap it.
    wire br_awvalid_w, br_awready_w, br_wvalid_w, br_wready_w;
    wire [31:0] br_awaddr_w, br_wdata_w; wire [3:0] br_awid_w;
    wire [7:0] br_awlen_w; wire [1:0] br_awburst_w; wire [2:0] br_awsize_w;
    wire [3:0] br_wstrb_w; wire br_wlast_w, br_bvalid_w, br_bready_w;
    wire [1:0] br_bresp_w; wire [3:0] br_bid_w;
    wire br_arvalid_w, br_arready_w; wire [31:0] br_araddr_w; wire [3:0] br_arid_w;
    wire [7:0] br_arlen_w; wire [1:0] br_arburst_w; wire [2:0] br_arsize_w;
    wire br_rvalid_w, br_rready_w; wire [31:0] br_rdata_w; wire [1:0] br_rresp_w;
    wire [3:0] br_rid_w; wire br_rlast_w;

    // Maintenance can start while an instruction bypass transaction owns
    // the wrapper. Do not let the line bridge consume its request until the
    // wrapper can observe every AW/W/B or AR/R handshake for that owner.
    wire l2_bridge_admit_w = (state_q == ST_IDLE) || (state_q == ST_L2_WAIT);
    wire l2_bridge_ready_w;
    assign l2_mem_req_ready_w = l2_bridge_admit_w && l2_bridge_ready_w;

    l2_line_axi_bridge #(.AXI_ID(L2_AXI_ID)) u_l2_bridge (
        .clk_i(clk_i), .rst_i(rst_i),
        .line_req_valid_i(l2_mem_req_valid_w && l2_bridge_admit_w), .line_req_ready_o(l2_bridge_ready_w),
        .line_req_write_i(l2_mem_req_write_w), .line_req_addr_i(l2_mem_req_addr_w),
        .line_req_wdata_i(l2_mem_req_wdata_w), .line_rsp_valid_o(l2_mem_rsp_valid_w),
        .line_rsp_ready_i(l2_mem_rsp_ready_w), .line_rsp_rdata_o(l2_mem_rsp_data_w),
        .line_rsp_error_o(l2_mem_rsp_error_w),
        .axi_awvalid_o(br_awvalid_w), .axi_awready_i(br_awready_w),
        .axi_awaddr_o(br_awaddr_w), .axi_awid_o(br_awid_w), .axi_awlen_o(br_awlen_w),
        .axi_awburst_o(br_awburst_w), .axi_awsize_o(br_awsize_w),
        .axi_wvalid_o(br_wvalid_w), .axi_wready_i(br_wready_w),
        .axi_wdata_o(br_wdata_w), .axi_wstrb_o(br_wstrb_w), .axi_wlast_o(br_wlast_w),
        .axi_bvalid_i(br_bvalid_w), .axi_bready_o(br_bready_w),
        .axi_bresp_i(br_bresp_w), .axi_bid_i(br_bid_w),
        .axi_arvalid_o(br_arvalid_w), .axi_arready_i(br_arready_w),
        .axi_araddr_o(br_araddr_w), .axi_arid_o(br_arid_w), .axi_arlen_o(br_arlen_w),
        .axi_arburst_o(br_arburst_w), .axi_arsize_o(br_arsize_w),
        .axi_rvalid_i(br_rvalid_w), .axi_rready_o(br_rready_w),
        .axi_rdata_i(br_rdata_w), .axi_rresp_i(br_rresp_w),
        .axi_rid_i(br_rid_w), .axi_rlast_i(br_rlast_w)
    );

    // Defaults for all pass-through responses and sidebands.
    assign s_i_awready_o = 1'b0; assign s_i_wready_o = 1'b0;
    assign s_i_bvalid_o = 1'b0; assign s_i_bresp_o = 2'b00; assign s_i_bid_o = 4'b0;
    assign s_i_rvalid_o = (state_q == ST_I_BYP_R) ? m_i_rvalid_i :
                          ((state_q == ST_LINE_R) && (line_owner_q == 1'b0));
    assign s_i_rdata_o = (state_q == ST_I_BYP_R) ? m_i_rdata_i : line_wdata_q[line_beat_q*32 +: 32];
    assign s_i_rresp_o = (state_q == ST_I_BYP_R) ? m_i_rresp_i : (line_error_q ? 2'b10 : 2'b00);
    assign s_i_rid_o = (state_q == ST_I_BYP_R) ? m_i_rid_i : line_id_q;
    assign s_i_rlast_o = (state_q == ST_I_BYP_R) ? m_i_rlast_i : (line_beat_q == 4'd7);

    assign s_d_bvalid_o = (state_q == ST_D_BYP_B) ? m_d_bvalid_i :
                          ((state_q == ST_LINE_B) && line_write_q);
    assign s_d_bresp_o = (state_q == ST_D_BYP_B) ? m_d_bresp_i : (line_error_q ? 2'b10 : 2'b00);
    assign s_d_bid_o = (state_q == ST_D_BYP_B) ? m_d_bid_i : line_id_q;
    assign s_d_rvalid_o = (state_q == ST_D_BYP_R) ? m_d_rvalid_i :
                          ((state_q == ST_LINE_R) && (line_owner_q == 1'b1));
    assign s_d_rdata_o = (state_q == ST_D_BYP_R) ? m_d_rdata_i : line_wdata_q[line_beat_q*32 +: 32];
    assign s_d_rresp_o = (state_q == ST_D_BYP_R) ? m_d_rresp_i : (line_error_q ? 2'b10 : 2'b00);
    assign s_d_rid_o = (state_q == ST_D_BYP_R) ? m_d_rid_i : line_id_q;
    assign s_d_rlast_o = (state_q == ST_D_BYP_R) ? m_d_rlast_i : (line_beat_q == 4'd7);

    // CPU-to-storage I path: only noncacheable requests reach m_i.
    assign m_i_awvalid_o = 1'b0; assign m_i_awaddr_o = 32'b0; assign m_i_awid_o = 4'b0;
    assign m_i_awlen_o = 8'b0; assign m_i_awsize_o = 3'b010; assign m_i_awburst_o = 2'b01;
    assign m_i_awlock_o = 1'b0; assign m_i_awcache_o = 4'b0; assign m_i_awprot_o = 3'b0;
    assign m_i_awqos_o = 4'b0; assign m_i_awregion_o = 4'b0;
    assign m_i_wvalid_o = 1'b0; assign m_i_wdata_o = 32'b0; assign m_i_wstrb_o = 4'b0; assign m_i_wlast_o = 1'b0;
    assign m_i_bready_o = 1'b0;
    wire i_byp_start_w = (state_q == ST_IDLE) && s_i_arvalid_i &&
                          !i_line_w && !d_write_start_w &&
                          1'b1;
    // Uncached reads use a registered one-entry request boundary.  This
    // removes the CPU VALID/address to the downstream decoder path while
    // retaining AXI's stable VALID/payload behavior under backpressure.
    assign m_i_arvalid_o = (state_q == ST_I_BYP_R) && ibyp_ar_seen_q;
    assign m_i_araddr_o = ibyp_araddr_q;
    assign m_i_arid_o = ibyp_arid_q;
    assign m_i_arlen_o = ibyp_arlen_q;
    assign m_i_arsize_o = ibyp_arsize_q;
    assign m_i_arburst_o = ibyp_arburst_q;
    assign m_i_arlock_o = ibyp_arlock_q;
    assign m_i_arcache_o = ibyp_arcache_q;
    assign m_i_arprot_o = ibyp_arprot_q;
    assign m_i_arqos_o = ibyp_arqos_q;
    assign m_i_arregion_o = ibyp_arregion_q;
    assign m_i_rready_o = (state_q == ST_I_BYP_R) ? s_i_rready_i : 1'b0;

    // D path carries unified-L2 bursts and D uncached bypass transactions.
    assign m_d_awvalid_o = (state_q == ST_D_BYP_W) ? (dw_aw_seen_q && !dbyp_aw_sent_q) : br_awvalid_w;
    assign m_d_awaddr_o = (state_q == ST_D_BYP_W) ? dw_awaddr_q : br_awaddr_w;
    assign m_d_awid_o = (state_q == ST_D_BYP_W) ? dw_awid_q : br_awid_w;
    assign m_d_awlen_o = (state_q == ST_D_BYP_W) ? dw_awlen_q : br_awlen_w;
    assign m_d_awsize_o = (state_q == ST_D_BYP_W) ? dw_awsize_q : br_awsize_w;
    assign m_d_awburst_o = (state_q == ST_D_BYP_W) ? dw_awburst_q : br_awburst_w;
    assign m_d_awlock_o = (state_q == ST_D_BYP_W) ? dw_awlock_q : 1'b0;
    assign m_d_awcache_o = (state_q == ST_D_BYP_W) ? dw_awcache_q : 4'b0;
    assign m_d_awprot_o = (state_q == ST_D_BYP_W) ? dw_awprot_q : 3'b001;
    assign m_d_awqos_o = (state_q == ST_D_BYP_W) ? dw_awqos_q : 4'b0;
    assign m_d_awregion_o = (state_q == ST_D_BYP_W) ? dw_awregion_q : 4'b0;
    assign m_d_wvalid_o = (state_q == ST_D_BYP_W) ? (dw_aw_seen_q && !dbyp_w_sent_q) : br_wvalid_w;
    assign m_d_wdata_o = (state_q == ST_D_BYP_W) ? dw_wdata_q[0 +: 32] : br_wdata_w;
    assign m_d_wstrb_o = (state_q == ST_D_BYP_W) ? dw_wstrb_q[0 +: 4] : br_wstrb_w;
    // Bypass supports one through eight beats. L2 writes use bridge WLAST;
    // Boot dirty evictions use the collected count and independent W progress.
    assign m_d_wlast_o = (state_q == ST_D_BYP_W) ?
        ({1'b0, dbyp_wbeat_q} + 4'd1 == dw_wcount_q) : br_wlast_w;
    assign m_d_bready_o = (state_q == ST_D_BYP_B) ? s_d_bready_i : br_bready_w;
    wire d_byp_start_w = (state_q == ST_IDLE) && s_d_arvalid_i &&
                          !d_line_r_w && !d_write_start_w &&
                          !s_i_arvalid_i;
    assign m_d_arvalid_o = ((state_q == ST_D_BYP_R) && dbyp_ar_seen_q) ? 1'b1 : br_arvalid_w;
    assign m_d_araddr_o = (state_q == ST_D_BYP_R) ? dbyp_araddr_q : br_araddr_w;
    assign m_d_arid_o = (state_q == ST_D_BYP_R) ? dbyp_arid_q : br_arid_w;
    assign m_d_arlen_o = (state_q == ST_D_BYP_R) ? dbyp_arlen_q : br_arlen_w;
    assign m_d_arsize_o = (state_q == ST_D_BYP_R) ? dbyp_arsize_q : br_arsize_w;
    assign m_d_arburst_o = (state_q == ST_D_BYP_R) ? dbyp_arburst_q : br_arburst_w;
    assign m_d_arlock_o = (state_q == ST_D_BYP_R) ? dbyp_arlock_q : 1'b0;
    assign m_d_arcache_o = (state_q == ST_D_BYP_R) ? dbyp_arcache_q : 4'b0;
    assign m_d_arprot_o = (state_q == ST_D_BYP_R) ? dbyp_arprot_q : 3'b001;
    assign m_d_arqos_o = (state_q == ST_D_BYP_R) ? dbyp_arqos_q : 4'b0;
    assign m_d_arregion_o = (state_q == ST_D_BYP_R) ? dbyp_arregion_q : 4'b0;
    assign m_d_rready_o = (state_q == ST_D_BYP_R) ? s_d_rready_i : br_rready_w;

    // The L2 core also emits memory requests while the wrapper is IDLE during
    // a maintenance sweep.  Keep the external AXI bridge active for the
    // request cycle and then retain ST_L2_WAIT until the core is idle again.
    wire l2_bus_active_w = (state_q == ST_L2_WAIT) ||
                           ((state_q == ST_IDLE) && l2_mem_req_valid_w);
    assign br_awready_w = l2_bus_active_w ? m_d_awready_i : 1'b0;
    assign br_wready_w = l2_bus_active_w ? m_d_wready_i : 1'b0;
    assign br_bvalid_w = l2_bus_active_w ? m_d_bvalid_i : 1'b0;
    assign br_bresp_w = m_d_bresp_i; assign br_bid_w = m_d_bid_i;
    assign br_arready_w = l2_bus_active_w ? m_d_arready_i : 1'b0;
    assign br_rvalid_w = l2_bus_active_w ? m_d_rvalid_i : 1'b0;
    assign br_rdata_w = m_d_rdata_i; assign br_rresp_w = m_d_rresp_i;
    assign br_rid_w = m_d_rid_i; assign br_rlast_w = m_d_rlast_i;

    // S231 L2 payload alternatives: late handshake drives eight selectors,
    // not 288 payload enables. Logical data is visible on the SAME edge.
    reg [255:0] dw_held_data_q;
    reg [31:0] dw_held_strb_q;
    reg [31:0] dw_incoming_data_q;
    reg [3:0] dw_incoming_strb_q;
    reg [7:0] dw_select_q /* synthesis syn_maxfan=40 */;
    wire dw_clear_w=((state_q==ST_IDLE) && !(s_d_awvalid_i||s_d_wvalid_i)) ||
       ((state_q==ST_D_BYP_B) && m_d_bvalid_i && s_d_bready_i);
    wire dw_shift_w=(state_q==ST_D_BYP_W) && m_d_wvalid_o && m_d_wready_i && !m_d_wlast_o;
    wire dw_capture_w=s_d_wvalid_i && s_d_wready_o;
    genvar dw_lane;
    generate for(dw_lane=0;dw_lane<8;dw_lane=dw_lane+1)begin:g_dw_alternatives
      assign dw_wdata_q[dw_lane*32+:32]=dw_select_q[dw_lane] ? dw_incoming_data_q : dw_held_data_q[dw_lane*32+:32];
      assign dw_wstrb_q[dw_lane*4+:4]=dw_select_q[dw_lane] ? dw_incoming_strb_q : dw_held_strb_q[dw_lane*4+:4];
      always @(posedge clk_i or posedge rst_i)
      if(rst_i)dw_select_q[dw_lane]<=0;
      else dw_select_q[dw_lane]<=!dw_clear_w && dw_capture_w &&
          (((state_q==ST_IDLE) && !l2_mem_req_valid_w && dw_lane==0) ||
           ((state_q==ST_D_COLLECT) && dw_wcount_q==dw_lane));
    end endgenerate
    always @(posedge clk_i or posedge rst_i)
    if(rst_i)begin
      dw_held_data_q<=0;dw_held_strb_q<=0;dw_incoming_data_q<=0;dw_incoming_strb_q<=0;
    end else begin
      dw_incoming_data_q<=s_d_wdata_i;dw_incoming_strb_q<=s_d_wstrb_i;
      if(dw_clear_w)begin dw_held_data_q<=0;dw_held_strb_q<=0;end
      else if(dw_shift_w)begin
        dw_held_data_q<={32'b0,dw_wdata_q[255:32]};
        dw_held_strb_q<={4'b0,dw_wstrb_q[31:4]};
      end else begin dw_held_data_q<=dw_wdata_q;dw_held_strb_q<=dw_wstrb_q;end
    end

    // Upstream READY.  Writes have priority so AW/W cannot interleave with a
    // line read accepted on either I or D.
    wire cpu_accept_idle_w = (state_q == ST_IDLE) && !l2_busy_w &&
                              !l2_mem_req_valid_w;
    assign s_d_awready_o = (cpu_accept_idle_w || (state_q == ST_D_COLLECT)) && !dw_aw_seen_q;
    // Apply back-pressure until AW is present.  This is legal AXI behavior and
    // keeps the small write collector deterministic when W arrives first.
    assign s_d_wready_o = (cpu_accept_idle_w || (state_q == ST_D_COLLECT)) &&
                          (dw_aw_seen_q || s_d_awvalid_i) && !dw_wlast_q &&
                          (dw_wcount_q < 4'd8);
    // I has priority over D when both masters present an AR in the same
    // cycle; without this gate both READY signals could be high while the
    // sequential block accepted only the I request, losing the D request.
    assign s_d_arready_o = cpu_accept_idle_w && !d_write_start_w &&
                           !s_i_arvalid_i;
    assign s_i_arready_o = cpu_accept_idle_w && !d_write_start_w;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            line_owner_q <= 1'b0; line_write_q <= 1'b0; line_addr_q <= 32'b0;
            line_wdata_q <= 256'b0; line_wstrb_q <= 32'b0; line_id_q <= 4'b0;
            line_beat_q <= 4'b0; line_error_q <= 1'b0;
            dw_aw_seen_q <= 1'b0; dw_awaddr_q <= 32'b0; dw_awid_q <= 4'b0; dw_awlen_q <= 8'b0;
            dw_awsize_q <= 3'b010; dw_awburst_q <= 2'b01; dw_awlock_q <= 1'b0;
            dbyp_wbeat_q <= 0;
            dw_awcache_q <= 4'b0; dw_awprot_q <= 3'b001; dw_awqos_q <= 4'b0; dw_awregion_q <= 4'b0;
            dw_wcount_q <= 4'b0; dw_wlast_q <= 1'b0;  
            dbyp_aw_sent_q <= 1'b0; dbyp_w_sent_q <= 1'b0;
            dw_bypass_error_q <= 1'b0; byp_rresp_q <= 2'b0; byp_rid_q <= 4'b0;
            byp_bresp_q <= 2'b0; byp_bid_q <= 4'b0;
            ibyp_ar_seen_q <= 1'b0; ibyp_araddr_q <= 32'b0; ibyp_arid_q <= 4'b0;
            ibyp_arlen_q <= 8'b0; ibyp_arsize_q <= 3'b010; ibyp_arburst_q <= 2'b01;
            ibyp_arlock_q <= 1'b0; ibyp_arcache_q <= 4'b0; ibyp_arprot_q <= 3'b0;
            ibyp_arqos_q <= 4'b0; ibyp_arregion_q <= 4'b0;
            dbyp_ar_seen_q <= 1'b0; dbyp_araddr_q <= 32'b0; dbyp_arid_q <= 4'b0;
            dbyp_arlen_q <= 8'b0; dbyp_arsize_q <= 3'b010; dbyp_arburst_q <= 2'b01;
            dbyp_arlock_q <= 1'b0; dbyp_arcache_q <= 4'b0; dbyp_arprot_q <= 3'b001;
            dbyp_arqos_q <= 4'b0; dbyp_arregion_q <= 4'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    line_error_q <= 1'b0;
                    if (l2_mem_req_valid_w) begin
                        // Maintenance writeback/refill traffic uses the same
                        // AXI bridge as a normal line request.  Without this
                        // handoff the core can wait forever in ST_M_WB_WAIT
                        // while the bridge is held in its IDLE ownership.
                        state_q <= ST_L2_WAIT;
                    end else if (s_d_awvalid_i || s_d_wvalid_i) begin
                        state_q <= ST_D_COLLECT;
                        if (s_d_awvalid_i && s_d_awready_o) begin
                            dw_aw_seen_q <= 1'b1; dw_awaddr_q <= s_d_awaddr_i; dw_awid_q <= s_d_awid_i;
                            dw_awlen_q <= s_d_awlen_i; dw_awsize_q <= s_d_awsize_i; dw_awburst_q <= s_d_awburst_i;
                            dw_awlock_q <= s_d_awlock_i; dw_awcache_q <= s_d_awcache_i; dw_awprot_q <= s_d_awprot_i;
                            dw_awqos_q <= s_d_awqos_i; dw_awregion_q <= s_d_awregion_i;
                        end
                        if (s_d_wvalid_i && s_d_wready_o) begin
                             
                            dw_wcount_q <= 4'd1; dw_wlast_q <= s_d_wlast_i;
                        end
                    end else if (s_i_arvalid_i && s_i_arready_o) begin
                        if (i_exec_error_w) begin
                            // Upstream I-cache always requests a complete eight-beat line.
                            // Fault without issuing any read to a side-effecting MMIO target.
                            line_owner_q <= 1'b0; line_write_q <= 1'b0;
                            line_wdata_q <= 0; line_error_q <= 1'b1;
                            line_beat_q <= 0; line_id_q <= s_i_arid_i;
                            state_q <= ST_LINE_R;
                        end else if (i_line_w) begin
                            line_owner_q <= 1'b0; line_write_q <= 1'b0; line_addr_q <= s_i_araddr_i;
                            line_wstrb_q <= 32'b0; line_id_q <= s_i_arid_i;
                            state_q <= ST_L2_REQ;
                        end else begin
                            // The non-cacheable AR is forwarded in this same
                            // cycle.  Since s_i_arready_o is tied to the
                            // downstream ARREADY, no second AR is needed in
                            // ST_I_BYP_R; retain the payload only for debug
                            // visibility and response bookkeeping.
                            ibyp_ar_seen_q <= 1'b1;
                            ibyp_araddr_q <= s_i_araddr_i; ibyp_arid_q <= s_i_arid_i;
                            ibyp_arlen_q <= s_i_arlen_i; ibyp_arsize_q <= s_i_arsize_i;
                            ibyp_arburst_q <= s_i_arburst_i; ibyp_arlock_q <= s_i_arlock_i;
                            ibyp_arcache_q <= s_i_arcache_i; ibyp_arprot_q <= s_i_arprot_i;
                            ibyp_arqos_q <= s_i_arqos_i; ibyp_arregion_q <= s_i_arregion_i;
                            state_q <= ST_I_BYP_R;
                        end
                    end else if (s_d_arvalid_i && s_d_arready_o) begin
                        if (d_line_r_w) begin
                            line_owner_q <= 1'b1; line_write_q <= 1'b0; line_addr_q <= s_d_araddr_i;
                            line_wstrb_q <= 32'b0; line_id_q <= s_d_arid_i;
                            state_q <= ST_L2_REQ;
                        end else begin
                            // As above, the downstream D AR handshake occurs
                            // in the acceptance cycle, so do not replay it.
                            dbyp_ar_seen_q <= 1'b1;
                            dbyp_araddr_q <= s_d_araddr_i; dbyp_arid_q <= s_d_arid_i;
                            dbyp_arlen_q <= s_d_arlen_i; dbyp_arsize_q <= s_d_arsize_i;
                            dbyp_arburst_q <= s_d_arburst_i; dbyp_arlock_q <= s_d_arlock_i;
                            dbyp_arcache_q <= s_d_arcache_i; dbyp_arprot_q <= s_d_arprot_i;
                            dbyp_arqos_q <= s_d_arqos_i; dbyp_arregion_q <= s_d_arregion_i;
                            state_q <= ST_D_BYP_R;
                        end
                    end
                end
                ST_D_COLLECT: begin
                    if (s_d_awvalid_i && s_d_awready_o) begin
                        dw_aw_seen_q <= 1'b1; dw_awaddr_q <= s_d_awaddr_i; dw_awid_q <= s_d_awid_i;
                        dw_awlen_q <= s_d_awlen_i; dw_awsize_q <= s_d_awsize_i; dw_awburst_q <= s_d_awburst_i;
                        dw_awlock_q <= s_d_awlock_i; dw_awcache_q <= s_d_awcache_i; dw_awprot_q <= s_d_awprot_i;
                        dw_awqos_q <= s_d_awqos_i; dw_awregion_q <= s_d_awregion_i;
                    end
                    if (s_d_wvalid_i && s_d_wready_o) begin
                        
                        
                        dw_wcount_q <= dw_wcount_q + 1'b1; dw_wlast_q <= s_d_wlast_i;
                    end
                    if (d_write_complete_w) begin
                        if (d_write_line_w && (dw_wcount_q == 4'd8)) begin
                            line_owner_q <= 1'b1; line_write_q <= 1'b1; line_addr_q <= dw_awaddr_q;
                            line_wdata_q <= dw_wdata_q; line_wstrb_q <= dw_wstrb_q; line_id_q <= dw_awid_q;
                            state_q <= ST_L2_REQ;
                        end else begin
                            state_q <= ST_D_BYP_W;
                        end
                    end
                end
                ST_L2_REQ: if (l2_req_ready_w) state_q <= ST_L2_WAIT;
                ST_L2_WAIT: begin
                    if (l2_rsp_valid_w && l2_rsp_ready_w) begin
                        line_wdata_q <= l2_rsp_data_w; line_error_q <= l2_rsp_error_w; line_beat_q <= 0;
                        state_q <= line_write_q ? ST_LINE_B : ST_LINE_R;
                    end else if (!l2_busy_w && !l2_mem_req_valid_w) begin
                        // A maintenance command has no CPU-side line
                        // response.  Release bridge ownership once its FSM
                        // reaches ST_IDLE so the next CPU request can pass.
                        state_q <= ST_IDLE;
                    end
                end
                ST_LINE_R: begin
                    if ((line_owner_q == 1'b0 && s_i_rvalid_o && s_i_rready_i) ||
                        (line_owner_q == 1'b1 && s_d_rvalid_o && s_d_rready_i)) begin
                        if (line_beat_q == 4'd7) state_q <= ST_IDLE;
                        else line_beat_q <= line_beat_q + 1'b1;
                    end
                end
                ST_LINE_B: if (s_d_bvalid_o && s_d_bready_i) begin
                    // Retire the cached-write collector at B handshake, before
                    // a back-to-back AW can arrive in the next IDLE cycle.
                    state_q <= ST_IDLE;
                    dw_aw_seen_q <= 1'b0;
                    dw_wcount_q <= 4'd0;
                    dw_wlast_q <= 1'b0;
                end
                ST_I_BYP_R: begin
                    if (ibyp_ar_seen_q && m_i_arready_i) ibyp_ar_seen_q <= 1'b0;
                    if (m_i_rvalid_i && s_i_rready_i && m_i_rlast_i) begin
                        ibyp_ar_seen_q <= 1'b0;
                        state_q <= ST_IDLE;
                    end
                end
                ST_D_BYP_R: begin
                    if (dbyp_ar_seen_q && m_d_arready_i) dbyp_ar_seen_q <= 1'b0;
                    if (m_d_rvalid_i && s_d_rready_i && m_d_rlast_i) begin
                        dbyp_ar_seen_q <= 1'b0;
                        state_q <= ST_IDLE;
                    end
                end
                ST_D_BYP_W: begin
                    // Replay every collected beat, including Boot L1D writebacks.
                    // AW and W advance independently; hold the low word on stalls.
                    if (m_d_awvalid_o && m_d_awready_i) dbyp_aw_sent_q <= 1'b1;
                    if (m_d_wvalid_o && m_d_wready_i) begin
                        if (m_d_wlast_o) dbyp_w_sent_q <= 1'b1;
                        else begin
                            dbyp_wbeat_q <= dbyp_wbeat_q + 1'b1;
                            
                            
                        end
                    end
                    // Inside this state, AW/W select the collected bypass.
                    // a || (!a && b) = a || b; use the local LAST predicate.
                    if ((dbyp_aw_sent_q || (dw_aw_seen_q && m_d_awready_i)) &&
                        (dbyp_w_sent_q || (dw_aw_seen_q && m_d_wready_i &&
                         ({1'b0, dbyp_wbeat_q} + 4'd1 == dw_wcount_q))))
                        state_q <= ST_D_BYP_B;
                end
                ST_D_BYP_B: if (m_d_bvalid_i && s_d_bready_i) begin
                    state_q <= ST_IDLE;
                    // The next write may arrive in the very next cycle.  Do
                    // not leave the completed bypass transaction's AW/W
                    // collector state blocking that request.
                    dw_aw_seen_q <= 1'b0;
                    dw_wcount_q <= 4'd0;
                    dw_wlast_q <= 1'b0;
                    
                    
                    dbyp_aw_sent_q <= 1'b0;
                    dbyp_w_sent_q <= 1'b0;
                    dbyp_wbeat_q <= 0;
                end
                default: state_q <= ST_IDLE;
            endcase
            if (state_q == ST_IDLE && !(s_d_awvalid_i || s_d_wvalid_i)) begin
                dw_aw_seen_q <= 1'b0; dw_wcount_q <= 0; dw_wlast_q <= 1'b0;
                 
                dbyp_aw_sent_q <= 1'b0; dbyp_w_sent_q <= 1'b0;
            end
        end
    end
endmodule
