// Integrated research prefix. Not a full74 NPU or a CPU37 implementation.
module p125_prefix01(
 input logic clk,rst_n,ui_clk,ui_rst_n,input logic op0_ack,
 output logic op0_visible,op1_visible,protocol_error,
 output logic[63:0]useful_products,output logic[10:0]products,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,input logic nr_valid,nr_done,nr_error,
 output logic nw_req,input logic nw_grant,output logic[31:0]nw_addr,
 output logic[15:0]nw_beats,output logic[255:0]nw_data,output logic[31:0]nw_strb,
 input logic nw_take,nw_done,nw_error,nw_pending_b
);
 wire[2:0]rreq,rgrant,rvalid,rdone,rerror;wire[2:0][31:0]raddr;
 wire[2:0][15:0]rbeats;wire[2:0][255:0]rdata;
 p125_read_arbiter #(.N(3)) reads(.clk(ui_clk),.rst_n(ui_rst_n),.s_req(rreq),.s_grant(rgrant),.s_addr(raddr),.s_beats(rbeats),
  .s_data(rdata),.s_valid(rvalid),.s_done(rdone),.s_error(rerror),.nr_req,.nr_grant,.nr_addr,.nr_beats,.nr_data,.nr_valid,.nr_done,.nr_error);
 wire[1:0]enabled,wvalid,bvalid;wire[1:0][1:0]wpart;wire[1:0][7:0]waddr,baddr;
 wire[1:0][255:0]wdata;wire[1:0][31:0]bdata;wire weight_error;wire[31:0]loaded_bytes;
 p125_prefix_weights weights(.clk,.rst_n,.ui_clk,.ui_rst_n,.enabled,.w_valid(wvalid),.bias_valid(bvalid),
  .w_part_mask(wpart),.w_addr(waddr),.bias_addr(baddr),.w_data(wdata),.bias_data(bdata),.protocol_error(weight_error),.loaded_bytes,
  .nr_req(rreq[0]),.nr_grant(rgrant[0]),.nr_addr(raddr[0]),.nr_beats(rbeats[0]),.nr_data(rdata[0]),.nr_valid(rvalid[0]),.nr_done(rdone[0]),.nr_error(rerror[0]));
 wire camera_valid,camera_ready,camera_last,camera_error,camera_done;wire[47:0]camera_pair;wire[31:0]camera_bytes,camera_pairs;
 p125_camera_reader camera(.clk,.rst_n,.ui_clk,.ui_rst_n,.m_valid(camera_valid),.m_ready(camera_ready),.m_pair(camera_pair),.m_last(camera_last),
  .protocol_error(camera_error),.done(camera_done),.source_bytes(camera_bytes),.source_pairs(camera_pairs),
  .nr_req(rreq[1]),.nr_grant(rgrant[1]),.nr_addr(raddr[1]),.nr_beats(rbeats[1]),.nr_data(rdata[1]),.nr_valid(rvalid[1]),.nr_done(rdone[1]),.nr_error(rerror[1]));
 wire[2:0]iv,ir;wire[127:0]ifeature;wire[23:0]irgb;wire[63:0]itag;
 wire ilast,ingress_done,ingress_error;wire[31:0]source_pairs,resize_bytes,tile_bytes;
 p125_frozen_ingress ingress(.clk,.rst_n,.epoch(8'd19),.s_valid(camera_valid),.s_ready(camera_ready),.s_pair(camera_pair),.s_last(camera_last),
  .m_valid(iv),.m_ready(ir),.m_feature(ifeature),.m_rgb(irgb),.m_tag(itag),.m_resize_addr(),.m_tile_addr(),.m_last(ilast),
  .data_done(ingress_done),.protocol_error(ingress_error),.source_pairs,.resize_bytes,.tile_bytes);
 wire[1:0]wv,wr,we,wdone;wire[1:0][511:0]wd;wire[1:0][15:0]wt,wk;
 wire[1:0][6:0]wrow,wcount;wire[1:0][31:0]window_words;
 p125_rgb_window #(.H(640),.W(640),.CIN(3),.KERNEL(3),.STRIDE(2),.M(64),.RING(8)) window0(
  .clk,.rst_n,.epoch(8'd19),.s_valid(iv[0]),.s_ready(ir[0]),.s_data(ifeature),.s_tag(itag),
  .m_valid(wv[0]),.m_ready(wr[0]),.m_data(wd[0]),.m_tile(wt[0]),.m_kindex(wk[0]),.m_lanemask(),.m_rowmask(),
  .m_row(wrow[0]),.m_count(wcount[0]),.m_last(),.protocol_error(we[0]),.done(wdone[0]),.produced_rows(),.released_rows(),.row_wait(),.credit_wait(),.output_words(window_words[0]));
 wire[1:0]cv,cr,ce,cdone;wire[1:0][1023:0]craw;wire[1:0][255:0]cq,ca;
 wire[1:0][31:0]cmask;wire[1:0][23:0]ctag;wire[1:0][31:0]conv_inputs,conv_reads,conv_outputs;
 wire[1:0]pv,pr,pe,pdone,plast;wire[1:0][127:0]pq,pa;wire[1:0][63:0]ptag;wire[1:0][15:0]retire_before;
 wire[1:0]fork_valid,fork_ready;wire[320:0]fork_data;
 p125_stream_fork #(.W(321)) fork0(.clk,.rst_n,.s_valid(pv[0]),.s_ready(pr[0]),.s_data({plast[0],ptag[0],pq[0],pa[0]}),
  .m_valid(fork_valid),.m_ready(fork_ready),.m_data(fork_data));
 p125_window_gather4 #(.H(320),.W(320),.CIN(16),.KERNEL(3),.STRIDE(2),.M(32),.RING(8)) window1(
  .clk,.rst_n,.epoch(8'd19),.s_valid(fork_valid[0]),.s_ready(fork_ready[0]),.s_data(fork_data[127:0]),.s_tag(fork_data[319:256]),
  .m_valid(wv[1]),.m_ready(wr[1]),.m_data(wd[1]),.m_tile(wt[1]),.m_kindex(wk[1]),.m_lanemask(),.m_rowmask(),
  .m_row(wrow[1]),.m_count(wcount[1]),.m_last(),.protocol_error(we[1]),.done(wdone[1]),.produced_rows(),.released_rows(),.row_wait(),.credit_wait(),.output_words(window_words[1]));
 wire[1:0]sa_cmdValid;
 wire[1:0]sa_cmdReady;
 wire[1:0]sa_cmdLegal;
 wire[1:0][15:0]sa_cmdTag;
 wire[1:0][1:0]sa_cmdMode;
 wire[1:0][6:0]sa_cmdM;
 wire[1:0][6:0]sa_cmdN;
 wire[1:0][15:0]sa_cmdK;
 wire[1:0]sa_cmdAccumulate;
 wire[1:0]sa_cmdDefer;
 wire[1:0]sa_inValid;
 wire[1:0]sa_inReady;
 wire[1:0][511:0]sa_a;
 wire[1:0][511:0]sa_b;
 wire[1:0]sa_outValid;
 wire[1:0]sa_outReady;
 wire[1:0][1023:0]sa_outData;
 wire[1:0][31:0]sa_outMask;
 wire[1:0][15:0]sa_outTag;
 wire[1:0][4:0]sa_outIndex;
 wire[1:0][1:0]sa_outMode;
 p125_rgb_frontend conv0(.clk,.rst_n,.enable(enabled[0]),.retire_credit(sa_cmdTag[0]<retire_before[0]+2),.w_part_mask(wpart[0]),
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
 p125_retire_pixels #(.PIXELS(102400),.MODE(0)) pixels0(.clk,.rst_n,
  .s_valid(cv[0]),.s_ready(cr[0]),.s_quant(cq[0]),.s_activated(ca[0]),.s_mask(cmask[0]),.s_tag(ctag[0]),
  .m_valid(pv[0]),.m_ready(pr[0]),.m_quant(pq[0]),.m_activated(pa[0]),.m_tag(ptag[0]),.m_last(plast[0]),.protocol_error(pe[0]),.done(pdone[0]),.read_watermark(retire_before[0]));
 p125_conv_frontend #(.PIXELS(25600),.KSIZE(144),.COUT(32),.SHIFT(5)) conv1(.clk,.rst_n,.enable(enabled[1]),.retire_credit(sa_cmdTag[1]<retire_before[1]+2),.w_part_mask(wpart[1]),
  .s_valid(wv[1]),.s_ready(wr[1]),.s_data(wd[1]),.s_tile(wt[1]),.s_kgroup(wk[1]/16),.s_row(wrow[1]),.s_count(wcount[1]),
  .w_valid(wvalid[1]),.w_addr(waddr[1][7:0]),.w_data(wdata[1]),.bias_valid(bvalid[1]),.bias_addr(baddr[1]),.bias_data(bdata[1]),
  .m_valid(cv[1]),.m_ready(cr[1]),.m_raw(craw[1]),.m_quant(cq[1]),.m_activated(ca[1]),.m_mask(cmask[1]),.m_tag(ctag[1]),.protocol_error(ce[1]),
  .useful_products(),.overlap_cycles(),.capture_wait(),.input_words(conv_inputs[1]),.issued_reads(conv_reads[1]),.output_words(conv_outputs[1]),.credit_wait(),.stripe_ready(),.done(cdone[1]),
  .sa_cmdValid(sa_cmdValid[1]),
  .sa_cmdReady(sa_cmdReady[1]),
  .sa_cmdLegal(sa_cmdLegal[1]),
  .sa_cmdTag(sa_cmdTag[1]),
  .sa_cmdMode(sa_cmdMode[1]),
  .sa_cmdM(sa_cmdM[1]),
  .sa_cmdN(sa_cmdN[1]),
  .sa_cmdK(sa_cmdK[1]),
  .sa_cmdAccumulate(sa_cmdAccumulate[1]),
  .sa_cmdDefer(sa_cmdDefer[1]),
  .sa_inValid(sa_inValid[1]),
  .sa_inReady(sa_inReady[1]),
  .sa_a(sa_a[1]),
  .sa_b(sa_b[1]),
  .sa_outValid(sa_outValid[1]),
  .sa_outReady(sa_outReady[1]),
  .sa_outData(sa_outData[1]),
  .sa_outMask(sa_outMask[1]),
  .sa_outTag(sa_outTag[1]),
  .sa_outIndex(sa_outIndex[1]),
  .sa_outMode(sa_outMode[1]),
  .sa_products(products),
  .sa_totalProducts(useful_products),
  .sa_overlapCycles(overlap),
  .sa_captureWait(capture_wait),
  .sa_idle(compute_idle));
 p125_retire_pixels #(.PIXELS(25600),.MODE(1)) pixels1(.clk,.rst_n,
  .s_valid(cv[1]),.s_ready(cr[1]),.s_quant(cq[1]),.s_activated(ca[1]),.s_mask(cmask[1]),.s_tag(ctag[1]),
  .m_valid(pv[1]),.m_ready(pr[1]),.m_quant(pq[1]),.m_activated(pa[1]),.m_tag(ptag[1]),.m_last(plast[1]),.protocol_error(pe[1]),.done(pdone[1]),.read_watermark(retire_before[1]));
 wire shared_error,compute_idle;wire[63:0]overlap,capture_wait,op0_feed,op1_feed,op0_feed_op1_retire,op1_feed_op0_retire;
 p125_shared_compute shared(.clk,.rst_n,
  .sa_cmdValid(sa_cmdValid),
  .sa_cmdReady(sa_cmdReady),
  .sa_cmdLegal(sa_cmdLegal),
  .sa_cmdTag(sa_cmdTag),
  .sa_cmdMode(sa_cmdMode),
  .sa_cmdM(sa_cmdM),
  .sa_cmdN(sa_cmdN),
  .sa_cmdK(sa_cmdK),
  .sa_cmdAccumulate(sa_cmdAccumulate),
  .sa_cmdDefer(sa_cmdDefer),
  .sa_inValid(sa_inValid),
  .sa_inReady(sa_inReady),
  .sa_a(sa_a),
  .sa_b(sa_b),
  .sa_outValid(sa_outValid),
  .sa_outReady(sa_outReady),
  .sa_outData(sa_outData),
  .sa_outMask(sa_outMask),
  .sa_outTag(sa_outTag),
  .sa_outIndex(sa_outIndex),
  .sa_outMode(sa_outMode),
  .protocol_error(shared_error),.useful_products,.overlap_cycles(overlap),.capture_wait,.products,.idle(compute_idle),
  .op0_feed,.op1_feed,.op0_feed_op1_retire,.op1_feed_op0_retire);
 logic[63:0]op0_feed_op1_load,op1_feed_op0_load,elapsed;
 logic[63:0]first_op0_feed,first_op1_feed,final_op0_retire;
 always_ff@(posedge clk)begin
  if(!rst_n)begin op0_feed_op1_load<=0;op1_feed_op0_load<=0;elapsed<=0;first_op0_feed<=0;first_op1_feed<=0;final_op0_retire<=0;end
  else begin
   elapsed<=elapsed+1;
   if(sa_inValid[0]&&sa_inReady[0])begin if(first_op0_feed==0)first_op0_feed<=elapsed;if(wv[1]&&wr[1])op0_feed_op1_load<=op0_feed_op1_load+1;end
   if(sa_inValid[1]&&sa_inReady[1])begin if(first_op1_feed==0)first_op1_feed<=elapsed;if(wv[0]&&wr[0])op1_feed_op0_load<=op1_feed_op0_load+1;end
   if(cv[0]&&cr[0])final_op0_retire<=elapsed;
  end
 end
 wire[3:0]mv,mr,mflush,mlast,merr;wire[3:0][255:0]mdata;wire[3:0][31:0]maddr;
 for(genvar b=0;b<2;b++)begin:preprocess_mirror
  p125_rgb_mirror_packets #(.TILED(b),.BASE(b==0?32'h12400000:32'h10400000)) packer(
   .clk,.rst_n,.epoch(8'd19),.s_valid(iv[b+1]),.s_ready(ir[b+1]),.s_rgb(b==0?irgb:ifeature[23:0]),.s_tag(itag),.s_last(ilast),
   .m_valid(mv[b]),.m_ready(mr[b]),.m_data(mdata[b]),.m_addr(maddr[b]),.m_flush(mflush[b]),.m_last(mlast[b]),.protocol_error(merr[b]),.accepted_pixels(),.released_stripes());
 end
 p125_feature_mirror_packets #(.H(320),.W(320),.G(1),.ACT_BASE(32'h11140000),.QUANT_BASE(32'h17000000)) output0(
  .clk,.rst_n,.s_valid(fork_valid[1]),.s_ready(fork_ready[1]),.s_quant(fork_data[255:128]),.s_activated(fork_data[127:0]),.s_tag(fork_data[319:256]),.s_last(fork_data[320]),
  .m_valid(mv[2]),.m_ready(mr[2]),.m_data(mdata[2]),.m_addr(maddr[2]),.m_flush(mflush[2]),.m_last(mlast[2]),.protocol_error(merr[2]),.done());
 p125_feature_mirror_packets #(.H(160),.W(160),.G(2),.ACT_BASE(32'h112d0000),.QUANT_BASE(32'h17190000)) output1(
  .clk,.rst_n,.s_valid(pv[1]),.s_ready(pr[1]),.s_quant(pq[1]),.s_activated(pa[1]),.s_tag(ptag[1]),.s_last(plast[1]),
  .m_valid(mv[3]),.m_ready(mr[3]),.m_data(mdata[3]),.m_addr(maddr[3]),.m_flush(mflush[3]),.m_last(mlast[3]),.protocol_error(merr[3]),.done());
 wire merged_valid,merged_ready,merged_fence,merged_flush;wire[1:0]merged_owner;wire[255:0]merged_data;wire[31:0]merged_addr;
 p125_packet_merge merge(.clk,.rst_n,.s_valid(mv),.s_ready(mr),.s_data(mdata),.s_addr(maddr),.s_flush(mflush),.s_last(mlast),
  .m_valid(merged_valid),.m_ready(merged_ready),.m_data(merged_data),.m_addr(merged_addr),.m_flush(merged_flush),.m_fence(merged_fence),.m_owner(merged_owner));
 wire copy_valid,copy_ready,copy_fence,copy_flush,copy_error;wire[255:0]copy_data;wire[31:0]copy_addr,copy_bytes;
 logic copy_start;
 p125_quant_copy copy(.clk,.rst_n,.ui_clk,.ui_rst_n,.start(copy_start),.m_valid(copy_valid),.m_ready(copy_ready),.m_data(copy_data),.m_addr(copy_addr),
  .m_fence(copy_fence),.m_flush(copy_flush),.protocol_error(copy_error),.source_bytes(copy_bytes),
  .nr_req(rreq[2]),.nr_grant(rgrant[2]),.nr_addr(raddr[2]),.nr_beats(rbeats[2]),.nr_data(rdata[2]),.nr_valid(rvalid[2]),.nr_done(rdone[2]),.nr_error(rerror[2]));
 wire writer_ready,ack_valid,ack_error,writer_error;wire[7:0]ack_epoch;
 wire[31:0]mirror_packets,mirror_bursts,mirror_retired,mirror_overlap,mirror_credit,mirror_fences;
 assign merged_ready=!copy_start&&writer_ready;assign copy_ready=copy_start&&writer_ready;
 p125_mirror_writeback writer(.clk,.rst_n,.ui_clk,.ui_rst_n,
  .s_valid(copy_start?copy_valid:merged_valid),.s_ready(writer_ready),.s_fence(copy_start?copy_fence:merged_fence),.s_flush(copy_start?copy_flush:merged_flush),
  .s_epoch(copy_start?8'd20:8'd19),.s_owner(copy_start?2'd3:merged_owner),.s_addr(copy_start?copy_addr:merged_addr),.s_data(copy_start?copy_data:merged_data),.s_strb(32'hffffffff),
  .m_valid(ack_valid),.m_ready(1'b1),.m_epoch(ack_epoch),.m_error(ack_error),
  .nw_req,.nw_grant,.nw_addr,.nw_beats,.nw_data,.nw_strb,.nw_take,.nw_done,.nw_error,.nw_pending_b,
  .protocol_error(writer_error),.ui_packets(mirror_packets),.ui_bursts(mirror_bursts),.ui_retired_packets(mirror_retired),.ui_fences(mirror_fences),
  .ui_fill_drain_overlap(mirror_overlap),.ui_credit_wait(mirror_credit));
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
endmodule
