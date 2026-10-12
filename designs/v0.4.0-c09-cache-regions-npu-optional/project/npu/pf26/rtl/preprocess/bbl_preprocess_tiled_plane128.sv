`timescale 1ns/1ps

// R3m large-image tiled Preprocess Ball.
//
// One source raster is consumed exactly once by the bilinear/letterbox engine.
// A bounded circular strip buffer retains only the resized rows required by one
// Conv output-tile band.  For every output tile, the Ball extracts the exact
// input patch implied by {kernel,stride,pad}, synthesizes zero halo outside the
// resized frame, packs the compact NHWC bytes into one resident scratchpad bank,
// and publishes tile metadata.  The producer waits for tile_consumed_i before
// reusing the bank, so a generic IM2COL/GEMM chain can consume the patch without
// an intermediate DDR round trip.
module bbl_preprocess_tiled_plane128 #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 2,
    parameter integer MAX_SRC_W = 1920,
    parameter integer MAX_DST_W = 640,
    parameter integer MAX_PATCH_H = 20,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cfg_valid_i,
    output wire                 cfg_ready_o,
    input  wire [7:0]           cfg_tag_i,
    input  wire [7:0]           cfg_out_token_base_i,
    input  wire [BANK_W-1:0]    cfg_out_bank_i,
    input  wire [ADDR_W-1:0]    cfg_dst_base_row_i,
    input  wire [1:0]           cfg_out_channels_i,
    input  wire [15:0]          cfg_src_w_i,
    input  wire [15:0]          cfg_src_h_i,
    input  wire [15:0]          cfg_crop_x_i,
    input  wire [15:0]          cfg_crop_y_i,
    input  wire [15:0]          cfg_crop_w_i,
    input  wire [15:0]          cfg_crop_h_i,
    input  wire [15:0]          cfg_resize_w_i,
    input  wire [15:0]          cfg_resize_h_i,
    input  wire [15:0]          cfg_dst_w_i,
    input  wire [15:0]          cfg_dst_h_i,
    input  wire [15:0]          cfg_resize_pad_left_i,
    input  wire [15:0]          cfg_resize_pad_top_i,
    input  wire [31:0]          cfg_step_x_q16_i,
    input  wire [31:0]          cfg_step_y_q16_i,
    input  wire                 cfg_swap_rb_i,
    input  wire signed [31:0]   cfg_quant_mul_i,
    input  wire [5:0]           cfg_quant_shift_i,
    input  wire signed [15:0]   cfg_zero_point_i,
    input  wire [23:0]          cfg_pad_pixel_i,

    // Conv geometry. Runtime supplies the already-lowered output shape.
    input  wire [3:0]           cfg_kernel_w_i,
    input  wire [3:0]           cfg_kernel_h_i,
    input  wire [3:0]           cfg_stride_w_i,
    input  wire [3:0]           cfg_stride_h_i,
    input  wire [3:0]           cfg_conv_pad_left_i,
    input  wire [3:0]           cfg_conv_pad_top_i,
    input  wire [15:0]          cfg_conv_out_w_i,
    input  wire [15:0]          cfg_conv_out_h_i,
    input  wire [4:0]           cfg_tile_out_w_i,
    input  wire [4:0]           cfg_tile_out_h_i,

    input  wire                 src_valid_i,
    output wire                 src_ready_o,
    input  wire [23:0]          src_pixel_i,
    input  wire                 src_last_i,

    // Per-tile scratchpad ownership request.  The system shell grants this only
    // when the selected bank is idle and then exposes it to the core scoreboard.
    output wire                 tile_reserve_valid_o,
    input  wire                 tile_reserve_ready_i,
    output wire [BANK_W-1:0]    tile_reserve_bank_o,

    output wire                 wr_valid_o,
    input  wire                 wr_ready_i,
    output wire [BANK_W-1:0]    wr_bank_o,
    output wire [ADDR_W-1:0]    wr_row_o,
    output wire [127:0]         wr_data_o,
    output wire [15:0]          wr_strb_o,

    output wire                 publish_valid_o,
    input  wire                 publish_ready_i,
    output wire [7:0]           publish_token_o,
    output wire [31:0]          publish_tile_index_o,
    output wire [BANK_W-1:0]    publish_bank_o,
    output wire [ADDR_W-1:0]    publish_base_row_o,
    output wire [ADDR_W:0]      publish_rows_o,
    output wire [15:0]          publish_out_x_o,
    output wire [15:0]          publish_out_y_o,
    output wire [4:0]           publish_out_w_o,
    output wire [4:0]           publish_out_h_o,
    output wire [7:0]           publish_patch_w_o,
    output wire [7:0]           publish_patch_h_o,
    output wire [1:0]           publish_channels_o,
    output wire                 publish_last_o,

    input  wire                 tile_consumed_i,

    output wire                 completion_valid_o,
    input  wire                 completion_ready_i,
    output wire [7:0]           completion_tag_o,
    output wire [1:0]           completion_status_o,
    output wire                 busy_o
);
    localparam integer CFG_W = 8+8+BANK_W+ADDR_W+2 + 16*12 + 32*2 +
                               1+32+6+16+24 + 4*6 + 16*2 + 5*2 + 64 + 5 + 16;
    localparam integer QCOUNT_W = (CMD_DEPTH <= 1) ? 1 : $clog2(CMD_DEPTH+1);

    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_FILL       = 4'd1;
    localparam [3:0] ST_RESERVE    = 4'd2;
    localparam [3:0] ST_PACK_START = 4'd3;
    localparam [3:0] ST_PACK       = 4'd4;
    localparam [3:0] ST_WAIT_PACK  = 4'd5;
    localparam [3:0] ST_PUBLISH    = 4'd6;
    localparam [3:0] ST_CONSUMED   = 4'd7;
    localparam [3:0] ST_WAIT_DONE  = 4'd8;
    localparam [3:0] ST_COMPLETE   = 4'd9;
    localparam [3:0] ST_ADVANCE    = 4'd10;

    localparam [1:0] STATUS_OK      = 2'd0;
    localparam [1:0] STATUS_BAD_CFG = 2'd1;
    localparam [1:0] STATUS_STREAM  = 2'd2;

    integer cfg_band_actual_h_i,cfg_first_band_end_i,cfg_first_band_real_i;
    integer cfg_after_first_remaining_i;
    always @* begin
        cfg_band_actual_h_i = (cfg_tile_out_h_i <= cfg_conv_out_h_i) ?
                              cfg_tile_out_h_i : cfg_conv_out_h_i;
        cfg_after_first_remaining_i = cfg_conv_out_h_i - cfg_band_actual_h_i;
        cfg_first_band_end_i = (cfg_band_actual_h_i - 1) * cfg_stride_h_i -
                               cfg_conv_pad_top_i + cfg_kernel_h_i - 1;
        if (cfg_first_band_end_i < 0)
            cfg_first_band_real_i = -1;
        else if (cfg_first_band_end_i >= cfg_dst_h_i)
            cfg_first_band_real_i = cfg_dst_h_i - 1;
        else
            cfg_first_band_real_i = cfg_first_band_end_i;
    end
    wire signed [31:0] cfg_first_band_end_w = cfg_first_band_end_i;
    wire signed [31:0] cfg_first_band_real_w = cfg_first_band_real_i;
    wire [4:0] cfg_first_band_actual_h_w = cfg_band_actual_h_i[4:0];
    wire [15:0] cfg_after_first_remaining_w = cfg_after_first_remaining_i[15:0];

    wire [CFG_W-1:0] cfg_in_data_w = {
        cfg_tag_i,cfg_out_token_base_i,cfg_out_bank_i,cfg_dst_base_row_i,
        cfg_out_channels_i,cfg_src_w_i,cfg_src_h_i,cfg_crop_x_i,cfg_crop_y_i,
        cfg_crop_w_i,cfg_crop_h_i,cfg_resize_w_i,cfg_resize_h_i,cfg_dst_w_i,
        cfg_dst_h_i,cfg_resize_pad_left_i,cfg_resize_pad_top_i,cfg_step_x_q16_i,
        cfg_step_y_q16_i,cfg_swap_rb_i,cfg_quant_mul_i,cfg_quant_shift_i,
        cfg_zero_point_i,cfg_pad_pixel_i,cfg_kernel_w_i,cfg_kernel_h_i,
        cfg_stride_w_i,cfg_stride_h_i,cfg_conv_pad_left_i,cfg_conv_pad_top_i,
        cfg_conv_out_w_i,cfg_conv_out_h_i,cfg_tile_out_w_i,cfg_tile_out_h_i,
        cfg_first_band_end_w,cfg_first_band_real_w,
        cfg_first_band_actual_h_w,cfg_after_first_remaining_w};
    // S57: compute validation at the producer side and register the result
    // with the configuration record, rather than rebuilding it from q_data_w
    // on the launch edge.
    wire [10:0] cfg_max_patch_w_w = ((cfg_tile_out_w_i - 1'b1) * cfg_stride_w_i) + cfg_kernel_w_i;
    wire [10:0] cfg_max_patch_h_w = ((cfg_tile_out_h_i - 1'b1) * cfg_stride_h_i) + cfg_kernel_h_i;
    wire [31:0] cfg_patch_bytes_w = cfg_max_patch_w_w * cfg_max_patch_h_w * cfg_out_channels_i;
    wire [31:0] cfg_patch_rows_w = (cfg_patch_bytes_w + 32'd15) >> 4;
    wire [31:0] cfg_end_row_w = cfg_dst_base_row_i + cfg_patch_rows_w;
    wire [9:0] cfg_tile_points_w = cfg_tile_out_w_i * cfg_tile_out_h_i;
    wire [31:0] cfg_last_src_x_w = (cfg_conv_out_w_i - 1'b1) * cfg_stride_w_i + cfg_kernel_w_i;
    wire [31:0] cfg_last_src_y_w = (cfg_conv_out_h_i - 1'b1) * cfg_stride_h_i + cfg_kernel_h_i;
    wire cfg_bad_in_w = (cfg_out_bank_i >= BANKS) ||
                        ((cfg_out_channels_i != 2'd1) && (cfg_out_channels_i != 2'd3)) ||
                        (cfg_src_w_i == 0) || (cfg_src_h_i == 0) || (cfg_src_w_i > MAX_SRC_W) ||
                        (cfg_crop_w_i == 0) || (cfg_crop_h_i == 0) ||
                        (({1'b0,cfg_crop_x_i}+{1'b0,cfg_crop_w_i}) > {1'b0,cfg_src_w_i}) ||
                        (({1'b0,cfg_crop_y_i}+{1'b0,cfg_crop_h_i}) > {1'b0,cfg_src_h_i}) ||
                        (cfg_resize_w_i == 0) || (cfg_resize_h_i == 0) ||
                        (cfg_dst_w_i == 0) || (cfg_dst_h_i == 0) || (cfg_dst_w_i > MAX_DST_W) ||
                        (({1'b0,cfg_resize_pad_left_i}+{1'b0,cfg_resize_w_i}) > {1'b0,cfg_dst_w_i}) ||
                        (({1'b0,cfg_resize_pad_top_i}+{1'b0,cfg_resize_h_i}) > {1'b0,cfg_dst_h_i}) ||
                        (cfg_kernel_w_i == 0) || (cfg_kernel_h_i == 0) ||
                        (cfg_stride_w_i == 0) || (cfg_stride_h_i == 0) ||
                        (cfg_conv_out_w_i == 0) || (cfg_conv_out_h_i == 0) ||
                        (cfg_tile_out_w_i == 0) || (cfg_tile_out_h_i == 0) ||
                        (cfg_tile_points_w > 16) ||
                        (cfg_max_patch_h_w > MAX_PATCH_H) ||
                        (cfg_patch_rows_w == 0) || (cfg_patch_rows_w > DEPTH) ||
                        (cfg_end_row_w > DEPTH) ||
                        (cfg_last_src_x_w > (cfg_dst_w_i + (cfg_conv_pad_left_i << 1))) ||
                        (cfg_last_src_y_w > (cfg_dst_h_i + (cfg_conv_pad_top_i << 1)));

    wire [CFG_W-1:0] q_data_w;
    wire q_valid_w,q_ready_w,q_bad_w;
    wire [QCOUNT_W-1:0] q_count_w;

    bbl_cfg_fifo2 #(.WIDTH(CFG_W)) u_cfg_fifo (
        .clk(clk),.rst_n(rst_n),.in_valid_i(cfg_valid_i),.in_ready_o(cfg_ready_o),
        .in_data_i(cfg_in_data_w),.in_bad_i(cfg_bad_in_w),
        .out_valid_o(q_valid_w),.out_ready_i(q_ready_w),
        .out_data_o(q_data_w),.out_bad_o(q_bad_w),.count_o(q_count_w));

    wire [7:0] q_tag_w,q_token_w;
    wire [BANK_W-1:0] q_bank_w;
    wire [ADDR_W-1:0] q_base_w;
    wire [1:0] q_channels_w;
    wire [15:0] q_src_w_w,q_src_h_w,q_crop_x_w,q_crop_y_w,q_crop_w_w,q_crop_h_w;
    wire [15:0] q_resize_w_w,q_resize_h_w,q_dst_w_w,q_dst_h_w;
    wire [15:0] q_resize_pad_left_w,q_resize_pad_top_w;
    wire [31:0] q_step_x_w,q_step_y_w;
    wire q_swap_w;
    wire signed [31:0] q_quant_mul_w;
    wire [5:0] q_quant_shift_w;
    wire signed [15:0] q_zero_point_w;
    wire [23:0] q_pad_pixel_w;
    wire [3:0] q_kernel_w_w,q_kernel_h_w,q_stride_w_w,q_stride_h_w;
    wire [3:0] q_conv_pad_left_w,q_conv_pad_top_w;
    wire [15:0] q_conv_out_w_w,q_conv_out_h_w;
    wire [4:0] q_tile_out_w_w,q_tile_out_h_w;
    wire signed [31:0] q_first_band_end_w,q_first_band_real_w;
    wire [4:0] q_first_band_actual_h_w;
    wire [15:0] q_after_first_remaining_w;

    assign {q_tag_w,q_token_w,q_bank_w,q_base_w,q_channels_w,
            q_src_w_w,q_src_h_w,q_crop_x_w,q_crop_y_w,q_crop_w_w,q_crop_h_w,
            q_resize_w_w,q_resize_h_w,q_dst_w_w,q_dst_h_w,
            q_resize_pad_left_w,q_resize_pad_top_w,q_step_x_w,q_step_y_w,
            q_swap_w,q_quant_mul_w,q_quant_shift_w,q_zero_point_w,q_pad_pixel_w,
            q_kernel_w_w,q_kernel_h_w,q_stride_w_w,q_stride_h_w,
            q_conv_pad_left_w,q_conv_pad_top_w,q_conv_out_w_w,q_conv_out_h_w,
            q_tile_out_w_w,q_tile_out_h_w,
            q_first_band_end_w,q_first_band_real_w,
            q_first_band_actual_h_w,q_after_first_remaining_w} = q_data_w;


    reg [3:0] state_r;
    reg [7:0] tag_r,token_base_r;
    reg [BANK_W-1:0] bank_r;
    reg [ADDR_W-1:0] base_r;
    reg [1:0] channels_r,status_r;
    reg [15:0] dst_w_r,dst_h_r,conv_out_w_r,conv_out_h_r;
    reg [3:0] kernel_w_r,kernel_h_r,stride_w_r,stride_h_r;
    reg [3:0] conv_pad_left_r,conv_pad_top_r;
    reg [4:0] tile_cfg_w_r,tile_cfg_h_r;
    reg [15:0] tile_x_r,tile_y_r;
    reg [31:0] tile_index_r;
    // S75: freeze the active tile/patch geometry before the patch scanner runs.
    // Horizontal successors prepare tile geometry in ST_ADVANCE; patch geometry
    // is then registered in ST_RESERVE.  This keeps tile_x arithmetic and the
    // patch-width multiply out of the scan-counter clock-enable cone without
    // adding a visible state or command cycle.
    reg [4:0] tile_actual_w_r,tile_actual_h_r;
    reg [7:0] patch_w_r,patch_h_r;
    reg [7:0] patch_x_r,patch_y_r;
    // S60: keep a complete current/next vertical-band descriptor.  The next
    // descriptor is prepared over ST_FILL -> ST_RESERVE -> ST_PACK_START, so a
    // row rollover only swaps registers and never recomputes geometry from
    // tile_y_r on the band_need_real_r D path.
    reg [4:0] band_actual_h_r,band_next_actual_h_r;
    reg [15:0] band_remaining_r,band_next_remaining_r;
    reg [8:0] band_delta_r,band_next_delta_r;
    reg signed [31:0] band_need_end_r,band_need_real_r;
    reg signed [31:0] band_next_end_r,band_next_real_r;
    reg loaded_valid_r;
    reg [15:0] loaded_last_y_r;
    reg resize_last_seen_r,resize_done_seen_r;

    localparam integer LINEBUF_DEPTH = MAX_DST_W*MAX_PATCH_H;
    localparam integer LINEBUF_ADDR_W = (LINEBUF_DEPTH <= 2) ? 1 : $clog2(LINEBUF_DEPTH);
    localparam integer PATCH_SLOT_W = (MAX_PATCH_H <= 2) ? 1 : $clog2(MAX_PATCH_H);
    reg patch_addr_valid_r,patch_addr_zero_r,patch_addr_last_r;
    reg [LINEBUF_ADDR_W-1:0] patch_addr_r;
    reg patch_pipe_valid_r,patch_pipe_zero_r,patch_pipe_last_r,patch_issue_done_r;
    // S62: keep vertical scan phase as bounded row counts and walk both the
    // circular row base and row-start address incrementally.  This removes the
    // 32-bit signed scan-y compare/add cone from every patch row transition.
    // S63: retain a per-output-band vertical origin descriptor and prepare the
    // next descriptor during ST_FILL.  ST_PACK_START now copies only registered
    // counts/slot/base state; it no longer performs signed y arithmetic, %9, or
    // slot*MAX_DST_W on the scan-address D path.
    reg signed [31:0] patch_origin_x_r;
    reg signed [31:0] patch_scan_x_r;
    reg [15:0] patch_origin_top_rows_r,patch_origin_valid_rows_r;
    reg patch_origin_row_valid_r;
    reg [PATCH_SLOT_W-1:0] patch_origin_slot_y_r;
    reg [LINEBUF_ADDR_W-1:0] patch_origin_row_base_r;
    reg [15:0] patch_next_origin_top_rows_r,patch_next_origin_valid_rows_r;
    reg patch_next_origin_row_valid_r;
    reg [PATCH_SLOT_W-1:0] patch_next_origin_slot_y_r;
    reg [LINEBUF_ADDR_W-1:0] patch_next_origin_row_base_r;
    reg [15:0] patch_top_rows_left_r,patch_valid_rows_left_r;
    reg patch_row_valid_r;
    reg [PATCH_SLOT_W-1:0] patch_slot_y_r;
    reg [LINEBUF_ADDR_W-1:0] patch_row_base_r,patch_row_start_addr_r;
    reg [LINEBUF_ADDR_W-1:0] patch_start_x_offset_r,patch_scan_addr_r;
    wire [23:0] linebuf_read_data_w;

    wire resize_cfg_ready_w,resize_m_valid_w,resize_m_ready_w,resize_m_last_w;
    wire [23:0] resize_m_pixel_w;
    wire [15:0] resize_m_x_w,resize_m_y_w;
    wire resize_busy_w,resize_done_w;
    wire [3:0] resize_status_w;

    wire launch_w = (state_r == ST_IDLE) && q_valid_w && !q_bad_w && resize_cfg_ready_w;
    wire reject_w = (state_r == ST_IDLE) && q_valid_w && q_bad_w;
    assign q_ready_w = launch_w || reject_w;

    bbl_preprocess_resize_bilinear #(.MAX_SRC_W(MAX_SRC_W)) u_resize (
        .clk_i(clk),.rst_ni(rst_n),.cfg_valid_i(launch_w),.cfg_ready_o(resize_cfg_ready_w),
        .cfg_src_w_i(q_src_w_w),.cfg_src_h_i(q_src_h_w),
        .cfg_crop_x_i(q_crop_x_w),.cfg_crop_y_i(q_crop_y_w),
        .cfg_crop_w_i(q_crop_w_w),.cfg_crop_h_i(q_crop_h_w),
        .cfg_resize_w_i(q_resize_w_w),.cfg_resize_h_i(q_resize_h_w),
        .cfg_dst_w_i(q_dst_w_w),.cfg_dst_h_i(q_dst_h_w),
        .cfg_pad_left_i(q_resize_pad_left_w),.cfg_pad_top_i(q_resize_pad_top_w),
        .cfg_step_x_q16_i(q_step_x_w),.cfg_step_y_q16_i(q_step_y_w),
        .cfg_swap_rb_i(q_swap_w),.cfg_quant_mul_i(q_quant_mul_w),
        .cfg_quant_shift_i(q_quant_shift_w),.cfg_zero_point_i(q_zero_point_w),
        .cfg_pad_pixel_i(q_pad_pixel_w),
        .s_valid_i(src_valid_i),.s_ready_o(src_ready_o),.s_pixel_i(src_pixel_i),.s_last_i(src_last_i),
        .m_valid_o(resize_m_valid_w),.m_ready_i(resize_m_ready_w),
        .m_pixel_o(resize_m_pixel_w),.m_x_o(resize_m_x_w),.m_y_o(resize_m_y_w),
        .m_first_o(),.m_last_o(resize_m_last_w),.busy_o(resize_busy_w),
        .done_valid_o(resize_done_w),.done_status_o(resize_status_w));

    wire [7:0] patch_prepare_w_w =
        ((tile_actual_w_r-1'b1) * stride_w_r) + kernel_w_r;
    wire [7:0] patch_prepare_h_w =
        ((tile_actual_h_r-1'b1) * stride_h_r) + kernel_h_r;
    wire [23:0] patch_bytes_w = patch_w_r * patch_h_r * channels_r;
    wire [ADDR_W:0] patch_rows_w = (patch_bytes_w + 24'd15) >> 4;
    wire [16:0] tile_end_x_w =
        {1'b0,tile_x_r} + {{12{1'b0}},tile_actual_w_r};
    wire [16:0] tile_end_y_w =
        {1'b0,tile_y_r} + {{12{1'b0}},tile_actual_h_r};
    wire tile_last_w = (tile_end_x_w >= {1'b0,conv_out_w_r}) &&
                       (tile_end_y_w >= {1'b0,conv_out_h_r});
    wire tile_row_advance_w = (tile_end_x_w >= {1'b0,conv_out_w_r});
    wire [16:0] tile_next_remaining_w =
        {1'b0,conv_out_w_r} - tile_end_x_w;
    wire [4:0] tile_next_actual_w_w =
        (tile_next_remaining_w >= {12'd0,tile_cfg_w_r}) ?
            tile_cfg_w_r : tile_next_remaining_w[4:0];
    wire [4:0] tile_first_actual_w_w =
        ({1'b0,conv_out_w_r} >= {12'd0,tile_cfg_w_r}) ?
            tile_cfg_w_r : conv_out_w_r[4:0];
    wire band_load_next_row_w = (state_r == ST_ADVANCE) && !tile_last_w &&
                                tile_row_advance_w;
    wire [4:0] band_prepare_actual_h_w =
        (band_remaining_r == 0) ? 5'd0 :
        (band_remaining_r >= {11'd0,tile_cfg_h_r}) ?
            tile_cfg_h_r : band_remaining_r[4:0];
    // Explicit narrow arithmetic prevents the descriptor preparation from
    // becoming a 32-bit integer/DSP chain.
    wire [8:0] band_prepare_delta_w = band_prepare_actual_h_w * stride_h_r;
    wire [15:0] band_prepare_remaining_w =
        band_remaining_r - {{11{1'b0}},band_prepare_actual_h_w};
    wire signed [31:0] band_need_real_i = band_need_real_r;

    // S84: the resize stream is raster ordered.  Keep the circular line-buffer
    // write address as incremental registered state instead of recomputing
    // (dst_y % MAX_PATCH_H) * MAX_DST_W + dst_x on every BRAM write.  The BRAM
    // address now comes directly from a register; row/slot bookkeeping only
    // prepares the following pixel and does not add a stream cycle.
    reg [PATCH_SLOT_W-1:0] resize_line_slot_r;
    reg [LINEBUF_ADDR_W-1:0] resize_line_row_base_r;
    reg [LINEBUF_ADDR_W-1:0] resize_line_addr_r;
    reg patch_zero_w;
    wire signed [31:0] patch_origin_x_calc_w =
        $signed({1'b0,tile_x_r}) * $signed({1'b0,stride_w_r}) -
        $signed({1'b0,conv_pad_left_r});
    wire patch_origin_x_negative_w = patch_origin_x_r[31];
    wire patch_origin_x_in_range_w = !patch_origin_x_negative_w &&
        ($unsigned(patch_origin_x_r) < {16'd0,dst_w_r});
    wire [LINEBUF_ADDR_W-1:0] patch_init_x_offset_w =
        patch_origin_x_in_range_w ? patch_origin_x_r[LINEBUF_ADDR_W-1:0] :
                                    {LINEBUF_ADDR_W{1'b0}};
    wire [LINEBUF_ADDR_W-1:0] patch_init_addr_w =
        !patch_origin_row_valid_r ? {LINEBUF_ADDR_W{1'b0}} :
        patch_origin_x_negative_w ? patch_origin_row_base_r :
        patch_origin_x_in_range_w ?
            (patch_origin_row_base_r + patch_origin_x_r[LINEBUF_ADDR_W-1:0]) :
            {LINEBUF_ADDR_W{1'b0}};

    wire patch_enter_valid_row_w = (patch_top_rows_left_r == 16'd1) &&
                                         (patch_valid_rows_left_r != 16'd0);
    wire patch_continue_valid_row_w = (patch_top_rows_left_r == 16'd0) &&
                                            (patch_valid_rows_left_r > 16'd1);
    wire patch_next_row_valid_w = patch_enter_valid_row_w ||
                                        patch_continue_valid_row_w;
    wire patch_slot_wrap_w = (patch_slot_y_r == MAX_PATCH_H-1);
    wire [PATCH_SLOT_W-1:0] patch_advanced_slot_y_w = patch_slot_wrap_w ?
        {PATCH_SLOT_W{1'b0}} : patch_slot_y_r + 1'b1;
    wire [LINEBUF_ADDR_W-1:0] patch_advanced_row_base_w = patch_slot_wrap_w ?
        {LINEBUF_ADDR_W{1'b0}} : patch_row_base_r + MAX_DST_W;
    wire [LINEBUF_ADDR_W-1:0] patch_advanced_row_start_w = patch_slot_wrap_w ?
        patch_start_x_offset_r : patch_row_start_addr_r + MAX_DST_W;
    wire [PATCH_SLOT_W-1:0] patch_next_slot_y_w = !patch_next_row_valid_w ?
        {PATCH_SLOT_W{1'b0}} : patch_enter_valid_row_w ?
        {PATCH_SLOT_W{1'b0}} : patch_advanced_slot_y_w;
    wire [LINEBUF_ADDR_W-1:0] patch_next_row_base_w = !patch_next_row_valid_w ?
        {LINEBUF_ADDR_W{1'b0}} : patch_enter_valid_row_w ?
        {LINEBUF_ADDR_W{1'b0}} : patch_advanced_row_base_w;
    wire [LINEBUF_ADDR_W-1:0] patch_next_row_start_w = !patch_next_row_valid_w ?
        {LINEBUF_ADDR_W{1'b0}} : patch_enter_valid_row_w ?
        patch_start_x_offset_r : patch_advanced_row_start_w;

    // The current band advance is already registered.  Only a narrow modulo is
    // needed to advance the circular 0..MAX_PATCH_H-1 origin slot.
    wire [PATCH_SLOT_W-1:0] patch_band_delta_mod_w = band_delta_r % MAX_PATCH_H;
    wire [PATCH_SLOT_W-1:0] patch_top_rows_mod_w =
        patch_origin_top_rows_r[4:0] % MAX_PATCH_H;
    wire [PATCH_SLOT_W:0] patch_origin_slot_sum_w =
        {1'b0,patch_origin_slot_y_r} + {1'b0,patch_band_delta_mod_w};
    wire [PATCH_SLOT_W-1:0] patch_continued_origin_slot_w =
        (patch_origin_slot_sum_w >= MAX_PATCH_H) ?
            patch_origin_slot_sum_w - MAX_PATCH_H :
            patch_origin_slot_sum_w[PATCH_SLOT_W-1:0];
    wire [PATCH_SLOT_W:0] patch_cross_origin_sum_w =
        {1'b0,patch_band_delta_mod_w} + MAX_PATCH_H -
        {1'b0,patch_top_rows_mod_w};
    wire [PATCH_SLOT_W-1:0] patch_crossed_origin_slot_w =
        (patch_cross_origin_sum_w >= MAX_PATCH_H) ?
            patch_cross_origin_sum_w - MAX_PATCH_H :
            patch_cross_origin_sum_w[PATCH_SLOT_W-1:0];
    wire [15:0] patch_band_delta_ext_w = {7'd0,band_delta_r};
    wire [15:0] patch_valid_advance_w =
        patch_band_delta_ext_w - patch_origin_top_rows_r;

    reg [15:0] patch_prepared_top_rows_w,patch_prepared_valid_rows_w;
    reg patch_prepared_row_valid_w;
    reg [PATCH_SLOT_W-1:0] patch_prepared_slot_y_w;
    reg [LINEBUF_ADDR_W-1:0] patch_prepared_row_base_w;
    always @* begin
        patch_prepared_top_rows_w = patch_origin_top_rows_r;
        patch_prepared_valid_rows_w = patch_origin_valid_rows_r;
        patch_prepared_row_valid_w = patch_origin_row_valid_r;
        patch_prepared_slot_y_w = patch_origin_slot_y_r;
        if (patch_origin_slot_y_r == 0)
            patch_prepared_row_base_w = 0;
        else begin
            case (patch_origin_slot_y_r)
                1: patch_prepared_row_base_w = 1*MAX_DST_W;
                2: patch_prepared_row_base_w = 2*MAX_DST_W;
                3: patch_prepared_row_base_w = 3*MAX_DST_W;
                4: patch_prepared_row_base_w = 4*MAX_DST_W;
                5: patch_prepared_row_base_w = 5*MAX_DST_W;
                6: patch_prepared_row_base_w = 6*MAX_DST_W;
                7: patch_prepared_row_base_w = 7*MAX_DST_W;
                8: patch_prepared_row_base_w = 8*MAX_DST_W;
                default: patch_prepared_row_base_w = 0;
            endcase
        end
        if (patch_origin_top_rows_r >= patch_band_delta_ext_w) begin
            patch_prepared_top_rows_w = patch_origin_top_rows_r - patch_band_delta_ext_w;
            patch_prepared_valid_rows_w = patch_origin_valid_rows_r;
            patch_prepared_row_valid_w =
                (patch_origin_top_rows_r == patch_band_delta_ext_w) &&
                (patch_origin_valid_rows_r != 0);
            patch_prepared_slot_y_w = 0;
            patch_prepared_row_base_w = 0;
        end else if (patch_origin_valid_rows_r > patch_valid_advance_w) begin
            patch_prepared_top_rows_w = 0;
            patch_prepared_valid_rows_w =
                patch_origin_valid_rows_r - patch_valid_advance_w;
            patch_prepared_row_valid_w = 1'b1;
            patch_prepared_slot_y_w = (patch_origin_top_rows_r != 0) ?
                patch_crossed_origin_slot_w : patch_continued_origin_slot_w;
            case ((patch_origin_top_rows_r != 0) ?
                  patch_crossed_origin_slot_w : patch_continued_origin_slot_w)
                1: patch_prepared_row_base_w = 1*MAX_DST_W;
                2: patch_prepared_row_base_w = 2*MAX_DST_W;
                3: patch_prepared_row_base_w = 3*MAX_DST_W;
                4: patch_prepared_row_base_w = 4*MAX_DST_W;
                5: patch_prepared_row_base_w = 5*MAX_DST_W;
                6: patch_prepared_row_base_w = 6*MAX_DST_W;
                7: patch_prepared_row_base_w = 7*MAX_DST_W;
                8: patch_prepared_row_base_w = 8*MAX_DST_W;
                default: patch_prepared_row_base_w = 0;
            endcase
        end else begin
            patch_prepared_top_rows_w = 0;
            patch_prepared_valid_rows_w = 0;
            patch_prepared_row_valid_w = 1'b0;
            patch_prepared_slot_y_w = 0;
            patch_prepared_row_base_w = 0;
        end
    end

    always @* begin
        patch_zero_w = !((patch_scan_x_r >= 0) &&
                         (patch_scan_x_r < dst_w_r) && patch_row_valid_r);
    end

    wire band_ready_w = (band_need_real_r < 0) ||
                        (loaded_valid_r && (loaded_last_y_r >= band_need_real_r)) ||
                        resize_last_seen_r;
    assign resize_m_ready_w = (state_r == ST_FILL) && !band_ready_w;
    wire resize_m_fire_w = resize_m_valid_w && resize_m_ready_w;

    wire pack_start_ready_w,pack_done_w,pack_busy_w,pack_s_ready_w;
    wire pack_start_valid_w = (state_r == ST_PACK_START);
    wire pack_s_valid_w = patch_pipe_valid_r;
    wire pack_s_last_w = patch_pipe_last_r;
    wire patch_coord_last_w = (patch_x_r == patch_w_r-1'b1) &&
                              (patch_y_r == patch_h_r-1'b1);
    wire pack_s_fire_w = pack_s_valid_w && pack_s_ready_w;
    wire patch_mem_ready_w = !patch_pipe_valid_r || pack_s_ready_w;
    wire patch_mem_transfer_w = patch_addr_valid_r && patch_mem_ready_w;
    wire patch_addr_ready_w = !patch_addr_valid_r || patch_mem_transfer_w;
    wire patch_issue_w = (state_r == ST_PACK) && !patch_issue_done_r &&
                         patch_addr_ready_w;
    wire pack_abort_w = resize_done_w && (resize_status_w != 4'd0);

    bbl_resize_line_tdp #(.DEPTH(LINEBUF_DEPTH),.ADDR_W(LINEBUF_ADDR_W)) u_linebuf (
        .clk(clk),.a_we_i(resize_m_fire_w),
        .a_addr_i(resize_line_addr_r),
        .a_wdata_i(resize_m_pixel_w),.a_rdata_o(),
        .b_en_i(patch_mem_transfer_w),.b_addr_i(patch_addr_r),
        .b_rdata_o(linebuf_read_data_w));

    bbl_preprocess_packer128 #(.BANKS(BANKS),.DEPTH(DEPTH),.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_packer (
        .clk(clk),.rst_n(rst_n),.start_valid_i(pack_start_valid_w),.start_ready_o(pack_start_ready_w),
        .dst_bank_i(bank_r),.base_row_i(base_r),.bytes_per_pixel_i(channels_r),
        .abort_i(pack_abort_w),.s_valid_i(pack_s_valid_w),.s_ready_o(pack_s_ready_w),
        .s_pixel_i(patch_pipe_zero_r ? 24'd0 : linebuf_read_data_w),.s_last_i(pack_s_last_w),
        .wr_valid_o(wr_valid_o),.wr_ready_i(wr_ready_i),.wr_bank_o(wr_bank_o),
        .wr_row_o(wr_row_o),.wr_data_o(wr_data_o),.wr_strb_o(wr_strb_o),
        .busy_o(pack_busy_w),.done_valid_o(pack_done_w));

    assign tile_reserve_valid_o = (state_r == ST_RESERVE);
    assign tile_reserve_bank_o = bank_r;
    assign publish_valid_o = (state_r == ST_PUBLISH);
    assign publish_token_o = token_base_r + tile_index_r[7:0];
    assign publish_tile_index_o = tile_index_r;
    assign publish_bank_o = bank_r;
    assign publish_base_row_o = base_r;
    assign publish_rows_o = patch_rows_w;
    assign publish_out_x_o = tile_x_r;
    assign publish_out_y_o = tile_y_r;
    assign publish_out_w_o = tile_actual_w_r;
    assign publish_out_h_o = tile_actual_h_r;
    assign publish_patch_w_o = patch_w_r;
    assign publish_patch_h_o = patch_h_r;
    assign publish_channels_o = channels_r;
    assign publish_last_o = tile_last_w;
    assign completion_valid_o = (state_r == ST_COMPLETE);
    assign completion_tag_o = tag_r;
    assign completion_status_o = status_r;
    assign busy_o = (state_r != ST_IDLE) || (q_count_w != 0) || resize_busy_w || pack_busy_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= ST_IDLE;
            tag_r <= 0; token_base_r <= 0; bank_r <= 0; base_r <= 0;
            channels_r <= 0; status_r <= STATUS_OK;
            dst_w_r <= 0; dst_h_r <= 0; conv_out_w_r <= 0; conv_out_h_r <= 0;
            kernel_w_r <= 0; kernel_h_r <= 0; stride_w_r <= 0; stride_h_r <= 0;
            conv_pad_left_r <= 0; conv_pad_top_r <= 0;
            tile_cfg_w_r <= 0; tile_cfg_h_r <= 0;
            tile_x_r <= 0; tile_y_r <= 0; tile_index_r <= 0;
            tile_actual_w_r <= 0; tile_actual_h_r <= 0;
            patch_w_r <= 0; patch_h_r <= 0;
            patch_x_r <= 0; patch_y_r <= 0;
            band_actual_h_r <= 0; band_next_actual_h_r <= 0;
            band_remaining_r <= 0; band_next_remaining_r <= 0;
            band_delta_r <= 0; band_next_delta_r <= 0;
            band_need_end_r <= -1; band_need_real_r <= -1;
            band_next_end_r <= -1; band_next_real_r <= -1;
            loaded_valid_r <= 1'b0; loaded_last_y_r <= 0;
            resize_last_seen_r <= 1'b0; resize_done_seen_r <= 1'b0;
            resize_line_slot_r <= 0;
            resize_line_row_base_r <= 0;
            resize_line_addr_r <= 0;
            patch_addr_valid_r <= 1'b0; patch_addr_zero_r <= 1'b0;
            patch_addr_last_r <= 1'b0; patch_addr_r <= 0;
            patch_pipe_valid_r <= 1'b0; patch_pipe_zero_r <= 1'b0;
            patch_pipe_last_r <= 1'b0; patch_issue_done_r <= 1'b0;
            patch_origin_x_r <= 0;
            patch_scan_x_r <= 0;
            patch_origin_top_rows_r <= 0; patch_origin_valid_rows_r <= 0;
            patch_origin_row_valid_r <= 1'b0; patch_origin_slot_y_r <= 0;
            patch_origin_row_base_r <= 0;
            patch_next_origin_top_rows_r <= 0; patch_next_origin_valid_rows_r <= 0;
            patch_next_origin_row_valid_r <= 1'b0;
            patch_next_origin_slot_y_r <= 0; patch_next_origin_row_base_r <= 0;
            patch_top_rows_left_r <= 0; patch_valid_rows_left_r <= 0;
            patch_row_valid_r <= 1'b0; patch_slot_y_r <= 0;
            patch_row_base_r <= 0; patch_row_start_addr_r <= 0;
            patch_start_x_offset_r <= 0; patch_scan_addr_r <= 0;
        end else begin
            // Prepare the next descriptor in three short stages while the
            // current tile is already flowing through reserve/pack.
            if (state_r == ST_FILL) begin
                band_next_actual_h_r <= band_prepare_actual_h_w;
                band_next_remaining_r <= band_prepare_remaining_w;
                band_next_delta_r <= band_prepare_delta_w;
                patch_next_origin_top_rows_r <= patch_prepared_top_rows_w;
                patch_next_origin_valid_rows_r <= patch_prepared_valid_rows_w;
                patch_next_origin_row_valid_r <= patch_prepared_row_valid_w;
                patch_next_origin_slot_y_r <= patch_prepared_slot_y_w;
                patch_next_origin_row_base_r <= patch_prepared_row_base_w;
            end
            if (state_r == ST_RESERVE)
                band_next_end_r <= band_need_end_r +
                                   $signed({23'd0,band_next_delta_r});
            if (state_r == ST_PACK_START) begin
                if (band_next_end_r < 0)
                    band_next_real_r <= -1;
                else if (band_next_end_r >= $signed({1'b0,dst_h_r}))
                    band_next_real_r <= $signed({16'd0,dst_h_r}) - 1;
                else
                    band_next_real_r <= band_next_end_r;
            end
            if (band_load_next_row_w) begin
                band_actual_h_r <= band_next_actual_h_r;
                band_remaining_r <= band_next_remaining_r;
                band_delta_r <= band_next_delta_r;
                band_need_end_r <= band_next_end_r;
                band_need_real_r <= band_next_real_r;
                patch_origin_top_rows_r <= patch_next_origin_top_rows_r;
                patch_origin_valid_rows_r <= patch_next_origin_valid_rows_r;
                patch_origin_row_valid_r <= patch_next_origin_row_valid_r;
                patch_origin_slot_y_r <= patch_next_origin_slot_y_r;
                patch_origin_row_base_r <= patch_next_origin_row_base_r;
            end
            // S53: metadata is safe to pre-load whenever the FIFO head is
            // valid.  It must not share the q_bad/resize-ready launch CE cone;
            // invalid heads are rejected later and their metadata is unused.
            if ((state_r == ST_IDLE) && q_valid_w) begin
                tile_actual_w_r <=
                    ({1'b0,q_conv_out_w_w} >= {12'd0,q_tile_out_w_w}) ?
                        q_tile_out_w_w : q_conv_out_w_w[4:0];
                tile_actual_h_r <= q_first_band_actual_h_w;
                band_actual_h_r <= q_first_band_actual_h_w;
                band_remaining_r <= q_after_first_remaining_w;
                band_delta_r <= q_first_band_actual_h_w * q_stride_h_w;
                band_need_end_r <= q_first_band_end_w;
                band_need_real_r <= q_first_band_real_w;
                patch_origin_top_rows_r <= {12'd0,q_conv_pad_top_w};
                patch_origin_valid_rows_r <= q_dst_h_w;
                patch_origin_row_valid_r <=
                    (q_conv_pad_top_w == 0) && (q_dst_h_w != 0);
                patch_origin_slot_y_r <= 0;
                patch_origin_row_base_r <= 0;
            end
            if (resize_done_w) begin
                resize_done_seen_r <= 1'b1;
                if (resize_status_w != 4'd0)
                    status_r <= (resize_status_w == 4'd1) ? STATUS_BAD_CFG : STATUS_STREAM;
            end
            if (launch_w) begin
                resize_line_slot_r <= 0;
                resize_line_row_base_r <= 0;
                resize_line_addr_r <= 0;
            end
            if (resize_m_fire_w) begin
                if (resize_m_x_w == dst_w_r-1'b1) begin
                    loaded_valid_r <= 1'b1;
                    loaded_last_y_r <= resize_m_y_w;
                    if (resize_line_slot_r == MAX_PATCH_H-1) begin
                        resize_line_slot_r <= 0;
                        resize_line_row_base_r <= 0;
                        resize_line_addr_r <= 0;
                    end else begin
                        resize_line_slot_r <= resize_line_slot_r + 1'b1;
                        resize_line_row_base_r <= resize_line_row_base_r + MAX_DST_W;
                        resize_line_addr_r <= resize_line_row_base_r + MAX_DST_W;
                    end
                end else begin
                    resize_line_addr_r <= resize_line_addr_r + 1'b1;
                end
                if (resize_m_last_w)
                    resize_last_seen_r <= 1'b1;
            end

            case ({patch_issue_w,patch_mem_transfer_w})
                2'b10,2'b11: begin
                    patch_addr_valid_r <= 1'b1;
                    patch_addr_zero_r <= patch_zero_w;
                    patch_addr_last_r <= patch_coord_last_w;
                    patch_addr_r <= patch_scan_addr_r;
                end
                2'b01: patch_addr_valid_r <= 1'b0;
                default: patch_addr_valid_r <= patch_addr_valid_r;
            endcase
            case ({patch_mem_transfer_w,pack_s_fire_w})
                2'b10,2'b11: begin
                    patch_pipe_valid_r <= 1'b1;
                    patch_pipe_zero_r <= patch_addr_zero_r;
                    patch_pipe_last_r <= patch_addr_last_r;
                end
                2'b01: patch_pipe_valid_r <= 1'b0;
                default: patch_pipe_valid_r <= patch_pipe_valid_r;
            endcase
            if (patch_issue_w) begin
                if (patch_coord_last_w) begin
                    patch_issue_done_r <= 1'b1;
                end else if (patch_x_r == patch_w_r-1'b1) begin
                    patch_x_r <= 0;
                    patch_y_r <= patch_y_r + 1'b1;
                    patch_scan_x_r <= patch_origin_x_r;
                    if (patch_top_rows_left_r != 16'd0) begin
                        patch_top_rows_left_r <= patch_top_rows_left_r - 1'b1;
                        if (patch_top_rows_left_r == 16'd1)
                            patch_row_valid_r <= (patch_valid_rows_left_r != 16'd0);
                    end else if (patch_valid_rows_left_r != 16'd0) begin
                        patch_valid_rows_left_r <= patch_valid_rows_left_r - 1'b1;
                        patch_row_valid_r <= (patch_valid_rows_left_r > 16'd1);
                    end else begin
                        patch_row_valid_r <= 1'b0;
                    end
                    patch_slot_y_r <= patch_next_slot_y_w;
                    patch_row_base_r <= patch_next_row_base_w;
                    patch_row_start_addr_r <= patch_next_row_start_w;
                    patch_scan_addr_r <= patch_next_row_start_w;
                end else begin
                    patch_x_r <= patch_x_r + 1'b1;
                    patch_scan_x_r <= patch_scan_x_r + 32'sd1;
                    if (patch_row_valid_r) begin
                        if (patch_scan_x_r < 0)
                            patch_scan_addr_r <= patch_row_base_r;
                        else if (patch_scan_x_r + 1 < dst_w_r)
                            patch_scan_addr_r <= patch_scan_addr_r + 1'b1;
                        else
                            patch_scan_addr_r <= 0;
                    end else begin
                        patch_scan_addr_r <= 0;
                    end
                end
            end

            case (state_r)
                ST_IDLE: begin
                    resize_done_seen_r <= 1'b0;
                    resize_last_seen_r <= 1'b0;
                    if (launch_w || reject_w) begin
                        tag_r <= q_tag_w;
                        token_base_r <= q_token_w;
                        bank_r <= q_bank_w;
                        base_r <= q_base_w;
                        channels_r <= q_channels_w;
                        dst_w_r <= q_dst_w_w;
                        dst_h_r <= q_dst_h_w;
                        conv_out_w_r <= q_conv_out_w_w;
                        conv_out_h_r <= q_conv_out_h_w;
                        kernel_w_r <= q_kernel_w_w;
                        kernel_h_r <= q_kernel_h_w;
                        stride_w_r <= q_stride_w_w;
                        stride_h_r <= q_stride_h_w;
                        conv_pad_left_r <= q_conv_pad_left_w;
                        conv_pad_top_r <= q_conv_pad_top_w;
                        tile_cfg_w_r <= q_tile_out_w_w;
                        tile_cfg_h_r <= q_tile_out_h_w;
                        // S56: tile coordinates are retained across launch; they
                        // are cleared when the prior command retires below.  This
                        // keeps cfg validation out of the tile_x/tile_y CE cone.
                        // S54: tile_index is not consumed until publish.  Reset
                        // it at the first PACK_START instead of driving its CE
                        // from the deep config launch validation cone.
                        // S55: loaded-row state is cleared when the previous
                        // command retires, before the next command can launch.
                        // Do not let cfg validation drive its CE here.
                        status_r <= reject_w ? STATUS_BAD_CFG : STATUS_OK;
                        state_r <= reject_w ? ST_COMPLETE : ST_FILL;
                    end
                end
                ST_FILL: begin
                    if (status_r != STATUS_OK && resize_done_seen_r)
                        state_r <= ST_COMPLETE;
                    else if (band_ready_w)
                        state_r <= ST_RESERVE;
                    else if (resize_m_fire_w && (resize_m_x_w == dst_w_r-1'b1) &&
                             (resize_m_y_w >= band_need_real_r))
                        state_r <= ST_RESERVE;
                end
                ST_RESERVE: begin
                    patch_w_r <= patch_prepare_w_w;
                    patch_h_r <= patch_prepare_h_w;
                    if (tile_reserve_ready_i) begin
                        patch_origin_x_r <= patch_origin_x_calc_w;
                        state_r <= ST_PACK_START;
                    end
                end
                ST_PACK_START: if (pack_start_ready_w) begin
                    if ((tile_x_r == 0) && (tile_y_r == 0))
                        tile_index_r <= 0;
                    patch_x_r <= 0;
                    patch_y_r <= 0;
                    patch_scan_x_r <= patch_origin_x_r;
                    patch_top_rows_left_r <= patch_origin_top_rows_r;
                    patch_valid_rows_left_r <= patch_origin_valid_rows_r;
                    patch_row_valid_r <= patch_origin_row_valid_r;
                    patch_slot_y_r <= patch_origin_slot_y_r;
                    patch_row_base_r <= patch_origin_row_base_r;
                    patch_row_start_addr_r <= patch_init_addr_w;
                    patch_start_x_offset_r <= patch_init_x_offset_w;
                    patch_scan_addr_r <= patch_init_addr_w;
                    patch_addr_valid_r <= 1'b0;
                    patch_pipe_valid_r <= 1'b0;
                    patch_issue_done_r <= 1'b0;
                    state_r <= ST_PACK;
                end
                ST_PACK: if (pack_s_fire_w) begin
                    if (pack_s_last_w)
                        state_r <= ST_WAIT_PACK;
                end
                ST_WAIT_PACK: if (pack_done_w) begin
                    if (status_r == STATUS_OK)
                        state_r <= ST_PUBLISH;
                    else
                        state_r <= ST_COMPLETE;
                end
                // A zero-latency consumer may retire a tile in the same cycle
                // that it accepts the publish record.  Preserve that legal pulse.
                ST_PUBLISH: if (publish_ready_i)
                    state_r <= tile_consumed_i ? ST_ADVANCE : ST_CONSUMED;
                ST_CONSUMED: if (tile_consumed_i)
                    state_r <= ST_ADVANCE;
                ST_ADVANCE: begin
                    if (tile_last_w) begin
                        if (resize_done_seen_r || resize_done_w)
                            state_r <= ST_COMPLETE;
                        else
                            state_r <= ST_WAIT_DONE;
                    end else if (tile_row_advance_w) begin
                        tile_x_r <= 0;
                        tile_y_r <= tile_y_r + band_actual_h_r;
                        tile_actual_w_r <= tile_first_actual_w_w;
                        tile_actual_h_r <= band_next_actual_h_r;
                        tile_index_r <= tile_index_r + 1'b1;
                        state_r <= ST_FILL;
                    end else begin
                        tile_x_r <= tile_end_x_w[15:0];
                        tile_actual_w_r <= tile_next_actual_w_w;
                        tile_index_r <= tile_index_r + 1'b1;
                        state_r <= ST_RESERVE;
                    end
                end
                ST_WAIT_DONE: if (resize_done_w || resize_done_seen_r) state_r <= ST_COMPLETE;
                ST_COMPLETE: if (completion_ready_i) begin
                    loaded_valid_r <= 1'b0;
                    loaded_last_y_r <= 0;
                    // S56: clear command-local tile coordinates at retirement.
                    tile_x_r <= 0;
                    tile_y_r <= 0;
                    state_r <= ST_IDLE;
                end
                default: begin status_r <= STATUS_STREAM; state_r <= ST_COMPLETE; end
            endcase
        end
    end
endmodule
