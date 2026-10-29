`timescale 1ns/1ps
module upper_enable_minimal(
  input wire [2:0] mirror_re,
  input wire [2:0][10:0] mirror_ra,
  output wire [17:0] s_re
);
  for (genvar b=0; b<18; b++) begin: bank
    localparam C=b/6, S=(b%6)/2;
    assign s_re[b]=mirror_re[C] && (mirror_ra[C] >> 9)==S;
  end
endmodule

// Isolate the production generate expression from RAM and all phase logic.
module tb_upper_enable_minimal;
  logic [2:0] mirror_re=0;
  logic [2:0][10:0] mirror_ra=0;
  wire [17:0] s_re;
  upper_enable_minimal dut(.*);
  initial begin
    #10;
    mirror_re[0]=1;
    #1;
    $display("UPPER_MIN partial re=%b ra=%h s_re=%h",mirror_re,mirror_ra,s_re);
    if (s_re !== 18'h00003) $fatal(1,"partial write enable not propagated");
    #9;
    mirror_re=3'b010;
    mirror_ra[1]=512;
    #1;
    $display("UPPER_MIN whole re=%b ra=%h s_re=%h",mirror_re,mirror_ra,s_re);
    if (s_re !== 18'h00300) $fatal(1,"whole write enable not propagated");
    $display("UPPER_ENABLE_MINIMAL_PASS");
    $finish;
  end
endmodule
