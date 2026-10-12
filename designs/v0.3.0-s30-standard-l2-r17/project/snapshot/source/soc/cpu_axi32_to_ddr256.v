// SPDX-License-Identifier: BSD-3-Clause
// CPU AXI4 (32-bit byte-addressed) to the Pango DDR AXI4 (256-bit) bridge.
//
// A CPU cache line is eight 32-bit beats.  The DDR controller consumes one
// 32-byte beat, therefore an 8-beat CPU burst is packed into one DDR transfer
// with LEN=0/SIZE=5.  A CPU single-beat access is placed in the selected
// 32-bit lane and uses one 32-byte write strobe group.  The bridge accepts AW
// and W independently and retains all data until the complete CPU transaction
// can be reported.
// 中文说明：这里只做一次减基址和 32→256 位宽转换。读请求锁存一整条
// DDR cache line 后按 CPU LEN 拆回 1/8 个 32 位 R 拍；写请求等 AW/W 完整
// 接收且下游 B 握手后才向 CPU 报告完成。

module cpu_axi32_to_ddr256 #(
    parameter [31:0] CPU_DDR_BASE_ADDR  = 32'h80000000,
    parameter [31:0] CPU_DDR_LIMIT_ADDR = 32'hbfffffff,
    parameter [7:0]  DDR_MASTER_ID      = 8'h01,
    parameter integer ENABLE_WRITE      = 1
) (
    input wire clk_i,
    input wire rst_i,
    input wire ddr_init_done_i,

    input wire s_awvalid_i, output wire s_awready_o,
    input wire [31:0] s_awaddr_i, input wire [3:0] s_awid_i,
    input wire [7:0] s_awlen_i, input wire [2:0] s_awsize_i,
    input wire [1:0] s_awburst_i,
    input wire s_wvalid_i, output wire s_wready_o,
    input wire [31:0] s_wdata_i, input wire [3:0] s_wstrb_i,
    input wire s_wlast_i,
    output wire s_bvalid_o, input wire s_bready_i,
    output wire [1:0] s_bresp_o, output wire [3:0] s_bid_o,
    input wire s_arvalid_i, output wire s_arready_o,
    input wire [31:0] s_araddr_i, input wire [3:0] s_arid_i,
    input wire [7:0] s_arlen_i, input wire [2:0] s_arsize_i,
    input wire [1:0] s_arburst_i,
    output wire s_rvalid_o, input wire s_rready_i,
    output wire [31:0] s_rdata_o, output wire [1:0] s_rresp_o,
    output wire [3:0] s_rid_o, output wire s_rlast_o,

    output wire m_awvalid_o, input wire m_awready_i,
    output wire [29:0] m_awaddr_o, output wire [7:0] m_awid_o,
    output wire [7:0] m_awlen_o, output wire [2:0] m_awsize_o,
    output wire [1:0] m_awburst_o,
    output wire m_wvalid_o, input wire m_wready_i,
    output wire [255:0] m_wdata_o, output wire [31:0] m_wstrb_o,
    output wire m_wlast_o,
    input wire m_bvalid_i, output wire m_bready_o,
    input wire [7:0] m_bid_i, input wire [1:0] m_bresp_i,
    output wire m_arvalid_o, input wire m_arready_i,
    output wire [29:0] m_araddr_o, output wire [7:0] m_arid_o,
    output wire [7:0] m_arlen_o, output wire [2:0] m_arsize_o,
    output wire [1:0] m_arburst_o,
    input wire m_rvalid_i, output wire m_rready_o,
    input wire [255:0] m_rdata_i, input wire [1:0] m_rresp_i,
    input wire [7:0] m_rid_i, input wire m_rlast_i
);
    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_WR_COLLECT = 4'd1;
    localparam [3:0] ST_WR_AW      = 4'd2;
    localparam [3:0] ST_WR_W       = 4'd3;
    localparam [3:0] ST_WR_B       = 4'd4;
    localparam [3:0] ST_WR_ERR_B   = 4'd5;
    localparam [3:0] ST_RD_AR      = 4'd6;
    localparam [3:0] ST_RD_WAIT    = 4'd7;
    localparam [3:0] ST_RD_CPU     = 4'd8;
    localparam [3:0] ST_RD_ERR     = 4'd9;
    reg [3:0] state_q;

    reg aw_seen_q, w_done_q, write_error_q;
    reg [31:0] awaddr_q;
    reg [7:0] awlen_q, w_count_q;
    reg [3:0] awid_q;
    reg [31:0] wdata_q [0:7];
    reg [3:0] wstrb_q [0:7];
    reg [31:0] rdata_q;
    reg [255:0] ddr_rdata_q;
    reg [7:0] arlen_q, rbeat_q;
    reg [31:0] araddr_q;
    reg [3:0] arid_q;
    reg read_error_q;

    function ddr_burst_ok;
        input [31:0] addr;
        input [7:0] len;
        input [2:0] size;
        input [1:0] burst;
        reg [32:0] last_addr;
        begin
            last_addr = {1'b0,addr} + (({25'b0,len}+1'b1) << size) - 1'b1;
            ddr_burst_ok = (addr >= CPU_DDR_BASE_ADDR) &&
                           (last_addr <= {1'b0,CPU_DDR_LIMIT_ADDR}) &&
                           (size == 3'd2) && (burst == 2'b01) &&
                           ((len == 0) || (len == 8'd7)) &&
                           (addr[1:0] == 2'b00) &&
                           ((len == 0) ? 1'b1 : (addr[4:0] == 5'b0));
        end
    endfunction

    function [31:0] select_word;
        input [255:0] value;
        input [2:0] lane;
        begin
            case (lane)
                3'd0: select_word = value[31:0];
                3'd1: select_word = value[63:32];
                3'd2: select_word = value[95:64];
                3'd3: select_word = value[127:96];
                3'd4: select_word = value[159:128];
                3'd5: select_word = value[191:160];
                3'd6: select_word = value[223:192];
                default: select_word = value[255:224];
            endcase
        end
    endfunction

    reg [255:0] packed_write_data_w;
    reg [31:0] packed_write_strb_w;
    integer pack_idx;
    always @(*) begin
        packed_write_data_w = 256'b0;
        packed_write_strb_w = 32'b0;
        if (awlen_q == 0) begin
            case (awaddr_q[4:2])
                3'd0: begin packed_write_data_w[31:0]=wdata_q[0]; packed_write_strb_w[3:0]=wstrb_q[0]; end
                3'd1: begin packed_write_data_w[63:32]=wdata_q[0]; packed_write_strb_w[7:4]=wstrb_q[0]; end
                3'd2: begin packed_write_data_w[95:64]=wdata_q[0]; packed_write_strb_w[11:8]=wstrb_q[0]; end
                3'd3: begin packed_write_data_w[127:96]=wdata_q[0]; packed_write_strb_w[15:12]=wstrb_q[0]; end
                3'd4: begin packed_write_data_w[159:128]=wdata_q[0]; packed_write_strb_w[19:16]=wstrb_q[0]; end
                3'd5: begin packed_write_data_w[191:160]=wdata_q[0]; packed_write_strb_w[23:20]=wstrb_q[0]; end
                3'd6: begin packed_write_data_w[223:192]=wdata_q[0]; packed_write_strb_w[27:24]=wstrb_q[0]; end
                default: begin packed_write_data_w[255:224]=wdata_q[0]; packed_write_strb_w[31:28]=wstrb_q[0]; end
            endcase
        end else begin
            for (pack_idx=0; pack_idx<8; pack_idx=pack_idx+1) begin
                packed_write_data_w[pack_idx*32 +: 32] = wdata_q[pack_idx];
                packed_write_strb_w[pack_idx*4 +: 4] = wstrb_q[pack_idx];
            end
        end
    end

    wire aw_hs = s_awvalid_i && s_awready_o;
    wire w_hs  = s_wvalid_i && s_wready_o;
    wire ar_hs = s_arvalid_i && s_arready_o;
    wire ddr_aw_hs = m_awvalid_o && m_awready_i;
    wire ddr_w_hs = m_wvalid_o && m_wready_i;
    wire ddr_ar_hs = m_arvalid_o && m_arready_i;
    wire ddr_r_hs = m_rvalid_i && m_rready_o;

    assign s_awready_o = ENABLE_WRITE && ddr_init_done_i &&
                         ((state_q == ST_IDLE) || (state_q == ST_WR_COLLECT)) &&
                         !aw_seen_q;
    assign s_wready_o = ENABLE_WRITE && ddr_init_done_i &&
                        ((state_q == ST_IDLE) || (state_q == ST_WR_COLLECT)) &&
                        !w_done_q && (w_count_q < 8);
    assign s_arready_o = ddr_init_done_i && (state_q == ST_IDLE) &&
                         !s_awvalid_i && !s_wvalid_i && !aw_seen_q && !w_done_q;

    assign s_bvalid_o = (state_q == ST_WR_B) || (state_q == ST_WR_ERR_B);
    assign s_bresp_o = (state_q == ST_WR_ERR_B) ? 2'b11 : m_bresp_i;
    assign s_bid_o = awid_q;

    assign s_rvalid_o = (state_q == ST_RD_CPU) || (state_q == ST_RD_ERR);
    assign s_rdata_o = (state_q == ST_RD_ERR) ? 32'b0 :
                       (arlen_q == 0 ? select_word(ddr_rdata_q,araddr_q[4:2]) :
                       select_word(ddr_rdata_q,rbeat_q[2:0]));
    assign s_rresp_o = (state_q == ST_RD_ERR) ? 2'b11 : (read_error_q ? 2'b11 : 2'b00);
    assign s_rid_o = arid_q;
    assign s_rlast_o = (rbeat_q == arlen_q);

    assign m_awvalid_o = (state_q == ST_WR_AW) && ddr_init_done_i;
    assign m_awaddr_o = (awaddr_q - CPU_DDR_BASE_ADDR) & 32'hffffffe0;
    assign m_awid_o = DDR_MASTER_ID;
    assign m_awlen_o = 8'd0;
    assign m_awsize_o = 3'd5;
    assign m_awburst_o = 2'b01;
    assign m_wvalid_o = (state_q == ST_WR_W) && ddr_init_done_i;
    assign m_wdata_o = packed_write_data_w;
    assign m_wstrb_o = packed_write_strb_w;
    assign m_wlast_o = 1'b1;
    assign m_bready_o = (state_q == ST_WR_B) && s_bready_i;

    assign m_arvalid_o = (state_q == ST_RD_AR) && ddr_init_done_i;
    assign m_araddr_o = (araddr_q - CPU_DDR_BASE_ADDR) & 32'hffffffe0;
    assign m_arid_o = DDR_MASTER_ID;
    assign m_arlen_o = 8'd0;
    assign m_arsize_o = 3'd5;
    assign m_arburst_o = 2'b01;
    assign m_rready_o = (state_q == ST_RD_WAIT) && s_rready_i;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            aw_seen_q <= 1'b0; w_done_q <= 1'b0; write_error_q <= 1'b0;
            awaddr_q <= 0; awlen_q <= 0; awid_q <= 0; w_count_q <= 0;
            araddr_q <= 0; arlen_q <= 0; arid_q <= 0; rbeat_q <= 0;
            ddr_rdata_q <= 0; read_error_q <= 1'b0;
        end else begin
            if (aw_hs) begin
                aw_seen_q <= 1'b1;
                awaddr_q <= s_awaddr_i;
                awlen_q <= s_awlen_i;
                awid_q <= s_awid_i;
                write_error_q <= !ddr_burst_ok(s_awaddr_i,s_awlen_i,s_awsize_i,s_awburst_i);
                state_q <= ST_WR_COLLECT;
            end
            if (w_hs) begin
                wdata_q[w_count_q] <= s_wdata_i;
                wstrb_q[w_count_q] <= s_wstrb_i;
                w_count_q <= w_count_q + 1'b1;
                if (s_wlast_i || (aw_seen_q && (w_count_q == awlen_q)))
                    w_done_q <= 1'b1;
                state_q <= ST_WR_COLLECT;
            end

            if ((state_q == ST_WR_COLLECT) && aw_seen_q && w_done_q) begin
                if (write_error_q) state_q <= ST_WR_ERR_B;
                else state_q <= ST_WR_AW;
            end
            if (state_q == ST_WR_AW && ddr_aw_hs) state_q <= ST_WR_W;
            if (state_q == ST_WR_W && ddr_w_hs) state_q <= ST_WR_B;
            if (state_q == ST_WR_B && m_bvalid_i && s_bready_i) begin
                state_q <= ST_IDLE;
                aw_seen_q <= 1'b0; w_done_q <= 1'b0; w_count_q <= 0;
            end
            if (state_q == ST_WR_ERR_B && s_bready_i) begin
                state_q <= ST_IDLE;
                aw_seen_q <= 1'b0; w_done_q <= 1'b0; w_count_q <= 0;
            end

            if (ar_hs) begin
                araddr_q <= s_araddr_i;
                arlen_q <= s_arlen_i;
                arid_q <= s_arid_i;
                rbeat_q <= 0;
                read_error_q <= !ddr_burst_ok(s_araddr_i,s_arlen_i,s_arsize_i,s_arburst_i);
                state_q <= !ddr_burst_ok(s_araddr_i,s_arlen_i,s_arsize_i,s_arburst_i) ? ST_RD_ERR : ST_RD_AR;
            end
            if (state_q == ST_RD_AR && ddr_ar_hs) state_q <= ST_RD_WAIT;
            if (state_q == ST_RD_WAIT && ddr_r_hs) begin
                ddr_rdata_q <= m_rdata_i;
                read_error_q <= (m_rresp_i != 2'b00) || (m_rid_i != DDR_MASTER_ID) || !m_rlast_i;
                rbeat_q <= 0;
                state_q <= ST_RD_CPU;
            end
            if ((state_q == ST_RD_CPU || state_q == ST_RD_ERR) && s_rready_i) begin
                if (rbeat_q == arlen_q) begin
                    state_q <= ST_IDLE;
                    rbeat_q <= 0;
                end else rbeat_q <= rbeat_q + 1'b1;
            end
        end
    end
endmodule
