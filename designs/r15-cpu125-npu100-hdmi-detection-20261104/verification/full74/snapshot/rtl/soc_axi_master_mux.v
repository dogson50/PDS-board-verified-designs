// SPDX-License-Identifier: BSD-3-Clause
// CPU D-port AXI4 one-to-two transaction router.
//
// The decoder in soc_interconnect supplies the target and legality for AW/AR.
// This module latches one complete CPU request before forwarding it to either
// storage or MMIO.  A single state machine owns all channels, so responses
// are never ORed from unrelated slaves.  Address buffering also keeps a
// downstream VALID and its payload stable while READY is low.
module soc_axi_master_mux (
    input wire clk_i, input wire rst_i,
    input wire cpu_awvalid_i, output wire cpu_awready_o,
    input wire [31:0] cpu_awaddr_i, input wire [3:0] cpu_awid_i,
    input wire [7:0] cpu_awlen_i, input wire [2:0] cpu_awsize_i,
    input wire [1:0] cpu_awburst_i, input wire cpu_awlock_i,
    input wire [3:0] cpu_awcache_i, input wire [2:0] cpu_awprot_i,
    input wire [3:0] cpu_awqos_i, input wire [3:0] cpu_awregion_i,
    input wire cpu_wvalid_i, output wire cpu_wready_o,
    input wire [31:0] cpu_wdata_i, input wire [3:0] cpu_wstrb_i,
    input wire cpu_wlast_i, output wire cpu_bvalid_o,
    input wire cpu_bready_i, output wire [1:0] cpu_bresp_o,
    output wire [3:0] cpu_bid_o,
    input wire cpu_arvalid_i, output wire cpu_arready_o,
    input wire [31:0] cpu_araddr_i, input wire [3:0] cpu_arid_i,
    input wire [7:0] cpu_arlen_i, input wire [2:0] cpu_arsize_i,
    input wire [1:0] cpu_arburst_i, input wire cpu_arlock_i,
    input wire [3:0] cpu_arcache_i, input wire [2:0] cpu_arprot_i,
    input wire [3:0] cpu_arqos_i, input wire [3:0] cpu_arregion_i,
    output wire cpu_rvalid_o, input wire cpu_rready_i,
    output wire [31:0] cpu_rdata_o, output wire [1:0] cpu_rresp_o,
    output wire [3:0] cpu_rid_o, output wire cpu_rlast_o,
    input wire [1:0] aw_target_i, input wire aw_legal_i,
    input wire [1:0] ar_target_i, input wire ar_legal_i,

    output wire storage_awvalid_o, input wire storage_awready_i,
    output wire [31:0] storage_awaddr_o, output wire [3:0] storage_awid_o,
    output wire [7:0] storage_awlen_o, output wire [2:0] storage_awsize_o,
    output wire [1:0] storage_awburst_o, output wire storage_awlock_o,
    output wire [3:0] storage_awcache_o, output wire [2:0] storage_awprot_o,
    output wire [3:0] storage_awqos_o, output wire [3:0] storage_awregion_o,
    output wire storage_wvalid_o, input wire storage_wready_i,
    output wire [31:0] storage_wdata_o, output wire [3:0] storage_wstrb_o,
    output wire storage_wlast_o, input wire storage_bvalid_i,
    output wire storage_bready_o, input wire [1:0] storage_bresp_i,
    input wire [3:0] storage_bid_i,
    output wire storage_arvalid_o, input wire storage_arready_i,
    output wire [31:0] storage_araddr_o, output wire [3:0] storage_arid_o,
    output wire [7:0] storage_arlen_o, output wire [2:0] storage_arsize_o,
    output wire [1:0] storage_arburst_o, output wire storage_arlock_o,
    output wire [3:0] storage_arcache_o, output wire [2:0] storage_arprot_o,
    output wire [3:0] storage_arqos_o, output wire [3:0] storage_arregion_o,
    input wire storage_rvalid_i, output wire storage_rready_o,
    input wire [31:0] storage_rdata_i, input wire [1:0] storage_rresp_i,
    input wire [3:0] storage_rid_i, input wire storage_rlast_i,

    output wire periph_awvalid_o, input wire periph_awready_i,
    output wire [31:0] periph_awaddr_o, output wire [3:0] periph_awid_o,
    output wire [7:0] periph_awlen_o, output wire [2:0] periph_awsize_o,
    output wire [1:0] periph_awburst_o, output wire periph_awlock_o,
    output wire [3:0] periph_awcache_o, output wire [2:0] periph_awprot_o,
    output wire [3:0] periph_awqos_o, output wire [3:0] periph_awregion_o,
    output wire periph_wvalid_o, input wire periph_wready_i,
    output wire [31:0] periph_wdata_o, output wire [3:0] periph_wstrb_o,
    output wire periph_wlast_o, input wire periph_bvalid_i,
    output wire periph_bready_o, input wire [1:0] periph_bresp_i,
    input wire [3:0] periph_bid_i,
    output wire periph_arvalid_o, input wire periph_arready_i,
    output wire [31:0] periph_araddr_o, output wire [3:0] periph_arid_o,
    output wire [7:0] periph_arlen_o, output wire [2:0] periph_arsize_o,
    output wire [1:0] periph_arburst_o, output wire periph_arlock_o,
    output wire [3:0] periph_arcache_o, output wire [2:0] periph_arprot_o,
    output wire [3:0] periph_arqos_o, output wire [3:0] periph_arregion_o,
    input wire periph_rvalid_i, output wire periph_rready_o,
    input wire [31:0] periph_rdata_i, input wire [1:0] periph_rresp_i,
    input wire [3:0] periph_rid_i, input wire periph_rlast_i
);
    localparam [3:0] ST_IDLE=4'd0, ST_W_ADDR=4'd1, ST_W_DATA=4'd2,
                     ST_W_RESP=4'd3, ST_R_ADDR=4'd4, ST_R_DATA=4'd5,
                     ST_ERR_W=4'd6, ST_ERR_B=4'd7, ST_ERR_R=4'd8;
    localparam [1:0] TARGET_MMIO=2'd2;
    localparam [1:0] RESP_DECERR=2'b11;
    (* syn_preserve=1 *) reg storage_awvalid_q,periph_awvalid_q,storage_arvalid_q,periph_arvalid_q;
    reg [3:0] state_q;
    reg  target_periph_q, error_q;
    reg [3:0] id_q;
    reg [7:0] len_q, beat_q;
    reg [31:0] request_addr_q;
    reg [7:0] request_len_q;
    reg [2:0] request_size_q;
    reg [1:0] request_burst_q;
    reg  request_lock_q;
    reg [3:0] request_cache_q, request_qos_q, request_region_q;
    reg [2:0] request_prot_q;

    wire aw_hs=cpu_awvalid_i && cpu_awready_o;
    wire ar_hs=cpu_arvalid_i && cpu_arready_o;
    wire w_hs=cpu_wvalid_i && cpu_wready_o;
    wire b_hs=cpu_bvalid_o && cpu_bready_i;
    wire r_hs=cpu_rvalid_o && cpu_rready_i;
    wire down_bvalid=target_periph_q ? periph_bvalid_i : storage_bvalid_i;
    wire [1:0] down_bresp=target_periph_q ? periph_bresp_i : storage_bresp_i;
    wire [3:0] down_bid=target_periph_q ? periph_bid_i : storage_bid_i;
    wire down_rvalid=target_periph_q ? periph_rvalid_i : storage_rvalid_i;
    wire [31:0] down_rdata=target_periph_q ? periph_rdata_i : storage_rdata_i;
    wire [1:0] down_rresp=target_periph_q ? periph_rresp_i : storage_rresp_i;
    wire [3:0] down_rid=target_periph_q ? periph_rid_i : storage_rid_i;
    wire down_rlast=target_periph_q ? periph_rlast_i : storage_rlast_i;

    // The address channels are accepted into the state registers regardless
    // of downstream READY.  AW priority prevents simultaneous AW/AR loss.
    assign cpu_awready_o=(state_q==ST_IDLE);
    assign cpu_arready_o=(state_q==ST_IDLE) && !cpu_awvalid_i;

    assign storage_awvalid_o=storage_awvalid_q;
    assign periph_awvalid_o=periph_awvalid_q;
    assign storage_awaddr_o=request_addr_q; assign storage_awid_o=id_q;
    assign storage_awlen_o=request_len_q; assign storage_awsize_o=request_size_q;
    assign storage_awburst_o=request_burst_q; assign storage_awlock_o=request_lock_q;
    assign storage_awcache_o=request_cache_q; assign storage_awprot_o=request_prot_q;
    assign storage_awqos_o=request_qos_q; assign storage_awregion_o=request_region_q;
    assign periph_awaddr_o=request_addr_q; assign periph_awid_o=id_q;
    assign periph_awlen_o=request_len_q; assign periph_awsize_o=request_size_q;
    assign periph_awburst_o=request_burst_q; assign periph_awlock_o=request_lock_q;
    assign periph_awcache_o=request_cache_q; assign periph_awprot_o=request_prot_q;
    assign periph_awqos_o=request_qos_q; assign periph_awregion_o=request_region_q;

    assign cpu_wready_o=(state_q==ST_ERR_W)?1'b1:
        ((state_q==ST_W_DATA) ? (target_periph_q?periph_wready_i:storage_wready_i):1'b0);
    assign storage_wvalid_o=(state_q==ST_W_DATA)&&!target_periph_q&&cpu_wvalid_i;
    assign periph_wvalid_o=(state_q==ST_W_DATA)&&target_periph_q&&cpu_wvalid_i;
    assign storage_wdata_o=cpu_wdata_i; assign storage_wstrb_o=cpu_wstrb_i;
    assign storage_wlast_o=cpu_wlast_i; assign periph_wdata_o=cpu_wdata_i;
    assign periph_wstrb_o=cpu_wstrb_i; assign periph_wlast_o=cpu_wlast_i;

    assign cpu_bvalid_o=(state_q==ST_ERR_B)?1'b1:
                        ((state_q==ST_W_RESP)&&down_bvalid);
    assign cpu_bresp_o=(state_q==ST_ERR_B)?RESP_DECERR:
                       (target_periph_q ? ((periph_bid_i==id_q)?periph_bresp_i:RESP_DECERR) :
                        ((storage_bid_i==id_q)?storage_bresp_i:RESP_DECERR));
    assign cpu_bid_o=(state_q==ST_ERR_B)?id_q:down_bid;
    assign storage_bready_o=(state_q==ST_W_RESP)&&!target_periph_q&&cpu_bready_i;
    assign periph_bready_o=(state_q==ST_W_RESP)&&target_periph_q&&cpu_bready_i;

    assign storage_arvalid_o=storage_arvalid_q;
    assign periph_arvalid_o=periph_arvalid_q;
    assign storage_araddr_o=request_addr_q; assign storage_arid_o=id_q;
    assign storage_arlen_o=request_len_q; assign storage_arsize_o=request_size_q;
    assign storage_arburst_o=request_burst_q; assign storage_arlock_o=request_lock_q;
    assign storage_arcache_o=request_cache_q; assign storage_arprot_o=request_prot_q;
    assign storage_arqos_o=request_qos_q; assign storage_arregion_o=request_region_q;
    assign periph_araddr_o=request_addr_q; assign periph_arid_o=id_q;
    assign periph_arlen_o=request_len_q; assign periph_arsize_o=request_size_q;
    assign periph_arburst_o=request_burst_q; assign periph_arlock_o=request_lock_q;
    assign periph_arcache_o=request_cache_q; assign periph_arprot_o=request_prot_q;
    assign periph_arqos_o=request_qos_q; assign periph_arregion_o=request_region_q;

    // For a legal downstream read, RLAST is authoritative and is forwarded
    // unchanged.  A missing/early RLAST is a slave protocol fault; it cannot
    // unlock the router until a real RLAST handshake occurs.
    assign cpu_rvalid_o=(state_q==ST_ERR_R)?1'b1:
                        ((state_q==ST_R_DATA)&&down_rvalid);
    assign cpu_rdata_o=(state_q==ST_ERR_R)?32'b0:down_rdata;
    assign cpu_rresp_o=(state_q==ST_ERR_R)?RESP_DECERR:
                       ((down_rid==id_q)?down_rresp:RESP_DECERR);
    assign cpu_rid_o=(state_q==ST_ERR_R)?id_q:down_rid;
    assign cpu_rlast_o=(state_q==ST_ERR_R)?(beat_q==len_q):down_rlast;
    assign storage_rready_o=(state_q==ST_R_DATA)&&!target_periph_q&&cpu_rready_i;
    assign periph_rready_o=(state_q==ST_R_DATA)&&target_periph_q&&cpu_rready_i;

    // Address grants retain the original acceptance/handshake edges.
    always @(posedge clk_i or posedge rst_i) begin
        if(rst_i)begin storage_awvalid_q<=0;periph_awvalid_q<=0;storage_arvalid_q<=0;periph_arvalid_q<=0; end
        else begin
            storage_awvalid_q<=((state_q==ST_IDLE)&&aw_hs&&aw_legal_i&&!(aw_target_i==TARGET_MMIO))||(storage_awvalid_q&&!storage_awready_i);
            periph_awvalid_q<=((state_q==ST_IDLE)&&aw_hs&&aw_legal_i&&(aw_target_i==TARGET_MMIO))||(periph_awvalid_q&&!periph_awready_i);
            storage_arvalid_q<=((state_q==ST_IDLE)&&ar_hs&&ar_legal_i&&!(ar_target_i==TARGET_MMIO))||(storage_arvalid_q&&!storage_arready_i);
            periph_arvalid_q<=((state_q==ST_IDLE)&&ar_hs&&ar_legal_i&&(ar_target_i==TARGET_MMIO))||(periph_arvalid_q&&!periph_arready_i);
        end
    end
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q<=ST_IDLE; target_periph_q<=0; error_q<=0; id_q<=0;
            len_q<=0; beat_q<=0; request_addr_q<=0; 
            request_len_q<=0;  request_size_q<=0; 
            request_burst_q<=0;  request_lock_q<=0; 
            request_cache_q<=0; request_prot_q<=0; request_qos_q<=0; request_region_q<=0;
               
        end else begin
            case (state_q)
                ST_IDLE: begin
                    if (aw_hs) begin
                        target_periph_q<=aw_legal_i&&(aw_target_i==TARGET_MMIO);
                        error_q<=!aw_legal_i; id_q<=cpu_awid_i; len_q<=cpu_awlen_i; beat_q<=0;
                        request_addr_q<=cpu_awaddr_i; request_len_q<=cpu_awlen_i; request_size_q<=cpu_awsize_i;
                        request_burst_q<=cpu_awburst_i; request_lock_q<=cpu_awlock_i; request_cache_q<=cpu_awcache_i;
                        request_prot_q<=cpu_awprot_i; request_qos_q<=cpu_awqos_i; request_region_q<=cpu_awregion_i;
                        state_q<=aw_legal_i?ST_W_ADDR:ST_ERR_W;
                    end else if (ar_hs) begin
                        target_periph_q<=ar_legal_i&&(ar_target_i==TARGET_MMIO);
                        error_q<=!ar_legal_i; id_q<=cpu_arid_i; len_q<=cpu_arlen_i; beat_q<=0;
                        request_addr_q<=cpu_araddr_i; request_len_q<=cpu_arlen_i; request_size_q<=cpu_arsize_i;
                        request_burst_q<=cpu_arburst_i; request_lock_q<=cpu_arlock_i; request_cache_q<=cpu_arcache_i;
                        request_prot_q<=cpu_arprot_i; request_qos_q<=cpu_arqos_i; request_region_q<=cpu_arregion_i;
                        state_q<=ar_legal_i?ST_R_ADDR:ST_ERR_R;
                    end
                end
                ST_W_ADDR: if ((!target_periph_q&&storage_awready_i)||(target_periph_q&&periph_awready_i)) state_q<=ST_W_DATA;
                ST_W_DATA: if (w_hs) begin
                    if (cpu_wlast_i||(beat_q==len_q)) state_q<=ST_W_RESP;
                    else beat_q<=beat_q+1'b1;
                end
                ST_W_RESP: if (b_hs) state_q<=ST_IDLE;
                ST_R_ADDR: if ((!target_periph_q&&storage_arready_i)||(target_periph_q&&periph_arready_i)) state_q<=ST_R_DATA;
                ST_R_DATA: if (r_hs) begin
                    if (down_rlast) state_q<=ST_IDLE;
                    else beat_q<=beat_q+1'b1;
                end
                ST_ERR_W: if (w_hs) begin
                    if (cpu_wlast_i||(beat_q==len_q)) state_q<=ST_ERR_B;
                    else beat_q<=beat_q+1'b1;
                end
                ST_ERR_B: if (b_hs) state_q<=ST_IDLE;
                ST_ERR_R: if (r_hs) begin
                    if (beat_q==len_q) state_q<=ST_IDLE;
                    else beat_q<=beat_q+1'b1;
                end
                default: state_q<=ST_IDLE;
            endcase
        end
    end
endmodule
