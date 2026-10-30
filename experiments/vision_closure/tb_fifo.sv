`timescale 1ns/1ps
module tb_fifo;
 reg wr_clk=0,rd_clk=0,wr_rst_n=0,rd_rst_n=0,wr_en=0,rd_en=0;
 always #4 wr_clk=~wr_clk;
 always #5.3 rd_clk=~rd_clk;
 reg [272:0] wr_data=0;
 wire [272:0] rd_data;
 wire wr_full,wr_overflow,rd_valid,rd_empty;
 async_fifo_gray #(.DATA_WIDTH(273),.ADDR_WIDTH(3)) dut(.*);
 reg [272:0] reference[0:4095];
 time written_at[0:7];
 integer produced=0,consumed=0,wraps=0,stalls=0,read_checks=0,donefile;
 reg [3:0] prev_wgray=0,prev_rgray=0;
 reg expected_valid=0;
 reg [272:0] expected_data=0;
 reg [31:0] wseed=32'hdea11957,rseed=32'hb1249517;
 always @(negedge wr_clk) if(wr_rst_n)begin
  wseed=(wseed<<1)^((wseed[31])?32'h00400007:0);
  wr_en=produced<2000 && (wseed[2:0]!=0);
  wr_data={17'(produced),{8{32'(produced^32'h1a2b3456)}}};
 end
 always @(negedge rd_clk) if(rd_rst_n)begin
  rseed=(rseed<<1)^((rseed[31])?32'h00400007:0);
  rd_en=rseed[2:0]!=0;
 end
 always @(posedge wr_clk)if(wr_rst_n)begin
  if(!$onehot0(dut.wr_gray^prev_wgray))$fatal(1,"write Gray transition");prev_wgray=dut.wr_gray;
  if(wr_en&&!wr_full)begin
   if(produced-consumed>=8)$fatal(1,"overwrite unread data");
   reference[produced]=wr_data;written_at[dut.wr_bin[2:0]]=$time;produced++;
   if(dut.wr_bin[2:0]==7)wraps++;
  end
  if(wr_en&&wr_full)stalls++;
 end
 always @(posedge rd_clk)if(rd_rst_n)begin
  if(!$onehot0(dut.rd_gray^prev_rgray))$fatal(1,"read Gray transition");prev_rgray=dut.rd_gray;
  expected_valid=rd_en&&!rd_empty;
  if(expected_valid)begin
   if(consumed>=produced)$fatal(1,"unpublished read");
   // Two pointer flops plus read gating must precede payload sampling.
   if($time-written_at[dut.rd_bin[2:0]]<21)$fatal(1,"payload not stable before read");
   expected_data=reference[consumed];consumed++;read_checks++;
  end
 end
 always @(negedge rd_clk)if(rd_rst_n)begin
  if(rd_valid!==expected_valid)$fatal(1,"read valid mismatch");
  if(expected_valid&&rd_data!==expected_data)$fatal(1,"payload ordering/data mismatch");
 end
 initial begin
  repeat(6)@(negedge wr_clk);wr_rst_n=1;
  repeat(3)@(negedge rd_clk);rd_rst_n=1;
  wait(consumed==2000);repeat(12)@(negedge rd_clk);
  if(produced!=2000||!rd_empty||wraps<200||stalls==0||read_checks!=2000)$fatal(1,"FIFO coverage");
  $display("CLOSURE_FIFO_PASS words=%0d wraps=%0d full_stalls=%0d multibit_ownership=1",consumed,wraps,stalls);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"CLOSURE_FIFO_PASS");$fclose(donefile);$finish;
 end
 initial begin #100000;$fatal(1,"FIFO timeout");end
endmodule
