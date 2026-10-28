`timescale 1ns/1ps
module tb_p125_c10_mac;
  reg clk=0,rst_n=0,feed=0,first=0;
  always #10 clk=~clk;
  reg signed [7:0] a0=0,b0=0,a1=0,b1=0;
  wire signed [31:0] s0,s1;
  bbl_mac2_s8_exact dut(.clk,.rst_n,.feed,.first,.a0,.b0,.a1,.b1,.s0,.s1,.canonical0(),.canonical1());
  integer expected0,expected1;
  task automatic run_case(input integer length,input integer mode);
    expected0=0;expected1=0;
    for(integer i=0;i<length;i++)begin
      @(negedge clk);feed=1;first=i==0;
      if(mode==0)begin a0=-128;b0=-128;a1=-128;b1=127;end
      else begin a0=8'(i*73+17);b0=8'(i*11-91);a1=8'(i*29-13);b1=8'(i*97+63);end
      expected0=expected0+integer'(a0)*integer'(b0);
      expected1=expected1+integer'(a1)*integer'(b1);
      if(mode==1&&i%7==3)begin @(negedge clk);feed=0;repeat(3)@(negedge clk);end
    end
    @(negedge clk);feed=0;first=0;
    repeat(5)@(negedge clk);
    if(s0!==expected0||s1!==expected1)$fatal(1,"Exact32 mismatch got=%0d,%0d expected=%0d,%0d",s0,s1,expected0,expected1);
  endtask
  initial begin
    repeat(5)@(negedge clk);rst_n=1;
    run_case(2304,0);run_case(2304,1);run_case(1,1);run_case(27,1);
    $display("P125_C10_MAC_GOLDEN_PASS signed_int8_exact32_wrap_stall_restart");$finish;
  end
  initial begin #1000000;$fatal(1,"MAC timeout");end
endmodule
