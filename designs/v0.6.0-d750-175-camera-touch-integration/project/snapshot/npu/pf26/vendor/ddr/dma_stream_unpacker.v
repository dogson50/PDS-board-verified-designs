`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// dma_stream_unpacker
// 将宽位宽拍数据拆包为窄位宽流数据。
// 约束：IN_DW 必须是 OUT_DW 的整数倍。
// -----------------------------------------------------------------------------
module dma_stream_unpacker #(
  parameter integer IN_DW  = 128,
  parameter integer OUT_DW = 32
) (
  input  wire                 clk,
  input  wire                 rst,

  input  wire                 in_valid,
  input  wire [IN_DW-1:0]     in_data,
  output wire                 in_ready,

  output wire                 out_valid,
  output wire [OUT_DW-1:0]    out_data,
  input  wire                 out_ready
);

  function integer clog2;
    input integer value;
    integer i;
    begin
      clog2 = 0;
      for (i = value - 1; i > 0; i = i >> 1)
        clog2 = clog2 + 1;
    end
  endfunction

  localparam integer WORDS_PER_BEAT = (IN_DW / OUT_DW);
  localparam integer IDX_W = (WORDS_PER_BEAT <= 1) ? 1 : clog2(WORDS_PER_BEAT);

  reg                 beat_valid;
  reg [IN_DW-1:0]     beat_data;
  reg [IDX_W-1:0]     beat_idx;

  assign in_ready  = ~beat_valid;
  assign out_valid = beat_valid;
  assign out_data  = beat_data[(beat_idx * OUT_DW) +: OUT_DW];

  always @(posedge clk or posedge rst) begin
    if (rst) begin
      beat_valid <= 1'b0;
      beat_data  <= {IN_DW{1'b0}};
      beat_idx   <= {IDX_W{1'b0}};
    end else begin
      if (!beat_valid) begin
        if (in_valid) begin
          beat_valid <= 1'b1;
          beat_data  <= in_data;
          beat_idx   <= {IDX_W{1'b0}};
        end
      end else if (out_ready) begin
        if (beat_idx == WORDS_PER_BEAT - 1) begin
          beat_valid <= 1'b0;
          beat_idx   <= {IDX_W{1'b0}};
        end else begin
          beat_idx   <= beat_idx + 1'b1;
        end
      end
    end
  end

endmodule

