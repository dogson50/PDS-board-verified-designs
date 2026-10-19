`timescale 1ns/1ps

module uisetvbuf #(
  parameter integer BUF_DELAY = 1,
  parameter integer BUF_LENTH = 3
) (
  input  wire [7:0] I_bufn,
  output wire [7:0] O_bufn
);

  assign O_bufn = (I_bufn < BUF_DELAY) ?
                  (BUF_LENTH - BUF_DELAY + I_bufn) :
                  (I_bufn - BUF_DELAY);

endmodule
