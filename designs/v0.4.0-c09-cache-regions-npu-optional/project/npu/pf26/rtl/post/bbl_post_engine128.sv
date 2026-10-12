`timescale 1ns/1ps
module bbl_post_engine128 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src_bank_i,
    input  wire [BANK_W-1:0]    cmd_src1_bank_i,
    input  wire [BANK_W-1:0]    cmd_dst_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src_base_i,
    input  wire [ADDR_W-1:0]    cmd_src1_base_i,
    input  wire [ADDR_W-1:0]    cmd_dst_base_i,
    input  wire [8:0]           cmd_rows_i,
    input  wire [1:0]           cmd_mode_i,

    // Source 0.  The legacy names are retained so the R2 wrapper remains
    // source compatible; this is read port 0 in the R3 core.
    output wire                 rd_valid_o,
    input  wire                 rd_ready_i,
    output wire [BANK_W-1:0]    rd_bank_o,
    output wire [ADDR_W-1:0]    rd_row_o,
    input  wire                 rd_rsp_valid_i,
    input  wire [127:0]         rd_rsp_data_i,

    // Source 1 is used only by mode 2 (native P4 INT32 add).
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
    // S42: the old READ -> WAIT -> WRITE loop serialized every scratchpad row
    // and consumed roughly five clocks/row with the registered BRAM path.
    // Keep up to four accepted reads/results in flight instead.  Scratchpad
    // reads, lane-wise post arithmetic and writes can now overlap while the
    // credit count guarantees that fixed-latency read responses are never
    // dropped when the write port is temporarily pre-empted by DMA.
    localparam [1:0] S_IDLE=2'd0,S_RUN=2'd1,S_DONE=2'd2;
    localparam [1:0] MODE_BYPASS=2'd0,MODE_RELU=2'd1,MODE_ADD32=2'd2;
    localparam integer RESULT_DEPTH = 4;
    localparam integer RESULT_PTR_W = 2;

    reg [1:0] state_r;
    reg [7:0] tag_r;
    reg [8:0] rows_r;
    reg [8:0] issue_count_r;
    reg [8:0] write_count_r;
    reg [BANK_W-1:0] src_bank_r,src1_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src_base_r,src1_base_r,dst_base_r;
    reg [1:0] mode_r;

    reg [127:0] result_fifo_r [0:RESULT_DEPTH-1];
    reg [RESULT_PTR_W-1:0] result_wr_ptr_r,result_rd_ptr_r;
    reg [2:0] result_count_r;

    function automatic [31:0] relu32;
        input [31:0] x;
        begin relu32 = x[31] ? 32'b0 : x; end
    endfunction

    function automatic [31:0] add32;
        input [31:0] a;
        input [31:0] b;
        reg signed [31:0] a_s,b_s;
        begin
            a_s = a;
            b_s = b;
            add32 = a_s + b_s;
        end
    endfunction

    wire add_mode_w = (mode_r == MODE_ADD32);
    // S33: issue_count - write_count is the exact number of result rows that
    // have been accepted but not retired. It already includes both physical
    // reads in flight and rows buffered in result_fifo_r, so a separate
    // response/ready-driven inflight counter is redundant and creates a long
    // cross-engine timing cone.
    wire [9:0] reserved_slots_w = {1'b0,issue_count_r} -
                                  {1'b0,write_count_r};
    wire result_space_w = (reserved_slots_w < RESULT_DEPTH);

    // Source pairs are accepted atomically.  A credit is consumed when the
    // read is accepted and returned only after its result has been written.
    assign rd_valid_o = (state_r == S_RUN) && (issue_count_r < rows_r) &&
                        result_space_w;
    assign rd1_valid_o = rd_valid_o && add_mode_w;
    wire read_fire_w = rd_valid_o && rd_ready_i &&
                       (!add_mode_w || rd1_ready_i);

    // Both scratchpad read ports have identical registered latency.  ADD32
    // responses therefore arrive as an atomic pair and preserve issue order.
    wire pair_rsp_w = rd_rsp_valid_i && (!add_mode_w || rd1_rsp_valid_i);
    wire [127:0] bypass_relu_w = (mode_r == MODE_RELU) ?
        {relu32(rd_rsp_data_i[127:96]),relu32(rd_rsp_data_i[95:64]),
         relu32(rd_rsp_data_i[63:32]),relu32(rd_rsp_data_i[31:0])} :
        rd_rsp_data_i;
    wire [127:0] add_result_w = {
        add32(rd_rsp_data_i[127:96],rd1_rsp_data_i[127:96]),
        add32(rd_rsp_data_i[95:64], rd1_rsp_data_i[95:64]),
        add32(rd_rsp_data_i[63:32], rd1_rsp_data_i[63:32]),
        add32(rd_rsp_data_i[31:0],  rd1_rsp_data_i[31:0])
    };
    wire [127:0] response_result_w = add_mode_w ? add_result_w : bypass_relu_w;

    assign wr_valid_o = (state_r == S_RUN) && (result_count_r != 0);
    wire wr_fire_w = wr_valid_o && wr_ready_i;
    wire cmd_fire_w = cmd_valid_i && cmd_ready_o;
    wire done_fire_w = done_valid_o && done_ready_i;

    assign cmd_ready_o = (state_r == S_IDLE);
    assign rd_bank_o = src_bank_r;
    assign rd_row_o = src_base_r + issue_count_r[ADDR_W-1:0];
    assign rd1_bank_o = src1_bank_r;
    assign rd1_row_o = src1_base_r + issue_count_r[ADDR_W-1:0];
    assign wr_bank_o = dst_bank_r;
    assign wr_row_o = dst_base_r + write_count_r[ADDR_W-1:0];
    assign wr_data_o = result_fifo_r[result_rd_ptr_r];
    assign wr_strb_o = 16'hffff;
    assign done_valid_o = (state_r == S_DONE);
    assign done_tag_o = tag_r;
    assign done_status_o = 2'b0;
    assign busy_o = (state_r != S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            tag_r <= 8'b0;
            rows_r <= 9'b0;
            issue_count_r <= 9'b0;
            write_count_r <= 9'b0;
            src_bank_r <= {BANK_W{1'b0}};
            src1_bank_r <= {BANK_W{1'b0}};
            dst_bank_r <= {BANK_W{1'b0}};
            src_base_r <= {ADDR_W{1'b0}};
            src1_base_r <= {ADDR_W{1'b0}};
            dst_base_r <= {ADDR_W{1'b0}};
            mode_r <= MODE_BYPASS;
            result_wr_ptr_r <= {RESULT_PTR_W{1'b0}};
            result_rd_ptr_r <= {RESULT_PTR_W{1'b0}};
            result_count_r <= 3'b0;
        end else begin
            case (state_r)
                S_IDLE: if (cmd_fire_w) begin
                    tag_r <= cmd_tag_i;
                    rows_r <= cmd_rows_i;
                    issue_count_r <= 9'b0;
                    write_count_r <= 9'b0;
                    src_bank_r <= cmd_src_bank_i;
                    src1_bank_r <= cmd_src1_bank_i;
                    dst_bank_r <= cmd_dst_bank_i;
                    src_base_r <= cmd_src_base_i;
                    src1_base_r <= cmd_src1_base_i;
                    dst_base_r <= cmd_dst_base_i;
                    mode_r <= cmd_mode_i;
                    result_wr_ptr_r <= {RESULT_PTR_W{1'b0}};
                    result_rd_ptr_r <= {RESULT_PTR_W{1'b0}};
                    result_count_r <= 3'b0;
                    state_r <= (cmd_rows_i == 0) ? S_DONE : S_RUN;
                end

                S_RUN: begin
                    if (read_fire_w) issue_count_r <= issue_count_r + 1'b1;
                    if (pair_rsp_w) begin
                        result_fifo_r[result_wr_ptr_r] <= response_result_w;
                        result_wr_ptr_r <= result_wr_ptr_r + 1'b1;
                    end
                    if (wr_fire_w) begin
                        result_rd_ptr_r <= result_rd_ptr_r + 1'b1;
                        write_count_r <= write_count_r + 1'b1;
                        if (write_count_r + 1'b1 == rows_r)
                            state_r <= S_DONE;
                    end

                    case ({pair_rsp_w,wr_fire_w})
                        2'b10: result_count_r <= result_count_r + 1'b1;
                        2'b01: result_count_r <= result_count_r - 1'b1;
                        default: result_count_r <= result_count_r;
                    endcase
                end

                S_DONE: if (done_fire_w) state_r <= S_IDLE;
                default: state_r <= S_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n && state_r == S_RUN) begin
            if (pair_rsp_w && (issue_count_r == write_count_r))
                $fatal(1,"POST response without an outstanding read");
            if (pair_rsp_w && !wr_fire_w && (result_count_r == RESULT_DEPTH))
                $fatal(1,"POST result FIFO overflow");
            if (wr_fire_w && (result_count_r == 0))
                $fatal(1,"POST result FIFO underflow");
            if (add_mode_w && (rd_rsp_valid_i != rd1_rsp_valid_i))
                $fatal(1,"POST ADD32 scratchpad response pair lost atomicity");
        end
    end
`endif
endmodule
