`timescale 1ns/1ps
module sd_fifo_capacity_case #(parameter WORDS=2048)(input wire clk,output reg passed=0);
 reg rst_n=0,start=0,valid=0,busy=0,rd=0;
 wire ready,request;wire[255:0]data;wire[31:0]strb,addr;
 wire[15:0]burst;wire[1:0]state;
 integer sent=0,received=0,left=0,cycles=0,bursts=0;
 function automatic[31:0] pattern(input integer index);
  pattern=32'h12345678^(32'(index)*32'h01010307);
 endfunction
 WFIFOdma_v1 #(.W0_DSIZEBITS(32),.W0_DATAWIDTH(32),.AXI_DATA_WIDTH(256),
  .ENABLE_VSYNC(0),.AXI_ADDR_WIDTH(32),.W0_RD_DATA_COUNT_WIDTH($clog2(WORDS/8)),
  .W0FIFO_DEPTH(WORDS),.WDDDR_mode(4'd5)) dut(
  .I_ui_clk(clk),.I_ui_rstn(rst_n),.O_fdma_w0data(data),.O_fdma_w0strb(strb),
  .I_fdma_w0valid(rd),.ddr_write_mode(4'd5),.W0_addr_base(32'h14020000),
  .W0_filesize(32'd640),.W0_write_start(start),.W0_MS(state),.W0_addr(addr),
  .O_fdma_w0bufn(),.W0_REQ(request),.W0_MS_r(),.O_W0_burst_size(burst),
  .I_fdma_wbusy(busy),.I_W0_en(1'b1),.I_W0_wclk(clk),.I_W0_tuser(1'b0),
  .I_W0_tvalid(valid),.I_W0_tdata(pattern(sent)),.I_W0_tstrb(4'hf),
  .I_W0_tlast(1'b0),.O_W0_tready(ready),.O_W0_sync_cnt(),.I_W0_buf(8'd0));
 always @(posedge clk)if(rst_n)begin
  if(valid&&ready)sent<=sent+1;
  if(rd)begin
   if(left<=0||!busy||strb!==32'hffffffff)$fatal(1,"invalid FIFO read");
   for(integer lane=0;lane<8;lane++)
    if(data[lane*32+:32]!==pattern(received*8+lane))$fatal(1,"FIFO payload/order beat=%0d lane=%0d",received,lane);
   received=received+1;left=left-1;
  end
 end
 always @(negedge clk)if(rst_n)begin
  cycles=cycles+1;valid=sent<640&&cycles%5!=0;
  if(!busy&&request)begin
   if(WORDS==256)$fatal(1,"undersized FIFO unexpectedly reached64beat request");
   if(burst!==(bursts==0?16'd64:16'd16)||addr!==32'(received*32))$fatal(1,"burst length/address");
   left=burst;busy=1;rd=0;bursts=bursts+1;
  end else if(busy&&left==0)begin busy=0;rd=0;end
  else rd=busy&&cycles%4!=1;
  if(WORDS==2048&&received==80&&state==0)begin
   if(sent!=640||bursts!=2)$fatal(1,"production capacity coverage");
   $display("W2_PRODUCTION_CAPACITY_PASS words=640 beats=80 bursts=64,16 sent=%0d",sent);
   passed=1;
  end
  if(WORDS==256&&cycles==2500)begin
   if(request||received!=0||sent>=640||!dut.O_W0_full||burst!=64||$bits(dut.W0_rcnt_r2)!=5)
    $fatal(1,"undersized FIFO stall root not reproduced");
   $display("W2_UNDERSIZED_EXPECTED_STALL sent=%0d received=%0d occupancy_bits=5 required_burst=64 full=1",sent,received);
   passed=1;
  end
 end
 initial begin repeat(8)@(negedge clk);rst_n=1;repeat(4)@(negedge clk);start=1;@(negedge clk);start=0;end
endmodule

module tb_sd_fifo_capacity;
 reg clk=0;always #4 clk=~clk;
 wire small_pass,production_pass;
 sd_fifo_capacity_case #(.WORDS(256)) undersized(clk,small_pass);
 sd_fifo_capacity_case #(.WORDS(2048)) production(clk,production_pass);
 initial begin
  wait(small_pass&&production_pass);
  $display("W2_CAPACITY_ROOT_CAUSE_PASS negative256_stalls positive2048_completes 2560B payload_order_strobes_backpressure");
  $finish;
 end
 initial begin #40000;$fatal(1,"capacity regression timeout");end
endmodule
