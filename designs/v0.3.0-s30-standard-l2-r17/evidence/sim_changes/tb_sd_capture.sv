`timescale 1ns/1ps
module tb_sd_capture;
reg clk=0; always #2.5 clk=~clk;
reg rstn=0;
reg [15:0] divsel=15;
reg hs=0, reading=0, card_drive=0;
reg [3:0] dat=15;
reg cmd_bit=1;
wire ref_clk,dut_clk;
tri1 ref_cmd,dut_cmd;
assign ref_cmd=card_drive ? cmd_bit : 1'bz;
assign dut_cmd=card_drive ? cmd_bit : 1'bz;
wire re,de;
wire [8:0] ra,da;
wire [7:0] rb,db;
wire [3:0] rs,ds;
wire [1:0] rt,dt,rd,dd;
wire [31:0] rh,dh;
wire rbusy,dbusy,rwait,dwait,rdone,ddone;
sd_sectors_high_ref #(.CLK_FREQ_HZ(200000000),.SD_DATA_CLK_HZ(50000000),
 .SD_IO_PIPELINE(1),.INIT_PRECLOCKS(8)) refi(
 .rstn(rstn),.clk(clk),.sdclk(ref_clk),.sdcmd(ref_cmd),
 .sddat0(dat[0]),.sddat1(dat[1]),.sddat2(dat[2]),.sddat3(dat[3]),
 .card_stat(rs),.card_type(rt),.data_stat(rd),.hs_status_o(rh),
 .rstart(1'b0),.rsector(32'b0),.rsector_count(8'd9),
 .rbusy(rbusy),.wait_to_read(rwait),.rsector_done(rdone),.outen(re),.outaddr(ra),.outbyte(rb));
sd_sectors_high #(.CLK_FREQ_HZ(200000000),.SD_DATA_CLK_HZ(50000000),
 .SD_IO_PIPELINE(1),.INIT_PRECLOCKS(8)) dut(
 .rstn(rstn),.clk(clk),.sdclk(dut_clk),.sdcmd(dut_cmd),
 .sddat0(dat[0]),.sddat1(dat[1]),.sddat2(dat[2]),.sddat3(dat[3]),
 .card_stat(ds),.card_type(dt),.data_stat(dd),.hs_status_o(dh),
 .rstart(1'b0),.rsector(32'b0),.rsector_count(8'd9),
 .rbusy(dbusy),.wait_to_read(dwait),.rsector_done(ddone),.outen(de),.outaddr(da),.outbyte(db));
reg [7:0] bytes_fifo[0:10000];reg [8:0] addr_fifo[0:10000];integer wr=0,rdptr=0;
integer edges=0,samples=0,bytes_checked=0,blocks=0;
integer expected_addr=0;
reg payload_check=0;
reg [7:0] want_byte;
function [7:0] payload(input integer i);
 payload=(i*37) ^ (i>>2) ^ 8'hb7;
endfunction
always @(posedge clk) if(rstn) begin
 if(refi.sd_data_sample_ce && reading) begin
   if(refi.sd_dat !== dut.sd_dat) $fatal(1,"SD_SAMPLE_MISMATCH t=%t ref=%h dut=%h",$time,refi.sd_dat,dut.sd_dat);
   samples=samples+1;
 end
 #0.01;
 edges=edges+1;
 if({ref_clk,ref_cmd,rs,rt,rh,rbusy,rwait} !== {dut_clk,dut_cmd,ds,dt,dh,dbusy,dwait})
   $fatal(1,"SD_CONTROL_MISMATCH");
 if(re) begin bytes_fifo[wr]=rb; addr_fifo[wr]=ra;wr=wr+1;end
 if(de) begin
   if(rdptr>=wr || db!==bytes_fifo[rdptr] || da!==addr_fifo[rdptr]) $fatal(1,"SD_DELAYED_DATA_MISMATCH index=%d",rdptr);
   rdptr=rdptr+1;
 end
 if(re && payload_check) begin
   want_byte=payload(expected_addr);
   if(ra !== expected_addr[8:0] || rb !== want_byte)
     $fatal(1,"SD_PAYLOAD addr=%d expected_addr=%d byte=%h want=%h",ra,expected_addr,rb,want_byte);
   expected_addr=expected_addr+1;
   bytes_checked=bytes_checked+1;
 end
end
task reset;
 begin
   reading=0; hs=0; divsel=15; dat=15; card_drive=0;
   #1.137;rstn=0;#21.317;rstn=1;
   repeat(80) @(negedge clk);
 end
endtask
task send_nibble(input [3:0] n,input real delay_ns);
 begin
   @(posedge ref_clk); #(delay_ns); dat=n;
 end
endtask
task block(input real delay_ns);
 integer i;
 reg [7:0] b;
 begin
   repeat(8) @(posedge ref_clk);
   reading=1; expected_addr=0; payload_check=1;
   send_nibble(0,delay_ns);
   for(i=0;i<512;i=i+1) begin
     b=payload(i);send_nibble(b[7:4],delay_ns);send_nibble(b[3:0],delay_ns);
   end
   repeat(17) send_nibble(15,delay_ns);
   repeat(8) @(posedge ref_clk);
   if(expected_addr!=512) $fatal(1,"SD_BLOCK_LENGTH %d",expected_addr);
   blocks=blocks+1;payload_check=0;reading=0;
 end
endtask
integer epoch,i;
initial begin
 force refi.clkdiv=divsel; force dut.clkdiv=divsel;
 force refi.hs_enabled_q=hs; force dut.hs_enabled_q=hs;
 force refi.sdcmd_stat=reading ? 4'd14 : 4'd11;
 force dut.sdcmd_stat=reading ? 4'd14 : 4'd11;
 for(epoch=0;epoch<3;epoch=epoch+1) begin
   reset();
   // Divider transitions at idle, including the production 15->1 HS switch.
   for(i=0;i<4000;i=i+1) begin
     @(negedge clk);#0.1;
     if(i%251==0) case((i/251)%4)
       0: divsel=3;1:divsel=15;2:divsel=1;3:divsel=127;
     endcase
     dat=$random; cmd_bit=$random;card_drive=1;
   end
   card_drive=0;dat=15;divsel=1;
   repeat(40) @(posedge ref_clk);
   hs=1;repeat(10) @(posedge ref_clk);
   block(3.0); block(8.0); block(16.0);
 end
 if(bytes_checked!=4608 || samples<9000 || rdptr!=4608 || wr!=rdptr) $fatal(1,"SD_COVERAGE_MISSING");
 $display("SD_CAPTURE_PASS edges=%d samples=%d bytes=%d blocks=%d epochs=3",edges,samples,bytes_checked,blocks);
 $finish;
end
initial begin #10000000; $fatal(1,"SD_TIMEOUT");end
endmodule
