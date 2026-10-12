`timescale 1ns/1ps

// R3d independent Preprocess Ball.
//
// The CPU/runtime lowers one preprocessing operation into this wide typed
// command.  A small local FIFO decouples command issue from pixel execution.
// Source pixels use ready/valid; output bytes are written directly to one
// resident scratchpad bank.  A publish token is emitted only after the final
// 128-bit write has been accepted, so IM2COL/Conv1 may consume the tensor
// without an intermediate DDR store.
module bbl_preprocess_plane128 #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 2,
    parameter integer MAX_SRC_W = 1920,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cfg_valid_i,
    output wire                 cfg_ready_o,
    input  wire [7:0]           cfg_tag_i,
    input  wire [7:0]           cfg_out_token_i,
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
    input  wire [15:0]          cfg_pad_left_i,
    input  wire [15:0]          cfg_pad_top_i,
    input  wire [31:0]          cfg_step_x_q16_i,
    input  wire [31:0]          cfg_step_y_q16_i,
    input  wire                 cfg_swap_rb_i,
    input  wire signed [31:0]   cfg_quant_mul_i,
    input  wire [5:0]           cfg_quant_shift_i,
    input  wire signed [15:0]   cfg_zero_point_i,
    input  wire [23:0]          cfg_pad_pixel_i,

    input  wire                 src_valid_i,
    output wire                 src_ready_o,
    input  wire [23:0]          src_pixel_i,
    input  wire                 src_last_i,

    output wire                 wr_valid_o,
    input  wire                 wr_ready_i,
    output wire [BANK_W-1:0]    wr_bank_o,
    output wire [ADDR_W-1:0]    wr_row_o,
    output wire [127:0]         wr_data_o,
    output wire [15:0]          wr_strb_o,

    output wire                 publish_valid_o,
    input  wire                 publish_ready_i,
    output wire [7:0]           publish_token_o,
    output wire [BANK_W-1:0]    publish_bank_o,
    output wire [ADDR_W-1:0]    publish_base_row_o,
    output wire [ADDR_W:0]      publish_rows_o,
    output wire [15:0]          publish_width_o,
    output wire [15:0]          publish_height_o,
    output wire [1:0]           publish_channels_o,

    output wire                 completion_valid_o,
    input  wire                 completion_ready_i,
    output wire [7:0]           completion_tag_o,
    output wire [1:0]           completion_status_o,

    output wire                 active_write_valid_o,
    output wire [BANK_W-1:0]    active_write_bank_o,
    output wire                 busy_o
);
    localparam integer CFG_W = 8+8+BANK_W+ADDR_W+2 + 16*12 + 32*2 + 1+32+6+16+24;
    localparam [2:0] TOP_IDLE = 3'd0;
    localparam [2:0] TOP_RUN = 3'd1;
    localparam [2:0] TOP_WAIT_PACK = 3'd2;
    localparam [2:0] TOP_PUBLISH = 3'd3;
    localparam [2:0] TOP_COMPLETE = 3'd4;
    localparam [1:0] STATUS_OK = 2'd0;
    localparam [1:0] STATUS_BAD_CFG = 2'd1;
    localparam [1:0] STATUS_STREAM = 2'd2;

    wire [CFG_W-1:0] cfg_in_data_w = {
        cfg_tag_i,cfg_out_token_i,cfg_out_bank_i,cfg_dst_base_row_i,cfg_out_channels_i,
        cfg_src_w_i,cfg_src_h_i,cfg_crop_x_i,cfg_crop_y_i,cfg_crop_w_i,cfg_crop_h_i,
        cfg_resize_w_i,cfg_resize_h_i,cfg_dst_w_i,cfg_dst_h_i,cfg_pad_left_i,cfg_pad_top_i,
        cfg_step_x_q16_i,cfg_step_y_q16_i,cfg_swap_rb_i,cfg_quant_mul_i,
        cfg_quant_shift_i,cfg_zero_point_i,cfg_pad_pixel_i};
    wire [CFG_W-1:0] q_data_w;
    wire q_valid_w,q_ready_w;
    wire [$clog2(CMD_DEPTH+1)-1:0] q_count_w;
    bbl_fifo #(.WIDTH(CFG_W),.DEPTH(CMD_DEPTH)) u_cfg_fifo (
        .clk(clk),.rst_n(rst_n),.in_valid_i(cfg_valid_i),.in_ready_o(cfg_ready_o),
        .in_data_i(cfg_in_data_w),.out_valid_o(q_valid_w),.out_ready_i(q_ready_w),
        .out_data_o(q_data_w),.count_o(q_count_w));

    wire [7:0] q_tag_w,q_token_w;
    wire [BANK_W-1:0] q_bank_w;
    wire [ADDR_W-1:0] q_base_w;
    wire [1:0] q_channels_w;
    wire [15:0] q_src_w_w,q_src_h_w,q_crop_x_w,q_crop_y_w,q_crop_w_w,q_crop_h_w;
    wire [15:0] q_resize_w_w,q_resize_h_w,q_dst_w_w,q_dst_h_w,q_pad_left_w,q_pad_top_w;
    wire [31:0] q_step_x_w,q_step_y_w;
    wire q_swap_w;
    wire signed [31:0] q_quant_mul_w;
    wire [5:0] q_quant_shift_w;
    wire signed [15:0] q_zero_point_w;
    wire [23:0] q_pad_pixel_w;
    assign {q_tag_w,q_token_w,q_bank_w,q_base_w,q_channels_w,
            q_src_w_w,q_src_h_w,q_crop_x_w,q_crop_y_w,q_crop_w_w,q_crop_h_w,
            q_resize_w_w,q_resize_h_w,q_dst_w_w,q_dst_h_w,q_pad_left_w,q_pad_top_w,
            q_step_x_w,q_step_y_w,q_swap_w,q_quant_mul_w,q_quant_shift_w,
            q_zero_point_w,q_pad_pixel_w} = q_data_w;

    wire [31:0] q_pixels_w = q_dst_w_w * q_dst_h_w;
    wire [33:0] q_bytes_w = q_pixels_w * q_channels_w;
    wire [33:0] q_rows_w = (q_bytes_w + 34'd15) >> 4;
    wire [33:0] q_end_row_w = {{(34-ADDR_W){1'b0}},q_base_w} + q_rows_w;
    wire q_bad_w = (q_bank_w >= BANKS) ||
                   ((q_channels_w != 2'd1) && (q_channels_w != 2'd3)) ||
                   (q_src_w_w == 0) || (q_src_h_w == 0) || (q_src_w_w > MAX_SRC_W) ||
                   (q_crop_w_w == 0) || (q_crop_h_w == 0) ||
                   (({1'b0,q_crop_x_w}+{1'b0,q_crop_w_w}) > {1'b0,q_src_w_w}) ||
                   (({1'b0,q_crop_y_w}+{1'b0,q_crop_h_w}) > {1'b0,q_src_h_w}) ||
                   (q_resize_w_w == 0) || (q_resize_h_w == 0) ||
                   (q_dst_w_w == 0) || (q_dst_h_w == 0) ||
                   (({1'b0,q_pad_left_w}+{1'b0,q_resize_w_w}) > {1'b0,q_dst_w_w}) ||
                   (({1'b0,q_pad_top_w}+{1'b0,q_resize_h_w}) > {1'b0,q_dst_h_w}) ||
                   (q_rows_w == 0) || (q_rows_w > DEPTH) || (q_end_row_w > DEPTH);

    reg [2:0] state_r;
    reg [7:0] tag_r,token_r;
    reg [BANK_W-1:0] bank_r;
    reg [ADDR_W-1:0] base_r;
    reg [ADDR_W:0] rows_r;
    reg [15:0] width_r,height_r;
    reg [1:0] channels_r,status_r;
    reg resize_done_seen_r,pack_done_seen_r;

    wire resize_cfg_ready_w,resize_valid_w,resize_ready_w,resize_last_w;
    wire [23:0] resize_pixel_w;
    wire resize_done_w;
    wire [3:0] resize_status_w;
    wire resize_busy_w;
    wire pack_start_ready_w,pack_done_w,pack_busy_w;
    wire sub_ready_w = resize_cfg_ready_w && pack_start_ready_w;
    wire launch_w = (state_r == TOP_IDLE) && q_valid_w && !q_bad_w && sub_ready_w;
    wire reject_w = (state_r == TOP_IDLE) && q_valid_w && q_bad_w;
    assign q_ready_w = launch_w || reject_w;
    wire pack_abort_w = resize_done_w && (resize_status_w != 4'd0);

    bbl_preprocess_resize_bilinear #(.MAX_SRC_W(MAX_SRC_W)) u_resize (
        .clk_i(clk),.rst_ni(rst_n),.cfg_valid_i(launch_w),.cfg_ready_o(resize_cfg_ready_w),
        .cfg_src_w_i(q_src_w_w),.cfg_src_h_i(q_src_h_w),
        .cfg_crop_x_i(q_crop_x_w),.cfg_crop_y_i(q_crop_y_w),
        .cfg_crop_w_i(q_crop_w_w),.cfg_crop_h_i(q_crop_h_w),
        .cfg_resize_w_i(q_resize_w_w),.cfg_resize_h_i(q_resize_h_w),
        .cfg_dst_w_i(q_dst_w_w),.cfg_dst_h_i(q_dst_h_w),
        .cfg_pad_left_i(q_pad_left_w),.cfg_pad_top_i(q_pad_top_w),
        .cfg_step_x_q16_i(q_step_x_w),.cfg_step_y_q16_i(q_step_y_w),
        .cfg_swap_rb_i(q_swap_w),.cfg_quant_mul_i(q_quant_mul_w),
        .cfg_quant_shift_i(q_quant_shift_w),.cfg_zero_point_i(q_zero_point_w),
        .cfg_pad_pixel_i(q_pad_pixel_w),.s_valid_i(src_valid_i),.s_ready_o(src_ready_o),
        .s_pixel_i(src_pixel_i),.s_last_i(src_last_i),.m_valid_o(resize_valid_w),
        .m_ready_i(resize_ready_w),.m_pixel_o(resize_pixel_w),.m_x_o(),.m_y_o(),
        .m_first_o(),.m_last_o(resize_last_w),.busy_o(resize_busy_w),
        .done_valid_o(resize_done_w),.done_status_o(resize_status_w));

    bbl_preprocess_packer128 #(.BANKS(BANKS),.DEPTH(DEPTH),.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_packer (
        .clk(clk),.rst_n(rst_n),.start_valid_i(launch_w),.start_ready_o(pack_start_ready_w),
        .dst_bank_i(q_bank_w),.base_row_i(q_base_w),.bytes_per_pixel_i(q_channels_w),
        .abort_i(pack_abort_w),.s_valid_i(resize_valid_w),.s_ready_o(resize_ready_w),
        .s_pixel_i(resize_pixel_w),.s_last_i(resize_last_w),.wr_valid_o(wr_valid_o),
        .wr_ready_i(wr_ready_i),.wr_bank_o(wr_bank_o),.wr_row_o(wr_row_o),
        .wr_data_o(wr_data_o),.wr_strb_o(wr_strb_o),.busy_o(pack_busy_w),
        .done_valid_o(pack_done_w));

    assign publish_valid_o = (state_r == TOP_PUBLISH);
    assign publish_token_o = token_r;
    assign publish_bank_o = bank_r;
    assign publish_base_row_o = base_r;
    assign publish_rows_o = rows_r;
    assign publish_width_o = width_r;
    assign publish_height_o = height_r;
    assign publish_channels_o = channels_r;
    assign completion_valid_o = (state_r == TOP_COMPLETE);
    assign completion_tag_o = tag_r;
    assign completion_status_o = status_r;
    assign active_write_valid_o = (state_r != TOP_IDLE) && (state_r != TOP_COMPLETE);
    assign active_write_bank_o = bank_r;
    assign busy_o = (state_r != TOP_IDLE) || (q_count_w != 0) || resize_busy_w || pack_busy_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= TOP_IDLE;
            tag_r <= 0; token_r <= 0; bank_r <= 0; base_r <= 0; rows_r <= 0;
            width_r <= 0; height_r <= 0; channels_r <= 0; status_r <= STATUS_OK;
            resize_done_seen_r <= 1'b0; pack_done_seen_r <= 1'b0;
        end else begin
            if (resize_done_w) begin
                resize_done_seen_r <= 1'b1;
                if (resize_status_w != 0)
                    status_r <= (resize_status_w == 4'd1) ? STATUS_BAD_CFG : STATUS_STREAM;
            end
            if (pack_done_w)
                pack_done_seen_r <= 1'b1;

            case (state_r)
                TOP_IDLE: begin
                    resize_done_seen_r <= 1'b0;
                    pack_done_seen_r <= 1'b0;
                    if (launch_w || reject_w) begin
                        tag_r <= q_tag_w;
                        token_r <= q_token_w;
                        bank_r <= q_bank_w;
                        base_r <= q_base_w;
                        rows_r <= q_rows_w[ADDR_W:0];
                        width_r <= q_dst_w_w;
                        height_r <= q_dst_h_w;
                        channels_r <= q_channels_w;
                        status_r <= reject_w ? STATUS_BAD_CFG : STATUS_OK;
                        state_r <= reject_w ? TOP_COMPLETE : TOP_RUN;
                    end
                end
                TOP_RUN: begin
                    if (resize_done_w || resize_done_seen_r) begin
                        if ((resize_done_w && (resize_status_w != 0)) ||
                            (resize_done_seen_r && (status_r != STATUS_OK)))
                            state_r <= TOP_COMPLETE;
                        else if (pack_done_seen_r || pack_done_w)
                            state_r <= TOP_PUBLISH;
                        else
                            state_r <= TOP_WAIT_PACK;
                    end
                end
                TOP_WAIT_PACK: if (pack_done_w || pack_done_seen_r) state_r <= TOP_PUBLISH;
                TOP_PUBLISH: if (publish_ready_i) state_r <= TOP_COMPLETE;
                TOP_COMPLETE: if (completion_ready_i) state_r <= TOP_IDLE;
                default: state_r <= TOP_IDLE;
            endcase
        end
    end
endmodule
