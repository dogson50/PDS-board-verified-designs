// Runtime TILE4 DDR view -> canonical raster/channel groups. Two four-row
// strips, one physical synchronous read and one write; no full tensor RAM.
// Source segments describe channel views of equal-sized producer tensors.
module p125_raster_reader #(
 parameter MAX_ROW_WORDS=640,localparam WORDS=4*MAX_ROW_WORDS,AW=$clog2(2*WORDS)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_groups,input logic[7:0]cfg_epoch,
 input logic[2:0]cfg_segments,
 input logic[3:0][31:0]cfg_base,input logic[3:0][15:0]cfg_offset,cfg_count,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[63:0]m_tag,output logic m_last,
 output logic protocol_error,output logic[31:0]source_bytes,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 logic[15:0]height,width,groups,nstripes;
 logic[7:0]epoch;logic[2:0]segments;
 logic[3:0][31:0]base;logic[3:0][15:0]offset,count;
 logic[31:0]group_bytes,strip_words;
 logic[15:0]load_stripe,emit_stripe,load_group,load_index;
 logic[31:0]emit_index,out_pixel;logic[15:0]out_group;
 logic[1:0]ready_bank;logic command_active,exhausted;
 logic[31:0]selected_base;logic[15:0]selected_group;
 integer cumulative;logic found;
 always_comb begin
  cumulative=0;selected_base=0;selected_group=0;found=0;
  for(integer i=0;i<4;i++)begin
   if(i<segments&&!found&&int'(load_group)<cumulative+int'(count[i]))begin
    selected_base=base[i];selected_group=16'(int'(load_group)-cumulative)+offset[i];found=1;
   end
   cumulative=cumulative+int'(count[i]);
  end
 end
 assign ready=!busy;
 assign rd_cmd=busy&&load_stripe<nstripes&&!ready_bank[load_stripe[0]]&&!command_active;
 assign rd_addr=selected_base+32'(selected_group)*group_bytes+32'(load_stripe)*32'(width)*64;
 assign rd_bytes=16'(width<<6);
 assign rd_ready=busy&&command_active;
 wire put=rd_valid&&rd_ready;
 wire issue=busy&&emit_stripe<nstripes&&ready_bank[emit_stripe[0]]&&!exhausted&&(!m_valid||m_ready);
 wire[31:0]raster=32'(load_index[3:2])*32'(width)+32'(load_index>>4)*4+32'(load_index[1:0]);
 wire[AW-1:0]wa=AW'(int'(load_stripe[0])*WORDS+raster*groups+load_group);
 wire[AW-1:0]ra=AW'(int'(emit_stripe[0])*WORDS+emit_index);
 (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:2*WORDS-1];
 always_ff@(posedge clk)begin
  if(put)mem[wa]<=rd_data;
  if(issue)m_data<=mem[ra];
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;source_bytes<=0;command_active<=0;
   height<=0;width<=0;groups<=0;nstripes<=0;epoch<=0;segments<=0;base<=0;offset<=0;count<=0;
   group_bytes<=0;strip_words<=0;load_stripe<=0;emit_stripe<=0;load_group<=0;load_index<=0;
   emit_index<=0;out_pixel<=0;out_group<=0;ready_bank<=0;exhausted<=0;m_valid<=0;m_last<=0;m_tag<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   if(start&&ready)begin
    if(cfg_h==0||cfg_w==0||cfg_h[1:0]!=0||cfg_w[1:0]!=0||cfg_groups==0||
       32'(cfg_w)*32'(cfg_groups)>MAX_ROW_WORDS||cfg_segments==0||cfg_segments>4||
       32'(cfg_count[0])+32'(cfg_count[1])+32'(cfg_count[2])+32'(cfg_count[3])!=cfg_groups)protocol_error<=1;
    height<=cfg_h;width<=cfg_w;groups<=cfg_groups;nstripes<=cfg_h>>2;epoch<=cfg_epoch;segments<=cfg_segments;
    base<=cfg_base;offset<=cfg_offset;count<=cfg_count;group_bytes<=32'(cfg_h)*32'(cfg_w)*16;
    strip_words<=32'(cfg_w)*32'(cfg_groups)*4;busy<=1;done<=0;source_bytes<=0;command_active<=0;
    load_stripe<=0;emit_stripe<=0;load_group<=0;load_index<=0;emit_index<=0;out_pixel<=0;out_group<=0;
    ready_bank<=0;exhausted<=0;m_valid<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin command_active<=1;load_index<=0;if(!found)protocol_error<=1;end
   if(put)begin
    if(rd_keep!=16'hffff||rd_last!=(load_index==width*4-1))protocol_error<=1;
    if(issue&&wa==ra)protocol_error<=1;
    source_bytes<=source_bytes+16;load_index<=load_index+1;
    if(rd_last)begin
     command_active<=0;
     if(load_group==groups-1)begin
      load_group<=0;ready_bank[load_stripe[0]]<=1;load_stripe<=load_stripe+1;
     end else load_group<=load_group+1;
    end
   end
   if(m_valid&&m_ready&&m_last)begin busy<=0;done<=1;end
   if(m_valid&&m_ready&&exhausted)begin
    ready_bank[emit_stripe[0]]<=0;emit_stripe<=emit_stripe+1;emit_index<=0;exhausted<=0;
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     m_tag<={epoch,out_pixel,out_group,8'd0};
     m_last<=emit_stripe==nstripes-1&&emit_index==strip_words-1;
     if(out_group==groups-1)begin out_group<=0;out_pixel<=out_pixel+1;end else out_group<=out_group+1;
     if(emit_index==strip_words-1)exhausted<=1;else emit_index<=emit_index+1;
    end
   end
  end
 end
endmodule

// Runtime TILE4 DDR view -> canonical raster/channel groups. Two four-row
// strips, one physical synchronous read and one write; no full tensor RAM.
// Source segments describe channel views of equal-sized producer tensors.
module p125_raster_reader_external #(
 parameter MAX_ROW_WORDS=640,B16_FULL_SPAN=0,localparam WORDS=4*MAX_ROW_WORDS,AW=$clog2(2*WORDS)
)(
 output logic[3:0]feature_we,feature_re,
 output logic[3:0][10:0]feature_wa,feature_ra,
 output logic[3:0][127:0]feature_wd,input logic[3:0][127:0]feature_rd,
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_groups,input logic[7:0]cfg_epoch,
 input logic[2:0]cfg_segments,
 input logic[3:0][31:0]cfg_base,input logic[3:0][15:0]cfg_offset,cfg_count,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[63:0]m_tag,output logic m_last,
 output logic protocol_error,output logic[31:0]source_bytes,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 logic[15:0]height,width,groups,nstripes;
 logic[7:0]epoch;logic[2:0]segments;
 logic[3:0][31:0]base;logic[3:0][15:0]offset,count;
 logic[31:0]group_bytes,strip_words;
 logic[15:0]load_stripe,emit_stripe,load_group,load_index;
 logic[31:0]emit_index,out_pixel;logic[15:0]out_group;
 logic[1:0]ready_bank;logic command_active,exhausted;
 logic[31:0]selected_base;logic[15:0]selected_group;
 integer cumulative;logic found;
 always_comb begin
  cumulative=0;selected_base=0;selected_group=0;found=0;
  for(integer i=0;i<4;i++)begin
   if(i<segments&&!found&&int'(load_group)<cumulative+int'(count[i]))begin
    selected_base=base[i];selected_group=16'(int'(load_group)-cumulative)+offset[i];found=1;
   end
   cumulative=cumulative+int'(count[i]);
  end
 end
 assign ready=!busy;
 assign rd_cmd=busy&&load_stripe<nstripes&&!ready_bank[load_stripe[0]]&&!command_active;
 assign rd_addr=B16_FULL_SPAN?base[0]+32'(load_stripe)*strip_words*16:selected_base+32'(selected_group)*group_bytes+32'(load_stripe)*32'(width)*64;
 assign rd_bytes=B16_FULL_SPAN?16'(strip_words<<4):16'(width<<6);
 assign rd_ready=busy&&command_active;
 wire put=rd_valid&&rd_ready;
 wire issue=busy&&emit_stripe<nstripes&&ready_bank[emit_stripe[0]]&&!exhausted&&(!m_valid||m_ready);
 wire[31:0]raster=32'(load_index[3:2])*32'(width)+32'(load_index>>4)*4+32'(load_index[1:0]);
 // strip_words holds (width*groups*4) modulo 2^32 from the same config edge.
 // For AW<=30 its shifted low AW bits equal width*groups exactly modulo 2^AW.
 // Distribute the row term to avoid cascaded row*width then raster*groups.
 wire[31:0]b16_pixel=(32'(load_index)/(32'(groups)<<4))*16+32'(load_index[3:0]);
 wire[15:0]b16_group=16'((32'(load_index)>>4)%groups);
 wire[AW-1:0]wa=B16_FULL_SPAN?AW'(int'(load_stripe[0])*WORDS+b16_pixel*groups+b16_group):(AW<=30)?
   AW'(int'(load_stripe[0])*WORDS+
       AW'(load_index[3:2])*AW'(strip_words>>2)+
       AW'({load_index[15:4],load_index[1:0]})*AW'(groups)+AW'(load_group)):
   AW'(int'(load_stripe[0])*WORDS+raster*groups+load_group);
 wire[AW-1:0]ra=AW'(int'(emit_stripe[0])*WORDS+emit_index);
 logic[1:0]feature_read_bank;
 for(genvar b=0;b<4;b++)begin:external_feature_bank
  assign feature_we[b]=put&&wa[1:0]==b;
  assign feature_re[b]=issue&&ra[1:0]==b;
  assign feature_wa[b]=11'(wa>>2);assign feature_ra[b]=11'(ra>>2);
  assign feature_wd[b]=rd_data;
 end
 assign m_data=feature_rd[feature_read_bank]
`ifndef SYNTHESIS
 ^128'($test$plusargs("FAULT_DATA"))
`endif
 ;
 always_ff@(posedge clk)begin
  if(issue)feature_read_bank<=ra[1:0];
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;source_bytes<=0;command_active<=0;
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))height<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))width<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))groups<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))nstripes<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))epoch<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))segments<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))base<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))offset<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))count<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))group_bytes<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))strip_words<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_stripe<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))emit_stripe<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_group<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_index<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))emit_index<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))out_pixel<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))out_group<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   ready_bank<=0;exhausted<=0;m_valid<=0;
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))m_last<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))m_tag<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
  end else begin
   if(rd_error)protocol_error<=1;
   if(start&&ready)begin
    if(cfg_h==0||cfg_w==0||cfg_h[1:0]!=0||cfg_w[1:0]!=0||cfg_groups==0||
       32'(cfg_w)*32'(cfg_groups)>MAX_ROW_WORDS||cfg_segments==0||cfg_segments>4||
       32'(cfg_count[0])+32'(cfg_count[1])+32'(cfg_count[2])+32'(cfg_count[3])!=cfg_groups)protocol_error<=1;
    if(B16_FULL_SPAN&&(cfg_segments!=1||cfg_offset[0]!=0||cfg_count[0]!=cfg_groups))protocol_error<=1;
    height<=cfg_h;width<=cfg_w;groups<=cfg_groups;nstripes<=cfg_h>>2;epoch<=cfg_epoch;segments<=cfg_segments;
    base<=cfg_base;offset<=cfg_offset;count<=cfg_count;group_bytes<=32'(cfg_h)*32'(cfg_w)*16;
    strip_words<=32'(cfg_w)*32'(cfg_groups)*4;busy<=1;done<=0;source_bytes<=0;command_active<=0;
    load_stripe<=0;emit_stripe<=0;load_group<=0;load_index<=0;emit_index<=0;out_pixel<=0;out_group<=0;
    ready_bank<=0;exhausted<=0;m_valid<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin command_active<=1;load_index<=0;if(!found)protocol_error<=1;end
   if(put)begin
    if(rd_keep!=16'hffff||rd_last!=(B16_FULL_SPAN?load_index==strip_words-1:load_index==width*4-1))protocol_error<=1;
    if(issue&&wa==ra)protocol_error<=1;
    source_bytes<=source_bytes+16;load_index<=load_index+1;
    if(rd_last)begin
     command_active<=0;
     if(B16_FULL_SPAN||load_group==groups-1)begin
      load_group<=0;ready_bank[load_stripe[0]]<=1;load_stripe<=load_stripe+1;
     end else load_group<=load_group+1;
    end
   end
   if(m_valid&&m_ready&&m_last)begin busy<=0;done<=1;end
   if(m_valid&&m_ready&&exhausted)begin
    ready_bank[emit_stripe[0]]<=0;emit_stripe<=emit_stripe+1;emit_index<=0;exhausted<=0;
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     m_tag<={epoch,out_pixel,out_group,8'd0}
`ifndef SYNTHESIS
 ^64'($test$plusargs("FAULT_CONTROL"))
`endif
 ;
     m_last<=emit_stripe==nstripes-1&&emit_index==strip_words-1;
     if(out_group==groups-1)begin out_group<=0;out_pixel<=out_pixel+1;end else out_group<=out_group+1;
     if(emit_index==strip_words-1)exhausted<=1;else emit_index<=emit_index+1;
    end
   end
  end
 end
`ifndef SYNTHESIS
 logic p215_job_initialized=0,p215_tag_initialized=0;
 integer p215_live_cycles=0,p215_tag_reads=0;
 always_ff@(posedge clk)begin
  if(!rst_n)begin p215_job_initialized<=0;p215_tag_initialized<=0;end
  else begin
   if(start&&ready)p215_job_initialized<=1;
   if(issue)p215_tag_initialized<=1;
   if(busy)begin
    if(!p215_job_initialized)$fatal(1,"P215_UNINITIALIZED_METADATA");
    p215_live_cycles++;
   end
   if(m_valid)begin
    if(!p215_tag_initialized)$fatal(1,"P215_UNINITIALIZED_TAG");
    p215_tag_reads++;
   end
  end
 end
`endif

endmodule
