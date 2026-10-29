`timescale 1ns/1ps
module tb_c10_paired_a;
 logic clk=0,rst_n=0,native_mode=0;
 always #5 clk=~clk;
 logic[1:0]wv=0,rv=0,mready=0;
 wire[1:0]wr,rr,mv,fence_ready,error;
 logic[8:0]wa=0,ra=0;
 logic[31:0]mask=0;
 logic[31:0][71:0]data=0;
 wire[1:0][31:0][71:0]result;
 logic[31:0][71:0]expected[0:255];
 logic[1:0]seen=0;
 integer cycles=0,reads=0,stalls=0;
 for(genvar f=0;f<2;f++)begin:dut
  paired_a_store #(.PAIRED(f)) storage(.clk,.rst_n,.native_mode,
   .w_valid(wv[f]),.w_ready(wr[f]),.w_addr(wa),.w_mask(mask),.w_data(data),
   .r_valid(rv[f]),.r_ready(rr[f]),.r_addr(ra),.m_valid(mv[f]),.m_ready(mready[f]),
   .m_data(result[f]),.fence_ready(fence_ready[f]),.protocol_error(error[f]));
 end
 always@(negedge clk)begin
  mready[0]=cycles%7>2;mready[1]=cycles%11>4;
 end
 always@(posedge clk)if(rst_n)begin
  cycles<=cycles+1;
  for(integer f=0;f<2;f++)begin
   if(mv[f]&&fence_ready[f])$fatal(1,"Fence ready while response pending");
   if(mv[f]&&!mready[f])stalls<=stalls+1;
   if(mv[f]&&mready[f])begin
    if(seen[f])$fatal(1,"duplicate response");
    if(result[f]!==expected[ra[7:0]])$fatal(1,"data mismatch paired=%0d native=%0d address=%0d",f,native_mode,ra);
    seen[f]<=1;
   end
  end
 end
 task automatic write_word(input integer addr,input integer salt,input logic[31:0]wm);
  begin
   wait(&fence_ready);@(negedge clk);wa=9'(addr);mask=wm;
   for(integer row=0;row<32;row++)begin
    data[row]={8'(salt+row),32'(salt*73+row*7+addr*13),32'(salt*31+row*19+addr*71)};
    if(wm[row])expected[addr][row]=native_mode?{54'd0,data[row][17:0]}:data[row];
   end
   wv=3;@(posedge clk);
   if(wr!==3)$fatal(1,"write acceptance");
   @(negedge clk);wv=0;wait(&fence_ready);
  end
 endtask
 task automatic read_word(input integer addr);
  begin
   wait(&fence_ready);@(negedge clk);ra=9'(addr);seen=0;rv=3;
   @(posedge clk);if(rr!==3)$fatal(1,"read acceptance");
   @(negedge clk);rv=0;wait(&seen);reads=reads+1;
   @(negedge clk);wait(&fence_ready);
  end
 endtask
 initial begin
  repeat(5)@(negedge clk);rst_n=1;
  for(integer phase=0;phase<2;phase++)begin
   native_mode=1'(phase);
   for(integer addr=0;addr<256;addr++)write_word(addr,phase+3,32'hffffffff);
   for(integer addr=0;addr<64;addr++)write_word(addr*3,addr+17,32'hf<<((addr%8)*4));
   for(integer addr=0;addr<256;addr++)read_word(addr);
   if(|error)$fatal(1,"unexpected protocol error");
  end
  wait(&fence_ready);@(negedge clk);wa=256;wv=3;
  @(negedge clk);wv=0;
  @(negedge clk);if(error!==3)$fatal(1,"invalid address undetected");
  rst_n=0;repeat(3)@(negedge clk);rst_n=1;
  @(negedge clk);if((|error)||(|mv)||fence_ready!==3)$fatal(1,"reset recovery");
  write_word(255,77,32'hffffffff);read_word(255);
  if(stalls==0)$fatal(1,"missing backpressure coverage");
  $display("C10_PAIRED_A_PORT_PASS reads=%0d stalls=%0d cycles=%0d modes=2 invalid_address=PASS reset=PASS",reads,stalls,cycles);
  $finish;
 end
 initial begin #1000000;$fatal(1,"paired A timeout");end
endmodule
