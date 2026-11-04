// Rearm the same two physical line banks for op36 (20x20x256) and
// op41 (40x40x128). Shape/epoch counters reset at a completed job boundary;
// the payload RAM is never reset or duplicated for the second operation.
module p125_graph74_upsample #(
 parameter MAX_ROW_WORDS=320,BOUND_GEOMETRY=0,LOAD_CURSOR=0,OUTPUT_CURSOR=0,ADDRESS_CURSOR=0,
 localparam AW=$clog2(2*MAX_ROW_WORDS),WB=BOUND_GEOMETRY?$clog2(MAX_ROW_WORDS+1):16,
 XB=BOUND_GEOMETRY?WB+1:16,RB=BOUND_GEOMETRY?WB:32
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_groups,input logic[7:0]cfg_epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,input logic[63:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[63:0]m_tag,output logic m_last,protocol_error
);
 (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:2*MAX_ROW_WORDS-1];
 logic[15:0]height,load_y,oy;logic[WB-1:0]width,groups,row_words,load_word,load_x,load_g,og;
 logic[XB-1:0]ox;logic[31:0]load_pixel,output_pixel;logic[RB-1:0]read_column;
 logic[7:0]epoch;logic[1:0]ready_bank;
 logic exhausted,release_q,release_bank,last_q;
 wire put=s_valid&&s_ready;
 wire issue=busy&&!exhausted&&ready_bank[oy[1]]&&(!m_valid||m_ready);
 assign ready=!busy;assign m_last=last_q;
 assign s_ready=rst_n&&busy&&load_y<height&&!ready_bank[load_y[0]];
 wire[AW-1:0]wa=AW'(int'(load_y[0])*MAX_ROW_WORDS+load_word);
 wire[AW-1:0]ra=AW'(int'(oy[1])*MAX_ROW_WORDS+(ADDRESS_CURSOR?read_column:(ox>>1)*groups)+og);
 always_ff@(posedge clk)begin
  if(!rst_n)begin load_pixel<=0;output_pixel<=0;read_column<=0;end
  else begin
   if(start&&ready)begin load_pixel<=0;output_pixel<=0;read_column<=0;end
   if(put&&load_g==groups-1&&LOAD_CURSOR)load_pixel<=load_pixel+1'b1;
   if(issue&&og==groups-1)begin
    if(OUTPUT_CURSOR)begin
     if(ox==width*2-1&&oy==16'hffff)output_pixel<=0;
     else output_pixel<=output_pixel+1'b1;
    end
    if(ADDRESS_CURSOR)begin
     if(ox==width*2-1)read_column<=0;
     else if(ox[0])read_column<=read_column+groups;
    end
   end
  end
 end
 always_ff@(posedge clk)begin
  if(put)mem[wa]<=s_data;
  if(issue)m_data<=mem[ra]
`ifndef SYNTHESIS
 ^128'($test$plusargs("FAULT_DATA"))
`endif
 ;
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;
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
   if($test$plusargs("POISON_RESET"))row_words<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))epoch<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
   ready_bank<=0;
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_y<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_word<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_x<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))load_g<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))oy<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))ox<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))og<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))exhausted<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
   m_valid<=0;release_q<=0;last_q<=0;
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))release_bank<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
`ifndef SYNTHESIS
   if($test$plusargs("POISON_RESET"))m_tag<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;
`endif
   
  end else begin
   if(start&&ready)begin
    if(cfg_h==0||cfg_w==0||cfg_groups==0||32'(cfg_w)*cfg_groups>MAX_ROW_WORDS)protocol_error<=1;
    busy<=1;done<=0;height<=cfg_h;width<=cfg_w;groups<=cfg_groups;epoch<=cfg_epoch;
    row_words<=cfg_w*cfg_groups;ready_bank<=0;load_y<=0;load_word<=0;load_x<=0;load_g<=0;
    oy<=0;ox<=0;og<=0;exhausted<=0;m_valid<=0;release_q<=0;last_q<=0;release_bank<=0;
   end
   if(put)begin
    if(s_tag!={epoch,(LOAD_CURSOR?load_pixel:32'(load_y*width+load_x)),16'(load_g),8'd0})protocol_error<=1;
    if(issue&&wa==ra)protocol_error<=1;
    if(load_g==groups-1)begin load_g<=0;if(load_x==width-1)load_x<=0;else load_x<=load_x+1;end
    else load_g<=load_g+1;
    if(load_word==row_words-1)begin load_word<=0;load_y<=load_y+1;ready_bank[load_y[0]]<=1;end
    else load_word<=load_word+1;
   end
   if(m_valid&&m_ready)begin
    if(release_q)ready_bank[release_bank]<=0;
    if(last_q)begin done<=1;busy<=0;end
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     m_tag<={epoch,(OUTPUT_CURSOR?output_pixel:32'(oy*(width*2)+ox)),16'(og),8'd0}
`ifndef SYNTHESIS
 ^64'($test$plusargs("FAULT_CONTROL"))
`endif
 ;
     release_q<=oy[0]&&ox==width*2-1&&og==groups-1;release_bank<=oy[1];
     last_q<=oy==height*2-1&&ox==width*2-1&&og==groups-1;
     if(og==groups-1)begin
      og<=0;
      if(ox==width*2-1)begin ox<=0;oy<=oy+1;if(oy==height*2-1)exhausted<=1;end
      else ox<=ox+1;
     end else og<=og+1;
    end
   end
  end
 end
`ifndef SYNTHESIS
 logic p210_job_initialized=0,p210_tag_initialized=0;
 integer p210_live_cycles=0,p210_tag_reads=0;
 always_ff@(posedge clk)begin
  if(!rst_n)begin p210_job_initialized<=0;p210_tag_initialized<=0;end
  else begin
   if(start&&ready)p210_job_initialized<=1;
   if(issue)p210_tag_initialized<=1;
   if(busy)begin
    if(!p210_job_initialized)$fatal(1,"P210_UNINITIALIZED_METADATA");
    p210_live_cycles++;
   end
   if(m_valid)begin
    if(!p210_tag_initialized)$fatal(1,"P210_UNINITIALIZED_TAG");
    p210_tag_reads++;
   end
  end
 end
`endif

endmodule
