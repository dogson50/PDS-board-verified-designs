// Sequential blocked-C16 packetization. No raster/TILE4 permutation is stored.
module p107_linear_mirror #(
 parameter BLOCK=32,MAX_GROUPS=16,
 localparam LB=$clog2(BLOCK),SLOT=BLOCK*MAX_GROUPS/2,
 IW=$clog2(BLOCK*MAX_GROUPS+1)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[31:0]cfg_pixels,cfg_prepared_block_words,cfg_prepared_block_bytes,
 input logic cfg_raster,cfg_batch4k,input logic[31:0]cfg_bytes,
 input logic[15:0]cfg_groups,input logic[7:0]cfg_epoch,
 input logic[31:0]cfg_act_base,cfg_quant_base,input logic cfg_quant,
 input logic s_valid,output logic s_ready,input logic[127:0]s_quant,s_activated,
 input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error,
 output logic mirror_mem_we,mirror_mem_re,
 output logic[12:0]mirror_mem_wa,mirror_mem_ra,
 output logic[255:0]mirror_mem_wd,input logic[511:0]mirror_pair_rd
);
 logic[31:0]blocks,fill_block,read_block,fill_pixel,block_bytes;
 logic[31:0]act_addr,quant_addr,packet_addr;
 logic[IW-1:0]words,fill_index,read_index;
 logic[4:0]groups,fill_group;
 logic[7:0]epoch;logic[1:0]ready_bank;
 logic raster_input;
 logic write_quant,phase,rd_phase,exhausted;
 wire put=s_valid&&s_ready;
 logic[IW-1:0]raster_block_offset;
 wire[IW-1:0]write_index=raster_input?raster_block_offset+IW'((fill_group<<LB)+fill_pixel[LB-1:0]):fill_index;
 logic[IW:0]raster_read_frontier;logic[4:0]raster_read_group;

 // Geometry is constant throughout a job; prepare modular frontier steps once.
 logic[IW:0]frontier_pixel_step,frontier_group_step,frontier_block_step;
 always_ff@(posedge clk)begin
  if(!rst_n)begin frontier_pixel_step<=0;frontier_group_step<=0;frontier_block_step<=0;end
  else if(start&&ready)begin
   frontier_pixel_step<=(IW+1)'(cfg_groups)<<1;
   frontier_group_step<=-((IW+1)'(cfg_groups)<<LB)+((IW+1)'(cfg_groups)<<1)+1'b1;
   frontier_block_step<=(IW+1)'(cfg_groups)+1'b1;
  end
 end
 wire[IW:0]frontier_step=read_index[LB-1:0]==BLOCK-2?
    (raster_read_group+5'd1==groups?frontier_block_step:frontier_group_step):frontier_pixel_step;
 (* syn_keep=1 *) wire[IW:0]frontier_next=raster_read_frontier+frontier_step;
 wire pair_ready=ready_bank[read_block[0]]||
   (read_block==fill_block&&(raster_input?raster_read_frontier<fill_index:read_index+IW'(1)<fill_index));
 wire issue=busy&&read_block<blocks&&pair_ready&&
            !exhausted&&(!m_valid||m_ready);
 wire read_end=read_index+IW'(2)==words;
 assign ready=!busy;
 assign s_ready=rst_n&&busy&&fill_block<blocks&&!ready_bank[fill_block[0]];
 assign mirror_mem_we=put;assign mirror_mem_re=issue;
 assign mirror_mem_wa=13'(write_index[0]*2*SLOT+fill_block[0]*SLOT+(write_index>>1));
 assign mirror_mem_ra=13'(read_block[0]*SLOT+(read_index>>1));
 assign mirror_mem_wd={s_quant,s_activated};
 wire[255:0]even_word=mirror_pair_rd[255:0],odd_word=mirror_pair_rd[511:256];
 assign m_data=rd_phase?{odd_word[255:128],even_word[255:128]}:
                        {odd_word[127:0],even_word[127:0]};
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;m_valid<=0;m_addr<=0;m_flush<=0;m_last<=0;
   blocks<=0;fill_block<=0;read_block<=0;fill_pixel<=0;block_bytes<=0;
   act_addr<=0;quant_addr<=0;packet_addr<=0;words<=0;fill_index<=0;read_index<=0;
   groups<=0;fill_group<=0;epoch<=0;ready_bank<=0;write_quant<=0;
   phase<=0;rd_phase<=0;exhausted<=0;raster_input<=0;raster_block_offset<=0;raster_read_frontier<=0;raster_read_group<=0;
  end else begin
   if(start&&ready)begin
    raster_block_offset<=0;raster_read_frontier<=(IW+1)'(cfg_groups);raster_read_group<=0;
    if(cfg_pixels==0||(|cfg_pixels[LB-1:0])||cfg_groups==0||cfg_groups>MAX_GROUPS||
       cfg_prepared_block_words!=(32'(cfg_groups)<<LB)||
       cfg_prepared_block_bytes!=(32'(cfg_groups)<<(LB+4))||
       (|cfg_act_base[4:0])||(cfg_quant&&(|cfg_quant_base[4:0])))protocol_error<=1;
    busy<=1;done<=0;m_valid<=0;m_flush<=0;m_last<=0;raster_input<=cfg_raster;
    blocks<=cfg_batch4k?(cfg_bytes>>12):(cfg_pixels>>LB);fill_block<=0;read_block<=0;fill_pixel<=0;
    block_bytes<=cfg_batch4k?32'd4096:cfg_prepared_block_bytes;words<=cfg_batch4k?IW'(256):IW'(cfg_prepared_block_words);
    act_addr<=cfg_act_base;quant_addr<=cfg_quant_base;packet_addr<=cfg_act_base;
    fill_index<=0;read_index<=0;groups<=5'(cfg_groups);fill_group<=0;
    epoch<=cfg_epoch;ready_bank<=0;write_quant<=cfg_quant;
    phase<=0;rd_phase<=0;exhausted<=0;
   end
   if(put)begin
    if(s_tag!={epoch,fill_pixel,16'(fill_group),8'd0}||
       s_last!=((fill_block+1==blocks)&&(fill_index+1==words)))protocol_error<=1;
    if(fill_index+IW'(1)==words)begin
     ready_bank[fill_block[0]]<=1;fill_block<=fill_block+1;fill_index<=0;raster_block_offset<=0;
    end else fill_index<=fill_index+1'b1;
    if(raster_input)begin
     if(fill_group+5'd1==groups)begin
      fill_group<=0;fill_pixel<=fill_pixel+1;
      if((&fill_pixel[LB-1:0])&&fill_index+IW'(1)!=words)raster_block_offset<=raster_block_offset+(IW'(groups)<<LB);
     end
     else fill_group<=fill_group+1'b1;
    end else if(&fill_index[LB-1:0])begin
     if(fill_group+5'd1==groups)begin fill_group<=0;fill_pixel<=fill_pixel+1;end
     else begin fill_group<=fill_group+1'b1;fill_pixel<=fill_pixel-32'(BLOCK-1);end
    end else fill_pixel<=fill_pixel+1;
   end
   if(m_valid&&m_ready)begin
    if(m_flush&&(rd_phase||!write_quant))begin
     ready_bank[read_block[0]]<=0;read_block<=read_block+1;
     read_index<=0;phase<=0;exhausted<=0;raster_read_frontier<=(IW+1)'(groups);raster_read_group<=0;
     act_addr<=act_addr+block_bytes;quant_addr<=quant_addr+block_bytes;
     packet_addr<=act_addr+block_bytes;
    end
    if(m_last)begin busy<=0;done<=1;end
   end
   if(!(start&&ready)&&!(m_valid&&m_ready&&m_flush&&(rd_phase||!write_quant)))
    raster_read_frontier<=raster_read_frontier^({(IW+1){issue}}&(raster_read_frontier^frontier_next));
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     if(read_index[LB-1:0]==BLOCK-2)begin
      if(raster_read_group+5'd1==groups)raster_read_group<=0;
      else raster_read_group<=raster_read_group+1;
     end
     m_addr<=packet_addr;rd_phase<=phase;m_flush<=read_end;
     m_last<=read_end&&(phase||!write_quant)&&read_block+1==blocks;
     if(read_end)begin
      read_index<=0;
      if(phase||!write_quant)exhausted<=1;
      else begin phase<=1;packet_addr<=quant_addr;raster_read_frontier<=(IW+1)'(groups);raster_read_group<=0;end
     end else begin read_index<=read_index+IW'(2);packet_addr<=packet_addr+32;end
    end
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(issue&&(mirror_mem_ra>=2*SLOT||read_index[0]))$fatal(1,"P107 read bound");
  if(put&&mirror_mem_wa>=4*SLOT)$fatal(1,"P107 write bound");
  if(issue&&put&&mirror_mem_wa%(2*SLOT)==mirror_mem_ra)$fatal(1,"P107 live alias");
 end
`endif
endmodule
