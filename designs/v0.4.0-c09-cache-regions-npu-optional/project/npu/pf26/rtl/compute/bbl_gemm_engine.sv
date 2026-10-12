`timescale 1ns/1ps
module bbl_gemm_engine #(
    parameter integer ROWS = 16,
    parameter integer COLS = 16,
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH),
    parameter integer K_W = ADDR_W+1,
    parameter integer STRIPE_ELEMS = 4,
    parameter integer DRAIN_COUNT = ROWS*((COLS+STRIPE_ELEMS-1)/STRIPE_ELEMS),
    parameter integer DRAIN_W = (DRAIN_COUNT <= 2) ? 1 : $clog2(DRAIN_COUNT),
    parameter integer FLUSH_CYCLES = ROWS+COLS,
    parameter integer FLUSH_W = $clog2(FLUSH_CYCLES+1),
    // 0 = fixed 16x16 Ball, 1 = active M/N-aware flush and P4 drain.
    parameter integer ACTIVE_SHAPE = 0,
    parameter integer A_OWNER_TRACKING = 0
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src0_bank_i,
    input  wire [BANK_W-1:0]    cmd_src1_bank_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src0_base_i,
    input  wire [ADDR_W-1:0]    cmd_src1_base_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    input  wire [4:0]           cmd_m_i,
    input  wire [4:0]           cmd_n_i,
    input  wire [K_W-1:0]       cmd_k_i,
    input  wire                 cmd_accumulate_i,
    // Private-A ownership accompanies current, lookahead, and atomic reads.
    input  wire [2:0]           cmd_a_owner_i,
    output wire [2:0]           active_a_owner_o,
    output wire [2:0]           rd0_a_owner_o,

    output wire                 done_valid_o,
    input  wire                 done_ready_i,
    output wire [7:0]           done_tag_o,
    output wire [1:0]           done_status_o,

    output wire                 rd0_valid_o,
    input  wire                 rd0_ready_i,
    output wire [BANK_W-1:0]    rd0_bank_o,
    output wire [ADDR_W-1:0]    rd0_row_o,
    input  wire                 rd0_rsp_valid_i,
    input  wire [127:0]         rd0_rsp_data_i,

    output wire                 rd1_valid_o,
    input  wire                 rd1_ready_i,
    output wire [BANK_W-1:0]    rd1_bank_o,
    output wire [ADDR_W-1:0]    rd1_row_o,
    input  wire                 rd1_rsp_valid_i,
    input  wire [127:0]         rd1_rsp_data_i,

    // Independent old-C stripe read used only by native drain accumulation.
    // It maps to scratchpad rd0 while a shadow-A GEMM continues on rd1.
    output wire                 acc_rd_valid_o,
    input  wire                 acc_rd_ready_i,
    output wire [BANK_W-1:0]    acc_rd_bank_o,
    output wire [ADDR_W-1:0]    acc_rd_row_o,
    input  wire                 acc_rd_rsp_valid_i,
    input  wire [127:0]         acc_rd_rsp_data_i,

    output wire                 wr_valid_o,
    input  wire                 wr_ready_i,
    output wire [BANK_W-1:0]    wr_bank_o,
    output wire [ADDR_W-1:0]    wr_row_o,
    output wire [127:0]         wr_data_o,
    output wire [15:0]          wr_strb_o,

    output wire                 busy_o,
    // Pulses when the compute context has been copied into the drain shadow.
    // After this edge, source-bank read reservations may be released even
    // though destination writes and architectural completion are still pending.
    output wire                 compute_done_o,
    output reg  [63:0]          active_cycles_o
);
    // state_r remains visible to the simulation performance monitor. Compute
    // and drain are independent; S_DWAIT means compute has finished and is
    // waiting for the single shadow slot.
    localparam [2:0] S_IDLE  = 3'd0;
    localparam [2:0] S_CLEAR = 3'd1; // retained for metric compatibility
    localparam [2:0] S_FETCH = 3'd2;
    localparam [2:0] S_FLUSH = 3'd3;
    localparam [2:0] S_DRAIN = 3'd4; // drain is now an independent context
    localparam [2:0] S_DONE  = 3'd5;
    localparam [2:0] S_DWAIT = 3'd6;

    localparam integer GROUPS = (COLS+STRIPE_ELEMS-1)/STRIPE_ELEMS;
    localparam [FLUSH_W-1:0] FIXED_FLUSH_W = FLUSH_CYCLES;

    // ------------------------- compute context -------------------------
    reg [2:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] src0_bank_r,src1_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src0_base_r,src1_base_r,dst_base_r;
    reg [4:0] m_r,n_r;
    reg [K_W-1:0] k_r;
    reg accumulate_r;
    reg [2:0] a_owner_r,next_a_owner_r,rd0_a_owner_r;
    assign active_a_owner_o=a_owner_r;
    assign rd0_a_owner_o=rd0_a_owner_r;
    reg [K_W-1:0] issue_count_r,feed_count_r;
    // Number of next-command A/B requests already captured while the current
    // command's final responses are still traversing the scratchpad pipeline.
    reg [K_W-1:0] next_prefetch_count_r;
    reg [FLUSH_W-1:0] flush_count_r;
    reg protocol_error_r;
    reg current_first_feed_r;

    // One-entry lookahead command.  It is accepted while the current command
    // is feeding and becomes the next wavefront without waiting for tail flush.
    reg next_valid_r;
    reg [7:0] next_tag_r;
    reg [BANK_W-1:0] next_src0_bank_r,next_src1_bank_r,next_dst_bank_r;
    reg [ADDR_W-1:0] next_src0_base_r,next_src1_base_r,next_dst_base_r;
    reg [4:0] next_m_r,next_n_r;
    reg [K_W-1:0] next_k_r;
    reg next_accumulate_r;

    // Metadata of the command being captured by a distributed boundary wave.
    reg roll_valid_r,roll_inflight_r;
    reg [FLUSH_W-1:0] roll_count_r,roll_limit_r;
    reg [7:0] roll_tag_r;
    reg [BANK_W-1:0] roll_dst_bank_r;
    reg [ADDR_W-1:0] roll_dst_base_r;
    reg [4:0] roll_m_r,roll_n_r;
    reg roll_accumulate_r,roll_protocol_error_r;

    wire [FLUSH_W-1:0] active_flush_limit_w = m_r + n_r;
    wire [FLUSH_W-1:0] flush_limit_w = ACTIVE_SHAPE ?
        active_flush_limit_w : FIXED_FLUSH_W;

    wire cmd_fire_w = cmd_valid_i && cmd_ready_o;
    wire cmd_direct_w = cmd_fire_w && (state_r == S_IDLE) && !next_valid_r;
    wire cmd_queue_w = cmd_fire_w && !cmd_direct_w;
    wire queued_start_w = (state_r == S_IDLE) && next_valid_r;
    wire command_start_w = cmd_direct_w || queued_start_w;
    // Localize the high-fanout mesh clear behind a GEMM-owned register.  A new
    // command cannot feed the mesh in its acceptance cycle or the following
    // request-capture cycle, so this preserves the first-MAC schedule while
    // cutting queue-head qualification out of every mesh/DSP reset path.
    reg mesh_clear_r;
    wire mesh_clear_w = mesh_clear_r;
    wire rd_pair_fire_w = rd0_valid_o && rd1_valid_o && rd0_ready_i && rd1_ready_i;
    wire feed_fire_w = (state_r == S_FETCH) && rd0_rsp_valid_i && rd1_rsp_valid_i;
    wire last_feed_w = feed_fire_w && (feed_count_r + 1'b1 == k_r);

    // Atomic one-entry A/B request register. Bank is registered as well as row
    // because S88 may issue requests for the lookahead command before its
    // metadata is promoted into the active compute context.
    reg                 rd_req_valid_r;
    reg [BANK_W-1:0]    rd0_bank_r,rd1_bank_r;
    reg [ADDR_W-1:0]    rd0_row_r;
    reg [ADDR_W-1:0]    rd1_row_r;
    wire rd_req_ready_w = !rd_req_valid_r || (rd0_ready_i && rd1_ready_i);
    wire rd_current_capture_w = (state_r == S_FETCH) && (issue_count_r < k_r) &&
                                rd_req_ready_w;
    // Only prefetch across output-channel GEMMs that reuse exactly the same A
    // tile. Besides being the useful case, this keeps the top-level shadow-slot
    // selection invariant while B/base/destination change for the next group.
    wire next_prefetch_compatible_w = next_valid_r && !roll_valid_r &&
        drain_slot_ready_w &&
        (next_src0_bank_r == src0_bank_r) &&
        (next_src0_base_r == src0_base_r) &&
        (next_m_r == m_r) && (next_k_r == k_r) &&
        ((A_OWNER_TRACKING == 0) || (next_a_owner_r == a_owner_r));
    wire rd_next_prefetch_capture_w = (state_r == S_FETCH) &&
        (issue_count_r >= k_r) && next_prefetch_compatible_w &&
        (next_prefetch_count_r < next_k_r) && rd_req_ready_w;
    wire rd_capture_w = rd_current_capture_w || rd_next_prefetch_capture_w;

    // The dispatcher may park one future GEMM inside the engine.  The top
    // level's two-entry metadata queue remains the architectural bound.
    assign cmd_ready_o = !next_valid_r;
    assign rd0_valid_o = rd_req_valid_r;
    assign rd1_valid_o = rd_req_valid_r;
    assign rd0_bank_o = rd0_bank_r;
    assign rd1_bank_o = rd1_bank_r;
    assign rd0_row_o = rd0_row_r;
    assign rd1_row_o = rd1_row_r;

    reg [127:0] a_vec_masked_r;
    reg [127:0] b_vec_masked_r;
    integer x;
    always @* begin
        a_vec_masked_r = 128'b0;
        b_vec_masked_r = 128'b0;
        for (x=0; x<ROWS; x=x+1)
            if (x < m_r) a_vec_masked_r[x*8 +: 8] = rd0_rsp_data_i[x*8 +: 8];
        for (x=0; x<COLS; x=x+1)
            if (x < n_r) b_vec_masked_r[x*8 +: 8] = rd1_rsp_data_i[x*8 +: 8];
    end

    // -------------------------- drain context --------------------------
    reg shadow_valid_r;
    reg drain_issue_done_r;
    reg [7:0] drain_tag_r;
    reg [BANK_W-1:0] drain_dst_bank_r;
    reg [ADDR_W-1:0] drain_dst_base_r;
    reg [4:0] drain_m_r,drain_n_r;
    reg drain_accumulate_r;
    reg drain_protocol_error_r;
    reg [DRAIN_W-1:0] drain_count_r;
    reg [4:0] drain_row_r;
    reg [2:0] drain_group_r;

    wire [2:0] active_group_count_w = (drain_n_r + 5'd3) >> 2;
    wire [DRAIN_W-1:0] active_drain_index_w =
        {drain_row_r[3:0],2'b0} + drain_group_r;
    wire [DRAIN_W-1:0] mesh_drain_index_w = ACTIVE_SHAPE ?
        active_drain_index_w : drain_count_r;
    wire active_drain_last_w =
        (drain_row_r + 1'b1 == drain_m_r) &&
        (drain_group_r + 1'b1 == active_group_count_w);

    reg         wr_buf_valid_r;
    reg [127:0] wr_buf_data_r;
    reg [ADDR_W-1:0] wr_buf_row_r;

    // Eight reservations cover the fixed scratchpad response latency plus
    // temporary write-port stalls.  Pending entries retain the mesh stripe
    // until the matching old-C response arrives; output entries retain sums
    // until the shared local write port accepts them.
    localparam integer ACC_FIFO_DEPTH = 8;
    localparam integer ACC_PTR_W = $clog2(ACC_FIFO_DEPTH);
    reg [127:0] acc_pending_data_r [0:ACC_FIFO_DEPTH-1];
    reg [ADDR_W-1:0] acc_pending_row_r [0:ACC_FIFO_DEPTH-1];
    reg [ACC_PTR_W-1:0] acc_pending_head_r,acc_pending_tail_r;
    reg [ACC_PTR_W:0] acc_pending_count_r;
    reg [127:0] acc_out_data_r [0:ACC_FIFO_DEPTH-1];
    reg [ADDR_W-1:0] acc_out_row_r [0:ACC_FIFO_DEPTH-1];
    reg [ACC_PTR_W-1:0] acc_out_head_r,acc_out_tail_r;
    reg [ACC_PTR_W:0] acc_out_count_r;

    function automatic [127:0] add_p4_32;
        input [127:0] lhs;
        input [127:0] rhs;
        integer lane;
        begin
            for (lane=0; lane<4; lane=lane+1)
                add_p4_32[lane*32 +: 32] = lhs[lane*32 +: 32] + rhs[lane*32 +: 32];
        end
    endfunction

    wire [ACC_PTR_W+1:0] acc_reserved_w = acc_pending_count_r + acc_out_count_r;
    assign acc_rd_valid_o = shadow_valid_r && drain_accumulate_r &&
                            !drain_issue_done_r && (acc_reserved_w < ACC_FIFO_DEPTH);
    assign acc_rd_bank_o = drain_dst_bank_r;
    assign acc_rd_row_o = drain_dst_base_r + mesh_drain_index_w;
    wire acc_rd_fire_w = acc_rd_valid_o && acc_rd_ready_i;
    wire acc_rsp_fire_w = acc_rd_rsp_valid_i;

    wire wr_buf_ready_w = !wr_buf_valid_r || wr_ready_i;
    wire drain_capture_w = shadow_valid_r && !drain_accumulate_r &&
                           !drain_issue_done_r && wr_buf_ready_w;
    wire acc_wr_valid_w = drain_accumulate_r && (acc_out_count_r != 0);

    assign wr_valid_o = drain_accumulate_r ? acc_wr_valid_w : wr_buf_valid_r;
    assign wr_bank_o = drain_dst_bank_r;
    assign wr_row_o = drain_accumulate_r ? acc_out_row_r[acc_out_head_r] : wr_buf_row_r;
    assign wr_data_o = drain_accumulate_r ? acc_out_data_r[acc_out_head_r] : wr_buf_data_r;
    assign wr_strb_o = 16'hffff;
    wire wr_fire_w = wr_valid_o && wr_ready_i;
    wire acc_wr_fire_w = wr_fire_w && drain_accumulate_r;
    wire direct_wr_fire_w = wr_fire_w && !drain_accumulate_r;

    assign done_valid_o = shadow_valid_r && drain_issue_done_r &&
        (drain_accumulate_r ? ((acc_pending_count_r == 0) && (acc_out_count_r == 0)) :
                              !wr_buf_valid_r);
    assign done_tag_o = drain_tag_r;
    assign done_status_o = drain_protocol_error_r ? 2'd2 : 2'd0;
    wire done_fire_w = done_valid_o && done_ready_i;

    // The completed compute context may snapshot when the slot is empty, or in
    // the same cycle that the previous completion is accepted.
    wire drain_slot_ready_w = !shadow_valid_r || done_fire_w;
    wire normal_snapshot_fire_w = (state_r == S_DWAIT) && drain_slot_ready_w;
    wire roll_snapshot_fire_w = roll_valid_r && roll_inflight_r &&
        (roll_count_r + 1'b1 >= roll_limit_r) && drain_slot_ready_w;
    wire snapshot_fire_w = normal_snapshot_fire_w || roll_snapshot_fire_w;
    wire roll_promote_w = last_feed_w && next_valid_r && !roll_valid_r &&
                          drain_slot_ready_w;
    wire boundary_fire_w = feed_fire_w && current_first_feed_r &&
                           roll_valid_r && !roll_inflight_r;
    assign compute_done_o = snapshot_fire_w;

    wire [127:0] mesh_drain_data_w;
    bbl_mesh_16x16 #(
        .ROWS(ROWS),.COLS(COLS),.DATA_W(8),.ACC_W(32),
        .STRIPE_ELEMS(STRIPE_ELEMS),.DRAIN_COUNT(DRAIN_COUNT),.DRAIN_W(DRAIN_W)
    ) u_mesh (
        .clk(clk),.rst_n(rst_n),.clear_i(mesh_clear_w),
        .snapshot_i(normal_snapshot_fire_w),
        .in_valid_i(feed_fire_w),.boundary_i(boundary_fire_w),
        .a_vec_i(a_vec_masked_r),.b_vec_i(b_vec_masked_r),
        .drain_index_i(mesh_drain_index_w),.drain_data_o(mesh_drain_data_w)
    );

    assign busy_o = (state_r != S_IDLE) || next_valid_r || roll_valid_r || shadow_valid_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_owner_r<=0;next_a_owner_r<=0;rd0_a_owner_r<=0;
            state_r <= S_IDLE;
            tag_r <= 8'b0;
            src0_bank_r <= {BANK_W{1'b0}};
            src1_bank_r <= {BANK_W{1'b0}};
            dst_bank_r <= {BANK_W{1'b0}};
            src0_base_r <= {ADDR_W{1'b0}};
            src1_base_r <= {ADDR_W{1'b0}};
            dst_base_r <= {ADDR_W{1'b0}};
            m_r <= 5'b0;
            n_r <= 5'b0;
            k_r <= {K_W{1'b0}};
            accumulate_r <= 1'b0;
            issue_count_r <= {K_W{1'b0}};
            feed_count_r <= {K_W{1'b0}};
            next_prefetch_count_r <= {K_W{1'b0}};
            flush_count_r <= {FLUSH_W{1'b0}};
            protocol_error_r <= 1'b0;
            current_first_feed_r <= 1'b0;
            mesh_clear_r <= 1'b0;
            next_valid_r <= 1'b0;
            next_tag_r <= 8'b0;
            next_src0_bank_r <= {BANK_W{1'b0}};
            next_src1_bank_r <= {BANK_W{1'b0}};
            next_dst_bank_r <= {BANK_W{1'b0}};
            next_src0_base_r <= {ADDR_W{1'b0}};
            next_src1_base_r <= {ADDR_W{1'b0}};
            next_dst_base_r <= {ADDR_W{1'b0}};
            next_m_r <= 5'b0;
            next_n_r <= 5'b0;
            next_k_r <= {K_W{1'b0}};
            next_accumulate_r <= 1'b0;
            roll_valid_r <= 1'b0;
            roll_inflight_r <= 1'b0;
            roll_count_r <= {FLUSH_W{1'b0}};
            roll_limit_r <= {FLUSH_W{1'b0}};
            roll_tag_r <= 8'b0;
            roll_dst_bank_r <= {BANK_W{1'b0}};
            roll_dst_base_r <= {ADDR_W{1'b0}};
            roll_m_r <= 5'b0;
            roll_n_r <= 5'b0;
            roll_accumulate_r <= 1'b0;
            roll_protocol_error_r <= 1'b0;
            rd_req_valid_r <= 1'b0;
            rd0_bank_r <= {BANK_W{1'b0}};
            rd1_bank_r <= {BANK_W{1'b0}};
            rd0_row_r <= {ADDR_W{1'b0}};
            rd1_row_r <= {ADDR_W{1'b0}};

            shadow_valid_r <= 1'b0;
            drain_issue_done_r <= 1'b0;
            drain_tag_r <= 8'b0;
            drain_dst_bank_r <= {BANK_W{1'b0}};
            drain_dst_base_r <= {ADDR_W{1'b0}};
            drain_m_r <= 5'b0;
            drain_n_r <= 5'b0;
            drain_accumulate_r <= 1'b0;
            drain_protocol_error_r <= 1'b0;
            drain_count_r <= {DRAIN_W{1'b0}};
            drain_row_r <= 5'b0;
            drain_group_r <= 3'b0;
            wr_buf_valid_r <= 1'b0;
            wr_buf_data_r <= 128'b0;
            wr_buf_row_r <= {ADDR_W{1'b0}};
            acc_pending_head_r <= {ACC_PTR_W{1'b0}};
            acc_pending_tail_r <= {ACC_PTR_W{1'b0}};
            acc_pending_count_r <= {(ACC_PTR_W+1){1'b0}};
            acc_out_head_r <= {ACC_PTR_W{1'b0}};
            acc_out_tail_r <= {ACC_PTR_W{1'b0}};
            acc_out_count_r <= {(ACC_PTR_W+1){1'b0}};
            active_cycles_o <= 64'b0;
        end else begin
            if (busy_o)
                active_cycles_o <= active_cycles_o + 1'b1;
            // The registered pulse is consumed by the mesh one cycle after the
            // command is accepted/promoted, before any response can be fed.
            mesh_clear_r <= command_start_w;

            // Elastic request register. During the response tail of command N,
            // replace retired N requests with N+1 requests so the fixed-latency
            // scratchpad returns the next A/B pair immediately after N's last
            // pair. A rollover no longer blindly clears the register: any entry
            // present then already belongs to the compatible next command.
            case ({rd_capture_w,rd_pair_fire_w})
                2'b10,2'b11: begin
                    rd_req_valid_r <= 1'b1;
                    rd0_a_owner_r <= rd_next_prefetch_capture_w ? next_a_owner_r : a_owner_r;
                    rd0_bank_r <= rd_next_prefetch_capture_w ? next_src0_bank_r : src0_bank_r;
                    rd1_bank_r <= rd_next_prefetch_capture_w ? next_src1_bank_r : src1_bank_r;
                    rd0_row_r <= rd_next_prefetch_capture_w ?
                        (next_src0_base_r + next_prefetch_count_r[ADDR_W-1:0]) :
                        (src0_base_r + issue_count_r[ADDR_W-1:0]);
                    rd1_row_r <= rd_next_prefetch_capture_w ?
                        (next_src1_base_r + next_prefetch_count_r[ADDR_W-1:0]) :
                        (src1_base_r + issue_count_r[ADDR_W-1:0]);
                end
                2'b01: rd_req_valid_r <= 1'b0;
                default: rd_req_valid_r <= rd_req_valid_r;
            endcase
            // Preserve the original same-cycle stale-request cleanup.  Do
            // not use delayed mesh_clear_w here: the first request of the new
            // command is intentionally allowed to capture on the next cycle.
            if (command_start_w)
                rd_req_valid_r <= 1'b0;
            if (rd_next_prefetch_capture_w)
                next_prefetch_count_r <= next_prefetch_count_r + 1'b1;

            // Accept a future command without disturbing the active request.
            if (cmd_queue_w) begin
                next_valid_r <= 1'b1;
                next_prefetch_count_r <= {K_W{1'b0}};
                next_tag_r <= cmd_tag_i;
                next_src0_bank_r <= cmd_src0_bank_i;
                next_src1_bank_r <= cmd_src1_bank_i;
                next_dst_bank_r <= cmd_dst_bank_i;
                next_src0_base_r <= cmd_src0_base_i;
                next_src1_base_r <= cmd_src1_base_i;
                next_dst_base_r <= cmd_dst_base_i;
                next_m_r <= cmd_m_i;
                next_n_r <= cmd_n_i;
                next_k_r <= cmd_k_i;
                next_accumulate_r <= cmd_accumulate_i;
                next_a_owner_r <= A_OWNER_TRACKING ? cmd_a_owner_i : 3'b000;
            end

            // Distributed boundary completion countdown.  Counting starts on
            // the first feed of the promoted command, not at command promotion.
            if (boundary_fire_w) begin
                roll_inflight_r <= 1'b1;
                roll_count_r <= {FLUSH_W{1'b0}};
            end else if (roll_inflight_r && !roll_snapshot_fire_w) begin
                roll_count_r <= roll_count_r + 1'b1;
            end
            if (roll_snapshot_fire_w) begin
                roll_valid_r <= 1'b0;
                roll_inflight_r <= 1'b0;
            end

            // Compute context. The former standalone S_CLEAR cycle is removed;
            // cmd_fire_w directly clears the mesh before any response can arrive.
            case (state_r)
                S_IDLE: begin
                    if (queued_start_w) begin
                        tag_r <= next_tag_r;
                        src0_bank_r <= next_src0_bank_r;
                        src1_bank_r <= next_src1_bank_r;
                        dst_bank_r <= next_dst_bank_r;
                        src0_base_r <= next_src0_base_r;
                        src1_base_r <= next_src1_base_r;
                        dst_base_r <= next_dst_base_r;
                        m_r <= next_m_r;
                        n_r <= next_n_r;
                        k_r <= next_k_r;
                        accumulate_r <= next_accumulate_r;
                        a_owner_r <= next_a_owner_r;
                        next_valid_r <= 1'b0;
                        issue_count_r <= {K_W{1'b0}};
                        feed_count_r <= {K_W{1'b0}};
                        flush_count_r <= {FLUSH_W{1'b0}};
                        protocol_error_r <= 1'b0;
                        current_first_feed_r <= 1'b1;
                        state_r <= S_FETCH;
                    end else if (cmd_direct_w) begin
                        tag_r <= cmd_tag_i;
                        src0_bank_r <= cmd_src0_bank_i;
                        src1_bank_r <= cmd_src1_bank_i;
                        dst_bank_r <= cmd_dst_bank_i;
                        src0_base_r <= cmd_src0_base_i;
                        src1_base_r <= cmd_src1_base_i;
                        dst_base_r <= cmd_dst_base_i;
                        m_r <= cmd_m_i;
                        n_r <= cmd_n_i;
                        k_r <= cmd_k_i;
                        accumulate_r <= cmd_accumulate_i;
                        a_owner_r <= A_OWNER_TRACKING ? cmd_a_owner_i : 3'b000;
                        issue_count_r <= {K_W{1'b0}};
                        feed_count_r <= {K_W{1'b0}};
                        flush_count_r <= {FLUSH_W{1'b0}};
                        protocol_error_r <= 1'b0;
                        current_first_feed_r <= 1'b1;
                        state_r <= S_FETCH;
                    end
                end
                S_FETCH: begin
                    if (rd_capture_w)
                        issue_count_r <= issue_count_r + 1'b1;
                    if (rd0_rsp_valid_i ^ rd1_rsp_valid_i)
                        protocol_error_r <= 1'b1;
                    if (feed_fire_w) begin
                        current_first_feed_r <= 1'b0;
                        feed_count_r <= feed_count_r + 1'b1;
                        if (feed_count_r + 1'b1 == k_r) begin
                            if (roll_promote_w) begin
                                // Retire command N through the boundary wave and
                                // immediately begin command N+1 on the same MACs.
                                roll_valid_r <= 1'b1;
                                roll_inflight_r <= 1'b0;
                                roll_count_r <= {FLUSH_W{1'b0}};
                                roll_limit_r <= flush_limit_w;
                                roll_tag_r <= tag_r;
                                roll_dst_bank_r <= dst_bank_r;
                                roll_dst_base_r <= dst_base_r;
                                roll_m_r <= m_r;
                                roll_n_r <= n_r;
                                roll_accumulate_r <= accumulate_r;
                                roll_protocol_error_r <= protocol_error_r;

                                tag_r <= next_tag_r;
                                src0_bank_r <= next_src0_bank_r;
                                src1_bank_r <= next_src1_bank_r;
                                dst_bank_r <= next_dst_bank_r;
                                src0_base_r <= next_src0_base_r;
                                src1_base_r <= next_src1_base_r;
                                dst_base_r <= next_dst_base_r;
                                m_r <= next_m_r;
                                n_r <= next_n_r;
                                k_r <= next_k_r;
                                accumulate_r <= next_accumulate_r;
                        a_owner_r <= next_a_owner_r;
                                next_valid_r <= 1'b0;
                                issue_count_r <= next_prefetch_count_r +
                                    (rd_next_prefetch_capture_w ? 1'b1 : 1'b0);
                                next_prefetch_count_r <= {K_W{1'b0}};
                                feed_count_r <= {K_W{1'b0}};
                                flush_count_r <= {FLUSH_W{1'b0}};
                                protocol_error_r <= 1'b0;
                                current_first_feed_r <= 1'b1;
                                state_r <= S_FETCH;
                            end else begin
                                flush_count_r <= {FLUSH_W{1'b0}};
                                state_r <= S_FLUSH;
                            end
                        end
                    end
                end
                S_FLUSH: begin
                    if (flush_count_r + 1'b1 >= flush_limit_w) begin
                        state_r <= S_DWAIT;
                    end else begin
                        flush_count_r <= flush_count_r + 1'b1;
                    end
                end
                S_DWAIT: begin
                    if (normal_snapshot_fire_w)
                        state_r <= S_IDLE;
                end
                default: state_r <= S_IDLE;
            endcase

            // Drain-slot lifetime and metadata transfer. A same-cycle old
            // completion + new snapshot keeps shadow_valid_r asserted.
            if (done_fire_w && !snapshot_fire_w)
                shadow_valid_r <= 1'b0;
            if (snapshot_fire_w) begin
                shadow_valid_r <= 1'b1;
                drain_issue_done_r <= 1'b0;
                drain_tag_r <= roll_snapshot_fire_w ? roll_tag_r : tag_r;
                drain_dst_bank_r <= roll_snapshot_fire_w ? roll_dst_bank_r : dst_bank_r;
                drain_dst_base_r <= roll_snapshot_fire_w ? roll_dst_base_r : dst_base_r;
                drain_m_r <= roll_snapshot_fire_w ? roll_m_r : m_r;
                drain_n_r <= roll_snapshot_fire_w ? roll_n_r : n_r;
                drain_accumulate_r <= roll_snapshot_fire_w ? roll_accumulate_r : accumulate_r;
                drain_protocol_error_r <= roll_snapshot_fire_w ? roll_protocol_error_r : protocol_error_r;
                drain_count_r <= {DRAIN_W{1'b0}};
                drain_row_r <= 5'b0;
                drain_group_r <= 3'b0;
            end

            // Old-C request/response queues.  The total reservation count
            // prevents fixed-latency responses from overflowing the output FIFO.
            if (acc_rd_fire_w) begin
                acc_pending_data_r[acc_pending_tail_r] <= mesh_drain_data_w;
                acc_pending_row_r[acc_pending_tail_r] <= drain_dst_base_r + mesh_drain_index_w;
                acc_pending_tail_r <= acc_pending_tail_r + 1'b1;
            end
            if (acc_rsp_fire_w) begin
                acc_out_data_r[acc_out_tail_r] <= add_p4_32(
                    acc_pending_data_r[acc_pending_head_r],acc_rd_rsp_data_i);
                acc_out_row_r[acc_out_tail_r] <= acc_pending_row_r[acc_pending_head_r];
                acc_pending_head_r <= acc_pending_head_r + 1'b1;
                acc_out_tail_r <= acc_out_tail_r + 1'b1;
            end
            if (acc_wr_fire_w)
                acc_out_head_r <= acc_out_head_r + 1'b1;
            case ({acc_rd_fire_w,acc_rsp_fire_w})
                2'b10: acc_pending_count_r <= acc_pending_count_r + 1'b1;
                2'b01: acc_pending_count_r <= acc_pending_count_r - 1'b1;
                default: acc_pending_count_r <= acc_pending_count_r;
            endcase
            case ({acc_rsp_fire_w,acc_wr_fire_w})
                2'b10: acc_out_count_r <= acc_out_count_r + 1'b1;
                2'b01: acc_out_count_r <= acc_out_count_r - 1'b1;
                default: acc_out_count_r <= acc_out_count_r;
            endcase

            // One-entry registered P4 egress removes the shadow-select -> BRAM
            // path and supports one result stripe per cycle after fill.
            case ({drain_capture_w,direct_wr_fire_w})
                2'b10,2'b11: begin
                    wr_buf_valid_r <= 1'b1;
                    wr_buf_data_r <= mesh_drain_data_w;
                    wr_buf_row_r <= drain_dst_base_r + mesh_drain_index_w;
                end
                2'b01: wr_buf_valid_r <= 1'b0;
                default: wr_buf_valid_r <= wr_buf_valid_r;
            endcase

            // A new snapshot is accepted only after the old drain reports done;
            // place queue initialization after all push/pop cases so it has priority.
            if (snapshot_fire_w) begin
                wr_buf_valid_r <= 1'b0;
                acc_pending_head_r <= {ACC_PTR_W{1'b0}};
                acc_pending_tail_r <= {ACC_PTR_W{1'b0}};
                acc_pending_count_r <= {(ACC_PTR_W+1){1'b0}};
                acc_out_head_r <= {ACC_PTR_W{1'b0}};
                acc_out_tail_r <= {ACC_PTR_W{1'b0}};
                acc_out_count_r <= {(ACC_PTR_W+1){1'b0}};
            end

            if (drain_capture_w || acc_rd_fire_w) begin
                if (ACTIVE_SHAPE) begin
                    if (active_drain_last_w) begin
                        drain_issue_done_r <= 1'b1;
                    end else if (drain_group_r + 1'b1 == active_group_count_w) begin
                        drain_group_r <= 3'b0;
                        drain_row_r <= drain_row_r + 1'b1;
                    end else begin
                        drain_group_r <= drain_group_r + 1'b1;
                    end
                end else begin
                    if (drain_count_r == DRAIN_COUNT-1)
                        drain_issue_done_r <= 1'b1;
                    else
                        drain_count_r <= drain_count_r + 1'b1;
                end
            end

`ifndef SYNTHESIS
            if (mesh_clear_w && feed_fire_w)
                $fatal(1,"GEMM registered mesh clear overlapped a valid feed");
            if (cmd_queue_w && next_valid_r)
                $fatal(1,"GEMM lookahead command overflow");
            if (snapshot_fire_w && shadow_valid_r && !done_fire_w)
                $fatal(1,"GEMM shadow snapshot overflow");
            if (acc_rsp_fire_w && (acc_pending_count_r == 0))
                $fatal(1,"GEMM accumulation response without pending stripe");
            if (acc_rsp_fire_w && (acc_out_count_r == ACC_FIFO_DEPTH) && !acc_wr_fire_w)
                $fatal(1,"GEMM accumulation output FIFO overflow");
`endif
        end
    end
endmodule
