// Candidate replacement only. Original MMIO/CDC/native DDR interfaces retained.
module p125_graph74_cpu_endpoint(
 input wire clk,rst_n,npu_clk,npu_rst_n,
 input wire wr_valid_i,output wire wr_ready_o,input wire[11:0]wr_addr_i,
 input wire[31:0]wr_data_i,output wire wr_rsp_valid_o,input wire wr_rsp_ready_i,
 input wire rd_valid_i,output wire rd_ready_o,input wire[11:0]rd_addr_i,
 output wire rd_rsp_valid_o,input wire rd_rsp_ready_i,output wire[31:0]rd_data_o,
 output wire irq_o,
 output wire nw_req_o,input wire nw_grant_i,output wire[31:0]nw_addr_o,
 output wire[15:0]nw_beats_o,output wire[255:0]nw_data_o,
 output wire[31:0]nw_strb_o,input wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i,
 output wire nr_req_o,input wire nr_grant_i,output wire[31:0]nr_addr_o,
 output wire[15:0]nr_beats_o,input wire[255:0]nr_data_i,
 input wire nr_valid_i,nr_done_i,nr_error_i,
 output reg op0_visible,op1_visible,output wire protocol_error,
 output wire[63:0]useful_products,output wire[10:0]products,
 output wire obs_valid,output wire[6:0]obs_op,output wire[4:0]obs_group,
 output wire[31:0]obs_pixel,output wire[511:0]obs_raw,
 output wire[127:0]obs_quant,obs_activated
);
 wire n_wr_en,n_rd_en;wire[11:0]n_wr_addr,n_rd_addr;wire[31:0]n_wr_data;reg[31:0]n_rd_data;
 npu_mmio_cdc control_cdc(.clk(clk),.rst_n(rst_n),.npu_clk(npu_clk),.npu_rst_n(npu_rst_n),
  .wr_valid_i(wr_valid_i),.wr_ready_o(wr_ready_o),.wr_addr_i(wr_addr_i),.wr_data_i(wr_data_i),.wr_rsp_valid_o(wr_rsp_valid_o),.wr_rsp_ready_i(wr_rsp_ready_i),
  .rd_valid_i(rd_valid_i),.rd_ready_o(rd_ready_o),.rd_addr_i(rd_addr_i),.rd_rsp_valid_o(rd_rsp_valid_o),.rd_rsp_ready_i(rd_rsp_ready_i),.rd_data_o(rd_data_o),
  .n_wr_en_o(n_wr_en),.n_wr_addr_o(n_wr_addr),.n_wr_data_o(n_wr_data),.n_rd_en_o(n_rd_en),.n_rd_addr_o(n_rd_addr),.n_rd_data_i(n_rd_data));
 reg started,control_error,gvisible,active,launch,prefix0_issued,prefix1_pending,prefix1_done;
 reg[6:0]launch_op,submit_op,gop;reg[31:0]cycles,start_cycle,finish_cycle;reg finish_seen;
 reg[63:0]p0_products,p1_products,gproducts;reg[10:0]peak;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg[1:0]ui_go;
 always@(posedge clk or negedge rst_n)if(!rst_n)ui_go<=0;else ui_go<={ui_go[0],started};
 wire run_n=npu_rst_n&&started,run_ui=rst_n&&ui_go[1];
 wire pre_done,pre_error,k_ready,k_done,k_error;wire[3:0]k_code;wire[63:0]k_products;
 wire post_done,post_ready,post_busy;wire[31:0]post_cfg_data;
 wire writer_error,bridge_error;
 wire[5:0]tr_cmd,tr_cmd_ready,tr_wide,tr_quad,tr_valid,tr_take,tr_last,tr_error;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg[1:0]writer_error_sync;
 always@(posedge npu_clk)if(!run_n)writer_error_sync<=0;else writer_error_sync<={writer_error_sync[0],writer_error};
 assign protocol_error=control_error||pre_error||k_error||writer_error_sync[1]||bridge_error||(|tr_error);
 wire submit_ready=run_n&&pre_done&&op1_visible&&!gvisible&&!active&&!launch&&k_ready&&!protocol_error;
 wire n_irq=op0_visible||op1_visible||gvisible||protocol_error;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg irq_meta,irq_sync;
 always@(posedge clk or negedge rst_n)if(!rst_n)begin irq_meta<=0;irq_sync<=0;end else begin irq_meta<=n_irq;irq_sync<=irq_meta;end
 assign irq_o=irq_sync;
 always@*begin
  case(n_rd_addr)
   12'h000:n_rd_data=32'h50313701;
   12'h004:n_rd_data={25'd0,submit_ready,gvisible,finish_seen,protocol_error,op1_visible,op0_visible,started};
   12'h00c:n_rd_data=cycles;12'h010:n_rd_data=start_cycle;12'h014:n_rd_data=finish_cycle;
   12'h018:n_rd_data=p0_products[31:0];12'h01c:n_rd_data=p1_products[31:0];12'h020:n_rd_data={21'd0,peak};
   12'h024:n_rd_data=useful_products[31:0];12'h028:n_rd_data=useful_products[63:32];12'h030:n_rd_data={25'd0,gop};
   12'h034:n_rd_data=gproducts[31:0];12'h038:n_rd_data=gproducts[63:32];
   12'h040:n_rd_data=256;
   default:n_rd_data=n_rd_addr[11:8]==6?post_cfg_data:0;
  endcase
 end
 always@(posedge npu_clk)begin
  if(!npu_rst_n)begin
   started<=0;control_error<=0;gvisible<=0;active<=0;launch<=0;prefix0_issued<=0;prefix1_pending<=0;prefix1_done<=0;
   launch_op<=0;submit_op<=0;gop<=0;cycles<=0;start_cycle<=0;finish_cycle<=0;finish_seen<=0;
   p0_products<=0;p1_products<=0;gproducts<=0;peak<=0;op0_visible<=0;op1_visible<=0;
  end else begin
   cycles<=cycles+1;launch<=0;
   if(products>peak)peak<=products;
   if(post_done&&!finish_seen)begin finish_seen<=1;finish_cycle<=cycles;end
   if(run_n&&pre_done&&!prefix0_issued&&k_ready&&!protocol_error)begin launch<=1;launch_op<=0;prefix0_issued<=1;active<=1;end
   if(prefix1_pending&&k_ready&&!active&&!launch&&!protocol_error)begin launch<=1;launch_op<=1;prefix1_pending<=0;active<=1;end
   if(k_done)begin
    active<=0;
    if(launch_op==0)begin p0_products<=k_products;prefix1_pending<=1;end
    else if(launch_op==1)begin p1_products<=k_products;prefix1_done<=1;op0_visible<=1;end
    else begin gop<=launch_op;gproducts<=k_products;gvisible<=1;end
   end
   if(n_wr_en)case(n_wr_addr)
    12'h008:case(n_wr_data)
     1:if(started)control_error<=1;else begin started<=1;start_cycle<=cycles;end
     2:if(!op0_visible||!prefix1_done||op1_visible)control_error<=1;else begin op0_visible<=0;op1_visible<=1;end
     4:if(!submit_ready||submit_op<2||submit_op>=74)control_error<=1;else begin launch<=1;launch_op<=submit_op;active<=1;end
     8:if(!gvisible)control_error<=1;else gvisible<=0;
     default:control_error<=1;
    endcase
    12'h02c:submit_op<=n_wr_data[6:0];
    12'h0e0,12'h0e4,12'h0e8,12'h0ec,12'h0f0,12'h0f4:begin end
    default:if(n_wr_addr[11:8]!=6)control_error<=1;
   endcase
  end
 end
 wire[5:0][31:0]tr_addr,tr_keep;wire[5:0][15:0]tr_bytes;wire[5:0][2:0]tr_blocks;wire[5:0][255:0]tr_data;
 for(genvar unused=2;unused<5;unused=unused+1)begin:unused_reader
  assign tr_cmd[unused]=0;assign tr_addr[unused]=0;assign tr_bytes[unused]=0;assign tr_blocks[unused]=1;
  assign tr_wide[unused]=0;assign tr_quad[unused]=0;assign tr_take[unused]=0;
 end
 p125_unified_tagged_read_engine shared_reads(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),
  .s_cmd(tr_cmd),.s_cmd_ready(tr_cmd_ready),.s_addr(tr_addr),.s_bytes(tr_bytes),.s_blocks(tr_blocks),.s_wide(tr_wide),.s_quad(tr_quad),
  .s_valid(tr_valid),.s_ready(tr_take),.s_data(tr_data),.s_keep(tr_keep),.s_last(tr_last),.s_error(tr_error),
  .nr_req(nr_req_o),.nr_grant(nr_grant_i),.nr_addr(nr_addr_o),.nr_beats(nr_beats_o),.nr_data(nr_data_i),.nr_valid(nr_valid_i),.nr_done(nr_done_i),.nr_error(nr_error_i));
 wire kr_cmd,kr_ready,kw_cmd,kw_cmd_ready,kw_valid,kw_ready,kw_last,kb_valid,kb_error,kb_ready;
 wire[31:0]kr_addr,kw_addr;wire[8:0]kr_words,kw_words;wire[127:0]kw_data;
 assign tr_cmd[0]=kr_cmd;assign kr_ready=tr_cmd_ready[0];assign tr_addr[0]=kr_addr;
 assign tr_bytes[0]={3'd0,kr_words,4'd0};assign tr_blocks[0]=1;assign tr_wide[0]=1;assign tr_quad[0]=0;
 vision_graph_kernel kernel(.clock(npu_clk),.reset(!run_n),.cmd_valid(launch),.cmd_op(launch_op),.cmd_ready(k_ready),.done(k_done),.error(k_error),.error_code(k_code),
  .rd_cmd(kr_cmd),.rd_cmd_ready(kr_ready),.rd_addr(kr_addr),.rd_words(kr_words),.rd_valid(tr_valid[0]),.rd_ready(tr_take[0]),.rd_data(tr_data[0][127:0]),.rd_last(tr_last[0]),.rd_error(tr_error[0]||(tr_valid[0]&&tr_keep[0][15:0]!=16'hffff)),
  .wr_cmd(kw_cmd),.wr_cmd_ready(kw_cmd_ready),.wr_addr(kw_addr),.wr_words(kw_words),.wr_valid(kw_valid),.wr_ready(kw_ready),.wr_data(kw_data),.wr_last(kw_last),
  .wr_rsp_valid(kb_valid),.wr_rsp_error(kb_error),.wr_rsp_ready(kb_ready),
  .obs_valid(obs_valid),.obs_op(obs_op),.obs_group(obs_group),.obs_pixel(obs_pixel),.obs_raw(obs_raw),.obs_quant(obs_quant),.obs_activated(obs_activated),.products(products),.op_products(k_products),.useful_products(useful_products));
 wire bp_valid,bp_ready,bp_fence,bp_flush,ba_ready;wire[7:0]bp_epoch;wire[1:0]bp_owner;
 wire[31:0]bp_addr,bp_strb;wire[255:0]bp_data;
 wire ack_valid,ack_error,ack_ready;wire[7:0]ack_epoch;
 vision_write_bridge bridge(.clock(npu_clk),.reset(!run_n),.wr_cmd(kw_cmd),.wr_cmd_ready(kw_cmd_ready),.wr_addr(kw_addr),.wr_words(kw_words),
  .wr_valid(kw_valid),.wr_ready(kw_ready),.wr_data(kw_data),.wr_last(kw_last),.wr_rsp_valid(kb_valid),.wr_rsp_error(kb_error),.wr_rsp_ready(kb_ready),
  .p_valid(bp_valid),.p_ready(bp_ready),.p_fence(bp_fence),.p_flush(bp_flush),.p_epoch(bp_epoch),.p_owner(bp_owner),.p_addr(bp_addr),.p_data(bp_data),.p_strb(bp_strb),
  .ack_valid(ack_valid&&pre_done),.ack_error(ack_error),.ack_epoch(ack_epoch),.ack_ready(ba_ready),.protocol_error(bridge_error));
 wire camera_valid,camera_ready,camera_last,camera_error,camera_done;wire[47:0]camera_pair;
 wire[2:0]iv,ir;wire[127:0]ifeature;wire[23:0]irgb;wire[63:0]itag;wire ilast,ingress_done,ingress_error;
 wire pre_run=run_n&&!pre_done;
 p125_camera_reader camera(.tr_cmd(tr_cmd[1]),.tr_cmd_ready(tr_cmd_ready[1]),.tr_addr(tr_addr[1]),.tr_bytes(tr_bytes[1]),.tr_blocks(tr_blocks[1]),.tr_wide(tr_wide[1]),.tr_quad(tr_quad[1]),
  .tr_valid(tr_valid[1]),.tr_take(tr_take[1]),.tr_data(tr_data[1]),.tr_keep(tr_keep[1]),.tr_last(tr_last[1]),.tr_error(tr_error[1]),
  .clk(npu_clk),.rst_n(pre_run),.ui_clk(clk),.ui_rst_n(run_ui),.m_valid(camera_valid),.m_ready(camera_ready),.m_pair(camera_pair),.m_last(camera_last),.protocol_error(camera_error),.done(camera_done),.source_bytes(),.source_pairs(),
  .nr_req(),.nr_grant(1'b0),.nr_addr(),.nr_beats(),.nr_data(256'd0),.nr_valid(1'b0),.nr_done(1'b0),.nr_error(1'b0));
 p125_frozen_ingress ingress(.clk(npu_clk),.rst_n(pre_run),.epoch(8'd19),.s_valid(camera_valid),.s_ready(camera_ready),.s_pair(camera_pair),.s_last(camera_last),
  .m_valid(iv),.m_ready(ir),.m_feature(ifeature),.m_rgb(irgb),.m_tag(itag),.m_resize_addr(),.m_tile_addr(),.m_last(ilast),.data_done(ingress_done),.protocol_error(ingress_error),.source_pairs(),.resize_bytes(),.tile_bytes());
 assign ir[0]=1;
 wire[1:0]pv,pr,pflush,plast,pmidle,pmerror;wire[1:0][255:0]pdata;wire[1:0][31:0]paddr;
 for(genvar b=0;b<2;b=b+1)begin:pre_mirror
  p125_rgb_mirror_packets #(.TILED(b),.BASE(b==0?32'h12400000:32'h10400000)) mirror(
   .memory_we(),.memory_re(),.memory_wa(),.memory_ra(),.memory_wd(),.memory_rd(48'd0),.memory_idle(pmidle[b]),
   .clk(npu_clk),.rst_n(pre_run),.epoch(8'd19),.s_valid(iv[b+1]),.s_ready(ir[b+1]),.s_rgb(b==0?irgb:ifeature[23:0]),.s_tag(itag),.s_last(ilast),
   .m_valid(pv[b]),.m_ready(pr[b]),.m_data(pdata[b]),.m_addr(paddr[b]),.m_flush(pflush[b]),.m_last(plast[b]),.protocol_error(pmerror[b]),.accepted_pixels(),.released_stripes());
 end
 reg[1:0]pre_state;reg pre_selected,pre_owner;reg pre_failed;
 assign pre_done=pre_state==3;
 assign pre_error=pre_failed;
 wire sp_valid,sp_ready,sp_fence,sp_flush;wire[7:0]sp_epoch;wire[1:0]sp_owner;
 wire[31:0]sp_addr,sp_strb;wire[255:0]sp_data;
 assign sp_valid=pre_done?bp_valid:pre_state==1||(pre_state==0&&pre_selected&&pv[pre_owner]);
 assign sp_fence=pre_done?bp_fence:pre_state==1;
 assign sp_flush=pre_done?bp_flush:pflush[pre_owner];assign sp_epoch=pre_done?bp_epoch:8'd19;
 assign sp_owner=pre_done?bp_owner:(pre_owner?2'd2:2'd1);
 assign sp_addr=pre_done?bp_addr:paddr[pre_owner];assign sp_data=pre_done?bp_data:pdata[pre_owner];assign sp_strb=pre_done?bp_strb:32'hffffffff;
 assign bp_ready=pre_done&&sp_ready;
 for(genvar b=0;b<2;b=b+1)assign pr[b]=!pre_done&&pre_state==0&&pre_selected&&pre_owner==b&&sp_ready;
 assign ack_ready=pre_done?ba_ready:pre_state==2;
 always@(posedge npu_clk)begin
  if(!run_n)begin pre_state<=0;pre_selected<=0;pre_owner<=0;pre_failed<=0;end
  else begin
   if(camera_error||ingress_error||(|pmerror))pre_failed<=1;
   case(pre_state)
    0:begin
     if(pre_selected&&pv[pre_owner]&&sp_ready)pre_selected<=0;
     else if(!pre_selected&&(|pv))begin pre_selected<=1;pre_owner<=!pv[0];end
     if(camera_done&&ingress_done&&(&pmidle)&&!pre_selected)pre_state<=1;
    end
    1:if(sp_ready)pre_state<=2;
    2:if(ack_valid)begin if(ack_error||ack_epoch!=19)pre_failed<=1;else pre_state<=3;end
    default:begin end
   endcase
  end
 end
 p125_mirror_writeback writer(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),
  .s_valid(sp_valid),.s_ready(sp_ready),.s_fence(sp_fence),.s_flush(sp_flush),.s_epoch(sp_epoch),.s_owner(sp_owner),.s_addr(sp_addr),.s_data(sp_data),.s_strb(sp_strb),
  .m_valid(ack_valid),.m_ready(ack_ready),.m_epoch(ack_epoch),.m_error(ack_error),
  .nw_req(nw_req_o),.nw_grant(nw_grant_i),.nw_addr(nw_addr_o),.nw_beats(nw_beats_o),.nw_data(nw_data_o),.nw_strb(nw_strb_o),
  .nw_take(nw_take_i),.nw_done(nw_done_i),.nw_error(nw_error_i),.nw_pending_b(nw_pending_b_i),.protocol_error(writer_error),
  .ui_packets(),.ui_bursts(),.ui_retired_packets(),.ui_fences(),.ui_fill_drain_overlap(),.ui_credit_wait());
 reg[2:0]head_box,head_cls;wire[2:0]head_ready=head_box&head_cls;
 always@(posedge npu_clk)if(!run_n)begin head_box<=0;head_cls<=0;end else if(k_done)case(launch_op)
  58:head_box[0]<=1;61:head_cls[0]<=1;64:head_box[1]<=1;67:head_cls[1]<=1;70:head_box[2]<=1;73:head_cls[2]<=1;default:begin end
 endcase
 wire post_rcmd,post_rready,post_rvalid,post_rtake,post_rlast;wire[31:0]post_raddr;wire[15:0]post_rbytes;reg post_half;
 assign tr_cmd[5]=post_rcmd;assign post_rready=tr_cmd_ready[5];assign tr_addr[5]=post_raddr;assign tr_bytes[5]=post_rbytes;
 assign tr_blocks[5]=1;assign tr_wide[5]=1;assign tr_quad[5]=0;
 assign post_rvalid=tr_valid[5];assign tr_take[5]=post_rtake&&post_half;assign post_rlast=tr_last[5]&&post_half;
 always@(posedge npu_clk)if(!run_n)post_half<=0;else if(post_rvalid&&post_rtake)post_half<=!post_half;
 npu_yolo_post_candidate post(.head_ready_i(head_ready),.clk(npu_clk),.rst_n(run_n),
  .cfg_wr_i(n_wr_en&&n_wr_addr[11:8]==6),.cfg_addr_i(n_wr_addr),.cfg_data_i(n_wr_data),.cfg_rd_addr_i(n_rd_addr),.cfg_rd_data_o(post_cfg_data),
  .cmd_valid_i(n_wr_en&&n_wr_addr==12'h600&&n_wr_data[0]),.cmd_ready_o(post_ready),.done_valid_o(post_done),.done_ready_i(n_wr_en&&n_wr_addr==12'h600&&n_wr_data[1]),.busy_o(post_busy),
  .rd_cmd_valid_o(post_rcmd),.rd_cmd_ready_i(post_rready),.rd_addr_o(post_raddr),.rd_bytes_o(post_rbytes),
  .rd_valid_i(post_rvalid),.rd_ready_o(post_rtake),.rd_data_i(post_half?tr_data[5][127:64]:tr_data[5][63:0]),
  .rd_keep_i(post_half?tr_keep[5][15:8]:tr_keep[5][7:0]),.rd_last_i(post_rlast),.rd_error_i(tr_error[5]));
endmodule
