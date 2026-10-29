// Isolated two-row / two-lane MAC cell. Not production Compute RTL.
// One packet replaces two concurrent APM pairs, retaining both virtual sums.
module c10_folded_mac2(
 input wire clk,rst_n,in_valid,first,
 output wire in_ready,busy,
 input wire signed[7:0]a_row0,a_row1,b_col0,b_col1,
 output wire[1:0][1:0][31:0]canonical
);
 reg second;
 reg signed[7:0]held_a,held_b0,held_b1;
 reg held_first;
 wire accept=in_valid&&in_ready;
 wire feed=second||accept;
 wire owner=second;
 wire feed_first=second?held_first:first;
 wire signed[7:0]a=second?held_a:a_row0;
 wire signed[7:0]b0=second?held_b0:b_col0,b1=second?held_b1:b_col1;
 reg m_valid,p_valid,m_owner,p_owner,m_first,p_first;
 reg[1:0]m_sign,p_sign;
 reg[1:0][47:0]partial;
 reg[1:0][1:0][2:0]correction;
 wire[47:0]p;
 wire[47:0]restore=m_first?48'd0:partial[m_owner];
 assign in_ready=rst_n&&!second;
 assign busy=second||m_valid||p_valid;
 for(genvar row=0;row<2;row++)begin:result
  for(genvar lane=0;lane<2;lane++)begin:value
   assign canonical[row][lane]={{5{correction[row][lane][2]}},correction[row][lane],partial[row][lane*24+:24]};
  end
 end
 GTP_APM_E2 #(.GRS_EN("FALSE"),.ASYNC_RST(0),
  .X_REG(0),.XB_REG(0),.Y_REG(0),.Z_REG(0),.P_REG(1),.MULT_REG(1),
  .CXO_REG(0),.CPO_REG(0),.PREADD_REG(0),.MODEIN_REG(0),.MODEY_REG(0),.MODEZ_REG(0),
  .X_SEL(0),.XB_SEL(0),.CIN_SEL(0),.ROUNDMODE_SEL(0),
  .USE_SIMD(1),.USE_ACCLOW(0),.USE_PREADD(0),.USE_POSTADD(1),.USE_MULT(1),
  .P_INIT0(48'd0),.P_INIT1(48'd0))u_apm(
  .P(p),.CPO(),.CXBO(),.CXO(),.COUT(),
  .X({6'd0,{4{a[7]}},a,{4{a[7]}},a}),.Y({b1[7],b1,b0[7],b0}),.XB(25'd0),.Z(restore),
  .CXI(30'd0),.CXBI(25'd0),.CPI(48'd0),.CIN(1'b0),
  .MODEIN(5'b00010),.MODEY(3'd1),.MODEZ(4'd2),.CLK(clk),
  .CEX1(1'b1),.CEX2(1'b1),.CEX3(1'b1),.CEXB(1'b1),.CEY1(1'b1),.CEY2(1'b1),.CEZ(1'b1),.CEPRE(1'b1),
  .CEM(feed&&rst_n),.CEP(m_valid&&rst_n),.CEMODEY(1'b1),.CEMODEZ(1'b1),.CEMODEIN(1'b1),
  .RSTX(1'b0),.RSTXB(1'b0),.RSTY(1'b0),.RSTZ(1'b0),.RSTPRE(1'b0),.RSTM(1'b0),.RSTP(1'b0),
  .RSTMODEY(1'b0),.RSTMODEZ(1'b0),.RSTMODEIN(1'b0));
 always@(posedge clk)begin
  if(!rst_n)begin second<=0;m_valid<=0;p_valid<=0;partial<=0;correction<=0;end
  else begin
   if(second)second<=0;
   if(accept)begin second<=1;held_a<=a_row1;held_b0<=b_col0;held_b1<=b_col1;held_first<=first;end
   m_valid<=feed;p_valid<=m_valid;
   if(feed)begin m_owner<=owner;m_first<=feed_first;m_sign<={a[7]^b1[7],a[7]^b0[7]};end
   if(m_valid)begin p_owner<=m_owner;p_first<=m_first;p_sign<=m_sign;end
   if(p_valid)begin
    partial[p_owner]<=p;
    for(integer lane=0;lane<2;lane++)begin
     if(p_first)correction[p_owner][lane]<=0;
     else correction[p_owner][lane]<=correction[p_owner][lane]+
       3'(!partial[p_owner][lane*24+23]&&!p_sign[lane]&&p[lane*24+23])-
       3'(partial[p_owner][lane*24+23]&&p_sign[lane]&&!p[lane*24+23]);
    end
   end
  end
 end
endmodule

module c10_folded_mac2_baseline(
 input wire clk,rst_n,in_valid,first,
 output wire in_ready,busy,
 input wire signed[7:0]a_row0,a_row1,b_col0,b_col1,
 output wire[1:0][1:0][31:0]canonical
);
 reg[2:0]pending;
 assign in_ready=rst_n;
 assign busy=|pending;
 always@(posedge clk)if(!rst_n)pending<=0;else pending<={pending[1:0],in_valid};
 bbl_mac2_s8_exact #(.SNAPSHOT_COMMITTED(1))row0(.clk,.rst_n,.feed(in_valid&&rst_n),.first,
  .a0(a_row0),.a1(a_row0),.b0(b_col0),.b1(b_col1),.s0(),.s1(),
  .canonical0(canonical[0][0]),.canonical1(canonical[0][1]));
 bbl_mac2_s8_exact #(.SNAPSHOT_COMMITTED(1))row1(.clk,.rst_n,.feed(in_valid&&rst_n),.first,
  .a0(a_row1),.a1(a_row1),.b0(b_col0),.b1(b_col1),.s0(),.s1(),
  .canonical0(canonical[1][0]),.canonical1(canonical[1][1]));
endmodule
