// Integrated research prefix. Not a full74 NPU or a CPU37 implementation.
module p125_graph74_prefix_shared #(parameter VIDEO_RGB565=0)(
 input wire[31:0]video_base_i,input wire video_valid_i,
 output wire video_acquire_o,
 output wire[2:0]tr_cmd,
 input wire[2:0]tr_cmd_ready,
 output wire[2:0][31:0]tr_addr,
 output wire[2:0][15:0]tr_bytes,
 output wire[2:0][2:0]tr_blocks,
 output wire[2:0]tr_wide,
 output wire[2:0]tr_quad,
 input wire[2:0]tr_valid,
 output wire[2:0]tr_take,
 input wire[2:0][255:0]tr_data,
 input wire[2:0][31:0]tr_keep,
 input wire[2:0]tr_last,
 input wire[2:0]tr_error,

 output logic[6:0]rgb_we,rgb_re,
 output logic[6:0][12:0]rgb_wa,rgb_ra,
 output logic[6:0][23:0]rgb_wd,input logic[6:0][23:0]rgb_rd,
 output logic rgb_storage_idle,
 output logic[1023:0]transform_bias,
 output logic[4:0]transform_shift,output logic[1:0]transform_activation,
 input logic[1055:0]transform_sum,
 input logic[255:0]transform_quant,transform_activated,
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
 input logic[5:0][31:0]sw_total_stats,

 output logic rt_enable,
 output logic rt_retire_credit,
 output logic rt_s_valid,
 input logic rt_s_ready,
 output logic[511:0] rt_s_data,
 output logic[15:0] rt_s_tile,
 output logic[15:0] rt_s_group,
 output logic[6:0] rt_s_row,
 output logic[6:0] rt_s_count,
 output logic rt_w_valid,
 output logic[7:0] rt_w_addr,
 output logic[255:0] rt_w_data,
 output logic[1:0] rt_w_part_mask,
 output logic rt_bias_valid,
 output logic[7:0] rt_bias_addr,
 output logic[31:0] rt_bias_data,
 input logic rt_m_valid,
 output logic rt_m_ready,
 input logic[1023:0] rt_m_raw,
 input logic[255:0] rt_m_quant,
 input logic[255:0] rt_m_activated,
 input logic[31:0] rt_m_mask,
 input logic[23:0] rt_m_tag,
 input logic rt_done,
 input logic rt_protocol_error,
 input logic rt_read,
 input logic rt_feed,
 input logic[15:0] rt_next_tag,

 output logic ingress_mirror_urgent,
 output logic[3:0]pooled_s_valid,input logic[3:0]pooled_s_ready,
 output logic[3:0][255:0]pooled_s_data,output logic[3:0][31:0]pooled_s_addr,
 output logic[3:0]pooled_s_flush,pooled_s_last,
 input logic pooled_m_valid,output logic pooled_m_ready,input logic[255:0]pooled_m_data,
 input logic[31:0]pooled_m_addr,input logic pooled_m_flush,pooled_m_fence,input logic[1:0]pooled_m_owner,
 output logic[3:0]feature_we,feature_re,
 output logic[3:0][10:0]feature_wa,feature_ra,
 output logic[3:0][127:0]feature_wd,input logic[3:0][127:0]feature_rd,
 output logic[1:0] retire_lwe,retire_hwe,retire_re,
 output logic[1:0][1:0]retire_select,
 output logic[1:0][8:0]retire_wa,retire_ra,
 output logic[1:0][3:0][65:0]retire_wd,
 input logic[1:0][3:0][65:0]retire_lrd,retire_hrd,
 input logic clk,rst_n,ui_clk,ui_rst_n,input logic op0_ack,
 output logic op0_visible,op1_visible,protocol_error,
 output logic[63:0]useful_products,output logic[10:0]products,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,input logic nr_valid,nr_done,nr_error,
 output logic nw_req,input logic nw_grant,output logic[31:0]nw_addr,
 output logic[15:0]nw_beats,output logic[255:0]nw_data,output logic[31:0]nw_strb,
 input logic nw_take,nw_done,nw_error,nw_pending_b
,
 output logic[1:0] sa_cmdValid,
 input logic[1:0] sa_cmdReady,
 input logic[1:0] sa_cmdLegal,
 output logic[1:0][15:0] sa_cmdTag,
 output logic[1:0][1:0] sa_cmdMode,
 output logic[1:0][6:0] sa_cmdM,
 output logic[1:0][6:0] sa_cmdN,
 output logic[1:0][15:0] sa_cmdK,
 output logic[1:0] sa_cmdAccumulate,
 output logic[1:0] sa_cmdDefer,
 output logic[1:0] sa_inValid,
 input logic[1:0] sa_inReady,
 output logic[1:0][511:0] sa_a,
 output logic[1:0][511:0] sa_b,
 input logic[1:0] sa_outValid,
 output logic[1:0] sa_outReady,
 input logic[1:0][1023:0] sa_outData,
 input logic[1:0][31:0] sa_outMask,
 input logic[1:0][15:0] sa_outTag,
 input logic[1:0][4:0] sa_outIndex,
 input logic[1:0][1:0] sa_outMode,
 input logic[10:0]core_products,
 input logic[63:0]core_total,core_overlap,core_wait,
 input logic core_idle
,
 output logic[1:0] mirror_mem_we,mirror_mem_re,
 output logic[1:0][12:0]mirror_mem_wa,mirror_mem_ra,
 output logic[1:0][255:0]mirror_mem_wd,input logic[1:0][255:0]mirror_mem_rd
);
 wire[2:0]rreq,rgrant,rvalid,rdone,rerror;wire[2:0][31:0]raddr;
 wire[2:0][15:0]rbeats;wire[2:0][255:0]rdata;
 assign nr_req=0;assign nr_addr=0;assign nr_beats=0;assign rgrant=0;assign rdata=0;assign rvalid=0;assign rdone=0;assign rerror=0;
 wire[1:0]enabled,wvalid,bvalid;wire[1:0][1:0]wpart;wire[1:0][7:0]waddr,baddr;
 wire[1:0][255:0]wdata;wire[1:0][31:0]bdata;wire weight_error;wire[31:0]loaded_bytes;
 p125_prefix_weights weights(.tr_cmd(tr_cmd[1]),.tr_cmd_ready(tr_cmd_ready[1]),.tr_addr(tr_addr[1]),.tr_bytes(tr_bytes[1]),.tr_blocks(tr_blocks[1]),.tr_wide(tr_wide[1]),.tr_quad(tr_quad[1]),.tr_valid(tr_valid[1]),.tr_take(tr_take[1]),.tr_data(tr_data[1]),.tr_keep(tr_keep[1]),.tr_last(tr_last[1]),.tr_error(tr_error[1]),.clk,.rst_n,.ui_clk,.ui_rst_n,.enabled,.w_valid(wvalid),.bias_valid(bvalid),
  .w_part_mask(wpart),.w_addr(waddr),.bias_addr(baddr),.w_data(wdata),.bias_data(bdata),.protocol_error(weight_error),.loaded_bytes,
  .nr_req(rreq[0]),.nr_grant(rgrant[0]),.nr_addr(raddr[0]),.nr_beats(rbeats[0]),.nr_data(rdata[0]),.nr_valid(rvalid[0]),.nr_done(rdone[0]),.nr_error(rerror[0]));
 wire camera_valid,camera_ready,camera_last,camera_error,camera_done;wire[47:0]camera_pair;wire[31:0]camera_bytes,camera_pairs;
 assign video_acquire_o=VIDEO_RGB565&&rst_n&&!camera_done;
 p125_camera_reader #(.VIDEO_RGB565(VIDEO_RGB565)) camera(.video_base_i,.video_valid_i,.tr_cmd(tr_cmd[0]),.tr_cmd_ready(tr_cmd_ready[0]),.tr_addr(tr_addr[0]),.tr_bytes(tr_bytes[0]),.tr_blocks(tr_blocks[0]),.tr_wide(tr_wide[0]),.tr_quad(tr_quad[0]),.tr_valid(tr_valid[0]),.tr_take(tr_take[0]),.tr_data(tr_data[0]),.tr_keep(tr_keep[0]),.tr_last(tr_last[0]),.tr_error(tr_error[0]),.clk,.rst_n,.ui_clk,.ui_rst_n,.m_valid(camera_valid),.m_ready(camera_ready),.m_pair(camera_pair),.m_last(camera_last),
  .protocol_error(camera_error),.done(camera_done),.source_bytes(camera_bytes),.source_pairs(camera_pairs),
  .nr_req(rreq[1]),.nr_grant(rgrant[1]),.nr_addr(raddr[1]),.nr_beats(rbeats[1]),.nr_data(rdata[1]),.nr_valid(rvalid[1]),.nr_done(rdone[1]),.nr_error(rerror[1]));
 wire[2:0]iv,ir;wire[127:0]ifeature;wire[23:0]irgb;wire[63:0]itag;
 wire ilast,ingress_done,ingress_error;wire[31:0]source_pairs,resize_bytes,tile_bytes;
 p125_frozen_ingress ingress(.clk,.rst_n,.epoch(8'd19),.s_valid(camera_valid),.s_ready(camera_ready),.s_pair(camera_pair),.s_last(camera_last),
  .m_valid(iv),.m_ready(ir),.m_feature(ifeature),.m_rgb(irgb),.m_tag(itag),.m_resize_addr(),.m_tile_addr(),.m_last(ilast),
  .data_done(ingress_done),.protocol_error(ingress_error),.source_pairs,.resize_bytes,.tile_bytes);
 wire[1:0]wv,wr,we,wdone;wire[1:0][511:0]wd;wire[1:0][15:0]wt,wk;
 wire[1:0][6:0]wrow,wcount;wire[1:0][31:0]window_words;
 wire rgb_window_idle;wire[1:0]rgb_mirror_idle;
 assign rgb_storage_idle=camera_done&&ingress_done&&rgb_window_idle&&(&rgb_mirror_idle);
 p125_rgb_window #(.EXTERNAL(1),.H(640),.W(640),.CIN(3),.KERNEL(3),.STRIDE(2),.M(64),.RING(8)) window0(
  .memory_we(rgb_we[3:0]),.memory_re(rgb_re[3:0]),.memory_wa(rgb_wa[3:0]),.memory_ra(rgb_ra[3:0]),
  .memory_wd(rgb_wd[3:0]),.memory_rd(rgb_rd[3:0]),.memory_idle(rgb_window_idle),
  .clk,.rst_n,.epoch(8'd19),.s_valid(iv[0]),.s_ready(ir[0]),.s_data(ifeature),.s_tag(itag),
  .m_valid(wv[0]),.m_ready(wr[0]),.m_data(wd[0]),.m_tile(wt[0]),.m_kindex(wk[0]),.m_lanemask(),.m_rowmask(),
  .m_row(wrow[0]),.m_count(wcount[0]),.m_last(),.protocol_error(we[0]),.done(wdone[0]),.produced_rows(),.released_rows(),.row_wait(),.credit_wait(),.output_words(window_words[0]));
 wire[1:0]cv,cr,ce,cdone;wire[1:0][1023:0]craw;wire[1:0][255:0]cq,ca;
 wire[1:0][31:0]cmask;wire[1:0][23:0]ctag;wire[1:0][31:0]conv_inputs,conv_reads,conv_outputs;
 wire[1:0]pv,pr,pe,pdone,plast;wire[1:0][127:0]pq,pa;wire[1:0][63:0]ptag;wire[1:0][15:0]retire_before;
 wire[1:0]fork_valid,fork_ready;wire[320:0]fork_data;
 p125_stream_fork #(.W(321),.REFILL(1)) fork0(.clk,.rst_n,.s_valid(pv[0]),.s_ready(pr[0]),.s_data({plast[0],ptag[0],pq[0],pa[0]}),
  .m_valid(fork_valid),.m_ready(fork_ready),.m_data(fork_data));
 p125_window_gather4_external #(.H(320),.W(320),.CIN(16),.KERNEL(3),.STRIDE(2),.M(32),.RING(8)) window1(
  .feature_we(feature_we),.feature_re(feature_re),.feature_wa(feature_wa),.feature_ra(feature_ra),.feature_wd(feature_wd),.feature_rd(feature_rd),
  .clk,.rst_n,.epoch(8'd19),.s_valid(fork_valid[0]),.s_ready(fork_ready[0]),.s_data(fork_data[127:0]),.s_tag(fork_data[319:256]),
  .m_valid(wv[1]),.m_ready(wr[1]),.m_data(wd[1]),.m_tile(wt[1]),.m_kindex(wk[1]),.m_lanemask(),.m_rowmask(),
  .m_row(wrow[1]),.m_count(wcount[1]),.m_last(),.protocol_error(we[1]),.done(wdone[1]),.produced_rows(),.released_rows(),.row_wait(),.credit_wait(),.output_words(window_words[1]));
 p125_rgb_frontend conv0(.transform_bias,.transform_shift,.transform_activation,
  .transform_sum,.transform_quant,.transform_activated,
  .clk,.rst_n,.enable(enabled[0]),.retire_credit(sa_cmdTag[0]<retire_before[0]+2),.w_part_mask(wpart[0]),
  .s_valid(wv[0]),.s_ready(wr[0]),.s_data(wd[0]),.s_tile(wt[0]),.s_kgroup(wk[0]/3),.s_row(wrow[0]),.s_count(wcount[0]),
  .w_valid(wvalid[0]),.w_addr(waddr[0][4:0]),.w_data(wdata[0]),.bias_valid(bvalid[0]),.bias_addr(baddr[0]),.bias_data(bdata[0]),
  .m_valid(cv[0]),.m_ready(cr[0]),.m_raw(craw[0]),.m_quant(cq[0]),.m_activated(ca[0]),.m_mask(cmask[0]),.m_tag(ctag[0]),.protocol_error(ce[0]),
  .useful_products(),.overlap_cycles(),.capture_wait(),.input_words(conv_inputs[0]),.issued_reads(conv_reads[0]),.output_words(conv_outputs[0]),.credit_wait(),.stripe_ready(),.done(cdone[0]),
  .sa_cmdValid(sa_cmdValid[0]),
  .sa_cmdReady(sa_cmdReady[0]),
  .sa_cmdLegal(sa_cmdLegal[0]),
  .sa_cmdTag(sa_cmdTag[0]),
  .sa_cmdMode(sa_cmdMode[0]),
  .sa_cmdM(sa_cmdM[0]),
  .sa_cmdN(sa_cmdN[0]),
  .sa_cmdK(sa_cmdK[0]),
  .sa_cmdAccumulate(sa_cmdAccumulate[0]),
  .sa_cmdDefer(sa_cmdDefer[0]),
  .sa_inValid(sa_inValid[0]),
  .sa_inReady(sa_inReady[0]),
  .sa_a(sa_a[0]),
  .sa_b(sa_b[0]),
  .sa_outValid(sa_outValid[0]),
  .sa_outReady(sa_outReady[0]),
  .sa_outData(sa_outData[0]),
  .sa_outMask(sa_outMask[0]),
  .sa_outTag(sa_outTag[0]),
  .sa_outIndex(sa_outIndex[0]),
  .sa_outMode(sa_outMode[0]),
  .sa_products(products),
  .sa_totalProducts(useful_products),
  .sa_overlapCycles(overlap),
  .sa_captureWait(capture_wait),
  .sa_idle(compute_idle));
 p125_retire_pixels #(.PIXELS(102400),.MODE(0),.EXTERNAL_ENCODING(1)) pixels0(.s_encoding({4{2'd1}}),.retire_lwe(retire_lwe[0]),.retire_hwe(retire_hwe[0]),.retire_re(retire_re[0]),.retire_wa(retire_wa[0]),.retire_ra(retire_ra[0]),.retire_select(retire_select[0]),.retire_wd(retire_wd[0]),.retire_lrd(retire_lrd[0]),.retire_hrd(retire_hrd[0]),.clk,.rst_n,
  .s_valid(cv[0]),.s_ready(cr[0]),.s_quant(cq[0]),.s_activated(ca[0]),.s_mask(cmask[0]),.s_tag(ctag[0]),
  .m_valid(pv[0]),.m_ready(pr[0]),.m_quant(pq[0]),.m_activated(pa[0]),.m_tag(ptag[0]),.m_last(plast[0]),.protocol_error(pe[0]),.done(pdone[0]),.read_watermark(retire_before[0]));
 // Op1 uses the already present context1 A/B and exact post path.
 assign rt_enable=enabled[1];assign rt_retire_credit=rt_next_tag<retire_before[1]+2;
 assign rt_s_valid=wv[1];assign wr[1]=rt_s_ready;
 assign rt_s_data=wd[1];assign rt_s_tile=wt[1];assign rt_s_group=wk[1]/16;
 assign rt_s_row=wrow[1];assign rt_s_count=wcount[1];
 assign rt_w_valid=wvalid[1];assign rt_w_addr=waddr[1];assign rt_w_data=wdata[1];
 assign rt_w_part_mask=wpart[1];assign rt_bias_valid=bvalid[1];
 assign rt_bias_addr=baddr[1];assign rt_bias_data=bdata[1];
 assign cv[1]=rt_m_valid;assign rt_m_ready=cr[1];
 assign craw[1]=rt_m_raw;assign cq[1]=rt_m_quant;assign ca[1]=rt_m_activated;
 assign cmask[1]=rt_m_mask;assign ctag[1]=rt_m_tag;
 assign ce[1]=rt_protocol_error;assign cdone[1]=rt_done;
 assign sa_cmdValid[1]=0;assign sa_cmdTag[1]=0;assign sa_cmdMode[1]=0;
 assign sa_cmdM[1]=0;assign sa_cmdN[1]=0;assign sa_cmdK[1]=0;
 assign sa_cmdAccumulate[1]=0;assign sa_cmdDefer[1]=0;
 assign sa_inValid[1]=0;assign sa_a[1]=0;assign sa_b[1]=0;assign sa_outReady[1]=0;
 logic[31:0]rt_conv_inputs;assign conv_inputs[1]=rt_conv_inputs;
 logic[31:0]rt_conv_reads;assign conv_reads[1]=rt_conv_reads;
 logic[31:0]rt_conv_outputs;assign conv_outputs[1]=rt_conv_outputs;
 always_ff@(posedge clk)begin
  if(!rst_n)begin rt_conv_inputs<=0;rt_conv_reads<=0;rt_conv_outputs<=0;end
  else begin
   if(wv[1]&&wr[1])rt_conv_inputs<=rt_conv_inputs+1;
   if(rt_read)rt_conv_reads<=rt_conv_reads+1;
   if(cv[1]&&cr[1])rt_conv_outputs<=rt_conv_outputs+1;
  end
 end
 p125_retire_pixels #(.PIXELS(25600),.MODE(1),.EXTERNAL_ENCODING(1)) pixels1(.s_encoding({4{2'd1}}),.retire_lwe(retire_lwe[1]),.retire_hwe(retire_hwe[1]),.retire_re(retire_re[1]),.retire_wa(retire_wa[1]),.retire_ra(retire_ra[1]),.retire_select(retire_select[1]),.retire_wd(retire_wd[1]),.retire_lrd(retire_lrd[1]),.retire_hrd(retire_hrd[1]),.clk,.rst_n,
  .s_valid(cv[1]),.s_ready(cr[1]),.s_quant(cq[1]),.s_activated(ca[1]),.s_mask(cmask[1]),.s_tag(ctag[1]),
  .m_valid(pv[1]),.m_ready(pr[1]),.m_quant(pq[1]),.m_activated(pa[1]),.m_tag(ptag[1]),.m_last(plast[1]),.protocol_error(pe[1]),.done(pdone[1]),.read_watermark(retire_before[1]));
 wire shared_error=1'b0;wire compute_idle;wire[63:0]overlap,capture_wait,op0_feed,op1_feed,op0_feed_op1_retire,op1_feed_op0_retire;
 logic[63:0]op0_feed_op1_load,op1_feed_op0_load,elapsed;
 logic[63:0]first_op0_feed,first_op1_feed,final_op0_retire;
 always_ff@(posedge clk)begin
  if(!rst_n)begin op0_feed_op1_load<=0;op1_feed_op0_load<=0;elapsed<=0;first_op0_feed<=0;first_op1_feed<=0;final_op0_retire<=0;end
  else begin
   elapsed<=elapsed+1;
   if(sa_inValid[0]&&sa_inReady[0])begin if(first_op0_feed==0)first_op0_feed<=elapsed;if(wv[1]&&wr[1])op0_feed_op1_load<=op0_feed_op1_load+1;end
   if(rt_feed)begin if(first_op1_feed==0)first_op1_feed<=elapsed;if(wv[0]&&wr[0])op1_feed_op0_load<=op1_feed_op0_load+1;end
   if(cv[0]&&cr[0])final_op0_retire<=elapsed;
  end
 end
 wire[3:0]mv,mr,mflush,mlast,merr;wire[3:0][255:0]mdata;wire[3:0][31:0]maddr;

 for(genvar b=0;b<2;b++)begin:preprocess_mirror
  wire[1:0]rw,rr;wire[1:0][12:0]rwa,rra;wire[1:0][23:0]rwd,rrd;
  if(b==0)begin
   assign rgb_we[4]=rw[0];assign rgb_re[4]=rr[0];assign rgb_wa[4]=rwa[0];assign rgb_ra[4]=rra[0];assign rgb_wd[4]=rwd[0];
   assign rrd={24'd0,rgb_rd[4]};
  end else begin
   assign rgb_we[6:5]=rw;assign rgb_re[6:5]=rr;assign rgb_wa[6:5]=rwa;assign rgb_ra[6:5]=rra;assign rgb_wd[6:5]=rwd;
   assign rrd=rgb_rd[6:5];
  end
  p125_rgb_mirror_packets #(.EXTERNAL(1),.TILED(b),.BASE(b==0?32'h12400000:32'h10400000)) packer(
   .memory_we(rw),.memory_re(rr),.memory_wa(rwa),.memory_ra(rra),.memory_wd(rwd),.memory_rd(rrd),.memory_idle(rgb_mirror_idle[b]),
   .clk,.rst_n,.epoch(8'd19),.s_valid(iv[b+1]),.s_ready(ir[b+1]),.s_rgb(b==0?irgb:ifeature[23:0]),.s_tag(itag),.s_last(ilast),
   .m_valid(mv[b]),.m_ready(mr[b]),.m_data(mdata[b]),.m_addr(maddr[b]),.m_flush(mflush[b]),.m_last(mlast[b]),.protocol_error(merr[b]),.accepted_pixels(),.released_stripes());
 end
 p125_feature_mirror_packets_external #(.H(320),.W(320),.G(1),.ACT_BASE(32'h11140100),.QUANT_BASE(32'h17000000)) output0(
  .clk,.rst_n,.s_valid(fork_valid[1]),.s_ready(fork_ready[1]),.s_quant(fork_data[255:128]),.s_activated(fork_data[127:0]),.s_tag(fork_data[319:256]),.s_last(fork_data[320]),
  .m_valid(mv[2]),.m_ready(mr[2]),.m_data(mdata[2]),.m_addr(maddr[2]),.m_flush(mflush[2]),.m_last(mlast[2]),.protocol_error(merr[2]),.done(),
 .mirror_mem_we(mirror_mem_we[0]),
 .mirror_mem_re(mirror_mem_re[0]),
 .mirror_mem_wa(mirror_mem_wa[0]),
 .mirror_mem_ra(mirror_mem_ra[0]),
 .mirror_mem_wd(mirror_mem_wd[0]),
 .mirror_mem_rd(mirror_mem_rd[0]));
 p125_feature_mirror_packets_external #(.H(160),.W(160),.G(2),.ACT_BASE(32'h112d0200),.QUANT_BASE(32'h17190000)) output1(
  .clk,.rst_n,.s_valid(pv[1]),.s_ready(pr[1]),.s_quant(pq[1]),.s_activated(pa[1]),.s_tag(ptag[1]),.s_last(plast[1]),
  .m_valid(mv[3]),.m_ready(mr[3]),.m_data(mdata[3]),.m_addr(maddr[3]),.m_flush(mflush[3]),.m_last(mlast[3]),.protocol_error(merr[3]),.done(),
 .mirror_mem_we(mirror_mem_we[1]),
 .mirror_mem_re(mirror_mem_re[1]),
 .mirror_mem_wa(mirror_mem_wa[1]),
 .mirror_mem_ra(mirror_mem_ra[1]),
 .mirror_mem_wd(mirror_mem_wd[1]),
 .mirror_mem_rd(mirror_mem_rd[1]));
 assign ingress_mirror_urgent=iv[2]&&!ir[2];
 assign pooled_s_valid=mv;assign mr=pooled_s_ready;
 assign pooled_s_data=mdata;assign pooled_s_addr=maddr;
 assign pooled_s_flush=mflush;assign pooled_s_last=mlast;
 wire merged_valid=pooled_m_valid;wire merged_ready;
 wire merged_fence=pooled_m_fence,merged_flush=pooled_m_flush;
 wire[1:0]merged_owner=pooled_m_owner;wire[255:0]merged_data=pooled_m_data;wire[31:0]merged_addr=pooled_m_addr;
 assign pooled_m_ready=merged_ready;
 wire copy_valid,copy_ready,copy_fence,copy_flush,copy_error;wire[255:0]copy_data;wire[31:0]copy_addr,copy_bytes;
 logic copy_start;
 p125_quant_copy copy(.tr_cmd(tr_cmd[2]),.tr_cmd_ready(tr_cmd_ready[2]),.tr_addr(tr_addr[2]),.tr_bytes(tr_bytes[2]),.tr_blocks(tr_blocks[2]),.tr_wide(tr_wide[2]),.tr_quad(tr_quad[2]),.tr_valid(tr_valid[2]),.tr_take(tr_take[2]),.tr_data(tr_data[2]),.tr_keep(tr_keep[2]),.tr_last(tr_last[2]),.tr_error(tr_error[2]),.clk,.rst_n,.ui_clk,.ui_rst_n,.start(copy_start),.m_valid(copy_valid),.m_ready(copy_ready),.m_data(copy_data),.m_addr(copy_addr),
  .m_fence(copy_fence),.m_flush(copy_flush),.protocol_error(copy_error),.source_bytes(copy_bytes),
  .nr_req(rreq[2]),.nr_grant(rgrant[2]),.nr_addr(raddr[2]),.nr_beats(rbeats[2]),.nr_data(rdata[2]),.nr_valid(rvalid[2]),.nr_done(rdone[2]),.nr_error(rerror[2]));
 wire writer_ready,ack_valid,ack_error,writer_error;wire[7:0]ack_epoch;
 wire[31:0]mirror_packets,mirror_bursts,mirror_retired,mirror_overlap,mirror_credit,mirror_fences;
 assign merged_ready=!copy_start&&writer_ready;assign copy_ready=copy_start&&writer_ready;
 // Diagnostic aliases now describe the shared physical writer totals.
 assign sw_valid=copy_start?copy_valid:merged_valid;
 assign writer_ready=sw_ready;
 assign sw_fence=copy_start?copy_fence:merged_fence;
 assign sw_flush=copy_start?copy_flush:merged_flush;
 assign sw_epoch=copy_start?8'd20:8'd19;
 assign sw_owner=copy_start?2'd3:merged_owner;
 assign sw_addr=copy_start?copy_addr:merged_addr;
 assign sw_data=copy_start?copy_data:merged_data;assign sw_strb=32'hffffffff;
 assign ack_valid=sw_ack;assign ack_epoch=sw_ack_epoch;assign ack_error=sw_ack_error;
 assign writer_error=sw_error;
 assign mirror_packets=sw_total_stats[0];assign mirror_bursts=sw_total_stats[1];
 assign mirror_retired=sw_total_stats[2];assign mirror_fences=sw_total_stats[3];
 assign mirror_overlap=sw_total_stats[4];assign mirror_credit=sw_total_stats[5];
 // All native writes use the existing fabric writer client1.
 assign nw_req=0;assign nw_addr=0;assign nw_beats=0;assign nw_data=0;assign nw_strb=0;

 logic completion_error;
 always_ff@(posedge clk)begin
  if(!rst_n)begin op0_visible<=0;op1_visible<=0;copy_start<=0;completion_error<=0;end
  else begin
   if(op0_visible&&op0_ack)begin op0_visible<=0;copy_start<=1;end
   if(ack_valid)begin
    if(ack_error)completion_error<=1;
    if(ack_epoch==19&&!copy_start)op0_visible<=1;
    else if(ack_epoch==20&&copy_start)op1_visible<=1;
    else completion_error<=1;
   end
  end
 end
 assign protocol_error=camera_error||weight_error||ingress_error||(|we)||(|ce)||(|pe)||shared_error||(|merr)||copy_error||writer_error||completion_error;
 assign products=core_products;assign useful_products=core_total;assign overlap=core_overlap;assign capture_wait=core_wait;assign compute_idle=core_idle;
 assign op0_feed=0;
 assign op1_feed=0;
 assign op0_feed_op1_retire=0;
 assign op1_feed_op0_retire=0;
endmodule

