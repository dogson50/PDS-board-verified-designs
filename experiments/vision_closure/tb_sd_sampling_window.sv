`timescale 1ns/1ps
module sd_sampling_case #(parameter integer CASE_ID=0, parameter realtime DATA_DELAY_NS=3.0)
 (output reg passed=0);
 reg clk=0,rst_n=0,start=0;
 always #4 clk=~clk;
 tri1 cmd;
 tri1 [3:0] dat;
 wire sdclk,busy,ready,done,valid;
 wire [3:0] state;
 wire [1:0] card_type,data_state;
 wire [31:0] hs;
 wire [8:0] address;
 wire [7:0] data;
 integer commands,sectors,fd,count=0;
 reg [7:0] expected[0:511];
 string image;
 time last_sd_rise=0;
 integer measured_periods=0;
 sd_sectors_high #(.CLK_FREQ_HZ(125000000),.SD_DATA_CLK_HZ(50000000),
  .SD_IO_PIPELINE(1),.INIT_PRECLOCKS(8)) dut(
  .rstn(rst_n),.clk(clk),.sdclk(sdclk),.sdcmd(cmd),
  .sddat0(dat[0]),.sddat1(dat[1]),.sddat2(dat[2]),.sddat3(dat[3]),
  .card_stat(state),.card_type(card_type),.data_stat(data_state),.hs_status_o(hs),
  .rstart(start),.rsector(32'h2ae2),.rsector_count(8'd1),
  .rbusy(busy),.wait_to_read(ready),.rsector_done(done),
  .outen(valid),.outaddr(address),.outbyte(data));
 sd_file_card_model #(.DATA_DELAY_NS(DATA_DELAY_NS)) card(
  .clk(sdclk),.rst_n(rst_n),.cmd(cmd),.dat(dat),.commands(commands),.sectors(sectors));
 always @(posedge sdclk) if(hs[4]) begin
  if(last_sd_rise!=0) begin
   if($time-last_sd_rise!=32)$fatal(1,"SD pad period case=%0d period=%0t",CASE_ID,$time-last_sd_rise);
   measured_periods=measured_periods+1;
  end
  last_sd_rise=$time;
 end
 // Observe registered outputs after NBA, with no testbench drive on this edge.
 always @(negedge clk) if(rst_n&&valid) begin
  if(count>=512||address!==count[8:0]||data!==expected[count])
   $fatal(1,"SD sampling case=%0d tOD=%0f count=%0d addr=%0d got=%h expected=%h hs=%h",
    CASE_ID,DATA_DELAY_NS,count,address,data,expected[count],hs);
  count=count+1;
 end
 initial begin
  if(!$value$plusargs("SD_IMAGE=%s",image))$fatal(1,"missing SD image");
  fd=$fopen(image,"rb");
  if(!fd||$fseek(fd,'h2ae2*512,0)||$fread(expected,fd)!=512)$fatal(1,"independent sector oracle");
  repeat(10)@(negedge clk);rst_n=1;
  wait(ready);
  if(state!=11||hs[3:0]!=0||!hs[4]||!hs[20]||hs[11:8]!=1)
   $fatal(1,"CMD6 contract case=%0d state=%0d hs=%h",CASE_ID,state,hs);
  @(negedge clk);start=1;
  @(negedge clk);start=0;
  wait(done);@(negedge clk);
  if(count!=512||measured_periods<1024||commands!=13)
   $fatal(1,"sector/command/clock coverage case=%0d bytes=%0d commands=%0d",CASE_ID,count,commands);
  $display("SD_SAMPLING_CASE_PASS case=%0d tOD_ns=%0f bytes=%0d commands=%0d SD_period_ns=32 hs=%h",
   CASE_ID,DATA_DELAY_NS,count,commands,hs);
  passed=1;
 end
endmodule

module tb_sd_sampling_window;
 wire early_pass,late_pass;
 sd_sampling_case #(.CASE_ID(0),.DATA_DELAY_NS(3.0)) early(early_pass);
 sd_sampling_case #(.CASE_ID(1),.DATA_DELAY_NS(16.0)) late(late_pass);
 initial begin
  wait(early_pass&&late_pass);
  $display("SD_SAMPLING_WINDOW_PASS unchanged125MHz_PIPE1 CMD6_CHECK_SWITCH bytes=1024 tOD=3_and16ns");
  $finish;
 end
 initial begin #100000000;$fatal(1,"bounded SD sampling watchdog");end
endmodule
