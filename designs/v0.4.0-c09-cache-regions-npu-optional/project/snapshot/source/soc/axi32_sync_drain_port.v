// SPDX-License-Identifier: BSD-3-Clause
// Same-clock AXI pass-through plus reset-safe accepted-transaction accounting.
module axi32_sync_drain_port #(
    parameter REGISTER_READ_RESP = 0,
    parameter REGISTER_WRITE_RESP = 0,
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
    // Both endpoints MUST use the same physical clock. Default mode has
    // no payload storage or latency; REGISTER_READ_RESP=1 adds one R stage.
    reg [1:0] release_q;
    wire active=release_q[1];
    always @(posedge s_clk_i or posedge common_rst_i)
        if(common_rst_i) release_q<=0;
        else release_q<={release_q[0],1'b1};
    assign s_active_o=active;
    assign m_active_o=active;
    assign m_awvalid_o=s_awvalid_i && active;
    assign s_awready_o=m_awready_i && active;
    assign m_awaddr_o=s_awaddr_i;
    assign m_awid_o=s_awid_i;
    assign m_awlen_o=s_awlen_i;
    assign m_awsize_o=s_awsize_i;
    assign m_awburst_o=s_awburst_i;
    assign m_awlock_o=s_awlock_i;
    assign m_awcache_o=s_awcache_i;
    assign m_awprot_o=s_awprot_i;
    assign m_awqos_o=s_awqos_i;
    assign m_awregion_o=s_awregion_i;
    assign m_wvalid_o=s_wvalid_i && active;
    assign s_wready_o=m_wready_i && active;
    assign m_wdata_o=s_wdata_i;
    assign m_wstrb_o=s_wstrb_i;
    assign m_wlast_o=s_wlast_i;
    assign m_arvalid_o=s_arvalid_i && active;
    assign s_arready_o=m_arready_i && active;
    assign m_araddr_o=s_araddr_i;
    assign m_arid_o=s_arid_i;
    assign m_arlen_o=s_arlen_i;
    assign m_arsize_o=s_arsize_i;
    assign m_arburst_o=s_arburst_i;
    assign m_arlock_o=s_arlock_i;
    assign m_arcache_o=s_arcache_i;
    assign m_arprot_o=s_arprot_i;
    assign m_arqos_o=s_arqos_i;
    assign m_arregion_o=s_arregion_i;
    // Optional same-clock B response stage. Transaction accounting ends
    // only when the CPU/cache accepts B; a queued B still prevents HALT reset.
    generate if (REGISTER_WRITE_RESP == 0) begin : g_b_direct
        assign s_bvalid_o=m_bvalid_i && active;
        assign m_bready_o=s_bready_i && active;
        assign s_bid_o=m_bid_i;
        assign s_bresp_o=m_bresp_i;
    end else begin : g_b_registered
        localparam B_WIDTH = ID_WIDTH + 2;
        reg bvalid_q;
        reg [B_WIDTH-1:0] payload_q;
        wire can_accept = !bvalid_q || s_bready_i;
        assign m_bready_o=active && can_accept;
        assign s_bvalid_o=active && bvalid_q;
        assign {s_bid_o,s_bresp_o}=payload_q;
        always @(posedge s_clk_i or posedge common_rst_i) begin
            if(common_rst_i) begin
                bvalid_q<=1'b0;
                payload_q<={B_WIDTH{1'b0}};
            end else if(!active) begin
                bvalid_q<=1'b0;
            end else if(can_accept) begin
                bvalid_q<=m_bvalid_i;
                if(m_bvalid_i) payload_q<={m_bid_i,m_bresp_i};
            end
        end
    end endgenerate
    // Optional one-stage same-clock elastic R response. A filled stage can
    // be consumed and replaced on the same edge, retaining one beat/clock.
    // Only common board reset discards it; CPU-only HALT cannot clear data.
    generate if (REGISTER_READ_RESP == 0) begin : g_r_direct
        assign s_rvalid_o=m_rvalid_i && active;
        assign m_rready_o=s_rready_i && active;
        assign s_rdata_o=m_rdata_i;
        assign s_rid_o=m_rid_i;
        assign s_rresp_o=m_rresp_i;
        assign s_rlast_o=m_rlast_i;
    end else begin : g_r_registered
        localparam R_WIDTH = DATA_WIDTH + ID_WIDTH + 3;
        reg rvalid_q;
        reg [R_WIDTH-1:0] payload_q;
        wire can_accept = !rvalid_q || s_rready_i;
        assign m_rready_o=active && can_accept;
        assign s_rvalid_o=active && rvalid_q;
        assign {s_rdata_o,s_rid_o,s_rresp_o,s_rlast_o}=payload_q;
        always @(posedge s_clk_i or posedge common_rst_i) begin
            if(common_rst_i) begin
                rvalid_q<=1'b0;
                payload_q<={R_WIDTH{1'b0}};
            end else if(!active) begin
                rvalid_q<=1'b0;
            end else if(can_accept) begin
                rvalid_q<=m_rvalid_i;
                if(m_rvalid_i) payload_q<={m_rdata_i,m_rid_i,m_rresp_i,m_rlast_i};
            end
        end
    end endgenerate
    reg [COUNT_WIDTH-1:0] aw_count_q,wlast_count_q,ar_count_q;
    reg wpartial_q;
    wire aw_fire=s_awvalid_i && s_awready_o;
    wire w_fire=s_wvalid_i && s_wready_o;
    wire b_fire=s_bvalid_o && s_bready_i;
    wire ar_fire=s_arvalid_i && s_arready_o;
    wire rlast_fire=s_rvalid_o && s_rready_i && s_rlast_o;
    // Count accepted AW, completed W bursts, and read bursts independently.
    // AW/W may arrive in either order; a partial W burst also prevents reset.
    // CPU/cache-only reset is deliberately NOT an input: only common board
    // reset can discard these histories. B/R are never gated by HALT.
    always @(posedge s_clk_i or posedge common_rst_i) begin
        if(common_rst_i) begin
            aw_count_q<=0;wlast_count_q<=0;ar_count_q<=0;wpartial_q<=0;
            s_protocol_error_o<=0;m_protocol_error_o<=0;
        end else if(active) begin
            case({aw_fire,b_fire})
                2'b10:aw_count_q<=aw_count_q+1'b1;
                2'b01:aw_count_q<=aw_count_q-1'b1;
                default:;
            endcase
            case({w_fire && s_wlast_i,b_fire})
                2'b10:wlast_count_q<=wlast_count_q+1'b1;
                2'b01:wlast_count_q<=wlast_count_q-1'b1;
                default:;
            endcase
            case({ar_fire,rlast_fire})
                2'b10:ar_count_q<=ar_count_q+1'b1;
                2'b01:ar_count_q<=ar_count_q-1'b1;
                default:;
            endcase
            if(w_fire)wpartial_q<=!s_wlast_i;
            if((b_fire && ((aw_count_q==0 && !aw_fire) ||
                          (wlast_count_q==0 && !(w_fire && s_wlast_i)))) ||
               (rlast_fire && ar_count_q==0 && !ar_fire) ||
               (aw_fire && !b_fire && (&aw_count_q)) ||
               (w_fire && s_wlast_i && !b_fire && (&wlast_count_q)) ||
               (ar_fire && !rlast_fire && (&ar_count_q))) begin
                s_protocol_error_o<=1;m_protocol_error_o<=1;
            end
        end
    end
    assign s_write_outstanding_o=aw_count_q;
    assign s_write_data_outstanding_o=wlast_count_q;
    assign s_read_outstanding_o=ar_count_q;
    assign s_write_partial_o=wpartial_q;
    // In this same-clock port m_* pending counts conservatively alias s_*:
    // retained B/R stages remain pending until CPU/cache consumption. Backend
    // acceptance alone never releases either idle output during HALT.
    assign m_write_outstanding_o=aw_count_q;
    assign m_write_data_outstanding_o=wlast_count_q;
    assign m_read_outstanding_o=ar_count_q;
    assign m_write_partial_o=wpartial_q;
    // Include offers and responses as well as counts. Empty visible request
    // wires alone cannot establish idle after AW/AR has already been accepted.
    assign s_idle_o=active && !s_protocol_error_o &&
        aw_count_q==0 && wlast_count_q==0 && ar_count_q==0 && !wpartial_q &&
        !s_awvalid_i && !s_wvalid_i && !s_arvalid_i && !m_bvalid_i && !m_rvalid_i && !s_rvalid_o && !s_bvalid_o;
    assign m_idle_o=s_idle_o;
endmodule
