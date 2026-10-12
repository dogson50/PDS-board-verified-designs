`timescale 1ns/1ps
module bbl_npu_core #(
    parameter integer BANKS = 8,
    parameter integer DEPTH = 256,
    parameter integer CMD_DEPTH = 8,
    parameter integer COMP_DEPTH = 8,
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,

    // 64-bit coarse descriptor: opcode/tag/banks/bases/M/N/K.
    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [63:0]          cmd_desc_i,

    output wire                 completion_valid_o,
    input  wire                 completion_ready_i,
    output wire [7:0]           completion_tag_o,
    output wire [1:0]           completion_status_o,

    // 64-bit host/DMA access to 128-bit scratchpad rows.
    input  wire                 host_valid_i,
    output wire                 host_ready_o,
    input  wire                 host_write_i,
    input  wire [BANK_W-1:0]    host_bank_i,
    input  wire [ADDR_W-1:0]    host_row_i,
    input  wire                 host_half_i,
    input  wire [63:0]          host_wdata_i,
    input  wire [7:0]           host_wstrb_i,
    output wire                 host_rvalid_o,
    output wire [63:0]          host_rdata_o,

    output wire                 compute_busy_o,
    output wire [63:0]          compute_active_cycles_o,
    output wire [BANKS-1:0]     bank_rd_busy_o,
    output wire [BANKS-1:0]     bank_wr_busy_o
);
    localparam [3:0] OP_GEMM = 4'h1;

    wire [63:0] cmdq_data_w;
    wire cmdq_valid_w,cmdq_pop_w;
    wire [$clog2(CMD_DEPTH+1)-1:0] cmdq_count_w;
    bbl_fifo #(.WIDTH(64),.DEPTH(CMD_DEPTH)) u_cmd_fifo (
        .clk(clk),.rst_n(rst_n),
        .in_valid_i(cmd_valid_i),.in_ready_o(cmd_ready_o),.in_data_i(cmd_desc_i),
        .out_valid_o(cmdq_valid_w),.out_ready_i(cmdq_pop_w),.out_data_o(cmdq_data_w),
        .count_o(cmdq_count_w)
    );

    // One-entry registered dispatch stage. The R1 baseline decoded directly
    // from the asynchronous LUTRAM FIFO head and could drive the completion
    // FIFO write enable in the same cycle. Registering the descriptor here
    // makes FIFO access, decode/hazard checking, and execution distinct stages.
    // Deliberately do not consume/refill in one cycle: static legality must not
    // feed back into the clock-enable of this 64-bit register.
    reg         dispatch_valid_r;
    reg [63:0]  dispatch_desc_r;
    wire        dispatch_consume_w;
    wire        dispatch_load_w = cmdq_valid_w && !dispatch_valid_r;
    assign cmdq_pop_w = dispatch_load_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dispatch_valid_r <= 1'b0;
            dispatch_desc_r  <= 64'b0;
        end else begin
            case ({dispatch_load_w,dispatch_consume_w})
                2'b10: begin
                    dispatch_valid_r <= 1'b1;
                    dispatch_desc_r  <= cmdq_data_w;
                end
                2'b01: dispatch_valid_r <= 1'b0;
                2'b11: begin
                    dispatch_valid_r <= 1'b1;
                    dispatch_desc_r  <= cmdq_data_w;
                end
                default: dispatch_valid_r <= dispatch_valid_r;
            endcase
        end
    end

    wire [3:0] head_opcode_w;
    wire [7:0] head_tag_w;
    wire [BANK_W-1:0] head_src0_bank_w,head_src1_bank_w,head_dst_bank_w;
    wire [ADDR_W-1:0] head_src0_base_w,head_src1_base_w,head_dst_base_w;
    wire [4:0] head_m_w,head_n_w;
    wire [ADDR_W:0] head_k_w;
    assign {head_opcode_w,head_tag_w,head_src0_bank_w,head_src1_bank_w,head_dst_bank_w,
            head_src0_base_w,head_src1_base_w,head_dst_base_w,
            head_m_w,head_n_w,head_k_w} = dispatch_desc_r;

    wire [ADDR_W+1:0] src0_end_w = {2'b0,head_src0_base_w} + head_k_w;
    wire [ADDR_W+1:0] src1_end_w = {2'b0,head_src1_base_w} + head_k_w;
    wire [ADDR_W+1:0] dst_end_w  = {2'b0,head_dst_base_w} + 64;
    wire banks_alias_w = (head_src0_bank_w == head_src1_bank_w) ||
                         (head_src0_bank_w == head_dst_bank_w) ||
                         (head_src1_bank_w == head_dst_bank_w);
    wire head_illegal_w = (head_opcode_w != OP_GEMM) ||
                          (head_m_w == 0) || (head_m_w > 16) ||
                          (head_n_w == 0) || (head_n_w > 16) ||
                          (head_k_w == 0) || (head_k_w > DEPTH) ||
                          banks_alias_w ||
                          (src0_end_w > DEPTH) || (src1_end_w > DEPTH) ||
                          (dst_end_w > DEPTH);

    wire scoreboard_hazard_w;
    wire scoreboard_grant_w;
    wire issue_fire_w;
    wire engine_done_fire_w;
    reg [BANK_W-1:0] active_src0_bank_r,active_src1_bank_r,active_dst_bank_r;

    // Static descriptor validation and execution scheduling are separate stages.
    // A legal raw descriptor is first copied into this issue register.  The
    // potentially long opcode/range/alias checks therefore cannot fan out into
    // the GEMM engine state and drain enables in the same cycle.
    reg        validated_valid_r;
    reg [63:0] validated_desc_r;
    wire       validated_consume_w = scoreboard_grant_w;
    wire       validated_slot_ready_w = !validated_valid_r;
    wire       validated_load_w = dispatch_valid_r && !head_illegal_w &&
                                  validated_slot_ready_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            validated_valid_r <= 1'b0;
            validated_desc_r  <= 64'b0;
        end else begin
            case ({validated_load_w,validated_consume_w})
                2'b10,2'b11: begin
                    validated_valid_r <= 1'b1;
                    validated_desc_r  <= dispatch_desc_r;
                end
                2'b01: validated_valid_r <= 1'b0;
                default: validated_valid_r <= validated_valid_r;
            endcase
        end
    end

    // The scoreboard only feeds this registered grant/launch boundary.  It no
    // longer reaches the execution engine command input combinationally.
    wire [3:0] query_opcode_w;
    wire [7:0] query_tag_w;
    wire [BANK_W-1:0] query_src0_bank_w,query_src1_bank_w,query_dst_bank_w;
    wire [ADDR_W-1:0] query_src0_base_w,query_src1_base_w,query_dst_base_w;
    wire [4:0] query_m_w,query_n_w;
    wire [ADDR_W:0] query_k_w;
    assign {query_opcode_w,query_tag_w,query_src0_bank_w,query_src1_bank_w,query_dst_bank_w,
            query_src0_base_w,query_src1_base_w,query_dst_base_w,
            query_m_w,query_n_w,query_k_w} = validated_desc_r;

    reg        launch_valid_r;
    reg [63:0] launch_desc_r;
    wire       launch_consume_w = issue_fire_w;
    wire       launch_slot_ready_w = !launch_valid_r;
    assign scoreboard_grant_w = validated_valid_r && !scoreboard_hazard_w &&
                                launch_slot_ready_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            launch_valid_r <= 1'b0;
            launch_desc_r  <= 64'b0;
        end else begin
            case ({scoreboard_grant_w,launch_consume_w})
                2'b10,2'b11: begin
                    launch_valid_r <= 1'b1;
                    launch_desc_r  <= validated_desc_r;
                end
                2'b01: launch_valid_r <= 1'b0;
                default: launch_valid_r <= launch_valid_r;
            endcase
        end
    end

    wire [3:0] issue_opcode_w;
    wire [7:0] issue_tag_w;
    wire [BANK_W-1:0] issue_src0_bank_w,issue_src1_bank_w,issue_dst_bank_w;
    wire [ADDR_W-1:0] issue_src0_base_w,issue_src1_base_w,issue_dst_base_w;
    wire [4:0] issue_m_w,issue_n_w;
    wire [ADDR_W:0] issue_k_w;
    assign {issue_opcode_w,issue_tag_w,issue_src0_bank_w,issue_src1_bank_w,issue_dst_bank_w,
            issue_src0_base_w,issue_src1_base_w,issue_dst_base_w,
            issue_m_w,issue_n_w,issue_k_w} = launch_desc_r;

    bbl_bank_scoreboard #(.BANKS(BANKS),.BANK_W(BANK_W),.MAX_READERS(CMD_DEPTH)) u_scoreboard (
        .clk(clk),.rst_n(rst_n),
        .query_valid_i(validated_valid_r),
        .query_src0_bank_i(query_src0_bank_w),.query_src1_bank_i(query_src1_bank_w),
        .query_dst_bank_i(query_dst_bank_w),.query_hazard_o(scoreboard_hazard_w),
        .alloc_valid_i(scoreboard_grant_w),
        .alloc_src0_bank_i(query_src0_bank_w),.alloc_src1_bank_i(query_src1_bank_w),
        .alloc_dst_bank_i(query_dst_bank_w),
        .complete_valid_i(engine_done_fire_w),
        .complete_src0_bank_i(active_src0_bank_r),.complete_src1_bank_i(active_src1_bank_r),
        .complete_dst_bank_i(active_dst_bank_r),
        .rd_busy_mask_o(bank_rd_busy_o),.wr_busy_mask_o(bank_wr_busy_o)
    );

    wire spad_rd0_valid_w,spad_rd0_ready_w,spad_rd0_rsp_valid_w;
    wire [BANK_W-1:0] spad_rd0_bank_w;
    wire [ADDR_W-1:0] spad_rd0_row_w;
    wire [127:0] spad_rd0_rsp_data_w;
    wire spad_rd1_valid_w,spad_rd1_ready_w,spad_rd1_rsp_valid_w;
    wire [BANK_W-1:0] spad_rd1_bank_w;
    wire [ADDR_W-1:0] spad_rd1_row_w;
    wire [127:0] spad_rd1_rsp_data_w;
    wire spad_wr_valid_w,spad_wr_ready_w;
    wire [BANK_W-1:0] spad_wr_bank_w;
    wire [ADDR_W-1:0] spad_wr_row_w;
    wire [127:0] spad_wr_data_w;
    wire [15:0] spad_wr_strb_w;

    bbl_banked_scratchpad #(.BANKS(BANKS),.DEPTH(DEPTH),.BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_spad (
        .clk(clk),.rst_n(rst_n),
        .host_valid_i(host_valid_i),.host_ready_o(host_ready_o),.host_write_i(host_write_i),
        .host_bank_i(host_bank_i),.host_row_i(host_row_i),.host_half_i(host_half_i),
        .host_wdata_i(host_wdata_i),.host_wstrb_i(host_wstrb_i),
        .host_rvalid_o(host_rvalid_o),.host_rdata_o(host_rdata_o),
        .rd0_valid_i(spad_rd0_valid_w),.rd0_ready_o(spad_rd0_ready_w),
        .rd0_bank_i(spad_rd0_bank_w),.rd0_row_i(spad_rd0_row_w),
        .rd0_rsp_valid_o(spad_rd0_rsp_valid_w),.rd0_rsp_data_o(spad_rd0_rsp_data_w),
        .rd1_valid_i(spad_rd1_valid_w),.rd1_ready_o(spad_rd1_ready_w),
        .rd1_bank_i(spad_rd1_bank_w),.rd1_row_i(spad_rd1_row_w),
        .rd1_rsp_valid_o(spad_rd1_rsp_valid_w),.rd1_rsp_data_o(spad_rd1_rsp_data_w),
        .wr_valid_i(spad_wr_valid_w),.wr_ready_o(spad_wr_ready_w),
        .wr_bank_i(spad_wr_bank_w),.wr_row_i(spad_wr_row_w),
        .wr_data_i(spad_wr_data_w),.wr_strb_i(spad_wr_strb_w)
    );

    wire engine_cmd_ready_w;
    wire engine_cmd_valid_w = launch_valid_r;
    wire engine_done_valid_w,engine_done_ready_w;
    wire [7:0] engine_done_tag_w;
    wire [1:0] engine_done_status_w;

    bbl_gemm_engine #(.ROWS(16),.COLS(16),.BANKS(BANKS),.DEPTH(DEPTH),
                      .BANK_W(BANK_W),.ADDR_W(ADDR_W)) u_gemm (
        .clk(clk),.rst_n(rst_n),
        .cmd_valid_i(engine_cmd_valid_w),.cmd_ready_o(engine_cmd_ready_w),
        .cmd_tag_i(issue_tag_w),
        .cmd_src0_bank_i(issue_src0_bank_w),.cmd_src1_bank_i(issue_src1_bank_w),
        .cmd_dst_bank_i(issue_dst_bank_w),
        .cmd_src0_base_i(issue_src0_base_w),.cmd_src1_base_i(issue_src1_base_w),
        .cmd_dst_base_i(issue_dst_base_w),.cmd_m_i(issue_m_w),.cmd_n_i(issue_n_w),.cmd_k_i(issue_k_w),
        .done_valid_o(engine_done_valid_w),.done_ready_i(engine_done_ready_w),
        .done_tag_o(engine_done_tag_w),.done_status_o(engine_done_status_w),
        .rd0_valid_o(spad_rd0_valid_w),.rd0_ready_i(spad_rd0_ready_w),
        .rd0_bank_o(spad_rd0_bank_w),.rd0_row_o(spad_rd0_row_w),
        .rd0_rsp_valid_i(spad_rd0_rsp_valid_w),.rd0_rsp_data_i(spad_rd0_rsp_data_w),
        .rd1_valid_o(spad_rd1_valid_w),.rd1_ready_i(spad_rd1_ready_w),
        .rd1_bank_o(spad_rd1_bank_w),.rd1_row_o(spad_rd1_row_w),
        .rd1_rsp_valid_i(spad_rd1_rsp_valid_w),.rd1_rsp_data_i(spad_rd1_rsp_data_w),
        .wr_valid_o(spad_wr_valid_w),.wr_ready_i(spad_wr_ready_w),
        .wr_bank_o(spad_wr_bank_w),.wr_row_o(spad_wr_row_w),
        .wr_data_o(spad_wr_data_w),.wr_strb_o(spad_wr_strb_w),
        .busy_o(compute_busy_o),.active_cycles_o(compute_active_cycles_o)
    );
    assign issue_fire_w = engine_cmd_valid_w && engine_cmd_ready_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active_src0_bank_r <= {BANK_W{1'b0}};
            active_src1_bank_r <= {BANK_W{1'b0}};
            active_dst_bank_r <= {BANK_W{1'b0}};
        end else if (issue_fire_w) begin
            active_src0_bank_r <= issue_src0_bank_w;
            active_src1_bank_r <= issue_src1_bank_w;
            active_dst_bank_r <= issue_dst_bank_w;
        end
    end

    wire [9:0] compq_in_data_w;
    wire compq_in_valid_w,compq_in_ready_w;
    wire [9:0] compq_out_data_w;
    wire compq_out_valid_w;
    wire [$clog2(COMP_DEPTH+1)-1:0] compq_count_w;

    // Invalid descriptors enter a one-entry registered response stage. This
    // deliberately prevents a command-FIFO pointer from reaching the
    // completion-FIFO write enable through decode and arbitration logic.
    reg        reject_pending_valid_r;
    reg [7:0]  reject_pending_tag_r;
    wire reject_send_fire_w = reject_pending_valid_r &&
                              !engine_done_valid_w && compq_in_ready_w;
    wire reject_stage_ready_w = !reject_pending_valid_r || reject_send_fire_w;
    wire reject_stage_fire_w = dispatch_valid_r && head_illegal_w &&
                               reject_stage_ready_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reject_pending_valid_r <= 1'b0;
            reject_pending_tag_r   <= 8'b0;
        end else begin
            case ({reject_stage_fire_w,reject_send_fire_w})
                2'b10,2'b11: begin
                    reject_pending_valid_r <= 1'b1;
                    reject_pending_tag_r   <= head_tag_w;
                end
                2'b01: reject_pending_valid_r <= 1'b0;
                default: reject_pending_valid_r <= reject_pending_valid_r;
            endcase
        end
    end

    assign dispatch_consume_w = validated_load_w || reject_stage_fire_w;
    assign compq_in_valid_w = engine_done_valid_w || reject_pending_valid_r;
    assign compq_in_data_w = engine_done_valid_w ?
                             {engine_done_tag_w,engine_done_status_w} :
                             {reject_pending_tag_r,2'd1};
    assign engine_done_ready_w = compq_in_ready_w;
    assign engine_done_fire_w = engine_done_valid_w && engine_done_ready_w;

    bbl_fifo #(.WIDTH(10),.DEPTH(COMP_DEPTH)) u_completion_fifo (
        .clk(clk),.rst_n(rst_n),
        .in_valid_i(compq_in_valid_w),.in_ready_o(compq_in_ready_w),.in_data_i(compq_in_data_w),
        .out_valid_o(compq_out_valid_w),.out_ready_i(completion_ready_i),
        .out_data_o(compq_out_data_w),.count_o(compq_count_w)
    );
    assign completion_valid_o = compq_out_valid_w;
    assign completion_tag_o = compq_out_data_w[9:2];
    assign completion_status_o = compq_out_data_w[1:0];
endmodule

