`timescale 1ns/1ps
module bbl_npu_r3_core #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 8,
    parameter integer LOCAL_DEPTH = 4,
    parameter integer COMP_DEPTH = 8,
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8,
    // Set only in the CNN system shell.  The default keeps all legacy R3
    // standalone regressions source-compatible and functionally unchanged.
    parameter integer HAS_EXT_SPAD_PORT = 0,
    // 0=B0 fixed-shape Ball, 1=B1 active-shape-aware Ball.
    parameter integer BALL_IMPL = 0,
    // S1 source-row reuse cache in the IM2COL gather engine.
    parameter integer IM2COL_ROW_CACHE = 0,
    // S2 experiment: pair an ordered IM2COL -> GEMM descriptor sequence with
    // one of two private lowered-A slots.  The public 128-bit ISA and the
    // scratchpad-visible IM2COL result are preserved; GEMM may consume the
    // private copy while the next IM2COL command produces the other slot.
    parameter integer S2_SHADOW_A = 0,
    // S46: permit pure-RAW GEMM/POST consumers to reserve and enter their
    // local queue before an older producer retires. WAR/WAW remain strict.
    parameter integer DEFER_RAW_CONSUMERS = 1,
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


    output wire                 completion_valid_o,
    input  wire                 completion_ready_i,
    output wire [7:0]           completion_tag_o,
    output wire [1:0]           completion_status_o,

    // Optional resident-tensor producer port.  The Preprocess Plane uses this
    // path to publish 128-bit rows directly into the same scratchpad used by
    // IM2COL/GEMM.  ext_bank_reserve_* participates in descriptor hazard
    // checking before the first data beat is written.
    input  wire                 ext_spad_wr_valid_i,
    output wire                 ext_spad_wr_ready_o,
    input  wire [BANK_W-1:0]    ext_spad_wr_bank_i,
    input  wire [ADDR_W-1:0]    ext_spad_wr_row_i,
    input  wire [127:0]         ext_spad_wr_data_i,
    input  wire [15:0]          ext_spad_wr_strb_i,
    input  wire                 ext_bank_reserve_valid_i,
    input  wire [BANK_W-1:0]    ext_bank_reserve_bank_i,

    // Optional completion source associated with the resident producer.
    // It is merged into the same backpressure-safe completion FIFO as all
    // descriptor engines, but never releases a descriptor scoreboard entry.
    input  wire                 ext_completion_valid_i,
    output wire                 ext_completion_ready_o,
    input  wire [7:0]           ext_completion_tag_i,
    input  wire [1:0]           ext_completion_status_i,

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
    input  wire                 dma_rd_error_i,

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
    input  wire                 dma_wr_error_i,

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
    output wire [BANKS-1:0]     bank_wr_busy_o,
    // Internal writer leases before the external producer mask is ORed in.
    // System shells use this for an atomic external-bank reserve handshake.
    output wire [BANKS-1:0]     bank_wr_busy_internal_o
);
    localparam [3:0] OP_GEMM  = 4'h1;
    localparam [3:0] OP_LOAD  = 4'h2;
    localparam [3:0] OP_POST  = 4'h3;
    localparam [3:0] OP_STORE = 4'h4;
    localparam [3:0] OP_IM2COL = 4'h5;
    localparam [3:0] OP_REQUANT = 4'h6;
    localparam [3:0] OP_TENSOR = 4'h7;
    localparam [3:0] OP_POOL = 4'h8;
    localparam [3:0] OP_ROUTE = 4'h9;
    localparam [3:0] OP_UPSAMPLE = 4'ha;
    localparam integer LOAD_W = 67;
    localparam integer GEMM_W = 60;
    localparam integer IM2COL_W = 124;
    localparam integer IM2COL_FLAT_W = 32;
    // S66 extends the prepared IM2COL record with signed byte-offset state and
    // five add-only deltas.  The raw/dispatch/validated boundaries each contain
    // at most one multiply level; the engine can therefore advance lanes and K
    // coordinates without rebuilding y*W*C in its runtime preparation cone.
    // S72 carries the already clamped current K-slice row count beside the
    // existing initial-coordinate preparation record.  Validation, shadow
    // metadata, and the engine command accept path all consume this one value.
    localparam integer IM2COL_PREP_W = 9 + 12 + 12 + 1 + ADDR_W + 4 +
                                      6 * IM2COL_FLAT_W;
    localparam integer REQUANT_W = 82;
    localparam integer TENSOR_W = 66;
    localparam integer POOL_W = 106;
    localparam integer ROUTE_W = 74;
    localparam integer UPSAMPLE_W = 100;
    localparam integer POST_W = 52;
    localparam integer STORE_W = 67;
    // S51: dependency ownership is tracked in 64-row scratchpad regions rather
    // than at whole-bank granularity.  Four independently addressed C/partial
    // slots therefore no longer create false WAW/WAR barriers.
    localparam integer REGION_ROWS = 64;
    localparam integer REGIONS_PER_BANK = (DEPTH + REGION_ROWS - 1) / REGION_ROWS;
    localparam integer REGION_COUNT = BANKS * REGIONS_PER_BANK;
    localparam integer REGION_META_W = 2 * REGION_COUNT;
    localparam integer LOAD_Q_W = LOAD_W + REGION_META_W + 2;
    // S55 carries a two-bit physical shadow-slot id beside the shadow flag.
    // The architectural descriptor is unchanged; the wider metadata exists only
    // inside the local queues.
    // S60 adds one internal native-accumulate bit ahead of the existing
    // shadow flag/slot metadata; the low 60-bit engine payload is unchanged.
    localparam integer GEMM_Q_W = GEMM_W + 4 + REGION_META_W;
    localparam integer IM2COL_Q_W = IM2COL_W + IM2COL_PREP_W + 5 + REGION_META_W;
    localparam integer REQUANT_Q_W = REQUANT_W + REGION_META_W;
    localparam integer TENSOR_Q_W = TENSOR_W + REGION_META_W;
    localparam integer POOL_Q_W = POOL_W + REGION_META_W;
    localparam integer ROUTE_Q_W = ROUTE_W + REGION_META_W;
    localparam integer UPSAMPLE_Q_W = UPSAMPLE_W + REGION_META_W;
    localparam integer POST_Q_W = POST_W + REGION_META_W;
    localparam integer STORE_Q_W = STORE_W + REGION_META_W;
    localparam [8:0] DEPTH_9 = DEPTH;

    function automatic [BANKS-1:0] bank_bit;
        input [BANK_W-1:0] bank;
        begin bank_bit = ({{(BANKS-1){1'b0}},1'b1} << bank); end
    endfunction

    // S67: dependency spans can never exceed the local scratchpad address
    // domain for a legal command.  Keep the public argument wide so existing
    // callers stay simple, but discard irrelevant high bits before arithmetic;
    // invalid oversized commands are rejected before their metadata is used.
    function automatic [REGION_COUNT-1:0] region_range;
        input [BANK_W-1:0] bank;
        input [ADDR_W-1:0] base;
        input [31:0] rows;
        integer region_i;
        reg [ADDR_W+1:0] range_end;
        reg [ADDR_W:0] region_lo;
        reg [ADDR_W:0] region_hi;
        begin
            region_range = {REGION_COUNT{1'b0}};
            range_end = {{2{1'b0}},base} + {1'b0,rows[ADDR_W:0]};
            if ((rows[ADDR_W:0] != 0) && (bank < BANKS)) begin
                for (region_i=0; region_i<REGIONS_PER_BANK; region_i=region_i+1) begin
                    region_lo = region_i * REGION_ROWS;
                    region_hi = (region_i + 1) * REGION_ROWS;
                    if (({1'b0,base} < region_hi) &&
                        (range_end > {1'b0,region_lo}))
                        region_range[bank*REGIONS_PER_BANK + region_i] = 1'b1;
                end
            end
        end
    endfunction

    // ------------------------------------------------------------------
    // S2 ordered producer/consumer token state.  S73 places these declarations
    // before dispatch preparation so the existing dispatch->validated boundary
    // can register the resolved GEMM shadow read dependency.
    // ------------------------------------------------------------------
    localparam integer S2_SLOTS = 4;
    localparam integer S2_SLOT_W = 2;
    reg [S2_SLOTS-1:0] s2_slot_alloc_r;
    reg [S2_SLOTS-1:0] s2_slot_ready_r;
    // Number of queued/running GEMM consumers per private A slot.  Four slots
    // let IM2COL build the next tile pair while GEMM consumes the current pair.
    reg [3:0] s2_slot_ref0_r, s2_slot_ref1_r, s2_slot_ref2_r, s2_slot_ref3_r;
    reg [BANK_W-1:0] s2_slot_bank_r [0:S2_SLOTS-1];
    reg [ADDR_W-1:0] s2_slot_base_r [0:S2_SLOTS-1];
    reg [4:0]        s2_slot_m_r [0:S2_SLOTS-1];
    reg [8:0]        s2_slot_k_r [0:S2_SLOTS-1];
    reg [8:0] s2_slot_append_row_r [0:S2_SLOTS-1];
    reg [S2_SLOTS-1:0] s2_slot_aggregate_r,s2_slot_error_r;
    reg       s2_pending_valid_r;
    reg [S2_SLOT_W-1:0] s2_pending_slot_r;
    reg [BANK_W-1:0] s2_pending_bank_r;
    reg [ADDR_W-1:0] s2_pending_base_r;
    reg [4:0] s2_pending_m_r;
    reg [8:0] s2_pending_k_r;
    // The frontend still exposes only tile0/tile1.  The core binds those two
    // logical positions to whichever physical slots were allocated for the
    // newest pair; queued GEMMs store the resolved physical id.
    reg [S2_SLOT_W-1:0] s2_pair_slot0_r, s2_pair_slot1_r;
    reg [S2_SLOT_W-1:0] s2_pair_build0_r, s2_pair_build1_r;
    reg [1:0] s2_pair_build_count_r;
    reg       s2_im2col_active_shadow_r;
    reg s2_im2col_active_last_r,s2_im2col_active_aggregate_r;
    reg [S2_SLOT_W-1:0] s2_im2col_active_slot_r;
    // Current compute-context routing.  These bits may change while the prior
    // GEMM result is still draining from the independent shadow matrix.
    wire [2:0] gemm_active_a_owner_w,gemm_rd0_a_owner_w;
    wire s2_gemm_compute_shadow_r = gemm_active_a_owner_w[2];

    // ------------------------------------------------------------------
    // Raw descriptor FIFO -> dispatch register -> registered validation.
    // ------------------------------------------------------------------
    // S72 uses the existing raw FIFO as the first half of the prepared-K
    // pipeline.  Storing kernel_h*kernel_w here keeps the next boundary to one
    // multiply level instead of creating a two-multiplier raw->dispatch cone.
    wire [146:0] rawq_wide_data_w;
    wire cmd_weight_reuse_w = WEIGHT_PACKET_REUSE != 0 ? cmd_weight_reuse_i : 1'b0;
    wire cmd_weight_epoch_w = WEIGHT_PACKET_REUSE != 0 ? cmd_weight_epoch_i : 1'b0;
    wire [8:0] cmd_panel_k_w = INTERNAL_K_PANEL != 0 ? cmd_panel_k_i : 9'd0;
    wire [127:0] rawq_data_w = rawq_wide_data_w[127:0];
    wire [7:0] rawq_im_kernel_area_w = rawq_wide_data_w[135:128];
    wire [7:0] cmd_im_kernel_area_w = cmd_desc_i[58:55] * cmd_desc_i[54:51];
    wire rawq_valid_w,rawq_pop_w;
    wire [$clog2(CMD_DEPTH+1)-1:0] rawq_count_w;
    bbl_fifo #(.WIDTH(147),.DEPTH(CMD_DEPTH)) u_raw_cmd_fifo (
        .clk(clk),.rst_n(rst_n),
        .in_valid_i(cmd_valid_i),.in_ready_o(cmd_ready_o),
        .in_data_i({cmd_weight_reuse_w,cmd_weight_epoch_w,cmd_panel_k_w,cmd_im_kernel_area_w,cmd_desc_i}),
        .out_valid_o(rawq_valid_w),.out_ready_i(rawq_pop_w),.out_data_o(rawq_wide_data_w),
        .count_o(rawq_count_w)
    );

    reg dispatch_valid_r;
    reg [8:0] dispatch_panel_k_r;
    reg dispatch_weight_reuse_r,dispatch_weight_epoch_r;
    reg [127:0] dispatch_desc_r;
    reg [11:0] dispatch_im_initial_y_stride_r;
    reg [11:0] dispatch_im_initial_x_stride_r;
    reg [8:0] dispatch_im_pixel_span_r;
    reg [16:0] dispatch_im_row_pitch_r;
    reg [12:0] dispatch_im_lane_x_step_r;
    reg [12:0] dispatch_im_kernel_width_r;
    reg [8:0] dispatch_im_slice_rows_r;
    // S81: prepare opcode-local validation arithmetic on the existing
    // raw-FIFO -> dispatch boundary.  The following values replace the
    // cross-opcode multiply/compare sharing that previously made a REQUANT
    // clamp bit traverse the UPSAMPLE geometry cone before validated_illegal.
    // No command stage is added: these registers are captured beside
    // dispatch_desc_r and consumed by the existing dispatch -> validated edge.
    reg [15:0] dispatch_spatial_in_rows_r;
    reg [15:0] dispatch_up_out_rows_r;
    reg [15:0] dispatch_up_first_linear_r;
    reg [19:0] dispatch_up_expected_h_r;
    reg [19:0] dispatch_up_expected_w_r;
    wire dispatch_consume_w;
    wire dispatch_load_w = rawq_valid_w && !dispatch_valid_r;
    assign rawq_pop_w = dispatch_load_w;
    wire [11:0] raw_im_initial_y_stride_w =
        rawq_data_w[34:27] * rawq_data_w[50:47];
    wire [11:0] raw_im_initial_x_stride_w =
        rawq_data_w[26:19] * rawq_data_w[46:43];
    wire [8:0] raw_im_pixel_span_w = rawq_data_w[0] ?
        9'd16 : {1'b0,rawq_data_w[66:59]};
    wire [16:0] raw_im_row_pitch_w =
        rawq_data_w[74:67] * raw_im_pixel_span_w;
    wire [12:0] raw_im_lane_x_step_w =
        rawq_data_w[46:43] * raw_im_pixel_span_w;
    wire [12:0] raw_im_kernel_width_w =
        rawq_data_w[54:51] * raw_im_pixel_span_w;
    wire [15:0] raw_im_k_w = rawq_im_kernel_area_w * rawq_data_w[66:59];
    wire [18:0] raw_im_k_start_w =
        {rawq_data_w[112:110],rawq_data_w[98:91],8'b0};
    wire [18:0] raw_im_k_remaining_w = {3'b0,raw_im_k_w} - raw_im_k_start_w;
    wire raw_im_k_slice_valid_w = ({3'b0,raw_im_k_w} > raw_im_k_start_w);
    wire [8:0] raw_im_slice_rows_w = !raw_im_k_slice_valid_w ? 9'b0 :
        ((raw_im_k_remaining_w > DEPTH) ? DEPTH_9 : raw_im_k_remaining_w[8:0]);
    // POOL and UPSAMPLE encode input height/width in the same descriptor bits.
    wire [15:0] raw_spatial_in_rows_w = rawq_data_w[82:75] * rawq_data_w[74:67];
    wire [15:0] raw_up_out_rows_w = rawq_data_w[66:59] * rawq_data_w[58:51];
    wire [15:0] raw_up_first_linear_w =
        rawq_data_w[50:43] * rawq_data_w[58:51] + rawq_data_w[42:35];
    wire [19:0] raw_up_expected_h_w = rawq_data_w[82:75] * rawq_data_w[25:22];
    wire [19:0] raw_up_expected_w_w = rawq_data_w[74:67] * rawq_data_w[21:18];
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dispatch_valid_r <= 1'b0;
            dispatch_panel_k_r <= 0;
            dispatch_weight_reuse_r <= 0; dispatch_weight_epoch_r <= 0;
            dispatch_desc_r <= 128'b0;
            dispatch_im_initial_y_stride_r <= 12'b0;
            dispatch_im_initial_x_stride_r <= 12'b0;
            dispatch_im_pixel_span_r <= 9'b0;
            dispatch_im_row_pitch_r <= 17'b0;
            dispatch_im_lane_x_step_r <= 13'b0;
            dispatch_im_kernel_width_r <= 13'b0;
            dispatch_im_slice_rows_r <= 9'b0;
            dispatch_spatial_in_rows_r <= 16'b0;
            dispatch_up_out_rows_r <= 16'b0;
            dispatch_up_first_linear_r <= 16'b0;
            dispatch_up_expected_h_r <= 20'b0;
            dispatch_up_expected_w_r <= 20'b0;
        end else begin
            case ({dispatch_load_w,dispatch_consume_w})
                2'b10,2'b11: begin
                    dispatch_valid_r <= 1'b1;
                    dispatch_desc_r <= rawq_data_w;
                    dispatch_panel_k_r <= rawq_wide_data_w[144:136];
                    dispatch_weight_reuse_r <= rawq_wide_data_w[146];
                    dispatch_weight_epoch_r <= rawq_wide_data_w[145];
                    dispatch_im_initial_y_stride_r <= raw_im_initial_y_stride_w;
                    dispatch_im_initial_x_stride_r <= raw_im_initial_x_stride_w;
                    dispatch_im_pixel_span_r <= raw_im_pixel_span_w;
                    dispatch_im_row_pitch_r <= raw_im_row_pitch_w;
                    dispatch_im_lane_x_step_r <= raw_im_lane_x_step_w;
                    dispatch_im_kernel_width_r <= raw_im_kernel_width_w;
                    dispatch_im_slice_rows_r <= raw_im_slice_rows_w;
                    dispatch_spatial_in_rows_r <= raw_spatial_in_rows_w;
                    dispatch_up_out_rows_r <= raw_up_out_rows_w;
                    dispatch_up_first_linear_r <= raw_up_first_linear_w;
                    dispatch_up_expected_h_r <= raw_up_expected_h_w;
                    dispatch_up_expected_w_r <= raw_up_expected_w_w;
                end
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
    wire [1:0] d_post_mode_w = dispatch_desc_r[1:0];
    wire [7:0] d_im_in_h_w = dispatch_desc_r[82:75];
    wire [7:0] d_im_in_w_w = dispatch_desc_r[74:67];
    wire [7:0] d_im_in_c_w = dispatch_desc_r[66:59];
    wire [3:0] d_im_kernel_h_w = dispatch_desc_r[58:55];
    wire [3:0] d_im_kernel_w_w = dispatch_desc_r[54:51];
    wire [3:0] d_im_stride_h_w = dispatch_desc_r[50:47];
    wire [3:0] d_im_stride_w_w = dispatch_desc_r[46:43];
    wire [3:0] d_im_pad_top_w = dispatch_desc_r[42:39];
    wire [3:0] d_im_pad_left_w = dispatch_desc_r[38:35];
    wire [7:0] d_im_out_y_w = dispatch_desc_r[34:27];
    wire [7:0] d_im_out_x_w = dispatch_desc_r[26:19];
    wire [4:0] d_im_points_w = dispatch_desc_r[18:14];
    wire [7:0] d_im_out_w_w = dispatch_desc_r[13:6];
    wire [4:0] d_im_tile_w_w = dispatch_desc_r[5:1];
    wire d_im_src_pixel_stride16_w = dispatch_desc_r[0];
    // IM2COL repurposes the otherwise-unused src1 bank/base fields as a
    // zero-based 256-element K-slice number.
    wire [10:0] d_im_k_slice_w = {d_src1_bank_w,d_src1_base_w};
    // S121 keeps the existing source-byte DSP but performs IM2COL capacity and
    // region validation directly in byte space.  The old path rounded bytes to
    // rows, added src_base, and then entered generic region_range arithmetic.
    // Here src_base is shifted to a byte address once; constant-boundary tests
    // derive the four local 64-row regions without adding a command stage.
    wire [24:0] d_im_storage_bytes_w = d_im_in_h_w * dispatch_im_row_pitch_r;
    wire d_im_storage_bytes_nonzero_w = |d_im_storage_bytes_w;
    wire d_im_storage_bytes_hi_w = |d_im_storage_bytes_w[24:13];
    wire [13:0] d_im_src_byte_end_lo_w =
        {1'b0,d_im_storage_bytes_w[12:0]} + {2'b0,d_src0_base_w,4'b0};
    wire d_im_src_cross_64_w = d_im_storage_bytes_hi_w ||
        (|d_im_src_byte_end_lo_w[13:11]) ||
        (d_im_src_byte_end_lo_w[10] && (|d_im_src_byte_end_lo_w[9:0]));
    wire d_im_src_cross_128_w = d_im_storage_bytes_hi_w ||
        (|d_im_src_byte_end_lo_w[13:12]) ||
        (d_im_src_byte_end_lo_w[11] && (|d_im_src_byte_end_lo_w[10:0]));
    wire d_im_src_cross_192_w = d_im_storage_bytes_hi_w ||
        (|d_im_src_byte_end_lo_w[13:12]) ||
        (d_im_src_byte_end_lo_w[11] && d_im_src_byte_end_lo_w[10] &&
         (|d_im_src_byte_end_lo_w[9:0]));
    wire d_im_src_overflow_w = d_im_storage_bytes_hi_w ||
        d_im_src_byte_end_lo_w[13] ||
        (d_im_src_byte_end_lo_w[12] && (|d_im_src_byte_end_lo_w[11:0]));
    wire [3:0] d_im_src_local_regions_w = {
        d_im_storage_bytes_nonzero_w && d_im_src_cross_192_w,
        d_im_storage_bytes_nonzero_w && (d_src0_base_w < 192) && d_im_src_cross_128_w,
        d_im_storage_bytes_nonzero_w && (d_src0_base_w < 128) && d_im_src_cross_64_w,
        d_im_storage_bytes_nonzero_w && (d_src0_base_w < 64)};
    wire [REGION_COUNT-1:0] d_im_src_byte_regions_w;
    genvar im_src_region_bank_g;
    generate
        for (im_src_region_bank_g=0; im_src_region_bank_g<BANKS;
             im_src_region_bank_g=im_src_region_bank_g+1) begin : g_im_src_byte_regions
            assign d_im_src_byte_regions_w[im_src_region_bank_g*REGIONS_PER_BANK +:
                                               REGIONS_PER_BANK] =
                {REGIONS_PER_BANK{d_src0_bank_w == im_src_region_bank_g}} &
                d_im_src_local_regions_w;
        end
    endgenerate
    wire [8:0] d_im_slice_rows_w = dispatch_im_slice_rows_r;
    wire [16:0] d_im_dst_end_w = d_dst_base_w + d_im_slice_rows_w;
    wire [4:0] d_rq_shift_w = dispatch_desc_r[72:68];
    wire signed [7:0] d_rq_zero_w = dispatch_desc_r[67:60];
    wire signed [7:0] d_rq_clamp_min_w = dispatch_desc_r[59:52];
    wire signed [7:0] d_rq_clamp_max_w = dispatch_desc_r[51:44];
    wire d_rq_relu_w = dispatch_desc_r[43];
    wire d_rq_bias_w = dispatch_desc_r[42];
    wire [8:0] d_t_rows_w = dispatch_desc_r[82:74];
    wire [1:0] d_t_mode_w = dispatch_desc_r[73:72];
    wire [4:0] d_t_shift_w = dispatch_desc_r[71:67];
    wire signed [7:0] d_t_scalar_w = dispatch_desc_r[66:59];
    wire d_t_ext_w = dispatch_desc_r[58];
    wire d_t_binary_w = (d_t_mode_w == 2'd1) || (d_t_mode_w == 2'd2);
    // F14: a unary hard-swish may update exactly the rows it reads. The tensor
    // pipeline captures each source response before writing its corresponding
    // destination row; strict RAW/WAR/WAW admission reserves the full region.
    // Offset aliases and every other in-place opcode remain illegal.
    wire d_t_inplace_hswish_w = d_t_ext_w && (d_t_mode_w == 2'd3) &&
        (d_t_scalar_w == 8'sd1) && (d_src0_base_w == d_dst_base_w);
    wire [9:0] d_t_src0_end_w = {2'b0,d_src0_base_w} + d_t_rows_w;
    wire [9:0] d_t_src1_end_w = {2'b0,d_src1_base_w} + d_t_rows_w;
    wire [9:0] d_t_dst_end_w = {2'b0,d_dst_base_w} + d_t_rows_w;
    wire [7:0] d_p_in_h_w = dispatch_desc_r[82:75];
    wire [7:0] d_p_in_w_w = dispatch_desc_r[74:67];
    wire [4:0] d_p_channels_w = dispatch_desc_r[66:62];
    wire [3:0] d_p_kh_w = dispatch_desc_r[61:58];
    wire [3:0] d_p_kw_w = dispatch_desc_r[57:54];
    wire [3:0] d_p_sh_w = dispatch_desc_r[53:50];
    wire [3:0] d_p_sw_w = dispatch_desc_r[49:46];
    wire [3:0] d_p_pt_w = dispatch_desc_r[45:42];
    wire [3:0] d_p_pl_w = dispatch_desc_r[41:38];
    wire [7:0] d_p_out_y_w = dispatch_desc_r[37:30];
    wire [7:0] d_p_out_x_w = dispatch_desc_r[29:22];
    wire [4:0] d_p_points_w = dispatch_desc_r[21:17];
    wire [7:0] d_p_out_w_w = dispatch_desc_r[16:9];
    wire [1:0] d_p_mode_w = dispatch_desc_r[8:7];
    wire [8:0] d_route_rows_w = dispatch_desc_r[82:74];
    wire [4:0] d_route_src0_channels_w = dispatch_desc_r[73:69];
    wire [4:0] d_route_src1_channels_w = dispatch_desc_r[68:64];
    wire [3:0] d_route_src0_lane_w = dispatch_desc_r[63:60];
    wire [3:0] d_route_src1_lane_w = dispatch_desc_r[59:56];
    wire [3:0] d_route_dst_lane_w = dispatch_desc_r[55:52];
    wire [1:0] d_route_mode_w = dispatch_desc_r[51:50];
    wire d_route_binary_w = (d_route_mode_w == 2'd0);
    wire [9:0] d_route_src0_end_w = {2'b0,d_src0_base_w} + d_route_rows_w;
    wire [9:0] d_route_src1_end_w = {2'b0,d_src1_base_w} + d_route_rows_w;
    wire [9:0] d_route_dst_end_w = {2'b0,d_dst_base_w} + d_route_rows_w;
    wire [5:0] d_route_src0_lane_end_w = {2'b0,d_route_src0_lane_w} + d_route_src0_channels_w;
    wire [5:0] d_route_src1_lane_end_w = {2'b0,d_route_src1_lane_w} + d_route_src1_channels_w;
    wire [5:0] d_route_dst_lane_end_w = {2'b0,d_route_dst_lane_w} + d_route_src0_channels_w +
        (d_route_binary_w ? d_route_src1_channels_w : 5'd0);
    wire [7:0] d_up_in_h_w = dispatch_desc_r[82:75];
    wire [7:0] d_up_in_w_w = dispatch_desc_r[74:67];
    wire [7:0] d_up_out_h_w = dispatch_desc_r[66:59];
    wire [7:0] d_up_out_w_w = dispatch_desc_r[58:51];
    wire [7:0] d_up_first_y_w = dispatch_desc_r[50:43];
    wire [7:0] d_up_first_x_w = dispatch_desc_r[42:35];
    wire [8:0] d_up_points_w = dispatch_desc_r[34:26];
    wire [3:0] d_up_scale_h_w = dispatch_desc_r[25:22];
    wire [3:0] d_up_scale_w_w = dispatch_desc_r[21:18];
    wire [4:0] d_up_channels_w = dispatch_desc_r[17:13];
    wire [15:0] d_up_in_rows_w = dispatch_spatial_in_rows_r;
    wire [15:0] d_up_out_rows_w = dispatch_up_out_rows_r;
    wire [15:0] d_up_first_linear_w = dispatch_up_first_linear_r;
    wire [16:0] d_up_last_linear_w = {1'b0,d_up_first_linear_w} + d_up_points_w;
    wire [19:0] d_up_expected_h_w = dispatch_up_expected_h_r;
    wire [19:0] d_up_expected_w_w = dispatch_up_expected_w_r;
    wire [16:0] d_spatial_src_end_w = {9'b0,d_src0_base_w} + dispatch_spatial_in_rows_r;
    wire [16:0] d_up_src_end_w = d_spatial_src_end_w;
    wire [16:0] d_up_dst_end_w = {9'b0,d_dst_base_w} + d_up_out_rows_w;
    wire [15:0] d_p_in_rows_w = dispatch_spatial_in_rows_r;
    wire [16:0] d_p_src_end_w = d_spatial_src_end_w;
    wire [9:0] d_p_dst_end_w = {2'b0,d_dst_base_w} + d_p_points_w;
    wire [10:0] d_rq_src_end_w = {3'b0,d_src0_base_w} + ({6'b0,d_m_w} << 2);
    wire [10:0] d_rq_bias_end_w = {3'b0,d_src1_base_w} + 4;
    wire [10:0] d_rq_dst_end_w = {3'b0,d_dst_base_w} + d_m_w;
    wire [16:0] d_dma_rows_w = ({1'b0,d_count_w} + 15) >> 4;
    wire [9:0] d_src0_k_end_w = {2'b0,d_src0_base_w} + d_k_w;
    wire [9:0] d_src1_k_end_w = {2'b0,d_src1_base_w} + d_k_w;
    wire [9:0] d_gemm_dst_end_w = {2'b0,d_dst_base_w} + 64;
    wire [9:0] d_load_end_w = {2'b0,d_dst_base_w} + d_dma_rows_w;
    wire [9:0] d_store_end_w = {2'b0,d_src0_base_w} + d_dma_rows_w;
    wire [9:0] d_post_src_end_w = {2'b0,d_src0_base_w} + d_post_rows_w;
    wire [9:0] d_post_src1_end_w = {2'b0,d_src1_base_w} + d_post_rows_w;
    wire [9:0] d_post_dst_end_w = {2'b0,d_dst_base_w} + d_post_rows_w;

    reg dispatch_illegal_w;
    reg [BANKS-1:0] dispatch_rd_mask_w,dispatch_wr_mask_w;
    reg [REGION_COUNT-1:0] dispatch_rd_regions_w,dispatch_wr_regions_w;
    always @* begin
        dispatch_illegal_w = 1'b0;
        dispatch_rd_mask_w = {BANKS{1'b0}};
        dispatch_wr_mask_w = {BANKS{1'b0}};
        dispatch_rd_regions_w = {REGION_COUNT{1'b0}};
        dispatch_wr_regions_w = {REGION_COUNT{1'b0}};
        case (d_opcode_w)
            OP_GEMM: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w) | bank_bit(d_src1_bank_w) |
                    (dispatch_desc_r[61] ? bank_bit(d_dst_bank_w) : {BANKS{1'b0}});
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_k_w) |
                    region_range(d_src1_bank_w,d_src1_base_w,d_k_w) |
                    (dispatch_desc_r[61] ? region_range(d_dst_bank_w,d_dst_base_w,32'd64) :
                     {REGION_COUNT{1'b0}});
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,32'd64);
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
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_dma_rows_w);
                dispatch_illegal_w = (d_dst_bank_w >= BANKS) ||
                    (d_count_w == 0) || (d_count_w > DEPTH*16) ||
                    (d_load_end_w > DEPTH);
            end
            OP_POST: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w) |
                    ((d_post_mode_w == 2'd2) ? bank_bit(d_src1_bank_w) : {BANKS{1'b0}});
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_post_rows_w) |
                    ((d_post_mode_w == 2'd2) ? region_range(d_src1_bank_w,d_src1_base_w,d_post_rows_w) :
                     {REGION_COUNT{1'b0}});
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_post_rows_w);
                // ADD32 may accumulate in place (src0 == dst).  The post
                // engine reads each row before writing it, and the scratchpad
                // now stalls both halves of an ADD read pair atomically while
                // that bank is committing an older result.  Other post modes
                // retain the conservative distinct source/destination rule.
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_dst_bank_w >= BANKS) ||
                    ((d_src0_bank_w == d_dst_bank_w) && (d_post_mode_w != 2'd2)) ||
                    ((d_post_mode_w == 2'd2) && ((d_src1_bank_w >= BANKS) ||
                     (d_src1_bank_w == d_src0_bank_w) || (d_src1_bank_w == d_dst_bank_w))) ||
                    (d_post_rows_w == 0) || (d_post_rows_w > DEPTH) ||
                    (d_post_src_end_w > DEPTH) ||
                    ((d_post_mode_w == 2'd2) && (d_post_src1_end_w > DEPTH)) ||
                    (d_post_dst_end_w > DEPTH) ||
                    (dispatch_desc_r[7:2] != 0) || (d_post_mode_w > 2);
            end
            OP_IM2COL: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w);
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = d_im_src_byte_regions_w;
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_im_slice_rows_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_dst_bank_w >= BANKS) || (d_src0_bank_w == d_dst_bank_w) ||
                    (d_im_in_h_w == 0) || (d_im_in_w_w == 0) || (d_im_in_c_w == 0) ||
                    (d_im_kernel_h_w == 0) || (d_im_kernel_w_w == 0) ||
                    (d_im_stride_h_w == 0) || (d_im_stride_w_w == 0) ||
                    (d_im_points_w == 0) || (d_im_points_w > 16) ||
                    (d_im_out_w_w == 0) || (d_im_out_x_w >= d_im_out_w_w) ||
                    // S72 prepared rows are zero exactly when total K is zero
                    // or the requested 256-entry slice starts beyond total K.
                    (d_im_slice_rows_w == 0) ||
                    (d_im_src_pixel_stride16_w && (d_im_in_c_w > 16)) ||
                    d_im_src_overflow_w || (d_im_dst_end_w > DEPTH) ||
                    ((d_im_tile_w_w != 0) && ((d_im_tile_w_w > 16) ||
                     (d_im_tile_w_w > d_im_points_w) ||
                     ({1'b0,d_im_out_x_w} + d_im_tile_w_w > d_im_out_w_w)));
            end
            OP_REQUANT: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w) | bank_bit(d_src1_bank_w);
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,{25'b0,d_m_w,2'b0}) |
                    region_range(d_src1_bank_w,d_src1_base_w,32'd4);
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_m_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_src1_bank_w >= BANKS) || (d_dst_bank_w >= BANKS) ||
                    (d_src0_bank_w == d_src1_bank_w) ||
                    (d_src0_bank_w == d_dst_bank_w) ||
                    (d_src1_bank_w == d_dst_bank_w) ||
                    (d_m_w == 0) || (d_m_w > 16) ||
                    (d_n_w == 0) || (d_n_w > 16) ||
                    (d_rq_src_end_w > DEPTH) || (d_rq_bias_end_w > DEPTH) ||
                    (d_rq_dst_end_w > DEPTH) ||
                    ($signed(d_rq_clamp_min_w) > $signed(d_rq_clamp_max_w)) ||
                    (dispatch_desc_r[41:0] != 0);
            end
            OP_TENSOR: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w) |
                    (d_t_binary_w ? bank_bit(d_src1_bank_w) : {BANKS{1'b0}});
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_t_rows_w) |
                    (d_t_binary_w ? region_range(d_src1_bank_w,d_src1_base_w,d_t_rows_w) :
                     {REGION_COUNT{1'b0}});
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_t_rows_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_dst_bank_w >= BANKS) ||
                    ((d_src0_bank_w == d_dst_bank_w) && !d_t_inplace_hswish_w) ||
                    (d_t_binary_w && ((d_src1_bank_w >= BANKS) ||
                     (d_src0_bank_w == d_src1_bank_w) || (d_src1_bank_w == d_dst_bank_w))) ||
                    (d_t_rows_w == 0) || (d_t_rows_w > DEPTH) ||
                    (d_t_src0_end_w > DEPTH) || (d_t_dst_end_w > DEPTH) ||
                    (d_t_binary_w && (d_t_src1_end_w > DEPTH)) ||
                    (dispatch_desc_r[57:0] != 0);
            end
            OP_POOL: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w);
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_p_in_rows_w);
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_p_points_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) || (d_dst_bank_w >= BANKS) ||
                    (d_src0_bank_w == d_dst_bank_w) || (d_p_in_h_w == 0) || (d_p_in_w_w == 0) ||
                    (d_p_channels_w == 0) || (d_p_channels_w > 16) || (d_p_points_w == 0) ||
                    (d_p_points_w > 16) || (d_p_out_w_w == 0) || (d_p_out_x_w >= d_p_out_w_w) ||
                    (d_p_mode_w > 2) || ((d_p_mode_w != 2) && ((d_p_kh_w == 0) ||
                     (d_p_kw_w == 0) || (d_p_sh_w == 0) || (d_p_sw_w == 0))) ||
                    ((d_p_mode_w == 2) && (d_p_points_w != 1)) ||
                    (d_p_in_rows_w == 0) || (d_p_in_rows_w > DEPTH) ||
                    (d_p_src_end_w > DEPTH) || (d_p_dst_end_w > DEPTH) ||
                    (dispatch_desc_r[6:0] != 0);
            end
            OP_ROUTE: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w) |
                    (d_route_binary_w ? bank_bit(d_src1_bank_w) : {BANKS{1'b0}});
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_route_rows_w) |
                    (d_route_binary_w ? region_range(d_src1_bank_w,d_src1_base_w,d_route_rows_w) :
                     {REGION_COUNT{1'b0}});
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_route_rows_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) || (d_dst_bank_w >= BANKS) ||
                    (d_src0_bank_w == d_dst_bank_w) || (d_route_mode_w > 1) ||
                    (d_route_binary_w && ((d_src1_bank_w >= BANKS) ||
                     (d_src1_bank_w == d_src0_bank_w) || (d_src1_bank_w == d_dst_bank_w))) ||
                    (!d_route_binary_w && ((d_src1_bank_w != 0) || (d_src1_base_w != 0) ||
                     (d_route_src1_channels_w != 0) || (d_route_src1_lane_w != 0))) ||
                    (d_route_rows_w == 0) || (d_route_rows_w > DEPTH) ||
                    (d_route_src0_channels_w == 0) || (d_route_src0_channels_w > 16) ||
                    (d_route_binary_w && ((d_route_src1_channels_w == 0) ||
                     (d_route_src1_channels_w > 16))) ||
                    (d_route_src0_lane_end_w > 16) ||
                    (d_route_binary_w && (d_route_src1_lane_end_w > 16)) ||
                    (d_route_dst_lane_end_w > 16) ||
                    (d_route_src0_end_w > DEPTH) ||
                    (d_route_binary_w && (d_route_src1_end_w > DEPTH)) ||
                    (d_route_dst_end_w > DEPTH) || (dispatch_desc_r[49:0] != 0);
            end
            OP_UPSAMPLE: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w);
                dispatch_wr_mask_w = bank_bit(d_dst_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_up_in_rows_w);
                dispatch_wr_regions_w = region_range(d_dst_bank_w,d_dst_base_w,d_up_out_rows_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) || (d_dst_bank_w >= BANKS) ||
                    (d_src0_bank_w == d_dst_bank_w) || (d_src1_bank_w != 0) ||
                    (d_src1_base_w != 0) || (d_up_in_h_w == 0) || (d_up_in_w_w == 0) ||
                    (d_up_out_h_w == 0) || (d_up_out_w_w == 0) ||
                    (d_up_scale_h_w == 0) || (d_up_scale_w_w == 0) ||
                    (d_up_channels_w == 0) || (d_up_channels_w > 16) ||
                    (d_up_points_w == 0) || (d_up_points_w > DEPTH) ||
                    (d_up_first_y_w >= d_up_out_h_w) || (d_up_first_x_w >= d_up_out_w_w) ||
                    (d_up_expected_h_w != d_up_out_h_w) ||
                    (d_up_expected_w_w != d_up_out_w_w) ||
                    (d_up_last_linear_w > d_up_out_rows_w) ||
                    (d_up_src_end_w > DEPTH) || (d_up_dst_end_w > DEPTH) ||
                    (dispatch_desc_r[12:0] != 0);
            end
            OP_STORE: begin
                dispatch_rd_mask_w = bank_bit(d_src0_bank_w);
                dispatch_rd_regions_w = region_range(d_src0_bank_w,d_src0_base_w,d_dma_rows_w);
                dispatch_illegal_w = (d_src0_bank_w >= BANKS) ||
                    (d_count_w == 0) || (d_count_w > DEPTH*16) ||
                    (d_store_end_w > DEPTH);
            end
            default: dispatch_illegal_w = 1'b1;
        endcase
        if (dispatch_panel_k_r != 0) begin
            // Private full-channel1x1 append records only. Public legality
            // is checked above unchanged, including full-width row bounds.
            dispatch_illegal_w = dispatch_illegal_w || S2_SHADOW_A == 0 ||
                d_opcode_w != OP_IM2COL || dispatch_panel_k_r > DEPTH ||
                dispatch_panel_k_r[3:0] != 0 || d_im_in_c_w != 16 ||
                d_im_in_h_w != 4 || d_im_in_w_w != 4 ||
                d_im_kernel_h_w != 1 || d_im_kernel_w_w != 1 ||
                d_im_stride_h_w != 1 || d_im_stride_w_w != 1 ||
                d_im_pad_top_w != 0 || d_im_pad_left_w != 0 ||
                d_im_out_y_w != 0 || d_im_out_x_w != 0 ||
                d_im_out_w_w != 4 || d_im_tile_w_w != 4 ||
                !d_im_src_pixel_stride16_w || d_im_k_slice_w != 0 ||
                d_dst_bank_w > 1 || d_dst_base_w[3:0] != 0 ||
                ({1'b0,d_dst_base_w} + 9'd16 > dispatch_panel_k_r);
        end
    end

    // S73: resolve the S2 GEMM shadow selection and effective read ownership
    // before the registered validation boundary.  This removes pair-builder
    // selection and slot identity comparison from the scoreboard/enqueue cone.
    wire dispatch_s2_gemm_explicit_w =
        (d_opcode_w == OP_GEMM) && dispatch_desc_r[62];
    wire dispatch_s2_gemm_hint_tile_w = dispatch_desc_r[63];
    wire [S2_SLOT_W-1:0] dispatch_s2_gemm_hint_slot_w =
        dispatch_s2_gemm_hint_tile_w ?
            ((s2_pair_build_count_r == 2) ? s2_pair_build1_r : s2_pair_slot1_r) :
            ((s2_pair_build_count_r != 0) ? s2_pair_build0_r : s2_pair_slot0_r);
    wire dispatch_s2_gemm_hint_alloc_w =
        s2_slot_alloc_r[dispatch_s2_gemm_hint_slot_w];
    wire dispatch_s2_gemm_hint_identity_w =
        (d_src0_bank_w == s2_slot_bank_r[dispatch_s2_gemm_hint_slot_w]) &&
        (d_src0_base_w == s2_slot_base_r[dispatch_s2_gemm_hint_slot_w]) &&
        (d_m_w == s2_slot_m_r[dispatch_s2_gemm_hint_slot_w]) &&
        (d_k_w == s2_slot_k_r[dispatch_s2_gemm_hint_slot_w]);
    wire dispatch_s2_gemm_legacy_match_w =
        s2_pending_valid_r &&
        (d_src0_bank_w == s2_pending_bank_r) &&
        (d_src0_base_w == s2_pending_base_r) &&
        (d_m_w == s2_pending_m_r) &&
        (d_k_w == s2_pending_k_r);
    wire dispatch_s2_gemm_match_w =
        (S2_SHADOW_A != 0) &&
        (d_opcode_w == OP_GEMM) &&
        (dispatch_s2_gemm_explicit_w ?
            (dispatch_s2_gemm_hint_alloc_w &&
             dispatch_s2_gemm_hint_identity_w) :
            dispatch_s2_gemm_legacy_match_w);
    wire [S2_SLOT_W-1:0] dispatch_s2_gemm_selected_slot_w =
        dispatch_s2_gemm_explicit_w ?
            dispatch_s2_gemm_hint_slot_w : s2_pending_slot_r;
    wire [BANKS-1:0] dispatch_s2_effective_rd_mask_w =
        dispatch_s2_gemm_match_w ?
            (dispatch_rd_mask_w & ~bank_bit(d_src0_bank_w)) :
            dispatch_rd_mask_w;
    wire [REGION_COUNT-1:0] dispatch_s2_effective_rd_regions_w =
        dispatch_s2_gemm_match_w ?
            (dispatch_rd_regions_w &
             ~region_range(d_src0_bank_w,d_src0_base_w,d_k_w)) :
            dispatch_rd_regions_w;

    // S65 frontend preparation stage 2.  The small out*stride products were
    // registered with dispatch_desc_r.  This boundary performs at most the
    // first 8x8 address multiply and carries its result into the validated
    // record; it does not add a command or engine cycle.
    wire signed [12:0] dispatch_im_initial_y_w =
        $signed({1'b0,dispatch_im_initial_y_stride_r}) -
        $signed({9'b0,d_im_pad_top_w});
    wire signed [12:0] dispatch_im_initial_x_w =
        $signed({1'b0,dispatch_im_initial_x_stride_r}) -
        $signed({9'b0,d_im_pad_left_w});
    wire dispatch_im_initial_in_range_w =
        !dispatch_im_initial_y_w[12] && !dispatch_im_initial_x_w[12] &&
        (dispatch_im_initial_y_w[11:0] < {4'b0,d_im_in_h_w}) &&
        (dispatch_im_initial_x_w[11:0] < {4'b0,d_im_in_w_w});
    wire signed [21:0] dispatch_im_initial_row_base_w =
        $signed(dispatch_im_initial_y_w) * $signed({1'b0,d_im_in_w_w});
    wire signed [22:0] dispatch_im_initial_pixel_w =
        $signed({dispatch_im_initial_row_base_w[21],dispatch_im_initial_row_base_w}) +
        $signed({{10{dispatch_im_initial_x_w[12]}},dispatch_im_initial_x_w});
    wire signed [22:0] dispatch_im_initial_rowzero_pixel_w =
        dispatch_im_initial_pixel_w -
        $signed({11'b0,dispatch_im_initial_x_stride_r});
    wire [20:0] dispatch_im_lane_y_step_w =
        dispatch_im_row_pitch_r * d_im_stride_h_w;

    reg validated_valid_r,validated_illegal_r;
    reg [8:0] validated_panel_k_r;
    reg validated_weight_reuse_r,validated_weight_epoch_r;
    reg [127:0] validated_desc_r;
    reg [BANKS-1:0] validated_rd_mask_r,validated_wr_mask_r;
    reg [REGION_COUNT-1:0] validated_rd_regions_r,validated_wr_regions_r;
    reg validated_s2_gemm_match_r;
    reg [S2_SLOT_W-1:0] validated_s2_gemm_selected_slot_r;
    reg [BANKS-1:0] validated_s2_effective_rd_mask_r;
    reg [REGION_COUNT-1:0] validated_s2_effective_rd_regions_r;
    reg [11:0] validated_im_initial_y_stride_r;
    reg [11:0] validated_im_initial_x_stride_r;
    reg validated_im_initial_in_range_r;
    reg signed [22:0] validated_im_initial_pixel_r;
    reg signed [22:0] validated_im_initial_rowzero_pixel_r;
    reg [8:0] validated_im_pixel_span_r;
    reg [16:0] validated_im_row_pitch_r;
    reg [12:0] validated_im_lane_x_step_r;
    reg [20:0] validated_im_lane_y_step_r;
    reg [12:0] validated_im_kernel_width_r;
    reg [8:0] validated_im_slice_rows_r;
    wire validated_consume_w;
    wire validated_load_w = dispatch_valid_r && !validated_valid_r;
    assign dispatch_consume_w = validated_load_w;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            validated_valid_r <= 1'b0;
            validated_illegal_r <= 1'b0;
            validated_panel_k_r <= 0;
            validated_weight_reuse_r <= 0; validated_weight_epoch_r <= 0;
            validated_desc_r <= 128'b0;
            validated_rd_mask_r <= {BANKS{1'b0}};
            validated_wr_mask_r <= {BANKS{1'b0}};
            validated_rd_regions_r <= {REGION_COUNT{1'b0}};
            validated_wr_regions_r <= {REGION_COUNT{1'b0}};
            validated_s2_gemm_match_r <= 1'b0;
            validated_s2_gemm_selected_slot_r <= {S2_SLOT_W{1'b0}};
            validated_s2_effective_rd_mask_r <= {BANKS{1'b0}};
            validated_s2_effective_rd_regions_r <= {REGION_COUNT{1'b0}};
            validated_im_initial_y_stride_r <= 12'b0;
            validated_im_initial_x_stride_r <= 12'b0;
            validated_im_initial_in_range_r <= 1'b0;
            validated_im_initial_pixel_r <= 23'sb0;
            validated_im_initial_rowzero_pixel_r <= 23'sb0;
            validated_im_pixel_span_r <= 9'b0;
            validated_im_row_pitch_r <= 17'b0;
            validated_im_lane_x_step_r <= 13'b0;
            validated_im_lane_y_step_r <= 21'b0;
            validated_im_kernel_width_r <= 13'b0;
            validated_im_slice_rows_r <= 9'b0;
        end else begin
            case ({validated_load_w,validated_consume_w})
                2'b10,2'b11: begin
                    validated_valid_r <= 1'b1;
                    validated_illegal_r <= dispatch_illegal_w;
                    validated_desc_r <= dispatch_desc_r;
                    validated_panel_k_r <= dispatch_panel_k_r;
                    validated_weight_reuse_r <= dispatch_weight_reuse_r;
                    validated_weight_epoch_r <= dispatch_weight_epoch_r;
                    validated_rd_mask_r <= dispatch_rd_mask_w;
                    validated_wr_mask_r <= dispatch_wr_mask_w;
                    validated_rd_regions_r <= dispatch_rd_regions_w;
                    validated_wr_regions_r <= dispatch_wr_regions_w;
                    validated_s2_gemm_match_r <= dispatch_s2_gemm_match_w;
                    validated_s2_gemm_selected_slot_r <=
                        dispatch_s2_gemm_selected_slot_w;
                    validated_s2_effective_rd_mask_r <=
                        dispatch_s2_effective_rd_mask_w;
                    validated_s2_effective_rd_regions_r <=
                        dispatch_s2_effective_rd_regions_w;
                    validated_im_initial_y_stride_r <= dispatch_im_initial_y_stride_r;
                    validated_im_initial_x_stride_r <= dispatch_im_initial_x_stride_r;
                    validated_im_initial_in_range_r <= dispatch_im_initial_in_range_w;
                    validated_im_initial_pixel_r <= dispatch_im_initial_pixel_w;
                    validated_im_initial_rowzero_pixel_r <=
                        dispatch_im_initial_rowzero_pixel_w;
                    validated_im_pixel_span_r <= dispatch_im_pixel_span_r;
                    validated_im_row_pitch_r <= dispatch_im_row_pitch_r;
                    validated_im_lane_x_step_r <= dispatch_im_lane_x_step_r;
                    validated_im_lane_y_step_r <= dispatch_im_lane_y_step_w;
                    validated_im_kernel_width_r <= dispatch_im_kernel_width_r;
                    validated_im_slice_rows_r <= dispatch_im_slice_rows_r;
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
    wire [7:0] v_im_in_h_w = validated_desc_r[82:75];
    wire [7:0] v_im_in_w_w = validated_desc_r[74:67];
    wire [7:0] v_im_in_c_w = validated_desc_r[66:59];
    wire [3:0] v_im_kernel_h_w = validated_desc_r[58:55];
    wire [3:0] v_im_kernel_w_w = validated_desc_r[54:51];
    wire [3:0] v_im_stride_h_w = validated_desc_r[50:47];
    wire [3:0] v_im_stride_w_w = validated_desc_r[46:43];
    wire [3:0] v_im_pad_top_w = validated_desc_r[42:39];
    wire [3:0] v_im_pad_left_w = validated_desc_r[38:35];
    wire [7:0] v_im_out_y_w = validated_desc_r[34:27];
    wire [7:0] v_im_out_x_w = validated_desc_r[26:19];
    wire [4:0] v_im_points_w = validated_desc_r[18:14];
    wire [7:0] v_im_out_w_w = validated_desc_r[13:6];
    wire [4:0] v_im_tile_w_w = validated_desc_r[5:1];
    wire v_im_src_pixel_stride16_w = validated_desc_r[0];
    wire [10:0] v_im_k_slice_w = {v_src1_bank_w,v_src1_base_w};
    wire [8:0] v_im_k_rows_w = validated_im_slice_rows_r;
    wire [4:0] v_rq_shift_w = validated_desc_r[72:68];
    wire [7:0] v_rq_zero_w = validated_desc_r[67:60];
    wire [7:0] v_rq_clamp_min_w = validated_desc_r[59:52];
    wire [7:0] v_rq_clamp_max_w = validated_desc_r[51:44];
    wire v_rq_relu_w = validated_desc_r[43];
    wire v_rq_bias_w = validated_desc_r[42];
    wire [8:0] v_t_rows_w = validated_desc_r[82:74];
    wire [1:0] v_t_mode_w = validated_desc_r[73:72];
    wire [4:0] v_t_shift_w = validated_desc_r[71:67];
    wire [7:0] v_t_scalar_w = validated_desc_r[66:59];
    wire v_t_ext_w = validated_desc_r[58];
    wire [7:0] v_p_in_h_w = validated_desc_r[82:75];
    wire [7:0] v_p_in_w_w = validated_desc_r[74:67];
    wire [4:0] v_p_channels_w = validated_desc_r[66:62];
    wire [3:0] v_p_kh_w = validated_desc_r[61:58];
    wire [3:0] v_p_kw_w = validated_desc_r[57:54];
    wire [3:0] v_p_sh_w = validated_desc_r[53:50];
    wire [3:0] v_p_sw_w = validated_desc_r[49:46];
    wire [3:0] v_p_pt_w = validated_desc_r[45:42];
    wire [3:0] v_p_pl_w = validated_desc_r[41:38];
    wire [7:0] v_p_out_y_w = validated_desc_r[37:30];
    wire [7:0] v_p_out_x_w = validated_desc_r[29:22];
    wire [4:0] v_p_points_w = validated_desc_r[21:17];
    wire [7:0] v_p_out_w_w = validated_desc_r[16:9];
    wire [1:0] v_p_mode_w = validated_desc_r[8:7];
    wire [8:0] v_route_rows_w = validated_desc_r[82:74];
    wire [4:0] v_route_src0_channels_w = validated_desc_r[73:69];
    wire [4:0] v_route_src1_channels_w = validated_desc_r[68:64];
    wire [3:0] v_route_src0_lane_w = validated_desc_r[63:60];
    wire [3:0] v_route_src1_lane_w = validated_desc_r[59:56];
    wire [3:0] v_route_dst_lane_w = validated_desc_r[55:52];
    wire [1:0] v_route_mode_w = validated_desc_r[51:50];
    wire [7:0] v_up_in_h_w = validated_desc_r[82:75];
    wire [7:0] v_up_in_w_w = validated_desc_r[74:67];
    wire [7:0] v_up_out_h_w = validated_desc_r[66:59];
    wire [7:0] v_up_out_w_w = validated_desc_r[58:51];
    wire [7:0] v_up_first_y_w = validated_desc_r[50:43];
    wire [7:0] v_up_first_x_w = validated_desc_r[42:35];
    wire [8:0] v_up_points_w = validated_desc_r[34:26];
    wire [3:0] v_up_scale_h_w = validated_desc_r[25:22];
    wire [3:0] v_up_scale_w_w = validated_desc_r[21:18];
    wire [4:0] v_up_channels_w = validated_desc_r[17:13];

    // At most two GEMMs can be in flight: one compute context and one ordered
    // shadow/drain context. Completion metadata therefore uses a depth-two FIFO.
    reg [BANKS-1:0] gemm_meta_rd_r [0:1];
    reg [BANKS-1:0] gemm_meta_wr_r [0:1];
    reg [REGION_COUNT-1:0] gemm_meta_rd_regions_r [0:1];
    reg [REGION_COUNT-1:0] gemm_meta_wr_regions_r [0:1];
    reg             gemm_meta_rd_live_r [0:1];
    reg             gemm_meta_shadow_r [0:1];
    reg             gemm_meta_accumulate_r [0:1];
    reg [S2_SLOT_W-1:0] gemm_meta_slot_r [0:1];
    reg             gemm_meta_head_r,gemm_meta_tail_r;
    reg             gemm_meta_release_head_r;
    reg [1:0]       gemm_meta_count_r;
    wire             gemm_compute_done_w;
    wire [BANKS-1:0] gemm_meta_head_rd_w = gemm_meta_rd_r[gemm_meta_head_r];
    wire [BANKS-1:0] gemm_meta_head_wr_w = gemm_meta_wr_r[gemm_meta_head_r];
    wire [REGION_COUNT-1:0] gemm_meta_head_rd_regions_w = gemm_meta_rd_regions_r[gemm_meta_head_r];
    wire [REGION_COUNT-1:0] gemm_meta_head_wr_regions_w = gemm_meta_wr_regions_r[gemm_meta_head_r];
    wire gemm_meta_head_rd_live_w = gemm_meta_rd_live_r[gemm_meta_head_r];
    wire gemm_meta_head_shadow_w = gemm_meta_shadow_r[gemm_meta_head_r];
    wire gemm_meta_head_accumulate_w = gemm_meta_accumulate_r[gemm_meta_head_r];
    wire [S2_SLOT_W-1:0] gemm_meta_head_slot_w = gemm_meta_slot_r[gemm_meta_head_r];
    // Source A/B ownership can be released at snapshot, but an in-place
    // accumulator remains a live read until its drain has consumed old C.
    wire gemm_meta_release_accumulate_w = gemm_meta_accumulate_r[gemm_meta_release_head_r];
    wire [BANKS-1:0] gemm_meta_release_rd_w = gemm_meta_rd_r[gemm_meta_release_head_r] &
        ~(gemm_meta_release_accumulate_w ? gemm_meta_wr_r[gemm_meta_release_head_r] : {BANKS{1'b0}});
    wire [REGION_COUNT-1:0] gemm_meta_release_rd_regions_w =
        gemm_meta_rd_regions_r[gemm_meta_release_head_r] &
        ~(gemm_meta_release_accumulate_w ? gemm_meta_wr_regions_r[gemm_meta_release_head_r] :
          {REGION_COUNT{1'b0}});
    wire gemm_meta_release_rd_live_w = gemm_meta_rd_live_r[gemm_meta_release_head_r];
    wire gemm_early_rd_release_w = gemm_compute_done_w && gemm_meta_release_rd_live_w;
    wire gemm_meta_space_w = (gemm_meta_count_r < 2);

    wire [S2_SLOTS-1:0] s2_slot_free_w = ~s2_slot_alloc_r;
    wire [S2_SLOTS-1:0] s2_slot_open_w = s2_pending_valid_r ?
        ({{(S2_SLOTS-1){1'b0}},1'b1} << s2_pending_slot_r) : {S2_SLOTS{1'b0}};
    wire [S2_SLOTS-1:0] s2_slot_ref_zero_w = {
        (s2_slot_ref3_r == 0),(s2_slot_ref2_r == 0),
        (s2_slot_ref1_r == 0),(s2_slot_ref0_r == 0)};
    // F05b: a prefetched but unbound tile pair is still an owner.
    // REQUANT/STORE may close the legacy pending token between its two
    // IM2COLs; that must not free either builder slot before GEMM binds it.
    wire [S2_SLOTS-1:0] s2_builder_owned_w =
        ((s2_pair_build_count_r != 0) ?
          (4'b0001 << s2_pair_build0_r) : 4'b0000) |
        ((s2_pair_build_count_r == 2) ?
          (4'b0001 << s2_pair_build1_r) : 4'b0000);
    wire [S2_SLOTS-1:0] s2_slot_reclaim_w = s2_slot_alloc_r &
        s2_slot_ready_r & s2_slot_ref_zero_w & ~s2_slot_open_w & ~s2_builder_owned_w;
    wire [S2_SLOTS-1:0] s2_slot_available_mask_w =
        (|s2_slot_free_w) ? s2_slot_free_w : s2_slot_reclaim_w;
    wire s2_slot_available_w = |s2_slot_available_mask_w;
    // Fill all physically free slots before reclaiming a resident slot.  Pair
    // mapping below records the actual ids, so no ISA-visible slot numbering is
    // required and odd final tile pairs cannot desynchronise the allocator.
    wire [S2_SLOT_W-1:0] s2_alloc_slot_w = s2_slot_available_mask_w[0] ? 2'd0 :
        s2_slot_available_mask_w[1] ? 2'd1 :
        s2_slot_available_mask_w[2] ? 2'd2 : 2'd3;
    wire s2_aggregate_w = validated_panel_k_r != 0;
    wire s2_aggregate_first_w = v_dst_base_w == 0;
    wire s2_aggregate_tile_w = v_dst_bank_w == 0;
    wire [S2_SLOT_W-1:0] s2_aggregate_existing_slot_w =
        s2_aggregate_tile_w ? s2_pair_build1_r : s2_pair_build0_r;
    wire s2_aggregate_builder_present_w = s2_aggregate_tile_w ?
        s2_pair_build_count_r == 2 : s2_pair_build_count_r != 0;
    wire s2_aggregate_append_identity_w = s2_aggregate_builder_present_w &&
        s2_slot_alloc_r[s2_aggregate_existing_slot_w] &&
        s2_slot_aggregate_r[s2_aggregate_existing_slot_w] &&
        s2_slot_bank_r[s2_aggregate_existing_slot_w] == v_dst_bank_w &&
        s2_slot_m_r[s2_aggregate_existing_slot_w] == v_im_points_w &&
        s2_slot_k_r[s2_aggregate_existing_slot_w] == validated_panel_k_r &&
        s2_slot_append_row_r[s2_aggregate_existing_slot_w] == {1'b0,v_dst_base_w} &&
        s2_slot_ref_zero_w[s2_aggregate_existing_slot_w];
    wire s2_aggregate_first_order_w = s2_aggregate_tile_w ?
        s2_pair_build_count_r == 1 : s2_pair_build_count_r == 0;
    wire s2_aggregate_protocol_error_w = s2_aggregate_w &&
        (s2_aggregate_first_w ? !s2_aggregate_first_order_w : !s2_aggregate_append_identity_w);
    wire s2_im2col_append_w = s2_aggregate_w && !s2_aggregate_first_w;
    wire [S2_SLOT_W-1:0] s2_im2col_selected_slot_w = s2_im2col_append_w ?
        s2_aggregate_existing_slot_w : s2_alloc_slot_w;
    wire s2_im2col_allocate_w = (S2_SHADOW_A != 0) &&
        (v_opcode_w == OP_IM2COL) &&
        (s2_im2col_append_w ? s2_aggregate_append_identity_w : s2_slot_available_w);
    wire s2_im2col_last_w = !s2_aggregate_w ||
        ({1'b0,v_dst_base_w} + 9'd16 == validated_panel_k_r);
    // GEMM bits 63:62 remain the S52 internal extension: bit62 enables an
    // explicit tile-pair selection and bit63 selects logical tile0/tile1. S55
    // resolves that logical selector to a two-bit physical slot internally.
    wire s2_gemm_explicit_w = (v_opcode_w == OP_GEMM) && validated_desc_r[62];
    wire s2_gemm_hint_tile_w = validated_desc_r[63];
    wire s2_gemm_match_w = validated_s2_gemm_match_r;
    wire s2_aggregate_gemm_incomplete_w = v_opcode_w == OP_GEMM &&
        s2_gemm_match_w && s2_slot_aggregate_r[validated_s2_gemm_selected_slot_r] &&
        s2_slot_append_row_r[validated_s2_gemm_selected_slot_r] !=
        s2_slot_k_r[validated_s2_gemm_selected_slot_r];
    wire [S2_SLOT_W-1:0] s2_gemm_selected_slot_w =
        validated_s2_gemm_selected_slot_r;
    wire [BANKS-1:0] s2_effective_rd_mask_w =
        validated_s2_effective_rd_mask_r;
    wire [REGION_COUNT-1:0] s2_effective_rd_regions_w =
        validated_s2_effective_rd_regions_r;
    // S62: an IM2COL descriptor that owns a private shadow slot has no
    // architectural scratchpad destination.  Its result is consumed only by
    // explicitly paired GEMMs, so retaining the bank1 writer reservation would
    // create a false WAW chain and serialize the descriptor window.
    wire [BANKS-1:0] s2_effective_wr_mask_w = s2_im2col_allocate_w ?
        {BANKS{1'b0}} : validated_wr_mask_r;
    wire [REGION_COUNT-1:0] s2_effective_wr_regions_w = s2_im2col_allocate_w ?
        {REGION_COUNT{1'b0}} : validated_wr_regions_r;

    // ------------------------------------------------------------------
    // Narrow local queues.  Reservation happens on queue insertion.
    // The shadow flag plus two-bit physical slot id are prepended, so all
    // legacy payload slices remain unchanged.
    // ------------------------------------------------------------------
    wire loadq_in_ready_w,loadq_out_valid_w,loadq_out_ready_w;
    wire [LOAD_Q_W-1:0] loadq_out_data_w;
    wire [LOAD_Q_W-1:0] loadq_in_data_w = {validated_weight_reuse_r,validated_weight_epoch_r,s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_dst_bank_w,v_dst_base_w,v_ext_addr_w,v_count_w};
    wire gemmq_in_ready_w,gemmq_out_valid_w,gemmq_out_ready_w;
    wire [GEMM_Q_W-1:0] gemmq_out_data_w;
    wire [GEMM_W-1:0] gemmq_payload_in_w = {v_tag_w,v_src0_bank_w,v_src1_bank_w,v_dst_bank_w,
        v_src0_base_w,v_src1_base_w,v_dst_base_w,v_m_w,v_n_w,v_k_w};
    wire [GEMM_Q_W-1:0] gemmq_in_data_w =
        {validated_desc_r[61],s2_gemm_match_w,s2_gemm_selected_slot_w,
         s2_effective_rd_regions_w,s2_effective_wr_regions_w,gemmq_payload_in_w};
    wire im2colq_in_ready_w,im2colq_out_valid_w,im2colq_out_ready_w;
    wire [IM2COL_Q_W-1:0] im2colq_out_data_w;
    // S66 frontend preparation stage 3.  Signed initial lane offsets are
    // multiplied by the already registered layout span.  All remaining fields
    // are additions/subtractions, and the local queue carries enough state for
    // the IM2COL engine to advance runtime addresses without a multiplier.
    wire [23:0] v_im_initial_linear_w =
        validated_im_initial_pixel_r[15:0] * v_im_in_c_w;
    wire [ADDR_W-1:0] v_im_initial_row_offset_w =
        v_im_src_pixel_stride16_w ? validated_im_initial_pixel_r[ADDR_W-1:0] :
        v_im_initial_linear_w[ADDR_W+3:4];
    wire [ADDR_W:0] v_im_initial_phys_row_sum_w =
        {1'b0,v_src0_base_w} + {1'b0,v_im_initial_row_offset_w};
    wire [ADDR_W-1:0] v_im_initial_phys_row_w =
        v_im_initial_phys_row_sum_w[ADDR_W-1:0];
    wire [3:0] v_im_initial_byte_w = v_im_src_pixel_stride16_w ?
        4'b0 : v_im_initial_linear_w[3:0];
    wire signed [IM2COL_FLAT_W-1:0] v_im_initial_flat_w =
        $signed(validated_im_initial_pixel_r) *
        $signed({1'b0,validated_im_pixel_span_r});
    wire signed [IM2COL_FLAT_W-1:0] v_im_initial_rowzero_flat_w =
        $signed(validated_im_initial_rowzero_pixel_r) *
        $signed({1'b0,validated_im_pixel_span_r});
    wire signed [IM2COL_FLAT_W-1:0] v_im_lane_x_step_w =
        $signed({1'b0,{(IM2COL_FLAT_W-14){1'b0}},validated_im_lane_x_step_r});
    wire signed [IM2COL_FLAT_W-1:0] v_im_lane_y_step_w =
        $signed({1'b0,{(IM2COL_FLAT_W-22){1'b0}},validated_im_lane_y_step_r});
    wire signed [IM2COL_FLAT_W-1:0] v_im_kernel_x_delta_w =
        $signed({1'b0,{(IM2COL_FLAT_W-10){1'b0}},validated_im_pixel_span_r}) -
        $signed({1'b0,{(IM2COL_FLAT_W-9){1'b0}},v_im_in_c_w}) + 1;
    wire signed [IM2COL_FLAT_W-1:0] v_im_kernel_y_delta_w =
        $signed({1'b0,{(IM2COL_FLAT_W-18){1'b0}},validated_im_row_pitch_r}) -
        $signed({1'b0,{(IM2COL_FLAT_W-14){1'b0}},validated_im_kernel_width_r}) +
        $signed({1'b0,{(IM2COL_FLAT_W-10){1'b0}},validated_im_pixel_span_r}) -
        $signed({1'b0,{(IM2COL_FLAT_W-9){1'b0}},v_im_in_c_w}) + 1;
    wire [IM2COL_PREP_W-1:0] im2colq_prep_in_w = {
        validated_im_slice_rows_r,
        validated_im_initial_y_stride_r,validated_im_initial_x_stride_r,
        validated_im_initial_in_range_r,v_im_initial_phys_row_w,
        v_im_initial_byte_w,v_im_initial_flat_w,v_im_initial_rowzero_flat_w,
        v_im_lane_x_step_w,v_im_lane_y_step_w,v_im_kernel_x_delta_w,
        v_im_kernel_y_delta_w};
    wire [IM2COL_W-1:0] im2colq_payload_in_w = {v_im_src_pixel_stride16_w,
        v_tag_w,v_src0_bank_w,v_dst_bank_w,
        v_src0_base_w,v_dst_base_w,v_im_k_slice_w,v_im_in_h_w,v_im_in_w_w,v_im_in_c_w,
        v_im_kernel_h_w,v_im_kernel_w_w,v_im_stride_h_w,v_im_stride_w_w,
        v_im_pad_top_w,v_im_pad_left_w,v_im_out_y_w,v_im_out_x_w,
        v_im_points_w,v_im_out_w_w,v_im_tile_w_w};
    wire [IM2COL_Q_W-1:0] im2colq_in_data_w =
        {s2_aggregate_w,s2_im2col_last_w,s2_im2col_allocate_w,s2_im2col_selected_slot_w,s2_effective_rd_regions_w,
         s2_effective_wr_regions_w,im2colq_prep_in_w,im2colq_payload_in_w};
    wire [IM2COL_PREP_W-1:0] im2colq_head_prep_w =
        im2colq_out_data_w[IM2COL_W+IM2COL_PREP_W-1:IM2COL_W];
    wire [8:0] im2colq_head_k_rows_w;
    wire [11:0] im2colq_head_initial_y_stride_w;
    wire [11:0] im2colq_head_initial_x_stride_w;
    wire im2colq_head_initial_in_range_w;
    wire [ADDR_W-1:0] im2colq_head_initial_phys_row_w;
    wire [3:0] im2colq_head_initial_byte_w;
    wire signed [IM2COL_FLAT_W-1:0] im2colq_head_initial_flat_w;
    wire signed [IM2COL_FLAT_W-1:0] im2colq_head_initial_rowzero_flat_w;
    wire signed [IM2COL_FLAT_W-1:0] im2colq_head_lane_x_step_w;
    wire signed [IM2COL_FLAT_W-1:0] im2colq_head_lane_y_step_w;
    wire signed [IM2COL_FLAT_W-1:0] im2colq_head_kernel_x_delta_w;
    wire signed [IM2COL_FLAT_W-1:0] im2colq_head_kernel_y_delta_w;
    assign {im2colq_head_k_rows_w,
            im2colq_head_initial_y_stride_w,im2colq_head_initial_x_stride_w,
            im2colq_head_initial_in_range_w,im2colq_head_initial_phys_row_w,
            im2colq_head_initial_byte_w,im2colq_head_initial_flat_w,
            im2colq_head_initial_rowzero_flat_w,im2colq_head_lane_x_step_w,
            im2colq_head_lane_y_step_w,im2colq_head_kernel_x_delta_w,
            im2colq_head_kernel_y_delta_w} = im2colq_head_prep_w;
    wire gemm_head_accumulate_w = gemmq_out_data_w[GEMM_Q_W-1];
    wire s2_gemm_head_shadow_w = (S2_SHADOW_A != 0) && gemmq_out_data_w[GEMM_Q_W-2];
    wire [S2_SLOT_W-1:0] s2_gemm_head_slot_w = gemmq_out_data_w[GEMM_Q_W-3:GEMM_Q_W-4];
    wire s2_im2col_head_aggregate_w = im2colq_out_data_w[IM2COL_Q_W-1];
    wire s2_im2col_head_last_w = im2colq_out_data_w[IM2COL_Q_W-2];
    wire s2_im2col_head_shadow_w = (S2_SHADOW_A != 0) && im2colq_out_data_w[IM2COL_Q_W-3];
    wire [S2_SLOT_W-1:0] s2_im2col_head_slot_w = im2colq_out_data_w[IM2COL_Q_W-4:IM2COL_Q_W-5];
    wire s2_gemm_head_slot_ready_w = s2_slot_ready_r[s2_gemm_head_slot_w];
    wire requantq_in_ready_w,requantq_out_valid_w,requantq_out_ready_w;
    wire [REQUANT_Q_W-1:0] requantq_out_data_w;
    wire [REQUANT_Q_W-1:0] requantq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_src1_bank_w,v_dst_bank_w,
        v_src0_base_w,v_src1_base_w,v_dst_base_w,v_m_w,v_n_w,v_rq_shift_w,
        v_rq_zero_w,v_rq_clamp_min_w,v_rq_clamp_max_w,v_rq_relu_w,v_rq_bias_w};
    wire tensorq_in_ready_w,tensorq_out_valid_w,tensorq_out_ready_w;
    wire [TENSOR_Q_W-1:0] tensorq_out_data_w;
    wire [TENSOR_Q_W-1:0] tensorq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_src1_bank_w,v_dst_bank_w,
        v_src0_base_w,v_src1_base_w,v_dst_base_w,v_t_rows_w,v_t_mode_w,v_t_shift_w,v_t_scalar_w,v_t_ext_w};
    wire poolq_in_ready_w,poolq_out_valid_w,poolq_out_ready_w;
    wire [POOL_Q_W-1:0] poolq_out_data_w;
    wire [POOL_Q_W-1:0] poolq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_dst_bank_w,
        v_src0_base_w,v_dst_base_w,v_p_in_h_w,v_p_in_w_w,v_p_channels_w,
        v_p_kh_w,v_p_kw_w,v_p_sh_w,v_p_sw_w,v_p_pt_w,v_p_pl_w,
        v_p_out_y_w,v_p_out_x_w,v_p_points_w,v_p_out_w_w,v_p_mode_w};
    wire routeq_in_ready_w,routeq_out_valid_w,routeq_out_ready_w;
    wire [ROUTE_Q_W-1:0] routeq_out_data_w;
    wire [ROUTE_Q_W-1:0] routeq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_src1_bank_w,v_dst_bank_w,
        v_src0_base_w,v_src1_base_w,v_dst_base_w,v_route_rows_w,
        v_route_src0_channels_w,v_route_src1_channels_w,v_route_src0_lane_w,
        v_route_src1_lane_w,v_route_dst_lane_w,v_route_mode_w};
    wire upsampleq_in_ready_w,upsampleq_out_valid_w,upsampleq_out_ready_w;
    wire [UPSAMPLE_Q_W-1:0] upsampleq_out_data_w;
    wire [UPSAMPLE_Q_W-1:0] upsampleq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_dst_bank_w,
        v_src0_base_w,v_dst_base_w,v_up_in_h_w,v_up_in_w_w,v_up_out_h_w,v_up_out_w_w,
        v_up_first_y_w,v_up_first_x_w,v_up_points_w,v_up_scale_h_w,v_up_scale_w_w,
        v_up_channels_w};
    wire postq_in_ready_w,postq_out_valid_w,postq_out_ready_w;
    wire [POST_Q_W-1:0] postq_out_data_w;
    wire [POST_Q_W-1:0] postq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_src1_bank_w,v_dst_bank_w,
        v_src0_base_w,v_src1_base_w,v_dst_base_w,v_post_rows_w,v_post_mode_w};
    wire storeq_in_ready_w,storeq_out_valid_w,storeq_out_ready_w;
    wire [STORE_Q_W-1:0] storeq_out_data_w;
    wire [STORE_Q_W-1:0] storeq_in_data_w = {s2_effective_rd_regions_w,
        s2_effective_wr_regions_w,v_tag_w,v_src0_bank_w,v_src0_base_w,v_ext_addr_w,v_count_w};

    // Per-command dependency metadata occupies the queue MSBs; legacy engine
    // payloads remain in the low bits, so the datapath field slices are unchanged.
    wire [REGION_COUNT-1:0] loadq_head_wr_regions_w = loadq_out_data_w[LOAD_W+REGION_COUNT-1:LOAD_W];
    wire [REGION_COUNT-1:0] loadq_head_rd_regions_w = loadq_out_data_w[LOAD_W+2*REGION_COUNT-1:LOAD_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] gemmq_head_wr_regions_w = gemmq_out_data_w[GEMM_W+REGION_COUNT-1:GEMM_W];
    wire [REGION_COUNT-1:0] gemmq_head_rd_regions_w = gemmq_out_data_w[GEMM_W+2*REGION_COUNT-1:GEMM_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] im2colq_head_wr_regions_w =
        im2colq_out_data_w[IM2COL_W+IM2COL_PREP_W+REGION_COUNT-1:
                           IM2COL_W+IM2COL_PREP_W];
    wire [REGION_COUNT-1:0] im2colq_head_rd_regions_w =
        im2colq_out_data_w[IM2COL_W+IM2COL_PREP_W+2*REGION_COUNT-1:
                           IM2COL_W+IM2COL_PREP_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] requantq_head_wr_regions_w = requantq_out_data_w[REQUANT_W+REGION_COUNT-1:REQUANT_W];
    wire [REGION_COUNT-1:0] requantq_head_rd_regions_w = requantq_out_data_w[REQUANT_W+2*REGION_COUNT-1:REQUANT_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] tensorq_head_wr_regions_w = tensorq_out_data_w[TENSOR_W+REGION_COUNT-1:TENSOR_W];
    wire [REGION_COUNT-1:0] tensorq_head_rd_regions_w = tensorq_out_data_w[TENSOR_W+2*REGION_COUNT-1:TENSOR_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] poolq_head_wr_regions_w = poolq_out_data_w[POOL_W+REGION_COUNT-1:POOL_W];
    wire [REGION_COUNT-1:0] poolq_head_rd_regions_w = poolq_out_data_w[POOL_W+2*REGION_COUNT-1:POOL_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] routeq_head_wr_regions_w = routeq_out_data_w[ROUTE_W+REGION_COUNT-1:ROUTE_W];
    wire [REGION_COUNT-1:0] routeq_head_rd_regions_w = routeq_out_data_w[ROUTE_W+2*REGION_COUNT-1:ROUTE_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] upsampleq_head_wr_regions_w = upsampleq_out_data_w[UPSAMPLE_W+REGION_COUNT-1:UPSAMPLE_W];
    wire [REGION_COUNT-1:0] upsampleq_head_rd_regions_w = upsampleq_out_data_w[UPSAMPLE_W+2*REGION_COUNT-1:UPSAMPLE_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] postq_head_wr_regions_w = postq_out_data_w[POST_W+REGION_COUNT-1:POST_W];
    wire [REGION_COUNT-1:0] postq_head_rd_regions_w = postq_out_data_w[POST_W+2*REGION_COUNT-1:POST_W+REGION_COUNT];
    wire [REGION_COUNT-1:0] storeq_head_wr_regions_w = storeq_out_data_w[STORE_W+REGION_COUNT-1:STORE_W];
    wire [REGION_COUNT-1:0] storeq_head_rd_regions_w = storeq_out_data_w[STORE_W+2*REGION_COUNT-1:STORE_W+REGION_COUNT];

    wire target_queue_ready_w = (v_opcode_w == OP_LOAD)  ? loadq_in_ready_w :
                                (v_opcode_w == OP_GEMM)  ? gemmq_in_ready_w :
                                (v_opcode_w == OP_IM2COL) ?
                                    (im2colq_in_ready_w && ((S2_SHADOW_A == 0) || s2_im2col_append_w || s2_slot_available_w)) :
                                (v_opcode_w == OP_REQUANT) ? requantq_in_ready_w :
                                (v_opcode_w == OP_TENSOR) ? tensorq_in_ready_w :
                                (v_opcode_w == OP_POOL) ? poolq_in_ready_w :
                                (v_opcode_w == OP_ROUTE) ? routeq_in_ready_w :
                                (v_opcode_w == OP_UPSAMPLE) ? upsampleq_in_ready_w :
                                (v_opcode_w == OP_POST)  ? postq_in_ready_w :
                                (v_opcode_w == OP_STORE) ? storeq_in_ready_w : 1'b0;
    wire scoreboard_hazard_w;
    wire scoreboard_internal_hazard_w;
    wire [REGION_COUNT-1:0] region_rd_busy_internal_w;
    wire [REGION_COUNT-1:0] region_wr_busy_internal_w;
    wire [BANKS-1:0] bank_rd_busy_internal_w;
    wire [BANKS-1:0] bank_wr_busy_internal_w;
    wire ext_bank_reserve_valid_w = HAS_EXT_SPAD_PORT ? ext_bank_reserve_valid_i : 1'b0;
    wire [BANKS-1:0] ext_reserved_bank_mask_w = ext_bank_reserve_valid_w ?
        bank_bit(ext_bank_reserve_bank_i) : {BANKS{1'b0}};
    wire [REGION_COUNT-1:0] ext_reserved_region_mask_w = ext_bank_reserve_valid_w ?
        region_range(ext_bank_reserve_bank_i,{ADDR_W{1'b0}},DEPTH) :
        {REGION_COUNT{1'b0}};
    // Error-epoch state is attached to resident banks. A failed producer
    // poisons its destination bank. A reader of a poisoned bank is rejected
    // only when no in-flight writer can still repair that bank. This lets a
    // queued reader wait behind a successful overwrite; if that writer also
    // fails, the reader observes the retained poison and completes status=3.
    reg [BANKS-1:0] bank_error_r;
    wire [BANKS-1:0] poisoned_read_mask_w = s2_effective_rd_mask_w & bank_error_r;
    wire repair_writer_pending_w =
        |(poisoned_read_mask_w & (bank_wr_busy_internal_w | ext_reserved_bank_mask_w));
    wire dependency_error_w = validated_valid_r && !validated_illegal_r &&
        (((|poisoned_read_mask_w) && !repair_writer_pending_w) || s2_aggregate_protocol_error_w ||
         s2_aggregate_gemm_incomplete_w);
    wire ext_bank_hazard_w = validated_valid_r && !validated_illegal_r && !dependency_error_w &&
        (|((s2_effective_rd_mask_w | s2_effective_wr_mask_w) & ext_reserved_bank_mask_w));
    wire [REGION_COUNT-1:0] validated_raw_regions_w =
        s2_effective_rd_regions_w & region_wr_busy_internal_w;
    wire [REGION_COUNT-1:0] validated_war_regions_w =
        s2_effective_wr_regions_w & region_rd_busy_internal_w;
    wire [REGION_COUNT-1:0] validated_waw_regions_w =
        s2_effective_wr_regions_w & region_wr_busy_internal_w;
    // A deferred consumer is still fully reserved in the scoreboard.  Only
    // source RAW may be outstanding; destination WAR/WAW and any external-bank
    // conflict remain hard dispatch barriers.  Restricting the first experiment
    // to GEMM, IM2COL and POST targets the producer->lower/compute and
    // compute->accumulate head-of-line stalls without creating a general
    // out-of-order machine.  S66 adds IM2COL so a following independent
    // weight LOAD may enter the load queue while lowering waits for LOAD_A.
    wire defer_raw_consumer_w = (DEFER_RAW_CONSUMERS != 0) &&
        ((v_opcode_w == OP_GEMM) || (v_opcode_w == OP_IM2COL) ||
         (v_opcode_w == OP_POST)) &&
        (|validated_raw_regions_w) && !(|validated_war_regions_w) &&
        !(|validated_waw_regions_w) && !ext_bank_hazard_w;
    assign scoreboard_hazard_w = scoreboard_internal_hazard_w || ext_bank_hazard_w;
    wire enqueue_fire_w = validated_valid_r && !validated_illegal_r && !dependency_error_w &&
                          (!scoreboard_hazard_w || defer_raw_consumer_w) && target_queue_ready_w;
    wire loadq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_LOAD);
    wire gemmq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_GEMM);
    wire im2colq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_IM2COL);
    wire requantq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_REQUANT);
    wire tensorq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_TENSOR);
    wire poolq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_POOL);
    wire routeq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_ROUTE);
    wire upsampleq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_UPSAMPLE);
    wire postq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_POST);
    wire storeq_in_valid_w = enqueue_fire_w && (v_opcode_w == OP_STORE);

    wire [$clog2(LOCAL_DEPTH+1)-1:0] loadq_count_w,gemmq_count_w,im2colq_count_w,
        requantq_count_w,tensorq_count_w,poolq_count_w,routeq_count_w,upsampleq_count_w,
        postq_count_w,storeq_count_w;
    bbl_fifo #(.WIDTH(LOAD_Q_W),.DEPTH(LOCAL_DEPTH)) u_load_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(loadq_in_valid_w),.in_ready_o(loadq_in_ready_w),
        .in_data_i(loadq_in_data_w),.out_valid_o(loadq_out_valid_w),
        .out_ready_i(loadq_out_ready_w),.out_data_o(loadq_out_data_w),.count_o(loadq_count_w));
    bbl_fifo #(.WIDTH(GEMM_Q_W),.DEPTH(LOCAL_DEPTH)) u_compute_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(gemmq_in_valid_w),.in_ready_o(gemmq_in_ready_w),
        .in_data_i(gemmq_in_data_w),.out_valid_o(gemmq_out_valid_w),
        .out_ready_i(gemmq_out_ready_w),.out_data_o(gemmq_out_data_w),.count_o(gemmq_count_w));
    bbl_fifo #(.WIDTH(IM2COL_Q_W),.DEPTH(LOCAL_DEPTH)) u_im2col_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(im2colq_in_valid_w),.in_ready_o(im2colq_in_ready_w),
        .in_data_i(im2colq_in_data_w),.out_valid_o(im2colq_out_valid_w),
        .out_ready_i(im2colq_out_ready_w),.out_data_o(im2colq_out_data_w),.count_o(im2colq_count_w));
    bbl_fifo #(.WIDTH(REQUANT_Q_W),.DEPTH(LOCAL_DEPTH)) u_requant_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(requantq_in_valid_w),.in_ready_o(requantq_in_ready_w),
        .in_data_i(requantq_in_data_w),.out_valid_o(requantq_out_valid_w),
        .out_ready_i(requantq_out_ready_w),.out_data_o(requantq_out_data_w),.count_o(requantq_count_w));
    bbl_fifo #(.WIDTH(TENSOR_Q_W),.DEPTH(LOCAL_DEPTH)) u_tensor_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(tensorq_in_valid_w),.in_ready_o(tensorq_in_ready_w),
        .in_data_i(tensorq_in_data_w),.out_valid_o(tensorq_out_valid_w),
        .out_ready_i(tensorq_out_ready_w),.out_data_o(tensorq_out_data_w),.count_o(tensorq_count_w));
    bbl_fifo #(.WIDTH(POOL_Q_W),.DEPTH(LOCAL_DEPTH)) u_pool_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(poolq_in_valid_w),.in_ready_o(poolq_in_ready_w),
        .in_data_i(poolq_in_data_w),.out_valid_o(poolq_out_valid_w),
        .out_ready_i(poolq_out_ready_w),.out_data_o(poolq_out_data_w),.count_o(poolq_count_w));
    bbl_fifo #(.WIDTH(ROUTE_Q_W),.DEPTH(LOCAL_DEPTH)) u_route_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(routeq_in_valid_w),.in_ready_o(routeq_in_ready_w),
        .in_data_i(routeq_in_data_w),.out_valid_o(routeq_out_valid_w),
        .out_ready_i(routeq_out_ready_w),.out_data_o(routeq_out_data_w),.count_o(routeq_count_w));
    bbl_fifo #(.WIDTH(UPSAMPLE_Q_W),.DEPTH(LOCAL_DEPTH)) u_upsample_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(upsampleq_in_valid_w),.in_ready_o(upsampleq_in_ready_w),
        .in_data_i(upsampleq_in_data_w),.out_valid_o(upsampleq_out_valid_w),
        .out_ready_i(upsampleq_out_ready_w),.out_data_o(upsampleq_out_data_w),.count_o(upsampleq_count_w));
    bbl_fifo #(.WIDTH(POST_Q_W),.DEPTH(LOCAL_DEPTH)) u_post_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(postq_in_valid_w),.in_ready_o(postq_in_ready_w),
        .in_data_i(postq_in_data_w),.out_valid_o(postq_out_valid_w),
        .out_ready_i(postq_out_ready_w),.out_data_o(postq_out_data_w),.count_o(postq_count_w));
    bbl_fifo #(.WIDTH(STORE_Q_W),.DEPTH(LOCAL_DEPTH)) u_store_queue (
        .clk(clk),.rst_n(rst_n),.in_valid_i(storeq_in_valid_w),.in_ready_o(storeq_in_ready_w),
        .in_data_i(storeq_in_data_w),.out_valid_o(storeq_out_valid_w),
        .out_ready_i(storeq_out_ready_w),.out_data_o(storeq_out_data_w),.count_o(storeq_count_w));

    // ------------------------------------------------------------------
    // Queue-head dependency recheck for S46 deferred RAW consumers.  A reader
    // reservation prevents younger writers from passing it, therefore any live
    // writer on one of these source banks is necessarily an older producer.
    // Once the writer retires the consumer may launch.  If the bank remains
    // poisoned with no repair writer, retire the queued command with status=3.
    // ------------------------------------------------------------------
    wire [BANKS-1:0] queue_writer_busy_w = bank_wr_busy_internal_w | ext_reserved_bank_mask_w;
    wire [REGION_COUNT-1:0] queue_region_writer_busy_w =
        region_wr_busy_internal_w | ext_reserved_region_mask_w;
    wire [BANKS-1:0] gemmq_head_rd_mask_w =
        (s2_gemm_head_shadow_w ? {BANKS{1'b0}} : bank_bit(gemmq_out_data_w[51:49])) |
        bank_bit(gemmq_out_data_w[48:46]) |
        (gemm_head_accumulate_w ? bank_bit(gemmq_out_data_w[45:43]) : {BANKS{1'b0}});
    wire [BANKS-1:0] gemmq_head_wr_mask_w = bank_bit(gemmq_out_data_w[45:43]);
    wire [BANKS-1:0] im2colq_head_rd_mask_w = bank_bit(im2colq_out_data_w[114:112]);
    wire [BANKS-1:0] im2colq_head_wr_mask_w = s2_im2col_head_shadow_w ?
        {BANKS{1'b0}} : bank_bit(im2colq_out_data_w[111:109]);
    wire [BANKS-1:0] postq_head_rd_mask_w = bank_bit(postq_out_data_w[43:41]) |
        ((postq_out_data_w[1:0] == 2'd2) ? bank_bit(postq_out_data_w[40:38]) : {BANKS{1'b0}});
    wire [BANKS-1:0] postq_head_wr_mask_w = bank_bit(postq_out_data_w[37:35]);
    // Native accumulation owns the destination writer reservation itself.
    // Exclude that self-reservation while still waiting for every older writer.
    wire [REGION_COUNT-1:0] gemmq_head_external_writers_w =
        queue_region_writer_busy_w &
        ~(gemm_head_accumulate_w ? gemmq_head_wr_regions_w : {REGION_COUNT{1'b0}});
    wire gemmq_head_wait_w = gemmq_out_valid_w &&
        (|(gemmq_head_rd_regions_w & gemmq_head_external_writers_w));
    // A deferred IM2COL owns only reader reservation(s) on its input.  Its
    // private-shadow destination has no architectural scratchpad writer.
    wire im2colq_head_wait_w = im2colq_out_valid_w &&
        (|(im2colq_head_rd_regions_w & queue_region_writer_busy_w));
    // An in-place ADD32 owns both the reader and writer reservation for
    // src0/dst.  Do not mistake that command's own destination reservation for
    // an older producer; admission already guarantees that no older/younger
    // writer can overlap this region while the command is queued.
    wire postq_head_inplace_add_w = postq_out_valid_w &&
        (postq_out_data_w[1:0] == 2'd2) &&
        (postq_out_data_w[43:41] == postq_out_data_w[37:35]);
    wire [REGION_COUNT-1:0] postq_head_external_writers_w =
        queue_region_writer_busy_w &
        ~(postq_head_inplace_add_w ? postq_head_wr_regions_w : {REGION_COUNT{1'b0}});
    wire postq_head_wait_w = postq_out_valid_w &&
        (|(postq_head_rd_regions_w & postq_head_external_writers_w));
    wire gemmq_head_dependency_error_w = gemmq_out_valid_w &&
        ((|(gemmq_head_rd_mask_w & bank_error_r & ~queue_writer_busy_w)) ||
         (s2_gemm_head_shadow_w && s2_slot_aggregate_r[s2_gemm_head_slot_w] &&
          s2_slot_error_r[s2_gemm_head_slot_w] && s2_slot_ready_r[s2_gemm_head_slot_w]));
    wire im2colq_head_dependency_error_w = im2colq_out_valid_w &&
        (|(im2colq_head_rd_mask_w & bank_error_r & ~queue_writer_busy_w));
    wire postq_head_dependency_error_w = postq_out_valid_w &&
        (|(postq_head_rd_mask_w & bank_error_r & ~queue_writer_busy_w));
    wire gemmq_head_launchable_w = gemmq_out_valid_w &&
        !gemmq_head_wait_w && !gemmq_head_dependency_error_w;
    wire im2colq_head_launchable_w = im2colq_out_valid_w &&
        !im2colq_head_wait_w && !im2colq_head_dependency_error_w;
    wire postq_head_launchable_w = postq_out_valid_w &&
        !postq_head_wait_w && !postq_head_dependency_error_w;

    // Queue-reject fires are declared here and driven by completion arbitration
    // below.  They are ORed into FIFO pop so a poisoned deferred command cannot
    // deadlock the queue or leak its scoreboard reservation.
    wire gemmq_queue_reject_fire_w;
    wire im2colq_queue_reject_fire_w;
    wire postq_queue_reject_fire_w;

    // ------------------------------------------------------------------
    // Engines.
    // ------------------------------------------------------------------
    // Cross-engine busy wires are declared before any launch-gating expression.
    // Some simulators reject implicit forward declarations even though Icarus accepts them.
    wire route_busy_w,upsample_busy_w;
    wire load_cmd_ready_w,load_done_valid_w,load_done_ready_w;
    wire [7:0] load_done_tag_w; wire [1:0] load_done_status_w;
    wire load_spad_valid_w,load_spad_ready_w,load_spad_half_w;
    wire [BANK_W-1:0] load_spad_bank_w; wire [ADDR_W-1:0] load_spad_row_w;
    wire [63:0] load_spad_data_w; wire [7:0] load_spad_strb_w;
    wire load_start_fire_w = loadq_out_valid_w && load_cmd_ready_w;
    assign loadq_out_ready_w = load_cmd_ready_w;

    wire weight_load_dma_rd_cmd_valid_o_w,weight_load_dma_rd_cmd_ready_i_w;
    wire [31:0] weight_load_dma_rd_cmd_addr_o_w;
    wire [15:0] weight_load_dma_rd_cmd_bytes_o_w;
    wire weight_load_dma_rd_data_valid_i_w,weight_load_dma_rd_data_ready_o_w;
    wire [63:0] weight_load_dma_rd_data_i_w;
    wire [7:0] weight_load_dma_rd_keep_i_w;
    wire weight_load_dma_rd_last_i_w,weight_load_dma_rd_error_i_w;
    reg weight_load_reuse_r,weight_load_epoch_r;
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin weight_load_reuse_r<=0;weight_load_epoch_r<=0;end
        else if(load_start_fire_w)begin
            weight_load_reuse_r<=loadq_out_data_w[LOAD_Q_W-1];
            weight_load_epoch_r<=loadq_out_data_w[LOAD_Q_W-2];
        end
    end
    generate if(WEIGHT_PACKET_REUSE!=0)begin:g_weight_reuse
        bbl_weight_packet_reuse64 u_cache(
            .clk(clk),.rst_n(rst_n),.kill_i(weight_cache_kill_i),.live_epoch_i(weight_cache_live_epoch_i),
            .cmd_valid_i(weight_load_dma_rd_cmd_valid_o_w),.cmd_ready_o(weight_load_dma_rd_cmd_ready_i_w),
            .cmd_addr_i(weight_load_dma_rd_cmd_addr_o_w),.cmd_bytes_i(weight_load_dma_rd_cmd_bytes_o_w),
            .cmd_reuse_i(weight_load_reuse_r),.cmd_epoch_i(weight_load_epoch_r),
            .data_valid_o(weight_load_dma_rd_data_valid_i_w),.data_ready_i(weight_load_dma_rd_data_ready_o_w),
            .data_o(weight_load_dma_rd_data_i_w),.keep_o(weight_load_dma_rd_keep_i_w),
            .last_o(weight_load_dma_rd_last_i_w),.error_o(weight_load_dma_rd_error_i_w),
            .dma_cmd_valid_o(dma_rd_cmd_valid_o),.dma_cmd_ready_i(dma_rd_cmd_ready_i),
            .dma_addr_o(dma_rd_cmd_addr_o),.dma_bytes_o(dma_rd_cmd_bytes_o),
            .dma_valid_i(dma_rd_data_valid_i),.dma_ready_o(dma_rd_data_ready_o),
            .dma_data_i(dma_rd_data_i),.dma_keep_i(dma_rd_keep_i),.dma_last_i(dma_rd_last_i),.dma_error_i(dma_rd_error_i));
    end else begin:g_weight_legacy
        assign dma_rd_cmd_valid_o=weight_load_dma_rd_cmd_valid_o_w;
        assign weight_load_dma_rd_cmd_ready_i_w=dma_rd_cmd_ready_i;
        assign dma_rd_cmd_addr_o=weight_load_dma_rd_cmd_addr_o_w;
        assign dma_rd_cmd_bytes_o=weight_load_dma_rd_cmd_bytes_o_w;
        assign weight_load_dma_rd_data_valid_i_w=dma_rd_data_valid_i;
        assign dma_rd_data_ready_o=weight_load_dma_rd_data_ready_o_w;
        assign weight_load_dma_rd_data_i_w=dma_rd_data_i;
        assign weight_load_dma_rd_keep_i_w=dma_rd_keep_i;
        assign weight_load_dma_rd_last_i_w=dma_rd_last_i;
        assign weight_load_dma_rd_error_i_w=dma_rd_error_i;
    end endgenerate
    bbl_load_engine64 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_load (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(loadq_out_valid_w),.cmd_ready_o(load_cmd_ready_w),
        .cmd_tag_i(loadq_out_data_w[66:59]),.cmd_dst_bank_i(loadq_out_data_w[58:56]),
        .cmd_dst_base_i(loadq_out_data_w[55:48]),.cmd_ext_addr_i(loadq_out_data_w[47:16]),
        .cmd_byte_count_i(loadq_out_data_w[15:0]),
        .dma_rd_cmd_valid_o(weight_load_dma_rd_cmd_valid_o_w),.dma_rd_cmd_ready_i(weight_load_dma_rd_cmd_ready_i_w),
        .dma_rd_cmd_addr_o(weight_load_dma_rd_cmd_addr_o_w),.dma_rd_cmd_bytes_o(weight_load_dma_rd_cmd_bytes_o_w),
        .dma_rd_data_valid_i(weight_load_dma_rd_data_valid_i_w),.dma_rd_data_ready_o(weight_load_dma_rd_data_ready_o_w),
        .dma_rd_data_i(weight_load_dma_rd_data_i_w),.dma_rd_keep_i(weight_load_dma_rd_keep_i_w),.dma_rd_last_i(weight_load_dma_rd_last_i_w),
        .dma_rd_error_i(weight_load_dma_rd_error_i_w),
        .spad_wr_valid_o(load_spad_valid_w),.spad_wr_ready_i(load_spad_ready_w),
        .spad_wr_bank_o(load_spad_bank_w),.spad_wr_row_o(load_spad_row_w),
        .spad_wr_half_o(load_spad_half_w),.spad_wr_data_o(load_spad_data_w),
        .spad_wr_strb_o(load_spad_strb_w),.done_valid_o(load_done_valid_w),
        .done_ready_i(load_done_ready_w),.done_tag_o(load_done_tag_w),
        .done_status_o(load_done_status_w),.busy_o(load_busy_o));

    wire im2col_cmd_ready_w,im2col_done_valid_w,im2col_done_ready_w;
    wire [7:0] im2col_done_tag_w; wire [1:0] im2col_done_status_w;
    wire im2col_rd_valid_w,im2col_rd_ready_w,im2col_rd_rsp_valid_w;
    wire [BANK_W-1:0] im2col_rd_bank_w; wire [ADDR_W-1:0] im2col_rd_row_w;
    wire [127:0] im2col_rd_rsp_data_w;
    wire im2col_wr_valid_w,im2col_wr_ready_w; wire [BANK_W-1:0] im2col_wr_bank_w;
    wire [ADDR_W-1:0] im2col_wr_row_w; wire [127:0] im2col_wr_data_w;
    wire [15:0] im2col_wr_strb_w;
    // S2 permits only the private-shadow GEMM A stream to overlap IM2COL.
    // A legacy GEMM still owns both scratchpad read ports and therefore keeps
    // the original mutually-exclusive launch rule.
    wire s2_im2col_compute_compatible_w = !compute_busy_o ||
        ((S2_SHADOW_A != 0) && s2_gemm_compute_shadow_r);
    // A deferred non-shadow GEMM may be waiting for this IM2COL producer.
    // Only a launchable GEMM wins the shared-port arbitration; a queued but
    // dependency-blocked consumer must not prevent its producer from running.
    wire s2_im2col_queue_compatible_w = !gemmq_out_valid_w ||
        !gemmq_head_launchable_w || s2_gemm_head_shadow_w;
    wire im2col_start_valid_w = im2colq_head_launchable_w && s2_im2col_compute_compatible_w &&
                                !requant_busy_o && !tensor_busy_o && !route_busy_w && !upsample_busy_w &&
                                !pool_busy_o && !post_busy_o && s2_im2col_queue_compatible_w;
    wire im2col_start_fire_w = im2col_start_valid_w && im2col_cmd_ready_w;
    assign im2colq_out_ready_w = (im2col_cmd_ready_w && im2colq_head_launchable_w &&
                                  s2_im2col_compute_compatible_w && !requant_busy_o &&
                                  !tensor_busy_o && !route_busy_w && !upsample_busy_w &&
                                  !pool_busy_o && !post_busy_o && s2_im2col_queue_compatible_w) ||
                                  im2colq_queue_reject_fire_w;
    bbl_im2col_engine128 #(
        .BANK_W(BANK_W),.ADDR_W(ADDR_W),
        .ROW_CACHE_ENABLE(IM2COL_ROW_CACHE),
        .CMD_INITIAL_PREP_ENABLE(1),
        .CMD_K_ROWS_PREP_ENABLE(1)) u_im2col (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(im2col_start_valid_w),
        .cmd_ready_o(im2col_cmd_ready_w),.cmd_tag_i(im2colq_out_data_w[122:115]),
        .cmd_src_bank_i(im2colq_out_data_w[114:112]),.cmd_dst_bank_i(im2colq_out_data_w[111:109]),
        .cmd_src_base_i(im2colq_out_data_w[108:101]),.cmd_dst_base_i(im2colq_out_data_w[100:93]),
        .cmd_k_slice_i(im2colq_out_data_w[92:82]),
        .cmd_src_pixel_stride16_i(im2colq_out_data_w[123]),
        .cmd_in_h_i(im2colq_out_data_w[81:74]),.cmd_in_w_i(im2colq_out_data_w[73:66]),
        .cmd_in_c_i(im2colq_out_data_w[65:58]),.cmd_kernel_h_i(im2colq_out_data_w[57:54]),
        .cmd_kernel_w_i(im2colq_out_data_w[53:50]),.cmd_stride_h_i(im2colq_out_data_w[49:46]),
        .cmd_stride_w_i(im2colq_out_data_w[45:42]),.cmd_pad_top_i(im2colq_out_data_w[41:38]),
        .cmd_pad_left_i(im2colq_out_data_w[37:34]),.cmd_out_y_i(im2colq_out_data_w[33:26]),
        .cmd_out_x_i(im2colq_out_data_w[25:18]),.cmd_tile_points_i(im2colq_out_data_w[17:13]),
        .cmd_out_width_i(im2colq_out_data_w[12:5]),.cmd_tile_width_i(im2colq_out_data_w[4:0]),
        .cmd_k_rows_i(im2colq_head_k_rows_w),
        .cmd_initial_y_stride_i(im2colq_head_initial_y_stride_w),
        .cmd_initial_x_stride_i(im2colq_head_initial_x_stride_w),
        .cmd_initial_in_range_i(im2colq_head_initial_in_range_w),
        .cmd_initial_phys_row_i(im2colq_head_initial_phys_row_w),
        .cmd_initial_byte_i(im2colq_head_initial_byte_w),
        .cmd_initial_flat_i(im2colq_head_initial_flat_w),
        .cmd_initial_rowzero_flat_i(im2colq_head_initial_rowzero_flat_w),
        .cmd_lane_x_step_i(im2colq_head_lane_x_step_w),
        .cmd_lane_y_step_i(im2colq_head_lane_y_step_w),
        .cmd_kernel_x_delta_i(im2colq_head_kernel_x_delta_w),
        .cmd_kernel_y_delta_i(im2colq_head_kernel_y_delta_w),
        .rd_valid_o(im2col_rd_valid_w),
        .rd_ready_i(im2col_rd_ready_w),.rd_bank_o(im2col_rd_bank_w),.rd_row_o(im2col_rd_row_w),
        .rd_rsp_valid_i(im2col_rd_rsp_valid_w),.rd_rsp_data_i(im2col_rd_rsp_data_w),
        .wr_valid_o(im2col_wr_valid_w),.wr_ready_i(im2col_wr_ready_w),
        .wr_bank_o(im2col_wr_bank_w),.wr_row_o(im2col_wr_row_w),
        .wr_data_o(im2col_wr_data_w),.wr_strb_o(im2col_wr_strb_w),
        .done_valid_o(im2col_done_valid_w),.done_ready_i(im2col_done_ready_w),
        .done_tag_o(im2col_done_tag_w),.done_status_o(im2col_done_status_w),
        .busy_o(im2col_busy_o));

    wire gemm_cmd_ready_w,gemm_done_valid_w,gemm_done_ready_w;
    wire [7:0] gemm_done_tag_w; wire [1:0] gemm_done_status_w;
    wire gemm_rd0_valid_w,gemm_rd0_ready_w,gemm_rd0_rsp_valid_w;
    wire [BANK_W-1:0] gemm_rd0_bank_w; wire [ADDR_W-1:0] gemm_rd0_row_w;
    wire [127:0] gemm_rd0_rsp_data_w;
    wire gemm_rd1_valid_w,gemm_rd1_ready_w,gemm_rd1_rsp_valid_w;
    wire [BANK_W-1:0] gemm_rd1_bank_w; wire [ADDR_W-1:0] gemm_rd1_row_w;
    wire [127:0] gemm_rd1_rsp_data_w;
    wire gemm_acc_rd_valid_w,gemm_acc_rd_ready_w,gemm_acc_rd_rsp_valid_w;
    wire [BANK_W-1:0] gemm_acc_rd_bank_w; wire [ADDR_W-1:0] gemm_acc_rd_row_w;
    wire [127:0] gemm_acc_rd_rsp_data_w;
    wire gemm_wr_valid_w,gemm_wr_ready_w; wire [BANK_W-1:0] gemm_wr_bank_w;
    wire [ADDR_W-1:0] gemm_wr_row_w; wire [127:0] gemm_wr_data_w; wire [15:0] gemm_wr_strb_w;
    wire s2_gemm_slot_launchable_w = !s2_gemm_head_shadow_w || s2_gemm_head_slot_ready_w;
    wire s2_gemm_im2col_compatible_w = !im2col_busy_o || s2_gemm_head_shadow_w;
    wire gemm_start_valid_w = gemmq_head_launchable_w && gemm_meta_space_w &&
        s2_gemm_slot_launchable_w && s2_gemm_im2col_compatible_w &&
        !post_busy_o && !requant_busy_o && !tensor_busy_o &&
        !route_busy_w && !upsample_busy_w && !pool_busy_o;
    wire gemm_start_fire_w = gemm_start_valid_w && gemm_cmd_ready_w;
    assign gemmq_out_ready_w = (gemm_cmd_ready_w && gemmq_head_launchable_w && gemm_meta_space_w &&
        s2_gemm_slot_launchable_w && s2_gemm_im2col_compatible_w &&
        !post_busy_o && !requant_busy_o && !tensor_busy_o &&
        !route_busy_w && !upsample_busy_w && !pool_busy_o) || gemmq_queue_reject_fire_w;
    bbl_gemm_engine #(.ROWS(16),.COLS(16),.BANKS(BANKS),.DEPTH(DEPTH),
        .BANK_W(BANK_W),.ADDR_W(ADDR_W),.ACTIVE_SHAPE(BALL_IMPL != 0),.A_OWNER_TRACKING(S2_SHADOW_A != 0)) u_gemm (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(gemm_start_valid_w),.cmd_ready_o(gemm_cmd_ready_w),
        .cmd_tag_i(gemmq_out_data_w[59:52]),.cmd_src0_bank_i(gemmq_out_data_w[51:49]),
        .cmd_src1_bank_i(gemmq_out_data_w[48:46]),.cmd_dst_bank_i(gemmq_out_data_w[45:43]),
        .cmd_src0_base_i(gemmq_out_data_w[42:35]),.cmd_src1_base_i(gemmq_out_data_w[34:27]),
        .cmd_dst_base_i(gemmq_out_data_w[26:19]),.cmd_m_i(gemmq_out_data_w[18:14]),
        .cmd_n_i(gemmq_out_data_w[13:9]),.cmd_k_i(gemmq_out_data_w[8:0]),
        .cmd_accumulate_i(gemm_head_accumulate_w),
        .cmd_a_owner_i({s2_gemm_head_shadow_w,s2_gemm_head_slot_w}),
        .active_a_owner_o(gemm_active_a_owner_w),.rd0_a_owner_o(gemm_rd0_a_owner_w),
        .done_valid_o(gemm_done_valid_w),.done_ready_i(gemm_done_ready_w),
        .done_tag_o(gemm_done_tag_w),.done_status_o(gemm_done_status_w),
        .rd0_valid_o(gemm_rd0_valid_w),.rd0_ready_i(gemm_rd0_ready_w),
        .rd0_bank_o(gemm_rd0_bank_w),.rd0_row_o(gemm_rd0_row_w),
        .rd0_rsp_valid_i(gemm_rd0_rsp_valid_w),.rd0_rsp_data_i(gemm_rd0_rsp_data_w),
        .rd1_valid_o(gemm_rd1_valid_w),.rd1_ready_i(gemm_rd1_ready_w),
        .rd1_bank_o(gemm_rd1_bank_w),.rd1_row_o(gemm_rd1_row_w),
        .rd1_rsp_valid_i(gemm_rd1_rsp_valid_w),.rd1_rsp_data_i(gemm_rd1_rsp_data_w),
        .acc_rd_valid_o(gemm_acc_rd_valid_w),.acc_rd_ready_i(gemm_acc_rd_ready_w),
        .acc_rd_bank_o(gemm_acc_rd_bank_w),.acc_rd_row_o(gemm_acc_rd_row_w),
        .acc_rd_rsp_valid_i(gemm_acc_rd_rsp_valid_w),.acc_rd_rsp_data_i(gemm_acc_rd_rsp_data_w),
        .wr_valid_o(gemm_wr_valid_w),.wr_ready_i(gemm_wr_ready_w),
        .wr_bank_o(gemm_wr_bank_w),.wr_row_o(gemm_wr_row_w),
        .wr_data_o(gemm_wr_data_w),.wr_strb_o(gemm_wr_strb_w),
        .busy_o(compute_busy_o),.compute_done_o(gemm_compute_done_w),
        .active_cycles_o(compute_active_cycles_o));

    wire requant_cmd_ready_w,requant_done_valid_w,requant_done_ready_w;
    wire [7:0] requant_done_tag_w; wire [1:0] requant_done_status_w;
    wire requant_rd0_valid_w,requant_rd0_ready_w,requant_rd0_rsp_valid_w;
    wire [BANK_W-1:0] requant_rd0_bank_w; wire [ADDR_W-1:0] requant_rd0_row_w;
    wire [127:0] requant_rd0_rsp_data_w;
    wire requant_rd1_valid_w,requant_rd1_ready_w,requant_rd1_rsp_valid_w;
    wire [BANK_W-1:0] requant_rd1_bank_w; wire [ADDR_W-1:0] requant_rd1_row_w;
    wire [127:0] requant_rd1_rsp_data_w;
    wire requant_wr_valid_w,requant_wr_ready_w; wire [BANK_W-1:0] requant_wr_bank_w;
    wire [ADDR_W-1:0] requant_wr_row_w; wire [127:0] requant_wr_data_w;
    wire [15:0] requant_wr_strb_w;

    // S68: the native layer frontend stores four 128-bit bias rows per output
    // group in bank6, rows slot*4..slot*4+3.  Mirror the sixteen-row working set
    // in a tiny private cache so REQUANT no longer consumes local rd1 while a
    // shadow-A GEMM streams B on that port.  Descriptors outside this cacheable
    // window retain the exact legacy scratchpad path.
    localparam integer BIAS_CACHE_ROWS = 16;
    reg [BIAS_CACHE_ROWS-1:0] bias_cache_lo_valid_r,bias_cache_hi_valid_r;
    reg requant_use_bias_cache_r;
    reg requant_head_bias_cache_valid_w;
    reg [2:0] requant_head_groups_w;
    integer bias_cache_scan_i;
    always @* begin
        requant_head_groups_w = (BALL_IMPL != 0) ?
            ((requantq_out_data_w[35:31] + 5'd3) >> 2) : 3'd4;
        requant_head_bias_cache_valid_w = requantq_out_valid_w &&
            (requantq_out_data_w[70:68] == 3'd6) &&
            (requant_head_groups_w != 0);
        for (bias_cache_scan_i=0; bias_cache_scan_i<4; bias_cache_scan_i=bias_cache_scan_i+1) begin
            if (bias_cache_scan_i < requant_head_groups_w) begin
                if (({1'b0,requantq_out_data_w[56:49]} + bias_cache_scan_i) < BIAS_CACHE_ROWS) begin
                    if (!bias_cache_lo_valid_r[requantq_out_data_w[56:49] + bias_cache_scan_i] ||
                        !bias_cache_hi_valid_r[requantq_out_data_w[56:49] + bias_cache_scan_i])
                        requant_head_bias_cache_valid_w = 1'b0;
                end else begin
                    requant_head_bias_cache_valid_w = 1'b0;
                end
            end
        end
    end
    wire s2_requant_compute_compatible_w = !compute_busy_o ||
        ((S2_SHADOW_A != 0) && s2_gemm_compute_shadow_r &&
         requant_head_bias_cache_valid_w);
    wire s2_requant_queue_compatible_w = !gemmq_out_valid_w ||
        (compute_busy_o && (S2_SHADOW_A != 0) && s2_gemm_compute_shadow_r &&
         requant_head_bias_cache_valid_w);
    // S85b: a shadow-only IM2COL owns only scratchpad rd1 plus its private
    // shadow-slot write port.  A cached-bias REQUANT owns scratchpad rd0 plus
    // the architectural write port, so the two engines may run together after
    // the preceding GEMM has fully retired.  Use queue-head/cache state here;
    // requant_busy_o and requant_use_bias_cache_r are only valid *after* launch
    // and would create a launch circular dependency.
    wire s2_requant_im2col_overlap_launch_w = (S2_SHADOW_A != 0) &&
        im2col_busy_o && s2_im2col_active_shadow_r && !compute_busy_o &&
        requant_head_bias_cache_valid_w;
    wire s2_requant_im2col_compatible_w = !im2col_busy_o ||
        s2_requant_im2col_overlap_launch_w;
    wire requant_start_valid_w = requantq_out_valid_w &&
        s2_requant_compute_compatible_w && s2_requant_im2col_compatible_w && !tensor_busy_o &&
        !route_busy_w && !upsample_busy_w && !pool_busy_o && !post_busy_o &&
        s2_requant_queue_compatible_w && !im2colq_out_valid_w;
    wire requant_start_fire_w = requant_start_valid_w && requant_cmd_ready_w;
    assign requantq_out_ready_w = requant_cmd_ready_w &&
        s2_requant_compute_compatible_w && s2_requant_im2col_compatible_w && !tensor_busy_o &&
        !route_busy_w && !upsample_busy_w && !pool_busy_o && !post_busy_o &&
        s2_requant_queue_compatible_w && !im2colq_out_valid_w;
    bbl_requant_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W),
        .ACTIVE_GROUPS(BALL_IMPL != 0)) u_requant (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(requant_start_valid_w),.cmd_ready_o(requant_cmd_ready_w),
        .cmd_tag_i(requantq_out_data_w[81:74]),.cmd_src_bank_i(requantq_out_data_w[73:71]),
        .cmd_bias_bank_i(requantq_out_data_w[70:68]),.cmd_dst_bank_i(requantq_out_data_w[67:65]),
        .cmd_src_base_i(requantq_out_data_w[64:57]),.cmd_bias_base_i(requantq_out_data_w[56:49]),
        .cmd_dst_base_i(requantq_out_data_w[48:41]),.cmd_m_i(requantq_out_data_w[40:36]),
        .cmd_n_i(requantq_out_data_w[35:31]),.cmd_shift_i(requantq_out_data_w[30:26]),
        .cmd_zero_point_i(requantq_out_data_w[25:18]),.cmd_clamp_min_i(requantq_out_data_w[17:10]),
        .cmd_clamp_max_i(requantq_out_data_w[9:2]),.cmd_relu_i(requantq_out_data_w[1]),
        .cmd_bias_enable_i(requantq_out_data_w[0]),.rd0_valid_o(requant_rd0_valid_w),
        .rd0_ready_i(requant_rd0_ready_w),.rd0_bank_o(requant_rd0_bank_w),
        .rd0_row_o(requant_rd0_row_w),.rd0_rsp_valid_i(requant_rd0_rsp_valid_w),
        .rd0_rsp_data_i(requant_rd0_rsp_data_w),.rd1_valid_o(requant_rd1_valid_w),
        .rd1_ready_i(requant_rd1_ready_w),.rd1_bank_o(requant_rd1_bank_w),
        .rd1_row_o(requant_rd1_row_w),.rd1_rsp_valid_i(requant_rd1_rsp_valid_w),
        .rd1_rsp_data_i(requant_rd1_rsp_data_w),.wr_valid_o(requant_wr_valid_w),
        .wr_ready_i(requant_wr_ready_w),.wr_bank_o(requant_wr_bank_w),
        .wr_row_o(requant_wr_row_w),.wr_data_o(requant_wr_data_w),.wr_strb_o(requant_wr_strb_w),
        .done_valid_o(requant_done_valid_w),.done_ready_i(requant_done_ready_w),
        .done_tag_o(requant_done_tag_w),.done_status_o(requant_done_status_w),.busy_o(requant_busy_o));

    wire tensor_cmd_ready_w,tensor_done_valid_w,tensor_done_ready_w;
    wire [7:0] tensor_done_tag_w; wire [1:0] tensor_done_status_w;
    wire tensor_rd0_valid_w,tensor_rd0_ready_w,tensor_rd0_rsp_valid_w;
    wire [BANK_W-1:0] tensor_rd0_bank_w; wire [ADDR_W-1:0] tensor_rd0_row_w;
    wire [127:0] tensor_rd0_rsp_data_w;
    wire tensor_rd1_valid_w,tensor_rd1_ready_w,tensor_rd1_rsp_valid_w;
    wire [BANK_W-1:0] tensor_rd1_bank_w; wire [ADDR_W-1:0] tensor_rd1_row_w;
    wire [127:0] tensor_rd1_rsp_data_w;
    wire tensor_wr_valid_w,tensor_wr_ready_w; wire [BANK_W-1:0] tensor_wr_bank_w;
    wire [ADDR_W-1:0] tensor_wr_row_w; wire [127:0] tensor_wr_data_w;
    wire [15:0] tensor_wr_strb_w;
    // S87: mode 3 (Leaky/ReLU-family, including extended hard-swish) is unary:
    // it consumes only scratchpad rd0.  A shadow-only IM2COL consumes rd1 and
    // writes its private slot BRAM, so these two engines are physically
    // independent.  Decide compatibility from the queue head before launch;
    // using tensor_busy_o/tensor_rd1_valid_w here would recreate the circular
    // dependency that previously kept the implemented dual-port path idle.
    wire tensor_head_unary_w = (tensorq_out_data_w[15:14] == 2'd3);
    wire s2_tensor_im2col_overlap_launch_w = (S2_SHADOW_A != 0) &&
        im2col_busy_o && s2_im2col_active_shadow_r && !compute_busy_o &&
        tensor_head_unary_w;
    wire s2_tensor_im2col_compatible_w = !im2col_busy_o ||
        s2_tensor_im2col_overlap_launch_w;
    wire tensor_start_valid_w = tensorq_out_valid_w && !compute_busy_o &&
        s2_tensor_im2col_compatible_w && !requant_busy_o && !route_busy_w &&
        !upsample_busy_w && !pool_busy_o && !post_busy_o &&
        !gemmq_out_valid_w && !im2colq_out_valid_w && !requantq_out_valid_w;
    wire tensor_start_fire_w = tensor_start_valid_w && tensor_cmd_ready_w;
    assign tensorq_out_ready_w = tensor_cmd_ready_w && !compute_busy_o &&
        s2_tensor_im2col_compatible_w && !requant_busy_o && !route_busy_w &&
        !upsample_busy_w && !pool_busy_o && !post_busy_o &&
        !gemmq_out_valid_w && !im2colq_out_valid_w && !requantq_out_valid_w;
    bbl_tensor_alu_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_tensor (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(tensor_start_valid_w),.cmd_ready_o(tensor_cmd_ready_w),
        .cmd_tag_i(tensorq_out_data_w[65:58]),.cmd_src0_bank_i(tensorq_out_data_w[57:55]),
        .cmd_src1_bank_i(tensorq_out_data_w[54:52]),.cmd_dst_bank_i(tensorq_out_data_w[51:49]),
        .cmd_src0_base_i(tensorq_out_data_w[48:41]),.cmd_src1_base_i(tensorq_out_data_w[40:33]),
        .cmd_dst_base_i(tensorq_out_data_w[32:25]),.cmd_rows_i(tensorq_out_data_w[24:16]),
        .cmd_mode_i(tensorq_out_data_w[15:14]),.cmd_ext_i(tensorq_out_data_w[0]),.cmd_shift_i(tensorq_out_data_w[13:9]),
        .cmd_scalar_i(tensorq_out_data_w[8:1]),.rd0_valid_o(tensor_rd0_valid_w),
        .rd0_ready_i(tensor_rd0_ready_w),.rd0_bank_o(tensor_rd0_bank_w),
        .rd0_row_o(tensor_rd0_row_w),.rd0_rsp_valid_i(tensor_rd0_rsp_valid_w),
        .rd0_rsp_data_i(tensor_rd0_rsp_data_w),.rd1_valid_o(tensor_rd1_valid_w),
        .rd1_ready_i(tensor_rd1_ready_w),.rd1_bank_o(tensor_rd1_bank_w),
        .rd1_row_o(tensor_rd1_row_w),.rd1_rsp_valid_i(tensor_rd1_rsp_valid_w),
        .rd1_rsp_data_i(tensor_rd1_rsp_data_w),.wr_valid_o(tensor_wr_valid_w),
        .wr_ready_i(tensor_wr_ready_w),.wr_bank_o(tensor_wr_bank_w),
        .wr_row_o(tensor_wr_row_w),.wr_data_o(tensor_wr_data_w),.wr_strb_o(tensor_wr_strb_w),
        .done_valid_o(tensor_done_valid_w),.done_ready_i(tensor_done_ready_w),
        .done_tag_o(tensor_done_tag_w),.done_status_o(tensor_done_status_w),.busy_o(tensor_busy_o));

    wire route_cmd_ready_w,route_done_valid_w,route_done_ready_w;
    wire [7:0] route_done_tag_w; wire [1:0] route_done_status_w;
    wire route_rd0_valid_w,route_rd0_ready_w,route_rd0_rsp_valid_w;
    wire [BANK_W-1:0] route_rd0_bank_w; wire [ADDR_W-1:0] route_rd0_row_w;
    wire [127:0] route_rd0_rsp_data_w;
    wire route_rd1_valid_w,route_rd1_ready_w,route_rd1_rsp_valid_w;
    wire [BANK_W-1:0] route_rd1_bank_w; wire [ADDR_W-1:0] route_rd1_row_w;
    wire [127:0] route_rd1_rsp_data_w;
    wire route_wr_valid_w,route_wr_ready_w; wire [BANK_W-1:0] route_wr_bank_w;
    wire [ADDR_W-1:0] route_wr_row_w; wire [127:0] route_wr_data_w; wire [15:0] route_wr_strb_w;
    wire route_start_valid_w = routeq_out_valid_w && !compute_busy_o && !im2col_busy_o &&
        !requant_busy_o && !tensor_busy_o && !upsample_busy_w && !pool_busy_o && !post_busy_o &&
        !gemmq_out_valid_w && !im2colq_out_valid_w && !requantq_out_valid_w && !tensorq_out_valid_w;
    wire route_start_fire_w = route_start_valid_w && route_cmd_ready_w;
    assign routeq_out_ready_w = route_cmd_ready_w && !compute_busy_o && !im2col_busy_o &&
        !requant_busy_o && !tensor_busy_o && !upsample_busy_w && !pool_busy_o && !post_busy_o &&
        !gemmq_out_valid_w && !im2colq_out_valid_w && !requantq_out_valid_w && !tensorq_out_valid_w;
    bbl_route_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_route (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(route_start_valid_w),.cmd_ready_o(route_cmd_ready_w),
        .cmd_tag_i(routeq_out_data_w[73:66]),.cmd_src0_bank_i(routeq_out_data_w[65:63]),
        .cmd_src1_bank_i(routeq_out_data_w[62:60]),.cmd_dst_bank_i(routeq_out_data_w[59:57]),
        .cmd_src0_base_i(routeq_out_data_w[56:49]),.cmd_src1_base_i(routeq_out_data_w[48:41]),
        .cmd_dst_base_i(routeq_out_data_w[40:33]),.cmd_rows_i(routeq_out_data_w[32:24]),
        .cmd_src0_channels_i(routeq_out_data_w[23:19]),
        .cmd_src1_channels_i(routeq_out_data_w[18:14]),
        .cmd_src0_lane_i(routeq_out_data_w[13:10]),.cmd_src1_lane_i(routeq_out_data_w[9:6]),
        .cmd_dst_lane_i(routeq_out_data_w[5:2]),.cmd_mode_i(routeq_out_data_w[1:0]),
        .rd0_valid_o(route_rd0_valid_w),.rd0_ready_i(route_rd0_ready_w),
        .rd0_bank_o(route_rd0_bank_w),.rd0_row_o(route_rd0_row_w),
        .rd0_rsp_valid_i(route_rd0_rsp_valid_w),.rd0_rsp_data_i(route_rd0_rsp_data_w),
        .rd1_valid_o(route_rd1_valid_w),.rd1_ready_i(route_rd1_ready_w),
        .rd1_bank_o(route_rd1_bank_w),.rd1_row_o(route_rd1_row_w),
        .rd1_rsp_valid_i(route_rd1_rsp_valid_w),.rd1_rsp_data_i(route_rd1_rsp_data_w),
        .wr_valid_o(route_wr_valid_w),.wr_ready_i(route_wr_ready_w),
        .wr_bank_o(route_wr_bank_w),.wr_row_o(route_wr_row_w),.wr_data_o(route_wr_data_w),
        .wr_strb_o(route_wr_strb_w),.done_valid_o(route_done_valid_w),
        .done_ready_i(route_done_ready_w),.done_tag_o(route_done_tag_w),
        .done_status_o(route_done_status_w),.busy_o(route_busy_w));

    wire upsample_cmd_ready_w,upsample_done_valid_w,upsample_done_ready_w;
    wire [7:0] upsample_done_tag_w; wire [1:0] upsample_done_status_w;
    wire upsample_rd_valid_w,upsample_rd_ready_w,upsample_rd_rsp_valid_w;
    wire [BANK_W-1:0] upsample_rd_bank_w; wire [ADDR_W-1:0] upsample_rd_row_w;
    wire [127:0] upsample_rd_rsp_data_w;
    wire upsample_wr_valid_w,upsample_wr_ready_w; wire [BANK_W-1:0] upsample_wr_bank_w;
    wire [ADDR_W-1:0] upsample_wr_row_w; wire [127:0] upsample_wr_data_w;
    wire [15:0] upsample_wr_strb_w;
    wire upsample_start_valid_w = upsampleq_out_valid_w && !compute_busy_o && !im2col_busy_o &&
        !requant_busy_o && !tensor_busy_o && !route_busy_w && !pool_busy_o && !post_busy_o &&
        !gemmq_out_valid_w && !im2colq_out_valid_w && !requantq_out_valid_w &&
        !tensorq_out_valid_w && !routeq_out_valid_w;
    wire upsample_start_fire_w = upsample_start_valid_w && upsample_cmd_ready_w;
    assign upsampleq_out_ready_w = upsample_cmd_ready_w && !compute_busy_o && !im2col_busy_o &&
        !requant_busy_o && !tensor_busy_o && !route_busy_w && !pool_busy_o && !post_busy_o &&
        !gemmq_out_valid_w && !im2colq_out_valid_w && !requantq_out_valid_w &&
        !tensorq_out_valid_w && !routeq_out_valid_w;
    bbl_upsample_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_upsample (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(upsample_start_valid_w),
        .cmd_ready_o(upsample_cmd_ready_w),.cmd_tag_i(upsampleq_out_data_w[99:92]),
        .cmd_src_bank_i(upsampleq_out_data_w[91:89]),.cmd_dst_bank_i(upsampleq_out_data_w[88:86]),
        .cmd_src_base_i(upsampleq_out_data_w[85:78]),.cmd_dst_base_i(upsampleq_out_data_w[77:70]),
        .cmd_in_h_i(upsampleq_out_data_w[69:62]),.cmd_in_w_i(upsampleq_out_data_w[61:54]),
        .cmd_out_h_i(upsampleq_out_data_w[53:46]),.cmd_out_w_i(upsampleq_out_data_w[45:38]),
        .cmd_first_y_i(upsampleq_out_data_w[37:30]),.cmd_first_x_i(upsampleq_out_data_w[29:22]),
        .cmd_points_i(upsampleq_out_data_w[21:13]),.cmd_scale_h_i(upsampleq_out_data_w[12:9]),
        .cmd_scale_w_i(upsampleq_out_data_w[8:5]),.cmd_channels_i(upsampleq_out_data_w[4:0]),
        .rd_valid_o(upsample_rd_valid_w),.rd_ready_i(upsample_rd_ready_w),
        .rd_bank_o(upsample_rd_bank_w),.rd_row_o(upsample_rd_row_w),
        .rd_rsp_valid_i(upsample_rd_rsp_valid_w),.rd_rsp_data_i(upsample_rd_rsp_data_w),
        .wr_valid_o(upsample_wr_valid_w),.wr_ready_i(upsample_wr_ready_w),
        .wr_bank_o(upsample_wr_bank_w),.wr_row_o(upsample_wr_row_w),
        .wr_data_o(upsample_wr_data_w),.wr_strb_o(upsample_wr_strb_w),
        .done_valid_o(upsample_done_valid_w),.done_ready_i(upsample_done_ready_w),
        .done_tag_o(upsample_done_tag_w),.done_status_o(upsample_done_status_w),
        .busy_o(upsample_busy_w));

    wire pool_cmd_ready_w,pool_done_valid_w,pool_done_ready_w;
    wire [7:0] pool_done_tag_w;wire[1:0]pool_done_status_w;
    wire pool_rd_valid_w,pool_rd_ready_w,pool_rd_rsp_valid_w;wire[BANK_W-1:0]pool_rd_bank_w;
    wire[ADDR_W-1:0]pool_rd_row_w;wire[127:0]pool_rd_rsp_data_w;
    wire pool_wr_valid_w,pool_wr_ready_w;wire[BANK_W-1:0]pool_wr_bank_w;wire[ADDR_W-1:0]pool_wr_row_w;
    wire[127:0]pool_wr_data_w;wire[15:0]pool_wr_strb_w;
    wire pool_start_valid_w=poolq_out_valid_w&&!compute_busy_o&&!im2col_busy_o&&!requant_busy_o&&
        !tensor_busy_o&&!route_busy_w&&!upsample_busy_w&&!post_busy_o&&!gemmq_out_valid_w&&!im2colq_out_valid_w&&
        !requantq_out_valid_w&&!tensorq_out_valid_w&&!routeq_out_valid_w&&!upsampleq_out_valid_w;
    wire pool_start_fire_w=pool_start_valid_w&&pool_cmd_ready_w;
    assign poolq_out_ready_w=pool_cmd_ready_w&&!compute_busy_o&&!im2col_busy_o&&!requant_busy_o&&
        !tensor_busy_o&&!route_busy_w&&!upsample_busy_w&&!post_busy_o&&!gemmq_out_valid_w&&!im2colq_out_valid_w&&
        !requantq_out_valid_w&&!tensorq_out_valid_w&&!routeq_out_valid_w&&!upsampleq_out_valid_w;
    bbl_pool_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W))u_pool(
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(pool_start_valid_w),.cmd_ready_o(pool_cmd_ready_w),
        .cmd_tag_i(poolq_out_data_w[105:98]),.cmd_src_bank_i(poolq_out_data_w[97:95]),
        .cmd_dst_bank_i(poolq_out_data_w[94:92]),.cmd_src_base_i(poolq_out_data_w[91:84]),
        .cmd_dst_base_i(poolq_out_data_w[83:76]),.cmd_in_h_i(poolq_out_data_w[75:68]),
        .cmd_in_w_i(poolq_out_data_w[67:60]),.cmd_channels_i(poolq_out_data_w[59:55]),
        .cmd_kernel_h_i(poolq_out_data_w[54:51]),.cmd_kernel_w_i(poolq_out_data_w[50:47]),
        .cmd_stride_h_i(poolq_out_data_w[46:43]),.cmd_stride_w_i(poolq_out_data_w[42:39]),
        .cmd_pad_top_i(poolq_out_data_w[38:35]),.cmd_pad_left_i(poolq_out_data_w[34:31]),
        .cmd_out_y_i(poolq_out_data_w[30:23]),.cmd_out_x_i(poolq_out_data_w[22:15]),
        .cmd_points_i(poolq_out_data_w[14:10]),.cmd_out_w_i(poolq_out_data_w[9:2]),
        .cmd_mode_i(poolq_out_data_w[1:0]),.rd_valid_o(pool_rd_valid_w),.rd_ready_i(pool_rd_ready_w),
        .rd_bank_o(pool_rd_bank_w),.rd_row_o(pool_rd_row_w),.rd_rsp_valid_i(pool_rd_rsp_valid_w),
        .rd_rsp_data_i(pool_rd_rsp_data_w),.wr_valid_o(pool_wr_valid_w),.wr_ready_i(pool_wr_ready_w),
        .wr_bank_o(pool_wr_bank_w),.wr_row_o(pool_wr_row_w),.wr_data_o(pool_wr_data_w),
        .wr_strb_o(pool_wr_strb_w),.done_valid_o(pool_done_valid_w),.done_ready_i(pool_done_ready_w),
        .done_tag_o(pool_done_tag_w),.done_status_o(pool_done_status_w),.busy_o(pool_busy_o));

    wire post_cmd_ready_w,post_done_valid_w,post_done_ready_w;
    wire [7:0] post_done_tag_w; wire [1:0] post_done_status_w;
    wire post_rd_valid_w,post_rd_ready_w,post_rd_rsp_valid_w;
    wire [BANK_W-1:0] post_rd_bank_w; wire [ADDR_W-1:0] post_rd_row_w;
    wire [127:0] post_rd_rsp_data_w;
    wire post_rd1_valid_w,post_rd1_ready_w,post_rd1_rsp_valid_w;
    wire [BANK_W-1:0] post_rd1_bank_w; wire [ADDR_W-1:0] post_rd1_row_w;
    wire [127:0] post_rd1_rsp_data_w;
    wire post_wr_valid_w,post_wr_ready_w; wire [BANK_W-1:0] post_wr_bank_w;
    wire [ADDR_W-1:0] post_wr_row_w; wire [127:0] post_wr_data_w; wire [15:0] post_wr_strb_w;
    wire post_start_valid_w = postq_head_launchable_w && !compute_busy_o && !im2col_busy_o &&
                              !requant_busy_o && !tensor_busy_o && !route_busy_w && !upsample_busy_w && !pool_busy_o &&
                              !gemmq_head_launchable_w && !im2colq_out_valid_w && !requantq_out_valid_w &&
                              !tensorq_out_valid_w && !routeq_out_valid_w && !upsampleq_out_valid_w && !poolq_out_valid_w;
    wire post_start_fire_w = post_start_valid_w && post_cmd_ready_w;
    assign postq_out_ready_w = (post_cmd_ready_w && postq_head_launchable_w && !compute_busy_o && !im2col_busy_o &&
                               !requant_busy_o && !tensor_busy_o && !route_busy_w && !upsample_busy_w && !pool_busy_o &&
                               !gemmq_head_launchable_w && !im2colq_out_valid_w && !requantq_out_valid_w &&
                               !tensorq_out_valid_w && !routeq_out_valid_w && !upsampleq_out_valid_w && !poolq_out_valid_w) ||
                               postq_queue_reject_fire_w;
    bbl_post_engine128 #(.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_post (
        .clk(clk),.rst_n(rst_n),.cmd_valid_i(post_start_valid_w),.cmd_ready_o(post_cmd_ready_w),
        .cmd_tag_i(postq_out_data_w[51:44]),.cmd_src_bank_i(postq_out_data_w[43:41]),
        .cmd_src1_bank_i(postq_out_data_w[40:38]),.cmd_dst_bank_i(postq_out_data_w[37:35]),
        .cmd_src_base_i(postq_out_data_w[34:27]),.cmd_src1_base_i(postq_out_data_w[26:19]),
        .cmd_dst_base_i(postq_out_data_w[18:11]),.cmd_rows_i(postq_out_data_w[10:2]),
        .cmd_mode_i(postq_out_data_w[1:0]),.rd_valid_o(post_rd_valid_w),
        .rd_ready_i(post_rd_ready_w),.rd_bank_o(post_rd_bank_w),.rd_row_o(post_rd_row_w),
        .rd_rsp_valid_i(post_rd_rsp_valid_w),.rd_rsp_data_i(post_rd_rsp_data_w),
        .rd1_valid_o(post_rd1_valid_w),.rd1_ready_i(post_rd1_ready_w),
        .rd1_bank_o(post_rd1_bank_w),.rd1_row_o(post_rd1_row_w),
        .rd1_rsp_valid_i(post_rd1_rsp_valid_w),.rd1_rsp_data_i(post_rd1_rsp_data_w),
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
        .dma_wr_error_i(dma_wr_error_i),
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

    wire local_gemm_w = compute_busy_o;
    wire local_gemm_spad_a_w = local_gemm_w && !gemm_rd0_a_owner_w[2];
    wire local_gemm_acc_rd_w = local_gemm_w && !local_gemm_spad_a_w && gemm_acc_rd_valid_w;
    wire local_im2col_w = !local_gemm_spad_a_w && im2col_busy_o;

    // S85: a shadow-only IM2COL reads raw-A but writes its private slot BRAM,
    // so it may use rd1 while an independent unary post engine uses rd0 and the
    // single local write port.  This removes the artificial whole-engine mutex.
    wire requant_local_candidate_w = requant_busy_o &&
        (!local_gemm_w || requant_use_bias_cache_r);
    wire dual_shadow_im2col_requant_w = !local_gemm_w && local_im2col_w &&
        s2_im2col_active_shadow_r && requant_local_candidate_w &&
        requant_use_bias_cache_r;
    wire dual_shadow_im2col_tensor_w = !local_gemm_w && local_im2col_w &&
        s2_im2col_active_shadow_r && !requant_local_candidate_w &&
        tensor_busy_o && !tensor_rd1_valid_w;
    wire dual_shadow_im2col_post_w = dual_shadow_im2col_requant_w ||
        dual_shadow_im2col_tensor_w;

    wire local_requant_w = !local_gemm_spad_a_w &&
        (!local_im2col_w || dual_shadow_im2col_requant_w) &&
        requant_local_candidate_w;
    wire local_tensor_w = !local_gemm_w &&
        (!local_im2col_w || dual_shadow_im2col_tensor_w) &&
        !local_requant_w && tensor_busy_o;
    wire local_route_w = !local_gemm_w && !local_im2col_w && !local_requant_w && !local_tensor_w && route_busy_w;
    wire local_upsample_w = !local_gemm_w && !local_im2col_w && !local_requant_w && !local_tensor_w &&
        !local_route_w && upsample_busy_w;
    wire local_pool_w = !local_gemm_w && !local_im2col_w && !local_requant_w && !local_tensor_w &&
        !local_route_w && !local_upsample_w && pool_busy_o;
    wire local_post_w = !local_gemm_w && !local_im2col_w && !local_requant_w && !local_tensor_w &&
        !local_route_w && !local_upsample_w && !local_pool_w;

    // S110: keep the bundled two-entry elastic boundary, but make the empty
    // queue fall through in the same cycle.  The request/address payload reaches
    // the scratchpad without an added response-latency stage while upstream
    // ready still depends only on registered occupancy.  Thus current engine
    // address/valid/conflict logic cannot feed another engine's FSM/CE, and the
    // storage entries are used only if a downstream beat cannot retire.
    localparam [3:0] RD_OWNER_NONE     = 4'd0;
    localparam [3:0] RD_OWNER_GEMM     = 4'd1;
    localparam [3:0] RD_OWNER_GEMM_ACC = 4'd2;
    localparam [3:0] RD_OWNER_IM2COL   = 4'd3;
    localparam [3:0] RD_OWNER_REQUANT  = 4'd4;
    localparam [3:0] RD_OWNER_TENSOR   = 4'd5;
    localparam [3:0] RD_OWNER_ROUTE    = 4'd6;
    localparam [3:0] RD_OWNER_UPSAMPLE = 4'd7;
    localparam [3:0] RD_OWNER_POOL     = 4'd8;
    localparam [3:0] RD_OWNER_POST     = 4'd9;

    // Preserve the existing priority/overlap policy at the FIFO input.  This
    // cone now ends at rdq_entry*_r instead of returning through scratchpad
    // ready into unrelated engines.
    wire rdq_in_rd0_valid_w = local_gemm_spad_a_w ? gemm_rd0_valid_w :
        local_gemm_acc_rd_w ? gemm_acc_rd_valid_w :
        dual_shadow_im2col_requant_w ? requant_rd0_valid_w :
        dual_shadow_im2col_tensor_w ? tensor_rd0_valid_w :
        local_im2col_w ? im2col_rd_valid_w :
        local_requant_w ? requant_rd0_valid_w : local_tensor_w ? tensor_rd0_valid_w :
        local_route_w ? route_rd0_valid_w : local_upsample_w ? upsample_rd_valid_w :
        local_pool_w ? pool_rd_valid_w : post_rd_valid_w;
    wire [3:0] rdq_in_rd0_owner_w = local_gemm_spad_a_w ? RD_OWNER_GEMM :
        local_gemm_acc_rd_w ? RD_OWNER_GEMM_ACC :
        dual_shadow_im2col_requant_w ? RD_OWNER_REQUANT :
        dual_shadow_im2col_tensor_w ? RD_OWNER_TENSOR :
        local_im2col_w ? RD_OWNER_IM2COL : local_requant_w ? RD_OWNER_REQUANT :
        local_tensor_w ? RD_OWNER_TENSOR : local_route_w ? RD_OWNER_ROUTE :
        local_upsample_w ? RD_OWNER_UPSAMPLE : local_pool_w ? RD_OWNER_POOL : RD_OWNER_POST;
    wire [BANK_W-1:0] rdq_in_rd0_bank_w = local_gemm_spad_a_w ? gemm_rd0_bank_w :
        local_gemm_acc_rd_w ? gemm_acc_rd_bank_w :
        dual_shadow_im2col_requant_w ? requant_rd0_bank_w :
        dual_shadow_im2col_tensor_w ? tensor_rd0_bank_w :
        local_im2col_w ? im2col_rd_bank_w : local_requant_w ? requant_rd0_bank_w :
        local_tensor_w ? tensor_rd0_bank_w : local_route_w ? route_rd0_bank_w :
        local_upsample_w ? upsample_rd_bank_w : local_pool_w ? pool_rd_bank_w : post_rd_bank_w;
    wire [ADDR_W-1:0] rdq_in_rd0_row_w = local_gemm_spad_a_w ? gemm_rd0_row_w :
        local_gemm_acc_rd_w ? gemm_acc_rd_row_w :
        dual_shadow_im2col_requant_w ? requant_rd0_row_w :
        dual_shadow_im2col_tensor_w ? tensor_rd0_row_w :
        local_im2col_w ? im2col_rd_row_w : local_requant_w ? requant_rd0_row_w :
        local_tensor_w ? tensor_rd0_row_w : local_route_w ? route_rd0_row_w :
        local_upsample_w ? upsample_rd_row_w : local_pool_w ? pool_rd_row_w : post_rd_row_w;

    wire rdq_in_rd1_valid_w = local_gemm_w ? gemm_rd1_valid_w :
        dual_shadow_im2col_post_w ? im2col_rd_valid_w :
        (local_requant_w && !requant_use_bias_cache_r) ? requant_rd1_valid_w :
        local_tensor_w ? tensor_rd1_valid_w :
        local_route_w ? route_rd1_valid_w : local_post_w ? post_rd1_valid_w : 1'b0;
    wire [3:0] rdq_in_rd1_owner_w = local_gemm_w ? RD_OWNER_GEMM :
        dual_shadow_im2col_post_w ? RD_OWNER_IM2COL :
        (local_requant_w && !requant_use_bias_cache_r) ? RD_OWNER_REQUANT :
        local_tensor_w ? RD_OWNER_TENSOR : local_route_w ? RD_OWNER_ROUTE : RD_OWNER_POST;
    wire [BANK_W-1:0] rdq_in_rd1_bank_w = local_gemm_w ? gemm_rd1_bank_w :
        dual_shadow_im2col_post_w ? im2col_rd_bank_w :
        (local_requant_w && !requant_use_bias_cache_r) ? requant_rd1_bank_w :
        local_tensor_w ? tensor_rd1_bank_w :
        local_route_w ? route_rd1_bank_w : post_rd1_bank_w;
    wire [ADDR_W-1:0] rdq_in_rd1_row_w = local_gemm_w ? gemm_rd1_row_w :
        dual_shadow_im2col_post_w ? im2col_rd_row_w :
        (local_requant_w && !requant_use_bias_cache_r) ? requant_rd1_row_w :
        local_tensor_w ? tensor_rd1_row_w :
        local_route_w ? route_rd1_row_w : post_rd1_row_w;

    // Virtual reads are bundled with the physical requests that define their
    // response cycle.  Their row/slot is captured now but they are triggered
    // only when the FIFO head really retires into the scratchpad.
    wire rdq_in_shadow_valid_w = local_gemm_w && gemm_rd0_a_owner_w[2] &&
        gemm_rd0_valid_w && gemm_rd1_valid_w;
    wire [ADDR_W-1:0] rdq_in_shadow_row_w = gemm_rd0_row_w;
    wire [S2_SLOT_W-1:0] rdq_in_shadow_slot_w = gemm_rd0_a_owner_w[1:0];
    wire rdq_in_bias_valid_w = requant_use_bias_cache_r &&
        rdq_in_rd0_valid_w && (rdq_in_rd0_owner_w == RD_OWNER_REQUANT) &&
        requant_rd1_valid_w;
    wire [ADDR_W-1:0] rdq_in_bias_row_w = requant_rd1_row_w;

    localparam integer RDQ_BUNDLE_W =
        2 * (1 + 4 + BANK_W + ADDR_W) +
        (1 + ADDR_W + S2_SLOT_W) + (1 + ADDR_W);
    wire [RDQ_BUNDLE_W-1:0] rdq_in_bundle_w = {
        rdq_in_rd0_valid_w, rdq_in_rd0_owner_w, rdq_in_rd0_bank_w, rdq_in_rd0_row_w,
        rdq_in_rd1_valid_w, rdq_in_rd1_owner_w, rdq_in_rd1_bank_w, rdq_in_rd1_row_w,
        rdq_in_shadow_valid_w, rdq_in_shadow_row_w, rdq_in_shadow_slot_w,
        rdq_in_bias_valid_w, rdq_in_bias_row_w
    };
    wire rdq_in_valid_w = rdq_in_rd0_valid_w || rdq_in_rd1_valid_w ||
        rdq_in_shadow_valid_w || rdq_in_bias_valid_w;

    reg [RDQ_BUNDLE_W-1:0] rdq_entry0_r,rdq_entry1_r;
    reg [1:0] rdq_count_r;
    // Registered occupancy is the only upstream backpressure source.  When the
    // queue is empty, the current bundle bypasses entry0 and may issue directly.
    wire rdq_ready_w = rst_n && (rdq_count_r != 2'd2);
    wire rdq_push_w = rdq_in_valid_w && rdq_ready_w;
    wire rdq_head_valid_w = (rdq_count_r != 2'd0) || rdq_push_w;
    wire [RDQ_BUNDLE_W-1:0] rdq_head_bundle_w =
        (rdq_count_r != 2'd0) ? rdq_entry0_r : rdq_in_bundle_w;

    wire rdq_head_rd0_valid_w;
    wire [3:0] rdq_head_rd0_owner_w;
    wire [BANK_W-1:0] rdq_head_rd0_bank_w;
    wire [ADDR_W-1:0] rdq_head_rd0_row_w;
    wire rdq_head_rd1_valid_w;
    wire [3:0] rdq_head_rd1_owner_w;
    wire [BANK_W-1:0] rdq_head_rd1_bank_w;
    wire [ADDR_W-1:0] rdq_head_rd1_row_w;
    wire rdq_head_shadow_valid_w;
    wire [ADDR_W-1:0] rdq_head_shadow_row_w;
    wire [S2_SLOT_W-1:0] rdq_head_shadow_slot_w;
    wire rdq_head_bias_valid_w;
    wire [ADDR_W-1:0] rdq_head_bias_row_w;
    assign {
        rdq_head_rd0_valid_w, rdq_head_rd0_owner_w, rdq_head_rd0_bank_w, rdq_head_rd0_row_w,
        rdq_head_rd1_valid_w, rdq_head_rd1_owner_w, rdq_head_rd1_bank_w, rdq_head_rd1_row_w,
        rdq_head_shadow_valid_w, rdq_head_shadow_row_w, rdq_head_shadow_slot_w,
        rdq_head_bias_valid_w, rdq_head_bias_row_w
    } = rdq_head_bundle_w;

    // The scratchpad's two physical read ports are not atomic on a same-bank
    // pair.  Gate both on such a pair (and assert below) so a malformed request
    // cannot repeatedly consume rd1 while rd0 is blocked.
    wire rdq_head_pair_conflict_w = rdq_head_valid_w &&
        rdq_head_rd0_valid_w && rdq_head_rd1_valid_w &&
        (rdq_head_rd0_bank_w == rdq_head_rd1_bank_w);
    wire spad_rd0_valid_w = rdq_head_valid_w && rdq_head_rd0_valid_w &&
        !rdq_head_pair_conflict_w;
    wire [BANK_W-1:0] spad_rd0_bank_w = rdq_head_rd0_bank_w;
    wire [ADDR_W-1:0] spad_rd0_row_w = rdq_head_rd0_row_w;
    wire spad_rd0_ready_w,spad_rd0_rsp_valid_w;
    wire [127:0] spad_rd0_rsp_data_w;
    wire spad_rd1_valid_w = rdq_head_valid_w && rdq_head_rd1_valid_w &&
        !rdq_head_pair_conflict_w;
    wire [BANK_W-1:0] spad_rd1_bank_w = rdq_head_rd1_bank_w;
    wire [ADDR_W-1:0] spad_rd1_row_w = rdq_head_rd1_row_w;
    wire spad_rd1_ready_w,spad_rd1_rsp_valid_w;
    wire [127:0] spad_rd1_rsp_data_w;
    wire rdq_head_ready_w = !rdq_head_pair_conflict_w &&
        (!rdq_head_rd0_valid_w || spad_rd0_ready_w) &&
        (!rdq_head_rd1_valid_w || spad_rd1_ready_w);
    wire rdq_pop_w = rdq_head_valid_w && rdq_head_ready_w;
    wire spad_rd0_fire_w = spad_rd0_valid_w && spad_rd0_ready_w;
    wire spad_rd1_fire_w = spad_rd1_valid_w && spad_rd1_ready_w;

    // A shift FIFO avoids a pointer mux between stored entries.  In the normal
    // no-stall case count stays zero and push+pop is a same-cycle fall-through;
    // if a beat is held, count==1 pop+push replaces entry0 in one cycle.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rdq_entry0_r <= {RDQ_BUNDLE_W{1'b0}};
            rdq_entry1_r <= {RDQ_BUNDLE_W{1'b0}};
            rdq_count_r <= 2'd0;
        end else begin
            // S112: entry1 is invalid unless occupancy reaches two.  Sample the
            // incoming transaction bundle whenever the tail is free, even if
            // valid is low, and let rdq_count_r alone determine whether those
            // bits are meaningful.  This removes the long engine-valid/fire
            // cone from all entry1 payload clock-enable pins without changing
            // fall-through behavior or queue capacity.
            if (rdq_count_r != 2'd2)
                rdq_entry1_r <= rdq_in_bundle_w;

            case ({rdq_push_w,rdq_pop_w})
                2'b10: begin
                    if (rdq_count_r == 2'd0)
                        rdq_entry0_r <= rdq_in_bundle_w;
                    rdq_count_r <= rdq_count_r + 2'd1;
                end
                2'b01: begin
                    if (rdq_count_r == 2'd2)
                        rdq_entry0_r <= rdq_entry1_r;
                    rdq_count_r <= rdq_count_r - 2'd1;
                end
                2'b11: begin
                    // count==0 is pure fall-through; count==1 retires the old
                    // head and captures its successor.  Writing entry0 in the
                    // empty case is harmless because occupancy remains zero.
                    rdq_entry0_r <= rdq_in_bundle_w;
                    rdq_count_r <= rdq_count_r;
                end
                default: rdq_count_r <= rdq_count_r;
            endcase
        end
    end

    // Tag each accepted physical port independently.  Responses return three
    // cycles after FIFO retirement; routing no longer depends on current busy
    // state, which may already belong to a later command.
    reg [3:0] rd0_owner_d1_r,rd0_owner_d2_r,rd0_owner_d3_r;
    reg [3:0] rd1_owner_d1_r,rd1_owner_d2_r,rd1_owner_d3_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd0_owner_d1_r <= RD_OWNER_NONE;
            rd0_owner_d2_r <= RD_OWNER_NONE;
            rd0_owner_d3_r <= RD_OWNER_NONE;
            rd1_owner_d1_r <= RD_OWNER_NONE;
            rd1_owner_d2_r <= RD_OWNER_NONE;
            rd1_owner_d3_r <= RD_OWNER_NONE;
        end else begin
            rd0_owner_d1_r <= (rdq_pop_w && rdq_head_rd0_valid_w) ?
                rdq_head_rd0_owner_w : RD_OWNER_NONE;
            rd0_owner_d2_r <= rd0_owner_d1_r;
            rd0_owner_d3_r <= rd0_owner_d2_r;
            rd1_owner_d1_r <= (rdq_pop_w && rdq_head_rd1_valid_w) ?
                rdq_head_rd1_owner_w : RD_OWNER_NONE;
            rd1_owner_d2_r <= rd1_owner_d1_r;
            rd1_owner_d3_r <= rd1_owner_d2_r;
        end
    end

    // The local write port is arbitrated per beat rather than per engine busy
    // lifetime.  GEMM result stripes have priority; IM2COL mirror beats use the
    // otherwise-idle drain cycles, allowing useful producer/consumer overlap.
    wire sel_gemm_wr_w = local_gemm_w && gemm_wr_valid_w;
    wire s2_im2col_shadow_only_w = local_im2col_w && s2_im2col_active_shadow_r;
    wire sel_im2col_wr_w = !sel_gemm_wr_w && local_im2col_w &&
        !s2_im2col_shadow_only_w && im2col_wr_valid_w;
    wire sel_requant_wr_w = !sel_gemm_wr_w && !sel_im2col_wr_w && local_requant_w && requant_wr_valid_w;
    wire sel_tensor_wr_w = !sel_gemm_wr_w && !sel_im2col_wr_w && !sel_requant_wr_w && local_tensor_w && tensor_wr_valid_w;
    wire sel_route_wr_w = !sel_gemm_wr_w && !sel_im2col_wr_w && !sel_requant_wr_w && !sel_tensor_wr_w && local_route_w && route_wr_valid_w;
    wire sel_upsample_wr_w = !sel_gemm_wr_w && !sel_im2col_wr_w && !sel_requant_wr_w && !sel_tensor_wr_w && !sel_route_wr_w && local_upsample_w && upsample_wr_valid_w;
    wire sel_pool_wr_w = !sel_gemm_wr_w && !sel_im2col_wr_w && !sel_requant_wr_w && !sel_tensor_wr_w && !sel_route_wr_w && !sel_upsample_wr_w && local_pool_w && pool_wr_valid_w;
    wire sel_post_wr_w = !sel_gemm_wr_w && !sel_im2col_wr_w && !sel_requant_wr_w && !sel_tensor_wr_w && !sel_route_wr_w && !sel_upsample_wr_w && !sel_pool_wr_w && post_wr_valid_w;
    wire local_spad_wr_valid_w = sel_gemm_wr_w || sel_im2col_wr_w || sel_requant_wr_w ||
        sel_tensor_wr_w || sel_route_wr_w || sel_upsample_wr_w || sel_pool_wr_w || sel_post_wr_w;
    wire [BANK_W-1:0] local_spad_wr_bank_w = sel_gemm_wr_w ? gemm_wr_bank_w :
        sel_im2col_wr_w ? im2col_wr_bank_w : sel_requant_wr_w ? requant_wr_bank_w :
        sel_tensor_wr_w ? tensor_wr_bank_w : sel_route_wr_w ? route_wr_bank_w :
        sel_upsample_wr_w ? upsample_wr_bank_w : sel_pool_wr_w ? pool_wr_bank_w : post_wr_bank_w;
    wire [ADDR_W-1:0] local_spad_wr_row_w = sel_gemm_wr_w ? gemm_wr_row_w :
        sel_im2col_wr_w ? im2col_wr_row_w : sel_requant_wr_w ? requant_wr_row_w :
        sel_tensor_wr_w ? tensor_wr_row_w : sel_route_wr_w ? route_wr_row_w :
        sel_upsample_wr_w ? upsample_wr_row_w : sel_pool_wr_w ? pool_wr_row_w : post_wr_row_w;
    wire [127:0] local_spad_wr_data_w = sel_gemm_wr_w ? gemm_wr_data_w :
        sel_im2col_wr_w ? im2col_wr_data_w : sel_requant_wr_w ? requant_wr_data_w :
        sel_tensor_wr_w ? tensor_wr_data_w : sel_route_wr_w ? route_wr_data_w :
        sel_upsample_wr_w ? upsample_wr_data_w : sel_pool_wr_w ? pool_wr_data_w : post_wr_data_w;
    wire [15:0] local_spad_wr_strb_w = sel_gemm_wr_w ? gemm_wr_strb_w :
        sel_im2col_wr_w ? im2col_wr_strb_w : sel_requant_wr_w ? requant_wr_strb_w :
        sel_tensor_wr_w ? tensor_wr_strb_w : sel_route_wr_w ? route_wr_strb_w :
        sel_upsample_wr_w ? upsample_wr_strb_w : sel_pool_wr_w ? pool_wr_strb_w : post_wr_strb_w;

    // Function-first arbitration: an accepted resident producer beat wins the
    // single local write port. Compute writers are backpressured for that cycle.
    wire ext_spad_wr_valid_w = HAS_EXT_SPAD_PORT ? ext_spad_wr_valid_i : 1'b0;
    wire spad_wr_valid_w = ext_spad_wr_valid_w || local_spad_wr_valid_w;
    wire [BANK_W-1:0] spad_wr_bank_w = ext_spad_wr_valid_w ? ext_spad_wr_bank_i : local_spad_wr_bank_w;
    wire [ADDR_W-1:0] spad_wr_row_w = ext_spad_wr_valid_w ? ext_spad_wr_row_i : local_spad_wr_row_w;
    wire [127:0] spad_wr_data_w = ext_spad_wr_valid_w ? ext_spad_wr_data_i : local_spad_wr_data_w;
    wire [15:0] spad_wr_strb_w = ext_spad_wr_valid_w ? ext_spad_wr_strb_i : local_spad_wr_strb_w;
    wire spad_wr_ready_w;
    wire local_spad_wr_ready_w = !ext_spad_wr_valid_w && spad_wr_ready_w;
    assign ext_spad_wr_ready_o = HAS_EXT_SPAD_PORT && spad_wr_ready_w;

    wire bias_load_cache_fire_w = load_spad_valid_w && load_spad_ready_w &&
        (load_spad_bank_w == 3'd6) && (load_spad_row_w < BIAS_CACHE_ROWS);
    wire bias_local_cache_fire_w = spad_wr_valid_w && spad_wr_ready_w &&
        (spad_wr_bank_w == 3'd6) && (spad_wr_row_w < BIAS_CACHE_ROWS);
    // S71: decouple the wide distributed bias-cache mirror from the complete
    // local-writer arbitration cone.  The scratchpad transaction still commits
    // on its original cycle; only its private cache mirror is applied one cycle
    // later from this compact accepted-write register boundary.
    reg bias_local_cache_valid_d1_r;
    reg [ADDR_W-1:0] bias_local_cache_row_d1_r;
    reg [127:0] bias_local_cache_data_d1_r;
    reg [15:0] bias_local_cache_strb_d1_r;
    wire requant_bias_cache_req_fire_w = rdq_pop_w && rdq_head_bias_valid_w;
    reg requant_bias_cache_valid_d1_r,requant_bias_cache_valid_d2_r;
    reg requant_bias_cache_rsp_valid_w;
    wire [127:0] requant_bias_cache_data_d1_r;
    reg [127:0] requant_bias_cache_data_d2_r;
    reg [127:0] requant_bias_cache_rsp_data_w;
    bbl_bias_cache_safe_bram u_bias_cache_safe_bram(
        .clk(clk),.rst_n(rst_n),.bias_load_cache_fire_w(bias_load_cache_fire_w),
        .load_spad_row_w(load_spad_row_w[3:0]),.load_spad_half_w(load_spad_half_w),
        .load_spad_data_w(load_spad_data_w),.load_spad_strb_w(load_spad_strb_w),
        .bias_local_cache_valid_d1_r(bias_local_cache_valid_d1_r),
        .bias_local_cache_row_d1_r(bias_local_cache_row_d1_r[3:0]),
        .bias_local_cache_data_d1_r(bias_local_cache_data_d1_r),
        .bias_local_cache_strb_d1_r(bias_local_cache_strb_d1_r),
        .rdq_head_bias_row_w(rdq_head_bias_row_w[3:0]),
        .requant_bias_cache_data_d1_r(requant_bias_cache_data_d1_r));
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bias_cache_lo_valid_r <= {BIAS_CACHE_ROWS{1'b0}};
            bias_cache_hi_valid_r <= {BIAS_CACHE_ROWS{1'b0}};
            requant_use_bias_cache_r <= 1'b0;
            bias_local_cache_valid_d1_r <= 1'b0;
            bias_local_cache_row_d1_r <= {ADDR_W{1'b0}};
            bias_local_cache_data_d1_r <= 128'b0;
            bias_local_cache_strb_d1_r <= 16'b0;
            requant_bias_cache_valid_d1_r <= 1'b0;
            requant_bias_cache_valid_d2_r <= 1'b0;
            requant_bias_cache_rsp_valid_w <= 1'b0;
            requant_bias_cache_data_d2_r <= 128'b0;
            requant_bias_cache_rsp_data_w <= 128'b0;
        end else begin
            // Capture every cycle without a data-register clock-enable so the
            // wide payload boundary stays independent of the cache decoder.
            // bias_local_cache_valid_d1_r qualifies the preceding cycle's data.
            bias_local_cache_valid_d1_r <= bias_local_cache_fire_w;
            bias_local_cache_row_d1_r <= spad_wr_row_w;
            bias_local_cache_data_d1_r <= spad_wr_data_w;
            bias_local_cache_strb_d1_r <= spad_wr_strb_w;

            if (requant_start_fire_w)
                requant_use_bias_cache_r <= requant_head_bias_cache_valid_w;

            // Mirror accepted 64-bit DMA writes. Partial halves invalidate the
            // cache line unless every byte is present.
            if (bias_load_cache_fire_w) begin
                if (load_spad_half_w) begin
                    bias_cache_hi_valid_r[load_spad_row_w] <= (load_spad_strb_w == 8'hff);
                end else begin
                    bias_cache_lo_valid_r[load_spad_row_w] <= (load_spad_strb_w == 8'hff);
                end
            end

            // Keep the mirror coherent with resident/local producers too.  Use
            // only the registered accepted transaction, breaking the path from
            // tensor/read arbitration into every distributed cache data bit.
            if (bias_local_cache_valid_d1_r) begin
                if (|bias_local_cache_strb_d1_r[7:0])
                    bias_cache_lo_valid_r[bias_local_cache_row_d1_r] <=
                        (bias_local_cache_strb_d1_r[7:0] == 8'hff);
                if (|bias_local_cache_strb_d1_r[15:8])
                    bias_cache_hi_valid_r[bias_local_cache_row_d1_r] <=
                        (bias_local_cache_strb_d1_r[15:8] == 8'hff);
            end

            // Match the scratchpad's registered request/select/response latency.
            requant_bias_cache_valid_d1_r <= requant_bias_cache_req_fire_w;
            requant_bias_cache_valid_d2_r <= requant_bias_cache_valid_d1_r;
            requant_bias_cache_rsp_valid_w <= requant_bias_cache_valid_d2_r;
            // The valid pipeline qualifies this payload, so sample the small
            // synchronous cache every cycle instead of placing the full read-
            // accept cone on all 128 data-register clock enables.
            if (requant_bias_cache_valid_d1_r)
                requant_bias_cache_data_d2_r <= requant_bias_cache_data_d1_r;
            if (requant_bias_cache_valid_d2_r)
                requant_bias_cache_rsp_data_w <= requant_bias_cache_data_d2_r;
        end
    end

    // Shadow requests are accepted atomically with the physical B request.
    // The private RAM response pipeline matches the scratchpad's two-cycle
    // request-to-response latency.
    wire s2_shadow_rd_fire_w = rdq_pop_w && rdq_head_shadow_valid_w;
    wire s2_shadow_wr_fire_w = s2_im2col_active_shadow_r &&
        im2col_wr_valid_w && im2col_wr_ready_w;
    wire s2_shadow_rsp_valid_w;
    wire [127:0] s2_shadow_rsp_data_w;
    generate
        if (S2_SHADOW_A != 0) begin : g_s2_shadow_a
            wire [S2_SLOTS-1:0] slot_rsp_valid_w;
            wire [127:0] slot_rsp_data_w [0:S2_SLOTS-1];
            genvar shadow_slot_i;
            for (shadow_slot_i=0; shadow_slot_i<S2_SLOTS; shadow_slot_i=shadow_slot_i+1) begin : g_slot
                // Each slot is a physically independent single-port BRAM. Two
                // slots feed the current tile pair while two absorb the next
                // pair's IM2COL stream.
                bbl_shadow_slot_128 #(.DEPTH(DEPTH),.ADDR_W(ADDR_W)) u_slot (
                    .clk(clk),.rst_n(rst_n),
                    .wr_valid_i(s2_shadow_wr_fire_w &&
                        (s2_im2col_active_slot_r == shadow_slot_i[S2_SLOT_W-1:0])),
                    .wr_row_i(im2col_wr_row_w),.wr_data_i(im2col_wr_data_w),
                    .wr_strb_i(im2col_wr_strb_w),
                    .rd_valid_i(s2_shadow_rd_fire_w &&
                        (rdq_head_shadow_slot_w == shadow_slot_i[S2_SLOT_W-1:0])),
                    .rd_row_i(rdq_head_shadow_row_w),
                    .rsp_valid_o(slot_rsp_valid_w[shadow_slot_i]),
                    .rsp_data_o(slot_rsp_data_w[shadow_slot_i]));
            end

            assign s2_shadow_rsp_valid_w = |slot_rsp_valid_w;
            assign s2_shadow_rsp_data_w = slot_rsp_valid_w[3] ? slot_rsp_data_w[3] :
                slot_rsp_valid_w[2] ? slot_rsp_data_w[2] :
                slot_rsp_valid_w[1] ? slot_rsp_data_w[1] : slot_rsp_data_w[0];
`ifndef SYNTHESIS
            always @(posedge clk)
                if (rst_n && ((slot_rsp_valid_w[0] && slot_rsp_valid_w[1]) ||
                    (slot_rsp_valid_w[0] && slot_rsp_valid_w[2]) ||
                    (slot_rsp_valid_w[0] && slot_rsp_valid_w[3]) ||
                    (slot_rsp_valid_w[1] && slot_rsp_valid_w[2]) ||
                    (slot_rsp_valid_w[1] && slot_rsp_valid_w[3]) ||
                    (slot_rsp_valid_w[2] && slot_rsp_valid_w[3])))
                    $fatal(1,"multiple S2 shadow slots returned in one cycle");
`endif
        end else begin : g_no_s2_shadow_a
            assign s2_shadow_rsp_valid_w = 1'b0;
            assign s2_shadow_rsp_data_w = 128'b0;
        end
    endgenerate

    // Every selected producer sees the same occupancy-only ready.  A paired
    // request is therefore enqueued atomically and cannot be split by physical
    // scratchpad ready/conflict feedback.
    assign gemm_rd0_ready_w = local_gemm_w && rdq_ready_w;
    assign gemm_acc_rd_ready_w = local_gemm_acc_rd_w && rdq_ready_w;
    assign gemm_rd1_ready_w = local_gemm_w && rdq_ready_w;
    assign gemm_wr_ready_w = sel_gemm_wr_w && local_spad_wr_ready_w;
    assign im2col_rd_ready_w = local_im2col_w && !local_gemm_acc_rd_w && rdq_ready_w;
    assign im2col_wr_ready_w = s2_im2col_shadow_only_w ? 1'b1 :
        (sel_im2col_wr_w && local_spad_wr_ready_w);
    assign requant_rd0_ready_w = local_requant_w && !local_gemm_acc_rd_w && rdq_ready_w;
    assign requant_rd1_ready_w = requant_rd0_ready_w;
    assign requant_wr_ready_w = sel_requant_wr_w && local_spad_wr_ready_w;
    assign tensor_rd0_ready_w = local_tensor_w && rdq_ready_w;
    assign tensor_rd1_ready_w = tensor_rd0_ready_w;
    assign tensor_wr_ready_w = sel_tensor_wr_w && local_spad_wr_ready_w;
    assign route_rd0_ready_w = local_route_w && rdq_ready_w;
    assign route_rd1_ready_w = route_rd0_ready_w;
    assign route_wr_ready_w = sel_route_wr_w && local_spad_wr_ready_w;
    assign upsample_rd_ready_w = local_upsample_w && rdq_ready_w;
    assign upsample_wr_ready_w = sel_upsample_wr_w && local_spad_wr_ready_w;
    assign pool_rd_ready_w = local_pool_w && rdq_ready_w;
    assign pool_wr_ready_w = sel_pool_wr_w && local_spad_wr_ready_w;
    assign post_rd_ready_w = local_post_w && rdq_ready_w;
    assign post_rd1_ready_w = post_rd_ready_w;
    assign post_wr_ready_w = sel_post_wr_w && local_spad_wr_ready_w;

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n && (rdq_count_r > 2'd2))
            $fatal(1,"S110 read-request skid occupancy overflow");
        if (rst_n && rdq_head_pair_conflict_w)
            $fatal(1,"S110 elastic head contains an unsupported same-bank dual read");
        if (rst_n && local_gemm_w &&
            (gemm_rd0_valid_w !== gemm_rd1_valid_w))
            $fatal(1,"S110 GEMM paired read valids diverged");
        if (rst_n && local_requant_w &&
            (requant_rd0_valid_w !== requant_rd1_valid_w))
            $fatal(1,"S110 REQUANT paired read valids diverged");
        if (rst_n && gemm_rd0_valid_w && gemm_rd1_valid_w &&
            (gemm_rd0_ready_w !== gemm_rd1_ready_w))
            $fatal(1,"S109 GEMM paired read ready diverged");
        if (rst_n && requant_rd0_valid_w && requant_rd1_valid_w &&
            (requant_rd0_ready_w !== requant_rd1_ready_w))
            $fatal(1,"S109 REQUANT paired read ready diverged");
        if (rst_n && tensor_rd0_valid_w && tensor_rd1_valid_w &&
            (tensor_rd0_ready_w !== tensor_rd1_ready_w))
            $fatal(1,"S109 TENSOR paired read ready diverged");
        if (rst_n && route_rd0_valid_w && route_rd1_valid_w &&
            (route_rd0_ready_w !== route_rd1_ready_w))
            $fatal(1,"S109 ROUTE paired read ready diverged");
        if (rst_n && post_rd_valid_w && post_rd1_valid_w &&
            (post_rd_ready_w !== post_rd1_ready_w))
            $fatal(1,"S109 POST paired read ready diverged");
        if (rst_n && rdq_pop_w && rdq_head_shadow_valid_w &&
            !(rdq_head_rd1_valid_w && (rdq_head_rd1_owner_w == RD_OWNER_GEMM)))
            $fatal(1,"S110 shadow read issued without its GEMM B request");
        if (rst_n && rdq_pop_w && rdq_head_bias_valid_w &&
            !(rdq_head_rd0_valid_w && (rdq_head_rd0_owner_w == RD_OWNER_REQUANT)))
            $fatal(1,"S110 bias read issued without its REQUANT data request");
        if (rst_n && rdq_pop_w && rdq_head_rd0_valid_w && !spad_rd0_fire_w)
            $fatal(1,"S110 rd0 elastic head issued without physical acceptance");
        if (rst_n && rdq_pop_w && rdq_head_rd1_valid_w && !spad_rd1_fire_w)
            $fatal(1,"S110 rd1 elastic head issued without physical acceptance");
    end
`endif

    // Route each response by the owner captured with that physical request.
    // Virtual-port responses are already aligned to the same retirement cycle.
    wire gemm_rd0_spad_rsp_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_GEMM);
    wire requant_rd1_spad_rsp_w = spad_rd1_rsp_valid_w &&
        (rd1_owner_d3_r == RD_OWNER_REQUANT);
    assign gemm_rd0_rsp_valid_w = s2_shadow_rsp_valid_w || gemm_rd0_spad_rsp_w;
    assign gemm_rd0_rsp_data_w = s2_shadow_rsp_valid_w ?
        s2_shadow_rsp_data_w : spad_rd0_rsp_data_w;
    assign gemm_acc_rd_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_GEMM_ACC);
    assign gemm_acc_rd_rsp_data_w = spad_rd0_rsp_data_w;
    assign gemm_rd1_rsp_valid_w = spad_rd1_rsp_valid_w &&
        (rd1_owner_d3_r == RD_OWNER_GEMM);
    assign gemm_rd1_rsp_data_w = spad_rd1_rsp_data_w;
    assign im2col_rd_rsp_valid_w =
        (spad_rd0_rsp_valid_w && (rd0_owner_d3_r == RD_OWNER_IM2COL)) ||
        (spad_rd1_rsp_valid_w && (rd1_owner_d3_r == RD_OWNER_IM2COL));
    assign im2col_rd_rsp_data_w =
        (spad_rd1_rsp_valid_w && (rd1_owner_d3_r == RD_OWNER_IM2COL)) ?
        spad_rd1_rsp_data_w : spad_rd0_rsp_data_w;
    assign requant_rd0_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_REQUANT);
    assign requant_rd0_rsp_data_w = spad_rd0_rsp_data_w;
    assign requant_rd1_rsp_valid_w = requant_bias_cache_rsp_valid_w ||
        requant_rd1_spad_rsp_w;
    assign requant_rd1_rsp_data_w = requant_bias_cache_rsp_valid_w ?
        requant_bias_cache_rsp_data_w : spad_rd1_rsp_data_w;
    assign tensor_rd0_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_TENSOR);
    assign tensor_rd0_rsp_data_w = spad_rd0_rsp_data_w;
    assign tensor_rd1_rsp_valid_w = spad_rd1_rsp_valid_w &&
        (rd1_owner_d3_r == RD_OWNER_TENSOR);
    assign tensor_rd1_rsp_data_w = spad_rd1_rsp_data_w;
    assign route_rd0_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_ROUTE);
    assign route_rd0_rsp_data_w = spad_rd0_rsp_data_w;
    assign route_rd1_rsp_valid_w = spad_rd1_rsp_valid_w &&
        (rd1_owner_d3_r == RD_OWNER_ROUTE);
    assign route_rd1_rsp_data_w = spad_rd1_rsp_data_w;
    assign upsample_rd_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_UPSAMPLE);
    assign upsample_rd_rsp_data_w = spad_rd0_rsp_data_w;
    assign pool_rd_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_POOL);
    assign pool_rd_rsp_data_w = spad_rd0_rsp_data_w;
    assign post_rd_rsp_valid_w = spad_rd0_rsp_valid_w &&
        (rd0_owner_d3_r == RD_OWNER_POST);
    assign post_rd_rsp_data_w = spad_rd0_rsp_data_w;
    assign post_rd1_rsp_valid_w = spad_rd1_rsp_valid_w &&
        (rd1_owner_d3_r == RD_OWNER_POST);
    assign post_rd1_rsp_data_w = spad_rd1_rsp_data_w;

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
    reg [BANKS-1:0] im2col_active_rd_r,im2col_active_wr_r;
    reg [BANKS-1:0] requant_active_rd_r,requant_active_wr_r;
    reg [BANKS-1:0] tensor_active_rd_r,tensor_active_wr_r;
    reg [BANKS-1:0] route_active_rd_r,route_active_wr_r;
    reg [BANKS-1:0] upsample_active_rd_r,upsample_active_wr_r;
    reg [BANKS-1:0] pool_active_rd_r,pool_active_wr_r;
    reg [BANKS-1:0] post_active_rd_r,post_active_wr_r;
    reg [BANKS-1:0] store_active_rd_r,store_active_wr_r;
    reg [REGION_COUNT-1:0] load_active_rd_regions_r,load_active_wr_regions_r;
    reg [REGION_COUNT-1:0] im2col_active_rd_regions_r,im2col_active_wr_regions_r;
    reg [REGION_COUNT-1:0] requant_active_rd_regions_r,requant_active_wr_regions_r;
    reg [REGION_COUNT-1:0] tensor_active_rd_regions_r,tensor_active_wr_regions_r;
    reg [REGION_COUNT-1:0] route_active_rd_regions_r,route_active_wr_regions_r;
    reg [REGION_COUNT-1:0] upsample_active_rd_regions_r,upsample_active_wr_regions_r;
    reg [REGION_COUNT-1:0] pool_active_rd_regions_r,pool_active_wr_regions_r;
    reg [REGION_COUNT-1:0] post_active_rd_regions_r,post_active_wr_regions_r;
    reg [REGION_COUNT-1:0] store_active_rd_regions_r,store_active_wr_regions_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            load_active_rd_r <= 0; load_active_wr_r <= 0;
            im2col_active_rd_r <= 0; im2col_active_wr_r <= 0;
            requant_active_rd_r <= 0; requant_active_wr_r <= 0;
            tensor_active_rd_r <= 0; tensor_active_wr_r <= 0;
            route_active_rd_r <= 0; route_active_wr_r <= 0;
            upsample_active_rd_r <= 0; upsample_active_wr_r <= 0;
            pool_active_rd_r <= 0; pool_active_wr_r <= 0;
            post_active_rd_r <= 0; post_active_wr_r <= 0;
            store_active_rd_r <= 0; store_active_wr_r <= 0;
            load_active_rd_regions_r <= 0; load_active_wr_regions_r <= 0;
            im2col_active_rd_regions_r <= 0; im2col_active_wr_regions_r <= 0;
            requant_active_rd_regions_r <= 0; requant_active_wr_regions_r <= 0;
            tensor_active_rd_regions_r <= 0; tensor_active_wr_regions_r <= 0;
            route_active_rd_regions_r <= 0; route_active_wr_regions_r <= 0;
            upsample_active_rd_regions_r <= 0; upsample_active_wr_regions_r <= 0;
            pool_active_rd_regions_r <= 0; pool_active_wr_regions_r <= 0;
            post_active_rd_regions_r <= 0; post_active_wr_regions_r <= 0;
            store_active_rd_regions_r <= 0; store_active_wr_regions_r <= 0;
        end else begin
            if (load_start_fire_w) begin
                load_active_rd_r <= 0; load_active_wr_r <= bank_bit(loadq_out_data_w[58:56]);
                load_active_rd_regions_r <= loadq_head_rd_regions_w;
                load_active_wr_regions_r <= loadq_head_wr_regions_w;
            end
            if (im2col_start_fire_w) begin
                im2col_active_rd_r <= bank_bit(im2colq_out_data_w[114:112]);
                im2col_active_wr_r <= bank_bit(im2colq_out_data_w[111:109]);
                im2col_active_rd_regions_r <= im2colq_head_rd_regions_w;
                im2col_active_wr_regions_r <= im2colq_head_wr_regions_w;
            end
            if (requant_start_fire_w) begin
                requant_active_rd_r <= bank_bit(requantq_out_data_w[73:71]) |
                    bank_bit(requantq_out_data_w[70:68]);
                requant_active_wr_r <= bank_bit(requantq_out_data_w[67:65]);
                requant_active_rd_regions_r <= requantq_head_rd_regions_w;
                requant_active_wr_regions_r <= requantq_head_wr_regions_w;
            end
            if (tensor_start_fire_w) begin
                tensor_active_rd_r <= bank_bit(tensorq_out_data_w[57:55]) |
                    (((tensorq_out_data_w[15:14] == 2'd1) || (tensorq_out_data_w[15:14] == 2'd2)) ?
                     bank_bit(tensorq_out_data_w[54:52]) : {BANKS{1'b0}});
                tensor_active_wr_r <= bank_bit(tensorq_out_data_w[51:49]);
                tensor_active_rd_regions_r <= tensorq_head_rd_regions_w;
                tensor_active_wr_regions_r <= tensorq_head_wr_regions_w;
            end
            if (route_start_fire_w) begin
                route_active_rd_r <= bank_bit(routeq_out_data_w[65:63]) |
                    ((routeq_out_data_w[1:0] == 2'd0) ? bank_bit(routeq_out_data_w[62:60]) : {BANKS{1'b0}});
                route_active_wr_r <= bank_bit(routeq_out_data_w[59:57]);
                route_active_rd_regions_r <= routeq_head_rd_regions_w;
                route_active_wr_regions_r <= routeq_head_wr_regions_w;
            end
            if (upsample_start_fire_w) begin
                upsample_active_rd_r <= bank_bit(upsampleq_out_data_w[91:89]);
                upsample_active_wr_r <= bank_bit(upsampleq_out_data_w[88:86]);
                upsample_active_rd_regions_r <= upsampleq_head_rd_regions_w;
                upsample_active_wr_regions_r <= upsampleq_head_wr_regions_w;
            end
            if (pool_start_fire_w) begin
                pool_active_rd_r <= bank_bit(poolq_out_data_w[97:95]);
                pool_active_wr_r <= bank_bit(poolq_out_data_w[94:92]);
                pool_active_rd_regions_r <= poolq_head_rd_regions_w;
                pool_active_wr_regions_r <= poolq_head_wr_regions_w;
            end
            if (post_start_fire_w) begin
                post_active_rd_r <= bank_bit(postq_out_data_w[43:41]) |
                    ((postq_out_data_w[1:0] == 2'd2) ? bank_bit(postq_out_data_w[40:38]) : {BANKS{1'b0}});
                post_active_wr_r <= bank_bit(postq_out_data_w[37:35]);
                post_active_rd_regions_r <= postq_head_rd_regions_w;
                post_active_wr_regions_r <= postq_head_wr_regions_w;
            end
            if (store_start_fire_w) begin
                store_active_rd_r <= bank_bit(storeq_out_data_w[58:56]); store_active_wr_r <= 0;
                store_active_rd_regions_r <= storeq_head_rd_regions_w;
                store_active_wr_regions_r <= storeq_head_wr_regions_w;
            end
        end
    end

    // ------------------------------------------------------------------
    // Completion arbitration. Engine completions have priority over reject.
    // ------------------------------------------------------------------
    wire sel_load_w = load_done_valid_w;
    wire sel_gemm_w = !sel_load_w && gemm_done_valid_w;
    wire sel_im2col_w = !sel_load_w && !sel_gemm_w && im2col_done_valid_w;
    wire sel_requant_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && requant_done_valid_w;
    wire sel_tensor_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && tensor_done_valid_w;
    wire sel_route_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && route_done_valid_w;
    wire sel_upsample_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && upsample_done_valid_w;
    wire sel_pool_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && pool_done_valid_w;
    wire sel_post_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && post_done_valid_w;
    wire sel_store_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && !sel_post_w && store_done_valid_w;
    wire sel_ext_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && !sel_post_w && !sel_store_w &&
                     HAS_EXT_SPAD_PORT && ext_completion_valid_i;
    wire sel_im2col_queue_reject_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && !sel_post_w && !sel_store_w && !sel_ext_w &&
                                      im2colq_head_dependency_error_w;
    wire sel_gemm_queue_reject_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && !sel_post_w && !sel_store_w && !sel_ext_w &&
                                   !sel_im2col_queue_reject_w && gemmq_head_dependency_error_w;
    wire sel_post_queue_reject_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && !sel_post_w && !sel_store_w && !sel_ext_w &&
                                   !sel_im2col_queue_reject_w && !sel_gemm_queue_reject_w && postq_head_dependency_error_w;
    wire sel_reject_w = !sel_load_w && !sel_gemm_w && !sel_im2col_w && !sel_requant_w && !sel_tensor_w && !sel_route_w && !sel_upsample_w && !sel_pool_w && !sel_post_w && !sel_store_w && !sel_ext_w &&
                        !sel_im2col_queue_reject_w && !sel_gemm_queue_reject_w && !sel_post_queue_reject_w &&
                        validated_valid_r && (validated_illegal_r || dependency_error_w);
    wire [7:0] selected_tag_w = sel_load_w ? load_done_tag_w :
                                sel_gemm_w ? gemm_done_tag_w :
                                sel_im2col_w ? im2col_done_tag_w :
                                sel_requant_w ? requant_done_tag_w :
                                sel_tensor_w ? tensor_done_tag_w :
                                sel_route_w ? route_done_tag_w :
                                sel_upsample_w ? upsample_done_tag_w :
                                sel_pool_w ? pool_done_tag_w :
                                sel_post_w ? post_done_tag_w :
                                sel_store_w ? store_done_tag_w :
                                sel_ext_w ? ext_completion_tag_i :
                                sel_im2col_queue_reject_w ? im2colq_out_data_w[122:115] :
                                sel_gemm_queue_reject_w ? gemmq_out_data_w[59:52] :
                                sel_post_queue_reject_w ? postq_out_data_w[51:44] : v_tag_w;
    wire [1:0] selected_status_w = sel_load_w ? load_done_status_w :
                                   sel_gemm_w ? gemm_done_status_w :
                                   sel_im2col_w ? im2col_done_status_w :
                                   sel_requant_w ? requant_done_status_w :
                                   sel_tensor_w ? tensor_done_status_w :
                                   sel_route_w ? route_done_status_w :
                                   sel_upsample_w ? upsample_done_status_w :
                                   sel_pool_w ? pool_done_status_w :
                                   sel_post_w ? post_done_status_w :
                                   sel_store_w ? store_done_status_w :
                                   sel_ext_w ? ext_completion_status_i :
                                   (sel_im2col_queue_reject_w || sel_gemm_queue_reject_w ||
                                    sel_post_queue_reject_w || dependency_error_w) ? 2'd3 : 2'd1;
    wire completion_in_valid_w = sel_load_w || sel_gemm_w || sel_im2col_w || sel_requant_w ||
                                 sel_tensor_w || sel_route_w || sel_upsample_w || sel_pool_w ||
                                 sel_post_w || sel_store_w || sel_ext_w ||
                                 sel_im2col_queue_reject_w || sel_gemm_queue_reject_w ||
                                 sel_post_queue_reject_w || sel_reject_w;
    wire completion_in_ready_w,completion_in_fire_w;
    assign completion_in_fire_w = completion_in_valid_w && completion_in_ready_w;
    assign load_done_ready_w = sel_load_w && completion_in_ready_w;
    assign gemm_done_ready_w = sel_gemm_w && completion_in_ready_w;
    assign im2col_done_ready_w = sel_im2col_w && completion_in_ready_w;
    assign requant_done_ready_w = sel_requant_w && completion_in_ready_w;
    assign tensor_done_ready_w = sel_tensor_w && completion_in_ready_w;
    assign route_done_ready_w = sel_route_w && completion_in_ready_w;
    assign upsample_done_ready_w = sel_upsample_w && completion_in_ready_w;
    assign pool_done_ready_w = sel_pool_w && completion_in_ready_w;
    assign post_done_ready_w = sel_post_w && completion_in_ready_w;
    assign store_done_ready_w = sel_store_w && completion_in_ready_w;
    assign ext_completion_ready_o = HAS_EXT_SPAD_PORT && sel_ext_w && completion_in_ready_w;
    assign im2colq_queue_reject_fire_w = sel_im2col_queue_reject_w && completion_in_ready_w;
    assign gemmq_queue_reject_fire_w = sel_gemm_queue_reject_w && completion_in_ready_w;
    assign postq_queue_reject_fire_w = sel_post_queue_reject_w && completion_in_ready_w;
    wire reject_fire_w = sel_reject_w && completion_in_ready_w;
    assign validated_consume_w = enqueue_fire_w || reject_fire_w;

    wire s2_im2col_enqueue_fire_w = im2colq_in_valid_w && s2_im2col_allocate_w;
    wire s2_im2col_new_owner_fire_w = s2_im2col_enqueue_fire_w && !s2_im2col_append_w;
    wire s2_gemm_pair_fire_w = gemmq_in_valid_w && s2_gemm_match_w;
    wire s2_im2col_complete_fire_w = im2col_done_valid_w && im2col_done_ready_w;
    wire s2_gemm_complete_fire_w = gemm_done_valid_w && gemm_done_ready_w;

    // Keep the lowered-A token open across commands that cannot touch it.
    // The optimized layer frontend emits
    //   IM2COL -> {LOAD B -> GEMM -> optional ADD32} x output_groups.
    // LOAD B and ADD32 are ordering-transparent, so every matching GEMM can
    // consume the same private shadow panel.  REQUANT/ACT/STORE, a new
    // IM2COL, a non-matching GEMM, or a rejected descriptor closes the token.
    wire s2_pending_safe_load_w = s2_pending_valid_r &&
        (v_opcode_w == OP_LOAD) && (v_dst_bank_w != s2_pending_bank_r);
    wire s2_pending_safe_add_w = s2_pending_valid_r &&
        (v_opcode_w == OP_POST) && (v_post_mode_w == 2'd2) &&
        !(|((validated_rd_mask_r | validated_wr_mask_r) & bank_bit(s2_pending_bank_r)));
    wire s2_pending_break_fire_w = reject_fire_w ||
        (enqueue_fire_w &&
         !((v_opcode_w == OP_GEMM) && s2_gemm_match_w) &&
         !s2_pending_safe_load_w && !s2_pending_safe_add_w);

    // Pending-token state after this edge. A newly accepted IM2COL closes
    // the older legacy token and immediately opens the newly allocated slot.
    wire s2_pending_next_valid_w = (S2_SHADOW_A != 0) &&
        (s2_im2col_enqueue_fire_w ? 1'b1 :
         (s2_pending_valid_r && !s2_pending_break_fire_w));
    wire [S2_SLOT_W-1:0] s2_pending_next_slot_w = s2_im2col_enqueue_fire_w ?
        s2_im2col_selected_slot_w : s2_pending_slot_r;
    wire [S2_SLOTS-1:0] s2_slot_open_next_w = s2_pending_next_valid_w ?
        ({{(S2_SLOTS-1){1'b0}},1'b1} << s2_pending_next_slot_w) : {S2_SLOTS{1'b0}};

    wire [S2_SLOTS-1:0] s2_pair_slot_mask_w = s2_gemm_pair_fire_w ?
        ({{(S2_SLOTS-1){1'b0}},1'b1} << s2_gemm_selected_slot_w) : {S2_SLOTS{1'b0}};
    wire s2_done_valid_w =
        (s2_gemm_complete_fire_w && gemm_meta_head_shadow_w) ||
        (gemmq_queue_reject_fire_w && s2_gemm_head_shadow_w);
    wire [S2_SLOT_W-1:0] s2_done_slot_w =
        (s2_gemm_complete_fire_w && gemm_meta_head_shadow_w) ?
        gemm_meta_head_slot_w : s2_gemm_head_slot_w;
    wire [S2_SLOTS-1:0] s2_done_slot_mask_w = s2_done_valid_w ?
        ({{(S2_SLOTS-1){1'b0}},1'b1} << s2_done_slot_w) : {S2_SLOTS{1'b0}};
    wire [3:0] s2_slot_ref0_after_w = s2_pair_slot_mask_w[0] && !s2_done_slot_mask_w[0] ?
        (s2_slot_ref0_r + 1'b1) : !s2_pair_slot_mask_w[0] && s2_done_slot_mask_w[0] ?
        (s2_slot_ref0_r - 1'b1) : s2_slot_ref0_r;
    wire [3:0] s2_slot_ref1_after_w = s2_pair_slot_mask_w[1] && !s2_done_slot_mask_w[1] ?
        (s2_slot_ref1_r + 1'b1) : !s2_pair_slot_mask_w[1] && s2_done_slot_mask_w[1] ?
        (s2_slot_ref1_r - 1'b1) : s2_slot_ref1_r;
    wire [3:0] s2_slot_ref2_after_w = s2_pair_slot_mask_w[2] && !s2_done_slot_mask_w[2] ?
        (s2_slot_ref2_r + 1'b1) : !s2_pair_slot_mask_w[2] && s2_done_slot_mask_w[2] ?
        (s2_slot_ref2_r - 1'b1) : s2_slot_ref2_r;
    wire [3:0] s2_slot_ref3_after_w = s2_pair_slot_mask_w[3] && !s2_done_slot_mask_w[3] ?
        (s2_slot_ref3_r + 1'b1) : !s2_pair_slot_mask_w[3] && s2_done_slot_mask_w[3] ?
        (s2_slot_ref3_r - 1'b1) : s2_slot_ref3_r;
    wire s2_im2col_done_slot_w =
        (s2_im2col_complete_fire_w && s2_im2col_active_shadow_r && s2_im2col_active_last_r) ||
        (im2colq_queue_reject_fire_w && s2_im2col_head_shadow_w && s2_im2col_head_last_w);
    wire [S2_SLOT_W-1:0] s2_im2col_done_slot_id_w =
        im2colq_queue_reject_fire_w ? s2_im2col_head_slot_w : s2_im2col_active_slot_r;
    // The builder is also used by legacy/direct descriptors.  Their GEMM
    // has no explicit tile-pair bit, but still consumes the pending shadow.
    // Commit/clear it on the matching legacy GEMM; explicit tile1 remains a
    // non-commit so a pair is published only once.
    wire s2_pair_commit_w = s2_gemm_pair_fire_w &&
        (s2_pair_build_count_r != 0) &&
        (!s2_gemm_explicit_w || !s2_gemm_hint_tile_w);

    // Closed, ready, reference-free slots remain resident until a later IM2COL
    // atomically reclaims one. No eager release pulse is needed.
    // Four-slot multi-consumer ownership/token machine.  Two slots may be
    // consumed by GEMM while the IM2COL engine fills the next two.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s2_slot_alloc_r <= 4'b0000;
            s2_slot_ready_r <= 4'b0000;
            s2_slot_aggregate_r <= 0; s2_slot_error_r <= 0;
            s2_slot_append_row_r[0] <= 0;s2_slot_append_row_r[1] <= 0;
            s2_slot_append_row_r[2] <= 0;s2_slot_append_row_r[3] <= 0;
            s2_slot_ref0_r <= 4'd0;
            s2_slot_ref1_r <= 4'd0;
            s2_slot_ref2_r <= 4'd0;
            s2_slot_ref3_r <= 4'd0;
            s2_slot_bank_r[0] <= {BANK_W{1'b0}};
            s2_slot_bank_r[1] <= {BANK_W{1'b0}};
            s2_slot_bank_r[2] <= {BANK_W{1'b0}};
            s2_slot_bank_r[3] <= {BANK_W{1'b0}};
            s2_slot_base_r[0] <= {ADDR_W{1'b0}};
            s2_slot_base_r[1] <= {ADDR_W{1'b0}};
            s2_slot_base_r[2] <= {ADDR_W{1'b0}};
            s2_slot_base_r[3] <= {ADDR_W{1'b0}};
            s2_slot_m_r[0] <= 5'b0;
            s2_slot_m_r[1] <= 5'b0;
            s2_slot_m_r[2] <= 5'b0;
            s2_slot_m_r[3] <= 5'b0;
            s2_slot_k_r[0] <= 9'b0;
            s2_slot_k_r[1] <= 9'b0;
            s2_slot_k_r[2] <= 9'b0;
            s2_slot_k_r[3] <= 9'b0;
            s2_pending_valid_r <= 1'b0;
            s2_pending_slot_r <= 2'd0;
            s2_pending_bank_r <= {BANK_W{1'b0}};
            s2_pending_base_r <= {ADDR_W{1'b0}};
            s2_pending_m_r <= 5'b0;
            s2_pending_k_r <= 9'b0;
            s2_pair_slot0_r <= 2'd0;
            s2_pair_slot1_r <= 2'd1;
            s2_pair_build0_r <= 2'd0;
            s2_pair_build1_r <= 2'd1;
            s2_pair_build_count_r <= 2'd0;
            s2_im2col_active_shadow_r <= 1'b0;
            s2_im2col_active_slot_r <= 2'd0;
            s2_im2col_active_last_r <= 0;s2_im2col_active_aggregate_r <= 0;

        end else begin
            if (im2col_start_fire_w) begin
                s2_im2col_active_shadow_r <= s2_im2col_head_shadow_w;
                s2_im2col_active_slot_r <= s2_im2col_head_slot_w;
                s2_im2col_active_last_r <= s2_im2col_head_last_w;
                s2_im2col_active_aggregate_r <= s2_im2col_head_aggregate_w;
            end
            if (s2_im2col_complete_fire_w)
                s2_im2col_active_shadow_r <= 1'b0;

            s2_slot_ref0_r <= s2_slot_ref0_after_w;
            s2_slot_ref1_r <= s2_slot_ref1_after_w;
            s2_slot_ref2_r <= s2_slot_ref2_after_w;
            s2_slot_ref3_r <= s2_slot_ref3_after_w;

            if (S2_SHADOW_A != 0) begin
                if (s2_im2col_enqueue_fire_w) begin
                    // Allocation/canonical identity occurs once per panel;
                    // ordered append records keep its owner and row cursor.
                    if (s2_im2col_new_owner_fire_w) begin
                        s2_slot_alloc_r[s2_alloc_slot_w] <= 1;
                        s2_slot_ready_r[s2_alloc_slot_w] <= 0;
                        s2_slot_aggregate_r[s2_alloc_slot_w] <= s2_aggregate_w;
                        s2_slot_error_r[s2_alloc_slot_w] <= 0;
                        s2_slot_bank_r[s2_alloc_slot_w] <= v_dst_bank_w;
                        s2_slot_base_r[s2_alloc_slot_w] <= v_dst_base_w;
                        s2_slot_m_r[s2_alloc_slot_w] <= v_im_points_w;
                        s2_slot_k_r[s2_alloc_slot_w] <= s2_aggregate_w ? validated_panel_k_r : v_im_k_rows_w;
                        case(s2_alloc_slot_w)
                            0:s2_slot_ref0_r<=0;1:s2_slot_ref1_r<=0;
                            2:s2_slot_ref2_r<=0;3:s2_slot_ref3_r<=0;
                        endcase
                        if (s2_pair_build_count_r == 0) begin
                            s2_pair_build0_r <= s2_alloc_slot_w;s2_pair_build_count_r <= 1;
                        end else if (s2_pair_build_count_r == 1) begin
                            s2_pair_build1_r <= s2_alloc_slot_w;s2_pair_build_count_r <= 2;
                        end
                    end
                    s2_slot_append_row_r[s2_im2col_selected_slot_w] <= {1'b0,v_dst_base_w} + 9'd16;
                    s2_pending_valid_r <= 1;
                    s2_pending_slot_r <= s2_im2col_selected_slot_w;
                    s2_pending_bank_r <= v_dst_bank_w;
                    s2_pending_base_r <= s2_aggregate_w ? 0 : v_dst_base_w;
                    s2_pending_m_r <= v_im_points_w;
                    s2_pending_k_r <= s2_aggregate_w ? validated_panel_k_r : v_im_k_rows_w;
                end else if (s2_pending_break_fire_w && s2_pending_valid_r) begin
                    s2_pending_valid_r <= 0;
                end
                if (s2_im2col_complete_fire_w && s2_im2col_active_shadow_r &&
                    s2_im2col_active_aggregate_r && im2col_done_status_w != 0)
                    s2_slot_error_r[s2_im2col_active_slot_r] <= 1;
                if (im2colq_queue_reject_fire_w && s2_im2col_head_shadow_w &&
                    s2_im2col_head_aggregate_w)
                    s2_slot_error_r[s2_im2col_head_slot_w] <= 1;

                if (s2_im2col_done_slot_w)
                    // On a rejected producer mark the token consumable so
                    // younger paired GEMMs drain and the layer reports the
                    // original dependency error instead of deadlocking.
                    s2_slot_ready_r[s2_im2col_done_slot_id_w] <= 1'b1;

                if (s2_pair_commit_w) begin
                    s2_pair_slot0_r <= s2_pair_build0_r;
                    if (s2_pair_build_count_r == 2)
                        s2_pair_slot1_r <= s2_pair_build1_r;
                    s2_pair_build_count_r <= 0;
                end
            end

`ifndef SYNTHESIS
            if (s2_done_valid_w &&
                (((s2_done_slot_w == 0) && (s2_slot_ref0_r == 0)) ||
                 ((s2_done_slot_w == 1) && (s2_slot_ref1_r == 0)) ||
                 ((s2_done_slot_w == 2) && (s2_slot_ref2_r == 0)) ||
                 ((s2_done_slot_w == 3) && (s2_slot_ref3_r == 0))))
                $fatal(1,"S2 shadow-slot consumer reference underflow");
            if (s2_gemm_pair_fire_w &&
                (((s2_gemm_selected_slot_w == 0) && (s2_slot_ref0_r == 4'hf)) ||
                 ((s2_gemm_selected_slot_w == 1) && (s2_slot_ref1_r == 4'hf)) ||
                 ((s2_gemm_selected_slot_w == 2) && (s2_slot_ref2_r == 4'hf)) ||
                 ((s2_gemm_selected_slot_w == 3) && (s2_slot_ref3_r == 4'hf))))
                $fatal(1,"S2 shadow-slot consumer reference overflow");
            if ($test$plusargs("TRACE"))begin
              if(s2_im2col_enqueue_fire_w)$display("S2 IM tag=%h m=%d k=%d bank=%d base=%d slot=%d build=%d",v_tag_w,v_im_points_w,v_im_k_rows_w,v_dst_bank_w,v_dst_base_w,s2_alloc_slot_w,s2_pair_build_count_r);
              if(gemmq_in_valid_w)$display("S2 GEMM tag=%h m=%d k=%d bank=%d base=%d explicit=%d tile=%d match=%d slot=%d build=%d slotsK=%d/%d/%d/%d",v_tag_w,v_m_w,v_k_w,v_src0_bank_w,v_src0_base_w,s2_gemm_explicit_w,s2_gemm_hint_tile_w,s2_gemm_match_w,s2_gemm_selected_slot_w,s2_pair_build_count_r,s2_slot_k_r[0],s2_slot_k_r[1],s2_slot_k_r[2],s2_slot_k_r[3]);
            end
            if (s2_im2col_new_owner_fire_w && (s2_pair_build_count_r == 2))
                $fatal(1,"S2 shadow pair builder overflow before GEMM bind");
`endif
        end
    end

    // Ordered completion metadata for the compute/drain split. Push follows
    // launch; pop follows the externally accepted GEMM completion.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gemm_meta_head_r <= 1'b0;
            gemm_meta_tail_r <= 1'b0;
            gemm_meta_count_r <= 2'd0;
            gemm_meta_rd_r[0] <= {BANKS{1'b0}};
            gemm_meta_rd_r[1] <= {BANKS{1'b0}};
            gemm_meta_wr_r[0] <= {BANKS{1'b0}};
            gemm_meta_wr_r[1] <= {BANKS{1'b0}};
            gemm_meta_rd_regions_r[0] <= {REGION_COUNT{1'b0}};
            gemm_meta_rd_regions_r[1] <= {REGION_COUNT{1'b0}};
            gemm_meta_wr_regions_r[0] <= {REGION_COUNT{1'b0}};
            gemm_meta_wr_regions_r[1] <= {REGION_COUNT{1'b0}};
            gemm_meta_rd_live_r[0] <= 1'b0;
            gemm_meta_rd_live_r[1] <= 1'b0;
            gemm_meta_release_head_r <= 1'b0;
            gemm_meta_shadow_r[0] <= 1'b0;
            gemm_meta_shadow_r[1] <= 1'b0;
            gemm_meta_accumulate_r[0] <= 1'b0;
            gemm_meta_accumulate_r[1] <= 1'b0;
            gemm_meta_slot_r[0] <= 2'd0;
            gemm_meta_slot_r[1] <= 2'd0;
        end else begin
            case ({gemm_start_fire_w,s2_gemm_complete_fire_w})
                2'b10: gemm_meta_count_r <= gemm_meta_count_r + 1'b1;
                2'b01: gemm_meta_count_r <= gemm_meta_count_r - 1'b1;
                default: gemm_meta_count_r <= gemm_meta_count_r;
            endcase
            if (gemm_start_fire_w) begin
                gemm_meta_rd_r[gemm_meta_tail_r] <=
                    (s2_gemm_head_shadow_w ? {BANKS{1'b0}} :
                     bank_bit(gemmq_out_data_w[51:49])) |
                    bank_bit(gemmq_out_data_w[48:46]) |
                    (gemm_head_accumulate_w ? bank_bit(gemmq_out_data_w[45:43]) : {BANKS{1'b0}});
                gemm_meta_wr_r[gemm_meta_tail_r] <= bank_bit(gemmq_out_data_w[45:43]);
                gemm_meta_rd_regions_r[gemm_meta_tail_r] <= gemmq_head_rd_regions_w;
                gemm_meta_wr_regions_r[gemm_meta_tail_r] <= gemmq_head_wr_regions_w;
                gemm_meta_rd_live_r[gemm_meta_tail_r] <= 1'b1;
                gemm_meta_shadow_r[gemm_meta_tail_r] <= s2_gemm_head_shadow_w;
                gemm_meta_accumulate_r[gemm_meta_tail_r] <= gemm_head_accumulate_w;
                gemm_meta_slot_r[gemm_meta_tail_r] <= s2_gemm_head_slot_w;
                gemm_meta_tail_r <= ~gemm_meta_tail_r;
            end
            if (gemm_compute_done_w) begin
                gemm_meta_rd_live_r[gemm_meta_release_head_r] <= 1'b0;
                gemm_meta_release_head_r <= ~gemm_meta_release_head_r;
            end
            if (s2_gemm_complete_fire_w)
                gemm_meta_head_r <= ~gemm_meta_head_r;
`ifndef SYNTHESIS
            if (gemm_compute_done_w && !gemm_meta_release_rd_live_w)
                $fatal(1,"GEMM source ownership released twice or without metadata");
            if (gemm_start_fire_w && !s2_gemm_complete_fire_w && (gemm_meta_count_r == 2))
                $fatal(1,"GEMM completion metadata FIFO overflow");
            if (s2_gemm_complete_fire_w && !gemm_start_fire_w && (gemm_meta_count_r == 0))
                $fatal(1,"GEMM completion metadata FIFO underflow");
`endif
        end
    end
    wire [BANKS-1:0] complete_rd_mask_w = sel_load_w ? load_active_rd_r :
                                          sel_gemm_w ? (gemm_meta_head_rd_live_w ? gemm_meta_head_rd_w :
                                              (gemm_meta_head_accumulate_w ? gemm_meta_head_wr_w : {BANKS{1'b0}})) :
                                          sel_gemm_queue_reject_w ? gemmq_head_rd_mask_w :
                                          sel_im2col_queue_reject_w ? im2colq_head_rd_mask_w :
                                          sel_post_queue_reject_w ? postq_head_rd_mask_w :
                                          sel_im2col_w ? im2col_active_rd_r :
                                          sel_requant_w ? requant_active_rd_r :
                                          sel_tensor_w ? tensor_active_rd_r :
                                          sel_route_w ? route_active_rd_r :
                                          sel_upsample_w ? upsample_active_rd_r :
                                          sel_pool_w ? pool_active_rd_r :
                                          sel_post_w ? post_active_rd_r :
                                          sel_store_w ? store_active_rd_r : 0;
    wire [BANKS-1:0] complete_wr_mask_w = sel_load_w ? load_active_wr_r :
                                          sel_gemm_w ? gemm_meta_head_wr_w :
                                          sel_gemm_queue_reject_w ? gemmq_head_wr_mask_w :
                                          sel_im2col_queue_reject_w ? im2colq_head_wr_mask_w :
                                          sel_post_queue_reject_w ? postq_head_wr_mask_w :
                                          sel_im2col_w ? im2col_active_wr_r :
                                          sel_requant_w ? requant_active_wr_r :
                                          sel_tensor_w ? tensor_active_wr_r :
                                          sel_route_w ? route_active_wr_r :
                                          sel_upsample_w ? upsample_active_wr_r :
                                          sel_pool_w ? pool_active_wr_r :
                                          sel_post_w ? post_active_wr_r :
                                          sel_store_w ? store_active_wr_r : 0;
    wire [REGION_COUNT-1:0] complete_rd_regions_w =
                                          sel_load_w ? load_active_rd_regions_r :
                                          sel_gemm_w ? (gemm_meta_head_rd_live_w ? gemm_meta_head_rd_regions_w :
                                              (gemm_meta_head_accumulate_w ? gemm_meta_head_wr_regions_w : {REGION_COUNT{1'b0}})) :
                                          sel_gemm_queue_reject_w ? gemmq_head_rd_regions_w :
                                          sel_im2col_queue_reject_w ? im2colq_head_rd_regions_w :
                                          sel_post_queue_reject_w ? postq_head_rd_regions_w :
                                          sel_im2col_w ? im2col_active_rd_regions_r :
                                          sel_requant_w ? requant_active_rd_regions_r :
                                          sel_tensor_w ? tensor_active_rd_regions_r :
                                          sel_route_w ? route_active_rd_regions_r :
                                          sel_upsample_w ? upsample_active_rd_regions_r :
                                          sel_pool_w ? pool_active_rd_regions_r :
                                          sel_post_w ? post_active_rd_regions_r :
                                          sel_store_w ? store_active_rd_regions_r : {REGION_COUNT{1'b0}};
    wire [REGION_COUNT-1:0] complete_wr_regions_w =
                                          sel_load_w ? load_active_wr_regions_r :
                                          sel_gemm_w ? gemm_meta_head_wr_regions_w :
                                          sel_gemm_queue_reject_w ? gemmq_head_wr_regions_w :
                                          sel_im2col_queue_reject_w ? im2colq_head_wr_regions_w :
                                          sel_post_queue_reject_w ? postq_head_wr_regions_w :
                                          sel_im2col_w ? im2col_active_wr_regions_r :
                                          sel_requant_w ? requant_active_wr_regions_r :
                                          sel_tensor_w ? tensor_active_wr_regions_r :
                                          sel_route_w ? route_active_wr_regions_r :
                                          sel_upsample_w ? upsample_active_wr_regions_r :
                                          sel_pool_w ? pool_active_wr_regions_r :
                                          sel_post_w ? post_active_wr_regions_r :
                                          sel_store_w ? store_active_wr_regions_r : {REGION_COUNT{1'b0}};
    wire engine_complete_fire_w = completion_in_fire_w && !sel_reject_w && !sel_ext_w;

    integer bank_error_i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bank_error_r <= {BANKS{1'b0}};
        end else begin
            if (engine_complete_fire_w) begin
                for (bank_error_i=0; bank_error_i<BANKS; bank_error_i=bank_error_i+1) begin
                    if (complete_wr_mask_w[bank_error_i])
                        bank_error_r[bank_error_i] <= (selected_status_w != 2'd0);
                end
            end
            // A failed preprocess producer still owns its reservation on the
            // completion edge and therefore poisons the same resident bank.
            if (completion_in_fire_w && sel_ext_w && ext_bank_reserve_valid_w)
                bank_error_r[ext_bank_reserve_bank_i] <= (selected_status_w != 2'd0);
        end
    end

    bbl_bank_scoreboard_masked #(.BANKS(REGION_COUNT),.MAX_READERS(CMD_DEPTH+10*LOCAL_DEPTH)) u_scoreboard (
        .clk(clk),.rst_n(rst_n),.query_valid_i(validated_valid_r && !validated_illegal_r && !dependency_error_w),
        .query_rd_mask_i(s2_effective_rd_regions_w),.query_wr_mask_i(s2_effective_wr_regions_w),
        .query_hazard_o(scoreboard_internal_hazard_w),.alloc_valid_i(enqueue_fire_w),
        .alloc_rd_mask_i(s2_effective_rd_regions_w),.alloc_wr_mask_i(s2_effective_wr_regions_w),
        .complete_valid_i(engine_complete_fire_w),.complete_rd_mask_i(complete_rd_regions_w),
        .complete_wr_mask_i(complete_wr_regions_w),
        .early_rd_complete_valid_i(gemm_early_rd_release_w),
        .early_rd_complete_mask_i(gemm_meta_release_rd_regions_w),
        .rd_busy_mask_o(region_rd_busy_internal_w),
        .wr_busy_mask_o(region_wr_busy_internal_w));

    generate
        genvar busy_bank_g;
        for (busy_bank_g=0; busy_bank_g<BANKS; busy_bank_g=busy_bank_g+1) begin : G_REGION_TO_BANK_BUSY
            assign bank_rd_busy_internal_w[busy_bank_g] =
                |region_rd_busy_internal_w[busy_bank_g*REGIONS_PER_BANK +: REGIONS_PER_BANK];
            assign bank_wr_busy_internal_w[busy_bank_g] =
                |region_wr_busy_internal_w[busy_bank_g*REGIONS_PER_BANK +: REGIONS_PER_BANK];
        end
    endgenerate
    assign bank_rd_busy_o = bank_rd_busy_internal_w;
    assign bank_wr_busy_o = bank_wr_busy_internal_w | ext_reserved_bank_mask_w;
    assign bank_wr_busy_internal_o = bank_wr_busy_internal_w;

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

// SX08: the logical array is 2W1R, but each physical byte bank is only1W1R.
// A pending commit represents the preceding logical edge. Its bypass produces
// old-data to this edge's consumer; current inputs never bypass to the read.
// Do not reset pending enables or ownership: reset must not undo accepted writes.
module bbl_bias_cache_safe_bram(
 input wire clk,input wire rst_n,
 input wire bias_load_cache_fire_w,input wire[3:0]load_spad_row_w,input wire load_spad_half_w,
 input wire[63:0]load_spad_data_w,input wire[7:0]load_spad_strb_w,
 input wire bias_local_cache_valid_d1_r,input wire[3:0]bias_local_cache_row_d1_r,
 input wire[127:0]bias_local_cache_data_d1_r,input wire[15:0]bias_local_cache_strb_d1_r,
 input wire[3:0]rdq_head_bias_row_w,output wire[127:0]requant_bias_cache_data_d1_r);
 reg dma_pending_r=1'b0,local_pending_r=1'b0;
 reg[3:0]dma_row_r,local_row_r;reg dma_half_r;
 reg[63:0]dma_data_r;reg[127:0]local_data_r;
 reg[7:0]dma_strb_r;reg[15:0]local_strb_r;
 reg response_reset_r;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)response_reset_r<=1'b1;else response_reset_r<=1'b0;
 end
 always @(posedge clk)begin
  dma_pending_r<=rst_n&&bias_load_cache_fire_w;
  local_pending_r<=rst_n&&bias_local_cache_valid_d1_r;
  dma_row_r<=load_spad_row_w;dma_half_r<=load_spad_half_w;
  dma_data_r<=load_spad_data_w;dma_strb_r<=load_spad_strb_w;
  local_row_r<=bias_local_cache_row_d1_r;
  local_data_r<=bias_local_cache_data_d1_r;local_strb_r<=bias_local_cache_strb_d1_r;
 end
 genvar b;
 generate for(b=0;b<16;b=b+1)begin:g_byte
  reg owner_r[0:15];reg owner_q;
  wire dma_accept=rst_n&&bias_load_cache_fire_w&&(load_spad_half_w==(b/8))&&load_spad_strb_w[b%8];
  wire local_accept=rst_n&&bias_local_cache_valid_d1_r&&bias_local_cache_strb_d1_r[b];
  always @(posedge clk)begin
   if(dma_accept)owner_r[load_spad_row_w]<=1'b0;
   if(local_accept)owner_r[bias_local_cache_row_d1_r]<=1'b1;
   owner_q<=owner_r[rdq_head_bias_row_w];
  end
  wire dma_we=dma_pending_r&&(dma_half_r==(b/8))&&dma_strb_r[b%8];
  wire local_we=local_pending_r&&local_strb_r[b];
  wire[7:0]dma_q,local_q;
  bbl_bias_byte_sdp u_dma(clk,dma_we,dma_row_r,dma_data_r[(b%8)*8+:8],rdq_head_bias_row_w,dma_q);
  bbl_bias_byte_sdp u_local(clk,local_we,local_row_r,local_data_r[b*8+:8],rdq_head_bias_row_w,local_q);
  assign requant_bias_cache_data_d1_r[b*8+:8]=response_reset_r?8'b0:(owner_q?local_q:dma_q);
 end endgenerate
endmodule
module bbl_bias_byte_sdp(input wire clk,input wire we_i,input wire[3:0]waddr_i,
 input wire[7:0]wdata_i,input wire[3:0]raddr_i,output wire[7:0]rdata_o);
 (* syn_ramstyle="block_ram" *) reg[7:0]mem[0:15];
 reg[7:0]ram_q,forward_data_r;reg forward_r;
 wire collision=we_i&&(waddr_i==raddr_i);
 always @(posedge clk)begin
  if(we_i)mem[waddr_i]<=wdata_i;
  if(!collision)ram_q<=mem[raddr_i];
  forward_r<=collision;
  forward_data_r<=wdata_i;
 end
 assign rdata_o=forward_r?forward_data_r:ram_q;
endmodule
