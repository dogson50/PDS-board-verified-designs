module p125_graph74_job(
  input logic[15:0]cfg_runtime_k,input logic[31:0]cfg_pixels,cfg_group_bytes,
  input logic cfg_mesh80,input logic[3:0]cfg_ntlog,
  input logic cfg_join_eligible,input logic[31:0]cfg_join_a,cfg_join_b,cfg_join_dst,cfg_join_bytes,cfg_join_a_stride,input logic[2:0]cfg_join_a_ratio_shift,input logic[15:0]cfg_join_a_chunk_bytes,
 output wire tr_cmd,
 input wire tr_cmd_ready,
 output wire[31:0]tr_addr,
 output wire[15:0]tr_bytes,
 output wire[2:0]tr_blocks,
 output wire tr_wide,
 output wire tr_quad,
 input wire tr_valid,
 output wire tr_take,
 input wire[255:0]tr_data,
 input wire[31:0]tr_keep,
 input wire tr_last,
 input wire tr_error,

 output wire configured_o,
 input logic cfg_cached_weights,cfg_weight_slot,prefetch_complete,
 output logic weights_complete,weight_slot,

 output logic sw_valid,
 input logic sw_ready,
 output logic sw_fence,
 output logic sw_flush,
 output logic[7:0] sw_epoch,
 output logic[1:0] sw_owner,
 output logic[31:0] sw_addr,
 output logic[255:0] sw_data,
 output logic[31:0] sw_strb,
 input logic sw_ack,
 input logic[7:0] sw_ack_epoch,
 input logic sw_ack_error,
 input logic sw_error,

 output logic[3:0]feature_we,feature_re,
 output logic[3:0][10:0]feature_wa,feature_ra,
 output logic[3:0][127:0]feature_wd,input logic[3:0][127:0]feature_rd,
 output logic retire_lwe,retire_hwe,retire_re,
 output logic[1:0]retire_select,
 output logic[8:0]retire_wa,retire_ra,
 output logic[3:0][65:0]retire_wd,
 input logic[3:0][65:0]retire_lrd,retire_hrd,
 input logic clk,rst_n,ui_clk,ui_rst_n,start,output logic ready,busy,done,
 input logic[6:0]cfg_op,input logic[2:0]cfg_kind,
 input logic[15:0]cfg_h,cfg_w,cfg_src_h,cfg_src_w,cfg_cin,cfg_cout,
 input logic[3:0]cfg_kernel,input logic[1:0]cfg_stride,input logic[4:0]cfg_shift,input logic cfg_activation,
 input logic[31:0]cfg_dst,cfg_weight,cfg_bias,cfg_bytes,cfg_a,cfg_b,
 input logic[2:0]cfg_segments,input logic[3:0][31:0]cfg_source_base,
 input logic[3:0][15:0]cfg_source_offset,cfg_source_count,
 input logic[3:0][31:0]cfg_source_stride,
 input logic[3:0][17:0]cfg_segment_end_i,input logic[31:0]cfg_row_words,input logic[1:0]cfg_single_span,
 input logic[10:0]cfg_native_reverse_step,input logic[1:0]cfg_native_pattern,
 input logic[1:0][15:0]next_tag,output logic protocol_error,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,input logic nr_valid,nr_done,nr_error,
 output logic nw_req,input logic nw_grant,output logic[31:0]nw_addr,
 output logic[15:0]nw_beats,output logic[255:0]nw_data,output logic[31:0]nw_strb,
 input logic nw_take,nw_done,nw_error,nw_pending_b,
output logic rt_enable,
 output logic[1:0] rt_cfg_prepared_mesh80,rt_cfg_prepared_use64,
 output logic[1:0] rt_cfg_valid,
 input logic[1:0] rt_cfg_ready,
 output logic[1:0][31:0] rt_cfg_pixels,
 output logic[1:0][15:0] rt_cfg_k,
 output logic[1:0][8:0] rt_cfg_cout,
 output logic[1:0][3:0] rt_cfg_nt_log2,
 output logic[1:0][4:0] rt_cfg_shift,
 output logic[1:0][1:0]rt_cfg_activation,
 output logic[1:0] rt_retire_credit,
 output logic[1:0] rt_s_valid,
 input logic[1:0] rt_s_ready,
 output logic[1:0][511:0] rt_s_data,
 output logic[1:0][15:0] rt_s_tile,
 output logic[1:0][15:0] rt_s_group,
 output logic[1:0][6:0] rt_s_row,
 output logic[1:0][6:0] rt_s_count,
 output logic[1:0][2:0] rt_s_lanes,
 output logic[1:0] rt_w_valid,
 output logic[1:0] rt_bias_valid,
 output logic[1:0][13:0] rt_w_addr,
 output logic[1:0][255:0] rt_w_data,
 output logic[1:0][1:0] rt_w_part_mask,
 output logic[1:0][7:0] rt_bias_addr,
 output logic[1:0][31:0] rt_bias_data,
 input logic[1:0] rt_m_valid,
 output logic[1:0] rt_m_ready,
 input logic[1:0][1023:0] rt_m_raw,
 input logic[1:0][255:0] rt_m_quant,
 input logic[1:0][255:0] rt_m_activated,
 input logic[1:0][31:0] rt_m_mask,
 input logic[1:0][23:0] rt_m_tag,
 input logic rt_protocol_error,
 input logic[1:0] rt_done,
 input logic[1:0][63:0] rt_owner_products
,
 output logic[1:0]mirror_storage_mode,
 output logic mirror_mem_we,mirror_mem_re,
 output logic[12:0]mirror_mem_wa,mirror_mem_ra,
 output logic[255:0]mirror_mem_wd,input logic[255:0]mirror_mem_rd,
 input logic[511:0]mirror_pair_rd
);
 logic[10:0]source_native_reverse_step;logic[1:0]source_native_pattern;
 always_ff@(posedge clk)begin
  if(!rst_n)begin source_native_reverse_step<=0;source_native_pattern<=0;end
  else if(start&&ready)begin
   source_native_reverse_step<=cfg_native_reverse_step;source_native_pattern<=cfg_native_pattern;
  end
 end
 logic[3:0][31:0]source_stride;
 logic[3:0][17:0]source_end;
 logic[31:0]source_row_words;logic[1:0]source_single_span;
 always_ff@(posedge clk)begin
  if(!rst_n)begin source_stride<=0;source_end<=0;source_row_words<=0;source_single_span<=0;end
  else if(start&&ready)begin source_stride<=cfg_source_stride;source_end<=cfg_segment_end_i;
   source_row_words<=cfg_row_words;source_single_span<=cfg_single_span;end
 end
 logic cached_weights,cached_complete;
 assign mirror_storage_mode=kind==4?2'd2:{1'b0,activation};
 assign weights_complete=kind==1&&(cached_weights?cached_complete:foreground_weight_ready[0]);
 always_ff@(posedge clk)begin
  if(!rst_n)begin cached_weights<=0;cached_complete<=0;weight_slot<=0;end
  else if(start&&ready)begin
   cached_weights<=cfg_cached_weights;weight_slot<=cfg_cached_weights&&cfg_weight_slot;
   cached_complete<=cfg_cached_weights&&prefetch_complete;
  end else if(busy&&cached_weights&&prefetch_complete)cached_complete<=1;
 end
 logic[6:0]op;logic[2:0]kind;logic configured,fence_pending,fence_sent;
 logic[15:0]height,width,src_h,src_w,cin,cout;logic[3:0]kernel,ntlog;logic[1:0]stride;logic[4:0]shift;logic activation;
 logic[31:0]dst,weight,bias,nbytes,src_a,src_b;logic[2:0]segments;
 logic[3:0][31:0]source_base;logic[3:0][15:0]source_offset,source_count;
  wire configure=busy&&!configured;
  // ARCH60 uses the existing Job-start -> Window-start configuration edge.
  logic[31:0]window_group_bytes_prepared;
  // Capture the effective Window stride from the same accepted descriptor.
  // Window still starts on the original following configure edge.
  logic[1:0]window_stride_prepared;
  always_ff@(posedge clk)begin
   if(!rst_n)window_stride_prepared<=0;
   else if(start&&ready)window_stride_prepared<=cfg_kind==4?2'd1:cfg_stride;
  end

  // ARCH66: these are exact functions of the descriptor sampled on the
  // existing Job acceptance edge. Runtime/Weights still configure on the
  // next original edge; no payload, valid or request is delayed.
  logic[15:0]runtime_k_prepared;
  logic[31:0]runtime_pixels_prepared;
  always_ff@(posedge clk)begin
   if(!rst_n)begin runtime_k_prepared<=0;runtime_pixels_prepared<=0;end
   else if(start&&ready)begin
    runtime_k_prepared<=cfg_runtime_k;
    runtime_pixels_prepared<=cfg_pixels;
   end
  end
  always_ff@(posedge clk)begin
   if(!rst_n)window_group_bytes_prepared<=0;
   else if(start&&ready)window_group_bytes_prepared<=cfg_group_bytes;
  end
 logic mesh80;always_ff@(posedge clk)if(!rst_n)mesh80<=0;else if(start&&ready)mesh80<=cfg_mesh80;
 assign configured_o=configured;
 assign ready=!busy;
 wire reader_ready,window_ready,retire_ready,mirror_ready,residual_ready,copy_ready;
 wire raster_v,raster_r,raster_last,raster_error;wire[127:0]raster_data;wire[63:0]raster_tag;
 wire[1:0]rcmd,rcr,rv,rr,rl,re;wire[1:0][31:0]raddr;wire[1:0][15:0]rbytes,rkeep;wire[1:0][127:0]rdata;
 wire read_owner;wire[255:0]dd256;wire[31:0]dk256;
 wire dc,dcr,dv,dr,dl,de;wire[31:0]da;wire[15:0]db,dk;wire[127:0]dd;
 wire[2:0]weight_blocks,dma_blocks;
 p125_stream_read_mux reads(.selected_owner(read_owner),.s_blocks({weight_blocks,3'd1}),.rd_blocks(dma_blocks),.clk,.rst_n,.s_cmd(rcmd),.s_cmd_ready(rcr),.s_addr(raddr),.s_bytes(rbytes),
  .s_valid(rv),.s_ready(rr),.s_data(rdata),.s_keep(rkeep),.s_last(rl),.s_error(re),
  .rd_cmd(dc),.rd_cmd_ready(dcr),.rd_addr(da),.rd_bytes(db),.rd_valid(dv),.rd_ready(dr),.rd_data(dd),.rd_keep(dk),.rd_last(dl),.rd_error(de));
 p125_dma_read128 #(.ALLOW_READ256(1)) reader(.tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,.tr_data,.tr_keep,.tr_last,.tr_error,.rd256(kind==1&&kernel==1&&stride==1&&!read_owner&&!join_read_owner),.rd256_data(dd256),.rd256_keep(dk256),.rd_blocks(dma_blocks),.clk,.rst_n,.ui_clk,.ui_rst_n,.rd_cmd(dc),.rd_cmd_ready(dcr),.rd_addr(da),.rd_bytes(db),
  .rd_valid(dv),.rd_ready(dr),.rd_data(dd),.rd_keep(dk),.rd_last(dl),.rd_error(de),
  .nr_req,.nr_grant,.nr_addr,.nr_beats,.nr_data,.nr_valid,.nr_done,.nr_error);
 wire arcmd,arready,arr;wire[31:0]araddr;wire[15:0]arbytes;
 wire lcmd,lready,lrr;wire[31:0]laddr;wire[15:0]lbytes;
 wire ccmd,cready,crr;wire[31:0]caddr;wire[15:0]cbytes;

 // Inner read arbiter owns complete descriptors, never individual beats.
 // Window and long skip A share the existing foreground reader and CDC.
 wire join_read_owner;wire[1:0]jr_cmd,jr_cr,jr_valid,jr_ready,jr_last,jr_error;
 wire[1:0][31:0]jr_addr;wire[1:0][15:0]jr_bytes,jr_keep;wire[1:0][127:0]jr_data;
 wire[2:0]jr_blocks;
 wire jr_out_cmd,jr_out_ready,jr_out_valid,jr_out_take,jr_out_last,jr_out_error;
 wire[31:0]jr_out_addr;wire[15:0]jr_out_bytes,jr_out_keep;wire[127:0]jr_out_data;
 p125_stream_read_mux join_reads(.selected_owner(join_read_owner),.s_blocks({3'd1,3'd1}),.rd_blocks(jr_blocks),
  .clk,.rst_n,.s_cmd(jr_cmd),.s_cmd_ready(jr_cr),.s_addr(jr_addr),.s_bytes(jr_bytes),
  .s_valid(jr_valid),.s_ready(jr_ready),.s_data(jr_data),.s_keep(jr_keep),.s_last(jr_last),.s_error(jr_error),
  .rd_cmd(jr_out_cmd),.rd_cmd_ready(jr_out_ready),.rd_addr(jr_out_addr),.rd_bytes(jr_out_bytes),
  .rd_valid(jr_out_valid),.rd_ready(jr_out_take),.rd_data(jr_out_data),.rd_keep(jr_out_keep),.rd_last(jr_out_last),.rd_error(jr_out_error));
 assign jr_cmd={lcmd,arcmd};assign jr_addr={laddr,araddr};assign jr_bytes={lbytes,arbytes};assign jr_ready={lrr,arr};
 assign rcmd[0]=kind==5?ccmd:jr_out_cmd;
 assign raddr[0]=kind==5?caddr:jr_out_addr;
 assign rbytes[0]=kind==5?cbytes:jr_out_bytes;
 assign rr[0]=kind==5?crr:jr_out_take;
 assign jr_out_ready=rcr[0]&&kind!=5;assign jr_out_valid=rv[0]&&kind!=5;
 assign jr_out_data=rdata[0];assign jr_out_keep=rkeep[0];assign jr_out_last=rl[0];assign jr_out_error=re[0];
 assign arready=jr_cr[0]&&(kind==1||kind==4);assign lready=jr_cr[1];assign cready=rcr[0]&&kind==5;
 wire wv,wr,we;wire[511:0]wd;wire[15:0]wt,wg;wire[6:0]wrow,wcount;
 // Conv and Upsample share the same physical DDR TILE4/line store. Conv
 // reads four independent spatial banks; Upsample reads one raster word.
 p125_graph74_ddr_view4 #(.EXTERNAL_ADDRESS_PREP(1),.EXTERNAL_SEGMENT_PREP(1),.EXTERNAL_PIXEL_PREP(1),.EXTERNAL_ROW_PREP(1)) window(
  .cfg_prepared_pixels(kind==4?(runtime_pixels_prepared>>2):runtime_pixels_prepared),.cfg_native_reverse_step(source_native_reverse_step),.cfg_native_pattern(source_native_pattern),
  .cfg_prepared_row_words(source_row_words),.cfg_prepared_group_bytes(window_group_bytes_prepared),.feature_we(feature_we),.feature_re(feature_re),.feature_wa(feature_wa),.feature_ra(feature_ra),.feature_wd(feature_wd),.feature_rd(feature_rd),.clk,.rst_n,.start(configure&&(kind==1||kind==4)),.ready(window_ready),.busy(),.done(),
  .cfg_h(src_h),.cfg_w(src_w),.cfg_cin(cin),.cfg_kernel(kind==4?4'd1:kernel),.cfg_stride(window_stride_prepared),.cfg_epoch({1'b0,op}),
  .cfg_raster(kind==4),.cfg_mesh64(kind==1&&(cout==16||mesh80)),.cfg_segments(segments),.cfg_base(source_base),.cfg_offset(source_offset),.cfg_segment_end_i(source_end),
  .cfg_block_stride(source_stride),.cfg_single_span(source_single_span),
  .cfg_band_bytes(16'(source_row_words<<6)),
  .cfg_fragment_bytes({16'((source_end[3]-source_end[2])<<8),16'((source_end[2]-source_end[1])<<8),
   16'((source_end[1]-source_end[0])<<8),16'(source_end[0]<<8)}),
  .m_valid(wv),.m_ready(wr),.m_data(wd),.m_tile(wt),.m_group(wg),.m_row(wrow),.m_count(wcount),
  .m_raster_tag(raster_tag),.m_last(raster_last),.protocol_error(we),.output_words(),.source_bytes(),
  .rd256_data(dd256),.rd256_keep(dk256),.rd_cmd(arcmd),.rd_cmd_ready(arready),.rd_addr(araddr),.rd_bytes(arbytes),
  .rd_valid(jr_valid[0]&&(kind==1||kind==4)),.rd_ready(arr),.rd_data(jr_data[0]),.rd_keep(jr_keep[0]),.rd_last(jr_last[0]),.rd_error(jr_error[0]));
 assign reader_ready=window_ready;assign raster_error=1'b0;
 assign raster_v=wv&&kind==4;assign raster_data=wd[127:0];
 assign wr=kind==1?rt_s_ready[0]:kind==4?raster_r:1'b0;
 wire[1:0]foreground_weight_ready,weight_ready,weight_cfg_ready,w_valid,bias_valid;wire[1:0][1:0]wpart;
 wire[1:0][13:0]waddr;wire[1:0][255:0]wdata;wire[1:0][7:0]baddr;wire[1:0][31:0]bdata;wire weight_error;
 wire[1:0][7:0]weight_tile_ready,foreground_weight_tile_ready;
 assign weight_ready=cached_weights?{1'b0,cached_complete}:foreground_weight_ready;
 assign weight_tile_ready=cached_weights?{8'd0,{8{cached_complete}}}:foreground_weight_tile_ready;
 p125_runtime_weights #(.EARLY_TILES(1),.COALESCE_IC4(1),.PACKED_PHYSICAL(2)) weights(.rd_blocks(weight_blocks),.tile_ready(foreground_weight_tile_ready),.clk,.rst_n,.cfg_valid({1'b0,configure&&kind==1&&!cached_weights}),.cfg_ready(weight_cfg_ready),
  .cfg_weight({32'd0,weight}),.cfg_bias({32'd0,bias}),.cfg_k({16'd0,runtime_k_prepared}),
  .cfg_cin({16'd0,cin}),.cfg_kernel({4'd0,kernel}),.cfg_cout({9'd0,9'(cout)}),
  .enabled(foreground_weight_ready),.w_valid,.bias_valid,.w_part_mask(wpart),.w_addr(waddr),.w_data(wdata),.bias_addr(baddr),.bias_data(bdata),
  .protocol_error(weight_error),.loaded_bytes(),.rd_cmd(rcmd[1]),.rd_cmd_ready(rcr[1]),.rd_addr(raddr[1]),.rd_bytes(rbytes[1]),
  .rd_valid(rv[1]),.rd_ready(rr[1]),.rd_data(rdata[1]),.rd_keep(rkeep[1]),.rd_last(rl[1]),.rd_error(re[1]));
 wire retire_in_ready,pixel_valid,pixel_ready,pixel_last,retire_error;wire[127:0]pixel_quant,pixel_act;wire[63:0]pixel_tag;wire[15:0]watermark;
 p125_graph74_retire #(.EXTERNAL_ENCODING(1)) retire(.s_encoding({4{{1'b0,activation}}}),.retire_lwe(retire_lwe),.retire_hwe(retire_hwe),.retire_re(retire_re),.retire_wa(retire_wa),.retire_ra(retire_ra),.retire_select(retire_select),.retire_wd(retire_wd),.retire_lrd(retire_lrd),.retire_hrd(retire_hrd),.clk,.rst_n,.start(configure&&kind==1),.ready(retire_ready),.busy(),.done(),
  .cfg_mesh80(mesh80),.cfg_ntlog(ntlog),
  .cfg_pixels(runtime_pixels_prepared),.cfg_cout(9'(cout)),.cfg_epoch({1'b0,op}),
  .s_valid(rt_m_valid[0]&&kind==1),.s_ready(retire_in_ready),.s_quant(rt_m_quant[0]),.s_activated(rt_m_activated[0]),.s_mask(rt_m_mask[0]),.s_tag(rt_m_tag[0]),
  .m_valid(pixel_valid),.m_ready(pixel_ready),.m_quant(pixel_quant),.m_activated(pixel_act),.m_tag(pixel_tag),.m_last(pixel_last),.protocol_error(retire_error),.read_watermark(watermark));
 assign rt_enable=busy&&kind==1;
 assign rt_cfg_prepared_mesh80={1'b0,mesh80};
 assign rt_cfg_prepared_use64={1'b0,(cout==16||mesh80)};
 assign rt_cfg_valid={1'b0,configure&&kind==1};
 assign rt_cfg_pixels={32'd0,runtime_pixels_prepared};assign rt_cfg_k={16'd0,runtime_k_prepared};
 assign rt_cfg_cout={9'd0,9'(cout)};assign rt_cfg_nt_log2={4'd0,ntlog};assign rt_cfg_shift={5'd0,shift};assign rt_cfg_activation={2'd0,1'b0,activation};
 wire[2:0]next_nt=3'(next_tag[0]&((16'd1<<ntlog)-1));
 wire[2:0]next_weight_tile=mesh80?{1'b0,next_nt[2:1]}:next_nt;
 assign rt_retire_credit={1'b0,kind==1&&weight_tile_ready[0][next_weight_tile]&&((next_tag[0]>>ntlog)<watermark+2)};
 assign rt_s_valid={1'b0,wv&&kind==1};
 assign rt_s_data={512'd0,wd};assign rt_s_tile={16'd0,wt};assign rt_s_group={16'd0,wg};
 assign rt_s_row={7'd0,wrow};assign rt_s_count={7'd0,wcount};assign rt_s_lanes={3'd0,3'd4};
 assign rt_w_valid=w_valid;assign rt_w_addr=waddr;assign rt_w_data=wdata;assign rt_w_part_mask=wpart;
 assign rt_bias_valid=bias_valid;assign rt_bias_addr=baddr;assign rt_bias_data=bdata;
 assign rt_m_ready={1'b0,(kind==1&&retire_in_ready)};
 wire uv,ur,ue;wire[127:0]ud;wire[63:0]ut;wire up_input_ready;
 wire upsample_ready,upsample_last;
 p125_graph74_upsample #(.BOUND_GEOMETRY(1),.LOAD_CURSOR(0),.OUTPUT_CURSOR(0),.ADDRESS_CURSOR(0)) upsample(.clk,.rst_n,.start(configure&&kind==4),.ready(upsample_ready),.busy(),.done(),
  .cfg_h(src_h),.cfg_w(src_w),.cfg_groups(cin>>4),.cfg_epoch({1'b0,op}),
  .s_valid(raster_v&&kind==4),.s_ready(up_input_ready),.s_data(raster_data),.s_tag(raster_tag),
  .m_valid(uv),.m_ready(ur),.m_data(ud),.m_tag(ut),.m_last(upsample_last),.protocol_error(ue));
 assign raster_r=kind==4?up_input_ready:1'b0;
 wire pv,pr,pflush,plast,mirror_error;wire[255:0]pd;wire[31:0]pa;
 p107_linear_mirror #(.BLOCK(16)) mirror(
  .cfg_raster(kind==4),.cfg_batch4k(nbytes[11:0]==0),.cfg_bytes(nbytes),.cfg_pixels(runtime_pixels_prepared),
  .cfg_prepared_block_words(32'(cout)),.cfg_prepared_block_bytes(32'(cout)<<4),.clk,.rst_n,.start(configure&&(kind==1||kind==4)),.ready(mirror_ready),.busy(),.done(),
  .cfg_groups(cout>>4),.cfg_epoch({1'b0,op}),
  .cfg_act_base(dst+32'h10000000),.cfg_quant_base(32'h17000000),.cfg_quant(kind==1&&activation),
  .s_valid(kind==1?pixel_valid:uv),.s_ready(pixel_ready),.s_quant(kind==1?pixel_quant:128'd0),.s_activated(kind==1?pixel_act:ud),
  .s_tag(kind==1?pixel_tag:ut),.s_last(kind==1?pixel_last:upsample_last),
  .m_valid(pv),.m_ready(pr),.m_data(pd),.m_addr(pa),.m_flush(pflush),.m_last(plast),.protocol_error(mirror_error),
 .mirror_mem_we(mirror_mem_we),
 .mirror_mem_re(mirror_mem_re),
 .mirror_mem_wa(mirror_mem_wa),
 .mirror_mem_ra(mirror_mem_ra),
 .mirror_mem_wd(mirror_mem_wd),
 .mirror_pair_rd(mirror_pair_rd));
 assign ur=pixel_ready&&kind==4;
 wire lv,lrrdy,lf,ll,le;wire[255:0]ld;wire[31:0]la;

 // All six entries are frozen actual DAG edges. Only addresses/dimensions
 // are predicted; the B values come solely from accepted Conv mirror data.
 logic[2:0]join_a_ratio_shift;logic[15:0]join_a_chunk_bytes;
 logic join_eligible;logic[31:0]join_a,join_b,join_dst,join_bytes,join_a_stride;
 // The CPU carries the original six fusion edges. Their data path,
 // deferred Add identity, real completion and Fence protocol remain below.
 always_ff@(posedge clk)begin
  if(!rst_n)begin join_eligible<=0;join_a_ratio_shift<=0;join_a_chunk_bytes<=0;join_a_stride<=0;join_a<=0;join_b<=0;join_dst<=0;join_bytes<=0;end
  else if(start&&ready)begin
   join_eligible<=cfg_join_eligible;join_a_stride<=cfg_join_a_stride;join_a_ratio_shift<=cfg_join_a_ratio_shift;join_a_chunk_bytes<=cfg_join_a_chunk_bytes;join_a<=cfg_join_a;join_b<=cfg_join_b;join_dst<=cfg_join_dst;join_bytes<=cfg_join_bytes;
  end
 end
 logic join_completed,skip_add,conv_mirror_finished;
 logic[6:0]join_cached_op;logic[31:0]join_cached_a,join_cached_b,join_cached_dst,join_cached_bytes;
 wire join_active=busy&&kind==1&&join_eligible;
 wire residual_done,residual_busy;
 wire b_stream_ready;logic b_hold_valid,b_hold_half;logic[255:0]b_hold_data;logic[31:0]b_hold_offset;
 wire b_hold_take=b_hold_valid&&b_stream_ready;
 wire b_hold_ready=!b_hold_valid||(b_hold_take&&b_hold_half);
 wire tap_packet=join_active&&pv&&pa>=dst+32'h10000000&&pa<dst+32'h10000000+nbytes;
 wire tap_accept=tap_packet&&pr;

 wire join_output,join_write_valid,join_conv_ready,join_add_ready,join_write_flush,join_write_last,join_pending;
 wire[255:0]join_write_data;wire[31:0]join_write_addr;wire[7:0]join_queue_occupancy;
 p125_join_write_batch join_batch(.clk,.rst_n,.active(join_active),.conv_finished(conv_mirror_finished),
  .c_valid(pv&&(!tap_packet||b_hold_ready)),.c_ready(join_conv_ready),.c_data(pd),.c_addr(pa),.c_flush(pflush),.c_last(plast),
  .a_valid(lv),.a_ready(join_add_ready),.a_data(ld),.a_addr(la),.a_flush(lf),.a_last(ll),
  .m_valid(join_write_valid),.m_ready(write_ready&&!fence_pending),.m_data(join_write_data),.m_addr(join_write_addr),
  .m_flush(join_write_flush),.m_last(join_write_last),.add_selected(join_output),.pending(join_pending),.occupancy(join_queue_occupancy));
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   join_completed<=0;skip_add<=0;conv_mirror_finished<=0;
   join_cached_op<=0;join_cached_a<=0;join_cached_b<=0;join_cached_dst<=0;join_cached_bytes<=0;
   b_hold_valid<=0;b_hold_half<=0;b_hold_data<=0;b_hold_offset<=0;
  end else begin
   if(start&&ready)begin
    skip_add<=join_completed;
    if(join_completed)join_completed<=0;
    conv_mirror_finished<=0;
   end
   if(join_active&&pv&&pr&&plast)conv_mirror_finished<=1;
   if(b_hold_take)begin
    if(b_hold_half)begin b_hold_valid<=0;b_hold_half<=0;end
    else b_hold_half<=1;
   end
   if(tap_accept)begin
    b_hold_valid<=1;b_hold_half<=0;b_hold_data<=pd;b_hold_offset<=pa-(dst+32'h10000000);
   end
   if(ack_valid&&join_active)begin
    join_completed<=1;join_cached_op<=op+1;join_cached_a<=join_a;join_cached_b<=join_b;
    join_cached_dst<=join_dst;join_cached_bytes<=join_bytes;
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(tap_accept&&!b_hold_ready)$fatal(1,"join B holding overflow");
  if(join_active&&ack_valid&&(!residual_done||b_hold_valid||lv||join_pending||!conv_mirror_finished))$fatal(1,"join Fence before real Add drain");
  if(start&&ready&&join_completed&&!(cfg_kind==2&&cfg_op==join_cached_op&&cfg_a==join_cached_a&&
   cfg_b==join_cached_b&&cfg_dst==join_cached_dst&&cfg_bytes==join_cached_bytes))$fatal(1,"join deferred command identity");
 end
`endif

 p125_residual_ddr residual(.clk,.rst_n,.start(configure&&((kind==2&&!skip_add)||(kind==1&&join_eligible))),.ready(residual_ready),.busy(residual_busy),.done(residual_done),
  .cfg_a_stride(join_a_stride),.cfg_a_ratio_shift(join_a_ratio_shift),.cfg_a_chunk_bytes(join_a_chunk_bytes),.cfg_stream(kind==1),.cfg_width(width),.cfg_height(height),.cfg_groups(cout>>4),
  .stream_valid(b_hold_valid),.stream_ready(b_stream_ready),.stream_data(b_hold_half?b_hold_data[255:128]:b_hold_data[127:0]),
  .stream_offset(b_hold_offset+(b_hold_half?32'd16:32'd0)),.stream_last(b_hold_half&&b_hold_offset==nbytes-32),
  .cfg_a(kind==1?join_a:src_a),.cfg_b(kind==1?join_b:src_b),.cfg_dst((kind==1?join_dst:dst)+32'h10000000),.cfg_bytes(kind==1?join_bytes:nbytes),
  .m_valid(lv),.m_ready(lrrdy),.m_data(ld),.m_addr(la),.m_flush(lf),.m_last(ll),.protocol_error(le),
  .rd_cmd(lcmd),.rd_cmd_ready(lready),.rd_addr(laddr),.rd_bytes(lbytes),.rd_valid(jr_valid[1]),.rd_ready(lrr),.rd_data(jr_data[1]),.rd_keep(jr_keep[1]),.rd_last(jr_last[1]),.rd_error(jr_error[1]));
 wire cv,cr,cf,cl,ce;wire[255:0]cd;wire[31:0]ca;
 p125_linear_copy publication(.clk,.rst_n,.start(configure&&kind==5),.ready(copy_ready),.busy(),.done(),
  .cfg_src(src_a),.cfg_dst(dst+32'h10000000),.cfg_bytes(nbytes),
  .m_valid(cv),.m_ready(cr),.m_data(cd),.m_addr(ca),.m_flush(cf),.m_last(cl),.protocol_error(ce),
  .rd_cmd(ccmd),.rd_cmd_ready(cready),.rd_addr(caddr),.rd_bytes(cbytes),.rd_valid(rv[0]&&kind==5),.rd_ready(crr),.rd_data(rdata[0]),.rd_keep(rkeep[0]),.rd_last(rl[0]),.rd_error(re[0]));
 wire out_valid=join_active?join_write_valid:kind==2?lv:kind==5?cv:pv;
 wire out_last=kind==2?ll:kind==5?cl:plast;
 wire write_ready,ack_valid,ack_error,write_error;wire[7:0]ack_epoch;
 assign pr=join_active?(join_conv_ready&&(!tap_packet||b_hold_ready)):(write_ready&&!fence_pending&&(kind==1||kind==4));
 assign lrrdy=join_active?join_add_ready:(write_ready&&!fence_pending&&kind==2);assign cr=write_ready&&!fence_pending&&kind==5;
 assign sw_valid=busy&&(fence_pending?!fence_sent:out_valid);
 assign write_ready=sw_ready;assign sw_fence=fence_pending;
 assign sw_flush=fence_pending?1'b0:(join_active?join_write_flush:kind==2?lf:kind==5?cf:pflush);
 assign sw_epoch={1'b0,op};assign sw_owner=2'd0;
 assign sw_addr=join_active?join_write_addr:kind==2?la:kind==5?ca:pa;
 assign sw_data=join_active?join_write_data:kind==2?ld:kind==5?cd:pd;assign sw_strb=32'hffffffff;
 assign ack_valid=sw_ack;assign ack_epoch=sw_ack_epoch;assign ack_error=sw_ack_error;
 assign write_error=sw_error;
 // All native writes use the existing fabric writer client1.
 assign nw_req=0;assign nw_addr=0;assign nw_beats=0;assign nw_data=0;assign nw_strb=0;

 logic control_error;
 assign protocol_error=control_error||raster_error||we||weight_error||retire_error||ue||mirror_error||le||ce||write_error||ack_error||de||rt_protocol_error;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;configured<=0;fence_pending<=0;fence_sent<=0;control_error<=0;op<=0;kind<=0;
   height<=0;width<=0;src_h<=0;src_w<=0;cin<=0;cout<=0;kernel<=0;stride<=0;shift<=0;activation<=0;ntlog<=0;
   dst<=0;weight<=0;bias<=0;nbytes<=0;src_a<=0;src_b<=0;segments<=0;source_base<=0;source_offset<=0;source_count<=0;
  end else begin
   if(start&&ready)begin

    if(cfg_kind!=1&&cfg_kind!=2&&cfg_kind!=4&&cfg_kind!=5)control_error<=1;
    if(join_completed&&!(cfg_kind==2&&cfg_op==join_cached_op&&cfg_a==join_cached_a&&
     cfg_b==join_cached_b&&cfg_dst==join_cached_dst&&cfg_bytes==join_cached_bytes))control_error<=1;
    busy<=1;done<=0;configured<=0;fence_pending<=0;fence_sent<=0;
    op<=cfg_op;kind<=cfg_kind;height<=cfg_h;width<=cfg_w;src_h<=cfg_src_h;src_w<=cfg_src_w;cin<=cfg_cin;cout<=cfg_cout;
    kernel<=cfg_kernel;stride<=cfg_stride;shift<=cfg_shift;activation<=cfg_activation;ntlog<=cfg_ntlog;
    dst<=cfg_dst;weight<=cfg_weight;bias<=cfg_bias;nbytes<=cfg_bytes;src_a<=cfg_a;src_b<=cfg_b;segments<=cfg_segments;
    source_base<=cfg_source_base;source_offset<=cfg_source_offset;source_count<=cfg_source_count;
   end
   if(configure)begin
    configured<=1;
    if(kind==1&&(!rt_cfg_ready[0]||!weight_cfg_ready[0]||!reader_ready||!window_ready||!retire_ready||!mirror_ready))control_error<=1;
    if(kind==4&&(!upsample_ready||!window_ready||!mirror_ready))control_error<=1;
    if(kind==2&&!residual_ready)control_error<=1;if(kind==5&&!copy_ready)control_error<=1;
   end

   if(configure&&kind==2&&skip_add)fence_pending<=1;
   if(busy&&!fence_pending)begin
    if(join_active)begin
     if(conv_mirror_finished&&residual_done&&!lv&&!b_hold_valid&&!join_pending)fence_pending<=1;
    end else if(out_valid&&write_ready&&out_last)fence_pending<=1;
   end
   if(busy&&fence_pending&&!fence_sent&&write_ready)fence_sent<=1;
   if(ack_valid)begin
    if(!busy||!fence_sent||ack_epoch!={1'b0,op}||ack_error)control_error<=1;
    busy<=0;done<=1;
   end
  end
 end
endmodule

// Preserve burst locality when an actual Conv also produces Residual data.
// Queue stores the complete Add packet. One physical1W/1R RAM, held output.
module p125_join_write_batch(
 input logic clk,rst_n,active,conv_finished,
 input logic c_valid,output logic c_ready,input logic[255:0]c_data,
 input logic[31:0]c_addr,input logic c_flush,c_last,
 input logic a_valid,output logic a_ready,input logic[255:0]a_data,
 input logic[31:0]a_addr,input logic a_flush,a_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,
 output logic add_selected,pending,output logic[7:0]occupancy
);
 wire qv,qr,qs;wire[289:0]qd;
 p125_stream_fifo #(.W(290),.DEPTH(128),.BLOCK_RAM(1)) add_queue(
  .clk,.rst_n,.s_valid(active&&a_valid),.s_ready(qs),
  .s_data({a_last,a_flush,a_addr,a_data}),.m_valid(qv),.m_ready(qr),.m_data(qd),.occupancy);
 logic batching;logic[5:0]batch_count;
 assign a_ready=active&&qs;
 assign add_selected=active&&batching;
 assign pending=(occupancy!=0)||batching;
 assign m_valid=active&&(batching?qv:c_valid);
 assign {m_last,m_flush,m_addr,m_data}=batching?qd:{c_last,c_flush,c_addr,c_data};
 assign c_ready=active&&!batching&&m_ready;
 assign qr=active&&batching&&m_ready;
 wire want_batch=qv&&(occupancy>=64||conv_finished);
 always_ff@(posedge clk)begin
  if(!rst_n)begin batching<=0;batch_count<=0;end
  else if(active)begin
   if(!batching)begin
    // A stalled Conv packet stays selected until it is accepted.
    if(want_batch&&(!c_valid||m_ready))begin batching<=1;batch_count<=0;end
   end else if(qv&&m_ready)begin
    batch_count<=batch_count+1'b1;
    // Existing chunk flush and4KiB bounds still close the shared writer.
    if(batch_count==63||qd[288]||qd[289])begin batching<=0;batch_count<=0;end
   end
  end
 end
`ifndef SYNTHESIS
 logic held;logic[289:0]held_packet;
 always_ff@(posedge clk)begin
  if(!rst_n)begin held<=0;held_packet<=0;end
  else begin
   if(held&&(!m_valid||{m_last,m_flush,m_addr,m_data}!==held_packet))$fatal(1,"join batch packet changed under backpressure");
   held<=m_valid&&!m_ready;
   if(m_valid&&!m_ready)held_packet<={m_last,m_flush,m_addr,m_data};
   if(!active&&pending)$fatal(1,"join batch deactivated before drain");
   if(occupancy>129)$fatal(1,"join batch bounded queue overflow");
  end
 end
`endif
endmodule
