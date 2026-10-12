`timescale 1ns/1ps

// Packs a dense one-byte or RGB888 pixel stream into native 128-bit resident
// scratchpad rows.  Byte order in memory is R,G,B at increasing addresses.
// A 144-bit carry register preserves a pixel that crosses a 16-byte row.
module bbl_preprocess_packer128 #(
    parameter integer BANKS  = 8,
    parameter integer DEPTH  = 256,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 start_valid_i,
    output wire                 start_ready_o,
    input  wire [BANK_W-1:0]    dst_bank_i,
    input  wire [ADDR_W-1:0]    base_row_i,
    input  wire [1:0]           bytes_per_pixel_i,
    input  wire                 abort_i,

    input  wire                 s_valid_i,
    output wire                 s_ready_o,
    input  wire [23:0]          s_pixel_i,
    input  wire                 s_last_i,

    output wire                 wr_valid_o,
    input  wire                 wr_ready_i,
    output wire [BANK_W-1:0]    wr_bank_o,
    output wire [ADDR_W-1:0]    wr_row_o,
    output wire [127:0]         wr_data_o,
    output wire [15:0]          wr_strb_o,

    output wire                 busy_o,
    output reg                  done_valid_o
);
    reg active_r;
    reg input_done_r;
    reg [BANK_W-1:0] bank_r;
    reg [ADDR_W-1:0] row_r;
    reg [1:0] bytes_per_pixel_r;
    reg [143:0] buffer_r;
    reg [4:0] byte_count_r;

    wire flush_full_w = (byte_count_r >= 5'd16);
    wire flush_tail_w = input_done_r && (byte_count_r != 5'd0);
    wire flush_w = active_r && (flush_full_w || flush_tail_w);
    wire [23:0] pixel_bytes_w = (bytes_per_pixel_r == 2'd1) ?
                                {16'd0,s_pixel_i[23:16]} :
                                {s_pixel_i[7:0],s_pixel_i[15:8],s_pixel_i[23:16]};

    function automatic [15:0] keep_mask;
        input [4:0] count;
        reg [16:0] one;
        begin
            if (count >= 5'd16)
                keep_mask = 16'hffff;
            else begin
                one = 17'd1 << count;
                keep_mask = one[15:0] - 16'd1;
            end
        end
    endfunction

    assign start_ready_o = !active_r;
    assign s_ready_o = active_r && !input_done_r && !flush_w;
    assign wr_valid_o = flush_w;
    assign wr_bank_o = bank_r;
    assign wr_row_o = row_r;
    assign wr_data_o = buffer_r[127:0];
    assign wr_strb_o = keep_mask(byte_count_r);
    assign busy_o = active_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active_r <= 1'b0;
            input_done_r <= 1'b0;
            bank_r <= {BANK_W{1'b0}};
            row_r <= {ADDR_W{1'b0}};
            bytes_per_pixel_r <= 2'd3;
            buffer_r <= 144'd0;
            byte_count_r <= 5'd0;
            done_valid_o <= 1'b0;
        end else begin
            done_valid_o <= 1'b0;
            if (abort_i && active_r) begin
                active_r <= 1'b0;
                input_done_r <= 1'b0;
                buffer_r <= 144'd0;
                byte_count_r <= 5'd0;
                done_valid_o <= 1'b1;
            end else if (start_valid_i && start_ready_o) begin
                active_r <= 1'b1;
                input_done_r <= 1'b0;
                bank_r <= dst_bank_i;
                row_r <= base_row_i;
                bytes_per_pixel_r <= bytes_per_pixel_i;
                buffer_r <= 144'd0;
                byte_count_r <= 5'd0;
            end else if (active_r) begin
                if (wr_valid_o && wr_ready_i) begin
                    if (input_done_r && (byte_count_r <= 5'd16)) begin
                        active_r <= 1'b0;
                        input_done_r <= 1'b0;
                        buffer_r <= 144'd0;
                        byte_count_r <= 5'd0;
                        done_valid_o <= 1'b1;
                    end else begin
                        buffer_r <= buffer_r >> 128;
                        byte_count_r <= byte_count_r - 5'd16;
                        row_r <= row_r + {{(ADDR_W-1){1'b0}},1'b1};
                    end
                end else if (s_valid_i && s_ready_o) begin
                    buffer_r <= buffer_r | ({120'd0,pixel_bytes_w} << (byte_count_r * 8));
                    byte_count_r <= byte_count_r + bytes_per_pixel_r;
                    if (s_last_i)
                        input_done_r <= 1'b1;
                end
            end
        end
    end
endmodule
