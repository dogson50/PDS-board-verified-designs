`timescale 1ns/1ps
// Fused INT32 accumulator post-processing Ball.
//
// Source layout is the native P4 GEMM drain layout: four 128-bit rows per
// output point, each row containing four signed INT32 channels. The parameter
// bank contains four rows of four signed INT32 bias values. One command emits
// one packed INT8 row per output point, ready to stay resident for the next
// convolution without a DDR round trip.
module bbl_requant_engine128 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8,
    // B1 reads only the P4 groups that contain active channels.
    parameter integer ACTIVE_GROUPS = 0
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src_bank_i,
    input  wire [BANK_W-1:0]    cmd_bias_bank_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src_base_i,
    input  wire [ADDR_W-1:0]    cmd_bias_base_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    input  wire [4:0]           cmd_m_i,
    input  wire [4:0]           cmd_n_i,
    input  wire [4:0]           cmd_shift_i,
    input  wire signed [7:0]    cmd_zero_point_i,
    input  wire signed [7:0]    cmd_clamp_min_i,
    input  wire signed [7:0]    cmd_clamp_max_i,
    input  wire                 cmd_relu_i,
    input  wire                 cmd_bias_enable_i,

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
    // S43: the legacy READ -> WAIT loop serialized every P4 group.  This
    // implementation issues one source/bias pair per clock, keeps ordered
    // responses in a one-stage arithmetic pipeline, assembles packed INT8 rows,
    // and decouples scratchpad writes with a four-row FIFO.  Group credits are
    // reserved at read issue time, so a temporarily busy write port cannot
    // overflow either the partial-row assembler or the result FIFO.
    localparam [1:0] S_IDLE=2'd0,S_RUN=2'd1,S_DONE=2'd2;
    localparam integer RESULT_DEPTH = 4;
    localparam integer RESULT_PTR_W = 2;

    reg [1:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] src_bank_r,bias_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src_base_r,bias_base_r,dst_base_r;
    reg [4:0] m_r,n_r,shift_r;
    reg signed [7:0] zero_point_r,clamp_min_r,clamp_max_r;
    // Precompute clamp thresholds in the shifted-accumulator domain once per
    // command.  The difference of two INT8 values is exactly signed 9-bit.
    reg signed [8:0] clamp_low_threshold_r,clamp_high_threshold_r;
    reg relu_r,protocol_error_r;
    // Keep one command-wide enable replica per quantization lane.  The four
    // controls are logically identical but physically local to their 32-bit
    // add/shift/clamp cones, avoiding one global source across all lanes.
    (* keep = "true", max_fanout = 16 *) reg bias_enable_lane0_r;
    (* keep = "true", max_fanout = 16 *) reg bias_enable_lane1_r;
    (* keep = "true", max_fanout = 16 *) reg bias_enable_lane2_r;
    (* keep = "true", max_fanout = 16 *) reg bias_enable_lane3_r;
    reg [2:0] groups_r;
    reg [6:0] total_groups_r;

    // Ordered read issue and response cursors.  Native P4 source addressing
    // always uses point*4+group even when inactive tail groups are skipped.
    reg [4:0] issue_point_r,rsp_point_r;
    reg [1:0] issue_group_r,rsp_group_r;
    reg [6:0] issue_count_r;
    reg [6:0] rsp_count_r;
    reg [6:0] inflight_count_r;

    // Use the existing BRAM-response boundary to absorb the first wide adder.
    // The following output stage therefore starts from four signed 33-bit
    // prebiased sums while retaining one-group/cycle throughput and latency.
    reg         quant_valid_r;
    reg [4:0]   quant_point_r;
    reg [1:0]   quant_group_r;
    reg signed [32:0] quant_sum0_r;
    reg signed [32:0] quant_sum1_r;
    reg signed [32:0] quant_sum2_r;
    reg signed [32:0] quant_sum3_r;

    reg [127:0] packed_row_r;
    reg [127:0] result_fifo_r [0:RESULT_DEPTH-1];
    reg [RESULT_PTR_W-1:0] result_wr_ptr_r,result_rd_ptr_r;
    reg [2:0] result_count_r;
    reg [4:0] write_count_r;
    // Incremental reservation state: issued groups that have not yet been
    // released by a completed row write.  Keeping this state directly avoids
    // rebuilding issue_count - write_count*groups in the global ready cone.
    reg [8:0] reserved_groups_r;

    function automatic [7:0] quantize_lane;
        input signed [32:0] prebiased_sum;
        input [4:0] shift;
        input signed [7:0] zero_point;
        input signed [7:0] clamp_min;
        input signed [7:0] clamp_max;
        input signed [8:0] clamp_low_threshold;
        input signed [8:0] clamp_high_threshold;
        input relu_en;
        reg signed [32:0] shifted;
        reg signed [8:0] shifted_narrow;
        reg signed [9:0] scaled_narrow;
        reg [8:0] positive_boundary_sum;
        reg [8:0] negative_zero_point_magnitude;
        reg scaled_positive_overflow;
        reg scaled_negative_overflow;
        begin
            if (relu_en && prebiased_sum[32]) shifted = 0;
            else shifted = prebiased_sum >>> shift;

            // Preserve the legacy signed-33-bit wrap behavior for the only
            // two overflow corners (possible only with shift==0).  Outside
            // those corners, comparisons can be moved before the narrow add.
            positive_boundary_sum =
                {1'b0,shifted[7:0]} + {1'b0,zero_point};
            negative_zero_point_magnitude =
                {1'b0,(~zero_point)} + 9'd1;
            scaled_positive_overflow =
                (shift == 0) && !shifted[32] && !zero_point[7] &&
                (&shifted[31:8]) && positive_boundary_sum[8];
            scaled_negative_overflow =
                (shift == 0) && shifted[32] && zero_point[7] &&
                (~|shifted[31:8]) &&
                ({1'b0,shifted[7:0]} < negative_zero_point_magnitude);

            // clamp_{min,max} - zero_point always lies in [-255,255].
            // Values outside signed 9-bit range therefore have an immediate
            // clamp result; only in-range values need narrow comparisons.
            if (scaled_positive_overflow) begin
                quantize_lane = clamp_min;
            end else if (scaled_negative_overflow) begin
                quantize_lane = clamp_max;
            end else if (!shifted[32] && |shifted[31:8]) begin
                quantize_lane = clamp_max;
            end else if (shifted[32] && ~&shifted[31:8]) begin
                quantize_lane = clamp_min;
            end else begin
                shifted_narrow = shifted[8:0];
                if (shifted_narrow < clamp_low_threshold)
                    quantize_lane = clamp_min;
                else if (shifted_narrow > clamp_high_threshold)
                    quantize_lane = clamp_max;
                else begin
                    scaled_narrow =
                        $signed({shifted_narrow[8],shifted_narrow}) +
                        $signed({{2{zero_point[7]}},zero_point});
                    quantize_lane = scaled_narrow[7:0];
                end
            end
        end
    endfunction

    wire [4:0] quant_col0_w={quant_group_r,2'b00};
    wire [4:0] quant_col1_w=quant_col0_w+1'b1;
    wire [4:0] quant_col2_w=quant_col0_w+2'd2;
    wire [4:0] quant_col3_w=quant_col0_w+2'd3;
    wire [7:0] q0_w=(quant_col0_w<n_r)?quantize_lane(quant_sum0_r,shift_r,zero_point_r,clamp_min_r,clamp_max_r,clamp_low_threshold_r,clamp_high_threshold_r,relu_r):8'b0;
    wire [7:0] q1_w=(quant_col1_w<n_r)?quantize_lane(quant_sum1_r,shift_r,zero_point_r,clamp_min_r,clamp_max_r,clamp_low_threshold_r,clamp_high_threshold_r,relu_r):8'b0;
    wire [7:0] q2_w=(quant_col2_w<n_r)?quantize_lane(quant_sum2_r,shift_r,zero_point_r,clamp_min_r,clamp_max_r,clamp_low_threshold_r,clamp_high_threshold_r,relu_r):8'b0;
    wire [7:0] q3_w=(quant_col3_w<n_r)?quantize_lane(quant_sum3_r,shift_r,zero_point_r,clamp_min_r,clamp_max_r,clamp_low_threshold_r,clamp_high_threshold_r,relu_r):8'b0;
    wire [31:0] quant_group_data_w={q3_w,q2_w,q1_w,q0_w};
    wire quant_group_last_w=(quant_group_r+1'b1>=groups_r);

    reg [127:0] assembled_row_w;
    always @* begin
        assembled_row_w=packed_row_r;
        case(quant_group_r)
            2'd0: assembled_row_w[31:0]=quant_group_data_w;
            2'd1: assembled_row_w[63:32]=quant_group_data_w;
            2'd2: assembled_row_w[95:64]=quant_group_data_w;
            default: assembled_row_w[127:96]=quant_group_data_w;
        endcase
    end

    // RESULT_DEPTH is four, so the reservation limit is only a shift.
    // The registered reservation count is updated from the same read/write
    // handshakes that drove the legacy count/subtract expression.
    wire [8:0] groups_per_fifo_w = {4'b0,groups_r,2'b00};
    wire group_credit_w = (reserved_groups_r < groups_per_fifo_w);

    assign cmd_ready_o=(state_r==S_IDLE);
    assign rd0_valid_o=(state_r==S_RUN)&&(issue_count_r<total_groups_r)&&group_credit_w;
    assign rd1_valid_o=rd0_valid_o;
    wire rd_fire_w=rd0_valid_o&&rd1_valid_o&&rd0_ready_i&&rd1_ready_i;
    wire pair_rsp_w=rd0_rsp_valid_i&&rd1_rsp_valid_i;
    wire quant_fire_w=quant_valid_r;
    wire result_push_w=quant_fire_w&&quant_group_last_w;

    assign rd0_bank_o=src_bank_r;
    assign rd1_bank_o=bias_bank_r;
    assign rd0_row_o=src_base_r+(issue_point_r<<2)+issue_group_r;
    assign rd1_row_o=bias_base_r+issue_group_r;

    assign wr_valid_o=(state_r==S_RUN)&&(result_count_r!=0);
    assign wr_bank_o=dst_bank_r;
    assign wr_row_o=dst_base_r+write_count_r;
    assign wr_data_o=result_fifo_r[result_rd_ptr_r];
    assign wr_strb_o=16'hffff;
    wire wr_fire_w=wr_valid_o&&wr_ready_i;

    assign done_valid_o=(state_r==S_DONE);
    assign done_tag_o=tag_r;
    assign done_status_o=protocol_error_r?2'd2:2'd0;
    assign busy_o=(state_r!=S_IDLE);
    wire cmd_fire_w=cmd_valid_i&&cmd_ready_o;
    wire done_fire_w=done_valid_o&&done_ready_i;

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state_r<=S_IDLE;tag_r<=0;src_bank_r<=0;bias_bank_r<=0;dst_bank_r<=0;
            src_base_r<=0;bias_base_r<=0;dst_base_r<=0;m_r<=0;n_r<=0;shift_r<=0;
            zero_point_r<=0;clamp_min_r<=0;clamp_max_r<=0;
            clamp_low_threshold_r<=0;clamp_high_threshold_r<=0;
            relu_r<=0;
            bias_enable_lane0_r<=0;bias_enable_lane1_r<=0;
            bias_enable_lane2_r<=0;bias_enable_lane3_r<=0;
            protocol_error_r<=0;groups_r<=0;total_groups_r<=0;
            issue_point_r<=0;issue_group_r<=0;issue_count_r<=0;
            rsp_point_r<=0;rsp_group_r<=0;rsp_count_r<=0;inflight_count_r<=0;
            quant_valid_r<=0;quant_point_r<=0;quant_group_r<=0;
            quant_sum0_r<=0;quant_sum1_r<=0;quant_sum2_r<=0;quant_sum3_r<=0;
            packed_row_r<=0;result_wr_ptr_r<=0;result_rd_ptr_r<=0;
            result_count_r<=0;write_count_r<=0;reserved_groups_r<=0;
        end else begin
            case(state_r)
                S_IDLE: if(cmd_fire_w) begin
                    tag_r<=cmd_tag_i;src_bank_r<=cmd_src_bank_i;bias_bank_r<=cmd_bias_bank_i;
                    dst_bank_r<=cmd_dst_bank_i;src_base_r<=cmd_src_base_i;
                    bias_base_r<=cmd_bias_base_i;dst_base_r<=cmd_dst_base_i;
                    m_r<=cmd_m_i;n_r<=cmd_n_i;shift_r<=cmd_shift_i;
                    zero_point_r<=cmd_zero_point_i;clamp_min_r<=cmd_clamp_min_i;
                    clamp_max_r<=cmd_clamp_max_i;
                    clamp_low_threshold_r<=
                        $signed({cmd_clamp_min_i[7],cmd_clamp_min_i}) -
                        $signed({cmd_zero_point_i[7],cmd_zero_point_i});
                    clamp_high_threshold_r<=
                        $signed({cmd_clamp_max_i[7],cmd_clamp_max_i}) -
                        $signed({cmd_zero_point_i[7],cmd_zero_point_i});
                    relu_r<=cmd_relu_i;
                    bias_enable_lane0_r<=cmd_bias_enable_i;
                    bias_enable_lane1_r<=cmd_bias_enable_i;
                    bias_enable_lane2_r<=cmd_bias_enable_i;
                    bias_enable_lane3_r<=cmd_bias_enable_i;
                    protocol_error_r<=0;
                    groups_r<=ACTIVE_GROUPS ? ((cmd_n_i+5'd3)>>2) : 3'd4;
                    total_groups_r<=cmd_m_i*(ACTIVE_GROUPS ? ((cmd_n_i+5'd3)>>2) : 3'd4);
                    issue_point_r<=0;issue_group_r<=0;issue_count_r<=0;
                    rsp_point_r<=0;rsp_group_r<=0;rsp_count_r<=0;inflight_count_r<=0;
                    quant_valid_r<=0;quant_point_r<=0;quant_group_r<=0;
                    packed_row_r<=0;result_wr_ptr_r<=0;result_rd_ptr_r<=0;
                    result_count_r<=0;write_count_r<=0;reserved_groups_r<=0;
                    state_r<=((cmd_m_i==0)||(cmd_n_i==0))?S_DONE:S_RUN;
                end

                S_RUN: begin
                    if(rd_fire_w) begin
                        issue_count_r<=issue_count_r+1'b1;
                        if(issue_group_r+1'b1>=groups_r) begin
                            issue_group_r<=0;
                            issue_point_r<=issue_point_r+1'b1;
                        end else issue_group_r<=issue_group_r+1'b1;
                    end

                    // Capture the ordered BRAM pair into the arithmetic stage.
                    if(pair_rsp_w) begin
                        quant_valid_r<=1'b1;
                        quant_point_r<=rsp_point_r;
                        quant_group_r<=rsp_group_r;
                        quant_sum0_r <=
                            $signed({rd0_rsp_data_i[31],rd0_rsp_data_i[31:0]}) +
                            (bias_enable_lane0_r ?
                             $signed({rd1_rsp_data_i[31],rd1_rsp_data_i[31:0]}) : 33'sd0);
                        quant_sum1_r <=
                            $signed({rd0_rsp_data_i[63],rd0_rsp_data_i[63:32]}) +
                            (bias_enable_lane1_r ?
                             $signed({rd1_rsp_data_i[63],rd1_rsp_data_i[63:32]}) : 33'sd0);
                        quant_sum2_r <=
                            $signed({rd0_rsp_data_i[95],rd0_rsp_data_i[95:64]}) +
                            (bias_enable_lane2_r ?
                             $signed({rd1_rsp_data_i[95],rd1_rsp_data_i[95:64]}) : 33'sd0);
                        quant_sum3_r <=
                            $signed({rd0_rsp_data_i[127],rd0_rsp_data_i[127:96]}) +
                            (bias_enable_lane3_r ?
                             $signed({rd1_rsp_data_i[127],rd1_rsp_data_i[127:96]}) : 33'sd0);
                        rsp_count_r<=rsp_count_r+1'b1;
                        if(rsp_group_r+1'b1>=groups_r) begin
                            rsp_group_r<=0;
                            rsp_point_r<=rsp_point_r+1'b1;
                        end else rsp_group_r<=rsp_group_r+1'b1;
                    end else quant_valid_r<=1'b0;

                    if(quant_fire_w) begin
                        if(quant_group_last_w) begin
                            result_fifo_r[result_wr_ptr_r]<=assembled_row_w;
                            result_wr_ptr_r<=result_wr_ptr_r+1'b1;
                            packed_row_r<=0;
                        end else packed_row_r<=assembled_row_w;
                    end

                    if(wr_fire_w) begin
                        result_rd_ptr_r<=result_rd_ptr_r+1'b1;
                        write_count_r<=write_count_r+1'b1;
                        if(write_count_r+1'b1==m_r) state_r<=S_DONE;
                    end

                    case({rd_fire_w,wr_fire_w})
                        2'b10: reserved_groups_r<=reserved_groups_r+9'd1;
                        2'b01: reserved_groups_r<=reserved_groups_r-{6'b0,groups_r};
                        2'b11: reserved_groups_r<=reserved_groups_r+9'd1-{6'b0,groups_r};
                        default: reserved_groups_r<=reserved_groups_r;
                    endcase

                    case({rd_fire_w,pair_rsp_w})
                        2'b10: inflight_count_r<=inflight_count_r+1'b1;
                        2'b01: inflight_count_r<=inflight_count_r-1'b1;
                        default: inflight_count_r<=inflight_count_r;
                    endcase
                    case({result_push_w,wr_fire_w})
                        2'b10: result_count_r<=result_count_r+1'b1;
                        2'b01: result_count_r<=result_count_r-1'b1;
                        default: result_count_r<=result_count_r;
                    endcase

                    if(rd0_rsp_valid_i^rd1_rsp_valid_i) protocol_error_r<=1'b1;
                end

                S_DONE: if(done_fire_w) state_r<=S_IDLE;
                default:state_r<=S_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    // Simulation-only equivalence oracle for the S82 localization.  This keeps
    // the removed multiplier/subtractor out of synthesis while checking that
    // the incremental state is cycle-identical to the legacy reservation math.
    wire [8:0] legacy_groups_written_w = write_count_r * groups_r;
    wire [8:0] legacy_reserved_groups_w =
        {2'b0,issue_count_r} - legacy_groups_written_w;

    always @(posedge clk) begin
        if(rst_n&&state_r==S_RUN) begin
            if(reserved_groups_r!==legacy_reserved_groups_w)
                $fatal(1,"REQUANT incremental reservation diverged from legacy credit");
            if(pair_rsp_w&&(inflight_count_r==0))
                $fatal(1,"REQUANT response without an outstanding read");
            if(result_push_w&&!wr_fire_w&&(result_count_r==RESULT_DEPTH))
                $fatal(1,"REQUANT result FIFO overflow");
            if(wr_fire_w&&(result_count_r==0))
                $fatal(1,"REQUANT result FIFO underflow");
            if(rd0_rsp_valid_i!==rd1_rsp_valid_i)
                $fatal(1,"REQUANT scratchpad response pair lost atomicity");
            if(quant_fire_w&&(quant_point_r>=m_r))
                $fatal(1,"REQUANT response point out of range");
        end
    end
`endif
endmodule

