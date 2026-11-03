`timescale 1ns/1ps
module bbl_mac2_s8_apm #(parameter RESET_PAYLOAD_HOLD=1) (
 input wire clk,rst_n,feed,first,
 input wire signed[7:0]a0,b0,a1,b1,
 output wire signed[23:0]s0,s1
);
 reg valid,first_q;
 always@(posedge clk)begin
  if(!rst_n)valid<=0;
  else valid<=feed;
  if((feed && rst_n) || !RESET_PAYLOAD_HOLD)first_q<=first;
 end
`ifdef BBL_VERIFY_VENDOR_APM
`define BBL_MAC_VENDOR
`else
`ifndef VERILATOR
`define BBL_MAC_VENDOR
`endif
`endif
`ifdef BBL_MAC_VENDOR
 wire[47:0]p;
 GTP_APM_E2 #(.GRS_EN("FALSE"),.ASYNC_RST(0),
  .X_REG(0),.XB_REG(0),.Y_REG(0),.Z_REG(0),.P_REG(1),.MULT_REG(1),
  .CXO_REG(0),.CPO_REG(0),.PREADD_REG(0),.MODEIN_REG(0),.MODEY_REG(0),.MODEZ_REG(0),
  .X_SEL(0),.XB_SEL(0),.CIN_SEL(0),.ROUNDMODE_SEL(0),
  .USE_SIMD(1),.USE_ACCLOW(0),.USE_PREADD(0),.USE_POSTADD(1),.USE_MULT(1),
  .P_INIT0(48'd0),.P_INIT1(48'd0))u_apm(
  .P(p),.CPO(),.CXBO(),.CXO(),.COUT(),
  .X({6'd0,{4{a1[7]}},a1,{4{a0[7]}},a0}),.Y({b1[7],b1,b0[7],b0}),.XB(25'd0),.Z(48'd0),
  .CXI(30'd0),.CXBI(25'd0),.CPI(48'd0),.CIN(1'b0),
  .MODEIN(5'b00010),.MODEY(3'd1),.MODEZ(first_q?4'd0:4'd1),.CLK(clk),
  .CEX1(1'b1),.CEX2(1'b1),.CEX3(1'b1),.CEXB(1'b1),.CEY1(1'b1),.CEY2(1'b1),.CEZ(1'b1),.CEPRE(1'b1),
  .CEM(feed&&(rst_n || !RESET_PAYLOAD_HOLD)),.CEP(valid&&(rst_n || !RESET_PAYLOAD_HOLD)),.CEMODEY(1'b1),.CEMODEZ(1'b1),.CEMODEIN(1'b1),
  .RSTX(1'b0),.RSTXB(1'b0),.RSTY(1'b0),.RSTZ(1'b0),.RSTPRE(1'b0),.RSTM(1'b0),.RSTP(1'b0),
  .RSTMODEY(1'b0),.RSTMODEZ(1'b0),.RSTMODEIN(1'b0));
 assign s0=p[23:0];assign s1=p[47:24];
`undef BBL_MAC_VENDOR
`else
 reg signed[15:0]product0,product1;
 reg signed[23:0]sum0,sum1;
 always@(posedge clk)if(rst_n || !RESET_PAYLOAD_HOLD)begin
  if(feed)begin product0<=$signed(a0)*$signed(b0);product1<=$signed(a1)*$signed(b1);end
  if(valid)begin
   sum0<=(first_q?24'sd0:sum0)+{{8{product0[15]}},product0};
   sum1<=(first_q?24'sd0:sum1)+{{8{product1[15]}},product1};
  end
 end
 assign s0=sum0;assign s1=sum1;
`endif
endmodule
