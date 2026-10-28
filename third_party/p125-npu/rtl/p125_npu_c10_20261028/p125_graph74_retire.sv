// Runtime M32/N32 result retirement. Two stripes, Cout16..256. Keep the
// original four-cluster result order and all valid-mask checks, including N16.
module p125_graph74_retire #(
 parameter MAX_NT=8,localparam DEPTH=2*MAX_NT*16,AW=$clog2(DEPTH)
)(
 output logic retire_lwe,retire_hwe,retire_re,
 output logic[1:0]retire_select,
 output logic[8:0]retire_wa,retire_ra,
 output logic[3:0][65:0]retire_wd,
 input logic[3:0][65:0]retire_lrd,retire_hrd,
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[31:0]cfg_pixels,input logic[8:0]cfg_cout,input logic[7:0]cfg_epoch,
 input logic s_valid,output logic s_ready,input logic[255:0]s_quant,s_activated,
 input logic[31:0]s_mask,input logic[23:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_quant,m_activated,
 output logic[63:0]m_tag,output logic m_last,output logic protocol_error,
 output logic[15:0]read_watermark
);

 // Each half keeps64 canonical payload bits plus2 representation bits.
 // The selected halves expand in parallel after the original synchronous read.
 (* syn_romstyle="logic" *)logic[7:0]canonical_silu[0:255];
 initial $readmemh("silu.mem",canonical_silu);
 function automatic[65:0]canonical_encode(input[63:0]q,a);
  canonical_encode=q==a?{2'd0,q}:q==0?{2'd2,a}:{2'd1,q};
 endfunction
 function automatic[127:0]canonical_decode(input[65:0]word);
  logic[63:0]q,a;
  begin
   q=word[65:64]==2?64'd0:word[63:0];
   for(integer l=0;l<8;l++)a[l*8+:8]=word[65:64]==1?canonical_silu[word[l*8+:8]]:word[l*8+:8];
   canonical_decode={q,a};
  end
 endfunction
 logic[31:0]pixels;logic[15:0]stripes,fill_stripe,read_stripe;
 logic[8:0]cout;logic[3:0]nt_count,nt,nt_stride;logic[4:0]groups,group_index;logic[7:0]epoch;
 logic[1:0]ready_bank;logic[4:0]index;logic[5:0]pixel;
 logic exhausted,release_q,last_q;logic mesh64_q;logic[6:0]mesh_m_q,mesh_n_q;logic[1:0]select_q;
 assign ready=!busy;assign read_watermark=read_stripe;
 wire put=s_valid&&s_ready;
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(put)for(integer t=0;t<4;t++)begin
  if(s_quant[t*64+:64]!=s_activated[t*64+:64]&&s_quant[t*64+:64]!=0)
   for(integer l=0;l<8;l++)if(s_activated[(t*8+l)*8+:8]!==canonical_silu[s_quant[(t*8+l)*8+:8]])
    $fatal(1,"canonical retirement representation mismatch bank=%0d lane=%0d",t,l);
 end
`endif
 assign s_ready=rst_n&&busy&&fill_stripe<stripes&&!ready_bank[fill_stripe[0]];
 wire mesh64=mesh64_q;
 wire[6:0]mesh_m=mesh_m_q;
 wire[6:0]mesh_n=mesh_n_q;
 wire[6:0]fill_m=pixels-(mesh64?(32'(fill_stripe)<<6):(32'(fill_stripe)<<5))>=mesh_m?mesh_m:7'(pixels-(mesh64?(32'(fill_stripe)<<6):(32'(fill_stripe)<<5)));
 wire[6:0]read_m=pixels-(mesh64?(32'(read_stripe)<<6):(32'(read_stripe)<<5))>=mesh_m?mesh_m:7'(pixels-(mesh64?(32'(read_stripe)<<6):(32'(read_stripe)<<5)));
 wire issue=busy&&read_stripe<stripes&&ready_bank[read_stripe[0]]&&!exhausted&&(!m_valid||m_ready);
 wire[AW-1:0]wa=AW'((fill_stripe[0]*MAX_NT+nt)*16+index[4:1]);
 wire[AW-1:0]ra=AW'((read_stripe[0]*MAX_NT+(mesh64?group_index:(group_index>>1)))*16+pixel%16);
 wire[65:0]lq[0:3],hq[0:3];
 assign retire_lwe=put&&!index[0];assign retire_hwe=put&&index[0];assign retire_re=issue;
 assign retire_wa=9'(wa);assign retire_ra=9'(ra);
 assign retire_select=mesh64?2'(pixel/16):2'((pixel/16)*2+group_index%2);
 for(genvar t=0;t<4;t++)begin:external_retirement
  assign retire_wd[t]=canonical_encode(s_quant[t*64+:64],s_activated[t*64+:64]);
  assign lq[t]=retire_lrd[t];assign hq[t]=retire_hrd[t];
 end
 wire[127:0]expanded_lo=canonical_decode(lq[select_q]);
 wire[127:0]expanded_hi=canonical_decode(hq[select_q]);
 assign m_quant={expanded_hi[127:64],expanded_lo[127:64]};
 assign m_activated={expanded_hi[63:0],expanded_lo[63:0]};assign m_last=last_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;pixels<=0;stripes<=0;cout<=0;nt_count<=0;nt_stride<=0;groups<=0;epoch<=0;mesh64_q<=0;mesh_m_q<=0;mesh_n_q<=0;
   fill_stripe<=0;read_stripe<=0;ready_bank<=0;index<=0;nt<=0;pixel<=0;group_index<=0;
   exhausted<=0;m_valid<=0;select_q<=0;release_q<=0;last_q<=0;m_tag<=0;
  end else begin
   if(start&&ready)begin
    if(cfg_pixels==0||cfg_cout<16||cfg_cout>256||cfg_cout[3:0]!=0)protocol_error<=1;
    busy<=1;done<=0;pixels<=cfg_pixels;stripes<=cfg_cout==16||cfg_epoch==59||cfg_epoch==60||cfg_epoch==65||cfg_epoch==66?16'((cfg_pixels+63)>>6):16'((cfg_pixels+31)>>5);cout<=cfg_cout;mesh64_q<=cfg_cout==16||cfg_epoch==59||cfg_epoch==60||cfg_epoch==65||cfg_epoch==66;mesh_m_q<=cfg_cout==16||cfg_epoch==59||cfg_epoch==60||cfg_epoch==65||cfg_epoch==66?7'd64:7'd32;mesh_n_q<=cfg_cout==16||cfg_epoch==59||cfg_epoch==60||cfg_epoch==65||cfg_epoch==66?7'd16:7'd32;
    nt_count<=cfg_epoch==59||cfg_epoch==60||cfg_epoch==65||cfg_epoch==66?4'd5:4'((cfg_cout+31)>>5);nt_stride<=cfg_epoch==59||cfg_epoch==60||cfg_epoch==65||cfg_epoch==66?8:cfg_cout<=32?1:cfg_cout<=64?2:cfg_cout<=128?4:8;groups<=5'(cfg_cout>>4);epoch<=cfg_epoch;
    fill_stripe<=0;read_stripe<=0;ready_bank<=0;index<=0;nt<=0;pixel<=0;group_index<=0;
    exhausted<=0;m_valid<=0;release_q<=0;last_q<=0;
   end
   if(put)begin
    if(s_tag[20:5]!=fill_stripe*nt_stride+nt||s_tag[4:0]!=index)protocol_error<=1;
    for(integer t=0;t<4;t++)if(s_mask[t*8+:8]!==
     (((mesh64?t:t/2)*16+index/2<fill_m&&(mesh64?0:(t%2)*16)+(index%2)*8<int'(cout)-(mesh64?(int'(nt)<<4):(int'(nt)<<5)))?8'hff:8'd0))protocol_error<=1;
    if(issue&&wa==ra)protocol_error<=1;
    index<=index+1;
    if(index==31)begin
     if(nt==nt_count-1)begin ready_bank[fill_stripe[0]]<=1;fill_stripe<=fill_stripe+1;nt<=0;end
     else nt<=nt+1;
    end
   end
   if(m_valid&&m_ready)begin
    if(release_q)begin ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;pixel<=0;group_index<=0;exhausted<=0;end
    if(last_q)begin done<=1;busy<=0;end
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     select_q<=mesh64?2'(pixel/16):2'((pixel/16)*2+group_index%2);
     m_tag<={epoch,32'((mesh64?(32'(read_stripe)<<6):(32'(read_stripe)<<5))+pixel),16'(group_index),8'd0};
     release_q<=pixel==read_m-1&&group_index==groups-1;
     last_q<=read_stripe==stripes-1&&pixel==read_m-1&&group_index==groups-1;
     if(group_index==groups-1)begin group_index<=0;if(pixel==read_m-1)exhausted<=1;else pixel<=pixel+1;end
     else group_index<=group_index+1;
    end
   end
  end
 end
endmodule


