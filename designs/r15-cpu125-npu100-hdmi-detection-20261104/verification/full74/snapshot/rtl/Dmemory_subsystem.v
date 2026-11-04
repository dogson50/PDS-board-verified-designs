// SPDX-License-Identifier: BSD-3-Clause
// CPU data-storage endpoint.
//
// Boot accesses use the shared dual-port Boot SRAM.  CPU DDR reads and writes
// use DMA4DDR_ctrl_v1 R2 and W1 respectively.  There is deliberately no
// 256-bit DDR AXI port here: the board DMA controller is the sole owner of the
// physical DDR AXI interface.  DMA command fields use a local DDR byte address
// (CPU address minus CPU_DDR_BASE_ADDR) and an AXIS word count.
`include "soc_address_map.vh"

module Dmemory_subsystem #(
    parameter [31:0] CPU_DDR_BASE_ADDR  = `SOC_CPU_DDR_BASE_ADDR,
    parameter [31:0] CPU_DDR_LIMIT_ADDR = `SOC_CPU_DDR_LIMIT_ADDR
) (
    input wire clk_i, input wire rst_i,
    // DDR requests are held off until the board DDR controller reports that
    // training is complete.  Boot SRAM accesses remain available meanwhile.
    input wire ddr_init_done_i,

    // CPU/matrix AXI slave port.
    input wire s_awvalid_i, output wire s_awready_o,
    input wire [31:0] s_awaddr_i, input wire [3:0] s_awid_i,
    input wire [7:0] s_awlen_i, input wire [2:0] s_awsize_i,
    input wire [1:0] s_awburst_i, input wire s_awlock_i,
    input wire [3:0] s_awcache_i, input wire [2:0] s_awprot_i,
    input wire [3:0] s_awqos_i, input wire [3:0] s_awregion_i,
    input wire s_wvalid_i, output wire s_wready_o,
    input wire [31:0] s_wdata_i, input wire [3:0] s_wstrb_i,
    input wire s_wlast_i, output wire s_bvalid_o,
    input wire s_bready_i, output wire [1:0] s_bresp_o,
    output wire [3:0] s_bid_o,
    input wire s_arvalid_i, output wire s_arready_o,
    input wire [31:0] s_araddr_i, input wire [3:0] s_arid_i,
    input wire [7:0] s_arlen_i, input wire [2:0] s_arsize_i,
    input wire [1:0] s_arburst_i, input wire s_arlock_i,
    input wire [3:0] s_arcache_i, input wire [2:0] s_arprot_i,
    input wire [3:0] s_arqos_i, input wire [3:0] s_arregion_i,
    output wire s_rvalid_o, input wire s_rready_i,
    output wire [31:0] s_rdata_o, output wire [1:0] s_rresp_o,
    output wire [3:0] s_rid_o, output wire s_rlast_o,

    // Shared Boot SRAM D port.
    output wire boot_awvalid_o, input wire boot_awready_i,
    output wire [31:0] boot_awaddr_o, output wire [3:0] boot_awid_o,
    output wire [7:0] boot_awlen_o, output wire [2:0] boot_awsize_o,
    output wire [1:0] boot_awburst_o,
    output wire boot_wvalid_o, input wire boot_wready_i,
    output wire [31:0] boot_wdata_o, output wire [3:0] boot_wstrb_o,
    output wire boot_wlast_o, input wire boot_bvalid_i,
    output wire boot_bready_o, input wire [1:0] boot_bresp_i,
    input wire [3:0] boot_bid_i,
    output wire boot_arvalid_o, input wire boot_arready_i,
    output wire [31:0] boot_araddr_o, output wire [3:0] boot_arid_o,
    output wire [7:0] boot_arlen_o, output wire [2:0] boot_arsize_o,
    output wire [1:0] boot_arburst_o, input wire boot_rvalid_i,
    output wire boot_rready_o, input wire [31:0] boot_rdata_i,
    input wire [1:0] boot_rresp_i, input wire [3:0] boot_rid_i,
    input wire boot_rlast_i,

    // DMA4DDR_ctrl_v1 W1 command and 32-bit AXIS write stream.
    output wire [31:0] dma_w1_addr_base_o,
    output wire [31:0] dma_w1_filesize_o,
    output wire dma_w1_write_start_o,
    output wire dma_w1_tvalid_o,
    input wire dma_w1_tready_i,
    output wire [31:0] dma_w1_tdata_o,
    output wire [3:0] dma_w1_tstrb_o,
    input wire dma_w1_done_i,
    input wire dma_w1_error_i,

    // DMA4DDR_ctrl_v1 R2 command and 32-bit AXIS read stream.
    output wire [31:0] dma_r2_addr_base_o,
    output wire [31:0] dma_r2_filesize_o,
    output wire dma_r2_read_start_o,
    input wire dma_r2_tvalid_i,
    output wire dma_r2_tready_o,
    input wire [31:0] dma_r2_tdata_i,
    input wire dma_r2_tlast_i
);
    localparam [3:0] ST_IDLE   = 4'd0;
    localparam [3:0] ST_BOOT_W = 4'd1;
    localparam [3:0] ST_DMA_W  = 4'd2;
    localparam [3:0] ST_ERR_W  = 4'd3;
    localparam [3:0] ST_BOOT_R = 4'd4;
    localparam [3:0] ST_DMA_R  = 4'd5;
    localparam [3:0] ST_ERR_R  = 4'd6;
    localparam [1:0] T_BOOT = 2'd0, T_DMA = 2'd1, T_ERR = 2'd2;

    reg [3:0] state_q;
    reg [7:0] err_len_q, err_beat_q;
    reg err_last_q;
    reg [3:0] err_id_q;

    wire aw_boot = (s_awaddr_i >= `SOC_BOOT_BASE_ADDR) &&
                   (s_awaddr_i <= `SOC_BOOT_LIMIT_ADDR);
    wire aw_dma = (s_awaddr_i >= CPU_DDR_BASE_ADDR) &&
                  (s_awaddr_i <= CPU_DDR_LIMIT_ADDR);
    wire ar_boot = (s_araddr_i >= `SOC_BOOT_BASE_ADDR) &&
                   (s_araddr_i <= `SOC_BOOT_LIMIT_ADDR);
    wire ar_dma = (s_araddr_i >= CPU_DDR_BASE_ADDR) &&
                  (s_araddr_i <= CPU_DDR_LIMIT_ADDR);
    wire [1:0] aw_target = aw_boot ? T_BOOT : aw_dma ? T_DMA : T_ERR;
    wire [1:0] ar_target = ar_boot ? T_BOOT : ar_dma ? T_DMA : T_ERR;

    wire aw_hs = s_awvalid_i && s_awready_o;
    wire ar_hs = s_arvalid_i && s_arready_o;

    wire b_awready, b_wready, b_bvalid;
    wire [1:0] b_bresp;
    wire [3:0] b_bid;
    wire r_arready, r_rvalid, r_rlast;
    wire [31:0] r_rdata;
    wire [1:0] r_rresp;
    wire [3:0] r_rid;

    // AXI response routing.  Only one CPU request is active at a time,
    // matching the single-command DMA channels.
    assign s_awready_o = (state_q == ST_IDLE) ?
        (aw_target == T_BOOT ? boot_awready_i :
         aw_target == T_DMA  ? (ddr_init_done_i ? b_awready : 1'b0) :
                               1'b1) : 1'b0;
    assign s_arready_o = (state_q == ST_IDLE) && !s_awvalid_i ?
        (ar_target == T_BOOT ? boot_arready_i :
         ar_target == T_DMA  ? (ddr_init_done_i ? r_arready : 1'b0) :
                               1'b1) : 1'b0;
    assign s_wready_o = (state_q == ST_BOOT_W) ? boot_wready_i :
                        (state_q == ST_DMA_W)  ? b_wready :
                        (state_q == ST_ERR_W);

    assign boot_awvalid_o = (state_q == ST_IDLE) && s_awvalid_i &&
                            (aw_target == T_BOOT);
    assign boot_awaddr_o = s_awaddr_i;
    assign boot_awid_o = s_awid_i;
    assign boot_awlen_o = s_awlen_i;
    assign boot_awsize_o = s_awsize_i;
    assign boot_awburst_o = s_awburst_i;
    assign boot_wvalid_o = (state_q == ST_BOOT_W) && s_wvalid_i;
    assign boot_wdata_o = s_wdata_i;
    assign boot_wstrb_o = s_wstrb_i;
    assign boot_wlast_o = s_wlast_i;
    assign boot_bready_o = (state_q == ST_BOOT_W) && s_bready_i;
    assign boot_arvalid_o = (state_q == ST_IDLE) && s_arvalid_i &&
                            (ar_target == T_BOOT) && !s_awvalid_i;
    assign boot_araddr_o = s_araddr_i;
    assign boot_arid_o = s_arid_i;
    assign boot_arlen_o = s_arlen_i;
    assign boot_arsize_o = s_arsize_i;
    assign boot_arburst_o = s_arburst_i;
    assign boot_rready_o = (state_q == ST_BOOT_R) && s_rready_i;

    assign s_bvalid_o = (state_q == ST_BOOT_W) ? boot_bvalid_i :
                        (state_q == ST_DMA_W) ? b_bvalid :
                        (state_q == ST_ERR_W);
    assign s_bresp_o = (state_q == ST_BOOT_W) ? boot_bresp_i :
                       (state_q == ST_DMA_W) ? b_bresp : 2'b11;
    assign s_bid_o = (state_q == ST_BOOT_W) ? boot_bid_i :
                    (state_q == ST_DMA_W) ? b_bid : err_id_q;
    assign s_rvalid_o = (state_q == ST_BOOT_R) ? boot_rvalid_i :
                        (state_q == ST_DMA_R) ? r_rvalid :
                        (state_q == ST_ERR_R);
    assign s_rdata_o = (state_q == ST_BOOT_R) ? boot_rdata_i :
                       (state_q == ST_DMA_R) ? r_rdata : 32'b0;
    assign s_rresp_o = (state_q == ST_BOOT_R) ? boot_rresp_i :
                       (state_q == ST_DMA_R) ? r_rresp : 2'b11;
    assign s_rid_o = (state_q == ST_BOOT_R) ? boot_rid_i :
                     (state_q == ST_DMA_R) ? r_rid : err_id_q;
    assign s_rlast_o = (state_q == ST_BOOT_R) ? boot_rlast_i :
                       (state_q == ST_DMA_R) ? r_rlast :
                       (err_last_q);

    // The write adapter buffers the complete CPU burst because W1 has no
    // byte strobe.  It rejects partial WSTRB and only then starts DMA.
    axi32_dma_write_adapter #(
        .CPU_DDR_BASE_ADDR(CPU_DDR_BASE_ADDR), .MAX_CPU_BEATS(16)
    ) u_w1_adapter (
        .clk_i(clk_i), .rst_i(rst_i),
        .cpu_awvalid_i(s_awvalid_i && (state_q == ST_IDLE) &&
                       ddr_init_done_i &&
                       (aw_target == T_DMA)),
        .cpu_awready_o(b_awready), .cpu_awaddr_i(s_awaddr_i),
        .cpu_awid_i(s_awid_i), .cpu_awlen_i(s_awlen_i),
        .cpu_awsize_i(s_awsize_i), .cpu_awburst_i(s_awburst_i),
        .cpu_wvalid_i(s_wvalid_i && (state_q == ST_DMA_W)),
        .cpu_wready_o(b_wready), .cpu_wdata_i(s_wdata_i),
        .cpu_wstrb_i(s_wstrb_i), .cpu_wlast_i(s_wlast_i),
        .cpu_bvalid_o(b_bvalid), .cpu_bready_i(s_bready_i),
        .cpu_bresp_o(b_bresp), .cpu_bid_o(b_bid),
        .dma_addr_base_o(dma_w1_addr_base_o),
        .dma_filesize_o(dma_w1_filesize_o),
        .dma_write_start_o(dma_w1_write_start_o),
        .dma_tvalid_o(dma_w1_tvalid_o), .dma_tready_i(dma_w1_tready_i),
        .dma_tdata_o(dma_w1_tdata_o), .dma_tstrb_o(dma_w1_tstrb_o),
        .dma_done_i(dma_w1_done_i), .dma_error_i(dma_w1_error_i)
    );

    axi32_dma_read_adapter #(
        .CPU_DDR_BASE_ADDR(CPU_DDR_BASE_ADDR),
        .DMA_DATA_WIDTH(32), .MAX_CPU_BEATS(16)
    ) u_r2_adapter (
        .clk_i(clk_i), .rst_i(rst_i),
        .cpu_arvalid_i(s_arvalid_i && (state_q == ST_IDLE) &&
                       ddr_init_done_i &&
                       (ar_target == T_DMA) && !s_awvalid_i),
        .cpu_arready_o(r_arready), .cpu_araddr_i(s_araddr_i),
        .cpu_arid_i(s_arid_i), .cpu_arlen_i(s_arlen_i),
        .cpu_arsize_i(s_arsize_i), .cpu_arburst_i(s_arburst_i),
        .cpu_rvalid_o(r_rvalid), .cpu_rready_i(s_rready_i),
        .cpu_rdata_o(r_rdata), .cpu_rresp_o(r_rresp),
        .cpu_rid_o(r_rid), .cpu_rlast_o(r_rlast),
        .dma_addr_base_o(dma_r2_addr_base_o),
        .dma_filesize_o(dma_r2_filesize_o),
        .dma_read_start_o(dma_r2_read_start_o),
        .dma_tvalid_i(dma_r2_tvalid_i), .dma_tready_o(dma_r2_tready_o),
        .dma_tdata_i(dma_r2_tdata_i), .dma_tlast_i(dma_r2_tlast_i)
    );

    // One request remains active until its complete AXI response returns.
    // Unsupported addresses are consumed and completed with DECERR.
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            err_len_q <= 8'd0;
            err_beat_q <= 8'd0;
            err_last_q <= 1'b1;
            err_id_q <= 4'd0;
        end else begin
            if (state_q == ST_IDLE) begin
                if (aw_hs) begin
                    case (aw_target)
                        T_BOOT: state_q <= ST_BOOT_W;
                        T_DMA:  state_q <= ST_DMA_W;
                        default: begin
                            state_q <= ST_ERR_W;
                            err_id_q <= s_awid_i;
                        end
                    endcase
                end else if (ar_hs) begin
                    case (ar_target)
                        T_BOOT: state_q <= ST_BOOT_R;
                        T_DMA:  state_q <= ST_DMA_R;
                        default: begin
                            state_q <= ST_ERR_R;
                            err_len_q <= s_arlen_i;
                            err_beat_q <= 8'd0;
                            err_last_q <= (s_arlen_i == 0);
                            err_id_q <= s_arid_i;
                        end
                    endcase
                end
            end else if (state_q == ST_BOOT_W) begin
                if (boot_bvalid_i && s_bready_i)
                    state_q <= ST_IDLE;
            end else if (state_q == ST_DMA_W) begin
                if (b_bvalid && s_bready_i)
                    state_q <= ST_IDLE;
            end else if (state_q == ST_ERR_W) begin
                if (s_wvalid_i && s_wready_o && s_wlast_i)
                    state_q <= ST_IDLE;
            end else if (state_q == ST_BOOT_R) begin
                if (boot_rvalid_i && s_rready_i && boot_rlast_i)
                    state_q <= ST_IDLE;
            end else if (state_q == ST_DMA_R) begin
                if (r_rvalid && s_rready_i && r_rlast)
                    state_q <= ST_IDLE;
            end else if (state_q == ST_ERR_R) begin
                if (s_rready_i) begin
                    if (err_last_q)
                        state_q <= ST_IDLE;
                    else begin
                        err_beat_q <= err_beat_q + 1'b1;
                        err_last_q <= ((err_beat_q + 8'd1) == err_len_q);
                    end
                end
            end else begin
                state_q <= ST_IDLE;
            end
        end
    end
endmodule
