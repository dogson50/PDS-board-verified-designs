`timescale 1ns/1ps
module bbl_im2col_patch_cache_2r1w #(
    parameter integer ADDR_W = 8,
    parameter integer INDEX_W = 6,
    parameter integer ENTRIES = (1 << INDEX_W)
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 clear_i,
    input  wire                 wr_valid_i,
    input  wire [INDEX_W-1:0]   wr_index_i,
    input  wire [ADDR_W-1:0]    wr_tag_i,
    input  wire [127:0]         wr_data_i,
    input  wire [INDEX_W-1:0]   rd0_index_i,
    input  wire [ADDR_W-1:0]    rd0_tag_i,
    output wire                 rd0_hit_o,
    output wire [127:0]         rd0_data_o,
    input  wire [INDEX_W-1:0]   rd1_index_i,
    input  wire [ADDR_W-1:0]    rd1_tag_i,
    output wire                 rd1_hit_o,
    output wire [127:0]         rd1_data_o
);
    localparam integer WORD_W = ADDR_W + 128;
    reg [ENTRIES-1:0] valid_r;
    (* ram_style = "distributed" *) reg [WORD_W-1:0] mem0_r [0:ENTRIES-1];
    (* ram_style = "distributed" *) reg [WORD_W-1:0] mem1_r [0:ENTRIES-1];
    wire [WORD_W-1:0] rd0_word_w = mem0_r[rd0_index_i];
    wire [WORD_W-1:0] rd1_word_w = mem1_r[rd1_index_i];

    assign rd0_hit_o = valid_r[rd0_index_i] &&
                       (rd0_word_w[WORD_W-1:128] == rd0_tag_i);
    assign rd0_data_o = rd0_word_w[127:0];
    assign rd1_hit_o = valid_r[rd1_index_i] &&
                       (rd1_word_w[WORD_W-1:128] == rd1_tag_i);
    assign rd1_data_o = rd1_word_w[127:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_r <= {ENTRIES{1'b0}};
        end else begin
            if (clear_i)
                valid_r <= {ENTRIES{1'b0}};
            if (wr_valid_i)
                valid_r[wr_index_i] <= 1'b1;
        end
    end

    always @(posedge clk) begin
        if (wr_valid_i) begin
            mem0_r[wr_index_i] <= {wr_tag_i,wr_data_i};
            mem1_r[wr_index_i] <= {wr_tag_i,wr_data_i};
        end
    end
endmodule

// Buckyball-Lite IM2COL Ball.
//
// Resident input layout is explicit per command:
//   COMPACT16: dense NHWC bytes, 16 consecutive bytes per scratchpad row.
//   PIXEL16:   one spatial point per row, channel c in byte lane c (C<=16).
// Output layout: one 128-bit row for every flattened kernel element K.
// Byte lane m of row k is A[m,k], so the result can feed bbl_gemm_engine
// directly as its src0 matrix. Unused M lanes and padded pixels are zero.
module bbl_im2col_engine128 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8,
    // 0: no source-row cache.
    // 1 (S1): one direct-mapped 128-bit source-row cache per output lane.
    // 2 (S1b): S1 plus a PIXEL16 vector-hit path.  After channel 0 fills the
    // lane caches for one kernel position, later channels form all active
    // output bytes in one cycle instead of walking the lanes serially.
    // 3 (S1c): one direct-mapped shared source-row cache per descriptor.
    // 4 (S1e): layout-aware unified cache storage. COMPACT16 treats entries
    // 0..15 as a shared physical-row cache; PIXEL16 treats entries 0..15 as
    // lane-indexed storage with the S1b vector-hit path.
    parameter integer ROW_CACHE_ENABLE = 0,
    // S65 integrated-core mode: the frontend pipelines the initial coordinate
    // descriptor through its existing raw/dispatch/validated boundaries and
    // stores it in the local command queue.  Standalone users keep the legacy
    // command-side calculation by leaving this parameter at zero.
    parameter integer CMD_INITIAL_PREP_ENABLE = 0,
    // S72 integrated-core mode also carries the validated/clamped K-slice row
    // count. Standalone users retain the legacy command-side derivation.
    parameter integer CMD_K_ROWS_PREP_ENABLE = 0
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src_bank_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src_base_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    // Zero-based 256-K-element slice number. Slice 0 preserves the R3a
    // descriptor behavior; slice 1 starts at flattened K index 256, etc.
    input  wire [10:0]          cmd_k_slice_i,
    input  wire                 cmd_src_pixel_stride16_i,
    input  wire [7:0]           cmd_in_h_i,
    input  wire [7:0]           cmd_in_w_i,
    input  wire [7:0]           cmd_in_c_i,
    input  wire [3:0]           cmd_kernel_h_i,
    input  wire [3:0]           cmd_kernel_w_i,
    input  wire [3:0]           cmd_stride_h_i,
    input  wire [3:0]           cmd_stride_w_i,
    input  wire [3:0]           cmd_pad_top_i,
    input  wire [3:0]           cmd_pad_left_i,
    input  wire [7:0]           cmd_out_y_i,
    input  wire [7:0]           cmd_out_x_i,
    input  wire [4:0]           cmd_tile_points_i,
    input  wire [7:0]           cmd_out_width_i,
    // 0: legacy flat-raster lanes. 1..16: rectangular tile row width.
    input  wire [4:0]           cmd_tile_width_i,
    input  wire [ADDR_W:0]      cmd_k_rows_i,
    input  wire [11:0]          cmd_initial_y_stride_i,
    input  wire [11:0]          cmd_initial_x_stride_i,
    input  wire                 cmd_initial_in_range_i,
    input  wire [ADDR_W-1:0]    cmd_initial_phys_row_i,
    input  wire [3:0]           cmd_initial_byte_i,
    input  wire signed [31:0]   cmd_initial_flat_i,
    input  wire signed [31:0]   cmd_initial_rowzero_flat_i,
    input  wire signed [31:0]   cmd_lane_x_step_i,
    input  wire signed [31:0]   cmd_lane_y_step_i,
    input  wire signed [31:0]   cmd_kernel_x_delta_i,
    input  wire signed [31:0]   cmd_kernel_y_delta_i,

    output wire                 rd_valid_o,
    input  wire                 rd_ready_i,
    output wire [BANK_W-1:0]    rd_bank_o,
    output wire [ADDR_W-1:0]    rd_row_o,
    input  wire                 rd_rsp_valid_i,
    input  wire [127:0]         rd_rsp_data_i,

    output wire                 wr_valid_o,
    input  wire                 wr_ready_i,
    output wire [BANK_W-1:0]    wr_bank_o,
    output wire [ADDR_W-1:0]    wr_row_o,
    output wire [127:0]         wr_data_o,
    output wire [15:0]          wr_strb_o,

    output wire                 done_valid_o,
    input  wire                 done_ready_i,
    output wire [7:0]           done_tag_o,
    output wire [1:0]           done_status_o,
    output wire                 busy_o
);
    localparam [2:0] S_IDLE  = 3'd0;
    localparam [2:0] S_PREP  = 3'd1;
    localparam [2:0] S_READ  = 3'd2;
    localparam [2:0] S_WAIT  = 3'd3;
    localparam [2:0] S_WRITE = 3'd4;
    localparam [2:0] S_DONE  = 3'd5;
    localparam [2:0] S_SKIP  = 3'd6;
    // S70: current-window channel writes can overlap preparation of the next
    // kernel-position window.  S_PWAIT is entered only when the consumer has
    // drained the current window before the producer has completed the next.
    localparam [2:0] S_PWAIT = 3'd7;
    localparam integer FLAT_W = 32;

    reg [2:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] src_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src_base_r,dst_base_r;
    reg [7:0] in_h_r,in_w_r,in_c_r;
    reg src_pixel_stride16_r;
    reg [3:0] kernel_h_r,kernel_w_r,stride_h_r,stride_w_r;
    reg [3:0] pad_top_r,pad_left_r;
    reg [7:0] out_y_r,out_x_r,out_width_r;
    reg [4:0] tile_points_r,tile_width_r,tile_col_r;

    reg [3:0] kernel_y_r,kernel_x_r;
    reg [7:0] channel_r;
    reg [ADDR_W:0] k_index_r;
    reg [ADDR_W:0] k_rows_r;
    reg [18:0] skip_remaining_r;
    reg [4:0] lane_r;
    reg [7:0] lane_y_r,lane_x_r;
    reg [11:0] lane_y_stride_r,lane_x_stride_r;
    reg [11:0] out_y_stride_r,out_x_stride_r;
    // S43: the current coordinate's physical-row descriptor is prepared on
    // the cycle that advances/loads the coordinate.  S_PREP consumes only
    // these registered fields, removing two address multipliers from the
    // cache/request/ready/state path without adding a lane cycle.
    reg prep_in_range_r;
    reg [ADDR_W-1:0] prep_phys_row_r;
    reg [3:0] prep_byte_r;
    // S66 integrated mode keeps a signed byte offset for the current lane,
    // the current K origin, and the x=0 row origin.  Runtime movement is only
    // add/subtract; standalone mode continues to use the legacy formula.
    reg signed [FLAT_W-1:0] prep_flat_r;
    reg signed [FLAT_W-1:0] k_base_flat_r,k_rowzero_flat_r;
    reg signed [FLAT_W-1:0] lane_row_start_flat_r,lane_rowzero_flat_r;
    reg signed [FLAT_W-1:0] lane_x_step_r,lane_y_step_r;
    reg signed [FLAT_W-1:0] kernel_x_delta_r,kernel_y_delta_r;
    reg signed [12:0] prep_y_coord_r,prep_x_coord_r;
    reg signed [12:0] k_base_y_coord_r,k_base_x_coord_r;
    reg signed [12:0] k_rowzero_x_coord_r;
    reg signed [12:0] origin_x_coord_r,origin_rowzero_x_coord_r;
    reg [127:0] row_buffer_r;
    reg [ADDR_W-1:0] read_row_r;
    reg [3:0] read_byte_r;

    // Lane-indexed cache is intentionally tiny and local: 16 x (128-bit data
    // + row tag + valid).  Data has no reset, only the valid vector does.
    // This avoids a large reset network and lets synthesis use ordinary FFs
    // or distributed RAM according to the target.
    reg [15:0] cache_valid_r;
    reg [15:0] cache_zero_r;
    reg [ADDR_W-1:0] cache_row_r [0:15];
    wire [127:0] window_response_w;
    reg window_owner_r;

    // S69: descriptor-local physical patch cache for the PIXEL16 path.
    // A 4x4 output tile with a 3x3 kernel touches only a 6x6 = 36-row
    // resident patch, yet the lane-oriented window walk asks for 16 rows at
    // each of nine kernel positions.  Keep up to 64 physical rows so overlap
    // between neighbouring windows is served locally.  cache_data_r remains
    // the sixteen-lane window buffer used by the vector channel packer.
    // Only valid bits reset; data/tag storage is ordinary inferred RAM/FF.
    wire pixel_patch_raw_hit_w;
    wire [127:0] pixel_patch_read_data_w;
    wire prefetch_patch_raw_hit_w;
    wire [127:0] prefetch_patch_read_data_w;

    // S70 PIXEL16 double-window producer.  cache_data_r/cache_zero_r are the
    // window currently being drained as consecutive K rows.  The following
    // storage is filled one output lane at a time for the next kernel position
    // while the current window is written.  Only one physical-row read may be
    // outstanding, matching the existing scratchpad response contract.
    // Prefetch is the other owner of the same cyclic bank storage.
    reg [15:0]  prefetch_zero_r;
    reg          prefetch_active_r;
    reg          prefetch_wait_r;
    reg          prefetch_complete_r;
    reg [4:0]    prefetch_lane_r;
    reg [4:0]    prefetch_tile_col_r;
    reg [7:0]    prefetch_lane_y_r,prefetch_lane_x_r;
    reg [11:0]   prefetch_lane_y_stride_r,prefetch_lane_x_stride_r;
    reg [3:0]    prefetch_kernel_y_r,prefetch_kernel_x_r;
    reg [ADDR_W-1:0] prefetch_read_row_r;
    reg signed [FLAT_W-1:0] prefetch_flat_r;
    reg signed [FLAT_W-1:0] prefetch_base_flat_r;
    reg signed [FLAT_W-1:0] prefetch_rowzero_base_flat_r;
    reg signed [FLAT_W-1:0] prefetch_row_start_flat_r;
    reg signed [FLAT_W-1:0] prefetch_rowzero_flat_r;
    reg signed [12:0] prefetch_y_coord_r,prefetch_x_coord_r;
    reg signed [12:0] prefetch_base_y_coord_r,prefetch_base_x_coord_r;
    reg signed [12:0] prefetch_rowzero_x_coord_r;

    // S1b vector-hit pack.  Channel 0 has already classified each lane as
    // padding or resident data and filled/tag-checked its cache entry.  PIXEL16
    // keeps all channels of a point in that same 128-bit row, so later channels
    // need no address generation or scratchpad read.
    integer vector_lane_i;
    reg vector_cache_ready_w;
    reg [127:0] vector_cache_data_w;
    always @* begin
        vector_cache_ready_w = 1'b1;
        vector_cache_data_w = 128'b0;
        for (vector_lane_i=0; vector_lane_i<16; vector_lane_i=vector_lane_i+1) begin
            if (vector_lane_i < tile_points_r) begin
                if (cache_zero_r[vector_lane_i])
                    vector_cache_data_w[vector_lane_i*8 +: 8] = 8'b0;
                else if (cache_valid_r[vector_lane_i])
                    vector_cache_data_w[vector_lane_i*8 +: 8] =
                        window_response_w[vector_lane_i*8 +: 8];
                else
                    vector_cache_ready_w = 1'b0;
            end
        end
    end

    wire vector_cache_hit_w = ((ROW_CACHE_ENABLE == 2) || (ROW_CACHE_ENABLE == 4)) &&
                              src_pixel_stride16_r && (channel_r != 0) &&
                              (channel_r < 16) && (lane_r == 0) &&
                              vector_cache_ready_w;

    // S57: once channel 0 has populated the sixteen lane caches, keep the
    // registered write stage full for the remaining PIXEL16 channels.  The
    // previous implementation returned to S_PREP after every row, creating a
    // mandatory bubble between otherwise independent cache-only writes.  This
    // look-ahead pack is captured only when the current write is accepted, so
    // wr_ready backpressure still freezes both the K coordinate and data.
    integer vector_next_lane_i;
    wire [7:0] vector_next_channel_w = channel_r + 8'd1;
    reg vector_next_cache_ready_w;
    reg [127:0] vector_next_cache_data_w;
    always @* begin
        vector_next_cache_ready_w = 1'b1;
        vector_next_cache_data_w = 128'b0;
        for (vector_next_lane_i=0; vector_next_lane_i<16; vector_next_lane_i=vector_next_lane_i+1) begin
            if (vector_next_lane_i < tile_points_r) begin
                if (cache_zero_r[vector_next_lane_i])
                    vector_next_cache_data_w[vector_next_lane_i*8 +: 8] = 8'b0;
                else if (cache_valid_r[vector_next_lane_i])
                    vector_next_cache_data_w[vector_next_lane_i*8 +: 8] =
                        window_response_w[vector_next_lane_i*8 +: 8];
                else
                    vector_next_cache_ready_w = 1'b0;
            end
        end
    end

    wire vector_next_cache_hit_w =
        ((ROW_CACHE_ENABLE == 2) || (ROW_CACHE_ENABLE == 4)) &&
        src_pixel_stride16_r && (vector_next_channel_w < in_c_r) &&
        (vector_next_channel_w < 16) && vector_next_cache_ready_w;

    wire input_in_range_w = prep_in_range_r;
    wire [ADDR_W-1:0] input_phys_row_w = prep_phys_row_r;

    wire cache_hit_w = (ROW_CACHE_ENABLE != 0) && input_in_range_w &&
                       cache_valid_r[lane_r[3:0]] &&
                       (cache_row_r[lane_r[3:0]] == input_phys_row_w);
    wire [5:0] pixel_patch_index_w = input_phys_row_w[5:0];
    wire pixel_patch_mode_w = (ROW_CACHE_ENABLE == 4) && src_pixel_stride16_r;
    wire pixel_patch_hit_w = pixel_patch_mode_w && input_in_range_w &&
                             pixel_patch_raw_hit_w;
    // Shared physical-row view. Mode 3 retains its original eight slots.
    // Mode 4 COMPACT16 uses all sixteen existing lane/window slots. A
    // descriptor has one layout; PIXEL16 metadata/payload never coexist.
    wire [3:0] gcache_index_w = (ROW_CACHE_ENABLE == 4) ?
        input_phys_row_w[3:0] : {1'b0,input_phys_row_w[2:0]};
    wire gcache_mode_w = (ROW_CACHE_ENABLE == 3) ||
                         ((ROW_CACHE_ENABLE == 4) && !src_pixel_stride16_r);
    wire gcache_hit_w = gcache_mode_w && input_in_range_w &&
                         cache_valid_r[gcache_index_w] &&
                         (cache_row_r[gcache_index_w] == input_phys_row_w);
    wire row_cache_hit_w = gcache_mode_w ? gcache_hit_w :
                                 (cache_hit_w || pixel_patch_hit_w);
    wire [127:0] row_cache_data_w = gcache_mode_w ?
                                     window_response_w :
                                     cache_hit_w ? window_response_w :
                                     pixel_patch_read_data_w;

    // The double-window path is deliberately restricted to the native
    // PIXEL16/<=16-channel mode.  All legacy, COMPACT16 and K-slice behaviour
    // remains on the proven foreground state machine.
    wire pixel_window_pipe_w = pixel_patch_mode_w && (in_c_r != 0) &&
                               (in_c_r <= 16) && (tile_points_r != 0);
    wire current_kernel_has_next_w =
        (kernel_x_r + 1'b1 < kernel_w_r) ||
        ((kernel_x_r + 1'b1 >= kernel_w_r) &&
         (kernel_y_r + 1'b1 < kernel_h_r));
    wire [3:0] current_next_kernel_x_w =
        (kernel_x_r + 1'b1 < kernel_w_r) ? kernel_x_r + 1'b1 : 4'b0;
    wire [3:0] current_next_kernel_y_w =
        (kernel_x_r + 1'b1 < kernel_w_r) ? kernel_y_r : kernel_y_r + 1'b1;

    // Add-only K-coordinate state.  The one-step deltas include the channel
    // wrap from C-1 to zero.  Adding C-1 recovers the channel-zero-to-channel-
    // zero spatial deltas used by the PIXEL16 background window producer.
    wire main_k_channel_next_w = (channel_r + 1'b1 < in_c_r);
    wire main_k_x_next_w = !main_k_channel_next_w &&
                           (kernel_x_r + 1'b1 < kernel_w_r);
    wire signed [FLAT_W-1:0] in_c_tail_flat_w =
        $signed({1'b0,{(FLAT_W-9){1'b0}},in_c_r}) - 1;
    wire signed [FLAT_W-1:0] kernel_pixel_x_step_w =
        kernel_x_delta_r + in_c_tail_flat_w;
    wire signed [FLAT_W-1:0] kernel_pixel_y_step_w =
        kernel_y_delta_r + in_c_tail_flat_w;
    wire signed [FLAT_W-1:0] main_k_delta_w =
        main_k_channel_next_w ? {{(FLAT_W-1){1'b0}},1'b1} :
        main_k_x_next_w ? kernel_x_delta_r : kernel_y_delta_r;
    wire signed [FLAT_W-1:0] main_next_k_base_flat_w =
        k_base_flat_r + main_k_delta_w;
    wire signed [FLAT_W-1:0] main_next_k_rowzero_flat_w =
        k_rowzero_flat_r + main_k_delta_w;
    wire signed [12:0] main_next_k_base_y_coord_w =
        main_k_channel_next_w || main_k_x_next_w ? k_base_y_coord_r :
        k_base_y_coord_r + 13'sd1;
    wire signed [12:0] main_next_k_base_x_coord_w =
        main_k_channel_next_w ? k_base_x_coord_r :
        main_k_x_next_w ? k_base_x_coord_r + 13'sd1 : origin_x_coord_r;
    wire signed [12:0] main_next_k_rowzero_x_coord_w =
        main_k_channel_next_w ? k_rowzero_x_coord_r :
        main_k_x_next_w ? k_rowzero_x_coord_r + 13'sd1 :
        origin_rowzero_x_coord_r;

    wire main_prefetch_x_next_w = (kernel_x_r + 1'b1 < kernel_w_r);
    wire signed [FLAT_W-1:0] main_prefetch_delta_w =
        main_prefetch_x_next_w ? kernel_pixel_x_step_w :
        kernel_pixel_y_step_w;
    wire signed [FLAT_W-1:0] main_prefetch_target_base_flat_w =
        k_base_flat_r + main_prefetch_delta_w;
    wire signed [FLAT_W-1:0] main_prefetch_target_rowzero_flat_w =
        k_rowzero_flat_r + main_prefetch_delta_w;
    wire signed [12:0] main_prefetch_target_y_coord_w =
        main_prefetch_x_next_w ? k_base_y_coord_r :
        k_base_y_coord_r + 13'sd1;
    wire signed [12:0] main_prefetch_target_x_coord_w =
        main_prefetch_x_next_w ? k_base_x_coord_r + 13'sd1 :
        origin_x_coord_r;
    wire signed [12:0] main_prefetch_target_rowzero_x_coord_w =
        main_prefetch_x_next_w ? k_rowzero_x_coord_r + 13'sd1 :
        origin_rowzero_x_coord_r;

    wire prefetch_follow_x_next_w =
        (prefetch_kernel_x_r + 1'b1 < kernel_w_r);
    wire signed [FLAT_W-1:0] prefetch_follow_delta_w =
        prefetch_follow_x_next_w ? kernel_pixel_x_step_w :
        kernel_pixel_y_step_w;
    wire signed [FLAT_W-1:0] prefetch_follow_base_flat_w =
        prefetch_base_flat_r + prefetch_follow_delta_w;
    wire signed [FLAT_W-1:0] prefetch_follow_rowzero_base_flat_w =
        prefetch_rowzero_base_flat_r + prefetch_follow_delta_w;
    wire signed [12:0] prefetch_follow_y_coord_w =
        prefetch_follow_x_next_w ? prefetch_base_y_coord_r :
        prefetch_base_y_coord_r + 13'sd1;
    wire signed [12:0] prefetch_follow_x_coord_w =
        prefetch_follow_x_next_w ? prefetch_base_x_coord_r + 13'sd1 :
        origin_x_coord_r;
    wire signed [12:0] prefetch_follow_rowzero_x_coord_w =
        prefetch_follow_x_next_w ? prefetch_rowzero_x_coord_r + 13'sd1 :
        origin_rowzero_x_coord_r;

    // Prefetch only a window whose first K row belongs to this command.
    // k_index is local to the selected slice, while channel is the current
    // global-k channel. Promotion from S_WRITE advances k_index on this edge;
    // S_PWAIT already holds the advanced index. Keep that one-row difference.
    wire [ADDR_W+1:0] current_next_kernel_k_w =
        {1'b0,k_index_r} + in_c_r - channel_r;
    wire [ADDR_W+1:0] write_follow_kernel_k_w =
        {1'b0,k_index_r} + in_c_r + 1'b1;
    wire [ADDR_W+1:0] pwait_follow_kernel_k_w =
        {1'b0,k_index_r} + in_c_r;
    wire current_next_kernel_in_slice_w =
        current_next_kernel_k_w < {1'b0,k_rows_r};
    wire write_follow_kernel_in_slice_w =
        write_follow_kernel_k_w < {1'b0,k_rows_r};
    wire pwait_follow_kernel_in_slice_w =
        pwait_follow_kernel_k_w < {1'b0,k_rows_r};

    wire prefetch_kernel_has_next_w =
        (prefetch_kernel_x_r + 1'b1 < kernel_w_r) ||
        ((prefetch_kernel_x_r + 1'b1 >= kernel_w_r) &&
         (prefetch_kernel_y_r + 1'b1 < kernel_h_r));
    wire [3:0] prefetch_next_kernel_x_w =
        (prefetch_kernel_x_r + 1'b1 < kernel_w_r) ?
        prefetch_kernel_x_r + 1'b1 : 4'b0;
    wire [3:0] prefetch_next_kernel_y_w =
        (prefetch_kernel_x_r + 1'b1 < kernel_w_r) ?
        prefetch_kernel_y_r : prefetch_kernel_y_r + 1'b1;

    integer prefetch_input_y_w,prefetch_input_x_w;
    integer prefetch_input_row_w;
    reg prefetch_input_in_range_w;
    always @* begin
        prefetch_input_y_w = 0;
        prefetch_input_x_w = 0;
        prefetch_input_row_w = 0;
        if (CMD_INITIAL_PREP_ENABLE != 0) begin
            prefetch_input_y_w = prefetch_y_coord_r;
            prefetch_input_x_w = prefetch_x_coord_r;
            prefetch_input_in_range_w =
                !prefetch_y_coord_r[12] && !prefetch_x_coord_r[12] &&
                (prefetch_y_coord_r[11:0] < {4'b0,in_h_r}) &&
                (prefetch_x_coord_r[11:0] < {4'b0,in_w_r});
        end else begin
            prefetch_input_y_w = prefetch_lane_y_stride_r +
                                 prefetch_kernel_y_r - pad_top_r;
            prefetch_input_x_w = prefetch_lane_x_stride_r +
                                 prefetch_kernel_x_r - pad_left_r;
            prefetch_input_in_range_w =
                (prefetch_input_y_w >= 0) && (prefetch_input_y_w < in_h_r) &&
                (prefetch_input_x_w >= 0) && (prefetch_input_x_w < in_w_r);
            if (prefetch_input_in_range_w)
                prefetch_input_row_w = prefetch_input_y_w * in_w_r +
                                       prefetch_input_x_w;
        end
    end
    wire [ADDR_W-1:0] prefetch_legacy_phys_row_w =
        src_base_r + prefetch_input_row_w[ADDR_W-1:0];
    wire [ADDR_W-1:0] prefetch_incremental_phys_row_w =
        src_base_r + prefetch_flat_r[ADDR_W+3:4];
    wire [ADDR_W-1:0] prefetch_phys_row_w =
        (CMD_INITIAL_PREP_ENABLE != 0) ? prefetch_incremental_phys_row_w :
        prefetch_legacy_phys_row_w;
    wire [5:0] prefetch_patch_index_w = prefetch_phys_row_w[5:0];
    wire prefetch_patch_hit_w = prefetch_input_in_range_w &&
                                prefetch_patch_raw_hit_w;
    wire prefetch_state_w = (state_r == S_WRITE) || (state_r == S_PWAIT);
    wire prefetch_read_req_w = pixel_window_pipe_w && prefetch_state_w &&
        prefetch_active_r && !prefetch_wait_r &&
        prefetch_input_in_range_w && !prefetch_patch_hit_w;

    wire pixel_patch_prefetch_fill_w = pixel_window_pipe_w &&
        prefetch_state_w && prefetch_active_r && prefetch_wait_r &&
        rd_rsp_valid_i;
    wire pixel_patch_foreground_fill_w = (state_r == S_WAIT) &&
        rd_rsp_valid_i && pixel_patch_mode_w;
    wire pixel_patch_fill_w = pixel_patch_prefetch_fill_w ||
                              pixel_patch_foreground_fill_w;
    wire [ADDR_W-1:0] pixel_patch_fill_row_w =
        pixel_patch_prefetch_fill_w ? prefetch_read_row_r : read_row_r;

    bbl_im2col_patch_cache_2r1w #(
        .ADDR_W(ADDR_W),
        .INDEX_W(6)
    ) u_pixel_patch_cache (
        .clk(clk),
        .rst_n(rst_n),
        .clear_i(cmd_valid_i && (state_r == S_IDLE)),
        .wr_valid_i(pixel_patch_fill_w),
        .wr_index_i(pixel_patch_fill_row_w[5:0]),
        .wr_tag_i(pixel_patch_fill_row_w),
        .wr_data_i(rd_rsp_data_i),
        .rd0_index_i(pixel_patch_index_w),
        .rd0_tag_i(input_phys_row_w),
        .rd0_hit_o(pixel_patch_raw_hit_w),
        .rd0_data_o(pixel_patch_read_data_w),
        .rd1_index_i(prefetch_patch_index_w),
        .rd1_tag_i(prefetch_phys_row_w),
        .rd1_hit_o(prefetch_patch_raw_hit_w),
        .rd1_data_o(prefetch_patch_read_data_w)
    );

    integer prefetch_pack_i;
    reg [127:0] prefetch_channel0_data_w;
    always @* begin
        prefetch_channel0_data_w = 128'b0;
        for (prefetch_pack_i=0; prefetch_pack_i<16;
             prefetch_pack_i=prefetch_pack_i+1) begin
            if ((prefetch_pack_i < tile_points_r) &&
                !prefetch_zero_r[prefetch_pack_i])
                prefetch_channel0_data_w[prefetch_pack_i*8 +: 8] =
                    window_response_w[prefetch_pack_i*8 +: 8];
        end
    end

    wire prep_read_req_w = (state_r == S_PREP) && !vector_cache_hit_w &&
                           input_in_range_w && !row_cache_hit_w;
    wire cmd_fire_w  = cmd_valid_i && cmd_ready_o;
    wire rd_fire_w   = rd_valid_o && rd_ready_i;
    wire wr_fire_w   = wr_valid_o && wr_ready_i;
    wire done_fire_w = done_valid_o && done_ready_i;
    wire lane_last_w = (lane_r + 1'b1 == tile_points_r);
    wire k_last_w    = (k_index_r + 1'b1 == k_rows_r);
    wire [15:0] cmd_total_k_w = cmd_kernel_h_i * cmd_kernel_w_i * cmd_in_c_i;
    wire [18:0] cmd_k_start_w = {cmd_k_slice_i,8'b0};
    wire [18:0] cmd_k_remaining_w = {3'b0,cmd_total_k_w} - cmd_k_start_w;
    wire [ADDR_W:0] cmd_k_rows_w = (cmd_k_remaining_w > (1 << ADDR_W)) ?
        (1 << ADDR_W) : cmd_k_remaining_w[ADDR_W:0];
    wire [ADDR_W:0] cmd_selected_k_rows_w = (CMD_K_ROWS_PREP_ENABLE != 0) ?
        cmd_k_rows_i : cmd_k_rows_w;

    assign cmd_ready_o = (state_r == S_IDLE);
    // S58 fall-through request: the address generated in S_PREP can be
    // accepted immediately.  S_READ remains as the stable holding state only
    // when the scratchpad applies backpressure.
    assign rd_valid_o = (state_r == S_READ) || prep_read_req_w ||
                        prefetch_read_req_w;
    assign rd_bank_o = src_bank_r;
    assign rd_row_o = prefetch_read_req_w ? prefetch_phys_row_w :
                      prep_read_req_w ? input_phys_row_w : read_row_r;
    assign wr_valid_o = (state_r == S_WRITE);
    assign wr_bank_o = dst_bank_r;
    assign wr_row_o = dst_base_r + k_index_r[ADDR_W-1:0];
    assign wr_data_o = row_buffer_r;
    assign wr_strb_o = 16'hffff;
    assign done_valid_o = (state_r == S_DONE);
    assign done_tag_o = tag_r;
    assign done_status_o = 2'd0;
    assign busy_o = (state_r != S_IDLE);

    wire main_lane_wrap_w = (tile_width_r != 0) ?
        (tile_col_r + 1'b1 == tile_width_r) :
        (lane_x_r + 1'b1 == out_width_r);
    wire [11:0] main_next_lane_y_stride_w = main_lane_wrap_w ?
        (lane_y_stride_r + stride_h_r) : lane_y_stride_r;
    wire [11:0] main_next_lane_x_stride_w = main_lane_wrap_w ?
        ((tile_width_r != 0) ? out_x_stride_r : 12'b0) :
        (lane_x_stride_r + stride_w_r);
    wire [7:0] main_next_channel_w =
        (channel_r + 1'b1 < in_c_r) ? channel_r + 1'b1 : 8'b0;
    wire [3:0] main_next_kernel_x_w =
        (channel_r + 1'b1 < in_c_r) ? kernel_x_r :
        ((kernel_x_r + 1'b1 < kernel_w_r) ? kernel_x_r + 1'b1 : 4'b0);
    wire [3:0] main_next_kernel_y_w =
        (channel_r + 1'b1 < in_c_r) ? kernel_y_r :
        ((kernel_x_r + 1'b1 < kernel_w_r) ? kernel_y_r : kernel_y_r + 1'b1);

    wire prep_load_cmd_w = cmd_fire_w && (cmd_k_start_w == 0);
    wire prep_load_skip_w = (state_r == S_SKIP) && (skip_remaining_r == 1);
    wire prep_load_lane_w =
        ((state_r == S_PREP) && !vector_cache_hit_w &&
         (!input_in_range_w || row_cache_hit_w) && !lane_last_w) ||
        ((state_r == S_WAIT) && rd_rsp_valid_i && !lane_last_w);
    wire prep_load_k_w = (state_r == S_WRITE) && wr_fire_w && !k_last_w &&
        !vector_next_cache_hit_w &&
        !(pixel_window_pipe_w && (channel_r + 1'b1 >= in_c_r) &&
          current_kernel_has_next_w);
    wire prep_load_w = prep_load_cmd_w || prep_load_skip_w ||
                       prep_load_lane_w || prep_load_k_w;

    wire signed [12:0] cmd_initial_y_coord_w =
        $signed({1'b0,cmd_initial_y_stride_i}) -
        $signed({9'b0,cmd_pad_top_i});
    wire signed [12:0] cmd_initial_x_coord_w =
        $signed({1'b0,cmd_initial_x_stride_i}) -
        $signed({9'b0,cmd_pad_left_i});
    wire signed [12:0] cmd_initial_rowzero_x_coord_w =
        -$signed({9'b0,cmd_pad_left_i});

    reg signed [FLAT_W-1:0] incremental_prep_flat_w;
    reg signed [12:0] incremental_prep_y_coord_w;
    reg signed [12:0] incremental_prep_x_coord_w;
    reg incremental_prep_in_range_w;
    always @* begin
        incremental_prep_flat_w = prep_flat_r;
        incremental_prep_y_coord_w = prep_y_coord_r;
        incremental_prep_x_coord_w = prep_x_coord_r;
        if (prep_load_cmd_w) begin
            incremental_prep_flat_w = cmd_initial_flat_i;
            incremental_prep_y_coord_w = cmd_initial_y_coord_w;
            incremental_prep_x_coord_w = cmd_initial_x_coord_w;
        end else if (prep_load_skip_w || prep_load_k_w) begin
            incremental_prep_flat_w = main_next_k_base_flat_w;
            incremental_prep_y_coord_w = main_next_k_base_y_coord_w;
            incremental_prep_x_coord_w = main_next_k_base_x_coord_w;
        end else if (prep_load_lane_w) begin
            if (main_lane_wrap_w) begin
                incremental_prep_flat_w =
                    ((tile_width_r != 0) ? lane_row_start_flat_r :
                     lane_rowzero_flat_r) + lane_y_step_r;
                incremental_prep_y_coord_w = prep_y_coord_r +
                                             $signed({9'b0,stride_h_r});
                incremental_prep_x_coord_w = (tile_width_r != 0) ?
                    k_base_x_coord_r : k_rowzero_x_coord_r;
            end else begin
                incremental_prep_flat_w = prep_flat_r + lane_x_step_r;
                incremental_prep_x_coord_w = prep_x_coord_r +
                                             $signed({9'b0,stride_w_r});
            end
        end
        incremental_prep_in_range_w =
            !incremental_prep_y_coord_w[12] &&
            !incremental_prep_x_coord_w[12] &&
            (incremental_prep_y_coord_w[11:0] < {4'b0,in_h_r}) &&
            (incremental_prep_x_coord_w[11:0] < {4'b0,in_w_r});
    end
    wire [ADDR_W-1:0] incremental_prep_phys_row_w =
        src_base_r + incremental_prep_flat_w[ADDR_W+3:4];
    wire [3:0] incremental_prep_byte_w = incremental_prep_flat_w[3:0];

    reg [11:0] prep_sel_y_stride_w,prep_sel_x_stride_w;
    reg [3:0] prep_sel_kernel_y_w,prep_sel_kernel_x_w;
    reg [7:0] prep_sel_channel_w;
    reg [7:0] prep_sel_in_h_w,prep_sel_in_w_w,prep_sel_in_c_w;
    reg prep_sel_pixel_stride16_w;
    reg [3:0] prep_sel_pad_top_w,prep_sel_pad_left_w;
    reg [ADDR_W-1:0] prep_sel_src_base_w;
    always @* begin
        prep_sel_y_stride_w = lane_y_stride_r;
        prep_sel_x_stride_w = lane_x_stride_r;
        prep_sel_kernel_y_w = main_next_kernel_y_w;
        prep_sel_kernel_x_w = main_next_kernel_x_w;
        prep_sel_channel_w = main_next_channel_w;
        prep_sel_in_h_w = in_h_r;
        prep_sel_in_w_w = in_w_r;
        prep_sel_in_c_w = in_c_r;
        prep_sel_pixel_stride16_w = src_pixel_stride16_r;
        prep_sel_pad_top_w = pad_top_r;
        prep_sel_pad_left_w = pad_left_r;
        prep_sel_src_base_w = src_base_r;
        // Operand choice is determined only by the local phase.  The
        // prep_load_* predicates remain the write-enable authority, but cache,
        // response, and command-fire conditions no longer sit in front of the
        // shared two-DSP address calculation.
        // In integrated prepared-descriptor mode the S_IDLE arithmetic branch
        // must disappear at elaboration, not merely be masked by the prep FF
        // enable.  Otherwise STA can still trace the logically unreachable
        // async queue read through the legacy two-DSP address cone to D.
        if ((state_r == S_IDLE) && (CMD_INITIAL_PREP_ENABLE == 0)) begin
            prep_sel_y_stride_w = cmd_out_y_i * cmd_stride_h_i;
            prep_sel_x_stride_w = cmd_out_x_i * cmd_stride_w_i;
            prep_sel_kernel_y_w = 4'b0;
            prep_sel_kernel_x_w = 4'b0;
            prep_sel_channel_w = 8'b0;
            prep_sel_in_h_w = cmd_in_h_i;
            prep_sel_in_w_w = cmd_in_w_i;
            prep_sel_in_c_w = cmd_in_c_i;
            prep_sel_pixel_stride16_w = cmd_src_pixel_stride16_i;
            prep_sel_pad_top_w = cmd_pad_top_i;
            prep_sel_pad_left_w = cmd_pad_left_i;
            prep_sel_src_base_w = cmd_src_base_i;
        end else if ((state_r == S_PREP) || (state_r == S_WAIT)) begin
            prep_sel_y_stride_w = main_next_lane_y_stride_w;
            prep_sel_x_stride_w = main_next_lane_x_stride_w;
            prep_sel_kernel_y_w = kernel_y_r;
            prep_sel_kernel_x_w = kernel_x_r;
            prep_sel_channel_w = channel_r;
        end else if (state_r == S_WRITE) begin
            prep_sel_y_stride_w = out_y_stride_r;
            prep_sel_x_stride_w = out_x_stride_r;
        end
    end

    // SX03: two 16x16 byte windows, 16 cyclic banks, one row write and one
    // synchronous row/column read. Memory is not reset; original valid/zero
    // metadata remains the authority. No new engine state or latency is added.
    wire window_promote_w = prefetch_complete_r &&
        ((state_r == S_PWAIT) ||
         ((state_r == S_WRITE) && wr_fire_w && !k_last_w &&
          !vector_next_cache_hit_w && pixel_window_pipe_w &&
          (channel_r + 1'b1 >= in_c_r) && current_kernel_has_next_w));
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) window_owner_r <= 1'b0;
        else if (cmd_fire_w) window_owner_r <= 1'b0;
        else if (window_promote_w) window_owner_r <= !window_owner_r;
    end
    wire window_fg_prep_w = (state_r == S_PREP) &&
        !vector_cache_hit_w && input_in_range_w && row_cache_hit_w &&
        pixel_patch_hit_w;
    wire window_fg_wait_w = (state_r == S_WAIT) && rd_rsp_valid_i &&
        (ROW_CACHE_ENABLE != 0);
    wire window_fg_we_w = window_fg_prep_w || window_fg_wait_w;
    wire window_bg_we_w = pixel_window_pipe_w && prefetch_state_w &&
        prefetch_active_r && (prefetch_wait_r ? rd_rsp_valid_i :
            (!prefetch_input_in_range_w || prefetch_patch_hit_w));
    wire window_we_w = rst_n && (window_fg_we_w || window_bg_we_w);
    wire window_write_owner_w = window_fg_we_w ? window_owner_r : !window_owner_r;
    wire [3:0] window_write_point_w = window_bg_we_w ? prefetch_lane_r[3:0] :
        (window_fg_wait_w && gcache_mode_w) ?
        ((ROW_CACHE_ENABLE == 4) ? read_row_r[3:0] : {1'b0,read_row_r[2:0]}) : lane_r[3:0];
    wire [127:0] window_write_data_w = window_bg_we_w ?
        (prefetch_wait_r ? rd_rsp_data_i : !prefetch_input_in_range_w ? 128'b0 :
         prefetch_patch_read_data_w) :
        window_fg_wait_w ? rd_rsp_data_i : row_cache_data_w;

    reg [2:0] window_consumer_state_w;
    reg [7:0] window_consumer_channel_w;
    reg [4:0] window_consumer_lane_w;
    reg window_consumer_owner_w;
    always @* begin
        window_consumer_state_w = state_r;
        window_consumer_channel_w = channel_r;
        window_consumer_lane_w = lane_r;
        window_consumer_owner_w = window_owner_r;
        case (state_r)
          S_IDLE: if (cmd_fire_w) begin
              window_consumer_state_w = (cmd_k_start_w == 0) ? S_PREP : S_SKIP;
              window_consumer_channel_w = 0;
              window_consumer_lane_w = 0;
              window_consumer_owner_w = 0;
          end
          S_SKIP: begin
              window_consumer_channel_w = main_next_channel_w;
              if (skip_remaining_r == 1) window_consumer_state_w = S_PREP;
          end
          S_PREP: begin
              if (vector_cache_hit_w) window_consumer_state_w = S_WRITE;
              else if (!input_in_range_w || row_cache_hit_w) begin
                  if (lane_last_w) window_consumer_state_w = S_WRITE;
                  else window_consumer_lane_w = lane_r + 1'b1;
              end else window_consumer_state_w = rd_fire_w ? S_WAIT : S_READ;
          end
          S_READ: if (rd_fire_w) window_consumer_state_w = S_WAIT;
          S_WAIT: if (rd_rsp_valid_i) begin
              if (lane_last_w) window_consumer_state_w = S_WRITE;
              else begin
                  window_consumer_state_w = S_PREP;
                  window_consumer_lane_w = lane_r + 1'b1;
              end
          end
          S_WRITE: if (wr_fire_w) begin
              if (k_last_w) window_consumer_state_w = S_DONE;
              else if (vector_next_cache_hit_w) begin
                  window_consumer_channel_w = vector_next_channel_w;
                  window_consumer_lane_w = 0;
              end else if (pixel_window_pipe_w && (channel_r + 1'b1 >= in_c_r) &&
                           current_kernel_has_next_w) begin
                  window_consumer_channel_w = 0;
                  window_consumer_state_w = prefetch_complete_r ? S_WRITE : S_PWAIT;
                  if (prefetch_complete_r) window_consumer_owner_w = !window_owner_r;
              end else begin
                  window_consumer_state_w = S_PREP;
                  window_consumer_channel_w = main_next_channel_w;
                  window_consumer_lane_w = 0;
              end
          end
          S_PWAIT: if (prefetch_complete_r) begin
              window_consumer_state_w = S_WRITE;
              window_consumer_owner_w = !window_owner_r;
          end
          S_DONE: if (done_fire_w) window_consumer_state_w = S_IDLE;
          default: window_consumer_state_w = S_IDLE;
        endcase
    end
    wire [ADDR_W-1:0] window_consumer_phys_row_w = !prep_load_w ? prep_phys_row_r :
        (CMD_INITIAL_PREP_ENABLE != 0) ?
          (prep_load_cmd_w ? cmd_initial_phys_row_i : incremental_prep_phys_row_w) :
          prep_calc_phys_row_w;
    wire window_consumer_pixel_w = cmd_fire_w ? cmd_src_pixel_stride16_i : src_pixel_stride16_r;
    wire window_consumer_generic_w = (ROW_CACHE_ENABLE == 3) ||
        ((ROW_CACHE_ENABLE == 4) && !window_consumer_pixel_w);
    wire window_prep_vector_w = ((ROW_CACHE_ENABLE == 2) || (ROW_CACHE_ENABLE == 4)) &&
        window_consumer_pixel_w && (window_consumer_channel_w != 0) &&
        (window_consumer_channel_w < 16) && (window_consumer_lane_w == 0) &&
        vector_cache_ready_w;
    wire [7:0] window_consumer_next_channel_w = window_consumer_channel_w + 8'd1;
    // The prefetch column is needed only after the final channel. Request it
    // even while incomplete; the last row write is forwarded by its bank.
    wire window_read_prefetch_w = (window_consumer_state_w == S_PWAIT) ||
        ((window_consumer_state_w == S_WRITE) && pixel_window_pipe_w &&
         (window_consumer_next_channel_w >= in_c_r));
    wire window_read_column_w = window_read_prefetch_w ||
        (window_consumer_state_w == S_WRITE) ||
        ((window_consumer_state_w == S_PREP) && window_prep_vector_w);
    wire window_read_owner_w = window_read_prefetch_w ?
        !window_consumer_owner_w : window_consumer_owner_w;
    wire [3:0] window_read_index_w = window_read_prefetch_w ? 4'b0 :
        (window_consumer_state_w == S_WRITE) ? window_consumer_next_channel_w[3:0] :
        window_read_column_w ? window_consumer_channel_w[3:0] :
        window_consumer_generic_w ?
        ((ROW_CACHE_ENABLE == 4) ? window_consumer_phys_row_w[3:0] :
         {1'b0,window_consumer_phys_row_w[2:0]}) :
        window_consumer_lane_w[3:0];
    im2col_window_banked u_window_banks (
        .clk(clk),.we_i(window_we_w),.wr_owner_i(window_write_owner_w),
        .wr_point_i(window_write_point_w),.wdata_i(window_write_data_w),
        .rd_owner_i(window_read_owner_w),.rd_column_i(window_read_column_w),
        .rd_index_i(window_read_index_w),.rdata_o(window_response_w));

    integer prep_calc_y_i,prep_calc_x_i,prep_calc_pixel_i;
    integer prep_calc_linear_i,prep_calc_row_i;
    reg prep_calc_in_range_w;
    reg [ADDR_W-1:0] prep_calc_phys_row_w;
    reg [3:0] prep_calc_byte_w;
    always @* begin
        prep_calc_y_i = prep_sel_y_stride_w + prep_sel_kernel_y_w -
                        prep_sel_pad_top_w;
        prep_calc_x_i = prep_sel_x_stride_w + prep_sel_kernel_x_w -
                        prep_sel_pad_left_w;
        prep_calc_pixel_i = 0;
        prep_calc_linear_i = 0;
        prep_calc_row_i = 0;
        prep_calc_in_range_w =
            (prep_calc_y_i >= 0) && (prep_calc_y_i < prep_sel_in_h_w) &&
            (prep_calc_x_i >= 0) && (prep_calc_x_i < prep_sel_in_w_w);
        if (prep_calc_in_range_w) begin
            prep_calc_pixel_i = prep_calc_y_i * prep_sel_in_w_w +
                                prep_calc_x_i;
            if (prep_sel_pixel_stride16_w) begin
                prep_calc_row_i = prep_calc_pixel_i;
                prep_calc_linear_i = prep_sel_channel_w;
            end else begin
                prep_calc_linear_i = prep_calc_pixel_i * prep_sel_in_c_w +
                                     prep_sel_channel_w;
                prep_calc_row_i = prep_calc_linear_i >> 4;
            end
        end
        prep_calc_phys_row_w = prep_sel_src_base_w +
                               prep_calc_row_i[ADDR_W-1:0];
        prep_calc_byte_w = prep_calc_linear_i[3:0];
    end


    task automatic advance_main_lane;
        begin
            lane_r <= lane_r + 1'b1;
            if (tile_width_r != 0) begin
                if (tile_col_r + 1'b1 == tile_width_r) begin
                    tile_col_r <= 5'b0;
                    lane_x_r <= out_x_r;
                    lane_y_r <= lane_y_r + 1'b1;
                    lane_x_stride_r <= out_x_stride_r;
                    lane_y_stride_r <= lane_y_stride_r + stride_h_r;
                end else begin
                    tile_col_r <= tile_col_r + 1'b1;
                    lane_x_r <= lane_x_r + 1'b1;
                    lane_x_stride_r <= lane_x_stride_r + stride_w_r;
                end
            end else if (lane_x_r + 1'b1 == out_width_r) begin
                lane_x_r <= 8'b0;
                lane_y_r <= lane_y_r + 1'b1;
                lane_x_stride_r <= 12'b0;
                lane_y_stride_r <= lane_y_stride_r + stride_h_r;
            end else begin
                lane_x_r <= lane_x_r + 1'b1;
                lane_x_stride_r <= lane_x_stride_r + stride_w_r;
            end
        end
    endtask

    task automatic advance_prefetch_lane;
        begin
            prefetch_lane_r <= prefetch_lane_r + 1'b1;
            if (CMD_INITIAL_PREP_ENABLE != 0) begin
                if (tile_width_r != 0) begin
                    if (prefetch_tile_col_r + 1'b1 == tile_width_r) begin
                        prefetch_flat_r <= prefetch_row_start_flat_r +
                                           lane_y_step_r;
                        prefetch_y_coord_r <= prefetch_y_coord_r +
                                              $signed({9'b0,stride_h_r});
                        prefetch_x_coord_r <= prefetch_base_x_coord_r;
                        prefetch_row_start_flat_r <= prefetch_row_start_flat_r +
                                                     lane_y_step_r;
                        prefetch_rowzero_flat_r <= prefetch_rowzero_flat_r +
                                                  lane_y_step_r;
                    end else begin
                        prefetch_flat_r <= prefetch_flat_r + lane_x_step_r;
                        prefetch_x_coord_r <= prefetch_x_coord_r +
                                              $signed({9'b0,stride_w_r});
                    end
                end else if (prefetch_lane_x_r + 1'b1 == out_width_r) begin
                    prefetch_flat_r <= prefetch_rowzero_flat_r + lane_y_step_r;
                    prefetch_y_coord_r <= prefetch_y_coord_r +
                                          $signed({9'b0,stride_h_r});
                    prefetch_x_coord_r <= prefetch_rowzero_x_coord_r;
                    prefetch_row_start_flat_r <= prefetch_rowzero_flat_r +
                                                 lane_y_step_r;
                    prefetch_rowzero_flat_r <= prefetch_rowzero_flat_r +
                                               lane_y_step_r;
                end else begin
                    prefetch_flat_r <= prefetch_flat_r + lane_x_step_r;
                    prefetch_x_coord_r <= prefetch_x_coord_r +
                                          $signed({9'b0,stride_w_r});
                end
            end
            if (tile_width_r != 0) begin
                if (prefetch_tile_col_r + 1'b1 == tile_width_r) begin
                    prefetch_tile_col_r <= 5'b0;
                    prefetch_lane_x_r <= out_x_r;
                    prefetch_lane_y_r <= prefetch_lane_y_r + 1'b1;
                    prefetch_lane_x_stride_r <= out_x_stride_r;
                    prefetch_lane_y_stride_r <=
                        prefetch_lane_y_stride_r + stride_h_r;
                end else begin
                    prefetch_tile_col_r <= prefetch_tile_col_r + 1'b1;
                    prefetch_lane_x_r <= prefetch_lane_x_r + 1'b1;
                    prefetch_lane_x_stride_r <=
                        prefetch_lane_x_stride_r + stride_w_r;
                end
            end else if (prefetch_lane_x_r + 1'b1 == out_width_r) begin
                prefetch_lane_x_r <= 8'b0;
                prefetch_lane_y_r <= prefetch_lane_y_r + 1'b1;
                prefetch_lane_x_stride_r <= 12'b0;
                prefetch_lane_y_stride_r <=
                    prefetch_lane_y_stride_r + stride_h_r;
            end else begin
                prefetch_lane_x_r <= prefetch_lane_x_r + 1'b1;
                prefetch_lane_x_stride_r <=
                    prefetch_lane_x_stride_r + stride_w_r;
            end
        end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            tag_r <= 8'b0;
            src_bank_r <= {BANK_W{1'b0}};
            dst_bank_r <= {BANK_W{1'b0}};
            src_base_r <= {ADDR_W{1'b0}};
            dst_base_r <= {ADDR_W{1'b0}};
            in_h_r <= 8'b0;
            in_w_r <= 8'b0;
            in_c_r <= 8'b0;
            src_pixel_stride16_r <= 1'b0;
            kernel_h_r <= 4'b0;
            kernel_w_r <= 4'b0;
            stride_h_r <= 4'b0;
            stride_w_r <= 4'b0;
            pad_top_r <= 4'b0;
            pad_left_r <= 4'b0;
            out_y_r <= 8'b0;
            out_x_r <= 8'b0;
            out_width_r <= 8'b0;
            tile_points_r <= 5'b0;
            tile_width_r <= 5'b0;
            tile_col_r <= 5'b0;
            kernel_y_r <= 4'b0;
            kernel_x_r <= 4'b0;
            channel_r <= 8'b0;
            k_index_r <= {(ADDR_W+1){1'b0}};
            k_rows_r <= {(ADDR_W+1){1'b0}};
            skip_remaining_r <= 19'b0;
            lane_r <= 5'b0;
            lane_y_r <= 8'b0;
            lane_x_r <= 8'b0;
            lane_y_stride_r <= 12'b0;
            lane_x_stride_r <= 12'b0;
            out_y_stride_r <= 12'b0;
            out_x_stride_r <= 12'b0;
            prep_in_range_r <= 1'b0;
            prep_phys_row_r <= {ADDR_W{1'b0}};
            prep_byte_r <= 4'b0;
            prep_flat_r <= {FLAT_W{1'b0}};
            k_base_flat_r <= {FLAT_W{1'b0}};
            k_rowzero_flat_r <= {FLAT_W{1'b0}};
            lane_row_start_flat_r <= {FLAT_W{1'b0}};
            lane_rowzero_flat_r <= {FLAT_W{1'b0}};
            lane_x_step_r <= {FLAT_W{1'b0}};
            lane_y_step_r <= {FLAT_W{1'b0}};
            kernel_x_delta_r <= {FLAT_W{1'b0}};
            kernel_y_delta_r <= {FLAT_W{1'b0}};
            prep_y_coord_r <= 13'sb0;
            prep_x_coord_r <= 13'sb0;
            k_base_y_coord_r <= 13'sb0;
            k_base_x_coord_r <= 13'sb0;
            k_rowzero_x_coord_r <= 13'sb0;
            origin_x_coord_r <= 13'sb0;
            origin_rowzero_x_coord_r <= 13'sb0;
            row_buffer_r <= 128'b0;
            read_row_r <= {ADDR_W{1'b0}};
            read_byte_r <= 4'b0;
            cache_valid_r <= 16'b0;
            cache_zero_r <= 16'b0;
            prefetch_zero_r <= 16'b0;
            prefetch_active_r <= 1'b0;
            prefetch_wait_r <= 1'b0;
            prefetch_complete_r <= 1'b0;
            prefetch_lane_r <= 5'b0;
            prefetch_tile_col_r <= 5'b0;
            prefetch_lane_y_r <= 8'b0;
            prefetch_lane_x_r <= 8'b0;
            prefetch_lane_y_stride_r <= 12'b0;
            prefetch_lane_x_stride_r <= 12'b0;
            prefetch_kernel_y_r <= 4'b0;
            prefetch_kernel_x_r <= 4'b0;
            prefetch_read_row_r <= {ADDR_W{1'b0}};
            prefetch_flat_r <= {FLAT_W{1'b0}};
            prefetch_base_flat_r <= {FLAT_W{1'b0}};
            prefetch_rowzero_base_flat_r <= {FLAT_W{1'b0}};
            prefetch_row_start_flat_r <= {FLAT_W{1'b0}};
            prefetch_rowzero_flat_r <= {FLAT_W{1'b0}};
            prefetch_y_coord_r <= 13'sb0;
            prefetch_x_coord_r <= 13'sb0;
            prefetch_base_y_coord_r <= 13'sb0;
            prefetch_base_x_coord_r <= 13'sb0;
            prefetch_rowzero_x_coord_r <= 13'sb0;
        end else begin
            if (prep_load_w) begin
                if (CMD_INITIAL_PREP_ENABLE != 0) begin
                    prep_flat_r <= incremental_prep_flat_w;
                    prep_y_coord_r <= incremental_prep_y_coord_w;
                    prep_x_coord_r <= incremental_prep_x_coord_w;
                    if (prep_load_cmd_w) begin
                        prep_in_range_r <= cmd_initial_in_range_i;
                        prep_phys_row_r <= cmd_initial_phys_row_i;
                        prep_byte_r <= cmd_initial_byte_i;
                    end else begin
                        prep_in_range_r <= incremental_prep_in_range_w;
                        prep_phys_row_r <= incremental_prep_phys_row_w;
                        prep_byte_r <= incremental_prep_byte_w;
                    end
                end else begin
                    prep_in_range_r <= prep_calc_in_range_w;
                    prep_phys_row_r <= prep_calc_phys_row_w;
                    prep_byte_r <= prep_calc_byte_w;
                end
            end
            if (CMD_INITIAL_PREP_ENABLE != 0) begin
                if (cmd_fire_w) begin
                    k_base_flat_r <= cmd_initial_flat_i;
                    k_rowzero_flat_r <= cmd_initial_rowzero_flat_i;
                    lane_row_start_flat_r <= cmd_initial_flat_i;
                    lane_rowzero_flat_r <= cmd_initial_rowzero_flat_i;
                    lane_x_step_r <= cmd_lane_x_step_i;
                    lane_y_step_r <= cmd_lane_y_step_i;
                    kernel_x_delta_r <= cmd_kernel_x_delta_i;
                    kernel_y_delta_r <= cmd_kernel_y_delta_i;
                    k_base_y_coord_r <= cmd_initial_y_coord_w;
                    k_base_x_coord_r <= cmd_initial_x_coord_w;
                    k_rowzero_x_coord_r <= cmd_initial_rowzero_x_coord_w;
                    origin_x_coord_r <= cmd_initial_x_coord_w;
                    origin_rowzero_x_coord_r <= cmd_initial_rowzero_x_coord_w;
                end else begin
                    if ((state_r == S_SKIP) ||
                        ((state_r == S_WRITE) && wr_fire_w && !k_last_w)) begin
                        k_base_flat_r <= main_next_k_base_flat_w;
                        k_rowzero_flat_r <= main_next_k_rowzero_flat_w;
                        k_base_y_coord_r <= main_next_k_base_y_coord_w;
                        k_base_x_coord_r <= main_next_k_base_x_coord_w;
                        k_rowzero_x_coord_r <= main_next_k_rowzero_x_coord_w;
                    end
                    if (prep_load_skip_w || prep_load_k_w) begin
                        lane_row_start_flat_r <= main_next_k_base_flat_w;
                        lane_rowzero_flat_r <= main_next_k_rowzero_flat_w;
                    end else if (prep_load_lane_w && main_lane_wrap_w) begin
                        lane_row_start_flat_r <=
                            ((tile_width_r != 0) ? lane_row_start_flat_r :
                             lane_rowzero_flat_r) + lane_y_step_r;
                        lane_rowzero_flat_r <= lane_rowzero_flat_r + lane_y_step_r;
                    end
                end
            end
            // Background next-window producer.  A patch-cache hit or padding
            // consumes one lane in one cycle.  A miss uses the ordinary
            // scratchpad read channel and advances only when its response is
            // returned.  This block is live during S_WRITE and S_PWAIT only.
            if (pixel_window_pipe_w && prefetch_state_w && prefetch_active_r) begin
                if (prefetch_wait_r) begin
                    if (rd_rsp_valid_i) begin
                        // Data write is issued through the banked port below.
                        prefetch_zero_r[prefetch_lane_r[3:0]] <= 1'b0;
                        prefetch_wait_r <= 1'b0;
                        if (prefetch_lane_r + 1'b1 == tile_points_r) begin
                            prefetch_active_r <= 1'b0;
                            prefetch_complete_r <= 1'b1;
                        end else begin
                            advance_prefetch_lane();
                        end
                    end
                end else if (!prefetch_input_in_range_w) begin
                    // Data write is issued through the banked port below.
                    prefetch_zero_r[prefetch_lane_r[3:0]] <= 1'b1;
                    if (prefetch_lane_r + 1'b1 == tile_points_r) begin
                        prefetch_active_r <= 1'b0;
                        prefetch_complete_r <= 1'b1;
                    end else begin
                        advance_prefetch_lane();
                    end
                end else if (prefetch_patch_hit_w) begin
                    // Data write is issued through the banked port below.
                    prefetch_zero_r[prefetch_lane_r[3:0]] <= 1'b0;
                    if (prefetch_lane_r + 1'b1 == tile_points_r) begin
                        prefetch_active_r <= 1'b0;
                        prefetch_complete_r <= 1'b1;
                    end else begin
                        advance_prefetch_lane();
                    end
                end else if (prefetch_read_req_w && rd_ready_i) begin
                    prefetch_wait_r <= 1'b1;
                    prefetch_read_row_r <= prefetch_phys_row_w;
                end
            end

            case (state_r)
                S_IDLE: if (cmd_fire_w) begin
                    tag_r <= cmd_tag_i;
                    src_bank_r <= cmd_src_bank_i;
                    dst_bank_r <= cmd_dst_bank_i;
                    src_base_r <= cmd_src_base_i;
                    dst_base_r <= cmd_dst_base_i;
                    in_h_r <= cmd_in_h_i;
                    in_w_r <= cmd_in_w_i;
                    in_c_r <= cmd_in_c_i;
                    src_pixel_stride16_r <= cmd_src_pixel_stride16_i;
                    kernel_h_r <= cmd_kernel_h_i;
                    kernel_w_r <= cmd_kernel_w_i;
                    stride_h_r <= cmd_stride_h_i;
                    stride_w_r <= cmd_stride_w_i;
                    pad_top_r <= cmd_pad_top_i;
                    pad_left_r <= cmd_pad_left_i;
                    out_y_r <= cmd_out_y_i;
                    out_x_r <= cmd_out_x_i;
                    out_width_r <= cmd_out_width_i;
                    tile_points_r <= cmd_tile_points_i;
                    tile_width_r <= cmd_tile_width_i;
                    tile_col_r <= 5'b0;
                    kernel_y_r <= 4'b0;
                    kernel_x_r <= 4'b0;
                    channel_r <= 8'b0;
                    k_index_r <= {(ADDR_W+1){1'b0}};
                    k_rows_r <= cmd_selected_k_rows_w;
                    skip_remaining_r <= cmd_k_start_w;
                    lane_r <= 5'b0;
                    lane_y_r <= cmd_out_y_i;
                    lane_x_r <= cmd_out_x_i;
                    lane_y_stride_r <= (CMD_INITIAL_PREP_ENABLE != 0) ?
                        cmd_initial_y_stride_i : (cmd_out_y_i * cmd_stride_h_i);
                    lane_x_stride_r <= (CMD_INITIAL_PREP_ENABLE != 0) ?
                        cmd_initial_x_stride_i : (cmd_out_x_i * cmd_stride_w_i);
                    out_y_stride_r <= (CMD_INITIAL_PREP_ENABLE != 0) ?
                        cmd_initial_y_stride_i : (cmd_out_y_i * cmd_stride_h_i);
                    out_x_stride_r <= (CMD_INITIAL_PREP_ENABLE != 0) ?
                        cmd_initial_x_stride_i : (cmd_out_x_i * cmd_stride_w_i);
                    row_buffer_r <= 128'b0;
                    // Cache scope is one descriptor.  The source bank/base are
                    // stable during the descriptor, so the row tag is enough.
                    cache_valid_r <= 16'b0;
                    cache_zero_r <= 16'b0;
                    prefetch_zero_r <= 16'b0;
                    prefetch_active_r <= 1'b0;
                    prefetch_wait_r <= 1'b0;
                    prefetch_complete_r <= 1'b0;
                    prefetch_lane_r <= 5'b0;
                    prefetch_tile_col_r <= 5'b0;
                    prefetch_lane_y_r <= cmd_out_y_i;
                    prefetch_lane_x_r <= cmd_out_x_i;
                    prefetch_lane_y_stride_r <= (CMD_INITIAL_PREP_ENABLE != 0) ?
                        cmd_initial_y_stride_i : (cmd_out_y_i * cmd_stride_h_i);
                    prefetch_lane_x_stride_r <= (CMD_INITIAL_PREP_ENABLE != 0) ?
                        cmd_initial_x_stride_i : (cmd_out_x_i * cmd_stride_w_i);
                    prefetch_kernel_y_r <= 4'b0;
                    prefetch_kernel_x_r <= 4'b0;
                    state_r <= (cmd_k_start_w == 0) ? S_PREP : S_SKIP;
                end

                // Advance the flattened (ky,kx,c) coordinate to the first
                // element of this 256-entry K slice. This intentionally keeps
                // the engine local and avoids a network/global K-loop FSM.
                S_SKIP: begin
                    if (channel_r + 1'b1 < in_c_r)
                        channel_r <= channel_r + 1'b1;
                    else begin
                        channel_r <= 8'b0;
                        if (kernel_x_r + 1'b1 < kernel_w_r)
                            kernel_x_r <= kernel_x_r + 1'b1;
                        else begin
                            kernel_x_r <= 4'b0;
                            kernel_y_r <= kernel_y_r + 1'b1;
                        end
                    end
                    if (skip_remaining_r == 1) begin
                        skip_remaining_r <= 0;
                        state_r <= S_PREP;
                    end else
                        skip_remaining_r <= skip_remaining_r - 1'b1;
                end

                S_PREP: begin
                    if (vector_cache_hit_w) begin
                        row_buffer_r <= vector_cache_data_w;
                        state_r <= S_WRITE;
                    end else if (!input_in_range_w) begin
                        row_buffer_r[lane_r*8 +: 8] <= 8'b0;
                        if ((ROW_CACHE_ENABLE > 1) && src_pixel_stride16_r && (channel_r == 0)) begin
                            cache_zero_r[lane_r[3:0]] <= 1'b1;
                            cache_valid_r[lane_r[3:0]] <= 1'b0;
                        end
                        if (lane_last_w) begin
                            state_r <= S_WRITE;
                        if (pixel_window_pipe_w && current_kernel_has_next_w &&
                            current_next_kernel_in_slice_w) begin
                            prefetch_active_r <= 1'b1;
                            prefetch_wait_r <= 1'b0;
                            prefetch_complete_r <= 1'b0;
                            prefetch_lane_r <= 5'b0;
                            prefetch_tile_col_r <= 5'b0;
                            prefetch_lane_y_r <= out_y_r;
                            prefetch_lane_x_r <= out_x_r;
                            prefetch_lane_y_stride_r <= out_y_stride_r;
                            prefetch_lane_x_stride_r <= out_x_stride_r;
                            prefetch_kernel_y_r <= current_next_kernel_y_w;
                            prefetch_kernel_x_r <= current_next_kernel_x_w;
                            if (CMD_INITIAL_PREP_ENABLE != 0) begin
                                prefetch_base_flat_r <=
                                    main_prefetch_target_base_flat_w;
                                prefetch_rowzero_base_flat_r <=
                                    main_prefetch_target_rowzero_flat_w;
                                prefetch_flat_r <= main_prefetch_target_base_flat_w;
                                prefetch_row_start_flat_r <=
                                    main_prefetch_target_base_flat_w;
                                prefetch_rowzero_flat_r <=
                                    main_prefetch_target_rowzero_flat_w;
                                prefetch_base_y_coord_r <=
                                    main_prefetch_target_y_coord_w;
                                prefetch_base_x_coord_r <=
                                    main_prefetch_target_x_coord_w;
                                prefetch_rowzero_x_coord_r <=
                                    main_prefetch_target_rowzero_x_coord_w;
                                prefetch_y_coord_r <=
                                    main_prefetch_target_y_coord_w;
                                prefetch_x_coord_r <=
                                    main_prefetch_target_x_coord_w;
                            end
                        end
                        end
                        else begin
                            advance_main_lane();
                        end
                    end else if (row_cache_hit_w) begin
                        row_buffer_r[lane_r*8 +: 8] <=
                            row_cache_data_w[prep_byte_r*8 +: 8];
                        // A physical-patch hit must also refresh the lane slot:
                        // channels 1..15 are emitted from these sixteen slots.
                        if (pixel_patch_hit_w) begin
                            cache_valid_r[lane_r[3:0]] <= 1'b1;
                            cache_row_r[lane_r[3:0]] <= input_phys_row_w;
                            // Data write is issued through the banked port below.
                        end
                        if ((ROW_CACHE_ENABLE > 1) && src_pixel_stride16_r && (channel_r == 0))
                            cache_zero_r[lane_r[3:0]] <= 1'b0;
                        if (lane_last_w) begin
                            state_r <= S_WRITE;
                        if (pixel_window_pipe_w && current_kernel_has_next_w &&
                            current_next_kernel_in_slice_w) begin
                            prefetch_active_r <= 1'b1;
                            prefetch_wait_r <= 1'b0;
                            prefetch_complete_r <= 1'b0;
                            prefetch_lane_r <= 5'b0;
                            prefetch_tile_col_r <= 5'b0;
                            prefetch_lane_y_r <= out_y_r;
                            prefetch_lane_x_r <= out_x_r;
                            prefetch_lane_y_stride_r <= out_y_stride_r;
                            prefetch_lane_x_stride_r <= out_x_stride_r;
                            prefetch_kernel_y_r <= current_next_kernel_y_w;
                            prefetch_kernel_x_r <= current_next_kernel_x_w;
                            if (CMD_INITIAL_PREP_ENABLE != 0) begin
                                prefetch_base_flat_r <=
                                    main_prefetch_target_base_flat_w;
                                prefetch_rowzero_base_flat_r <=
                                    main_prefetch_target_rowzero_flat_w;
                                prefetch_flat_r <= main_prefetch_target_base_flat_w;
                                prefetch_row_start_flat_r <=
                                    main_prefetch_target_base_flat_w;
                                prefetch_rowzero_flat_r <=
                                    main_prefetch_target_rowzero_flat_w;
                                prefetch_base_y_coord_r <=
                                    main_prefetch_target_y_coord_w;
                                prefetch_base_x_coord_r <=
                                    main_prefetch_target_x_coord_w;
                                prefetch_rowzero_x_coord_r <=
                                    main_prefetch_target_rowzero_x_coord_w;
                                prefetch_y_coord_r <=
                                    main_prefetch_target_y_coord_w;
                                prefetch_x_coord_r <=
                                    main_prefetch_target_x_coord_w;
                            end
                        end
                        end
                        else begin
                            advance_main_lane();
                        end
                    end else begin
                        read_row_r <= input_phys_row_w;
                        read_byte_r <= prep_byte_r;
                        // rd_valid_o is already asserted from S_PREP.  If the
                        // request fires, wait directly for its response; only
                        // a blocked request consumes the explicit S_READ hold.
                        state_r <= rd_fire_w ? S_WAIT : S_READ;
                    end
                end

                S_READ: if (rd_fire_w) state_r <= S_WAIT;

                S_WAIT: if (rd_rsp_valid_i) begin
                    row_buffer_r[lane_r*8 +: 8] <= rd_rsp_data_i[read_byte_r*8 +: 8];
                    if (ROW_CACHE_ENABLE == 1 || ROW_CACHE_ENABLE == 2 ||
                        (ROW_CACHE_ENABLE == 4 && src_pixel_stride16_r)) begin
                        cache_valid_r[lane_r[3:0]] <= 1'b1;
                        cache_row_r[lane_r[3:0]] <= read_row_r;
                        // Data write is issued through the banked port below.
                    end
                    if (ROW_CACHE_ENABLE == 3 ||
                        (ROW_CACHE_ENABLE == 4 && !src_pixel_stride16_r)) begin
                        cache_valid_r[(ROW_CACHE_ENABLE == 4) ? read_row_r[3:0] : {1'b0,read_row_r[2:0]}] <= 1'b1;
                        cache_row_r[(ROW_CACHE_ENABLE == 4) ? read_row_r[3:0] : {1'b0,read_row_r[2:0]}] <= read_row_r;
                        // Data write is issued through the banked port below.
                    end
                    if ((ROW_CACHE_ENABLE > 1) && src_pixel_stride16_r && (channel_r == 0))
                        cache_zero_r[lane_r[3:0]] <= 1'b0;
                    if (lane_last_w) begin
                        state_r <= S_WRITE;
                        if (pixel_window_pipe_w && current_kernel_has_next_w &&
                            current_next_kernel_in_slice_w) begin
                            prefetch_active_r <= 1'b1;
                            prefetch_wait_r <= 1'b0;
                            prefetch_complete_r <= 1'b0;
                            prefetch_lane_r <= 5'b0;
                            prefetch_tile_col_r <= 5'b0;
                            prefetch_lane_y_r <= out_y_r;
                            prefetch_lane_x_r <= out_x_r;
                            prefetch_lane_y_stride_r <= out_y_stride_r;
                            prefetch_lane_x_stride_r <= out_x_stride_r;
                            prefetch_kernel_y_r <= current_next_kernel_y_w;
                            prefetch_kernel_x_r <= current_next_kernel_x_w;
                            if (CMD_INITIAL_PREP_ENABLE != 0) begin
                                prefetch_base_flat_r <=
                                    main_prefetch_target_base_flat_w;
                                prefetch_rowzero_base_flat_r <=
                                    main_prefetch_target_rowzero_flat_w;
                                prefetch_flat_r <= main_prefetch_target_base_flat_w;
                                prefetch_row_start_flat_r <=
                                    main_prefetch_target_base_flat_w;
                                prefetch_rowzero_flat_r <=
                                    main_prefetch_target_rowzero_flat_w;
                                prefetch_base_y_coord_r <=
                                    main_prefetch_target_y_coord_w;
                                prefetch_base_x_coord_r <=
                                    main_prefetch_target_x_coord_w;
                                prefetch_rowzero_x_coord_r <=
                                    main_prefetch_target_rowzero_x_coord_w;
                                prefetch_y_coord_r <=
                                    main_prefetch_target_y_coord_w;
                                prefetch_x_coord_r <=
                                    main_prefetch_target_x_coord_w;
                            end
                        end
                    end
                    else begin
                        advance_main_lane();
                        state_r <= S_PREP;
                    end
                end

                S_WRITE: if (wr_fire_w) begin
                    if (k_last_w)
                        state_r <= S_DONE;
                    else if (vector_next_cache_hit_w) begin
                        // Retire the current row and preload the following
                        // channel into the same output register.  S_WRITE stays
                        // asserted, hence a ready scratchpad accepts one K row
                        // per cycle without an intervening S_PREP bubble.
                        k_index_r <= k_index_r + 1'b1;
                        channel_r <= vector_next_channel_w;
                        lane_r <= 5'b0;
                        tile_col_r <= 5'b0;
                        lane_y_r <= out_y_r;
                        lane_x_r <= out_x_r;
                        lane_y_stride_r <= out_y_stride_r;
                        lane_x_stride_r <= out_x_stride_r;
                        row_buffer_r <= vector_next_cache_data_w;
                        state_r <= S_WRITE;
                    end else if (pixel_window_pipe_w &&
                                 (channel_r + 1'b1 >= in_c_r) &&
                                 current_kernel_has_next_w) begin
                        // Current kernel-position is drained.  The flattened K
                        // index advances now; coordinates/data are swapped as
                        // soon as the background window is complete.
                        k_index_r <= k_index_r + 1'b1;
                        channel_r <= 8'b0;
                        if (prefetch_complete_r) begin
                            kernel_y_r <= prefetch_kernel_y_r;
                            kernel_x_r <= prefetch_kernel_x_r;
                            row_buffer_r <= prefetch_channel0_data_w;
                            cache_zero_r <= prefetch_zero_r;
                            for (vector_lane_i=0; vector_lane_i<16;
                                 vector_lane_i=vector_lane_i+1) begin
                                // No wide copy: ownership changes on promotion.
                                cache_valid_r[vector_lane_i] <=
                                    (vector_lane_i < tile_points_r) &&
                                    !prefetch_zero_r[vector_lane_i];
                            end
                            prefetch_complete_r <= 1'b0;
                            prefetch_wait_r <= 1'b0;
                            prefetch_lane_r <= 5'b0;
                            prefetch_tile_col_r <= 5'b0;
                            prefetch_lane_y_r <= out_y_r;
                            prefetch_lane_x_r <= out_x_r;
                            prefetch_lane_y_stride_r <= out_y_stride_r;
                            prefetch_lane_x_stride_r <= out_x_stride_r;
                            if (prefetch_kernel_has_next_w &&
                                write_follow_kernel_in_slice_w) begin
                                prefetch_active_r <= 1'b1;
                                prefetch_kernel_y_r <= prefetch_next_kernel_y_w;
                                prefetch_kernel_x_r <= prefetch_next_kernel_x_w;
                                if (CMD_INITIAL_PREP_ENABLE != 0) begin
                                    prefetch_base_flat_r <= prefetch_follow_base_flat_w;
                                    prefetch_rowzero_base_flat_r <=
                                        prefetch_follow_rowzero_base_flat_w;
                                    prefetch_flat_r <= prefetch_follow_base_flat_w;
                                    prefetch_row_start_flat_r <=
                                        prefetch_follow_base_flat_w;
                                    prefetch_rowzero_flat_r <=
                                        prefetch_follow_rowzero_base_flat_w;
                                    prefetch_base_y_coord_r <=
                                        prefetch_follow_y_coord_w;
                                    prefetch_base_x_coord_r <=
                                        prefetch_follow_x_coord_w;
                                    prefetch_rowzero_x_coord_r <=
                                        prefetch_follow_rowzero_x_coord_w;
                                    prefetch_y_coord_r <= prefetch_follow_y_coord_w;
                                    prefetch_x_coord_r <= prefetch_follow_x_coord_w;
                                end
                            end else begin
                                prefetch_active_r <= 1'b0;
                            end
                            state_r <= S_WRITE;
                        end else begin
                            state_r <= S_PWAIT;
                        end
                    end else begin
                        k_index_r <= k_index_r + 1'b1;
                        if (channel_r + 1'b1 < in_c_r)
                            channel_r <= channel_r + 1'b1;
                        else begin
                            channel_r <= 8'b0;
                            if (kernel_x_r + 1'b1 < kernel_w_r)
                                kernel_x_r <= kernel_x_r + 1'b1;
                            else begin
                                kernel_x_r <= 4'b0;
                                kernel_y_r <= kernel_y_r + 1'b1;
                            end
                        end
                        lane_r <= 5'b0;
                        tile_col_r <= 5'b0;
                        lane_y_r <= out_y_r;
                        lane_x_r <= out_x_r;
                        lane_y_stride_r <= out_y_stride_r;
                        lane_x_stride_r <= out_x_stride_r;
                        row_buffer_r <= 128'b0;
                        state_r <= S_PREP;
                    end
                end

                S_PWAIT: if (prefetch_complete_r) begin
                    kernel_y_r <= prefetch_kernel_y_r;
                    kernel_x_r <= prefetch_kernel_x_r;
                    row_buffer_r <= prefetch_channel0_data_w;
                    cache_zero_r <= prefetch_zero_r;
                    for (vector_lane_i=0; vector_lane_i<16;
                         vector_lane_i=vector_lane_i+1) begin
                        // No wide copy: ownership changes on promotion.
                        cache_valid_r[vector_lane_i] <=
                            (vector_lane_i < tile_points_r) &&
                            !prefetch_zero_r[vector_lane_i];
                    end
                    prefetch_complete_r <= 1'b0;
                    prefetch_wait_r <= 1'b0;
                    prefetch_lane_r <= 5'b0;
                    prefetch_tile_col_r <= 5'b0;
                    prefetch_lane_y_r <= out_y_r;
                    prefetch_lane_x_r <= out_x_r;
                    prefetch_lane_y_stride_r <= out_y_stride_r;
                    prefetch_lane_x_stride_r <= out_x_stride_r;
                    if (prefetch_kernel_has_next_w &&
                        pwait_follow_kernel_in_slice_w) begin
                        prefetch_active_r <= 1'b1;
                        prefetch_kernel_y_r <= prefetch_next_kernel_y_w;
                        prefetch_kernel_x_r <= prefetch_next_kernel_x_w;
                        if (CMD_INITIAL_PREP_ENABLE != 0) begin
                            prefetch_base_flat_r <= prefetch_follow_base_flat_w;
                            prefetch_rowzero_base_flat_r <=
                                prefetch_follow_rowzero_base_flat_w;
                            prefetch_flat_r <= prefetch_follow_base_flat_w;
                            prefetch_row_start_flat_r <=
                                prefetch_follow_base_flat_w;
                            prefetch_rowzero_flat_r <=
                                prefetch_follow_rowzero_base_flat_w;
                            prefetch_base_y_coord_r <= prefetch_follow_y_coord_w;
                            prefetch_base_x_coord_r <= prefetch_follow_x_coord_w;
                            prefetch_rowzero_x_coord_r <=
                                prefetch_follow_rowzero_x_coord_w;
                            prefetch_y_coord_r <= prefetch_follow_y_coord_w;
                            prefetch_x_coord_r <= prefetch_follow_x_coord_w;
                        end
                    end else begin
                        prefetch_active_r <= 1'b0;
                    end
                    state_r <= S_WRITE;
                end

                S_DONE: if (done_fire_w) state_r <= S_IDLE;
                default: state_r <= S_IDLE;
            endcase
        end
    end
endmodule

`timescale 1ns/1ps
module im2col_window_banked(
 input wire clk,input wire we_i,input wire wr_owner_i,input wire[3:0]wr_point_i,input wire[127:0]wdata_i,
 input wire rd_owner_i,input wire rd_column_i,input wire[3:0]rd_index_i,output wire[127:0]rdata_o);
 wire[127:0]bank_data;
 reg[3:0]response_index_r;
 always @(posedge clk)response_index_r<=rd_index_i;
 genvar b;generate for(b=0;b<16;b=b+1)begin:g
  // Every logical byte has one physical location; the bank identifies point
  // once channel is known. No duplicated current-window array is retained.
  wire[3:0]wchannel=b-wr_point_i;
  wire[3:0]rchannel=rd_column_i ? rd_index_i : (b-rd_index_i);
  wire[4:0]wa={wr_owner_i,wchannel},ra={rd_owner_i,rchannel};
  wire[7:0]di=wdata_i[wchannel*8+:8];
  wire collision=we_i && (wa==ra);
  (* syn_ramstyle="block_ram" *) reg[7:0]mem[0:31];
  reg[7:0]ram_q,forward_data_r;reg forward_r;
  always @(posedge clk)begin
   if(we_i)mem[wa]<=di;
   if(!collision)ram_q<=mem[ra];
   forward_r<=collision;
   if(collision)forward_data_r<=di;
  end
  assign bank_data[b*8+:8]=forward_r ? forward_data_r : ram_q;
 end endgenerate
 // The same byte rotation serves both row and column access. Index travels
 // through the RAM edge with the payload; no live-index/output misalignment.
 wire[255:0]twice={bank_data,bank_data};
 assign rdata_o=twice >> {response_index_r,3'b000};
endmodule
