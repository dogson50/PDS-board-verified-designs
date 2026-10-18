`timescale 1ns/1ps
module bbl_npu_r2_core #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 8,
    parameter integer LOCAL_DEPTH = 4,
    parameter integer COMP_DEPTH = 8,
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [127:0]         cmd_desc_i,

    output wire                 completion_valid_o,
    input  wire                 completion_ready_i,
    output wire [7:0]           completion_tag_o,
    output wire [1:0]           completion_status_o,

    // Independent 64-bit FDMA read channel (DDR -> NPU).
    output wire                 dma_rd_cmd_valid_o,
    input  wire                 dma_rd_cmd_ready_i,
    output wire [31:0]          dma_rd_cmd_addr_o,
    output wire [15:0]          dma_rd_cmd_bytes_o,
    input  wire                 dma_rd_data_valid_i,
    output wire                 dma_rd_data_ready_o,
    input  wire [63:0]          dma_rd_data_i,
    input  wire [7:0]           dma_rd_keep_i,
    input  wire                 dma_rd_last_i,

    // Independent 64-bit FDMA write channel (NPU -> DDR).
    output wire                 dma_wr_cmd_valid_o,
    input  wire                 dma_wr_cmd_ready_i,
    output wire [31:0]          dma_wr_cmd_addr_o,
    output wire [15:0]          dma_wr_cmd_bytes_o,
    output wire                 dma_wr_data_valid_o,
    input  wire                 dma_wr_data_ready_i,
    output wire [63:0]          dma_wr_data_o,
    output wire [7:0]           dma_wr_keep_o,
    output wire                 dma_wr_last_o,

    output wire                 load_busy_o,
    output wire                 compute_busy_o,
    output wire                 post_busy_o,
    output wire                 store_busy_o,
    output wire [63:0]          compute_active_cycles_o,
    output wire [BANKS-1:0]     bank_rd_busy_o,
    output wire [BANKS-1:0]     bank_wr_busy_o
);
    localparam [3:0] OP_GEMM  = 4'h1;
    localparam [3:0] OP_LOAD  = 4'h2;
    localparam [3:0] OP_POST  = 4'h3;
    localparam [3:0] OP_STORE = 4'h4;
    localparam integer LOAD_W = 67;
    localparam integer GEMM_W = 60;
    localparam integer POST_W = 41;
    localparam integer STORE_W = 67;

    function automatic [BANKS-1:0] bank_bit;
        input [BANK_W-1:0] bank;
        begin bank_bit = ({{(BANKS-1){1'b0}},1'b1} << bank); end
    endfunction

    // ------------------------------------------------------------------
    // Raw descriptor FIFO -> dispatch register -> registered validation.
    // ------------------------------------------------------------------
    wire [127:0] rawq_data_w;
    wire rawq_valid_w,rawq_pop_w;
    wire [$clog2(CMD_DEPTH+1)-1:0] rawq_count_w;
    bbl_fifo #(.WIDTH(128),.DEPTH(CMD_DEPTH)) u_raw_cmd_fifo (
        .clk(clk),.rst_n(rst_n),
        .in_valid_i(cmd_valid_i),.in_ready_o(cmd_ready_o),.in_data_i(cmd_desc_i),
        .out_valid_o(rawq_valid_w),.out_ready_i(rawq_pop_w),.out_data_o(rawq_data_w),
        .count_o(rawq_count_w)
    );

    reg dispatch_valid_r;
    reg [127:0] dispatch_desc_r;
    wire dispatch_consume_w;
    wire dispatch_load_w = rawq_valid_w && !dispatch_valid_r;
    assign rawq_pop_w = dispatch_load_w;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dispatch_valid_r <= 1'b0;
            dispatch_desc_r <= 128'b0;
        end else begin
            case ({dispatch_load_w,dispatch_consume_w})
                2'b10,2'b11: begin dispatch_valid_r <= 1'b1; dispatch_desc_r <= rawq_data_w; end
                2'b01: dispatch_valid_r <= 1'b0;
                default: dispatch_valid_r <= dispatch_valid_r;
            endcase
        end
    end

    wire [3:0] d_opcode_w = dispatch_desc_r[127:124];
    wire [BANK_W-1:0] d_src0_bank_w = dispatch_desc_r[115:113];
    wire [BANK_W-1:0] d_src1_bank_w = dispatch_desc_r[112:110];
    wire [BANK_W-1:0] d_dst_bank_w  = dispatch_desc_r[109:107];
    wire [ADDR_W-1:0] d_src0_base_w = dispatch_desc_r[106:99];
    wire [ADDR_W-1:0] d_src1_base_w = dispatch_desc_r[98:91];
    wire [ADDR_W-1:0] d_dst_base_w  = dispatch_desc_r[90:83];
    wire [4:0] d_m_w = dispatch_desc_r[82:78];
    wire [4:0] d_n_w = dispatch_desc_r[77:73];
    wire [8:0] d_k_w = dispatch_desc_r[72:64];
    wire [15:0] d_count_w = dispatch_desc_r[31:16];
    wire [8:0] d_post_rows_w = dispatch_desc_r[24:16];
    wire [16:0] d_dma_rows_w = ({1'b0,d_count_w} + 15) >> 4;
    wire [9:0] d_src0_k_end_w = {2'b0,d_src0_base_w} + d_k_w;
    wire [9:0] d_src1_k_end_w = {2'b0,d_src1_base_w} + d_k_w;
    wire [9:0] d_gemm_dst_end_w = {2'b0,d_dst_base_w} + 64;
    wire [9:0] d_load_end_w = {2'b0,d_dst_base_w} + d_dma_rows_w;
    wire [9:0] d_store_end_w = {2'b0,d_src0_base_w} + d_dma_rows_w;
    wire [9:0] d_post_src_end_w = {2'b0,d_src0_base_w} + d_post_rows_w;
    wire [9:0] d_post_dst_end_w = {2'b0,d_dst_base_w} + d_post_rows_w;

    reg dispatch_illegal_w;
    reg [BANKS-1:0] dispatch_rd_mask_w,dispatch_wr_mask_w;
    always @* begin
        dispatch_illegal_w = 1'b0;
        dispatch_rd_mask_w = {BANKS{1'b0}};
        dispatch_wr_mask_w = {BANKS{1'b0}};
        case (d_opcode_w)
            OP_GEMM: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w) | bank_bit(d_src1_bank_w);
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_src1_bank_w >= BANKS) || (d_dst_bank_w >= BANKS) ||
                    (d_src0_bank_w == d_src1_bank_w) ||
                    (d_src0_bank_w == d_dst_bank_w) ||
                    (d_src1_bank_w == d_dst_bank_w) ||
                    (d_m_w == 0) || (d_m_w > 16) ||
                    (d_n_w == 0) || (d_n_w > 16) ||
                    (d_k_w == 0) || (d_k_w > DEPTH) ||
                    (d_src0_k_end_w > DEPTH) || (d_src1_k_end_w > DEPTH) ||
                    (d_gemm_dst_end_w > DEPTH);
            end
            OP_LOAD: begin
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_illegal_w = (d_dst_bank_w >= BANKS) ||
                    (d_count_w == 0) || (d_count_w > DEPTH*16) ||
                    (d_load_end_w > DEPTH);
            end
            OP_POST: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w);
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_dst_bank_w >= BANKS) || (d_src0_bank_w == d_dst_bank_w) ||
                    (d_post_rows_w == 0) || (d_post_rows_w > DEPTH) ||
                    (d_post_src_end_w > DEPTH) || (d_post_dst_end_w > DEPTH) ||
                    (dispatch_desc_r[7:0] > 1);
            end
            OP_STORE: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_count_w == 0) || (d_count_w > DEPTH*16) ||
                    (d_store_end_w > DEPTH);
            end
            default: dispatch_illegal_w = 1'b1;
        endcase
    end

    reg validated_valid_r,validated_illegal_r;
    reg [127:0] validated_desc_r;
    reg [BANKS-1:0] validated_rd_mask_r,validated_wr_mask_r;
    wire validated_consume_w;
    wire validated_load_w = dispatch_valid_r && !validated_valid_r;
    assign dispatch_consume_w = validated_load_w;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            validated_valid_r <= 1'b0;
            validated_illegal_r <= 1'b0;
            validated_desc_r <= 128'b0;
            validated_rd_mask_r <= {BANKS{1'b0}};
            validated_wr_mask_r <= {BANKS{1'b0}};
        end else begin
            case ({validated_load_w,validated_consume_w})
                2'b10,2'b11: begin
                    validated_valid_r <= 1'b1;
                    validated_illegal_r <= dispatch_illegal_w;
                    validated_desc_r <= dispatch_desc_r;
                    validated_rd_mask_r <= dispatch_rd_mask_w;
                    validated_wr_mask_r <= dispatch_wr_mask_w;
                end
                2'b01: validated_valid_r <= 1'b0;
                default: validated_valid_r <= validated_valid_r;
            endcase
        end
    end

    wire [3:0] v_opcode_w = validated_desc_r[127:124];
    wire [7:0] v_tag_w = validated_desc_r[123:116];
    wire [BANK_W-1:0] v_src0_bank_w = validated_desc_r[115:113];
    wire [BANK_W-1:0] v_src1_bank_w = validated_desc_r[112:110];
    wire [BANK_W-1:0] v_dst_bank_w = validated_desc_r[109:107];
    wire [ADDR_W-1:0] v_src0_base_w = validated_desc_r[106:99];
    wire [ADDR_W-1:0] v_src1_base_w = validated_desc_r[98:91];
    wire [ADDR_W-1:0] v_dst_base_w = validated_desc_r[90:83];
    wire [4:0] v_m_w = validated_desc_r[82:78];
    wire [4:0] v_n_w = validated_desc_r[77:73];
    wire [8:0] v_k_w = validated_desc_r[72:64];
    wire [31:0] v_ext_addr_w = validated_desc_r[63:32];
    wire [15:0] v_count_w = validated_desc_r[31:16];
    wire [8:0] v_post_rows_w = validated_desc_r[24:16];
    wire [1:0] v_post_mode_w = validated_desc_r[1:0];

    // ------------------------------------------------------------------
    // Narrow local queues.  Reservation happens on queue insertion.
    // ------------------------------------------------------------------
    wire loadq_in_ready_w,loadq_out_valid_w,loadq_out_ready_w;
    wire [LOAD_W-1:0] loadq_out_data_w;
    wire [LOAD_W-1:0] loadq_in_data_w = {v_tag_w,v_dst_bank_w,v_dst_base_w,v_ext_addr_w,v_count_w};
    wire gemmq_in_ready_w,gemmq_out_valid_w,gemmq_out_ready_w;
    wire [GEMM_W-1:0] gemmq_out_data_w;
    wire [GEMM_W-1:0] gemmq_in_data_w = {v_tag_w,v_src0_bank_w,v_src1_bank_w,v_dst_bank_w,
        v_src0_base_w,v_src1_base_w,v_dst_base_w,v_m_w,v_n_w,v_k_w};
    wire postq_in_ready_w,postq_out_valid_w,postq_out_ready_w;
    wire [POST_W-1:0] postq_out_data_w;
    wire [POST_W-1:0] postq_in_data_w = {v_tag_w,v_src0_bank_w,v_dst_bank_w,
        v_src0_base_w,v_dst_base_w,v_post_rows_w,v_post_mode_w};
    wire storeq_in_ready_w,storeq_out_valid_w,storeq_out_ready_w;
    wire [STORE_W-1:0] storeq_out_data_w;
    wire [STORE_W-1:0] storeq_in_data_w = {v_tag_w,v_src0_bank_w,v_src0_base_w,v_ext_addr_w,v_count_w};

    wire target_queue_ready_w = (v_opcode_w == OP_LOAD)  ? loadq_in_ready_w :
                                (v_opcode_w == OP_GEMM)  ? gemmq_in_ready_w :
                                (v_opcode_w == OP_POST)  ? postq_in_ready_w :
                                (v_opcode_w == OP_STORE) ? storeq_in_ready_w : 1'b0;
    wire scoreboard_hazard_w;
    wire enqueue_fire_w = validated_valid_r && !validated_illegal_r &&
                          !scoreboard_hazard_w && target_queue_ready_w;
    wire loadq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_LOAD);
    wire gemmq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_GEMM);
    wire postq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_POST);
    wire storeq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_STORE);

    wire [$clog2(LOCAL_DEPTH+1)-1:0] loadq_count_w,gemmq_count_w,postq_count_w,storeq_count_w;
    bbl_fifo #(.WIDTH(LOAD_W),.DEPTH(LOCAL_DEPTH)) u_load_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(loadq_in_valid_w),.in_ready_o(loadq_in_ready_w),
        .in_data_i(loadq_in_data_w),.out_valid_o(loadq_out_valid_w),
        .out_ready_i(loadq_out_ready_w),.out_data_o(loadq_out_data_w),.count_o(loadq_count_w));
    bbl_fifo #(.WIDTH(GEMM_W),.DEPTH(LOCAL_DEPTH)) u_compute_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(gemmq_in_valid_w),.in_ready_o(gemmq_in_ready_w),
        .in_data_i(gemmq_in_data_w),.out_valid_o(gemmq_out_valid_w),
        .out_ready_i(gemmq_out_ready_w),.out_data_o(gemmq_out_data_w),.count_o(gemmq_count_w));
    bbl_fifo #(.WIDTH(POST_W),.DEPTH(LOCAL_DEPTH)) u_post_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(postq_in_valid_w),.in_ready_o(postq_in_ready_w),
        .in_data_i(postq_in_data_w),.out_valid_o(postq_out_valid_w),
        .out_ready_i(postq_out_ready_w),.out_data_o(postq_out_data_w),.count_o(postq_count_w));
    bbl_fifo #(.WIDTH(STORE_W),.DEPTH(LOCAL_DEPTH)) u_store_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(storeq_in_valid_w),.in_ready_o(storeq_in_ready_w),
        .in_data_i(storeq_in_data_w),.out_valid_o(storeq_out_valid_w),
        .out_ready_i(storeq_out_ready_w),.out_data_o(storeq_out_data_w),.count_o(storeq_count_w));

    // ------------------------------------------------------------------
    // Engines.
    // ------------------------------------------------------------------
    wire load_cmd_ready_w,load_done_valid_w,load_done_ready_w;
    wire [7:0] load_done_tag_w; wire [1:0] load_done_status_w;
    wire load_spad_valid_w,load_spad_ready_w,load_spad_half_w;
    wire [BANK_W-1:0] load_spad_bank_w; wire [ADDR_W-1:0] load_spad_row_w;
    wire [63:0] load_spad_data_w; wire [7:0] load_spad_strb_w;
    wire load_start_fire_w = loadq_out_valid_w && load_cmd_ready_w;
    assign loadq_out_ready_w = load_cmd_ready_w;
    bbl_load_engine64 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_load (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(loadq_out_valid_w),.cmd_ready_o(load_cmd_ready_w),
        .cmd_tag_i(loadq_out_data_w[66:59]),.cmd_dst_bank_i(loadq_out_data_w[58:56]),
        .cmd_dst_base_i(loadq_out_data_w[55:48]),.cmd_ext_addr_i(loadq_out_data_w[47:16]),
        .cmd_byte_count_i(loadq_out_data_w[15:0]),
        .dma_rd_cmd_valid_o(dma_rd_cmd_valid_o),.dma_rd_cmd_ready_i(dma_rd_cmd_ready_i),
        .dma_rd_cmd_addr_o(dma_rd_cmd_addr_o),.dma_rd_cmd_bytes_o(dma_rd_cmd_bytes_o),
        .dma_rd_data_valid_i(dma_rd_data_valid_i),.dma_rd_data_ready_o(dma_rd_data_ready_o),
        .dma_rd_data_i(dma_rd_data_i),.dma_rd_keep_i(dma_rd_keep_i),.dma_rd_last_i(dma_rd_last_i),
        .dma_rd_error_i(1'b0),
        .spad_wr_valid_o(load_spad_valid_w),.spad_wr_ready_i(load_spad_ready_w),
        .spad_wr_bank_o(load_spad_bank_w),.spad_wr_row_o(load_spad_row_w),
        .spad_wr_half_o(load_spad_half_w),.spad_wr_data_o(load_spad_data_w),
        .spad_wr_strb_o(load_spad_strb_w),.done_valid_o(load_done_valid_w),
        .done_ready_i(load_done_ready_w),.done_tag_o(load_done_tag_w),
        .done_status_o(load_done_status_w),.busy_o(load_busy_o));

    wire gemm_cmd_ready_w,gemm_done_valid_w,gemm_done_ready_w;
    wire [7:0] gemm_done_tag_w; wire [1:0] gemm_done_status_w;
    wire gemm_rd0_valid_w,gemm_rd0_ready_w,gemm_rd0_rsp_valid_w;
    wire [BANK_W-1:0] gemm_rd0_bank_w; wire [ADDR_W-1:0] gemm_rd0_row_w;
    wire [127:0] gemm_rd0_rsp_data_w;
    wire gemm_rd1_valid_w,gemm_rd1_ready_w,gemm_rd1_rsp_valid_w;
    wire [BANK_W-1:0] gemm_rd1_bank_w; wire [ADDR_W-1:0] gemm_rd1_row_w;
    wire [127:0] gemm_rd1_rsp_data_w;
    wire gemm_wr_valid_w,gemm_wr_ready_w; wire [BANK_W-1:0] gemm_wr_bank_w;
    wire [ADDR_W-1:0] gemm_wr_row_w; wire [127:0] gemm_wr_data_w; wire [15:0] gemm_wr_strb_w;
    wire gemm_start_valid_w = gemmq_out_valid_w && !post_busy_o;
    wire gemm_start_fire_w = gemm_start_valid_w && gemm_cmd_ready_w;
    assign gemmq_out_ready_w = gemm_cmd_ready_w && !post_busy_o;
    bbl_gemm_engine #(.ROWS(16),.COLS(16),.BANKS(BANKS),.DEPTH(DEPTH),
        .BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_gemm (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(gemm_start_valid_w),.cmd_ready_o(gemm_cmd_ready_w),
        .cmd_tag_i(gemmq_out_data_w[59:52]),.cmd_src0_bank_i(gemmq_out_data_w[51:49]),
        .cmd_src1_bank_i(gemmq_out_data_w[48:46]),.cmd_dst_bank_i(gemmq_out_data_w[45:43]),
        .cmd_src0_base_i(gemmq_out_data_w[42:35]),.cmd_src1_base_i(gemmq_out_data_w[34:27]),
        .cmd_dst_base_i(gemmq_out_data_w[26:19]),.cmd_m_i(gemmq_out_data_w[18:14]),
        .cmd_n_i(gemmq_out_data_w[13:9]),.cmd_k_i(gemmq_out_data_w[8:0]),
        .done_valid_o(gemm_done_valid_w),.done_ready_i(gemm_done_ready_w),
        .done_tag_o(gemm_done_tag_w),.done_status_o(gemm_done_status_w),
        .rd0_valid_o(gemm_rd0_valid_w),.rd0_ready_i(gemm_rd0_ready_w),
        .rd0_bank_o(gemm_rd0_bank_w),.rd0_row_o(gemm_rd0_row_w),
        .rd0_rsp_valid_i(gemm_rd0_rsp_valid_w),.rd0_rsp_data_i(gemm_rd0_rsp_data_w),
        .rd1_valid_o(gemm_rd1_valid_w),.rd1_ready_i(gemm_rd1_ready_w),
        .rd1_bank_o(gemm_rd1_bank_w),.rd1_row_o(gemm_rd1_row_w),
        .rd1_rsp_valid_i(gemm_rd1_rsp_valid_w),.rd1_rsp_data_i(gemm_rd1_rsp_data_w),
        .wr_valid_o(gemm_wr_valid_w),.wr_ready_i(gemm_wr_ready_w),
        .wr_bank_o(gemm_wr_bank_w),.wr_row_o(gemm_wr_row_w),
        .wr_data_o(gemm_wr_data_w),.wr_strb_o(gemm_wr_strb_w),
        .busy_o(compute_busy_o),.active_cycles_o(compute_active_cycles_o));

    wire post_cmd_ready_w,post_done_valid_w,post_done_ready_w;
    wire [7:0] post_done_tag_w; wire [1:0] post_done_status_w;
    wire post_rd_valid_w,post_rd_ready_w,post_rd_rsp_valid_w;
    wire [BANK_W-1:0] post_rd_bank_w; wire [ADDR_W-1:0] post_rd_row_w;
    wire [127:0] post_rd_rsp_data_w;
    wire post_wr_valid_w,post_wr_ready_w; wire [BANK_W-1:0] post_wr_bank_w;
    wire [ADDR_W-1:0] post_wr_row_w; wire [127:0] post_wr_data_w; wire [15:0] post_wr_strb_w;
    wire post_start_valid_w = postq_out_valid_w && !compute_busy_o && !gemmq_out_valid_w;
    wire post_start_fire_w = post_start_valid_w && post_cmd_ready_w;
    assign postq_out_ready_w = post_cmd_ready_w && !compute_busy_o && !gemmq_out_valid_w;
    bbl_post_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_post (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(post_start_valid_w),.cmd_ready_o(post_cmd_ready_w),
        .cmd_tag_i(postq_out_data_w[40:33]),.cmd_src_bank_i(postq_out_data_w[32:30]),
        .cmd_dst_bank_i(postq_out_data_w[29:27]),.cmd_src_base_i(postq_out_data_w[26:19]),
        .cmd_dst_base_i(postq_out_data_w[18:11]),.cmd_rows_i(postq_out_data_w[10:2]),
        .cmd_mode_i(postq_out_data_w[1:0]),.rd_valid_o(post_rd_valid_w),
        .rd_ready_i(post_rd_ready_w),.rd_bank_o(post_rd_bank_w),.rd_row_o(post_rd_row_w),
        .rd_rsp_valid_i(post_rd_rsp_valid_w),.rd_rsp_data_i(post_rd_rsp_data_w),
        .wr_valid_o(post_wr_valid_w),.wr_ready_i(post_wr_ready_w),
        .wr_bank_o(post_wr_bank_w),.wr_row_o(post_wr_row_w),.wr_data_o(post_wr_data_w),
        .wr_strb_o(post_wr_strb_w),.done_valid_o(post_done_valid_w),
        .done_ready_i(post_done_ready_w),.done_tag_o(post_done_tag_w),
        .done_status_o(post_done_status_w),.busy_o(post_busy_o));

    wire store_cmd_ready_w,store_done_valid_w,store_done_ready_w;
    wire [7:0] store_done_tag_w; wire [1:0] store_done_status_w;
    wire store_spad_valid_w,store_spad_ready_w,store_spad_half_w,store_spad_rsp_valid_w;
    wire [BANK_W-1:0] store_spad_bank_w; wire [ADDR_W-1:0] store_spad_row_w;
    wire [63:0] store_spad_rsp_data_w;
    wire store_start_fire_w = storeq_out_valid_w && store_cmd_ready_w;
    assign storeq_out_ready_w = store_cmd_ready_w;
    bbl_store_engine64 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_store (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(storeq_out_valid_w),.cmd_ready_o(store_cmd_ready_w),
        .cmd_tag_i(storeq_out_data_w[66:59]),.cmd_src_bank_i(storeq_out_data_w[58:56]),
        .cmd_src_base_i(storeq_out_data_w[55:48]),.cmd_ext_addr_i(storeq_out_data_w[47:16]),
        .cmd_byte_count_i(storeq_out_data_w[15:0]),
        .dma_wr_cmd_valid_o(dma_wr_cmd_valid_o),.dma_wr_cmd_ready_i(dma_wr_cmd_ready_i),
        .dma_wr_cmd_addr_o(dma_wr_cmd_addr_o),.dma_wr_cmd_bytes_o(dma_wr_cmd_bytes_o),
        .dma_wr_data_valid_o(dma_wr_data_valid_o),.dma_wr_data_ready_i(dma_wr_data_ready_i),
        .dma_wr_data_o(dma_wr_data_o),.dma_wr_keep_o(dma_wr_keep_o),.dma_wr_last_o(dma_wr_last_o),
        .dma_wr_error_i(1'b0),
        .spad_rd_valid_o(store_spad_valid_w),.spad_rd_ready_i(store_spad_ready_w),
        .spad_rd_bank_o(store_spad_bank_w),.spad_rd_row_o(store_spad_row_w),
        .spad_rd_half_o(store_spad_half_w),.spad_rsp_valid_i(store_spad_rsp_valid_w),
        .spad_rsp_data_i(store_spad_rsp_data_w),.done_valid_o(store_done_valid_w),
        .done_ready_i(store_done_ready_w),.done_tag_o(store_done_tag_w),
        .done_status_o(store_done_status_w),.busy_o(store_busy_o));

    // ------------------------------------------------------------------
    // Scratchpad data-plane arbitration.
    // ------------------------------------------------------------------
    wire host_valid_w,host_ready_w,host_write_w,host_half_w,host_rvalid_w;
    wire [BANK_W-1:0] host_bank_w; wire [ADDR_W-1:0] host_row_w;
    wire [63:0] host_wdata_w,host_rdata_w; wire [7:0] host_wstrb_w;
    bbl_dma64_spad_arbiter #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_dma_spad_arb (
        .clk(clk),.rst_n(rst_n),.load_valid_i(load_spad_valid_w),.load_ready_o(load_spad_ready_w),
        .load_bank_i(load_spad_bank_w),.load_row_i(load_spad_row_w),.load_half_i(load_spad_half_w),
        .load_data_i(load_spad_data_w),.load_strb_i(load_spad_strb_w),
        .store_valid_i(store_spad_valid_w),.store_ready_o(store_spad_ready_w),
        .store_bank_i(store_spad_bank_w),.store_row_i(store_spad_row_w),
        .store_half_i(store_spad_half_w),.store_rsp_valid_o(store_spad_rsp_valid_w),
        .store_rsp_data_o(store_spad_rsp_data_w),.spad_valid_o(host_valid_w),
        .spad_ready_i(host_ready_w),.spad_write_o(host_write_w),.spad_bank_o(host_bank_w),
        .spad_row_o(host_row_w),.spad_half_o(host_half_w),.spad_wdata_o(host_wdata_w),
        .spad_wstrb_o(host_wstrb_w),.spad_rvalid_i(host_rvalid_w),.spad_rdata_i(host_rdata_w));

    wire local_compute_w = compute_busy_o;
    wire spad_rd0_valid_w = local_compute_w ? gemm_rd0_valid_w : post_rd_valid_w;
    wire [BANK_W-1:0] spad_rd0_bank_w = local_compute_w ? gemm_rd0_bank_w : post_rd_bank_w;
    wire [ADDR_W-1:0] spad_rd0_row_w = local_compute_w ? gemm_rd0_row_w : post_rd_row_w;
    wire spad_rd0_ready_w,spad_rd0_rsp_valid_w; wire [127:0] spad_rd0_rsp_data_w;
    wire spad_rd1_valid_w = local_compute_w ? gemm_rd1_valid_w : 1'b0;
    wire [BANK_W-1:0] spad_rd1_bank_w = gemm_rd1_bank_w;
    wire [ADDR_W-1:0] spad_rd1_row_w = gemm_rd1_row_w;
    wire spad_rd1_ready_w,spad_rd1_rsp_valid_w; wire [127:0] spad_rd1_rsp_data_w;
    wire spad_wr_valid_w = local_compute_w ? gemm_wr_valid_w : post_wr_valid_w;
    wire [BANK_W-1:0] spad_wr_bank_w = local_compute_w ? gemm_wr_bank_w : post_wr_bank_w;
    wire [ADDR_W-1:0] spad_wr_row_w = local_compute_w ? gemm_wr_row_w : post_wr_row_w;
    wire [127:0] spad_wr_data_w = local_compute_w ? gemm_wr_data_w : post_wr_data_w;
    wire [15:0] spad_wr_strb_w = local_compute_w ? gemm_wr_strb_w : post_wr_strb_w;
    wire spad_wr_ready_w;
    assign gemm_rd0_ready_w = local_compute_w && spad_rd0_ready_w;
    assign gemm_rd1_ready_w = local_compute_w && spad_rd1_ready_w;
    assign gemm_wr_ready_w = local_compute_w && spad_wr_ready_w;
    assign post_rd_ready_w = !local_compute_w && spad_rd0_ready_w;
    assign post_wr_ready_w = !local_compute_w && spad_wr_ready_w;
    assign gemm_rd0_rsp_valid_w = local_compute_w && spad_rd0_rsp_valid_w;
    assign gemm_rd0_rsp_data_w = spad_rd0_rsp_data_w;
    assign gemm_rd1_rsp_valid_w = local_compute_w && spad_rd1_rsp_valid_w;
    assign gemm_rd1_rsp_data_w = spad_rd1_rsp_data_w;
    assign post_rd_rsp_valid_w = !local_compute_w && spad_rd0_rsp_valid_w;
    assign post_rd_rsp_data_w = spad_rd0_rsp_data_w;

    bbl_banked_scratchpad #(.BANKS(BANKS),.DEPTH(DEPTH),.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_spad (
        .clk(clk),.rst_n(rst_n),.host_valid_i(host_valid_w),.host_ready_o(host_ready_w),
        .host_write_i(host_write_w),.host_bank_i(host_bank_w),.host_row_i(host_row_w),
        .host_half_i(host_half_w),.host_wdata_i(host_wdata_w),.host_wstrb_i(host_wstrb_w),
        .host_rvalid_o(host_rvalid_w),.host_rdata_o(host_rdata_w),
        .rd0_valid_i(spad_rd0_valid_w),.rd0_ready_o(spad_rd0_ready_w),
        .rd0_bank_i(spad_rd0_bank_w),.rd0_row_i(spad_rd0_row_w),
        .rd0_rsp_valid_o(spad_rd0_rsp_valid_w),.rd0_rsp_data_o(spad_rd0_rsp_data_w),
        .rd1_valid_i(spad_rd1_valid_w),.rd1_ready_o(spad_rd1_ready_w),
        .rd1_bank_i(spad_rd1_bank_w),.rd1_row_i(spad_rd1_row_w),
        .rd1_rsp_valid_o(spad_rd1_rsp_valid_w),.rd1_rsp_data_o(spad_rd1_rsp_data_w),
        .wr_valid_i(spad_wr_valid_w),.wr_ready_o(spad_wr_ready_w),
        .wr_bank_i(spad_wr_bank_w),.wr_row_i(spad_wr_row_w),
        .wr_data_i(spad_wr_data_w),.wr_strb_i(spad_wr_strb_w));

    // ------------------------------------------------------------------
    // Reservation masks remain associated with the one active command in
    // each engine. Queued commands are already represented in scoreboard.
    // ------------------------------------------------------------------
    reg [BANKS-1:0] load_active_rd_r,load_active_wr_r;
    reg [BANKS-1:0] gemm_active_rd_r,gemm_active_wr_r;
    reg [BANKS-1:0] post_active_rd_r,post_active_wr_r;
    reg [BANKS-1:0] store_active_rd_r,store_active_wr_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            load_active_rd_r <= 0; load_active_wr_r <= 0;
            gemm_active_rd_r <= 0; gemm_active_wr_r <= 0;
            post_active_rd_r <= 0; post_active_wr_r <= 0;
            store_active_rd_r <= 0; store_active_wr_r <= 0;
        end else begin
            if (load_start_fire_w) begin
                load_active_rd_r <= 0; load_active_wr_r <= bank_bit(loadq_out_data_w[58:56]);
            end
            if (gemm_start_fire_w) begin
                gemm_active_rd_r <= bank_bit(gemmq_out_data_w[51:49]) | bank_bit(gemmq_out_data_w[48:46]);
                gemm_active_wr_r <= bank_bit(gemmq_out_data_w[45:43]);
            end
            if (post_start_fire_w) begin
                post_active_rd_r <= bank_bit(postq_out_data_w[32:30]);
                post_active_wr_r <= bank_bit(postq_out_data_w[29:27]);
            end
            if (store_start_fire_w) begin
                store_active_rd_r <= bank_bit(storeq_out_data_w[58:56]); store_active_wr_r <= 0;
            end
        end
    end

    // ------------------------------------------------------------------
    // Completion arbitration. Engine completions have priority over reject.
    // ------------------------------------------------------------------
    wire sel_load_w = load_done_valid_w;
    wire sel_gemm_w = !sel_load_w && gemm_done_valid_w;
    wire sel_post_w = !sel_load_w && !sel_gemm_w && post_done_valid_w;
    wire sel_store_w = !sel_load_w && !sel_gemm_w && !sel_post_w && store_done_valid_w;
    wire sel_reject_w = !sel_load_w && !sel_gemm_w && !sel_post_w && !sel_store_w &&
                        validated_valid_r && validated_illegal_r;
    wire [7:0] selected_tag_w = sel_load_w ? load_done_tag_w :
                                sel_gemm_w ? gemm_done_tag_w :
                                sel_post_w ? post_done_tag_w :
                                sel_store_w ? store_done_tag_w : v_tag_w;
    wire [1:0] selected_status_w = sel_load_w ? load_done_status_w :
                                   sel_gemm_w ? gemm_done_status_w :
                                   sel_post_w ? post_done_status_w :
                                   sel_store_w ? store_done_status_w : 2'd1;
    wire completion_in_valid_w = sel_load_w || sel_gemm_w || sel_post_w || sel_store_w || sel_reject_w;
    wire completion_in_ready_w,completion_in_fire_w;
    assign completion_in_fire_w = completion_in_valid_w && completion_in_ready_w;
    assign load_done_ready_w = sel_load_w && completion_in_ready_w;
    assign gemm_done_ready_w = sel_gemm_w && completion_in_ready_w;
    assign post_done_ready_w = sel_post_w && completion_in_ready_w;
    assign store_done_ready_w = sel_store_w && completion_in_ready_w;
    wire reject_fire_w = sel_reject_w && completion_in_ready_w;
    assign validated_consume_w = enqueue_fire_w || reject_fire_w;

    wire [BANKS-1:0] complete_rd_mask_w = sel_load_w ? load_active_rd_r :
                                          sel_gemm_w ? gemm_active_rd_r :
                                          sel_post_w ? post_active_rd_r :
                                          sel_store_w ? store_active_rd_r : 0;
    wire [BANKS-1:0] complete_wr_mask_w = sel_load_w ? load_active_wr_r :
                                          sel_gemm_w ? gemm_active_wr_r :
                                          sel_post_w ? post_active_wr_r :
                                          sel_store_w ? store_active_wr_r : 0;
    wire engine_complete_fire_w = completion_in_fire_w && !sel_reject_w;

    bbl_bank_scoreboard_masked #(.BANKS(BANKS),.MAX_READERS(CMD_DEPTH+LOCAL_DEPTH)) u_scoreboard (
        .clk(clk),.rst_n(rst_n),.query_valid_i(validated_valid_r && !validated_illegal_r),
        .query_rd_mask_i(validated_rd_mask_r),.query_wr_mask_i(validated_wr_mask_r),
        .query_hazard_o(scoreboard_hazard_w),.alloc_valid_i(enqueue_fire_w),
        .alloc_rd_mask_i(validated_rd_mask_r),.alloc_wr_mask_i(validated_wr_mask_r),
        .complete_valid_i(engine_complete_fire_w),.complete_rd_mask_i(complete_rd_mask_w),
        .complete_wr_mask_i(complete_wr_mask_w),
        .early_rd_complete_valid_i(1'b0),.early_rd_complete_mask_i({BANKS{1'b0}}),
        .rd_busy_mask_o(bank_rd_busy_o),
        .wr_busy_mask_o(bank_wr_busy_o));

    wire [9:0] completion_out_data_w; wire completion_out_valid_w;
    wire [$clog2(COMP_DEPTH+1)-1:0] completion_count_w;
    bbl_fifo #(.WIDTH(10),.DEPTH(COMP_DEPTH)) u_completion_fifo (
        .clk(clk),.rst_n(rst_n),.in_valid_i(completion_in_valid_w),
        .in_ready_o(completion_in_ready_w),.in_data_i({selected_tag_w,selected_status_w}),
        .out_valid_o(completion_out_valid_w),.out_ready_i(completion_ready_i),
        .out_data_o(completion_out_data_w),.count_o(completion_count_w));
    assign completion_valid_o = completion_out_valid_w;
    assign completion_tag_o = completion_out_data_w[9:2];
    assign completion_status_o = completion_out_data_w[1:0];
endmodule
