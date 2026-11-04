// Bounded two-tile reorder from the actual four-mesh retirement stream to
// pixel/channel-group order. Separate low/high physical banks retain both
// quantization and activation, with one write and one synchronous read each.
module p125_retire_pixels #(
 parameter EXTERNAL_ENCODING=0,
 parameter PIXELS=102400,MODE=0,EPOCH=19,
 localparam M=MODE==0?64:MODE==1?32:16,G=MODE==0?1:MODE==1?2:4,
 localparam TILES=(PIXELS+M-1)/M
)(
 input logic[3:0][1:0]s_encoding,
 output logic retire_lwe,retire_hwe,retire_re,
 output logic[1:0]retire_select,
 output logic[8:0]retire_wa,retire_ra,
 output logic[3:0][65:0]retire_wd,
 input logic[3:0][65:0]retire_lrd,retire_hrd,
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[255:0]s_quant,s_activated,input logic[31:0]s_mask,input logic[23:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_quant,m_activated,
 output logic[63:0]m_tag,output logic m_last,output logic protocol_error,output logic done,output logic[15:0]read_watermark
);

 // Each half keeps64 canonical payload bits plus2 representation bits.
 // The selected halves expand in parallel after the original synchronous read.
 (* syn_romstyle="logic" *)logic[7:0]canonical_silu[0:255];
 initial $readmemh("silu.mem",canonical_silu);
 function automatic[7:0]silu_exact(input[7:0]x);
  logic[1:0]correction;logic negative_one,negative_two;
  begin
   correction=(x>=4&&x<=20)?2'd2:((x>=2&&x<=3)||(x>=21&&x<=33))?2'd1:2'd0;
   negative_one=(x>=223&&x<=235)||(x>=253&&x<=254);
   negative_two=x>=236&&x<=252;
   silu_exact=x[7]?(negative_two?8'hfe:negative_one?8'hff:8'h00):x-8'(correction);
  end
 endfunction
 function automatic[65:0]canonical_encode(input[63:0]q,a,input[1:0]mode);
  canonical_encode=EXTERNAL_ENCODING?{mode,((q&{64{mode!=2}})|(a&{64{mode==2}}))}:(q==a?{2'd0,q}:q==0?{2'd2,a}:{2'd1,q});
 endfunction
 function automatic[127:0]canonical_decode(input[65:0]word);
  logic[63:0]q,a;
  begin
   q=word[65:64]==2?64'd0:word[63:0];
   for(integer l=0;l<8;l++)a[l*8+:8]=word[65:64]==1?silu_exact(word[l*8+:8]):word[l*8+:8];
   canonical_decode={q,a};
  end
 endfunction
 logic[15:0]fill_tile,read_tile;logic[1:0]ready_bank;
 assign read_watermark=read_tile;
 logic[4:0]expected_index;logic[6:0]pixel_index;logic[2:0]group_index;
 logic read_exhausted,release_q,last_q;logic[1:0]select_q;
 wire put=s_valid&&s_ready;
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(put)for(integer t=0;t<4;t++)begin
  if(EXTERNAL_ENCODING)begin
   if(s_encoding[t]>2)$fatal(1,"R05_ENCODING invalid mode");
   if(s_encoding[t]==0&&s_quant[t*64+:64]!==s_activated[t*64+:64])$fatal(1,"R05_ENCODING identity premise");
   if(s_encoding[t]==2&&s_quant[t*64+:64]!==0)$fatal(1,"R05_ENCODING zero premise");
   if(s_encoding[t]==1)for(integer l=0;l<8;l++)
    if(s_activated[(t*8+l)*8+:8]!==canonical_silu[s_quant[(t*8+l)*8+:8]])$fatal(1,"R05_ENCODING silu premise");
  end
  if(s_quant[t*64+:64]!=s_activated[t*64+:64]&&s_quant[t*64+:64]!=0)
   for(integer l=0;l<8;l++)if(s_activated[(t*8+l)*8+:8]!==canonical_silu[s_quant[(t*8+l)*8+:8]])
    $fatal(1,"canonical retirement representation mismatch bank=%0d lane=%0d",t,l);
 end
`endif
 assign s_ready=rst_n&&fill_tile<TILES&&!ready_bank[fill_tile[0]];
 wire issue=rst_n&&read_tile<TILES&&ready_bank[read_tile[0]]&&!read_exhausted&&(!m_valid||m_ready);
 wire[1:0]select_bank=MODE==0?2'(pixel_index/16):MODE==1?2'((pixel_index/16)*2+group_index):2'(group_index);
 wire[4:0]wa={fill_tile[0],s_tag[4:1]};wire[4:0]ra={read_tile[0],pixel_index[3:0]};
 wire[65:0]lo_q[0:3],hi_q[0:3];
 assign retire_lwe=put&&!s_tag[0];assign retire_hwe=put&&s_tag[0];assign retire_re=issue;
 assign retire_wa=9'(wa);assign retire_ra=9'(ra);
 assign retire_select=select_bank;
 for(genvar t=0;t<4;t++)begin:external_retirement
  assign retire_wd[t]=canonical_encode(s_quant[t*64+:64],s_activated[t*64+:64],s_encoding[t]);
  assign lo_q[t]=retire_lrd[t];assign hi_q[t]=retire_hrd[t];
 end
 wire[127:0]expanded_lo=canonical_decode(lo_q[select_q]);
 wire[127:0]expanded_hi=canonical_decode(hi_q[select_q]);
 assign m_quant={expanded_hi[127:64],expanded_lo[127:64]};
 assign m_activated={expanded_hi[63:0],expanded_lo[63:0]};
 assign m_last=last_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   fill_tile<=0;read_tile<=0;ready_bank<=0;expected_index<=0;pixel_index<=0;group_index<=0;
   read_exhausted<=0;release_q<=0;last_q<=0;select_q<=0;m_valid<=0;protocol_error<=0;done<=0;
  end else begin
   if(put)begin
    if(s_tag[20:5]!=fill_tile||s_tag[4:0]!=expected_index||s_mask!=32'hffffffff)protocol_error<=1;
    expected_index<=expected_index+1;
    if(expected_index==31)begin ready_bank[fill_tile[0]]<=1;fill_tile<=fill_tile+1;end
   end
   if(m_valid&&m_ready)begin
    if(release_q)begin ready_bank[read_tile[0]]<=0;read_tile<=read_tile+1;pixel_index<=0;group_index<=0;read_exhausted<=0;end
    if(last_q)done<=1;
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     select_q<=select_bank;
     m_tag<={8'(EPOCH),32'(read_tile*M+pixel_index),16'(group_index),8'd0};
     release_q<=pixel_index==M-1&&group_index==G-1;
     last_q<=read_tile==TILES-1&&pixel_index==M-1&&group_index==G-1;
     if(group_index==G-1)begin
      group_index<=0;
      if(pixel_index==M-1)read_exhausted<=1;
      else pixel_index<=pixel_index+1;
     end else group_index<=group_index+1;
    end
   end
  end
 end
endmodule
