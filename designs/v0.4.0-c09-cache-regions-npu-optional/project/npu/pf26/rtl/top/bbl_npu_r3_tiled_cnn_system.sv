`timescale 1ns/1ps

// R3m Buckyball-Lite tiled CNN functional shell.
//
// The Preprocess Ball consumes a source raster once, keeps only a bounded set
// of resized rows, and materializes one exact Conv halo patch at a time in a
// resident scratchpad bank.  The generic descriptor fabric then lowers and
// computes that patch.  tile_consumed_i is the fence that permits the next
// patch to overwrite the producer bank.
//
// Reservation is atomic with respect to the core scoreboard: a pending tile
// reservation is presented to the core before ready is returned, so a queued
// descriptor cannot acquire the same bank on the reservation edge.
module bbl_npu_r3_tiled_cnn_system #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 8,
    parameter integer LOCAL_DEPTH = 4,
    parameter integer COMP_DEPTH = 8,
    parameter integer PP_CMD_DEPTH = 2,
    parameter integer MAX_SRC_W = 1920,
    parameter integer MAX_DST_W = 640,
    parameter integer MAX_PATCH_H = 34,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH),
    parameter integer BALL_IMPL = 0,
    parameter integer IM2COL_ROW_CACHE = 0,
    parameter integer S2_SHADOW_A = 0,
    parameter integer INTERNAL_K_PANEL = 0,
    parameter integer WEIGHT_PACKET_REUSE = 0
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [127:0]         cmd_desc_i,
    input  wire [8:0]           cmd_panel_k_i,
    input wire cmd_weight_reuse_i, cmd_weight_epoch_i,
    input wire weight_cache_kill_i, weight_cache_live_epoch_i,


    input  wire                 pp_cfg_valid_i,
    output wire                 pp_cfg_ready_o,
    input  wire [7:0]           pp_cfg_tag_i,
    input  wire [7:0]           pp_cfg_token_base_i,
    input  wire [BANK_W-1:0]    pp_cfg_patch_bank_i,
    input  wire [ADDR_W-1:0]    pp_cfg_patch_base_row_i,
    input  wire [1:0]           pp_cfg_channels_i,
    input  wire [15:0]          pp_cfg_src_w_i,
    input  wire [15:0]          pp_cfg_src_h_i,
    input  wire [15:0]          pp_cfg_crop_x_i,
    input  wire [15:0]          pp_cfg_crop_y_i,
    input  wire [15:0]          pp_cfg_crop_w_i,
    input  wire [15:0]          pp_cfg_crop_h_i,
    input  wire [15:0]          pp_cfg_resize_w_i,
    input  wire [15:0]          pp_cfg_resize_h_i,
    input  wire [15:0]          pp_cfg_dst_w_i,
    input  wire [15:0]          pp_cfg_dst_h_i,
    input  wire [15:0]          pp_cfg_resize_pad_left_i,
    input  wire [15:0]          pp_cfg_resize_pad_top_i,
    input  wire [31:0]          pp_cfg_step_x_q16_i,
    input  wire [31:0]          pp_cfg_step_y_q16_i,
    input  wire                 pp_cfg_swap_rb_i,
    input  wire signed [31:0]   pp_cfg_quant_mul_i,
    input  wire [5:0]           pp_cfg_quant_shift_i,
    input  wire signed [15:0]   pp_cfg_zero_point_i,
    input  wire [23:0]          pp_cfg_pad_pixel_i,
    input  wire [3:0]           pp_cfg_kernel_w_i,
    input  wire [3:0]           pp_cfg_kernel_h_i,
    input  wire [3:0]           pp_cfg_stride_w_i,
    input  wire [3:0]           pp_cfg_stride_h_i,
    input  wire [3:0]           pp_cfg_conv_pad_left_i,
    input  wire [3:0]           pp_cfg_conv_pad_top_i,
    input  wire [15:0]          pp_cfg_conv_out_w_i,
    input  wire [15:0]          pp_cfg_conv_out_h_i,
    input  wire [4:0]           pp_cfg_tile_out_w_i,
    input  wire [4:0]           pp_cfg_tile_out_h_i,

    input  wire                 pp_src_valid_i,
    output wire                 pp_src_ready_o,
    input  wire [23:0]          pp_src_pixel_i,
    input  wire                 pp_src_last_i,

    output wire                 pp_publish_valid_o,
    input  wire                 pp_publish_ready_i,
    output wire [7:0]           pp_publish_token_o,
    output wire [31:0]          pp_publish_tile_index_o,
    output wire [BANK_W-1:0]    pp_publish_bank_o,
    output wire [ADDR_W-1:0]    pp_publish_base_row_o,
    output wire [ADDR_W:0]      pp_publish_rows_o,
    output wire [15:0]          pp_publish_out_x_o,
    output wire [15:0]          pp_publish_out_y_o,
    output wire [4:0]           pp_publish_out_w_o,
    output wire [4:0]           pp_publish_out_h_o,
    output wire [7:0]           pp_publish_patch_w_o,
    output wire [7:0]           pp_publish_patch_h_o,
    output wire [1:0]           pp_publish_channels_o,
    output wire                 pp_publish_last_o,
    input  wire                 pp_tile_consumed_i,

    output wire                 completion_valid_o,
    input  wire                 completion_ready_i,
    output wire [7:0]           completion_tag_o,
    output wire [1:0]           completion_status_o,

    output wire                 dma_rd_cmd_valid_o,
    input  wire                 dma_rd_cmd_ready_i,
    output wire [31:0]          dma_rd_cmd_addr_o,
    output wire [15:0]          dma_rd_cmd_bytes_o,
    input  wire                 dma_rd_data_valid_i,
    output wire                 dma_rd_data_ready_o,
    input  wire [63:0]          dma_rd_data_i,
    input  wire [7:0]           dma_rd_keep_i,
    input  wire                 dma_rd_last_i,
    input  wire                 dma_rd_error_i,

    output wire                 dma_wr_cmd_valid_o,
    input  wire                 dma_wr_cmd_ready_i,
    output wire [31:0]          dma_wr_cmd_addr_o,
    output wire [15:0]          dma_wr_cmd_bytes_o,
    output wire                 dma_wr_data_valid_o,
    input  wire                 dma_wr_data_ready_i,
    output wire [63:0]          dma_wr_data_o,
    output wire [7:0]           dma_wr_keep_o,
    output wire                 dma_wr_last_o,
    input  wire                 dma_wr_error_i,

    output wire                 preprocess_busy_o,
    output wire                 preprocess_bank_owned_o,
    output wire [BANK_W-1:0]    preprocess_owned_bank_o,
    output wire                 load_busy_o,
    output wire                 compute_busy_o,
    output wire                 im2col_busy_o,
    output wire                 requant_busy_o,
    output wire                 tensor_busy_o,
    output wire                 pool_busy_o,
    output wire                 post_busy_o,
    output wire                 store_busy_o,
    output wire [63:0]          compute_active_cycles_o,
    output wire [BANKS-1:0]     bank_rd_busy_o,
    output wire [BANKS-1:0]     bank_wr_busy_o
);
    wire pp_tile_reserve_valid_w, pp_tile_reserve_ready_w;
    wire [BANK_W-1:0] pp_tile_reserve_bank_w;
    wire pp_wr_valid_w, pp_wr_ready_w;
    wire [BANK_W-1:0] pp_wr_bank_w;
    wire [ADDR_W-1:0] pp_wr_row_w;
    wire [127:0] pp_wr_data_w;
    wire [15:0] pp_wr_strb_w;
    wire pp_completion_valid_w, pp_completion_ready_w;
    wire [7:0] pp_completion_tag_w;
    wire [1:0] pp_completion_status_w;

    wire core_cmd_ready_w;
    wire [BANKS-1:0] core_bank_rd_busy_w;
    wire [BANKS-1:0] core_bank_wr_busy_w;
    wire [BANKS-1:0] core_bank_wr_busy_internal_w;

    reg owner_valid_r;
    reg [BANK_W-1:0] owner_bank_r;

    wire reserve_target_rd_busy_w = core_bank_rd_busy_w[pp_tile_reserve_bank_w];
    wire reserve_target_wr_busy_w = core_bank_wr_busy_internal_w[pp_tile_reserve_bank_w];
    assign pp_tile_reserve_ready_w = !owner_valid_r &&
                                     !reserve_target_rd_busy_w &&
                                     !reserve_target_wr_busy_w;
    wire reserve_fire_w = pp_tile_reserve_valid_w && pp_tile_reserve_ready_w;
    wire publish_fire_w = pp_publish_valid_o && pp_publish_ready_i;
    wire pp_completion_fire_w = pp_completion_valid_w && pp_completion_ready_w;

    // The pending request itself blocks same-cycle scoreboard allocation.
    wire core_ext_reserve_valid_w = owner_valid_r || pp_tile_reserve_valid_w;
    wire [BANK_W-1:0] core_ext_reserve_bank_w = owner_valid_r ?
                                                owner_bank_r : pp_tile_reserve_bank_w;

    wire core_cmd_valid_w = cmd_valid_i && !reserve_fire_w;
    assign cmd_ready_o = core_cmd_ready_w && !reserve_fire_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            owner_valid_r <= 1'b0;
            owner_bank_r <= {BANK_W{1'b0}};
        end else begin
            if (reserve_fire_w) begin
                owner_valid_r <= 1'b1;
                owner_bank_r <= pp_tile_reserve_bank_w;
            end else if (publish_fire_w ||
                         (pp_completion_fire_w && pp_completion_status_w != 2'd0)) begin
                owner_valid_r <= 1'b0;
            end
        end
    end

    assign preprocess_bank_owned_o = owner_valid_r;
    assign preprocess_owned_bank_o = owner_bank_r;
    assign bank_rd_busy_o = core_bank_rd_busy_w;
    assign bank_wr_busy_o = core_bank_wr_busy_w;

    bbl_preprocess_tiled_plane128 #(
        .BANKS(BANKS), .DEPTH(DEPTH), .CMD_DEPTH(PP_CMD_DEPTH),
        .MAX_SRC_W(MAX_SRC_W), .MAX_DST_W(MAX_DST_W),
        .MAX_PATCH_H(MAX_PATCH_H), .BANK_W(BANK_W), .ADDR_W(ADDR_W)
    ) u_preprocess (
        .clk(clk), .rst_n(rst_n),
        .cfg_valid_i(pp_cfg_valid_i), .cfg_ready_o(pp_cfg_ready_o),
        .cfg_tag_i(pp_cfg_tag_i), .cfg_out_token_base_i(pp_cfg_token_base_i),
        .cfg_out_bank_i(pp_cfg_patch_bank_i),
        .cfg_dst_base_row_i(pp_cfg_patch_base_row_i),
        .cfg_out_channels_i(pp_cfg_channels_i),
        .cfg_src_w_i(pp_cfg_src_w_i), .cfg_src_h_i(pp_cfg_src_h_i),
        .cfg_crop_x_i(pp_cfg_crop_x_i), .cfg_crop_y_i(pp_cfg_crop_y_i),
        .cfg_crop_w_i(pp_cfg_crop_w_i), .cfg_crop_h_i(pp_cfg_crop_h_i),
        .cfg_resize_w_i(pp_cfg_resize_w_i), .cfg_resize_h_i(pp_cfg_resize_h_i),
        .cfg_dst_w_i(pp_cfg_dst_w_i), .cfg_dst_h_i(pp_cfg_dst_h_i),
        .cfg_resize_pad_left_i(pp_cfg_resize_pad_left_i),
        .cfg_resize_pad_top_i(pp_cfg_resize_pad_top_i),
        .cfg_step_x_q16_i(pp_cfg_step_x_q16_i),
        .cfg_step_y_q16_i(pp_cfg_step_y_q16_i),
        .cfg_swap_rb_i(pp_cfg_swap_rb_i),
        .cfg_quant_mul_i(pp_cfg_quant_mul_i),
        .cfg_quant_shift_i(pp_cfg_quant_shift_i),
        .cfg_zero_point_i(pp_cfg_zero_point_i),
        .cfg_pad_pixel_i(pp_cfg_pad_pixel_i),
        .cfg_kernel_w_i(pp_cfg_kernel_w_i), .cfg_kernel_h_i(pp_cfg_kernel_h_i),
        .cfg_stride_w_i(pp_cfg_stride_w_i), .cfg_stride_h_i(pp_cfg_stride_h_i),
        .cfg_conv_pad_left_i(pp_cfg_conv_pad_left_i),
        .cfg_conv_pad_top_i(pp_cfg_conv_pad_top_i),
        .cfg_conv_out_w_i(pp_cfg_conv_out_w_i),
        .cfg_conv_out_h_i(pp_cfg_conv_out_h_i),
        .cfg_tile_out_w_i(pp_cfg_tile_out_w_i),
        .cfg_tile_out_h_i(pp_cfg_tile_out_h_i),
        .src_valid_i(pp_src_valid_i), .src_ready_o(pp_src_ready_o),
        .src_pixel_i(pp_src_pixel_i), .src_last_i(pp_src_last_i),
        .tile_reserve_valid_o(pp_tile_reserve_valid_w),
        .tile_reserve_ready_i(pp_tile_reserve_ready_w),
        .tile_reserve_bank_o(pp_tile_reserve_bank_w),
        .wr_valid_o(pp_wr_valid_w), .wr_ready_i(pp_wr_ready_w),
        .wr_bank_o(pp_wr_bank_w), .wr_row_o(pp_wr_row_w),
        .wr_data_o(pp_wr_data_w), .wr_strb_o(pp_wr_strb_w),
        .publish_valid_o(pp_publish_valid_o),
        .publish_ready_i(pp_publish_ready_i),
        .publish_token_o(pp_publish_token_o),
        .publish_tile_index_o(pp_publish_tile_index_o),
        .publish_bank_o(pp_publish_bank_o),
        .publish_base_row_o(pp_publish_base_row_o),
        .publish_rows_o(pp_publish_rows_o),
        .publish_out_x_o(pp_publish_out_x_o),
        .publish_out_y_o(pp_publish_out_y_o),
        .publish_out_w_o(pp_publish_out_w_o),
        .publish_out_h_o(pp_publish_out_h_o),
        .publish_patch_w_o(pp_publish_patch_w_o),
        .publish_patch_h_o(pp_publish_patch_h_o),
        .publish_channels_o(pp_publish_channels_o),
        .publish_last_o(pp_publish_last_o),
        .tile_consumed_i(pp_tile_consumed_i),
        .completion_valid_o(pp_completion_valid_w),
        .completion_ready_i(pp_completion_ready_w),
        .completion_tag_o(pp_completion_tag_w),
        .completion_status_o(pp_completion_status_w),
        .busy_o(preprocess_busy_o)
    );

    bbl_npu_r3_core #(
        .BANKS(BANKS), .DEPTH(DEPTH), .CMD_DEPTH(CMD_DEPTH),
        .LOCAL_DEPTH(LOCAL_DEPTH), .COMP_DEPTH(COMP_DEPTH),
        .BANK_W(BANK_W), .ADDR_W(ADDR_W), .HAS_EXT_SPAD_PORT(1),
        .BALL_IMPL(BALL_IMPL),
        .IM2COL_ROW_CACHE(IM2COL_ROW_CACHE),
        .S2_SHADOW_A(S2_SHADOW_A),
        .INTERNAL_K_PANEL(INTERNAL_K_PANEL),
        .WEIGHT_PACKET_REUSE(WEIGHT_PACKET_REUSE)
    ) u_core (
        .clk(clk), .rst_n(rst_n),
        .cmd_valid_i(core_cmd_valid_w), .cmd_ready_o(core_cmd_ready_w),
        .cmd_desc_i(cmd_desc_i),
        .cmd_panel_k_i(cmd_panel_k_i),
        .cmd_weight_reuse_i(cmd_weight_reuse_i),.cmd_weight_epoch_i(cmd_weight_epoch_i),
        .weight_cache_kill_i(weight_cache_kill_i),.weight_cache_live_epoch_i(weight_cache_live_epoch_i),
        .completion_valid_o(completion_valid_o),
        .completion_ready_i(completion_ready_i),
        .completion_tag_o(completion_tag_o),
        .completion_status_o(completion_status_o),
        .ext_spad_wr_valid_i(pp_wr_valid_w),
        .ext_spad_wr_ready_o(pp_wr_ready_w),
        .ext_spad_wr_bank_i(pp_wr_bank_w),
        .ext_spad_wr_row_i(pp_wr_row_w),
        .ext_spad_wr_data_i(pp_wr_data_w),
        .ext_spad_wr_strb_i(pp_wr_strb_w),
        .ext_bank_reserve_valid_i(core_ext_reserve_valid_w),
        .ext_bank_reserve_bank_i(core_ext_reserve_bank_w),
        .ext_completion_valid_i(pp_completion_valid_w),
        .ext_completion_ready_o(pp_completion_ready_w),
        .ext_completion_tag_i(pp_completion_tag_w),
        .ext_completion_status_i(pp_completion_status_w),
        .dma_rd_cmd_valid_o(dma_rd_cmd_valid_o),
        .dma_rd_cmd_ready_i(dma_rd_cmd_ready_i),
        .dma_rd_cmd_addr_o(dma_rd_cmd_addr_o),
        .dma_rd_cmd_bytes_o(dma_rd_cmd_bytes_o),
        .dma_rd_data_valid_i(dma_rd_data_valid_i),
        .dma_rd_data_ready_o(dma_rd_data_ready_o),
        .dma_rd_data_i(dma_rd_data_i),
        .dma_rd_keep_i(dma_rd_keep_i),
        .dma_rd_last_i(dma_rd_last_i), .dma_rd_error_i(dma_rd_error_i),
        .dma_wr_cmd_valid_o(dma_wr_cmd_valid_o),
        .dma_wr_cmd_ready_i(dma_wr_cmd_ready_i),
        .dma_wr_cmd_addr_o(dma_wr_cmd_addr_o),
        .dma_wr_cmd_bytes_o(dma_wr_cmd_bytes_o),
        .dma_wr_data_valid_o(dma_wr_data_valid_o),
        .dma_wr_data_ready_i(dma_wr_data_ready_i),
        .dma_wr_data_o(dma_wr_data_o),
        .dma_wr_keep_o(dma_wr_keep_o),
        .dma_wr_last_o(dma_wr_last_o), .dma_wr_error_i(dma_wr_error_i),
        .load_busy_o(load_busy_o), .compute_busy_o(compute_busy_o),
        .im2col_busy_o(im2col_busy_o), .requant_busy_o(requant_busy_o),
        .tensor_busy_o(tensor_busy_o), .pool_busy_o(pool_busy_o),
        .post_busy_o(post_busy_o), .store_busy_o(store_busy_o),
        .compute_active_cycles_o(compute_active_cycles_o),
        .bank_rd_busy_o(core_bank_rd_busy_w),
        .bank_wr_busy_o(core_bank_wr_busy_w),
        .bank_wr_busy_internal_o(core_bank_wr_busy_internal_w)
    );

`ifndef SYNTHESIS
    always @(posedge clk) if (rst_n) begin
        if (pp_wr_valid_w && pp_wr_ready_w && !owner_valid_r)
            $display("BBL_R3_TILED_CNN error: patch write accepted without bank ownership");
        if (owner_valid_r && pp_wr_valid_w && pp_wr_bank_w != owner_bank_r)
            $display("BBL_R3_TILED_CNN error: patch bank changed while owned");
    end
`endif
endmodule
