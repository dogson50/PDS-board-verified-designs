`timescale 1ns/1ps
module tb_video_diag_cdc;
 reg clk=0,reset_n=0,request=0;always #3.7 clk=~clk;
 reg [31:0] value=0;wire ack;wire [32*7-1:0] held;
 always @(posedge clk)if(!reset_n)value<=0;else value<=value+1;
 vision_diag_bank #(.E(1),.S(3)) dut(.clk,.reset_n,.request,.events(1'b1),
  .state_words({~value,value^32'h55aa33cc,value}),.ack,.held);
 reg [32*7-1:0] previous;
 integer fd;
 initial begin
  #31;reset_n=1;#101;
  for(integer k=0;k<30;k++)begin
   #11.1;request=~request;wait(ack==request);#0.2;
   if(held[32*5+:32]!=(held[32*4+:32]^32'h55aa33cc) ||
      held[32*6+:32]!=~held[32*4+:32])$fatal(1,"torn bundled snapshot");
   previous=held;#49.3;
   if(previous!==held)$fatal(1,"held bank changed without request");
  end
  // Reset abandons a request and cancels stale held data/ACK.
  request=~request;#1.1;reset_n=0;request=0;#3;
  if(ack!==0 || held!==0)$fatal(1,"reset did not cancel mailbox");
  #41;reset_n=1;#60;request=1;wait(ack);#1;
  if(held[32*6+:32]!=~held[32*4+:32])$fatal(1,"post-reset torn bank");
  $display("DIAG_CDC_PASS snapshots=31 held_stable=30 async_reset=1 correlated_words=1");
  fd=$fopen("tb_video_diag_cdc.done","w");$fdisplay(fd,"tb_video_diag_cdc_PASS");$fclose(fd);$finish;
 end
 initial begin #10000;$fatal(1,"CDC watchdog");end
endmodule
