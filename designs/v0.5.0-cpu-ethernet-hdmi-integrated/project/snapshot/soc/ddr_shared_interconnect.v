// SPDX-License-Identifier: BSD-3-Clause
// Single-outstanding shared DDR AXI arbiter.
//
// Masters are CPU instruction (read-only), CPU data, and the existing video
// DMA.  The DDR IP has one 256-bit AXI slave port, so this module serializes
// complete AW/W/B or AR/R transactions, remembers the source independently of
// AXI ID, and rewrites CPU IDs to stable global values.  Keeping one request
// in flight is intentional for the first integration step and matches the
// conservative CPU bridges; the round-robin bits prevent a continuous video
// stream from permanently starving CPU traffic.
// 中文说明：一次只允许一个完整 DDR 事务在途；AW/W/B 和 AR/R 分别记住
// owner，CPU I/D 使用固定全局 ID，DMA 保存原始 ID。事务完成后更新轮询位，
// 避免视频 DMA 或 CPU 被固定优先级永久饿死。

module ddr_shared_interconnect (
    input wire clk_i, input wire rst_i, input wire ddr_init_done_i,

    input wire i_arvalid_i, output wire i_arready_o,
    input wire [29:0] i_araddr_i, input wire [7:0] i_arid_i,
    input wire [7:0] i_arlen_i, input wire [2:0] i_arsize_i,
    input wire [1:0] i_arburst_i, output wire i_rvalid_o,
    input wire i_rready_i, output wire [255:0] i_rdata_o,
    output wire [1:0] i_rresp_o, output wire [7:0] i_rid_o,
    output wire i_rlast_o,

    input wire d_awvalid_i, output wire d_awready_o,
    input wire [29:0] d_awaddr_i, input wire [7:0] d_awid_i,
    input wire [7:0] d_awlen_i, input wire [2:0] d_awsize_i,
    input wire [1:0] d_awburst_i, input wire d_wvalid_i,
    output wire d_wready_o, input wire [255:0] d_wdata_i,
    input wire [31:0] d_wstrb_i, input wire d_wlast_i,
    output wire d_bvalid_o, input wire d_bready_i,
    output wire [1:0] d_bresp_o, output wire [7:0] d_bid_o,
    input wire d_arvalid_i, output wire d_arready_o,
    input wire [29:0] d_araddr_i, input wire [7:0] d_arid_i,
    input wire [7:0] d_arlen_i, input wire [2:0] d_arsize_i,
    input wire [1:0] d_arburst_i, output wire d_rvalid_o,
    input wire d_rready_i, output wire [255:0] d_rdata_o,
    output wire [1:0] d_rresp_o, output wire [7:0] d_rid_o,
    output wire d_rlast_o,

    input wire dma_awvalid_i, output wire dma_awready_o,
    input wire [29:0] dma_awaddr_i, input wire [7:0] dma_awid_i,
    input wire [7:0] dma_awlen_i, input wire [2:0] dma_awsize_i,
    input wire [1:0] dma_awburst_i, input wire dma_wvalid_i,
    output wire dma_wready_o, input wire [255:0] dma_wdata_i,
    input wire [31:0] dma_wstrb_i, input wire dma_wlast_i,
    output wire dma_bvalid_o, input wire dma_bready_i,
    output wire [1:0] dma_bresp_o, output wire [7:0] dma_bid_o,
    input wire dma_arvalid_i, output wire dma_arready_o,
    input wire [29:0] dma_araddr_i, input wire [7:0] dma_arid_i,
    input wire [7:0] dma_arlen_i, input wire [2:0] dma_arsize_i,
    input wire [1:0] dma_arburst_i, output wire dma_rvalid_o,
    input wire dma_rready_i, output wire [255:0] dma_rdata_o,
    output wire [1:0] dma_rresp_o, output wire [7:0] dma_rid_o,
    output wire dma_rlast_o,

    output wire s_awvalid_o, input wire s_awready_i,
    output wire [29:0] s_awaddr_o, output wire [7:0] s_awid_o,
    output wire [7:0] s_awlen_o, output wire [2:0] s_awsize_o,
    output wire [1:0] s_awburst_o, output wire s_wvalid_o,
    input wire s_wready_i, output wire [255:0] s_wdata_o,
    output wire [31:0] s_wstrb_o, output wire s_wlast_o,
    input wire s_bvalid_i, output wire s_bready_o,
    input wire [7:0] s_bid_i, input wire [1:0] s_bresp_i,
    output wire s_arvalid_o, input wire s_arready_i,
    output wire [29:0] s_araddr_o, output wire [7:0] s_arid_o,
    output wire [7:0] s_arlen_o, output wire [2:0] s_arsize_o,
    output wire [1:0] s_arburst_o, input wire s_rvalid_i,
    output wire s_rready_o, input wire [255:0] s_rdata_i,
    input wire [1:0] s_rresp_i, input wire [7:0] s_rid_i,
    input wire s_rlast_i
);
    localparam [2:0] ST_IDLE=3'd0, ST_W=3'd1, ST_B=3'd2,
                     ST_R=3'd3;
    reg [2:0] state_q;
    reg [1:0] owner_q; // 0=I, 1=D, 2=DMA
    reg rr_w_q, rr_r_q;
    reg [7:0] dma_awid_q, dma_arid_q;

    wire any_aw = d_awvalid_i || dma_awvalid_i;
    wire choose_d_aw = any_aw && d_awvalid_i && (!dma_awvalid_i || !rr_w_q);
    wire choose_dma_aw = any_aw && dma_awvalid_i && (!d_awvalid_i || rr_w_q);
    wire any_ar = i_arvalid_i || d_arvalid_i || dma_arvalid_i;
    wire choose_i_ar = any_ar && i_arvalid_i && (!d_arvalid_i && !dma_arvalid_i || !rr_r_q);
    wire choose_d_ar = any_ar && d_arvalid_i &&
                       (!i_arvalid_i && !dma_arvalid_i || (rr_r_q && !dma_arvalid_i));
    wire choose_dma_ar = any_ar && dma_arvalid_i &&
                         (!i_arvalid_i && !d_arvalid_i || rr_r_q);
    wire aw_hs = (state_q == ST_IDLE) && any_aw &&
                 (choose_d_aw ? s_awready_i : choose_dma_aw ? s_awready_i : 1'b0) && ddr_init_done_i;
    wire ar_hs = (state_q == ST_IDLE) && !any_aw && any_ar &&
                 (choose_i_ar || choose_d_ar || choose_dma_ar) && s_arready_i && ddr_init_done_i;

    wire owner_wvalid = owner_q == 2'd1 ? d_wvalid_i : dma_wvalid_i;
    wire owner_wlast  = owner_q == 2'd1 ? d_wlast_i  : dma_wlast_i;
    wire owner_bready = owner_q == 2'd1 ? d_bready_i : dma_bready_i;
    wire owner_rready = owner_q == 2'd0 ? i_rready_i : owner_q == 2'd1 ? d_rready_i : dma_rready_i;

    assign d_awready_o = ddr_init_done_i && (state_q == ST_IDLE) && choose_d_aw && s_awready_i;
    assign dma_awready_o = ddr_init_done_i && (state_q == ST_IDLE) && choose_dma_aw && s_awready_i;
    assign i_arready_o = ddr_init_done_i && (state_q == ST_IDLE) && !any_aw && choose_i_ar && s_arready_i;
    assign d_arready_o = ddr_init_done_i && (state_q == ST_IDLE) && !any_aw && choose_d_ar && s_arready_i;
    assign dma_arready_o = ddr_init_done_i && (state_q == ST_IDLE) && !any_aw && choose_dma_ar && s_arready_i;
    assign d_wready_o = (state_q == ST_W && owner_q == 2'd1) ? s_wready_i : 1'b0;
    assign dma_wready_o = (state_q == ST_W && owner_q == 2'd2) ? s_wready_i : 1'b0;

    assign s_awvalid_o = ddr_init_done_i && (state_q == ST_IDLE) &&
                         (choose_d_aw || choose_dma_aw);
    assign s_awaddr_o = choose_d_aw ? d_awaddr_i : dma_awaddr_i;
    assign s_awid_o = choose_d_aw ? 8'h02 : 8'h03;
    assign s_awlen_o = choose_d_aw ? d_awlen_i : dma_awlen_i;
    assign s_awsize_o = choose_d_aw ? d_awsize_i : dma_awsize_i;
    assign s_awburst_o = choose_d_aw ? d_awburst_i : dma_awburst_i;
    assign s_wvalid_o = (state_q == ST_W) && owner_wvalid;
    assign s_wdata_o = owner_q == 2'd1 ? d_wdata_i : dma_wdata_i;
    assign s_wstrb_o = owner_q == 2'd1 ? d_wstrb_i : dma_wstrb_i;
    assign s_wlast_o = owner_wlast;
    assign s_bready_o = (state_q == ST_B) && owner_bready;
    assign d_bvalid_o = (state_q == ST_B) && owner_q == 2'd1 && s_bvalid_i;
    assign dma_bvalid_o = (state_q == ST_B) && owner_q == 2'd2 && s_bvalid_i;
    assign d_bresp_o = s_bresp_i; assign dma_bresp_o = s_bresp_i;
    assign d_bid_o = (owner_q == 2'd1) ? 8'h02 : s_bid_i;
    assign dma_bid_o = (owner_q == 2'd2) ? dma_awid_q : s_bid_i;

    assign s_arvalid_o = ddr_init_done_i && (state_q == ST_IDLE) && !any_aw && any_ar;
    assign s_araddr_o = choose_i_ar ? i_araddr_i : choose_d_ar ? d_araddr_i : dma_araddr_i;
    assign s_arid_o = choose_i_ar ? 8'h01 : choose_d_ar ? 8'h02 : 8'h03;
    assign s_arlen_o = choose_i_ar ? i_arlen_i : choose_d_ar ? d_arlen_i : dma_arlen_i;
    assign s_arsize_o = choose_i_ar ? i_arsize_i : choose_d_ar ? d_arsize_i : dma_arsize_i;
    assign s_arburst_o = choose_i_ar ? i_arburst_i : choose_d_ar ? d_arburst_i : dma_arburst_i;
    assign s_rready_o = (state_q == ST_R) && owner_rready;
    assign i_rvalid_o = (state_q == ST_R) && owner_q == 2'd0 && s_rvalid_i;
    assign d_rvalid_o = (state_q == ST_R) && owner_q == 2'd1 && s_rvalid_i;
    assign dma_rvalid_o = (state_q == ST_R) && owner_q == 2'd2 && s_rvalid_i;
    assign i_rdata_o = s_rdata_i; assign d_rdata_o = s_rdata_i; assign dma_rdata_o = s_rdata_i;
    assign i_rresp_o = s_rresp_i; assign d_rresp_o = s_rresp_i; assign dma_rresp_o = s_rresp_i;
    assign i_rid_o = (owner_q == 2'd0) ? 8'h01 : s_rid_i;
    assign d_rid_o = (owner_q == 2'd1) ? 8'h02 : s_rid_i;
    assign dma_rid_o = (owner_q == 2'd2) ? dma_arid_q : s_rid_i;
    assign i_rlast_o = s_rlast_i; assign d_rlast_o = s_rlast_i; assign dma_rlast_o = s_rlast_i;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE; owner_q <= 0; rr_w_q <= 0; rr_r_q <= 0;
            dma_awid_q <= 0; dma_arid_q <= 0;
        end else begin
            if (state_q == ST_IDLE) begin
                if (aw_hs) begin
                    owner_q <= choose_d_aw ? 2'd1 : 2'd2;
                    if (choose_dma_aw) dma_awid_q <= dma_awid_i;
                    state_q <= ST_W;
                end else if (ar_hs) begin
                    owner_q <= choose_i_ar ? 2'd0 : choose_d_ar ? 2'd1 : 2'd2;
                    if (choose_dma_ar) dma_arid_q <= dma_arid_i;
                    state_q <= ST_R;
                end
            end else if (state_q == ST_W) begin
                if (owner_wvalid && s_wready_i && owner_wlast) state_q <= ST_B;
            end else if (state_q == ST_B) begin
                if (s_bvalid_i && owner_bready) begin
                    rr_w_q <= (owner_q == 2'd1);
                    state_q <= ST_IDLE;
                end
            end else if (state_q == ST_R) begin
                if (s_rvalid_i && owner_rready && s_rlast_i) begin
                    rr_r_q <= (owner_q != 2'd0);
                    state_q <= ST_IDLE;
                end
            end
        end
    end
endmodule
