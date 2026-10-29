`timescale 1ns/1ps
module tb_c10_capture_control;
  reg clock = 0;
  reg [1:0] state;
  reg defer, shadowValid, io_outReady;
  reg [4:0] retire;
  reg [31:0] data, baseline_q = 0, candidate_q = 0;
  wire lastPop = shadowValid & io_outReady & (&retire);
  wire _GEN_10 = ~shadowValid | lastPop;
  wire _GEN_11 = ~(&state) | defer | ~_GEN_10;
  wire capture_enable = ~_GEN_11;
  integer n, digit, value, captures = 0, holds = 0, unknowns = 0;
  reg [9:0] stimulus;

  always @(posedge clock) begin
    if (_GEN_11) begin end
    else baseline_q <= data;
    if (~capture_enable) begin end
    else candidate_q <= data;
  end

  initial begin
    // Exhaust the 0/1/X input space, including unknown capture decisions.
    for (n = 0; n < 59049; n = n + 1) begin
      clock = 0;
      value = n;
      for (digit = 0; digit < 10; digit = digit + 1) begin
        case (value % 3)
          0: stimulus[digit] = 1'b0;
          1: stimulus[digit] = 1'b1;
          2: stimulus[digit] = 1'bx;
        endcase
        value = value / 3;
      end
      {state, defer, shadowValid, io_outReady, retire} = stimulus;
      data = n ^ 32'h57a3c10f;
      #1;
      if (_GEN_11 !== ~capture_enable)
        $fatal(1, "Capture decision mismatch case=%0d", n);
      case (_GEN_11)
        1'b0: captures = captures + 1;
        1'b1: holds = holds + 1;
        default: unknowns = unknowns + 1;
      endcase
      clock = 1;
      #1;
      if (baseline_q !== candidate_q)
        $fatal(1, "Snapshot update mismatch case=%0d", n);
    end
    if (!captures || !holds || !unknowns)
      $fatal(1, "Missing four-state decision coverage");
    $display("PASS C10_CAPTURE_CONTROL cases=%0d capture=%0d hold=%0d unknown=%0d", n, captures, holds, unknowns);
    $finish;
  end
endmodule
