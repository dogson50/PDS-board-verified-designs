`timescale 1ns/1ps

// Layer-level convolution microsequencer for Buckyball-Lite.
//
// SCHEDULE_LEVEL=0: legacy output-group -> tile -> input-group ordering.
// SCHEDULE_LEVEL=1: A/im2col panel reuse across up to four output groups.
// SCHEDULE_LEVEL=2: S52 two-tile resident-A schedule. Two private lowered-A
//   panels feed every output group while each B panel is loaded once and reused
//   by both tiles. Tile0 accumulates in bank3, tile1 in bank5, and later K
//   groups use bank4 as a transient followed by an in-place ADD32.
module bbl_layer_microsequencer #(
    parameter integer NONBLOCKING = 0,
    parameter integer REQUANT_CONFIG_ENABLE = 0,
    parameter integer SCHEDULE_LEVEL = 0,
    parameter integer K_PANEL_AGGREGATE = 0,
    parameter integer TILE_POINTS = 16,
    parameter integer A_REUSE_OGS = 4,
    parameter [7:0] TAG_RESET = 8'h10,
    parameter [7:0] RESERVED_TAG = 8'hEE
) (
    input  wire         clk,
    input  wire         rst_n,

    input  wire         layer_valid_i,
    output wire         layer_ready_o,
    input  wire [7:0]   layer_id_i,
    input  wire [31:0]  input_addr_i,
    input  wire [31:0]  weight_addr_i,
    input  wire [31:0]  bias_addr_i,
    input  wire [31:0]  output_addr_i,
    input  wire [15:0]  out_h_i,
    input  wire [15:0]  out_w_i,
    input  wire [15:0]  in_channels_i,
    input  wire [15:0]  out_channels_i,
    input  wire [3:0]   kernel_i,
    input  wire [3:0]   stride_i,
    input  wire         activation_i,
    input  wire         quant_enable_i,
    input  wire [4:0]   quant_shift_i,
    input  wire [7:0]   quant_zero_point_i,
    input  wire [7:0]   quant_clamp_min_i,
    input  wire [7:0]   quant_clamp_max_i,
    input  wire         quant_relu_i,

    output wire         cmd_valid_o,
    input  wire         cmd_ready_i,
    output wire [127:0] cmd_desc_o,
    output wire [8:0]   cmd_panel_k_o,
    output wire cmd_weight_reuse_o,

    input  wire         completion_valid_i,
    output wire         completion_ready_o,
    input  wire [7:0]   completion_tag_i,
    input  wire [1:0]   completion_status_i,

    output wire         layer_done_valid_o,
    input  wire         layer_done_ready_i,
    output wire [7:0]   layer_done_id_o,
    output wire [1:0]   layer_done_status_o,
    output wire         busy_o,
    output wire [31:0]  issued_count_o,
    output wire [31:0]  completed_count_o
);
    localparam [3:0] OP_GEMM   = 4'h1;
    localparam [3:0] OP_LOAD   = 4'h2;
    localparam [3:0] OP_POST   = 4'h3;
    localparam [3:0] OP_STORE  = 4'h4;
    localparam [3:0] OP_IM2COL = 4'h5;
    localparam [3:0] OP_REQUANT= 4'h6;
    localparam [3:0] OP_TENSOR = 4'h7;

    localparam [4:0] ST_IDLE       = 5'd0;
    localparam [4:0] ST_BIAS       = 5'd1;
    localparam [4:0] ST_LOAD_A     = 5'd2;
    localparam [4:0] ST_IM2COL     = 5'd3;
    localparam [4:0] ST_LOAD_B     = 5'd4;
    localparam [4:0] ST_GEMM       = 5'd5;
    localparam [4:0] ST_ADD        = 5'd6;
    localparam [4:0] ST_REQUANT    = 5'd7;
    localparam [4:0] ST_ACT        = 5'd8;
    localparam [4:0] ST_STORE      = 5'd9;
    localparam [4:0] ST_WAIT_ONE   = 5'd10;
    localparam [4:0] ST_WAIT_DRAIN = 5'd11;
    localparam [4:0] ST_DONE       = 5'd12;
    // Prefetch the next tile (level1) or next tile-pair's tile0 (level2)
    // A payload before post/store. IM2COL remains after STORE so the command
    // window gains useful overlap without injecting an entire future batch.
    localparam [4:0] ST_PREFETCH_A      = 5'd13;
    localparam [4:0] ST_WAIT_BATCH      = 5'd14;
    // S86: submit post first, then lower the prefetched next-pair tile0.
    // This preserves the old pair's GEMM/REQUANT overlap before IM2COL claims
    // the second scratchpad read port.
    localparam [4:0] ST_PREFETCH_IM2COL = 5'd15;
    localparam [4:0] ST_PREFETCH_CALC0  = 5'd16;
    localparam [4:0] ST_PREFETCH_CALC1  = 5'd17;
    localparam [4:0] ST_PREFETCH_CALC2  = 5'd18;
    localparam [4:0] ST_PREFETCH_CALC3  = 5'd19;

    reg [4:0] state_r, resume_state_r;
    reg packed_mode_r;
    reg packed_first_b_segment_r;
    reg packed_reuse_a_r;
    reg [4:0] pack_group_r, packed_igs_r;
    reg [8:0] packed_k_r;
    reg [7:0] layer_id_r;
    reg [31:0] input_addr_r, weight_addr_r, bias_addr_r, output_addr_r;
    reg [15:0] out_h_r, out_w_r, cin_r, cout_r;
    reg [3:0] kernel_r, stride_r;
    reg activation_r;
    reg [4:0] quant_shift_r;
    reg [7:0] quant_zero_point_r,quant_clamp_min_r,quant_clamp_max_r;
    reg quant_relu_r;
    wire quant_config_w = REQUANT_CONFIG_ENABLE != 0 && quant_enable_i;

    reg [31:0] tiles_r;
    reg [15:0] ogs_r, igs_r;
    // At level0 og_r is one output group. At level1 it is a four-group block base.
    reg [15:0] og_r, ig_r;
    reg [2:0] og_slot_r;
    reg [31:0] tile_r, tiles_remaining_r;
    reg        tile_sel_r;
    reg        prefetch_im2col_pending_r;
    // S90 wavefront: after next-pair tile0 is queued, insert tile1 LOAD/IM2COL
    // behind the first old-pair STORE so both private A panels are resident by
    // the time old postprocessing retires.
    reg        prefetch_tile1_pending_r;
    reg        prefetch_pair_complete_r;
    reg        prefetch_b_pending_r;
    reg        prefetch_b_complete_r;
    reg [31:0] prefetch_a_addr_r;
    reg [15:0] prefetch_a_bytes_r;
    reg [2:0]  prefetch_a_bank_r;
    reg [31:0] first_patch_bytes_r;
    reg [31:0] prefetch_calc_tile_r;
    reg [31:0] prefetch_calc_group_r;
    reg [31:0] prefetch_calc_offset_r;
    reg [2:0]  prefetch_calc_bank_r;
    // S25: the A-panel command address is a registered frontend value.
    // The previous implementation rebuilt tile*IG*patch_bytes in the
    // descriptor combinational path.  Keep the architectural address
    // identical, but prepare it one command earlier at the scheduling
    // boundary.
    reg [31:0] a_addr_cmd_r;
    reg [2:0] a_prepare_r;
    reg [31:0] a_group_r, a_offset_r;
    // S97: materialize the complete per-input-group geometry across the existing
    // LOAD_A prepare window.  The former descriptor cone sent ig_r through the
    // last-group compare and a DSP multiply before the raw-command FIFO.  Keep
    // the layer constants, full/last candidates, selector, and issued values as
    // explicit boundaries so no command field can reconstruct that path.
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] patch_area_r, kernel_sq_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg        a_last_group_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] a_full_patch_bytes_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] a_last_patch_bytes_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] a_full_kval_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] a_last_kval_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] a_patch_bytes_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] a_icvalid_r, a_kval_r;
    (* KEEP = "TRUE", DONT_TOUCH = "TRUE" *) reg [15:0] first_icvalid_r, first_kval_r;
    // S74: keep the STORE address on registered incremental group state.
    // The former descriptor path rebuilt actual_og*tiles combinationally,
    // placing a DSP and a wide carry chain between og_r and the raw FIFO.
    // Postprocessing already provides a ST_REQUANT register boundary, so
    // prepare the exact STORE address there without adding command cycles.
    reg [31:0] out_group_stride_r;
    reg [31:0] out_block_base_addr_r;
    reg [31:0] out_group_base_addr_r;
    reg [31:0] out_addr_cmd_r;
    reg [2:0] acc_bank_r;
    reg [7:0] tag_r;
    reg [7:0] wait_tag_r;
    reg [31:0] issued_r, completed_r;
    reg [1:0] status_r;

    // Reject unsupported shapes rather than silently floor-dividing tiles or
    // aliasing the fixed 0x20000 output-group weight panel stride (32 IGs).
    wire [15:0] launch_patch_dim_w = (16'd3 * stride_i) + kernel_i;
    wire [15:0] launch_ic_w = (in_channels_i < 16) ? in_channels_i : 16'd16;
    wire [31:0] launch_k_w = kernel_i * kernel_i * launch_ic_w;
    wire launch_shape_ok_w = out_h_i != 0 && out_w_i != 0 &&
        out_h_i[1:0] == 0 && out_w_i[1:0] == 0 &&
        in_channels_i != 0 && in_channels_i <= 512 &&
        out_channels_i != 0 && out_channels_i <= 4096 &&
        kernel_i != 0 && stride_i != 0 && stride_i <= 2 &&
        launch_patch_dim_w <= 9 && launch_k_w <= 256 &&
        input_addr_i[2:0] == 0 && weight_addr_i[2:0] == 0 &&
        bias_addr_i[2:0] == 0 && output_addr_i[2:0] == 0 &&
        (!quant_config_w || $signed(quant_clamp_min_i) <= $signed(quant_clamp_max_i));

    wire launch_packed_w = K_PANEL_AGGREGATE != 0 && SCHEDULE_LEVEL >= 2 &&
        TILE_POINTS == 16 && A_REUSE_OGS <= 4 && kernel_i == 1 && stride_i == 1 &&
        in_channels_i[3:0] == 0 && out_channels_i[3:0] == 0;
    wire [15:0] packed_remaining_igs_w = igs_r - ig_r;
    wire [4:0] packed_igs_pre_w = packed_remaining_igs_w >= 16 ? 5'd16 : packed_remaining_igs_w[4:0];
    wire packed_og_inner_w = packed_mode_r && igs_r <= 16 && ogs_r > A_REUSE_OGS;
    wire pack_group_last_w = pack_group_r + 5'd1 == packed_igs_r;
    wire [15:0] command_ig_w = packed_mode_r ? ig_r + pack_group_r : ig_r;
    wire [2:0] packed_a_bank_w = tile_sel_r ? 3'd0 : 3'd1;
    wire [7:0] packed_row_w = {pack_group_r[3:0],4'b0};
    wire optimized_w = (SCHEDULE_LEVEL != 0);
    wire tile_pair_w = (SCHEDULE_LEVEL >= 2);
    wire [15:0] actual_og_w = optimized_w ? (og_r + og_slot_r) : og_r;
    wire [15:0] og_remaining_w = ogs_r - og_r;
    wire [2:0] block_ogs_w = !optimized_w ? 3'd1 :
        (og_remaining_w >= A_REUSE_OGS) ? A_REUSE_OGS[2:0] : og_remaining_w[2:0];
    wire [15:0] nvalid_w = (actual_og_w + 16'd1 == ogs_r) ?
        (cout_r - (actual_og_w << 4)) : 16'd16;
    wire current_last_ig_w = (command_ig_w + 16'd1 == igs_r);
    wire [15:0] icvalid_w = current_last_ig_w ?
        (cin_r - (ig_r << 4)) : 16'd16;
    wire [15:0] patch_w_w = (16'd3 * stride_r) + kernel_r;
    wire [15:0] patch_h_w = patch_w_w;
    wire [31:0] patch_bytes_w = patch_w_w * patch_h_w * icvalid_w;
    wire [15:0] kval_w = kernel_r * kernel_r * icvalid_w;
    wire [31:0] active_tile_w = tile_r + ((tile_pair_w && tile_sel_r) ? 32'd1 : 32'd0);
    // S91: tile termination is represented by a registered countdown.  The
    // former tile_r + span < tiles_r predicates synthesized as cascaded
    // 32-bit add/compare chains in state, tile_sel and ig clock-enable cones.
    // These constant-threshold tests are shallow LUT reductions instead.
    wire tiles_more_than_one_w = |tiles_remaining_r[31:1];
    wire tiles_more_than_two_w = (|tiles_remaining_r[31:2]) ||
                                 (&tiles_remaining_r[1:0]);
    wire tiles_more_than_three_w = |tiles_remaining_r[31:2];
    wire tile1_valid_w = tile_pair_w && tiles_more_than_one_w;
    wire current_group_odd_w = ((active_tile_w[0] & igs_r[0]) ^ ig_r[0]);
    // S61: bank4 became free after native drain accumulation removed the
    // transient partial matrix.  Ping-pong the raw patch between bank0/bank4
    // so the next LOAD_A can run while IM2COL still reads the current patch.
    wire [2:0] raw_a_bank_w = (optimized_w &&
                               (tile_pair_w ? tile_sel_r : current_group_odd_w)) ?
                               3'd4 : 3'd0;
    // S71: level2 advances by a complete resident tile pair. Only tile0 of
    // the next pair is prefetched here; bank0 is dead after the current pair's
    // final IM2COL and is disjoint from the postprocess banks.
    wire [31:0] current_pair_span_w = (tile_pair_w && tile1_valid_w) ? 32'd2 : 32'd1;
    wire [31:0] prefetch_tile_w = tile_r + current_pair_span_w;
    wire        next_pair_valid_w = tile_pair_w ?
        tiles_more_than_two_w : tiles_more_than_one_w;
    wire        next_pair_tile1_valid_w = tile_pair_w &&
        tiles_more_than_three_w;
    wire [2:0] next_raw_a_bank_w = tile_pair_w ? 3'd0 :
        ((optimized_w && (prefetch_tile_w[0] & igs_r[0])) ? 3'd4 : 3'd0);
    // Only two channel geometries exist in one layer: a full 16-channel
    // group and the final residual group.  Compute both from registered layer
    // constants, then let a registered one-bit selector choose between them.
    wire [15:0] last_icvalid_layer_w = (cin_r[3:0] == 4'd0) ?
        16'd16 : {12'd0,cin_r[3:0]};
    wire [15:0] full_patch_bytes_pre_w = patch_area_r << 4;
    wire [31:0] last_patch_bytes_pre_w = patch_area_r * last_icvalid_layer_w;
    wire [15:0] full_kval_pre_w = kernel_sq_r << 4;
    wire [31:0] last_kval_pre_w = kernel_sq_r * last_icvalid_layer_w;
    wire [15:0] prepared_patch_bytes_w = a_last_group_r ?
        a_last_patch_bytes_r : a_full_patch_bytes_r;
    wire [15:0] prepared_icvalid_w = a_last_group_r ?
        last_icvalid_layer_w : 16'd16;
    wire [15:0] prepared_kval_w = a_last_group_r ?
        a_last_kval_r : a_full_kval_r;
    // The prefetched tile0 raw image in bank0 is dead once its IM2COL descriptor
    // ahead of this detour retires. Reusing bank0 avoids bank4, which remains the
    // live REQUANT destination during old-pair postprocessing.
    wire [2:0] prefetch_raw_a_bank_w = prefetch_tile1_pending_r ? 3'd0 : next_raw_a_bank_w;
    // S25 command-address candidates.  They are only used to load the
    // registered A address after a scheduling decision; they are not on the
    // command descriptor output path.
    wire [31:0] tile1_load_a_addr_w =
        input_addr_r + (((tile_r + 1'b1) * igs_r) + ig_r) * patch_bytes_w;
    wire [15:0] next_ig_w = ig_r + 16'd1;
    wire [15:0] next_icvalid_w = (next_ig_w + 16'd1 == igs_r) ?
        (cin_r - (next_ig_w << 4)) : 16'd16;
    wire [31:0] next_patch_bytes_w = patch_w_w * patch_h_w * next_icvalid_w;
    wire [31:0] next_ig_load_a_addr_w =
        input_addr_r + ((tile_r * igs_r) + next_ig_w) * next_patch_bytes_w;
    wire [31:0] next_tile_load_a_addr_w =
        input_addr_r + ((tile_r + current_pair_span_w) * igs_r) *
        first_patch_bytes_r;
    wire [31:0] next_tile1_load_a_addr_w =
        input_addr_r + ((tile_r + current_pair_span_w + 1'b1) * igs_r) *
        first_patch_bytes_r;
    wire [31:0] b_addr_w = weight_addr_r + (actual_og_w * 32'h0002_0000) +
                           (command_ig_w * 32'd4096);
    wire [31:0] prefetch_b_addr_w = weight_addr_r + (og_r * 32'h0002_0000);
    wire [31:0] bias_addr_w = bias_addr_r + (actual_og_w << 6);
    wire [7:0] c_slot_base_w = {og_slot_r,6'b0}; // slot * 64 rows
    wire [7:0] bias_slot_base_w = {3'b0,og_slot_r,2'b0}; // slot * 4 rows
    // S50: level-1 scheduling double-buffers weight panels across bank2 and
    // bank7.  Bank7 is otherwise idle throughout the GEMM block and is not
    // needed as the requant destination until all input/output-group GEMMs for
    // this tile have been issued.  Alternating banks removes the repeated
    // LOAD(B)->GEMM(B)->LOAD(B) WAR serialization without changing commands,
    // bytes, arithmetic work, or architectural outputs.
    wire [2:0] b_bank_w = (optimized_w && og_slot_r[0]) ? 3'd7 : 3'd2;
    wire [2:0] pair_acc_bank_w = tile_sel_r ? 3'd5 : 3'd3;
    // S59: once IM2COL has filled the private A-shadow slots, bank0's source
    // patch is dead for the current input group. Reuse it as tile1's transient
    // partial while tile0 continues to use bank4. Distinct partial banks allow
    // the two GEMMs to be queued back-to-back before their ADD32 reductions.
    // The scoreboard delays the following input-group LOAD_A until tile1 ADD32
    // has released bank0, so no live value is overwritten.
    wire [2:0] pair_partial_bank_w = tile_sel_r ? 3'd0 : 3'd4;
    wire [2:0] partial_bank_w = tile_pair_w ?
        ((ig_r == 0) ? pair_acc_bank_w : pair_partial_bank_w) :
        !optimized_w ?
        ((ig_r == 0) ? 3'd3 : (acc_bank_r == 3'd3) ? 3'd4 : 3'd3) :
        ((ig_r == 0) ? 3'd3 : 3'd4);
    wire [2:0] sum_bank_w = tile_pair_w ? pair_acc_bank_w :
        !optimized_w ?
        ((acc_bank_r == 3'd3) ? 3'd5 : (acc_bank_r == 3'd4) ? 3'd5 : 3'd4) :
        ((acc_bank_r == 3'd3) ? 3'd5 : 3'd3);
    wire [2:0] accum_bank_w = tile_pair_w ? pair_acc_bank_w : acc_bank_r;
    // S60: later input groups accumulate directly while the P4 result is
    // drained.  The accumulator remains in one region; bank4/bank0 no longer
    // hold transient partial matrices and no standalone ADD32 is required.
    wire native_accum_w = (ig_r != 0);
    wire [2:0] gemm_dst_bank_w = native_accum_w ? accum_bank_w : partial_bank_w;

    function automatic [7:0] tag_inc;
        input [7:0] value;
        reg [7:0] t;
        begin
            t = value + 8'd1;
            if (t == RESERVED_TAG) t = t + 8'd1;
            tag_inc = t;
        end
    endfunction

    function automatic [127:0] desc_load;
        input [7:0] tag; input [2:0] dst; input [7:0] dst_base;
        input [31:0] addr; input [15:0] count;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_LOAD; d[123:116]=tag; d[109:107]=dst;
            d[90:83]=dst_base; d[63:32]=addr; d[31:16]=count; desc_load=d; end
    endfunction
    function automatic [127:0] desc_store;
        input [7:0] tag; input [2:0] src; input [7:0] src_base;
        input [31:0] addr; input [15:0] count;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_STORE; d[123:116]=tag; d[115:113]=src;
            d[106:99]=src_base; d[63:32]=addr; d[31:16]=count; desc_store=d; end
    endfunction
    function automatic [127:0] desc_im2col;
        input [7:0] tag; input [2:0] src,dst; input [7:0] src_base,dst_base;
        input [7:0] ih,iw,ic; input [3:0] kh,kw,sh,sw;
        input [4:0] points; input [7:0] outw;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_IM2COL; d[123:116]=tag;
            d[115:113]=src; d[109:107]=dst; d[106:99]=src_base; d[90:83]=dst_base;
            d[82:75]=ih; d[74:67]=iw; d[66:59]=ic; d[58:55]=kh; d[54:51]=kw;
            d[50:47]=sh; d[46:43]=sw; d[18:14]=points; d[13:6]=outw;
            d[5:1]=outw[4:0];
            // A full 16-channel input group occupies exactly one 128-bit row
            // per pixel in both the compact loader image and PIXEL16 view.
            // Advertise that equivalence so S1e can gather channels 1..15
            // from the lane caches in one cycle after channel 0 fills them.
            d[0]=(ic == 8'd16); desc_im2col=d; end
    endfunction
    function automatic [127:0] desc_gemm;
        input [7:0] tag; input [2:0] s0,s1,dst;
        input [7:0] s0_base,s1_base,dst_base; input [4:0] m,n; input [8:0] k;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_GEMM; d[123:116]=tag;
            d[115:113]=s0; d[112:110]=s1; d[109:107]=dst;
            d[106:99]=s0_base; d[98:91]=s1_base; d[90:83]=dst_base;
            d[82:78]=m; d[77:73]=n; d[72:64]=k; desc_gemm=d; end
    endfunction
    function automatic [127:0] desc_add32;
        input [7:0] tag; input [2:0] s0,s1,dst;
        input [7:0] s0_base,s1_base,dst_base; input [8:0] rows;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_POST; d[123:116]=tag;
            d[115:113]=s0; d[112:110]=s1; d[109:107]=dst;
            d[106:99]=s0_base; d[98:91]=s1_base; d[90:83]=dst_base;
            d[24:16]=rows; d[1:0]=2'd2; desc_add32=d; end
    endfunction
    function automatic [127:0] desc_requant;
        input [7:0] tag; input [2:0] src,bias,dst;
        input [7:0] src_base,bias_base,dst_base; input [4:0] m,n;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_REQUANT; d[123:116]=tag;
            d[115:113]=src; d[112:110]=bias; d[109:107]=dst;
            d[106:99]=src_base; d[98:91]=bias_base; d[90:83]=dst_base;
            d[82:78]=m; d[77:73]=n; d[72:68]=quant_shift_r; d[67:60]=quant_zero_point_r;
            d[59:52]=quant_clamp_min_r; d[51:44]=quant_clamp_max_r;
            d[43]=quant_relu_r; d[42]=1'b1; desc_requant=d; end
    endfunction
    function automatic [127:0] desc_hswish;
        input [7:0] tag; input [2:0] src,dst;
        input [7:0] src_base,dst_base; input [8:0] rows;
        reg [127:0] d;
        begin d=0; d[127:124]=OP_TENSOR; d[123:116]=tag;
            d[115:113]=src; d[109:107]=dst; d[106:99]=src_base; d[90:83]=dst_base;
            d[82:74]=rows; d[73:72]=2'd3; d[66:59]=8'd1; d[58]=1'b1;
            desc_hswish=d; end
    endfunction

    wire [7:0] c_desc_base_w = optimized_w ? c_slot_base_w : 8'd0;
    wire [7:0] bias_desc_base_w = optimized_w ? bias_slot_base_w : 8'd0;
    reg [127:0] cmd_desc_r;
    reg cmd_valid_r;
    always @* begin
        cmd_valid_r = 1'b0;
        cmd_desc_r = 128'd0;
        case (state_r)
            ST_BIAS: begin cmd_valid_r=1'b1; cmd_desc_r=desc_load(tag_r,3'd6,bias_desc_base_w,bias_addr_w,16'd64); end
            ST_LOAD_A: begin cmd_valid_r=(a_prepare_r==3); cmd_desc_r=desc_load(tag_r,raw_a_bank_w,8'd0,a_addr_cmd_r,a_patch_bytes_r); end
            ST_IM2COL: begin cmd_valid_r=1'b1; cmd_desc_r=desc_im2col(tag_r,raw_a_bank_w,packed_mode_r?packed_a_bank_w:3'd1,8'd0,packed_mode_r?packed_row_w:8'd0,patch_h_w[7:0],patch_w_w[7:0],a_icvalid_r[7:0],kernel_r,kernel_r,stride_r,stride_r,TILE_POINTS[4:0],8'd4); end
            ST_PREFETCH_A: begin cmd_valid_r=1'b1; cmd_desc_r=desc_load(tag_r,prefetch_a_bank_r,8'd0,prefetch_a_addr_r,prefetch_a_bytes_r); end
            ST_PREFETCH_IM2COL: begin
                cmd_valid_r=1'b1;
                cmd_desc_r=desc_im2col(tag_r,prefetch_raw_a_bank_w,3'd1,8'd0,8'd0,
                    patch_h_w[7:0],patch_w_w[7:0],first_icvalid_r[7:0],
                    kernel_r,kernel_r,stride_r,stride_r,TILE_POINTS[4:0],8'd4);
            end
            ST_LOAD_B: begin
                cmd_valid_r=1'b1;
                cmd_desc_r=desc_load(tag_r,prefetch_b_pending_r ? 3'd2 : b_bank_w,
                    packed_mode_r?packed_row_w:8'd0,prefetch_b_pending_r ? prefetch_b_addr_w : b_addr_w,
                    prefetch_b_pending_r ? (first_kval_r << 4) : (a_kval_r << 4));
            end
            // S51 keeps every output group's INT32 partial in its own 64-row
            // region for all input groups, not only ig==0.  Region-aware
            // dependency tracking can therefore admit adjacent output groups
            // without inventing a whole-bank WAW on bank3/bank4.
            ST_GEMM: begin
                cmd_valid_r=1'b1;
                cmd_desc_r=desc_gemm(tag_r,packed_mode_r?packed_a_bank_w:3'd1,b_bank_w,gemm_dst_bank_w,8'd0,8'd0,optimized_w?c_slot_base_w:8'd0,TILE_POINTS[4:0],nvalid_w[4:0],packed_mode_r?packed_k_r:a_kval_r[8:0]);
                // Internal S60 extension: bit61 asks the GEMM drain to read
                // the old destination stripe and add it to the new P4 stripe.
                cmd_desc_r[61]=native_accum_w;
                // Internal S52 extension: bit62 enables explicit private-A
                // selection and bit63 selects tile0/tile1 shadow slot.
                if (tile_pair_w) begin cmd_desc_r[62]=1'b1; cmd_desc_r[63]=tile_sel_r; end
            end
            ST_ADD: begin cmd_valid_r=1'b1; cmd_desc_r=desc_add32(tag_r,accum_bank_w,partial_bank_w,sum_bank_w,c_desc_base_w,c_desc_base_w,c_desc_base_w,TILE_POINTS*4); end
            ST_REQUANT: begin cmd_valid_r=1'b1; cmd_desc_r=desc_requant(tag_r,accum_bank_w,3'd6,3'd4,c_desc_base_w,bias_desc_base_w,8'd0,TILE_POINTS[4:0],nvalid_w[4:0]); end
            // S83A: final raw-A bank4 is dead; avoid the live B panel in bank7.
            // HSwish moves bank4 -> bank7 after the remaining B reads retire.
            ST_ACT: begin cmd_valid_r=1'b1; cmd_desc_r=desc_hswish(tag_r,3'd4,3'd7,8'd0,8'd0,TILE_POINTS[8:0]); end
            ST_STORE: begin cmd_valid_r=1'b1; cmd_desc_r=desc_store(tag_r,activation_r?3'd7:3'd4,8'd0,out_addr_cmd_r,16'd256); end
            default: begin end
        endcase
    end

    assign layer_ready_o = (state_r == ST_IDLE);
    assign cmd_valid_o = cmd_valid_r;
    assign cmd_weight_reuse_o = (state_r == ST_LOAD_B);
    assign cmd_desc_o = cmd_desc_r;
    assign cmd_panel_k_o = packed_mode_r && state_r == ST_IM2COL ? packed_k_r : 9'd0;
    assign completion_ready_o = (state_r != ST_IDLE) && (state_r != ST_DONE);
    assign layer_done_valid_o = (state_r == ST_DONE);
    assign layer_done_id_o = layer_id_r;
    assign layer_done_status_o = status_r;
    assign busy_o = (state_r != ST_IDLE);
    assign issued_count_o = issued_r;
    assign completed_count_o = completed_r;

    wire cmd_fire_w = cmd_valid_r && cmd_ready_i;
    wire completion_fire_w = completion_valid_i && completion_ready_o;

    task automatic move_after_issue;
        input [4:0] next_state;
        begin
            if (next_state == ST_PREFETCH_A) begin
                if (NONBLOCKING != 0) state_r <= ST_PREFETCH_CALC0;
                else begin
                    resume_state_r <= ST_PREFETCH_CALC0;
                    wait_tag_r <= tag_r;
                    state_r <= ST_WAIT_ONE;
                end
            end else if (NONBLOCKING != 0) state_r <= next_state;
            else begin
                resume_state_r <= next_state; wait_tag_r <= tag_r; state_r <= ST_WAIT_ONE;
            end
        end
    endtask

    task automatic finish_or_wait;
        begin
            if (NONBLOCKING != 0) state_r <= ST_WAIT_DRAIN;
            else begin resume_state_r <= ST_DONE; wait_tag_r <= tag_r; state_r <= ST_WAIT_ONE; end
        end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= ST_IDLE; resume_state_r <= ST_IDLE;
            packed_mode_r <= 0; packed_first_b_segment_r <= 0; packed_reuse_a_r <= 0; pack_group_r <= 0; packed_igs_r <= 0; packed_k_r <= 0;
            layer_id_r <= 0; input_addr_r <= 0; weight_addr_r <= 0;
            bias_addr_r <= 0; output_addr_r <= 0; out_h_r <= 0; out_w_r <= 0;
            cin_r <= 0; cout_r <= 0; kernel_r <= 0; stride_r <= 0; activation_r <= 0;
            quant_shift_r<=0;quant_zero_point_r<=0;quant_clamp_min_r<=8'h80;
            quant_clamp_max_r<=8'h7f;quant_relu_r<=0;
            tiles_r <= 0; ogs_r <= 0; igs_r <= 0; og_r <= 0; ig_r <= 0;
            og_slot_r <= 0; tile_r <= 0; tiles_remaining_r <= 0; tile_sel_r <= 1'b0;
            prefetch_im2col_pending_r <= 1'b0;
            prefetch_tile1_pending_r <= 1'b0;
            prefetch_pair_complete_r <= 1'b0;
            prefetch_b_pending_r <= 1'b0;
            prefetch_b_complete_r <= 1'b0;
            prefetch_a_addr_r <= 32'b0;
            prefetch_a_bytes_r <= 16'b0;
            prefetch_a_bank_r <= 3'b0;
            first_patch_bytes_r <= 32'b0;
            prefetch_calc_tile_r <= 32'b0;
            prefetch_calc_group_r <= 32'b0;
            prefetch_calc_offset_r <= 32'b0;
            prefetch_calc_bank_r <= 3'b0;
            a_addr_cmd_r <= 32'b0;
            a_prepare_r <= 0;
            a_group_r <= 0;
            a_offset_r <= 0;
            patch_area_r <= 0;
            kernel_sq_r <= 0;
            a_last_group_r <= 0;
            a_full_patch_bytes_r <= 0;
            a_last_patch_bytes_r <= 0;
            a_full_kval_r <= 0;
            a_last_kval_r <= 0;
            a_patch_bytes_r <= 0;
            a_icvalid_r <= 0;
            a_kval_r <= 0;
            first_icvalid_r <= 0;
            first_kval_r <= 0;
            out_group_stride_r <= 0;
            out_block_base_addr_r <= 0;
            out_group_base_addr_r <= 0;
            out_addr_cmd_r <= 0;
            acc_bank_r <= 0;
            tag_r <= TAG_RESET; wait_tag_r <= 0;
            issued_r <= 0; completed_r <= 0; status_r <= 0;
        end else begin
            if (completion_fire_w) begin
                completed_r <= completed_r + 1'b1;
                if (completion_status_i != 0 && status_r == 0) status_r <= completion_status_i;
                if (NONBLOCKING == 0 && state_r == ST_WAIT_ONE) begin
                    if (completion_tag_i != wait_tag_r) status_r <= 2'd3;
                    state_r <= resume_state_r;
                end
            end

            if (state_r == ST_IDLE && layer_valid_i) begin
                packed_mode_r <= launch_packed_w; packed_first_b_segment_r <= 0; packed_reuse_a_r <= 0; pack_group_r <= 0;
                layer_id_r <= layer_id_i; input_addr_r <= input_addr_i;
                weight_addr_r <= weight_addr_i; bias_addr_r <= bias_addr_i;
                output_addr_r <= output_addr_i; out_h_r <= out_h_i; out_w_r <= out_w_i;
                out_group_stride_r <=
                    ({16'd0,(out_h_i >> 2)} * {16'd0,(out_w_i >> 2)}) << 8;
                out_block_base_addr_r <= output_addr_i;
                out_group_base_addr_r <= output_addr_i;
                out_addr_cmd_r <= output_addr_i;
                cin_r <= in_channels_i; cout_r <= out_channels_i;
                kernel_r <= kernel_i; stride_r <= stride_i; activation_r <= activation_i;
                // Atomic per-layer quantization bundle; legacy callers remain
                // unchanged unless the interface is explicitly opted in.
                quant_shift_r<=quant_config_w?quant_shift_i:5'd0;
                quant_zero_point_r<=quant_config_w?quant_zero_point_i:8'd0;
                quant_clamp_min_r<=quant_config_w?quant_clamp_min_i:8'h80;
                quant_clamp_max_r<=quant_config_w?quant_clamp_max_i:8'h7f;
                quant_relu_r<=quant_config_w&&quant_relu_i;
                first_patch_bytes_r <= 0;
                first_icvalid_r <= 0;
                first_kval_r <= 0;
                tiles_r <= (out_h_i >> 2) * (out_w_i >> 2);
                tiles_remaining_r <= (out_h_i >> 2) * (out_w_i >> 2);
                ogs_r <= (out_channels_i + 15) >> 4;
                igs_r <= (in_channels_i + 15) >> 4;
                og_r <= 0; ig_r <= 0; og_slot_r <= 0; tile_r <= 0; tile_sel_r <= 1'b0;
                prefetch_im2col_pending_r <= 1'b0;
                prefetch_tile1_pending_r <= 1'b0;
                prefetch_pair_complete_r <= 1'b0;
                prefetch_b_pending_r <= 1'b0;
                prefetch_b_complete_r <= 1'b0;
                acc_bank_r <= 0;
                issued_r <= 0; completed_r <= 0; status_r <= 0;
                if (launch_shape_ok_w) state_r <= ST_BIAS;
                else begin status_r <= 2'd1; state_r <= ST_DONE; end
            end

            // ST_BIAS is guaranteed to precede the first LOAD_A.  Use that
            // existing command slot to isolate the two layer-constant squares.
            if (state_r == ST_BIAS) begin
                patch_area_r <= patch_w_w * patch_h_w;
                kernel_sq_r <= kernel_r * kernel_r;
            end

            if (state_r == ST_PREFETCH_CALC0) begin
                prefetch_calc_tile_r <= prefetch_tile1_pending_r ?
                    (prefetch_tile_w + 1'b1) : prefetch_tile_w;
                prefetch_calc_bank_r <= prefetch_raw_a_bank_w;
                prefetch_a_bytes_r <= first_patch_bytes_r[15:0];
                state_r <= ST_PREFETCH_CALC1;
            end else if (state_r == ST_PREFETCH_CALC1) begin
                prefetch_calc_group_r <= prefetch_calc_tile_r * igs_r;
                state_r <= ST_PREFETCH_CALC2;
            end else if (state_r == ST_PREFETCH_CALC2) begin
                prefetch_calc_offset_r <= prefetch_calc_group_r * {16'd0,full_patch_bytes_pre_w};
                state_r <= ST_PREFETCH_CALC3;
            end else if (state_r == ST_PREFETCH_CALC3) begin
                prefetch_a_addr_r <= input_addr_r + prefetch_calc_offset_r;
                prefetch_a_bank_r <= prefetch_calc_bank_r;
                state_r <= ST_PREFETCH_A;
            end

            // Coordinates remain fixed until LOAD_A handshakes. Share one
            // staged address calculation across all scheduling transitions.
            if (state_r != ST_LOAD_A) a_prepare_r <= 0;
            else case (a_prepare_r)
                0: begin
                    a_group_r <= active_tile_w * igs_r + command_ig_w;
                    packed_igs_r <= packed_igs_pre_w;
                    packed_k_r <= {packed_igs_pre_w,4'b0};
                    a_last_group_r <= current_last_ig_w;
                    a_full_patch_bytes_r <= full_patch_bytes_pre_w;
                    a_last_patch_bytes_r <= last_patch_bytes_pre_w[15:0];
                    a_full_kval_r <= full_kval_pre_w;
                    a_last_kval_r <= last_kval_pre_w[15:0];
                    a_prepare_r <= 1;
                end
                1: begin
                    a_patch_bytes_r <= prepared_patch_bytes_w;
                    a_icvalid_r <= prepared_icvalid_w;
                    a_kval_r <= prepared_kval_w;
                    // Host panels have a fixed 16-channel-capacity stride. The tail
                    // payload itself remains compact ICvalid bytes/pixel.
                    a_offset_r <= a_group_r * a_full_patch_bytes_r;
                    if (ig_r == 0) begin
                        first_patch_bytes_r <= {16'd0,prepared_patch_bytes_w};
                        first_icvalid_r <= prepared_icvalid_w;
                        first_kval_r <= prepared_kval_w;
                    end
                    a_prepare_r <= 2;
                end
                2: begin
                    a_addr_cmd_r <= input_addr_r + a_offset_r;
                    a_prepare_r <= 3;
                end
                default: begin end
            endcase

            if (cmd_fire_w) begin
                issued_r <= issued_r + 1'b1;
                tag_r <= tag_inc(tag_r);
                if (state_r == ST_REQUANT)
                    out_addr_cmd_r <= out_group_base_addr_r +
                                      {active_tile_w[23:0],8'b0};
                if (packed_mode_r) begin
                    // Full-channel1x1 panels append into the existing private S2 slots.
                    // Alternate tile0/raw0 and tile1/raw4 for each input group;
                    // explicit pair hints retain both panels across output groups.
                    case (state_r)
                        ST_BIAS: begin
                            if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1; move_after_issue(ST_BIAS);
                            end else begin
                                og_slot_r <= 0; tile_sel_r <= 0; pack_group_r <= 0;
                                if (packed_reuse_a_r) move_after_issue(ST_LOAD_B);
                                else move_after_issue(ST_LOAD_A);
                            end
                        end
                        ST_LOAD_A: move_after_issue(ST_IM2COL);
                        ST_IM2COL: begin
                            if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1; move_after_issue(ST_LOAD_A);
                            end else begin
                                // Load output-group0's matching B segment while
                                // the private A transposer still consumes raw0/4.
                                tile_sel_r <= 0; packed_first_b_segment_r <= 1;
                                move_after_issue(ST_LOAD_B);
                            end
                        end
                        ST_LOAD_B: begin
                            if (packed_first_b_segment_r) begin
                                packed_first_b_segment_r <= 0;
                                if (!pack_group_last_w) begin
                                    pack_group_r <= pack_group_r + 1'b1;
                                    move_after_issue(ST_LOAD_A);
                                end else begin
                                    pack_group_r <= 0; tile_sel_r <= 0;
                                    move_after_issue(ST_GEMM);
                                end
                            end else if (!pack_group_last_w) begin
                                pack_group_r <= pack_group_r + 1'b1; move_after_issue(ST_LOAD_B);
                            end else begin
                                pack_group_r <= 0; tile_sel_r <= 0; move_after_issue(ST_GEMM);
                            end
                        end
                        ST_GEMM: begin
                            if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1; move_after_issue(ST_GEMM);
                            end else begin
                                tile_sel_r <= 0; pack_group_r <= 0;
                                if (og_slot_r + 1 < block_ogs_w) begin
                                    og_slot_r <= og_slot_r + 1'b1; move_after_issue(ST_LOAD_B);
                                end else begin
                                    og_slot_r <= 0;
                                    if (ig_r + packed_igs_r < igs_r) begin
                                        ig_r <= ig_r + packed_igs_r; move_after_issue(ST_LOAD_A);
                                    end else move_after_issue(ST_REQUANT);
                                end
                            end
                        end
                        ST_REQUANT: begin
                            if (activation_r) move_after_issue(ST_ACT); else move_after_issue(ST_STORE);
                        end
                        ST_ACT: move_after_issue(ST_STORE);
                        ST_STORE: begin
                            if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1;
                                out_group_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_REQUANT);
                            end else if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1; og_slot_r <= 0; out_group_base_addr_r <= out_block_base_addr_r;
                                move_after_issue(ST_REQUANT);
                            end else if (packed_og_inner_w) begin
                                if (og_r + block_ogs_w < ogs_r) begin
                                    // The complete K panel remains in S2; publish
                                    // another output block against the same pair.
                                    og_r <= og_r + block_ogs_w; og_slot_r <= 0;
                                    tile_sel_r <= 0; pack_group_r <= 0;
                                    packed_reuse_a_r <= 1;
                                    out_block_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                    out_group_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                    move_after_issue(ST_BIAS);
                                end else if (next_pair_valid_w) begin
                                    tile_r <= tile_r + current_pair_span_w;
                                    tiles_remaining_r <= tiles_remaining_r - current_pair_span_w;
                                    og_r <= 0; og_slot_r <= 0; tile_sel_r <= 0;
                                    ig_r <= 0; pack_group_r <= 0; packed_reuse_a_r <= 0;
                                    out_block_base_addr_r <= output_addr_r;
                                    out_group_base_addr_r <= output_addr_r;
                                    // All bias slots now belong to the last block;
                                    // reload the first block for the new tile pair.
                                    move_after_issue(ST_BIAS);
                                end else finish_or_wait();
                            end else if (next_pair_valid_w) begin
                                tile_r <= tile_r + current_pair_span_w;
                                tiles_remaining_r <= tiles_remaining_r - current_pair_span_w;
                                tile_sel_r <= 0; ig_r <= 0; pack_group_r <= 0; og_slot_r <= 0;
                                out_group_base_addr_r <= out_block_base_addr_r;
                                move_after_issue(ST_LOAD_A);
                            end else if (og_r + block_ogs_w < ogs_r) begin
                                og_r <= og_r + block_ogs_w; tile_r <= 0; tiles_remaining_r <= tiles_r;
                                tile_sel_r <= 0; ig_r <= 0; pack_group_r <= 0; og_slot_r <= 0;
                                out_block_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                out_group_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_BIAS);
                            end else finish_or_wait();
                        end
                        default: begin end
                    endcase
                end else if (!optimized_w) begin
                    case (state_r)
                        ST_BIAS: move_after_issue(ST_LOAD_A);
                        ST_LOAD_A: move_after_issue(ST_IM2COL);
                        ST_IM2COL: move_after_issue(ST_LOAD_B);
                        ST_LOAD_B: move_after_issue(ST_GEMM);
                        ST_GEMM: begin
                            if (ig_r == 0) begin
                                acc_bank_r <= 3'd3;
                                if (ig_r + 1 == igs_r) move_after_issue(ST_REQUANT);
                                else begin ig_r <= ig_r + 1'b1; move_after_issue(ST_LOAD_A); end
                            end else begin
                                if (ig_r + 1 == igs_r) move_after_issue(ST_REQUANT);
                                else begin ig_r <= ig_r + 1'b1; move_after_issue(ST_LOAD_A); end
                            end
                        end
                        ST_ADD: begin
                            acc_bank_r <= sum_bank_w;
                            if (ig_r + 1 == igs_r) move_after_issue(ST_REQUANT);
                            else begin ig_r <= ig_r + 1'b1; move_after_issue(ST_LOAD_A); end
                        end
                        ST_REQUANT: begin
                            if (activation_r) move_after_issue(ST_ACT); else move_after_issue(ST_STORE);
                        end
                        ST_ACT: move_after_issue(ST_STORE);
                        ST_STORE: begin
                            if (tiles_more_than_one_w) begin
                                tile_r <= tile_r + 1'b1;
                                tiles_remaining_r <= tiles_remaining_r - 1'b1;
                                ig_r <= 0; acc_bank_r <= 0;
                                out_group_base_addr_r <= out_block_base_addr_r;
                                move_after_issue(ST_LOAD_A);
                            end else if (og_r + 1 < ogs_r) begin
                                og_r <= og_r + 1'b1; tile_r <= 0;
                                tiles_remaining_r <= tiles_r;
                                ig_r <= 0; acc_bank_r <= 0;
                                out_block_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                out_group_base_addr_r <= out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_BIAS);
                            end else finish_or_wait();
                        end
                        default: begin end
                    endcase
                end else if (tile_pair_w) begin
                    case (state_r)
                        ST_BIAS: begin
                            if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1;
                                move_after_issue(ST_BIAS);
                            end else begin
                                og_slot_r <= 0;
                                tile_sel_r <= 1'b0;
                                move_after_issue(ST_LOAD_A);
                            end
                        end
                        ST_LOAD_A: move_after_issue(ST_IM2COL);
                        ST_IM2COL: begin
                            if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1'b1;
                                move_after_issue(ST_LOAD_A);
                            end else begin
                                tile_sel_r <= 1'b0;
                                og_slot_r <= 0;
                                move_after_issue(ST_LOAD_B);
                            end
                        end
                        ST_LOAD_B: begin
                            if (prefetch_b_pending_r) begin
                                prefetch_b_pending_r <= 1'b0;
                                prefetch_b_complete_r <= 1'b1;
                                move_after_issue(ST_REQUANT);
                            end else begin
                                tile_sel_r <= 1'b0;
                                move_after_issue(ST_GEMM);
                            end
                        end
                        ST_GEMM: begin
                            if (ig_r != 0) begin
                                // S60 native accumulation: both tile drains update their
                                // resident accumulator directly, so ADD32 disappears.
                                if (!tile_sel_r && tile1_valid_w) begin
                                    tile_sel_r <= 1'b1;
                                    move_after_issue(ST_GEMM);
                                end else begin
                                    tile_sel_r <= 1'b0;
                                    if (og_slot_r + 1 < block_ogs_w) begin
                                        og_slot_r <= og_slot_r + 1'b1;
                                        move_after_issue(ST_LOAD_B);
                                    end else begin
                                        og_slot_r <= 0;
                                        if (ig_r + 1 < igs_r) begin
                                            ig_r <= ig_r + 1'b1;
                                            move_after_issue(ST_LOAD_A);
                                        end else if ((NONBLOCKING != 0) && next_pair_valid_w) begin
                                            // S71: hide next-pair tile0 A DMA behind post/store.
                                            move_after_issue(ST_PREFETCH_A);
                                        end else begin
                                            move_after_issue(ST_REQUANT);
                                        end
                                    end
                                end
                            end else if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1'b1;
                                move_after_issue(ST_GEMM);
                            end else begin
                                tile_sel_r <= 1'b0;
                                if (og_slot_r + 1 < block_ogs_w) begin
                                    og_slot_r <= og_slot_r + 1'b1;
                                    move_after_issue(ST_LOAD_B);
                                end else begin
                                    // S54: do not wait for the whole tile-pair batch to
                                    // retire. Shadow-slot reference counts and the bank
                                    // scoreboard already prevent destructive reuse, while
                                    // the next A load can overlap outstanding GEMM/post work.
                                    og_slot_r <= 0;
                                    tile_sel_r <= 1'b0;
                                    if (ig_r + 1 < igs_r) begin
                                        ig_r <= ig_r + 1'b1;
                                        move_after_issue(ST_LOAD_A);
                                    end else if ((NONBLOCKING != 0) && next_pair_valid_w) begin
                                        // S71: hide next-pair tile0 A DMA behind post/store.
                                        move_after_issue(ST_PREFETCH_A);
                                    end else begin
                                        move_after_issue(ST_REQUANT);
                                    end
                                end
                            end
                        end
                        ST_ADD: begin
                            // In S59 both paired GEMMs have already been submitted. Reduce
                            // tile0 first, then tile1, so ADD(tile0) may execute in parallel
                            // with the still-running tile1 GEMM on a disjoint partial bank.
                            if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1'b1;
                                move_after_issue(ST_ADD);
                            end else begin
                                tile_sel_r <= 1'b0;
                                if (og_slot_r + 1 < block_ogs_w) begin
                                    og_slot_r <= og_slot_r + 1'b1;
                                    move_after_issue(ST_LOAD_B);
                                end else begin
                                    // S54: do not wait for the whole tile-pair batch to
                                    // retire. Shadow-slot reference counts and the bank
                                    // scoreboard already prevent destructive reuse, while
                                    // the next A load can overlap outstanding GEMM/post work.
                                    og_slot_r <= 0;
                                    tile_sel_r <= 1'b0;
                                    if (ig_r + 1 < igs_r) begin
                                        ig_r <= ig_r + 1'b1;
                                        move_after_issue(ST_LOAD_A);
                                    end else if ((NONBLOCKING != 0) && next_pair_valid_w) begin
                                        // S71: hide next-pair tile0 A DMA behind post/store.
                                        move_after_issue(ST_PREFETCH_A);
                                    end else begin
                                        move_after_issue(ST_REQUANT);
                                    end
                                end
                            end
                        end
                        ST_PREFETCH_A: begin
                            if (prefetch_tile1_pending_r) begin
                                // Tile1 detour immediately follows its LOAD with IM2COL.
                                move_after_issue(ST_PREFETCH_IM2COL);
                            end else begin
                                // Original tile0 prefetch: submit REQUANT first, then
                                // return for IM2COL so old GEMM/post overlap is preserved.
                                prefetch_im2col_pending_r <= 1'b1;
                                move_after_issue(ST_REQUANT);
                            end
                        end
                        ST_PREFETCH_IM2COL: begin
                            if (prefetch_tile1_pending_r) begin
                                prefetch_tile1_pending_r <= 1'b0;
                                prefetch_pair_complete_r <= 1'b1;
                                prefetch_b_pending_r <= 1'b1;
                                move_after_issue(ST_LOAD_B);
                            end else begin
                                prefetch_im2col_pending_r <= 1'b0;
                                prefetch_tile1_pending_r <= next_pair_tile1_valid_w;
                                if (activation_r) move_after_issue(ST_ACT); else move_after_issue(ST_STORE);
                            end
                        end
                        ST_REQUANT: begin
                            if (prefetch_im2col_pending_r)
                                move_after_issue(ST_PREFETCH_IM2COL);
                            else if (activation_r)
                                move_after_issue(ST_ACT);
                            else
                                move_after_issue(ST_STORE);
                        end
                        ST_ACT: move_after_issue(ST_STORE);
                        ST_STORE: begin
                            if (prefetch_tile1_pending_r) begin
                                // Advance the old post context exactly as a normal STORE
                                // would, but detour through next-pair tile1 LOAD/IM2COL
                                // before issuing the next old-pair REQUANT.
                                if (og_slot_r + 1 < block_ogs_w) begin
                                    og_slot_r <= og_slot_r + 1'b1;
                                    out_group_base_addr_r <=
                                        out_group_base_addr_r + out_group_stride_r;
                                end else if (!tile_sel_r && tile1_valid_w) begin
                                    tile_sel_r <= 1'b1;
                                    og_slot_r <= 0;
                                    out_group_base_addr_r <= out_block_base_addr_r;
                                end
                                move_after_issue(ST_PREFETCH_A);
                            end else if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1;
                                out_group_base_addr_r <=
                                    out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_REQUANT);
                            end else if (!tile_sel_r && tile1_valid_w) begin
                                tile_sel_r <= 1'b1;
                                og_slot_r <= 0;
                                out_group_base_addr_r <= out_block_base_addr_r;
                                move_after_issue(ST_REQUANT);
                            end else if (next_pair_valid_w) begin
                                tile_r <= tile_r + current_pair_span_w;
                                tiles_remaining_r <= tiles_remaining_r - current_pair_span_w;
                                tile_sel_r <= 1'b0; ig_r <= 0; og_slot_r <= 0;
                                out_group_base_addr_r <= out_block_base_addr_r;
                                // F05a: bypassing LOAD_A must restore the complete
                                // IG0 transaction context, not retain the tail IG K/IC.
                                a_icvalid_r <= first_icvalid_r;
                                a_kval_r <= first_kval_r;
                                // S85: tile0 A and its shadow IM2COL were submitted
                                // before post. Continue with tile1, or directly with B
                                // for an odd final tile.
                                if (NONBLOCKING != 0) begin
                                    if (prefetch_pair_complete_r && prefetch_b_complete_r) begin
                                        // Both A panels and output-group-0 B are ordered
                                        // ahead of the old post tail; launch GEMM directly.
                                        prefetch_pair_complete_r <= 1'b0;
                                        prefetch_b_complete_r <= 1'b0;
                                        tile_sel_r <= 1'b0;
                                        move_after_issue(ST_GEMM);
                                    end else if (prefetch_pair_complete_r) begin
                                        prefetch_pair_complete_r <= 1'b0;
                                        tile_sel_r <= 1'b0;
                                        move_after_issue(ST_LOAD_B);
                                    end else if (next_pair_tile1_valid_w) begin
                                        tile_sel_r <= 1'b1;
                                        move_after_issue(ST_LOAD_A);
                                    end else begin
                                        tile_sel_r <= 1'b0;
                                        move_after_issue(ST_LOAD_B);
                                    end
                                end else move_after_issue(ST_LOAD_A);
                            end else if (og_r + block_ogs_w < ogs_r) begin
                                og_r <= og_r + block_ogs_w; tile_r <= 0;
                                tiles_remaining_r <= tiles_r;
                                tile_sel_r <= 1'b0; ig_r <= 0;
                                og_slot_r <= 0; acc_bank_r <= 0;
                                out_block_base_addr_r <=
                                    out_group_base_addr_r + out_group_stride_r;
                                out_group_base_addr_r <=
                                    out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_BIAS);
                            end else finish_or_wait();
                        end
                        default: begin end
                    endcase
                end else begin
                    case (state_r)
                        ST_BIAS: begin
                            if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1;
                                move_after_issue(ST_BIAS);
                            end else begin
                                og_slot_r <= 0;
                                move_after_issue(ST_LOAD_A);
                            end
                        end
                        ST_LOAD_A: move_after_issue(ST_IM2COL);
                        ST_IM2COL: begin og_slot_r <= 0; move_after_issue(ST_LOAD_B); end
                        ST_LOAD_B: move_after_issue(ST_GEMM);
                        ST_GEMM: begin
                            if (ig_r == 0) begin
                                if (og_slot_r + 1 < block_ogs_w) begin
                                    og_slot_r <= og_slot_r + 1'b1;
                                    move_after_issue(ST_LOAD_B);
                                end else begin
                                    acc_bank_r <= 3'd3; og_slot_r <= 0;
                                    if (ig_r + 1 < igs_r) begin
                                        ig_r <= ig_r + 1'b1; move_after_issue(ST_LOAD_A);
                                    end else if ((NONBLOCKING != 0) && tiles_more_than_one_w)
                                        move_after_issue(ST_PREFETCH_A);
                                    else move_after_issue(ST_REQUANT);
                                end
                            end else begin
                                if (og_slot_r + 1 < block_ogs_w) begin
                                    og_slot_r <= og_slot_r + 1'b1;
                                    move_after_issue(ST_LOAD_B);
                                end else begin
                                    og_slot_r <= 0;
                                    if (ig_r + 1 < igs_r) begin
                                        ig_r <= ig_r + 1'b1; move_after_issue(ST_LOAD_A);
                                    end else if ((NONBLOCKING != 0) && tiles_more_than_one_w)
                                        move_after_issue(ST_PREFETCH_A);
                                    else move_after_issue(ST_REQUANT);
                                end
                            end
                        end
                        ST_ADD: begin
                            if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1;
                                move_after_issue(ST_LOAD_B);
                            end else begin
                                acc_bank_r <= sum_bank_w; og_slot_r <= 0;
                                if (ig_r + 1 < igs_r) begin
                                    ig_r <= ig_r + 1'b1; move_after_issue(ST_LOAD_A);
                                end else if ((NONBLOCKING != 0) && tiles_more_than_one_w)
                                    move_after_issue(ST_PREFETCH_A);
                                else move_after_issue(ST_REQUANT);
                            end
                        end
                        ST_PREFETCH_A: move_after_issue(ST_REQUANT);
                        ST_REQUANT: begin
                            if (activation_r) move_after_issue(ST_ACT); else move_after_issue(ST_STORE);
                        end
                        ST_ACT: move_after_issue(ST_STORE);
                        ST_STORE: begin
                            if (og_slot_r + 1 < block_ogs_w) begin
                                og_slot_r <= og_slot_r + 1'b1;
                                out_group_base_addr_r <=
                                    out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_REQUANT);
                            end else if (tiles_more_than_one_w) begin
                                tile_r <= tile_r + 1'b1;
                                tiles_remaining_r <= tiles_remaining_r - 1'b1;
                                ig_r <= 0; og_slot_r <= 0; acc_bank_r <= 0;
                                out_group_base_addr_r <= out_block_base_addr_r;
                                // A for the next tile was already submitted before post/store.
                                // Keep IM2COL here; this is a narrower and safer overlap window.
                                if (NONBLOCKING != 0) move_after_issue(ST_IM2COL);
                                else move_after_issue(ST_LOAD_A);
                            end else if (og_r + block_ogs_w < ogs_r) begin
                                og_r <= og_r + block_ogs_w; tile_r <= 0;
                                tiles_remaining_r <= tiles_r; ig_r <= 0;
                                og_slot_r <= 0; acc_bank_r <= 0;
                                out_block_base_addr_r <=
                                    out_group_base_addr_r + out_group_stride_r;
                                out_group_base_addr_r <=
                                    out_group_base_addr_r + out_group_stride_r;
                                move_after_issue(ST_BIAS);
                            end else finish_or_wait();
                        end
                        default: begin end
                    endcase
                end
            end

            if (state_r == ST_WAIT_BATCH && completed_r == issued_r && issued_r != 0)
                state_r <= resume_state_r;
            if (state_r == ST_WAIT_DRAIN && completed_r == issued_r && issued_r != 0)
                state_r <= ST_DONE;
            if (state_r == ST_DONE && layer_done_ready_i)
                state_r <= ST_IDLE;
        end
    end
endmodule
