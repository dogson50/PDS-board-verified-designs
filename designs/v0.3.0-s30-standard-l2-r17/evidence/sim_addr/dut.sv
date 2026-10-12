module addr_dut(input [3:0] state_q,input enter_eviction_r,input [31:0] mem_addr_i,mem_addr_m_q,input [10:0] data_write_addr_q,input [7:0] flush_addr_q,output reg [10:0] data_addr_x_r,data_addr_m_r);
localparam CACHE_DATA_ADDR_W=11,DCACHE_LINE_SIZE_W=5;
`define DCACHE_TAG_REQ_RNG 12:5
localparam STATE_W           = 4;
localparam STATE_RESET       = 4'd0;
localparam STATE_FLUSH_ADDR  = 4'd1;
localparam STATE_FLUSH       = 4'd2;
localparam STATE_LOOKUP      = 4'd3;
localparam STATE_READ        = 4'd4;
localparam STATE_WRITE       = 4'd5;
localparam STATE_REFILL      = 4'd6;
localparam STATE_EVICT       = 4'd7;
localparam STATE_EVICT_WAIT  = 4'd8;
localparam STATE_INVALIDATE  = 4'd9;
localparam STATE_WRITEBACK   = 4'd10;
// R16: resolve state-only address choices before the late eviction decision.
// Both candidates retain the original refill/evict and sweep priority.
reg [CACHE_DATA_ADDR_W-1:0] data_normal_x_r, data_normal_m_r;
reg [CACHE_DATA_ADDR_W-1:0] data_evict_x_r, data_evict_m_r;
wire [CACHE_DATA_ADDR_W-1:0] data_normal_x_w /* synthesis syn_keep=1 */ = data_normal_x_r;
wire [CACHE_DATA_ADDR_W-1:0] data_normal_m_w /* synthesis syn_keep=1 */ = data_normal_m_r;
wire [CACHE_DATA_ADDR_W-1:0] data_evict_x_w /* synthesis syn_keep=1 */ = data_evict_x_r;
wire [CACHE_DATA_ADDR_W-1:0] data_evict_m_w /* synthesis syn_keep=1 */ = data_evict_m_r;
always @ *
begin
    data_normal_x_r = mem_addr_i[CACHE_DATA_ADDR_W+2-1:2];
    data_normal_m_r = mem_addr_m_q[CACHE_DATA_ADDR_W+2-1:2];
    if (state_q == STATE_READ)
        data_normal_x_r = mem_addr_m_q[CACHE_DATA_ADDR_W+2-1:2];
    data_evict_x_r = {mem_addr_m_q[`DCACHE_TAG_REQ_RNG], {(DCACHE_LINE_SIZE_W-2){1'b0}}};
    data_evict_m_r = data_evict_x_r;
    if (state_q == STATE_REFILL || state_q == STATE_EVICT)
    begin
        data_normal_x_r = data_write_addr_q;
        data_normal_m_r = data_write_addr_q;
        data_evict_x_r = data_write_addr_q;
        data_evict_m_r = data_write_addr_q;
    end
    else if (state_q == STATE_FLUSH || state_q == STATE_RESET)
    begin
        data_normal_x_r = {flush_addr_q, {(DCACHE_LINE_SIZE_W-2){1'b0}}};
        data_normal_m_r = data_normal_x_r;
        data_evict_x_r = data_normal_x_r;
        data_evict_m_r = data_normal_x_r;
    end
end
always @ *
begin
    // Procedural if preserves the original X/Z fall-through semantics.
    data_addr_x_r = data_normal_x_w;
    data_addr_m_r = data_normal_m_w;
    if (enter_eviction_r)
    begin
        data_addr_x_r = data_evict_x_w;
        data_addr_m_r = data_evict_m_w;
    end
end



endmodule
