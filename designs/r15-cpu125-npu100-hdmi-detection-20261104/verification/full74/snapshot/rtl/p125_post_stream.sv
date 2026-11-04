// Folded rounding bias and exact signed 33-bit add, arithmetic shift, clamp.
// INT32/quant/activation travel as one transaction until explicitly forked.
module p125_post_stream #(parameter LANES=16,parameter LUT_FILE="silu.mem",parameter EXTERNAL_TRANSFORM=0,parameter CAPTURE_SUM=0)(
 input logic[LANES*33-1:0]external_sum,
 input logic[LANES*8-1:0]external_quant,external_activated,
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[LANES*32-1:0]s_raw,s_bias,input logic[4:0]s_shift,
 input logic[1:0]s_activation,input logic[23:0]s_tag,
 output logic m_valid,input logic m_ready,
 output logic[LANES*32-1:0]m_raw,
 output logic[LANES*8-1:0]m_quant,m_activated,output logic[23:0]m_tag
);
 assign s_ready=!m_valid||m_ready;
 wire[LANES*8-1:0]transformed_quant,transformed_activated;
 if(CAPTURE_SUM)begin:sum_boundary
  // Relocate the existing slot boundary without adding a transaction cycle.
  (* syn_preserve=1 *)logic[LANES*33-1:0]sum_q;
  (* syn_preserve=1 *)logic[4:0]shift_q;
  (* syn_preserve=1 *)logic[1:0]activation_q;
  always_ff@(posedge clk)if(rst_n&&s_ready&&s_valid)begin
   sum_q<=external_sum;shift_q<=s_shift;activation_q<=s_activation;
  end
  p125_post_quant #(.LANES(LANES),.LUT_FILE(LUT_FILE)) arithmetic(
   .s_sum(sum_q),.s_shift(shift_q),.s_activation(activation_q),.m_quant,.m_activated);
 end else begin:original_boundary
 if(EXTERNAL_TRANSFORM)begin:external_transform
  assign transformed_quant=external_quant;
  assign transformed_activated=external_activated;
 end else begin:local_transform
  p125_post_transform #(.LANES(LANES),.LUT_FILE(LUT_FILE)) arithmetic(
   .s_raw,.s_bias,.s_shift,.s_activation,
   .m_quant(transformed_quant),.m_activated(transformed_activated));
 end
 always_ff@(posedge clk)if(rst_n&&s_ready&&s_valid)begin
  m_quant<=transformed_quant;
  m_activated<=transformed_activated;
 end
 end
`ifndef SYNTHESIS
 always@(posedge clk)if(rst_n&&s_valid&&s_ready&&(s_shift<3||s_shift>9))
  $fatal(1,"Frozen full74 quant shift premise violated");
`endif
 always_ff@(posedge clk)begin
  if(!rst_n)m_valid<=0;
  else if(s_ready)begin m_valid<=s_valid;if(s_valid)begin m_raw<=s_raw;m_tag<=s_tag;end end
 end
endmodule

// One shared arithmetic network; each caller keeps its own original slot.
module p125_post_transform #(parameter LANES=32,parameter LUT_FILE="silu.mem")(
 input logic[LANES*32-1:0]s_raw,s_bias,input logic[4:0]s_shift,
 input logic[1:0]s_activation,
 output logic[LANES*33-1:0]m_sum,
 output logic[LANES*8-1:0]m_quant,m_activated
);
 for(genvar l=0;l<LANES;l++)begin:lanes
  wire[31:0]a=s_raw[l*32+:32],b=s_bias[l*32+:32];
  wire[32:0]u={1'b0,a}+{1'b0,b};
  assign m_sum[l*33+:33]={u[32]^a[31]^b[31],u[31:0]};
 end
 p125_post_quant #(.LANES(LANES),.LUT_FILE(LUT_FILE)) arithmetic(
  .s_sum(m_sum),.s_shift,.s_activation,.m_quant,.m_activated);
endmodule

module p125_post_quant #(parameter LANES=32,parameter LUT_FILE="silu.mem")(
 input logic[LANES*33-1:0]s_sum,input logic[4:0]s_shift,
 input logic[1:0]s_activation,
 output logic[LANES*8-1:0]m_quant,m_activated
);
 (* syn_romstyle="logic" *)logic[7:0]silu[0:255];
 initial $readmemh(LUT_FILE,silu);
 // Shared shift controls; no per-lane full saturation case tree.
 wire legal_shift=s_shift>=5'd3&&s_shift<=5'd9;
 wire[2:0]window_shift=3'(s_shift-5'd3);
 logic[5:0]overflow_mask;
 always_comb begin
  case(s_shift)
   5'd3:overflow_mask=6'b111111;
   5'd4:overflow_mask=6'b111110;
   5'd5:overflow_mask=6'b111100;
   5'd6:overflow_mask=6'b111000;
   5'd7:overflow_mask=6'b110000;
   5'd8:overflow_mask=6'b100000;
   default:overflow_mask=6'b000000;
  endcase
 end
 function automatic[7:0]quant(input signed[32:0]sum,input[4:0]shift);
  logic[6:0]selected;logic[7:0]saturated;
  logic overflow;
  begin
   saturated=sum[32]?8'h80:8'h7f;
   selected=7'(sum[15:3]>>window_shift);
   overflow=(|(sum[32:16]^{17{sum[32]}}))||
            (|((sum[15:10]^{6{sum[32]}})&overflow_mask));
   quant={sum[32],(!legal_shift||overflow?{7{!sum[32]}}:selected)};
  end
 endfunction

 (* syn_romstyle="logic" *)logic[1:0]correction[0:255];
 initial begin correction[0]=2'd0;correction[1]=2'd0;correction[2]=2'd1;correction[3]=2'd1;correction[4]=2'd2;correction[5]=2'd2;correction[6]=2'd2;correction[7]=2'd2;correction[8]=2'd2;correction[9]=2'd2;correction[10]=2'd2;correction[11]=2'd2;correction[12]=2'd2;correction[13]=2'd2;correction[14]=2'd2;correction[15]=2'd2;correction[16]=2'd2;correction[17]=2'd2;correction[18]=2'd2;correction[19]=2'd2;correction[20]=2'd2;correction[21]=2'd1;correction[22]=2'd1;correction[23]=2'd1;correction[24]=2'd1;correction[25]=2'd1;correction[26]=2'd1;correction[27]=2'd1;correction[28]=2'd1;correction[29]=2'd1;correction[30]=2'd1;correction[31]=2'd1;correction[32]=2'd1;correction[33]=2'd1;correction[34]=2'd0;correction[35]=2'd0;correction[36]=2'd0;correction[37]=2'd0;correction[38]=2'd0;correction[39]=2'd0;correction[40]=2'd0;correction[41]=2'd0;correction[42]=2'd0;correction[43]=2'd0;correction[44]=2'd0;correction[45]=2'd0;correction[46]=2'd0;correction[47]=2'd0;correction[48]=2'd0;correction[49]=2'd0;correction[50]=2'd0;correction[51]=2'd0;correction[52]=2'd0;correction[53]=2'd0;correction[54]=2'd0;correction[55]=2'd0;correction[56]=2'd0;correction[57]=2'd0;correction[58]=2'd0;correction[59]=2'd0;correction[60]=2'd0;correction[61]=2'd0;correction[62]=2'd0;correction[63]=2'd0;correction[64]=2'd0;correction[65]=2'd0;correction[66]=2'd0;correction[67]=2'd0;correction[68]=2'd0;correction[69]=2'd0;correction[70]=2'd0;correction[71]=2'd0;correction[72]=2'd0;correction[73]=2'd0;correction[74]=2'd0;correction[75]=2'd0;correction[76]=2'd0;correction[77]=2'd0;correction[78]=2'd0;correction[79]=2'd0;correction[80]=2'd0;correction[81]=2'd0;correction[82]=2'd0;correction[83]=2'd0;correction[84]=2'd0;correction[85]=2'd0;correction[86]=2'd0;correction[87]=2'd0;correction[88]=2'd0;correction[89]=2'd0;correction[90]=2'd0;correction[91]=2'd0;correction[92]=2'd0;correction[93]=2'd0;correction[94]=2'd0;correction[95]=2'd0;correction[96]=2'd0;correction[97]=2'd0;correction[98]=2'd0;correction[99]=2'd0;correction[100]=2'd0;correction[101]=2'd0;correction[102]=2'd0;correction[103]=2'd0;correction[104]=2'd0;correction[105]=2'd0;correction[106]=2'd0;correction[107]=2'd0;correction[108]=2'd0;correction[109]=2'd0;correction[110]=2'd0;correction[111]=2'd0;correction[112]=2'd0;correction[113]=2'd0;correction[114]=2'd0;correction[115]=2'd0;correction[116]=2'd0;correction[117]=2'd0;correction[118]=2'd0;correction[119]=2'd0;correction[120]=2'd0;correction[121]=2'd0;correction[122]=2'd0;correction[123]=2'd0;correction[124]=2'd0;correction[125]=2'd0;correction[126]=2'd0;correction[127]=2'd0;correction[128]=2'd0;correction[129]=2'd0;correction[130]=2'd0;correction[131]=2'd0;correction[132]=2'd0;correction[133]=2'd0;correction[134]=2'd0;correction[135]=2'd0;correction[136]=2'd0;correction[137]=2'd0;correction[138]=2'd0;correction[139]=2'd0;correction[140]=2'd0;correction[141]=2'd0;correction[142]=2'd0;correction[143]=2'd0;correction[144]=2'd0;correction[145]=2'd0;correction[146]=2'd0;correction[147]=2'd0;correction[148]=2'd0;correction[149]=2'd0;correction[150]=2'd0;correction[151]=2'd0;correction[152]=2'd0;correction[153]=2'd0;correction[154]=2'd0;correction[155]=2'd0;correction[156]=2'd0;correction[157]=2'd0;correction[158]=2'd0;correction[159]=2'd0;correction[160]=2'd0;correction[161]=2'd0;correction[162]=2'd0;correction[163]=2'd0;correction[164]=2'd0;correction[165]=2'd0;correction[166]=2'd0;correction[167]=2'd0;correction[168]=2'd0;correction[169]=2'd0;correction[170]=2'd0;correction[171]=2'd0;correction[172]=2'd0;correction[173]=2'd0;correction[174]=2'd0;correction[175]=2'd0;correction[176]=2'd0;correction[177]=2'd0;correction[178]=2'd0;correction[179]=2'd0;correction[180]=2'd0;correction[181]=2'd0;correction[182]=2'd0;correction[183]=2'd0;correction[184]=2'd0;correction[185]=2'd0;correction[186]=2'd0;correction[187]=2'd0;correction[188]=2'd0;correction[189]=2'd0;correction[190]=2'd0;correction[191]=2'd0;correction[192]=2'd0;correction[193]=2'd0;correction[194]=2'd0;correction[195]=2'd0;correction[196]=2'd0;correction[197]=2'd0;correction[198]=2'd0;correction[199]=2'd0;correction[200]=2'd0;correction[201]=2'd0;correction[202]=2'd0;correction[203]=2'd0;correction[204]=2'd0;correction[205]=2'd0;correction[206]=2'd0;correction[207]=2'd0;correction[208]=2'd0;correction[209]=2'd0;correction[210]=2'd0;correction[211]=2'd0;correction[212]=2'd0;correction[213]=2'd0;correction[214]=2'd0;correction[215]=2'd0;correction[216]=2'd0;correction[217]=2'd0;correction[218]=2'd0;correction[219]=2'd0;correction[220]=2'd0;correction[221]=2'd0;correction[222]=2'd0;correction[223]=2'd1;correction[224]=2'd1;correction[225]=2'd1;correction[226]=2'd1;correction[227]=2'd1;correction[228]=2'd1;correction[229]=2'd1;correction[230]=2'd1;correction[231]=2'd1;correction[232]=2'd1;correction[233]=2'd1;correction[234]=2'd1;correction[235]=2'd1;correction[236]=2'd2;correction[237]=2'd2;correction[238]=2'd2;correction[239]=2'd2;correction[240]=2'd2;correction[241]=2'd2;correction[242]=2'd2;correction[243]=2'd2;correction[244]=2'd2;correction[245]=2'd2;correction[246]=2'd2;correction[247]=2'd2;correction[248]=2'd2;correction[249]=2'd2;correction[250]=2'd2;correction[251]=2'd2;correction[252]=2'd2;correction[253]=2'd1;correction[254]=2'd1;correction[255]=2'd0; end
 for(genvar l=0;l<LANES;l++)begin:lanes
  wire[7:0]q=quant($signed(s_sum[l*33+:33]),s_shift);
  assign m_quant[l*8+:8]=q;
  wire[1:0]delta=correction[q];
  wire[7:0]base=q[7]?8'd0:q;
  wire[7:0]borrow;wire[7:0]corrected;
  assign borrow[0]=delta[0];
  assign borrow[1]=delta[1]|(delta[0]&!base[0]);
  for(genvar j=2;j<8;j++)assign borrow[j]=borrow[j-1]&!base[j-1];
  assign corrected=base^borrow;
  assign m_activated[l*8+:8]=s_activation==1?corrected:(s_activation==2&&q[7]?8'd0:q);
 end
endmodule
