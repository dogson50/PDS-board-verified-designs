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
 function automatic[7:0]quant(input signed[31:0]raw,bias,input[4:0]shift);
  logic signed[32:0]sum;
  logic[7:0]selected,saturated;
  logic overflow;
  begin
   sum={raw[31],raw}+{bias[31],bias};
   saturated=sum[32]?8'h80:8'h7f;
   selected=8'(sum[16:3]>>window_shift);
   overflow=(|(sum[32:16]^{17{sum[32]}}))||
            (|((sum[15:10]^{6{sum[32]}})&overflow_mask));
   quant=legal_shift&&!overflow?selected:saturated;
  end
 endfunction

 for(genvar l=0;l<LANES;l++)begin:lanes
  assign m_sum[l*33+:33]=$signed({s_raw[l*32+31],s_raw[l*32+:32]})+
                         $signed({s_bias[l*32+31],s_bias[l*32+:32]});
  wire[7:0]q=quant($signed(s_raw[l*32+:32]),$signed(s_bias[l*32+:32]),s_shift);
  assign m_quant[l*8+:8]=q;
  assign m_activated[l*8+:8]=s_activation==1?silu[q]:(s_activation==2&&q[7]?8'd0:q);
 end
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
  logic[7:0]selected,saturated;
  logic overflow;
  begin
   saturated=sum[32]?8'h80:8'h7f;
   selected=8'(sum[16:3]>>window_shift);
   overflow=(|(sum[32:16]^{17{sum[32]}}))||
            (|((sum[15:10]^{6{sum[32]}})&overflow_mask));
   quant=legal_shift&&!overflow?selected:saturated;
  end
 endfunction

 for(genvar l=0;l<LANES;l++)begin:lanes
  wire[7:0]q=quant($signed(s_sum[l*33+:33]),s_shift);
  assign m_quant[l*8+:8]=q;
  assign m_activated[l*8+:8]=s_activation==1?silu[q]:(s_activation==2&&q[7]?8'd0:q);
 end
endmodule
