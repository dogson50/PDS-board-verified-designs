`timescale 1ns/1ps
// Typed resident route/concat Ball.
//
// One command processes a row range in PIXEL16 layout.  CONCAT reads two
// source rows, extracts independently selected byte-lane ranges, and packs
// them into one destination row.  COPY_LANES reads only src0.  Every lane not
// explicitly produced is written as zero, which keeps downstream IM2COL input
// deterministic and avoids a read/modify/write path.
module bbl_route_engine128 #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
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
    input  wire [8:0]           cmd_rows_i,
    input  wire [4:0]           cmd_src0_channels_i,
    input  wire [4:0]           cmd_src1_channels_i,
    input  wire [3:0]           cmd_src0_lane_i,
    input  wire [3:0]           cmd_src1_lane_i,
    input  wire [3:0]           cmd_dst_lane_i,
    input  wire [1:0]           cmd_mode_i,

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
    localparam [1:0] MODE_CONCAT = 2'd0;
    localparam [1:0] MODE_COPY_LANES = 2'd1;
    localparam [2:0] S_IDLE=3'd0,S_READ=3'd1,S_WAIT=3'd2,S_WRITE=3'd3,S_DONE=3'd4;

    reg [2:0] state_r;
    reg [7:0] tag_r;
    reg [BANK_W-1:0] src0_bank_r,src1_bank_r,dst_bank_r;
    reg [ADDR_W-1:0] src0_base_r,src1_base_r,dst_base_r;
    reg [8:0] rows_r,row_r;
    reg [4:0] src0_channels_r,src1_channels_r;
    reg [3:0] src0_lane_r,src1_lane_r,dst_lane_r;
    reg [1:0] mode_r;
    reg [127:0] result_r;
    reg protocol_error_r;

    wire binary_w = (mode_r == MODE_CONCAT);
    wire cmd_fire_w = cmd_valid_i && cmd_ready_o;
    wire rd_fire_w = rd0_valid_o && rd0_ready_i && (!binary_w || (rd1_valid_o && rd1_ready_i));
    wire wr_fire_w = wr_valid_o && wr_ready_i;
    wire done_fire_w = done_valid_o && done_ready_i;

    function automatic [7:0] lane_byte;
        input [127:0] data;
        input [4:0] lane;
        begin lane_byte = data >> (lane * 8); end
    endfunction

    integer lane;
    reg [127:0] packed_w;
    always @* begin
        packed_w = 128'b0;
        for (lane=0; lane<16; lane=lane+1) begin
            if ((lane >= dst_lane_r) && (lane < (dst_lane_r + src0_channels_r)))
                packed_w[lane*8 +: 8] = lane_byte(rd0_rsp_data_i,
                    src0_lane_r + lane - dst_lane_r);
            else if (binary_w &&
                     (lane >= (dst_lane_r + src0_channels_r)) &&
                     (lane < (dst_lane_r + src0_channels_r + src1_channels_r)))
                packed_w[lane*8 +: 8] = lane_byte(rd1_rsp_data_i,
                    src1_lane_r + lane - dst_lane_r - src0_channels_r);
        end
    end

    assign cmd_ready_o = (state_r == S_IDLE);
    assign rd0_valid_o = (state_r == S_READ);
    assign rd1_valid_o = (state_r == S_READ) && binary_w;
    assign rd0_bank_o = src0_bank_r;
    assign rd1_bank_o = src1_bank_r;
    assign rd0_row_o = src0_base_r + row_r;
    assign rd1_row_o = src1_base_r + row_r;
    assign wr_valid_o = (state_r == S_WRITE);
    assign wr_bank_o = dst_bank_r;
    assign wr_row_o = dst_base_r + row_r;
    assign wr_data_o = result_r;
    assign wr_strb_o = 16'hffff;
    assign done_valid_o = (state_r == S_DONE);
    assign done_tag_o = tag_r;
    assign done_status_o = protocol_error_r ? 2'd2 : 2'd0;
    assign busy_o = (state_r != S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            tag_r <= 0;
            src0_bank_r <= 0; src1_bank_r <= 0; dst_bank_r <= 0;
            src0_base_r <= 0; src1_base_r <= 0; dst_base_r <= 0;
            rows_r <= 0; row_r <= 0;
            src0_channels_r <= 0; src1_channels_r <= 0;
            src0_lane_r <= 0; src1_lane_r <= 0; dst_lane_r <= 0;
            mode_r <= MODE_CONCAT;
            result_r <= 0;
            protocol_error_r <= 0;
        end else begin
            case (state_r)
                S_IDLE: if (cmd_fire_w) begin
                    tag_r <= cmd_tag_i;
                    src0_bank_r <= cmd_src0_bank_i;
                    src1_bank_r <= cmd_src1_bank_i;
                    dst_bank_r <= cmd_dst_bank_i;
                    src0_base_r <= cmd_src0_base_i;
                    src1_base_r <= cmd_src1_base_i;
                    dst_base_r <= cmd_dst_base_i;
                    rows_r <= cmd_rows_i;
                    row_r <= 0;
                    src0_channels_r <= cmd_src0_channels_i;
                    src1_channels_r <= cmd_src1_channels_i;
                    src0_lane_r <= cmd_src0_lane_i;
                    src1_lane_r <= cmd_src1_lane_i;
                    dst_lane_r <= cmd_dst_lane_i;
                    mode_r <= cmd_mode_i;
                    result_r <= 0;
                    protocol_error_r <= 0;
                    state_r <= S_READ;
                end
                S_READ: if (rd_fire_w) state_r <= S_WAIT;
                S_WAIT: begin
                    if (binary_w && (rd0_rsp_valid_i ^ rd1_rsp_valid_i))
                        protocol_error_r <= 1'b1;
                    if ((!binary_w && rd0_rsp_valid_i) ||
                        (binary_w && rd0_rsp_valid_i && rd1_rsp_valid_i)) begin
                        result_r <= packed_w;
                        state_r <= S_WRITE;
                    end
                end
                S_WRITE: if (wr_fire_w) begin
                    if (row_r + 1'b1 == rows_r)
                        state_r <= S_DONE;
                    else begin
                        row_r <= row_r + 1'b1;
                        state_r <= S_READ;
                    end
                end
                S_DONE: if (done_fire_w) state_r <= S_IDLE;
                default: state_r <= S_IDLE;
            endcase
        end
    end
endmodule
