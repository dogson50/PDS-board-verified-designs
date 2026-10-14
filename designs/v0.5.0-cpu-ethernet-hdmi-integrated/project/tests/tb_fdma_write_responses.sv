`timescale 1ns/1ps
// Independent AXI slave withholds ALL responses until every W beat arrives.
// This exercises several outstanding B responses inside one video descriptor.
module tb_fdma_write_responses;
 reg clk=0,rst_n=0,req=0,bvalid=0;
 always #2.5 clk=~clk;
 reg [15:0] size=80;reg [1:0] bresp=0;
 wire busy,error,awvalid,wvalid,wlast,bready,take;
 wire [7:0] awlen;wire [29:0] awaddr;wire [255:0] wdata;
 integer aw_count=0,w_count=0,b_count=0,tail_count=0,case_count=0;
 uiFDMA #(.M_AXI_ID_WIDTH(8),.M_AXI_ADDR_WIDTH(30),.M_AXI_DATA_WIDTH(256),.M_AXI_MAX_BURST_LEN(16)) dut(
 .M_AXI_ACLK(clk),.M_AXI_ARESETN(rst_n),
 .I_fdma_waddr(30'h10000000),.I_fdma_wareq(req),.I_fdma_wsize(size),
 .I_fdma_wdata({8{32'h12345678}}),.I_fdma_wstrb(32'hffffffff),.I_fdma_wready(1'b1),
 .O_fdma_wbusy(busy),.O_fdma_werror(error),.O_fdma_wvalid(take),
 .I_fdma_raddr(30'd0),.I_fdma_rareq(1'b0),.I_fdma_rsize(16'd0),.I_fdma_rready(1'b1),
 .M_AXI_AWVALID(awvalid),.M_AXI_AWREADY(1'b1),.M_AXI_AWLEN(awlen),.M_AXI_AWADDR(awaddr),
 .M_AXI_WVALID(wvalid),.M_AXI_WREADY(1'b1),.M_AXI_WLAST(wlast),.M_AXI_WDATA(wdata),
 .M_AXI_BVALID(bvalid),.M_AXI_BREADY(bready),.M_AXI_BRESP(bresp),.M_AXI_BID(8'd0),
 .M_AXI_ARREADY(1'b1),.M_AXI_RVALID(1'b0),.M_AXI_RLAST(1'b0),.M_AXI_RRESP(2'b0),
 .M_AXI_RDATA(256'd0),.M_AXI_RID(8'd0));
 always @(posedge clk)if(rst_n)begin
  if(awvalid)begin
   if(awaddr!==30'h10000000+aw_count*512)$fatal(1,"FDMA AW address");
   if((awaddr[11:0]+(awlen+1)*32)>4096)$fatal(1,"FDMA AXI 4K boundary");
   aw_count++;
  end
  if(wvalid)begin
   w_count++;
   if(wdata!=={8{32'h12345678}})$fatal(1,"FDMA write payload");
   if(wlast)tail_count++;
  end
  if(bvalid&&bready)b_count++;
 end
 task automatic transfer(input integer n,input bit late_error);
  begin
   @(negedge clk);aw_count=0;w_count=0;b_count=0;tail_count=0;size=n;req=1;
   wait(busy);@(negedge clk);req=0;
   wait(w_count==n);repeat(10)@(negedge clk);
   if(!busy||aw_count!=(n+15)/16||tail_count!=aw_count)$fatal(1,"FDMA data-phase accounting");
   for(integer response=0;response<aw_count;response++)begin
    bresp=(late_error&&response==aw_count-1)?2'b10:0;bvalid=1;
    @(posedge clk);while(!bready)@(posedge clk);
    @(negedge clk);bvalid=0;
    if(response<aw_count-1 && !busy)$fatal(1,"FDMA released before final B: AW=%0d B=%0d",aw_count,b_count);
    repeat(5)@(negedge clk);
   end
   wait(!busy);@(negedge clk);
   if(error!==late_error||b_count!=aw_count)$fatal(1,"FDMA final response/error");
   case_count++;
  end
 endtask
 initial begin
  repeat(10)@(negedge clk);rst_n=1;
  transfer(80,1);transfer(17,0);transfer(16,0);transfer(1,0);
  $display("FDMA_WRITE_RESPONSES_PASS cases=%0d max_pending_B=5 late_SLVERR=checked",case_count);$finish;
 end
 initial begin #1000000;$fatal(1,"FDMA test timeout");end
endmodule
