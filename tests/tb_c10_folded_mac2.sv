`timescale 1ns/1ps
module tb_c10_folded_mac2;
 GTP_GRS GRS_INST(.GRS_N(1'b1));
 reg clk=0,rst_n=0,valid=0,first=0;
 always #10 clk=~clk;
 reg signed[7:0]a0=0,a1=0,b0=0,b1=0;
 wire ready,busy,ref_busy;
 wire[1:0][1:0][31:0]actual,reference;
 integer expected[2][2];integer compares=0,packets=0,cycle=0;
 c10_folded_mac2 dut(.clk,.rst_n,.in_valid(valid),.first,.in_ready(ready),.busy,
  .a_row0(a0),.a_row1(a1),.b_col0(b0),.b_col1(b1),.canonical(actual));
 c10_folded_mac2_baseline ref_dut(.clk,.rst_n,.in_valid(valid&&ready),.first,.in_ready(),.busy(ref_busy),
  .a_row0(a0),.a_row1(a1),.b_col0(b0),.b_col1(b1),.canonical(reference));
 always@(posedge clk)begin
  cycle++;
  if(rst_n&&valid&&ready)begin
   packets++;
   if(first)begin
    expected[0][0]=0;expected[0][1]=0;expected[1][0]=0;expected[1][1]=0;
   end
   expected[0][0]+=$signed(a0)*$signed(b0);expected[0][1]+=$signed(a0)*$signed(b1);
   expected[1][0]+=$signed(a1)*$signed(b0);expected[1][1]+=$signed(a1)*$signed(b1);
  end
 end
 task automatic packet(input integer k,input integer pattern,input integer fresh);
  begin
   @(negedge clk);valid=1;first=fresh;
   a0=pattern==1?-128:pattern==2?127:8'(k*43+17);
   a1=pattern==1?127:pattern==2?-128:8'(k*17-99);
   b0=pattern==0?8'(k*23+51):-128;
   b1=pattern==0?8'(k*31-13):127;
   @(posedge clk);while(!ready)@(posedge clk);
   @(negedge clk);valid=0;
  end
 endtask
 task automatic check;
  begin
   wait(!busy&&!ref_busy);@(negedge clk);
   for(integer row=0;row<2;row++)for(integer lane=0;lane<2;lane++)begin
    // Production exact_retire_decode subtracts the low24 sign from high8.
    // Canonical storage is wrap-count + low24, not a raw signed32 value.
    if(actual[row][lane]!==reference[row][lane]||
       (actual[row][lane]-(actual[row][lane][23]?32'h01000000:32'd0))!==expected[row][lane])
     $fatal(1,"MAC mismatch row=%0d lane=%0d actual=%h baseline=%h expected=%h",row,lane,actual[row][lane],reference[row][lane],expected[row][lane]);
    compares++;
   end
  end
 endtask
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  for(integer pattern=0;pattern<3;pattern++)begin
   for(integer test=0;test<4;test++)begin
    integer count;
    count=test==0?1:test==1?2:test==2?33:2304;
    for(integer k=0;k<count;k++)begin
     packet(k,pattern,k==0);
     if(pattern==0&&k%11==0)repeat(3)@(negedge clk);
    end
    check();
   end
  end
  // Continuation without clearing must retain all four virtual accumulators.
  for(integer k=0;k<64;k++)packet(k,0,0);
  check();
  // Reset aborts a half-consumed packet, no stale product may leak into next.
  @(negedge clk);valid=1;first=1;a0=-128;a1=-128;b0=-128;b1=-128;
  @(posedge clk);@(negedge clk);rst_n=0;valid=0;
  repeat(3)@(negedge clk);rst_n=1;
  packet(77,0,1);check();
  begin integer f;
   f=$fopen("qualification.done","w");$fwrite(f,"C10_FOLDED_MAC_PASS");$fclose(f);
  end
  $display("C10_FOLDED_MAC_PASS comparisons=%0d accepted_packets=%0d cycles=%0d signed24_wrap_both_directions=1 reset_mid_packet=1",compares,packets,cycle);
  $finish;
 end
 initial begin #1000000;$fatal(1,"folded MAC watchdog");end
endmodule
