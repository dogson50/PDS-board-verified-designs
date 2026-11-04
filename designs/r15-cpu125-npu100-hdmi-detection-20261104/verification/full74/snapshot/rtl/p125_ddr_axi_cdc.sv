// SPDX-License-Identifier: BSD-3-Clause
// Full AXI4, 32-bit default, source CPU clock to fabric clock.
// AW, W and AR travel independently toward fabric; B and R travel toward CPU.
// Each channel is ordered; the bridge does not pair AW/W or impose their order.
// Reset contract: one common reset flushes ALL channels/counters at both ends.
// Endpoints must share coordinated reset, or reset only after a drained halt.
// Independently resetting an endpoint cannot preserve in-flight transactions.
module p125_ddr_axi_cdc #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter ID_WIDTH = 4,
    parameter FIFO_ADDR_WIDTH = 3,
    parameter COUNT_WIDTH = 8,
    parameter MAX_OUTSTANDING = 16
) (
    input wire s_clk_i, input wire m_clk_i, input wire common_rst_i,
    output wire s_active_o, output wire m_active_o,
    input wire s_awvalid_i, output wire s_awready_o,
    input wire [ADDR_WIDTH-1:0] s_awaddr_i, input wire [ID_WIDTH-1:0] s_awid_i,
    input wire [7:0] s_awlen_i, input wire [2:0] s_awsize_i,
    input wire [1:0] s_awburst_i, input wire s_awlock_i,
    input wire [3:0] s_awcache_i, input wire [2:0] s_awprot_i,
    input wire [3:0] s_awqos_i, input wire [3:0] s_awregion_i,
    input wire s_wvalid_i, output wire s_wready_o,
    input wire [DATA_WIDTH-1:0] s_wdata_i,
    input wire [DATA_WIDTH/8-1:0] s_wstrb_i, input wire s_wlast_i,
    output wire s_bvalid_o, input wire s_bready_i,
    output wire [ID_WIDTH-1:0] s_bid_o, output wire [1:0] s_bresp_o,
    input wire s_arvalid_i, output wire s_arready_o,
    input wire [ADDR_WIDTH-1:0] s_araddr_i, input wire [ID_WIDTH-1:0] s_arid_i,
    input wire [7:0] s_arlen_i, input wire [2:0] s_arsize_i,
    input wire [1:0] s_arburst_i, input wire s_arlock_i,
    input wire [3:0] s_arcache_i, input wire [2:0] s_arprot_i,
    input wire [3:0] s_arqos_i, input wire [3:0] s_arregion_i,
    output wire s_rvalid_o, input wire s_rready_i,
    output wire [DATA_WIDTH-1:0] s_rdata_o,
    output wire [ID_WIDTH-1:0] s_rid_o,
    output wire [1:0] s_rresp_o, output wire s_rlast_o,
    output wire m_awvalid_o, input wire m_awready_i,
    output wire [ADDR_WIDTH-1:0] m_awaddr_o, output wire [ID_WIDTH-1:0] m_awid_o,
    output wire [7:0] m_awlen_o, output wire [2:0] m_awsize_o,
    output wire [1:0] m_awburst_o, output wire m_awlock_o,
    output wire [3:0] m_awcache_o, output wire [2:0] m_awprot_o,
    output wire [3:0] m_awqos_o, output wire [3:0] m_awregion_o,
    output wire m_wvalid_o, input wire m_wready_i,
    output wire [DATA_WIDTH-1:0] m_wdata_o,
    output wire [DATA_WIDTH/8-1:0] m_wstrb_o, output wire m_wlast_o,
    input wire m_bvalid_i, output wire m_bready_o,
    input wire [ID_WIDTH-1:0] m_bid_i, input wire [1:0] m_bresp_i,
    output wire m_arvalid_o, input wire m_arready_i,
    output wire [ADDR_WIDTH-1:0] m_araddr_o, output wire [ID_WIDTH-1:0] m_arid_o,
    output wire [7:0] m_arlen_o, output wire [2:0] m_arsize_o,
    output wire [1:0] m_arburst_o, output wire m_arlock_o,
    output wire [3:0] m_arcache_o, output wire [2:0] m_arprot_o,
    output wire [3:0] m_arqos_o, output wire [3:0] m_arregion_o,
    input wire m_rvalid_i, output wire m_rready_o,
    input wire [DATA_WIDTH-1:0] m_rdata_i, input wire [ID_WIDTH-1:0] m_rid_i,
    input wire [1:0] m_rresp_i, input wire m_rlast_i,
    output wire s_idle_o, output wire m_idle_o,
    output wire [COUNT_WIDTH-1:0] s_write_outstanding_o,
    output wire [COUNT_WIDTH-1:0] s_write_data_outstanding_o,
    output wire [COUNT_WIDTH-1:0] s_read_outstanding_o,
    output wire s_write_partial_o,
    output wire [COUNT_WIDTH-1:0] m_write_outstanding_o,
    output wire [COUNT_WIDTH-1:0] m_write_data_outstanding_o,
    output wire [COUNT_WIDTH-1:0] m_read_outstanding_o,
    output wire m_write_partial_o,
    output reg s_protocol_error_o, output reg m_protocol_error_o
);
    localparam A_WIDTH = ADDR_WIDTH + ID_WIDTH + 29;
    localparam W_WIDTH = DATA_WIDTH + DATA_WIDTH/8 + 1;
    localparam B_WIDTH = ID_WIDTH + 2;
    localparam R_WIDTH = DATA_WIDTH + ID_WIDTH + 3;
    (* PAP_ASYNC_REG = 1 *) reg [1:0] s_release_q, m_release_q;
    wire s_rst_n = s_release_q[1];
    wire m_rst_n = m_release_q[1];
    assign s_active_o = s_rst_n;
    assign m_active_o = m_rst_n;
    always @(posedge s_clk_i or posedge common_rst_i)
        if (common_rst_i) s_release_q <= 2'b00;
        else s_release_q <= {s_release_q[0], 1'b1};
    always @(posedge m_clk_i or posedge common_rst_i)
        if (common_rst_i) m_release_q <= 2'b00;
        else m_release_q <= {m_release_q[0], 1'b1};

    reg [COUNT_WIDTH-1:0] s_aw_count_q, s_wlast_count_q, s_ar_count_q;
    reg [COUNT_WIDTH-1:0] m_aw_count_q, m_wlast_count_q, m_ar_count_q;
    reg s_wpartial_q, m_wpartial_q;
    wire s_aw_fire = s_awvalid_i && s_awready_o;
    wire s_w_fire = s_wvalid_i && s_wready_o;
    wire s_b_fire = s_bvalid_o && s_bready_i;
    wire s_ar_fire = s_arvalid_i && s_arready_o;
    wire s_rlast_fire = s_rvalid_o && s_rready_i && s_rlast_o;
    wire m_aw_fire = m_awvalid_o && m_awready_i;
    wire m_w_fire = m_wvalid_o && m_wready_i;
    wire m_b_fire = m_bvalid_i && m_bready_o;
    wire m_ar_fire = m_arvalid_o && m_arready_i;
    wire m_rlast_fire = m_rvalid_i && m_rready_o && m_rlast_i;
    wire aw_fifo_ready, w_fifo_ready, ar_fifo_ready;
    wire aw_empty_m, w_empty_m, ar_empty_m;
    wire b_empty_s, r_empty_s;
    wire [COUNT_WIDTH-1:0] w_credit_count_next =
        ((s_w_fire && s_wlast_i) && !s_b_fire) ? s_wlast_count_q+1'b1 :
        (!(s_w_fire && s_wlast_i) && s_b_fire) ? s_wlast_count_q-1'b1 : s_wlast_count_q;
    (* syn_preserve=1 *) reg w_open_q;
    always @(posedge s_clk_i or negedge s_rst_n)
        if (!s_rst_n) w_open_q <= (0 < MAX_OUTSTANDING);
        else w_open_q <= (s_w_fire ? !s_wlast_i : s_wpartial_q) || (w_credit_count_next < MAX_OUTSTANDING);

    wire aw_credit = (s_aw_count_q < MAX_OUTSTANDING) || s_b_fire;
    wire w_credit = w_open_q || s_b_fire;
    wire ar_credit = (s_ar_count_q < MAX_OUTSTANDING) || s_rlast_fire;
    assign s_awready_o = aw_fifo_ready && aw_credit;
    assign s_wready_o = w_fifo_ready && w_credit;
    assign s_arready_o = ar_fifo_ready && ar_credit;

    axi_cdc_channel #(.WIDTH(A_WIDTH), .FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH)) u_aw (
        .wr_clk_i(s_clk_i), .wr_rst_n_i(s_rst_n),
        .wr_valid_i(s_awvalid_i && aw_credit), .wr_ready_o(aw_fifo_ready),
        .wr_payload_i({s_awaddr_i, s_awid_i, s_awlen_i, s_awsize_i,
                       s_awburst_i, s_awlock_i, s_awcache_i, s_awprot_i,
                       s_awqos_i, s_awregion_i}),
        .rd_clk_i(m_clk_i), .rd_rst_n_i(m_rst_n),
        .rd_valid_o(m_awvalid_o), .rd_ready_i(m_awready_i),
        .rd_payload_o({m_awaddr_o, m_awid_o, m_awlen_o, m_awsize_o,
                       m_awburst_o, m_awlock_o, m_awcache_o, m_awprot_o,
                       m_awqos_o, m_awregion_o}), .rd_empty_o(aw_empty_m)
    );
    axi_cdc_channel #(.WIDTH(W_WIDTH), .FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH)) u_w (
        .wr_clk_i(s_clk_i), .wr_rst_n_i(s_rst_n),
        .wr_valid_i(s_wvalid_i && w_credit), .wr_ready_o(w_fifo_ready),
        .wr_payload_i({s_wdata_i, s_wstrb_i, s_wlast_i}),
        .rd_clk_i(m_clk_i), .rd_rst_n_i(m_rst_n),
        .rd_valid_o(m_wvalid_o), .rd_ready_i(m_wready_i),
        .rd_payload_o({m_wdata_o, m_wstrb_o, m_wlast_o}), .rd_empty_o(w_empty_m)
    );
    axi_cdc_channel #(.WIDTH(A_WIDTH), .FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH)) u_ar (
        .wr_clk_i(s_clk_i), .wr_rst_n_i(s_rst_n),
        .wr_valid_i(s_arvalid_i && ar_credit), .wr_ready_o(ar_fifo_ready),
        .wr_payload_i({s_araddr_i, s_arid_i, s_arlen_i, s_arsize_i,
                       s_arburst_i, s_arlock_i, s_arcache_i, s_arprot_i,
                       s_arqos_i, s_arregion_i}),
        .rd_clk_i(m_clk_i), .rd_rst_n_i(m_rst_n),
        .rd_valid_o(m_arvalid_o), .rd_ready_i(m_arready_i),
        .rd_payload_o({m_araddr_o, m_arid_o, m_arlen_o, m_arsize_o,
                       m_arburst_o, m_arlock_o, m_arcache_o, m_arprot_o,
                       m_arqos_o, m_arregion_o}), .rd_empty_o(ar_empty_m)
    );
    axi_cdc_channel #(.WIDTH(B_WIDTH), .FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH)) u_b (
        .wr_clk_i(m_clk_i), .wr_rst_n_i(m_rst_n),
        .wr_valid_i(m_bvalid_i), .wr_ready_o(m_bready_o),
        .wr_payload_i({m_bid_i, m_bresp_i}),
        .rd_clk_i(s_clk_i), .rd_rst_n_i(s_rst_n),
        .rd_valid_o(s_bvalid_o), .rd_ready_i(s_bready_i),
        .rd_payload_o({s_bid_o, s_bresp_o}), .rd_empty_o(b_empty_s)
    );
    p125_ddr_cdc_channel #(.WIDTH(R_WIDTH), .FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH)) u_r (
        .wr_clk_i(m_clk_i), .wr_rst_n_i(m_rst_n),
        .wr_valid_i(m_rvalid_i), .wr_ready_o(m_rready_o),
        .wr_payload_i({m_rdata_i, m_rid_i, m_rresp_i, m_rlast_i}),
        .rd_clk_i(s_clk_i), .rd_rst_n_i(s_rst_n),
        .rd_valid_o(s_rvalid_o), .rd_ready_i(s_rready_i),
        .rd_payload_o({s_rdata_o, s_rid_o, s_rresp_o, s_rlast_o}),
        .rd_empty_o(r_empty_s)
    );

    // AW and completed W bursts are counted separately so W-before-AW and an
    // accepted partial W burst cannot be mistaken for an idle/drained bridge.
    always @(posedge s_clk_i or negedge s_rst_n) begin
        if (!s_rst_n) begin
            s_aw_count_q <= 0; s_wlast_count_q <= 0; s_ar_count_q <= 0;
            s_wpartial_q <= 1'b0; s_protocol_error_o <= 1'b0;
        end else begin
            case ({s_aw_fire, s_b_fire})
            2'b10: s_aw_count_q <= s_aw_count_q + 1'b1;
            2'b01: s_aw_count_q <= s_aw_count_q - 1'b1;
            default: ;
            endcase
            case ({s_w_fire && s_wlast_i, s_b_fire})
            2'b10: s_wlast_count_q <= s_wlast_count_q + 1'b1;
            2'b01: s_wlast_count_q <= s_wlast_count_q - 1'b1;
            default: ;
            endcase
            case ({s_ar_fire, s_rlast_fire})
            2'b10: s_ar_count_q <= s_ar_count_q + 1'b1;
            2'b01: s_ar_count_q <= s_ar_count_q - 1'b1;
            default: ;
            endcase
            if (s_w_fire) s_wpartial_q <= !s_wlast_i;
            if ((s_b_fire && ((s_aw_count_q == 0 && !s_aw_fire) ||
                             (s_wlast_count_q == 0 && !(s_w_fire && s_wlast_i)))) ||
                (s_rlast_fire && s_ar_count_q == 0 && !s_ar_fire))
                s_protocol_error_o <= 1'b1;
        end
    end
    always @(posedge m_clk_i or negedge m_rst_n) begin
        if (!m_rst_n) begin
            m_aw_count_q <= 0; m_wlast_count_q <= 0; m_ar_count_q <= 0;
            m_wpartial_q <= 1'b0; m_protocol_error_o <= 1'b0;
        end else begin
            case ({m_aw_fire, m_b_fire})
            2'b10: m_aw_count_q <= m_aw_count_q + 1'b1;
            2'b01: m_aw_count_q <= m_aw_count_q - 1'b1;
            default: ;
            endcase
            case ({m_w_fire && m_wlast_o, m_b_fire})
            2'b10: m_wlast_count_q <= m_wlast_count_q + 1'b1;
            2'b01: m_wlast_count_q <= m_wlast_count_q - 1'b1;
            default: ;
            endcase
            case ({m_ar_fire, m_rlast_fire})
            2'b10: m_ar_count_q <= m_ar_count_q + 1'b1;
            2'b01: m_ar_count_q <= m_ar_count_q - 1'b1;
            default: ;
            endcase
            if (m_w_fire) m_wpartial_q <= !m_wlast_o;
            if ((m_b_fire && ((m_aw_count_q == 0 && !m_aw_fire) ||
                             (m_wlast_count_q == 0 && !(m_w_fire && m_wlast_o)))) ||
                (m_rlast_fire && m_ar_count_q == 0 && !m_ar_fire))
                m_protocol_error_o <= 1'b1;
        end
    end
    assign s_write_outstanding_o = s_aw_count_q;
    assign s_write_data_outstanding_o = s_wlast_count_q;
    assign s_read_outstanding_o = s_ar_count_q;
    assign s_write_partial_o = s_wpartial_q;
    assign m_write_outstanding_o = m_aw_count_q;
    assign m_write_data_outstanding_o = m_wlast_count_q;
    assign m_read_outstanding_o = m_ar_count_q;
    assign m_write_partial_o = m_wpartial_q;
    assign s_idle_o = s_rst_n && !s_protocol_error_o &&
                      s_aw_count_q == 0 && s_wlast_count_q == 0 &&
                      s_ar_count_q == 0 && !s_wpartial_q &&
                      !s_awvalid_i && !s_wvalid_i && !s_arvalid_i &&
                      b_empty_s && r_empty_s;
    // Register the multi-signal source idle reduction before its CDC. This
    // prevents decode glitches from being sampled as a remote idle indication.
    reg s_idle_to_m_q;
    always @(posedge s_clk_i or negedge s_rst_n)
        if (!s_rst_n) s_idle_to_m_q <= 1'b0;
        else s_idle_to_m_q <= s_idle_o;
    (* PAP_ASYNC_REG = 1 *) reg s_idle_meta_q, s_idle_sync_q;
    always @(posedge m_clk_i or negedge m_rst_n) begin
        if (!m_rst_n) begin s_idle_meta_q <= 1'b0; s_idle_sync_q <= 1'b0; end
        else begin s_idle_meta_q <= s_idle_to_m_q; s_idle_sync_q <= s_idle_meta_q; end
    end
    // m_idle includes source-accounted transactions hidden in channel FIFOs.
    // It has one source plus two destination clocks of observation delay.
    // Before HALT,
    // stop new submissions and acknowledge source halt; do not sample m_idle
    // alone at an arbitrary instant while the source is still issuing traffic.
    assign m_idle_o = m_rst_n && !m_protocol_error_o && s_idle_sync_q &&
                      m_aw_count_q == 0 && m_wlast_count_q == 0 &&
                      m_ar_count_q == 0 && !m_wpartial_q &&
                      aw_empty_m && w_empty_m && ar_empty_m &&
                      !m_bvalid_i && !m_rvalid_i;
endmodule
