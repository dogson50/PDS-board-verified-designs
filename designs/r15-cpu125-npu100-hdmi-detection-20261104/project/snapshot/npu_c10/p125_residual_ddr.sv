// Same8KiB1R1W physical A memory for both standalone and actual Conv join.
module p125_residual_ddr #(
 parameter CHUNK=8192,localparam WORDS=CHUNK/16,AW=$clog2(WORDS)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[31:0]cfg_a,cfg_b,cfg_dst,cfg_bytes,cfg_a_stride,input logic[2:0]cfg_a_ratio_shift,input logic[15:0]cfg_a_chunk_bytes,
 input logic cfg_stream,input logic[15:0]cfg_width,cfg_height,cfg_groups,
 input logic stream_valid,output logic stream_ready,
 input logic[127:0]stream_data,input logic[31:0]stream_offset,input logic stream_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 logic mode;


`ifndef SYNTHESIS
 logic p197_seen_b,p197_seen_partial,p197_seen_output;
 integer p197_b_reads=0,p197_high_reads=0,p197_valid_reads=0;
 always_ff@(posedge clk)begin
  if(!rst_n||(start&&ready))begin
   p197_seen_b<=0;p197_seen_partial<=0;p197_seen_output<=0;
  end else begin
   if(pack_low[mode]||pack_high[mode])begin
    if(!p197_seen_b)$fatal(1,"P197_UNINITIALIZED_B");
    p197_b_reads++;
   end
   p197_seen_b<=memory_re||(p197_seen_b&&!(pack_low[mode]||pack_high[mode]));
   if(pack_low[mode])p197_seen_partial<=1;
   if(pack_high[mode])begin
    if(!p197_seen_partial)$fatal(1,"P197_UNINITIALIZED_PARTIAL");
    p197_seen_partial<=0;p197_seen_output<=1;p197_high_reads++;
   end
   if(m_valid)begin
    if(!p197_seen_output)$fatal(1,"P197_UNINITIALIZED_OUTPUT");
    p197_valid_reads++;
   end
  end
 end
`endif
 wire[127:0]shared_sum;
 wire[1:0]pack_low,pack_high;
 logic[127:0]shared_partial;
 logic[255:0]shared_output;
 always_ff@(posedge clk)begin
  if(pack_low[mode])shared_partial<=shared_sum;
  if(pack_high[mode])shared_output<={shared_sum,shared_partial};
`ifndef SYNTHESIS
  if(!rst_n&&$test$plusargs("POISON_RESET"))begin
   shared_partial<={16{$test$plusargs("POISON_ALT")?8'h3c:8'ha5}};
   shared_output<={32{$test$plusargs("POISON_ALT")?8'hc3:8'h5a}};
  end
`endif
 end
 function automatic[7:0]sat(input signed[7:0]a,b);
  logic signed[8:0]s;
  begin
   s={a[7],a}+{b[7],b};
`ifndef SYNTHESIS
   if($test$plusargs("FAULT_DATA"))s=s+9'd1;
`endif
   return s>127?8'h7f:s< -128?8'h80:s[7:0];
  end
 endfunction
 for(genvar l=0;l<16;l++)assign shared_sum[l*8+:8]=sat($signed(mrdata[l*8+:8]),$signed(shared_b[l*8+:8]));
 logic[127:0]shared_b;
 always_ff@(posedge clk)begin
  if(memory_re)shared_b<=mode?stream_data:rd_data;
`ifndef SYNTHESIS
  if(!rst_n&&$test$plusargs("POISON_RESET"))
   shared_b<={16{$test$plusargs("POISON_ALT")?8'h69:8'h96}};
`endif
 end

 wire[1:0]cbusy,cdone,cerror,mv,mf,ml,rc,rr,mwe,mre;
 wire[1:0][255:0]md;wire[1:0][31:0]ma,ra;
 wire[1:0][15:0]rb;wire[1:0][AW-1:0]mwa,mra;
 wire[1:0][127:0]mwd;logic[127:0]mrdata;
 wire memory_we=mwe[mode],memory_re=mre[mode];
 wire[AW-1:0]memory_wa=mwa[mode],memory_ra=mra[mode];
 assign busy=|cbusy;assign ready=!busy;
 assign done=cdone[mode];assign protocol_error=|cerror;
 assign m_valid=mv[mode];assign m_data=md[mode];assign m_addr=ma[mode];
 assign m_flush=mf[mode];assign m_last=ml[mode]
`ifndef SYNTHESIS
 ^($test$plusargs("FAULT_CONTROL")&&m_valid)
`endif
 ;
 assign rd_cmd=rc[mode];assign rd_addr=ra[mode];assign rd_bytes=rb[mode];assign rd_ready=rr[mode];
 always_ff@(posedge clk)begin
  if(!rst_n)mode<=0;else if(start&&ready)mode<=cfg_stream;
 end
 (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:WORDS-1];
 always_ff@(posedge clk)begin
  if(memory_we)mem[memory_wa]<=mwd[mode];
  if(memory_re)mrdata<=mem[memory_ra];
 end
 p125_residual_legacy_external #(.CHUNK(CHUNK)) legacy(.clk,.rst_n,.start(start&&ready&&!cfg_stream),.ready(),.busy(cbusy[0]),.done(cdone[0]),
  .cfg_a,.cfg_b,.cfg_dst,.cfg_bytes,.cfg_stream(1'b0),.cfg_width,.cfg_height,.cfg_groups,
  .stream_valid(1'b0),.stream_ready(),.stream_data(128'd0),.stream_offset(32'd0),.stream_last(1'b0),
  .m_valid(mv[0]),.m_ready(m_ready&&!mode),.m_data(md[0]),.m_addr(ma[0]),.m_flush(mf[0]),.m_last(ml[0]),.protocol_error(cerror[0]),
  .rd_cmd(rc[0]),.rd_cmd_ready(rd_cmd_ready&&!mode),.rd_addr(ra[0]),.rd_bytes(rb[0]),.rd_valid(rd_valid&&!mode),.rd_ready(rr[0]),.rd_data,.rd_keep,.rd_last,.rd_error(rd_error&&!mode),
  .mem_we(mwe[0]),.mem_re(mre[0]),.mem_wa(mwa[0]),.mem_ra(mra[0]),.mem_wd(mwd[0]),.mem_rd(mrdata),.shared_sum(shared_sum),.shared_output(shared_output),.pack_low(pack_low[0]),.pack_high(pack_high[0]));
 p125_residual_stream_pingpong #(.CHUNK(CHUNK)) stream(.clk,.rst_n,.start(start&&ready&&cfg_stream),.busy(cbusy[1]),.done(cdone[1]),
  .cfg_a,.cfg_dst,.cfg_bytes,.cfg_a_stride,.cfg_a_ratio_shift,.cfg_a_chunk_bytes,.cfg_width,.cfg_height,.cfg_groups,
  .stream_valid(stream_valid&&mode),.stream_ready,.stream_data,.stream_offset,.stream_last,
  .m_valid(mv[1]),.m_ready(m_ready&&mode),.m_data(md[1]),.m_addr(ma[1]),.m_flush(mf[1]),.m_last(ml[1]),.protocol_error(cerror[1]),
  .rd_cmd(rc[1]),.rd_cmd_ready(rd_cmd_ready&&mode),.rd_addr(ra[1]),.rd_bytes(rb[1]),.rd_valid(rd_valid&&mode),.rd_ready(rr[1]),.rd_data,.rd_keep,.rd_last,.rd_error(rd_error&&mode),
  .mem_we(mwe[1]),.mem_re(mre[1]),.mem_wa(mwa[1]),.mem_ra(mra[1]),.mem_wd(mwd[1]),.mem_rd(mrdata),.shared_sum(shared_sum),.shared_output(shared_output),.pack_low(pack_low[1]),.pack_high(pack_high[1]));
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(cbusy==2'b11)$fatal(1,"Residual two owners active");
  if(memory_we&&memory_re&&memory_wa==memory_ra)$fatal(1,"Residual physical RAM read/write alias");
 end
`endif
endmodule

// A-prefetch and B-consume have separate bounded ownership states.
module p125_residual_stream_pingpong #(
 parameter CHUNK=8192,localparam WORDS=CHUNK/16,AW=$clog2(WORDS),HALF_WORDS=WORDS/2,HALF_BYTES=CHUNK/2
)(
 input logic clk,rst_n,start,output logic busy,done,
 input logic[31:0]cfg_a,cfg_dst,cfg_bytes,cfg_a_stride,input logic[2:0]cfg_a_ratio_shift,input logic[15:0]cfg_a_chunk_bytes,
 input logic[15:0]cfg_width,cfg_height,cfg_groups,
 input logic stream_valid,output logic stream_ready,input logic[127:0]stream_data,
 input logic[31:0]stream_offset,input logic stream_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error,
 output logic mem_we,mem_re,output logic[AW-1:0]mem_wa,mem_ra,
 output logic[127:0]mem_wd,input logic[127:0]mem_rd,input wire[127:0]shared_sum,input wire[255:0]shared_output,output wire pack_low,pack_high
);
 logic[31:0]base_a,dst,group_bytes,stripe_bytes,a_stride,a_stripe,selected_bytes;
 logic[2:0]ratio_shift;logic[15:0]chunk_limit,physical_index,physical_words,select_cursor;
 wire selected_word=32'(select_cursor)<selected_bytes;
 logic[15:0]groups,fetch_group,load_index,read_index,b_index;
 logic[31:0]fetch_group_base,fetch_stripe,fetch_in_group;
 logic fetch_bank,consume_bank,load_active,fetch_done,read_finished;
 logic[1:0]bank_ready,bank_last,bank_flush;
 logic[1:0][31:0]bank_offset;logic[1:0][15:0]bank_bytes;
 wire[31:0]left_bytes=stripe_bytes-fetch_in_group;
 wire[15:0]chunk_bytes=16'(left_bytes>=32'(chunk_limit)?32'(chunk_limit):left_bytes);
 wire[31:0]physical_bytes=(32'(chunk_bytes)<<ratio_shift)-(a_stride-selected_bytes);
 wire[31:0]fetch_offset=fetch_group_base+fetch_stripe+fetch_in_group;
 wire fetch_final=fetch_group==groups-1&&fetch_stripe+stripe_bytes==group_bytes&&fetch_in_group+32'(chunk_bytes)==stripe_bytes;
 wire fetch_flush=(fetch_offset+32'(chunk_bytes))%HALF_BYTES==0||fetch_final;
 assign rd_cmd=busy&&!fetch_done&&!load_active&&!bank_ready[fetch_bank];
 assign rd_addr=base_a+a_stripe;assign rd_bytes=16'(physical_bytes);
 assign rd_ready=busy&&load_active;
 wire put_a=rd_valid&&rd_ready;
 logic b_valid,b_last,b_flush,b_final,half,out_chunk_end;
 
 wire b_ready=!m_valid||m_ready;
 assign stream_ready=busy&&bank_ready[consume_bank]&&!read_finished&&(!b_valid||b_ready);
 wire put_b=stream_valid&&stream_ready;
 wire pop=b_valid&&b_ready;
 assign mem_we=put_a&&selected_word;assign mem_re=put_b;
 assign mem_wa=AW'(int'(fetch_bank)*HALF_WORDS+int'(load_index));
 assign mem_ra=AW'(int'(consume_bank)*HALF_WORDS+int'(read_index));
 assign mem_wd=rd_data;
 function automatic[7:0]sat(input signed[7:0]a,b);
  logic signed[8:0]s;begin s={a[7],a}+{b[7],b};return s>127?8'h7f:s< -128?8'h80:s[7:0];end
 endfunction
 // Signed17-bit predecessor preserves index0 -> -1 before modulo32 scaling.
 wire[16:0]word_predecessor={1'b0,b_index}-17'd1;
 wire[31:0]predecessor_bytes={{15{word_predecessor[16]}},word_predecessor}<<4;
 assign pack_low=pop&&!half;assign pack_high=pop&&half;assign m_data=shared_output;
 wire[127:0]sum=shared_sum;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;a_stride<=0;a_stripe<=0;selected_bytes<=0;ratio_shift<=0;chunk_limit<=0;physical_index<=0;physical_words<=0;select_cursor<=0;base_a<=0;dst<=0;group_bytes<=0;stripe_bytes<=0;groups<=0;
   fetch_group<=0;load_index<=0;read_index<=0;b_index<=0;fetch_group_base<=0;fetch_stripe<=0;fetch_in_group<=0;
   fetch_bank<=0;consume_bank<=0;load_active<=0;fetch_done<=0;read_finished<=0;bank_ready<=0;bank_last<=0;bank_flush<=0;bank_offset<=0;bank_bytes<=0;
   b_valid<=0;b_last<=0;b_flush<=0;b_final<=0;half<=0;out_chunk_end<=0;
   m_valid<=0;m_addr<=0;m_flush<=0;m_last<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   if(start&&!busy)begin
    if(cfg_bytes==0||cfg_bytes[4:0]!=0||cfg_height==0||cfg_height[1:0]!=0||cfg_width==0||cfg_width[1:0]!=0||cfg_groups==0||32'(cfg_height)*cfg_width*32'(cfg_groups)*16!=cfg_bytes)protocol_error<=1;
    busy<=1;done<=0;base_a<=cfg_a;a_stride<=cfg_a_stride;a_stripe<=0;selected_bytes<=32'(cfg_groups)<<8;ratio_shift<=cfg_a_ratio_shift;chunk_limit<=cfg_a_chunk_bytes;
    if(cfg_a_chunk_bytes==0||cfg_a_chunk_bytes>HALF_BYTES||cfg_a_chunk_bytes[3:0]!=0||cfg_a_stride!=((32'(cfg_groups)<<8)<<cfg_a_ratio_shift))protocol_error<=1;
    if(cfg_a_stride<(32'(cfg_groups)<<8)||cfg_a_stride[7:0]!=0)protocol_error<=1;dst<=cfg_dst;group_bytes<=cfg_bytes;stripe_bytes<=cfg_bytes;groups<=16'd1;
    fetch_group<=0;load_index<=0;read_index<=0;b_index<=0;fetch_group_base<=0;fetch_stripe<=0;fetch_in_group<=0;
    fetch_bank<=0;consume_bank<=0;load_active<=0;fetch_done<=0;read_finished<=0;bank_ready<=0;
    b_valid<=0;half<=0;m_valid<=0;out_chunk_end<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin
    load_active<=1;load_index<=0;physical_index<=0;physical_words<=16'(physical_bytes>>4);select_cursor<=0;bank_offset[fetch_bank]<=fetch_offset;bank_bytes[fetch_bank]<=chunk_bytes;
    bank_last[fetch_bank]<=fetch_final;bank_flush[fetch_bank]<=fetch_flush;
   end
   if(put_a)begin
    if(rd_keep!=16'hffff||rd_last!=(physical_index+16'd1==physical_words)||(selected_word&&load_index>=HALF_WORDS))protocol_error<=1;
    physical_index<=physical_index+1;
    select_cursor<=32'(select_cursor)+32'd16==a_stride?16'd0:select_cursor+16'd16;
    if(selected_word)load_index<=load_index+1;
    if(rd_last)begin
     if(!selected_word||load_index+16'd1!={4'd0,bank_bytes[fetch_bank][15:4]})protocol_error<=1;
     a_stripe<=a_stripe+(32'(bank_bytes[fetch_bank])<<ratio_shift);
     load_active<=0;bank_ready[fetch_bank]<=1;fetch_bank<=!fetch_bank;
     if(bank_last[fetch_bank])fetch_done<=1;
     else if(fetch_in_group+32'(bank_bytes[fetch_bank])<stripe_bytes)fetch_in_group<=fetch_in_group+32'(bank_bytes[fetch_bank]);
     else if(fetch_group<groups-1)begin
      fetch_group<=fetch_group+1;fetch_group_base<=fetch_group_base+group_bytes;fetch_in_group<=0;
     end else begin fetch_group<=0;fetch_group_base<=0;fetch_in_group<=0;fetch_stripe<=fetch_stripe+stripe_bytes;end
    end
   end
   if(m_valid&&m_ready)begin
    m_valid<=0;
    if(out_chunk_end)begin
     bank_ready[consume_bank]<=0;consume_bank<=!consume_bank;read_index<=0;read_finished<=0;
     if(m_last)begin busy<=0;done<=1;end
    end
   end
   if(pop)begin
    b_valid<=0;half<=!half;
    if(half)begin
     m_valid<=1;m_addr<=dst+bank_offset[consume_bank]+predecessor_bytes;
     m_flush<=b_last&&b_flush;m_last<=b_last&&b_final;out_chunk_end<=b_last;
    end
   end
   if(put_b)begin
    if(stream_offset!=bank_offset[consume_bank]+32'(read_index)*16||stream_last!=(bank_last[consume_bank]&&({1'b0,read_index}+17'd1)=={5'd0,bank_bytes[consume_bank][15:4]}))protocol_error<=1;
    b_valid<=1;b_index<=read_index;b_last<=({1'b0,read_index}+17'd1)=={5'd0,bank_bytes[consume_bank][15:4]};
    b_flush<=bank_flush[consume_bank];b_final<=bank_last[consume_bank];read_index<=read_index+1;
    if(({1'b0,read_index}+17'd1)=={5'd0,bank_bytes[consume_bank][15:4]})read_finished<=1;
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&busy)begin
  if(put_a&&put_b&&fetch_bank==consume_bank)$fatal(1,"Residual prefetch overwrites consuming bank");
  if(rd_cmd&&(chunk_bytes==0||chunk_bytes>HALF_BYTES||chunk_bytes[4:0]!=0))$fatal(1,"Residual prefetch chunk bounds");
 end
`endif
endmodule


// Stream mode consumes the actual Conv B packets in stripe/group order.
// A remains DDR backed. The same512x128 RAM serves both modes,1W or1R/edge.
module p125_residual_legacy_external #(
 parameter CHUNK=8192,localparam WORDS=CHUNK/16,AW=$clog2(WORDS)
)(
 output logic mem_we,mem_re,output logic[AW-1:0]mem_wa,mem_ra,
 output logic[127:0]mem_wd,input logic[127:0]mem_rd,input wire[127:0]shared_sum,input wire[255:0]shared_output,output wire pack_low,pack_high,
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[31:0]cfg_a,cfg_b,cfg_dst,cfg_bytes,
 input logic cfg_stream,input logic[15:0]cfg_width,cfg_height,cfg_groups,
 input logic stream_valid,output logic stream_ready,
 input logic[127:0]stream_data,input logic[31:0]stream_offset,input logic stream_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 localparam ACMD=0,ADATA=1,BCMD=2,BDATA=3,DRAIN=4;
 logic[2:0]state;logic[31:0]base_a,base_b,dst,nbytes,offset;
 logic[15:0]index;logic b_valid,b_last,read_finished,half;
 wire[127:0]aq=mem_rd;logic[15:0]b_index;
 logic stream_mode;logic[31:0]group_bytes,stripe_bytes,group_base,stripe_offset,group_offset;
 logic[15:0]stream_group,groups;
 assign ready=!busy;
 assign rd_cmd=busy&&(state==ACMD||(!stream_mode&&state==BCMD));
 assign rd_addr=(state==ACMD?base_a:base_b)+offset;
 wire[31:0]left_bytes=stream_mode?stripe_bytes-group_offset:nbytes-offset;
 assign rd_bytes=16'(left_bytes>=CHUNK?CHUNK:left_bytes);
 wire final_chunk=stream_mode?((stripe_bytes-group_offset)<=CHUNK&&stream_group==groups-1&&stripe_offset+stripe_bytes==group_bytes):((nbytes-offset)<=CHUNK);
 wire b_ready=!m_valid||m_ready;
 assign rd_ready=busy&&((state==ADATA)||(!stream_mode&&state==BDATA&&!read_finished&&(!b_valid||b_ready)));
 assign stream_ready=busy&&stream_mode&&state==BDATA&&!read_finished&&(!b_valid||b_ready);
 wire stream_put=stream_valid&&stream_ready;
 wire put=(rd_valid&&rd_ready)||stream_put;
 wire pop=b_valid&&b_ready;
 wire[127:0]input_data=stream_mode&&state==BDATA?stream_data:rd_data;
 wire input_last=stream_mode&&state==BDATA?({1'b0,index}+17'd1)=={5'd0,rd_bytes[15:4]}:rd_last;
 function automatic[7:0]sat(input signed[7:0]a,b);
  logic signed[8:0]sum;
  begin sum={a[7],a}+{b[7],b};return sum>127?8'h7f:sum< -128?8'h80:sum[7:0];end
 endfunction
 // Signed17-bit predecessor preserves index0 -> -1 before modulo32 scaling.
 wire[16:0]word_predecessor={1'b0,b_index}-17'd1;
 wire[31:0]predecessor_bytes={{15{word_predecessor[16]}},word_predecessor}<<4;
 assign pack_low=pop&&!half;assign pack_high=pop&&half;assign m_data=shared_output;
 wire[127:0]sum=shared_sum;
 assign mem_we=put&&state==ADATA;assign mem_re=put&&state==BDATA;
 assign mem_wa=AW'(index);assign mem_ra=AW'(index);assign mem_wd=input_data;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;state<=ACMD;base_a<=0;base_b<=0;dst<=0;nbytes<=0;offset<=0;
   index<=0;b_valid<=0;b_last<=0;read_finished<=0;half<=0;b_index<=0;m_valid<=0;m_addr<=0;m_flush<=0;m_last<=0;
   stream_mode<=0;group_bytes<=0;stripe_bytes<=0;group_base<=0;stripe_offset<=0;group_offset<=0;stream_group<=0;groups<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   if(start&&ready)begin
    if(cfg_bytes==0||cfg_bytes[4:0]!=0)protocol_error<=1;
    if(cfg_stream&&(cfg_height==0||cfg_height[1:0]!=0||cfg_width==0||cfg_width[1:0]!=0||cfg_groups==0||
      32'(cfg_height)*32'(cfg_width)*32'(cfg_groups)*16!=cfg_bytes))protocol_error<=1;
    busy<=1;done<=0;base_a<=cfg_a;base_b<=cfg_b;dst<=cfg_dst;nbytes<=cfg_bytes;offset<=0;
    state<=ACMD;index<=0;b_valid<=0;read_finished<=0;half<=0;m_valid<=0;
    stream_mode<=cfg_stream;group_bytes<=32'(cfg_height)*cfg_width*16;stripe_bytes<=32'(cfg_width)*64;
    groups<=cfg_groups;group_base<=0;stripe_offset<=0;group_offset<=0;stream_group<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin state<=state==ACMD?ADATA:BDATA;index<=0;read_finished<=0;end
   if(m_valid&&m_ready)m_valid<=0;
   if(pop)begin
    b_valid<=0;half<=!half;
    if(half)begin m_valid<=1;m_addr<=dst+offset+predecessor_bytes;m_flush<=b_last;m_last<=b_last&&final_chunk;end
    if(b_last)state<=DRAIN;
   end
   if(put)begin
    if(stream_put)begin
     if(stream_offset!=offset+32'(index)*16||stream_last!=(final_chunk&&input_last))protocol_error<=1;
    end else if(rd_keep!=16'hffff||rd_last!=(({1'b0,index}+17'd1)=={5'd0,rd_bytes[15:4]}))protocol_error<=1;
    index<=index+1;
    if(state==ADATA)begin if(rd_last)begin state<=stream_mode?BDATA:BCMD;index<=0;end end
    else begin b_valid<=1;b_last<=input_last;b_index<=index;if(input_last)read_finished<=1;end
   end
   if(busy&&state==DRAIN&&!b_valid&&!m_valid)begin
    if(final_chunk)begin busy<=0;done<=1;end
    else begin
     state<=ACMD;index<=0;read_finished<=0;
     if(!stream_mode)offset<=offset+32'(rd_bytes);
     else if(group_offset+32'(rd_bytes)<stripe_bytes)begin group_offset<=group_offset+32'(rd_bytes);offset<=offset+32'(rd_bytes);end
     else if(stream_group<groups-1)begin
      stream_group<=stream_group+1;group_base<=group_base+group_bytes;group_offset<=0;offset<=group_base+group_bytes+stripe_offset;
     end else begin
      stream_group<=0;group_base<=0;group_offset<=0;stripe_offset<=stripe_offset+stripe_bytes;offset<=stripe_offset+stripe_bytes;
     end
    end
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&busy)begin
  if(put&&index>=WORDS)$fatal(1,"join A memory capacity");
  if(stream_put&&rd_valid&&rd_ready)$fatal(1,"join single RAM port ownership");
  if(rd_cmd&&(rd_bytes==0||rd_bytes>CHUNK||rd_bytes[4:0]!=0))$fatal(1,"join bounded DDR chunk");
 end
`endif
endmodule
