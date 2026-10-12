`timescale 1ns/1ps
// 64-bit scratchpad-to-DMA Store engine.
//
// R2b removes the old single-outstanding read restriction.  A credit counter
// reserves one output-queue slot for every accepted scratchpad request, so the
// engine can issue one read per cycle while still tolerating arbitrary DMA
// backpressure without overflowing the non-backpressurable scratchpad response.
module bbl_store_engine64 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8,
    parameter integer OUTQ_DEPTH = 4
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 cmd_valid_i,
    output wire                 cmd_ready_o,
    input  wire [7:0]           cmd_tag_i,
    input  wire [BANK_W-1:0]    cmd_src_bank_i,
    input  wire [ADDR_W-1:0]    cmd_src_base_i,
    input  wire [31:0]          cmd_ext_addr_i,
    input  wire [15:0]          cmd_byte_count_i,

    output wire                 dma_wr_cmd_valid_o,
    input  wire                 dma_wr_cmd_ready_i,
    output wire [31:0]          dma_wr_cmd_addr_o,
    output wire [15:0]          dma_wr_cmd_bytes_o,

    output wire                 dma_wr_data_valid_o,
    input  wire                 dma_wr_data_ready_i,
    output wire [63:0]          dma_wr_data_o,
    output wire [7:0]           dma_wr_keep_o,
    output wire                 dma_wr_last_o,
    // Command-local write response error, sampled on accepted data beats.
    // It may be asserted only on the final beat by a conventional FDMA shim.
    input  wire                 dma_wr_error_i,

    output wire                 spad_rd_valid_o,
    input  wire                 spad_rd_ready_i,
    output wire [BANK_W-1:0]    spad_rd_bank_o,
    output wire [ADDR_W-1:0]    spad_rd_row_o,
    output wire                 spad_rd_half_o,
    input  wire                 spad_rsp_valid_i,
    input  wire [63:0]          spad_rsp_data_i,

    output wire                 done_valid_o,
    input  wire                 done_ready_i,
    output wire [7:0]           done_tag_o,
    output wire [1:0]           done_status_o,
    output wire                 busy_o
);
    localparam [1:0] S_IDLE=2'd0,S_CMD=2'd1,S_DATA=2'd2,S_DONE=2'd3;
    localparam integer OUTQ_CNT_W = $clog2(OUTQ_DEPTH+1);

    function automatic [7:0] final_keep_from_count;
        input [2:0] byte_remainder;
        begin
            case (byte_remainder)
                3'd0: final_keep_from_count = 8'hff;
                3'd1: final_keep_from_count = 8'h01;
                3'd2: final_keep_from_count = 8'h03;
                3'd3: final_keep_from_count = 8'h07;
                3'd4: final_keep_from_count = 8'h0f;
                3'd5: final_keep_from_count = 8'h1f;
                3'd6: final_keep_from_count = 8'h3f;
                default: final_keep_from_count = 8'h7f;
            endcase
        end
    endfunction

    reg [1:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] bank_r;
    reg [ADDR_W-1:0] base_r;
    reg [31:0] ext_addr_r;
    reg [15:0] byte_count_r;
    reg [12:0] total_beats_r;
    reg [12:0] issue_count_r;
    reg [12:0] response_count_r;
    reg [12:0] response_beats_left_r;
    reg        response_last_r;
    reg [7:0]  final_keep_r;
    reg [1:0]  status_r;
    // Number of accepted reads whose DMA beat has not yet retired.  This
    // includes requests in the arbiter/BRAM response pipeline and beats already
    // resident in the output FIFO, making it an end-to-end capacity credit.
    reg [OUTQ_CNT_W-1:0] reserved_count_r;

    wire [72:0] outq_in_data_w,outq_out_data_w;
    wire outq_in_ready_w,outq_out_valid_w;
    wire [OUTQ_CNT_W-1:0] outq_count_w;
    // Tail metadata follows the ordered response stream as registered state;
    // no response_count increment/compare remains on the FIFO input path.
    wire [7:0] rsp_keep_w = response_last_r ? final_keep_r : 8'hff;

    wire cmd_fire_w = cmd_valid_i && cmd_ready_o;
    wire dma_cmd_fire_w = dma_wr_cmd_valid_o && dma_wr_cmd_ready_i;
    wire spad_fire_w = spad_rd_valid_o && spad_rd_ready_i;
    wire data_fire_w = dma_wr_data_valid_o && dma_wr_data_ready_i;
    wire done_fire_w = done_valid_o && done_ready_i;

    // A same-cycle DMA retirement returns one credit immediately.  This keeps
    // steady-state issue at one 64-bit beat/cycle even when all credits are in
    // use.
    wire issue_credit_w = (reserved_count_r < OUTQ_DEPTH) || data_fire_w;

    assign cmd_ready_o = (state_r == S_IDLE);
    assign dma_wr_cmd_valid_o = (state_r == S_CMD);
    assign dma_wr_cmd_addr_o = ext_addr_r;
    assign dma_wr_cmd_bytes_o = byte_count_r;

    assign spad_rd_valid_o = (state_r == S_DATA) &&
                             (issue_count_r < total_beats_r) &&
                             issue_credit_w;
    assign spad_rd_bank_o = bank_r;
    assign spad_rd_row_o = base_r + issue_count_r[ADDR_W:1];
    assign spad_rd_half_o = issue_count_r[0];

    // The banked scratchpad now registers the selected host response.  This
    // FIFO therefore sees an FF-to-FIFO path rather than BRAM->8:1 mux->LUTRAM.
    assign outq_in_data_w = {response_last_r,rsp_keep_w,spad_rsp_data_i};
    bbl_fifo #(.WIDTH(73),.DEPTH(OUTQ_DEPTH)) u_out_fifo (
        .clk(clk),.rst_n(rst_n),
        .in_valid_i(spad_rsp_valid_i),.in_ready_o(outq_in_ready_w),
        .in_data_i(outq_in_data_w),
        .out_valid_o(outq_out_valid_w),.out_ready_i(dma_wr_data_ready_i),
        .out_data_o(outq_out_data_w),.count_o(outq_count_w)
    );
    assign dma_wr_data_valid_o = outq_out_valid_w;
    assign dma_wr_last_o = outq_out_data_w[72];
    assign dma_wr_keep_o = outq_out_data_w[71:64];
    assign dma_wr_data_o = outq_out_data_w[63:0];

    assign done_valid_o = (state_r == S_DONE);
    assign done_tag_o = tag_r;
    assign done_status_o = status_r;
    assign busy_o = (state_r != S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            tag_r <= 8'b0;
            bank_r <= {BANK_W{1'b0}};
            base_r <= {ADDR_W{1'b0}};
            ext_addr_r <= 32'b0;
            byte_count_r <= 16'b0;
            total_beats_r <= 13'b0;
            issue_count_r <= 13'b0;
            response_count_r <= 13'b0;
            response_beats_left_r <= 13'b0;
            response_last_r <= 1'b0;
            final_keep_r <= 8'hff;
            status_r <= 2'b0;
            reserved_count_r <= {OUTQ_CNT_W{1'b0}};
        end else begin
            if (spad_fire_w)
                issue_count_r <= issue_count_r + 1'b1;
            if (data_fire_w && dma_wr_error_i)
                status_r <= 2'd2;
            if (spad_rsp_valid_i) begin
                response_count_r <= response_count_r + 1'b1;
                if (!response_last_r) begin
                    response_beats_left_r <= response_beats_left_r - 1'b1;
                    response_last_r <= (response_beats_left_r == 13'd2);
                end
            end

            case ({spad_fire_w,data_fire_w})
                2'b10: reserved_count_r <= reserved_count_r + 1'b1;
                2'b01: reserved_count_r <= reserved_count_r - 1'b1;
                default: reserved_count_r <= reserved_count_r;
            endcase

            case (state_r)
                S_IDLE: if (cmd_fire_w) begin
                    tag_r <= cmd_tag_i;
                    bank_r <= cmd_src_bank_i;
                    base_r <= cmd_src_base_i;
                    ext_addr_r <= cmd_ext_addr_i;
                    byte_count_r <= cmd_byte_count_i;
                    total_beats_r <= ({1'b0,cmd_byte_count_i} + 7) >> 3;
                    issue_count_r <= 13'b0;
                    response_count_r <= 13'b0;
                    response_beats_left_r <= ({1'b0,cmd_byte_count_i} + 7) >> 3;
                    response_last_r <= (cmd_byte_count_i <= 16'd8);
                    final_keep_r <= final_keep_from_count(cmd_byte_count_i[2:0]);
                    status_r <= 2'b0;
                    reserved_count_r <= {OUTQ_CNT_W{1'b0}};
                    state_r <= S_CMD;
                end
                S_CMD: if (dma_cmd_fire_w) state_r <= S_DATA;
                S_DATA: if (data_fire_w && dma_wr_last_o) state_r <= S_DONE;
                S_DONE: if (done_fire_w) state_r <= S_IDLE;
                default: state_r <= S_IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n && spad_rsp_valid_i && !outq_in_ready_w)
            $fatal(1,"BBL_STORE response overflow despite reserved credit");
        if (rst_n && response_count_r > issue_count_r)
            $fatal(1,"BBL_STORE response count exceeded issued count");
        if (rst_n && reserved_count_r > OUTQ_DEPTH)
            $fatal(1,"BBL_STORE reserved credit overflow");
    end
`endif
endmodule
