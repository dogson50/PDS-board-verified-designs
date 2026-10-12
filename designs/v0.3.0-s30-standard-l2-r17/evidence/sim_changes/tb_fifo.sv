`timescale 1ns/1ps
module tb_fifo;
reg clk=0;always #5 clk=~clk;
reg resetn=0, en=0,pop=0,clear=0;reg[7:0]byte_data=0;
AXI2SD #(.FIFO_WORDS(8)) d(.clk(clk),.resetn(resetn),.s_awvalid(1'b0),.s_wvalid(1'b0),.s_arvalid(1'b0),.s_rready(1'b1),.s_bready(1'b1));
AXI2SD_ref #(.FIFO_WORDS(8)) r(.clk(clk),.resetn(resetn),.s_awvalid(1'b0),.s_wvalid(1'b0),.s_arvalid(1'b0),.s_rready(1'b1),.s_bready(1'b1));
integer i,checks=0,fulls=0,wraps=0,simul=0;
initial begin
force d.sd_outen=en;force r.sd_outen=en;force d.sd_outbyte=byte_data;force r.sd_outbyte=byte_data;
force d.fifo_cpu_pop=pop;force r.fifo_cpu_pop=pop;force d.dma_fifo_pop=0;force r.dma_fifo_pop=0;
force d.clear_fifo_cmd=clear;force r.clear_fifo_cmd=clear;
repeat(4)@(negedge clk);resetn=1;
for(i=0;i<30000;i=i+1)begin
 en=$random;byte_data=$random;clear=(i%997==0);
 pop=(r.fifo_level!=0)&&((i%300<160)?0:($random&1));
 if(r.fifo_level==8)fulls=fulls+1;
 if(pop && r.fifo_rd_ptr==7)wraps=wraps+1;
 if(pop && r.fifo_push_accept)simul=simul+1;
 @(posedge clk);#1;
 if(d.fifo_level!==r.fifo_level || d.fifo_rd_ptr!==r.fifo_rd_ptr || d.fifo_wr_ptr!==r.fifo_wr_ptr) $fatal(1,"FIFO_STATE cycle=%d",i);
 if(r.fifo_level!=0)begin
  checks=checks+1;
  if(d.fifo_head_data!==r.fifo_mem[r.fifo_rd_ptr])$fatal(1,"FIFO_HEAD cycle=%d",i);
 end
 @(negedge clk);
end
if(fulls==0||wraps==0||simul==0)$fatal(1,"FIFO_COVERAGE");
$display("FIFO_COMPARE_PASS checks=%d full=%d wraps=%d simultaneous=%d",checks,fulls,wraps,simul);$finish;
end
endmodule
