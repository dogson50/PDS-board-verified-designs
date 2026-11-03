// Generic raster -> TILE4 mirror. The existing two physical banks contain
// even/odd pixels, each with two fixed1280-word slot halves. Both1R1W read
// ports serve a pair in parallel. Payload capacity, mirrors and Fence remain.
module p125_runtime_mirror_external #(
 parameter MAX_ROW_WORDS=640,BOUNDED_INDEX=0,BOUNDED_GROUPS=0,BOUNDED_STRIPES=0,EXTERNAL_GROUP_BYTES=0,
 localparam SLOT=4*MAX_ROW_WORDS,INDEX_BITS=BOUNDED_INDEX?$clog2(SLOT+1):32,
 WIDTH_BITS=BOUNDED_GROUPS?$clog2(MAX_ROW_WORDS+1):16,
 GROUP_BITS=BOUNDED_GROUPS?$clog2(MAX_ROW_WORDS/4+1):16,
 STRIPE_BITS=BOUNDED_STRIPES?14:16,PIXEL_BITS=BOUNDED_INDEX?(16+$clog2(MAX_ROW_WORDS+1)):32,
 LOCAL_BITS=BOUNDED_INDEX?$clog2(SLOT+1):16
)(
 input logic[31:0]cfg_prepared_group_bytes,
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_groups,input logic[7:0]cfg_epoch,
 input logic[31:0]cfg_act_base,cfg_quant_base,input logic cfg_quant,
 input logic s_valid,output logic s_ready,input logic[127:0]s_quant,s_activated,
 input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error,
 output logic mirror_mem_we,mirror_mem_re,
 output logic[12:0]mirror_mem_wa,mirror_mem_ra,
 output logic[255:0]mirror_mem_wd,input logic[255:0]mirror_mem_rd,
 input logic[511:0]mirror_pair_rd
);
 logic[15:0]height;logic[WIDTH_BITS-1:0]width;logic[GROUP_BITS-1:0]groups;
 logic[STRIPE_BITS-1:0]stripes;logic[7:0]epoch;logic write_quant;
 logic[31:0]act_base,quant_base,group_bytes;logic[INDEX_BITS-1:0]words,fill_index;logic[PIXEL_BITS-1:0]fill_pixel;
 logic[STRIPE_BITS-1:0]fill_stripe,read_stripe;logic[GROUP_BITS-1:0]fill_group,read_group;logic[LOCAL_BITS-1:0]local_index;
 logic[11:0]fill_pair_base;
 // Modulo13-bit increments cover every legal slot (<=1280 pairs).
 // Setup arithmetic is outside the read/issue feedback loop.
 logic[12:0]pair_offset,source_last,row_step,quad_step;
 logic[31:0]stripe_bytes,stripe_act_addr,stripe_quant_addr,group_addr,packet_addr;
 wire[12:0]pair_step=local_index[1]?
   (local_index[3:2]==2'd3 ?quad_step:row_step):13'(groups);
 logic[1:0]ready_bank;logic phase,rd_phase,exhausted;
 wire put=s_valid&&s_ready;
 assign ready=!busy;
 assign s_ready=rst_n&&busy&&fill_stripe<stripes&&!ready_bank[fill_stripe[0]];
 // A source write is consumable only on a later edge. The last word
 // of each physical even/odd pair is the independent readiness frontier.
 wire[31:0]pair_source_last={19'd0,source_last};
 wire pair_ready=ready_bank[read_stripe[0]]||
                 (read_stripe==fill_stripe&&pair_source_last<fill_index);
 wire issue=busy&&read_stripe<stripes&&pair_ready&&!exhausted&&(!m_valid||m_ready);
 wire read_end=({1'b0,read_group}+17'd1)=={1'b0,groups}&&({2'b0,local_index}+18'd2)=={width,2'b00};
 // Encoded write address selects physical pixel-parity bank. A read uses
 // the same local address in both banks. A slot is fixed, independent of G.
 wire[12:0]wa=13'(int'(fill_pixel[0])*SLOT+int'(fill_stripe[0])*(SLOT/2)+int'(fill_pair_base)+int'(fill_group));
 wire[12:0]ra=13'(int'(read_stripe[0])*(SLOT/2)+int'(pair_offset));
 assign mirror_mem_we=put;assign mirror_mem_re=issue;
 assign mirror_mem_wa=wa;assign mirror_mem_ra=ra;
 assign mirror_mem_wd={s_quant,s_activated};
 wire[255:0]even_word=mirror_pair_rd[255:0],odd_word=mirror_pair_rd[511:256];
 assign m_data=rd_phase?{odd_word[255:128],even_word[255:128]}:{odd_word[127:0],even_word[127:0]};
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;ready_bank<=0;fill_stripe<=0;read_stripe<=0;fill_index<=0;fill_pixel<=0;
   fill_group<=0;fill_pair_base<=0;read_group<=0;local_index<=0;phase<=0;rd_phase<=0;exhausted<=0;m_valid<=0;
   height<=0;width<=0;groups<=0;stripes<=0;epoch<=0;write_quant<=0;act_base<=0;quant_base<=0;words<=0;group_bytes<=0;
   m_addr<=0;m_flush<=0;m_last<=0;
   pair_offset<=0;source_last<=0;row_step<=0;quad_step<=0;
   stripe_bytes<=0;stripe_act_addr<=0;stripe_quant_addr<=0;group_addr<=0;packet_addr<=0;
  end else begin
   if(start&&ready)begin
    if(cfg_h==0||cfg_h[1:0]!=0||cfg_w==0||cfg_w[1:0]!=0||cfg_groups==0||cfg_w*cfg_groups>MAX_ROW_WORDS)protocol_error<=1;
    busy<=1;done<=0;height<=cfg_h;width<=cfg_w;groups<=cfg_groups;stripes<=cfg_h>>2;epoch<=cfg_epoch;write_quant<=cfg_quant;
    act_base<=cfg_act_base;quant_base<=cfg_quant_base;words<=32'(cfg_w)*cfg_groups*4;group_bytes<=EXTERNAL_GROUP_BYTES?cfg_prepared_group_bytes:32'(cfg_h)*cfg_w*16;
    pair_offset<=0;source_last<=13'(cfg_groups);
    row_step<=13'((32'(cfg_w>>1)*cfg_groups)-32'(cfg_groups));
    quad_step<=13'(32'(cfg_groups)-3*(32'(cfg_w>>1)*cfg_groups));
    stripe_bytes<=32'(cfg_w)<<6;stripe_act_addr<=cfg_act_base;stripe_quant_addr<=cfg_quant_base;
    group_addr<=cfg_act_base;packet_addr<=cfg_act_base;
    ready_bank<=0;fill_stripe<=0;read_stripe<=0;fill_index<=0;fill_pixel<=0;fill_group<=0;fill_pair_base<=0;
    read_group<=0;local_index<=0;phase<=0;rd_phase<=0;exhausted<=0;m_valid<=0;
   end
   if(put)begin
    if(s_tag!={epoch,32'(fill_pixel),16'(fill_group),8'd0}||s_last!=(({1'b0,fill_stripe}+17'd1)=={1'b0,stripes}&&(fill_index+32'd1)==words))protocol_error<=1;
    if(({1'b0,fill_group}+17'd1)=={1'b0,groups})begin
     fill_group<=0;fill_pixel<=fill_pixel+1;
     if(fill_pixel[0])fill_pair_base<=fill_pair_base+12'(groups);
    end else fill_group<=fill_group+1;
    if((fill_index+32'd1)==words)begin
     ready_bank[fill_stripe[0]]<=1;fill_index<=0;fill_pair_base<=0;fill_stripe<=fill_stripe+1;
    end else fill_index<=fill_index+1;
   end
   if(m_valid&&m_ready)begin
    if(m_flush&&(rd_phase||!write_quant))begin
     ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;read_group<=0;local_index<=0;phase<=0;exhausted<=0;
     pair_offset<=0;source_last<=13'(groups);
     stripe_act_addr<=stripe_act_addr+stripe_bytes;stripe_quant_addr<=stripe_quant_addr+stripe_bytes;
     group_addr<=stripe_act_addr+stripe_bytes;packet_addr<=stripe_act_addr+stripe_bytes;
    end
    if(m_last)begin done<=1;busy<=0;end
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     rd_phase<=phase;m_flush<=read_end;
     m_last<=read_end&&(phase||!write_quant)&&({1'b0,read_stripe}+17'd1)=={1'b0,stripes};
     m_addr<=packet_addr;
     if(({2'b0,local_index}+18'd2)=={width,2'b00})begin
      local_index<=0;
      if(({1'b0,read_group}+17'd1)=={1'b0,groups})begin
       read_group<=0;pair_offset<=0;source_last<=13'(groups);
       if(phase||!write_quant)exhausted<=1;
       else begin phase<=1;group_addr<=stripe_quant_addr;packet_addr<=stripe_quant_addr;end
      end else begin
       read_group<=read_group+1;pair_offset<=13'(read_group+1);source_last<=13'(groups)+13'(read_group+1);
       group_addr<=group_addr+group_bytes;packet_addr<=group_addr+group_bytes;
      end
     end else begin
      local_index<=local_index+2;pair_offset<=pair_offset+pair_step;source_last<=source_last+13'(pair_step<<1);
      packet_addr<=packet_addr+32;
     end
    end
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(issue)begin
   if(pair_offset!=13'((((32'(local_index[3:2])*width+32'(local_index>>4)*4+32'(local_index[1:0]))>>1)*groups)+read_group))
    $fatal(1,"arch30 incremental physical address mismatch");
   if(pair_source_last!=({19'd0,pair_offset}<<1)+32'(groups)-32'(read_group))
    $fatal(1,"arch30 incremental completed-write frontier mismatch");
   if(packet_addr!=(phase?quant_base:act_base)+32'(read_group)*group_bytes+32'(read_stripe)*width*64+32'(local_index)*16)
    $fatal(1,"arch30 incremental DDR address mismatch");
  end
  if(issue&&!ready_bank[read_stripe[0]]&&
     (read_stripe!=fill_stripe||pair_source_last>=fill_index))
   $fatal(1,"arch29 read beyond physically completed source frontier");
  if(issue&&(local_index[0]||ra>=SLOT))$fatal(1,"arch14 unpaired/out-of-range mirror read");
  if(put&&(wa>=2*SLOT||(wa%SLOT)/(SLOT/2)!=int'(fill_stripe[0])))$fatal(1,"arch14 write outside owned slot");
  if(issue&&put&&wa%SLOT==ra)$fatal(1,"arch14 physical mirror read/write alias");
 end
`endif
endmodule
