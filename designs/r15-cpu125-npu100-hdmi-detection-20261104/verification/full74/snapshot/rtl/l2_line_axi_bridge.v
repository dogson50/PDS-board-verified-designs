// SPDX-License-Identifier: BSD-3-Clause
// Converts the L2 complete-line protocol (one 32-byte transaction) to the
// SoC's 32-bit AXI master.  A line is exactly eight INCR beats.  Requests and
// responses are held until their handshake, including AXI back-pressure.
`timescale 1ns/1ps

module l2_line_axi_bridge #(
    parameter [3:0] AXI_ID = 4'h6
) (
    input wire clk_i,
    input wire rst_i,

    input wire         line_req_valid_i,
    output wire        line_req_ready_o,
    input wire         line_req_write_i,
    input wire [31:0]  line_req_addr_i,
    input wire [255:0] line_req_wdata_i,
    output wire        line_rsp_valid_o,
    input wire         line_rsp_ready_i,
    output wire [255:0] line_rsp_rdata_o,
    output wire        line_rsp_error_o,

    output wire        axi_awvalid_o,
    input wire         axi_awready_i,
    output wire [31:0] axi_awaddr_o,
    output wire [3:0]  axi_awid_o,
    output wire [7:0]  axi_awlen_o,
    output wire [1:0]  axi_awburst_o,
    output wire [2:0]  axi_awsize_o,
    output wire        axi_wvalid_o,
    input wire         axi_wready_i,
    output wire [31:0] axi_wdata_o,
    output wire [3:0]  axi_wstrb_o,
    output wire        axi_wlast_o,
    input wire         axi_bvalid_i,
    output wire        axi_bready_o,
    input wire [1:0]   axi_bresp_i,
    input wire [3:0]   axi_bid_i,

    output wire        axi_arvalid_o,
    input wire         axi_arready_i,
    output wire [31:0] axi_araddr_o,
    output wire [3:0]  axi_arid_o,
    output wire [7:0]  axi_arlen_o,
    output wire [1:0]  axi_arburst_o,
    output wire [2:0]  axi_arsize_o,
    input wire         axi_rvalid_i,
    output wire        axi_rready_o,
    input wire [31:0]  axi_rdata_i,
    input wire [1:0]   axi_rresp_i,
    input wire [3:0]   axi_rid_i,
    input wire         axi_rlast_i
);

    localparam [3:0] ST_IDLE = 4'd0, ST_AW_W = 4'd1, ST_B = 4'd2,
                     ST_AR = 4'd3, ST_R = 4'd4, ST_RESP = 4'd5;
    reg [3:0] state_q;
    reg req_write_q;
    reg [31:0] addr_q;
    reg [255:0] wdata_q;
    reg [255:0] rdata_q;
    reg [2:0] beat_q;
    reg aw_done_q;
    reg w_done_q;
    reg error_q;

    assign line_req_ready_o = (state_q == ST_IDLE);
    assign line_rsp_valid_o = (state_q == ST_RESP);
    assign line_rsp_rdata_o = rdata_q;
    assign line_rsp_error_o = error_q;

    assign axi_awvalid_o = (state_q == ST_AW_W) && !aw_done_q;
    assign axi_awaddr_o  = {addr_q[31:5], 5'b0};
    assign axi_awid_o    = AXI_ID;
    assign axi_awlen_o   = 8'd7;
    assign axi_awburst_o = 2'b01;
    assign axi_awsize_o  = 3'b010;
    assign axi_wvalid_o  = (state_q == ST_AW_W) && !w_done_q;
    assign axi_wdata_o   = wdata_q[beat_q*32 +: 32];
    assign axi_wstrb_o   = 4'b1111;
    assign axi_wlast_o   = (beat_q == 3'd7);
    assign axi_bready_o  = (state_q == ST_B);

    assign axi_arvalid_o = (state_q == ST_AR);
    assign axi_araddr_o  = {addr_q[31:5], 5'b0};
    assign axi_arid_o    = AXI_ID;
    assign axi_arlen_o   = 8'd7;
    assign axi_arburst_o = 2'b01;
    assign axi_arsize_o  = 3'b010;
    assign axi_rready_o  = (state_q == ST_R);

    always @(posedge clk_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            req_write_q <= 1'b0;
            addr_q <= 32'b0;
            wdata_q <= 256'b0;
            rdata_q <= 256'b0;
            beat_q <= 3'b0;
            aw_done_q <= 1'b0;
            w_done_q <= 1'b0;
            error_q <= 1'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    if (line_req_valid_i && line_req_ready_o) begin
                        req_write_q <= line_req_write_i;
                        addr_q <= line_req_addr_i;
                        wdata_q <= line_req_wdata_i;
                        rdata_q <= 256'b0;
                        beat_q <= 3'b0;
                        aw_done_q <= 1'b0;
                        w_done_q <= 1'b0;
                        error_q <= 1'b0;
                        state_q <= line_req_write_i ? ST_AW_W : ST_AR;
                    end
                end
                ST_AW_W: begin
                    if (!aw_done_q && axi_awready_i) aw_done_q <= 1'b1;
                    if (!w_done_q && axi_wready_i) begin
                        if (beat_q == 3'd7) begin
                            w_done_q <= 1'b1;
                            beat_q <= 3'b0;
                        end else beat_q <= beat_q + 1'b1;
                    end
                    if ((aw_done_q || axi_awready_i) && (w_done_q || (axi_wready_i && beat_q == 3'd7)))
                        state_q <= ST_B;
                end
                ST_B: begin
                    if (axi_bvalid_i && axi_bready_o) begin
                        error_q <= (axi_bresp_i != 2'b00) || (axi_bid_i != AXI_ID);
                        state_q <= ST_RESP;
                    end
                end
                ST_AR: begin
                    if (axi_arready_i) state_q <= ST_R;
                end
                ST_R: begin
                    if (axi_rvalid_i && axi_rready_o) begin
                        rdata_q[beat_q*32 +: 32] <= axi_rdata_i;
                        if (axi_rresp_i != 2'b00 || axi_rid_i != AXI_ID)
                            error_q <= 1'b1;
                        if (axi_rlast_i != (beat_q == 3'd7)) begin
                            error_q <= 1'b1;
                            state_q <= ST_RESP;
                        end else if (beat_q == 3'd7) begin
                            state_q <= ST_RESP;
                        end else beat_q <= beat_q + 1'b1;
                    end
                end
                ST_RESP: begin
                    if (line_rsp_ready_i) state_q <= ST_IDLE;
                end
                default: state_q <= ST_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk_i) begin
        if (!rst_i && line_rsp_valid_o && !line_rsp_ready_i && state_q != ST_RESP)
            $fatal(1, "L2 AXI bridge response was not held");
    end
`endif
endmodule
