`timescale 1ns/1ps
module tb_l2_line_axi_bridge;
 reg clk=0,rst=1; always #5 clk=~clk;
 reg lv=0,lw=0; reg [31:0] la; reg [255:0] ld; wire lr;
 wire sv; reg sr=0; wire [255:0] sd; wire se;
 wire av,arv,wv,br,rrdy; reg aready=0,wready=0,arready=0,bv=0; reg [1:0] bresp=0; reg [3:0] bid=6;
 wire [31:0] aa,ra,wd; wire [31:0] rd; wire [3:0] aid,rid; wire [7:0] al,rl; wire [1:0] ab,rb; wire [2:0] as,rs; wire [3:0] ws; wire wl;
 reg [2:0] wcnt=0,rcnt=0; reg [31:0] rmem[0:7]; integer i;
 reg rr=0; reg [1:0] rresp_model=0; wire rlast = rr && (rcnt == 3'd7); assign rd = rr ? rmem[rcnt] : 32'b0;
 l2_line_axi_bridge #(.AXI_ID(4'h6)) dut(
 .clk_i(clk),.rst_i(rst),.line_req_valid_i(lv),.line_req_ready_o(lr),.line_req_write_i(lw),.line_req_addr_i(la),.line_req_wdata_i(ld),
 .line_rsp_valid_o(sv),.line_rsp_ready_i(sr),.line_rsp_rdata_o(sd),.line_rsp_error_o(se),
 .axi_awvalid_o(av),.axi_awready_i(aready),.axi_awaddr_o(aa),.axi_awid_o(aid),.axi_awlen_o(al),.axi_awburst_o(ab),.axi_awsize_o(as),
 .axi_wvalid_o(wv),.axi_wready_i(wready),.axi_wdata_o(wd),.axi_wstrb_o(ws),.axi_wlast_o(wl),.axi_bvalid_i(bv),.axi_bready_o(br),.axi_bresp_i(bresp),.axi_bid_i(bid),
 .axi_arvalid_o(arv),.axi_arready_i(arready),.axi_araddr_o(ra),.axi_arid_o(rid),.axi_arlen_o(rl),.axi_arburst_o(rb),.axi_arsize_o(rs),.axi_rvalid_i(rr),.axi_rready_o(rrdy),.axi_rdata_i(rd),.axi_rresp_i(rresp_model),.axi_rid_i(4'd6),.axi_rlast_i(rlast));
 // Tiny AXI responder with independent one-cycle stalls on AW/W/R.
 always @(posedge clk) begin
   aready <= ~aready; wready <= ~wready; arready <= ~arready;
   if (wv && wready && wl) bv<=1;
   else if (bv && br) bv<=0;
   if (arv && arready) begin rcnt<=0; rr<=1; end
   if (rr && rrdy) begin if(rcnt==7) rr<=0; else rcnt<=rcnt+1; end
 end
 task automatic send(input bit wr,input [31:0] a,input [255:0] d);
   begin @(posedge clk); while(!lr) @(posedge clk); la<=a; lw<=wr; ld<=d; lv<=1; @(posedge clk); lv<=0; sr<=1; while(!sv) @(posedge clk); if(se) $fatal(1,"bridge response error t=%0t state=%0d av=%b wv=%b bv=%b arv=%b rr=%b rlast=%b rc=%0d",$time,dut.state_q,av,wv,bv,arv,rr,rlast,rcnt); @(posedge clk); sr<=0; end
 endtask
 task automatic send_expect(input bit wr,input [31:0] a,input [255:0] d,input bit want_error);
   begin @(posedge clk); while(!lr) @(posedge clk); la<=a; lw<=wr; ld<=d; lv<=1; @(posedge clk); lv<=0; sr<=1; while(!sv) @(posedge clk); if(se!==want_error) $fatal(1,"bridge error mismatch want=%b got=%b",want_error,se); @(posedge clk); sr<=0; end
 endtask
 reg [255:0] pat,got;
 initial begin
   for(i=0;i<8;i=i+1) rmem[i]=32'habc00000+i;
   pat=256'h0123456789abcdef_fedcba9876543210_0011223344556677_8899aabbccddeeff;
   repeat(4) @(posedge clk); rst<=0;
   send(1,32'h84000004,pat); send(0,32'h84000123,0);
   got=sd; if(got[31:0]!==rmem[0] || got[255:224]!==rmem[7]) $fatal(1,"bridge read data mismatch %h",got);
   bresp<=2'b10; send_expect(1,32'h84000200,pat,1'b1); bresp<=0;
   rresp_model<=2'b10; send_expect(0,32'h84000220,0,1'b1); rresp_model<=0;
   $display("L2 AXI bridge directed/error PASS"); $finish;
 end
endmodule
