`timescale 1ns/1ps

module bbl_npu_r3_integrated_top #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 8,
    parameter integer LOCAL_DEPTH = 4,
    parameter integer COMP_DEPTH = 8,
    parameter integer PP_CMD_DEPTH = 2,
    parameter integer MAX_SRC_W = 1920,
    parameter integer MAX_DST_W = 640,
    parameter integer MAX_PATCH_H = 9,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH),
    parameter integer BALL_IMPL = 1,
    parameter integer IM2COL_ROW_CACHE = 4,
    parameter integer S2_SHADOW_A = 1,
    parameter integer LAYER_NONBLOCKING = 1,
    parameter integer LAYER_QUANT_CONFIG = 0,
    parameter integer LAYER_SCHEDULE_LEVEL = 2,
    parameter integer K_PANEL_AGGREGATE = 0,
    parameter integer WEIGHT_PACKET_REUSE = 1,
    parameter integer HAS_EXTERNAL_WEIGHT_KILL = 0,
    parameter [7:0] PP_TAG = 8'hEE
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [127:0]         cmd_desc_i,
    input wire external_weight_kill_i,

    input  wire                 layer_valid_i,
    output wire                 layer_ready_o,
    input  wire [7:0]           layer_id_i,
    input  wire [31:0]          layer_input_addr_i,
    input  wire [31:0]          layer_weight_addr_i,
    input  wire [31:0]          layer_bias_addr_i,
    input  wire [31:0]          layer_output_addr_i,
    input  wire [15:0]          layer_out_h_i,
    input  wire [15:0]          layer_out_w_i,
    input  wire [15:0]          layer_in_channels_i,
    input  wire [15:0]          layer_out_channels_i,
    input  wire [3:0]           layer_kernel_i,
    input  wire [3:0]           layer_stride_i,
    input  wire                 layer_activation_i,
    input  wire                 layer_quant_enable_i,
    input  wire [4:0]           layer_quant_shift_i,
    input  wire [7:0]           layer_quant_zero_point_i,
    input  wire [7:0]           layer_quant_clamp_min_i,
    input  wire [7:0]           layer_quant_clamp_max_i,
    input  wire                 layer_quant_relu_i,
    output wire                 layer_done_valid_o,
    input  wire                 layer_done_ready_i,
    output wire [7:0]           layer_done_id_o,
    output wire [1:0]           layer_done_status_o,
    output wire                 layer_busy_o,
    output wire [31:0]          layer_issued_count_o,
    output wire [31:0]          layer_completed_count_o,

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
    wire         layer_cmd_valid_w;
    wire         layer_cmd_ready_w;
    wire [127:0] layer_cmd_desc_w;
    wire [8:0] layer_cmd_panel_k_w;
    wire layer_cmd_weight_reuse_w;
    wire         layer_completion_ready_w;
    wire         layer_busy_w;
    wire         core_cmd_valid_w;
    wire         core_cmd_ready_w;
    wire [127:0] core_cmd_desc_w;
    wire         core_completion_valid_w;
    wire         core_completion_ready_w;
    wire [7:0]   core_completion_tag_w;
    wire [1:0]   core_completion_status_w;

    // F03: mode ownership changes only after prior commands and completions
    // drain. Preprocess owns its mode through CPU consumption of PP completion.
    reg [31:0] raw_inflight_r;
    reg pp_owner_r;
    wire frontend_layer_ready_w, system_pp_ready_w;
    wire raw_drained_w = raw_inflight_r == 0 && !core_completion_valid_w;
    wire pp_admit_w = !layer_busy_w && !pp_owner_r && raw_drained_w &&
        !layer_valid_i && !cmd_valid_i;
    wire layer_admit_w = !layer_busy_w && !pp_owner_r && raw_drained_w &&
        !cmd_valid_i; // deterministic raw > layer > PP priority
    assign layer_ready_o = frontend_layer_ready_w && layer_admit_w;
    assign pp_cfg_ready_o = system_pp_ready_w && pp_admit_w;
    wire layer_launch_w = layer_valid_i && layer_ready_o;
    reg weight_layer_epoch_r;
    wire weight_guard_ready_w,weight_guard_eligible_w;
    wire weight_guard_enable_w = WEIGHT_PACKET_REUSE == 0 || weight_guard_ready_w;
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)weight_layer_epoch_r<=0;
        else if(layer_launch_w)weight_layer_epoch_r<=~weight_layer_epoch_r;
    end
    bbl_layer_weight_reuse_guard u_weight_guard(
        .clk(clk),.rst_n(rst_n),.launch_i(layer_launch_w),
        .weight_i(layer_weight_addr_i),.output_i(layer_output_addr_i),
        .h_i(layer_out_h_i),.w_i(layer_out_w_i),.cout_i(layer_out_channels_i),
        .ready_o(weight_guard_ready_w),.eligible_o(weight_guard_eligible_w));
    wire raw_admit_w = !layer_busy_w && !pp_owner_r && !layer_launch_w &&
        !(pp_cfg_valid_i && pp_cfg_ready_o);
    assign cmd_ready_o = raw_admit_w && core_cmd_ready_w;
    assign layer_cmd_ready_w = layer_busy_w && weight_guard_enable_w && core_cmd_ready_w;
    assign core_cmd_valid_w = layer_busy_w ? (layer_cmd_valid_w && weight_guard_enable_w) :
        (cmd_valid_i && raw_admit_w);
    assign core_cmd_desc_w = layer_busy_w ? layer_cmd_desc_w : cmd_desc_i;
    assign core_completion_ready_w = layer_busy_w ? layer_completion_ready_w : completion_ready_i;
    assign completion_valid_o = core_completion_valid_w && !layer_busy_w;
    assign completion_tag_o = core_completion_tag_w;
    assign completion_status_o = core_completion_status_w;
    assign layer_busy_o = layer_busy_w;
    wire raw_issue_w = cmd_valid_i && cmd_ready_o;
    wire raw_retire_w = completion_valid_o && completion_ready_i && !pp_owner_r;
    always @(posedge clk) begin
        if (!rst_n) begin raw_inflight_r <= 0; pp_owner_r <= 0; end
        else begin
            case ({raw_issue_w,raw_retire_w})
                2'b10: raw_inflight_r <= raw_inflight_r + 1'b1;
                2'b01: raw_inflight_r <= raw_inflight_r - 1'b1;
                default: begin end
            endcase
            if (pp_cfg_valid_i && pp_cfg_ready_o) pp_owner_r <= 1;
            if (pp_owner_r && completion_valid_o && completion_ready_i) pp_owner_r <= 0;
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk) if(rst_n) begin
        if(raw_retire_w && raw_inflight_r==0) $fatal(1,"raw completion without owner");
        if(layer_launch_w && (raw_inflight_r!=0 || pp_owner_r)) $fatal(1,"layer crossed active mode owner");
    end
`endif

    bbl_layer_microsequencer #(
        .NONBLOCKING(LAYER_NONBLOCKING),
        .REQUANT_CONFIG_ENABLE(LAYER_QUANT_CONFIG),
        .SCHEDULE_LEVEL(LAYER_SCHEDULE_LEVEL),
        .K_PANEL_AGGREGATE(S2_SHADOW_A != 0 ? K_PANEL_AGGREGATE : 0),
        .TILE_POINTS(16),
        .TAG_RESET(8'h10),
        .RESERVED_TAG(PP_TAG)
    ) u_layer_frontend (
        .clk(clk),
        .rst_n(rst_n),
        .layer_valid_i(layer_launch_w),
        .layer_ready_o(frontend_layer_ready_w),
        .layer_id_i(layer_id_i),
        .input_addr_i(layer_input_addr_i),
        .weight_addr_i(layer_weight_addr_i),
        .bias_addr_i(layer_bias_addr_i),
        .output_addr_i(layer_output_addr_i),
        .out_h_i(layer_out_h_i),
        .out_w_i(layer_out_w_i),
        .in_channels_i(layer_in_channels_i),
        .out_channels_i(layer_out_channels_i),
        .kernel_i(layer_kernel_i),
        .stride_i(layer_stride_i),
        .activation_i(layer_activation_i),
        .quant_enable_i(layer_quant_enable_i),
        .quant_shift_i(layer_quant_shift_i),
        .quant_zero_point_i(layer_quant_zero_point_i),
        .quant_clamp_min_i(layer_quant_clamp_min_i),
        .quant_clamp_max_i(layer_quant_clamp_max_i),
        .quant_relu_i(layer_quant_relu_i),
        .cmd_valid_o(layer_cmd_valid_w),
        .cmd_ready_i(layer_cmd_ready_w),
        .cmd_desc_o(layer_cmd_desc_w),
        .cmd_panel_k_o(layer_cmd_panel_k_w),
        .cmd_weight_reuse_o(layer_cmd_weight_reuse_w),
        .completion_valid_i(core_completion_valid_w && layer_busy_w),
        .completion_ready_o(layer_completion_ready_w),
        .completion_tag_i(core_completion_tag_w),
        .completion_status_i(core_completion_status_w),
        .layer_done_valid_o(layer_done_valid_o),
        .layer_done_ready_i(layer_done_ready_i),
        .layer_done_id_o(layer_done_id_o),
        .layer_done_status_o(layer_done_status_o),
        .busy_o(layer_busy_w),
        .issued_count_o(layer_issued_count_o),
        .completed_count_o(layer_completed_count_o)
    );

    bbl_npu_r3_tiled_cnn_system #(
        .BANKS(BANKS),
        .DEPTH(DEPTH),
        .CMD_DEPTH(CMD_DEPTH),
        .LOCAL_DEPTH(LOCAL_DEPTH),
        .COMP_DEPTH(COMP_DEPTH),
        .PP_CMD_DEPTH(PP_CMD_DEPTH),
        .MAX_SRC_W(MAX_SRC_W),
        .MAX_DST_W(MAX_DST_W),
        .MAX_PATCH_H(MAX_PATCH_H),
        .BALL_IMPL(BALL_IMPL),
        .IM2COL_ROW_CACHE(IM2COL_ROW_CACHE),
        .S2_SHADOW_A(S2_SHADOW_A),
        .INTERNAL_K_PANEL(K_PANEL_AGGREGATE),
        .WEIGHT_PACKET_REUSE(WEIGHT_PACKET_REUSE)
    ) u_system (
        .pp_cfg_valid_i(pp_cfg_valid_i && pp_admit_w),
        .pp_cfg_ready_o(system_pp_ready_w),
        .cmd_valid_i(core_cmd_valid_w),
        .cmd_ready_o(core_cmd_ready_w),
        .cmd_desc_i(core_cmd_desc_w),
        .cmd_panel_k_i(layer_busy_w ? layer_cmd_panel_k_w : 9'd0),
        .cmd_weight_reuse_i(layer_busy_w && layer_cmd_weight_reuse_w && weight_guard_eligible_w),
        .cmd_weight_epoch_i(weight_layer_epoch_r),
        .weight_cache_live_epoch_i(weight_layer_epoch_r),
        .weight_cache_kill_i(layer_launch_w || (layer_done_valid_o && layer_done_ready_i) ||
            (HAS_EXTERNAL_WEIGHT_KILL != 0 && external_weight_kill_i)),
        .completion_valid_o(core_completion_valid_w),
        .completion_ready_i(core_completion_ready_w),
        .completion_tag_o(core_completion_tag_w),
        .completion_status_o(core_completion_status_w),
        .*
    );
endmodule
