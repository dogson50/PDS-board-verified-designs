`timescale 1ns/1ps
module p125_graph74_cpu_endpoint(
 input wire clk,rst_n,npu_clk,npu_rst_n,
 input wire wr_valid_i,output wire wr_ready_o,input wire [11:0] wr_addr_i,
 input wire [31:0] wr_data_i,output wire wr_rsp_valid_o,input wire wr_rsp_ready_i,
 input wire rd_valid_i,output wire rd_ready_o,input wire [11:0] rd_addr_i,
 output wire rd_rsp_valid_o,input wire rd_rsp_ready_i,output wire [31:0] rd_data_o,
 output wire irq_o,
 output wire nw_req_o,input wire nw_grant_i,output wire [31:0] nw_addr_o,
 output wire [15:0] nw_beats_o,output wire [255:0] nw_data_o,
 output wire [31:0] nw_strb_o,input wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i,
 output wire nr_req_o,input wire nr_grant_i,output wire [31:0] nr_addr_o,
 output wire [15:0] nr_beats_o,input wire [255:0] nr_data_i,
 input wire nr_valid_i,nr_done_i,nr_error_i,
 output wire op0_visible,op1_visible,protocol_error,output wire[63:0]useful_products,output wire[10:0]products
);
 wire n_wr_en,n_rd_en;wire [11:0] n_wr_addr,n_rd_addr;
 wire [31:0] n_wr_data;reg[31:0] n_rd_data;
 npu_mmio_cdc u_ctrl(
 .clk(clk),.rst_n(rst_n),.npu_clk(npu_clk),.npu_rst_n(npu_rst_n),
 .wr_valid_i(wr_valid_i),.wr_ready_o(wr_ready_o),.wr_addr_i(wr_addr_i),.wr_data_i(wr_data_i),
 .wr_rsp_valid_o(wr_rsp_valid_o),.wr_rsp_ready_i(wr_rsp_ready_i),
 .rd_valid_i(rd_valid_i),.rd_ready_o(rd_ready_o),.rd_addr_i(rd_addr_i),.rd_data_o(rd_data_o),
 .rd_rsp_valid_o(rd_rsp_valid_o),.rd_rsp_ready_i(rd_rsp_ready_i),
 .n_wr_en_o(n_wr_en),.n_wr_addr_o(n_wr_addr),.n_wr_data_o(n_wr_data),
 .n_rd_en_o(n_rd_en),.n_rd_addr_o(n_rd_addr),.n_rd_data_i(n_rd_data));
 wire n_irq;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg irq_meta,irq_sync;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin irq_meta<=0;irq_sync<=0;end
  else begin irq_meta<=n_irq;irq_sync<=irq_meta;end
 end
 assign irq_o=irq_sync;


 reg started,ack0,submit,gack,control_error;reg[6:0]submit_op;
 reg[31:0]cycles,report_o,phase0_o,phase1_o,phase2_o,phase3_o,phase4_o,start_cycle,finish_cycle;
 reg finish_seen;reg[10:0]peak;
 wire engine_error,gvisible,submit_ready;wire[6:0]gop;
 wire[63:0]p0_products,p1_products,gproducts;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)reg[1:0]ui_go,npu_go;
 always@(posedge clk or negedge rst_n)begin if(!rst_n)ui_go<=0;else ui_go<={ui_go[0],started};end
 always@(posedge npu_clk or negedge npu_rst_n)begin if(!npu_rst_n)npu_go<=0;else npu_go<={npu_go[0],started};end
 wire run_n=npu_rst_n&&npu_go[1],run_ui=rst_n&&ui_go[1];
 assign protocol_error=control_error||engine_error||post_dma_error;
 assign n_irq=op0_visible||op1_visible||gvisible||protocol_error;
 always@*begin
  case(n_rd_addr)
   12'h000:n_rd_data=32'h50313700;
   12'h004:n_rd_data={25'd0,submit_ready,gvisible,finish_seen,protocol_error,op1_visible,op0_visible,started};
   12'h00c:n_rd_data=cycles;
   12'h010:n_rd_data=start_cycle;
   12'h014:n_rd_data=finish_cycle;
   12'h018:n_rd_data=p0_products[31:0];
   12'h01c:n_rd_data=p1_products[31:0];
   12'h020:n_rd_data={21'd0,peak};
   12'h024:n_rd_data=useful_products[31:0];
   12'h028:n_rd_data=useful_products[63:32];
   12'h030:n_rd_data={25'd0,gop};
   12'h034:n_rd_data=gproducts[31:0];
   12'h038:n_rd_data=gproducts[63:32];
   default:n_rd_data=n_rd_addr[11:8]==4'h6 ? post_cfg_data:32'd0;
  endcase
 end
 always@(posedge npu_clk)begin
  if(!npu_rst_n)begin
   started<=0;ack0<=0;submit<=0;gack<=0;submit_op<=0;control_error<=0;cycles<=0;peak<=0;
   report_o<=0;phase0_o<=0;phase1_o<=0;phase2_o<=0;phase3_o<=0;phase4_o<=0;start_cycle<=0;finish_cycle<=0;finish_seen<=0;
  end else begin
   cycles<=cycles+1;ack0<=0;submit<=0;gack<=0;
   if(products>peak)peak<=products;
   if(post_done&&!finish_seen)begin finish_cycle<=cycles;finish_seen<=1;end
   if(n_wr_en)case(n_wr_addr)
    12'h008:begin
     if(n_wr_data==1)begin if(started)control_error<=1;else begin started<=1;start_cycle<=cycles;end end
     else if(n_wr_data==2)begin if(!op0_visible||op1_visible)control_error<=1;else ack0<=1;end
     else if(n_wr_data==4)begin if(!submit_ready)control_error<=1;else submit<=1;end
     else if(n_wr_data==8)begin if(!gvisible)control_error<=1;else gack<=1;end
     else control_error<=1;
    end
    12'h02c:submit_op<=n_wr_data[6:0];
    12'h0e0:phase0_o<=n_wr_data;
    12'h0e4:phase1_o<=n_wr_data;
    12'h0e8:phase2_o<=n_wr_data;
    12'h0ec:phase3_o<=n_wr_data;
    12'h0f0:report_o<=n_wr_data;
    12'h0f4:phase4_o<=n_wr_data;
    default:if(n_wr_addr[11:8]!=4'h6)control_error<=1;
   endcase
  end
 end

 wire[5:0]tr_cmd;
 wire[5:0]tr_cmd_ready;
 wire[5:0][31:0]tr_addr;
 wire[5:0][15:0]tr_bytes;
 wire[5:0][2:0]tr_blocks;
 wire[5:0]tr_wide;
 wire[5:0]tr_quad;
 wire[5:0]tr_valid;
 wire[5:0]tr_take;
 wire[5:0][255:0]tr_data;
 wire[5:0][31:0]tr_keep;
 wire[5:0]tr_last;
 wire[5:0]tr_error;
 wire[1:0]post_native_req,post_native_grant,post_native_valid,post_native_done,post_native_error;
 wire[1:0][31:0]post_native_addr;wire[1:0][15:0]post_native_beats;wire[1:0][255:0]post_native_data;
 wire[31:0]post_cfg_data;wire post_cmd_ready,post_done,post_busy,post_dma_error;
 wire post_rcmd,post_rready,post_rvalid,post_rtake,post_rlast;
 wire[31:0]post_raddr;wire[15:0]post_rbytes,post_rkeep;wire[127:0]post_rdata;
 // Bits become ready only from the existing general-visible completion,
 // whose job_done follows the real writer B/Fence ACK. Merely producing the
 // last feature word never publishes a head. Metadata shares the NPU clock.
 reg[2:0]post_box_fenced,post_class_fenced;
 wire[2:0]post_head_ready=post_box_fenced&post_class_fenced;
 always@(posedge npu_clk)begin
  if(!run_n)begin post_box_fenced<=0;post_class_fenced<=0;end
  else if(gvisible)case(gop)
   7'd58:post_box_fenced[0]<=1;
   7'd61:post_class_fenced[0]<=1;
   7'd64:post_box_fenced[1]<=1;
   7'd67:post_class_fenced[1]<=1;
   7'd70:post_box_fenced[2]<=1;
   7'd73:post_class_fenced[2]<=1;
   default:begin end
  endcase
 end
 logic post_half;
 always_ff@(posedge npu_clk)begin
  if(!run_n)post_half<=0;
  else if(post_rvalid&&post_rtake)post_half<=!post_half;
 end
 wire post_native_take=post_rtake&&post_half;
 npu_yolo_post_candidate post(.head_ready_i(post_head_ready),.clk(npu_clk),.rst_n(run_n),
  .cfg_wr_i(n_wr_en&&n_wr_addr[11:8]==4'h6),.cfg_addr_i(n_wr_addr),.cfg_data_i(n_wr_data),
  .cfg_rd_addr_i(n_rd_addr),.cfg_rd_data_o(post_cfg_data),
  .cmd_valid_i(n_wr_en&&n_wr_addr==12'h600&&n_wr_data[0]),.cmd_ready_o(post_cmd_ready),
  .done_valid_o(post_done),.done_ready_i(n_wr_en&&n_wr_addr==12'h600&&n_wr_data[1]),.busy_o(post_busy),
  .rd_cmd_valid_o(post_rcmd),.rd_cmd_ready_i(post_rready),.rd_addr_o(post_raddr),.rd_bytes_o(post_rbytes),
  .rd_valid_i(post_rvalid),.rd_ready_o(post_rtake),.rd_data_i(post_half?post_rdata[127:64]:post_rdata[63:0]),
  .rd_keep_i(post_half?post_rkeep[15:8]:post_rkeep[7:0]),.rd_last_i(post_rlast&&post_half),.rd_error_i(post_dma_error));
 p125_dma_read128 post_reader(.tr_cmd(tr_cmd[5]),.tr_cmd_ready(tr_cmd_ready[5]),.tr_addr(tr_addr[5]),.tr_bytes(tr_bytes[5]),.tr_blocks(tr_blocks[5]),.tr_wide(tr_wide[5]),.tr_quad(tr_quad[5]),.tr_valid(tr_valid[5]),.tr_take(tr_take[5]),.tr_data(tr_data[5]),.tr_keep(tr_keep[5]),.tr_last(tr_last[5]),.tr_error(tr_error[5]),.rd_blocks(3'd1),.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),
  .rd_cmd(post_rcmd),.rd_cmd_ready(post_rready),.rd_addr(post_raddr),.rd_bytes(post_rbytes),
  .rd_valid(post_rvalid),.rd_ready(post_native_take),.rd_data(post_rdata),.rd_keep(post_rkeep),.rd_last(post_rlast),.rd_error(post_dma_error),
  .nr_req(post_native_req[1]),.nr_grant(post_native_grant[1]),.nr_addr(post_native_addr[1]),.nr_beats(post_native_beats[1]),
  .nr_data(post_native_data[1]),.nr_valid(post_native_valid[1]),.nr_done(post_native_done[1]),.nr_error(post_native_error[1]));

 assign post_native_grant=0;assign post_native_data=0;assign post_native_valid=0;assign post_native_done=0;assign post_native_error=0;
 p125_unified_tagged_read_engine shared_reads(.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),
  .s_cmd(tr_cmd),.s_cmd_ready(tr_cmd_ready),.s_addr(tr_addr),.s_bytes(tr_bytes),.s_blocks(tr_blocks),.s_wide(tr_wide),.s_quad(tr_quad),
  .s_valid(tr_valid),.s_ready(tr_take),.s_data(tr_data),.s_keep(tr_keep),.s_last(tr_last),.s_error(tr_error),
  .nr_req(nr_req_o),.nr_grant(nr_grant_i),.nr_addr(nr_addr_o),.nr_beats(nr_beats_o),.nr_data(nr_data_i),.nr_valid(nr_valid_i),.nr_done(nr_done_i),.nr_error(nr_error_i));

 p125_graph74_fabric engine(.tr_cmd(tr_cmd[4:0]),.tr_cmd_ready(tr_cmd_ready[4:0]),.tr_addr(tr_addr[4:0]),.tr_bytes(tr_bytes[4:0]),.tr_blocks(tr_blocks[4:0]),.tr_wide(tr_wide[4:0]),.tr_quad(tr_quad[4:0]),.tr_valid(tr_valid[4:0]),.tr_take(tr_take[4:0]),.tr_data(tr_data[4:0]),.tr_keep(tr_keep[4:0]),.tr_last(tr_last[4:0]),.tr_error(tr_error[4:0]),.clk(npu_clk),.rst_n(run_n),.ui_clk(clk),.ui_rst_n(run_ui),.op0_ack(ack0),
  .submit_valid(submit),.submit_op,.submit_ready,.general_ack(gack),.general_visible(gvisible),.general_op(gop),.general_products(gproducts),
  .op0_visible,.op1_visible,.protocol_error(engine_error),.useful_products,.products,.op0_products(p0_products),.op1_products(p1_products),
  .nr_req(post_native_req[0]),.nr_grant(post_native_grant[0]),.nr_addr(post_native_addr[0]),.nr_beats(post_native_beats[0]),.nr_data(post_native_data[0]),.nr_valid(post_native_valid[0]),.nr_done(post_native_done[0]),.nr_error(post_native_error[0]),
  .nw_req(nw_req_o),.nw_grant(nw_grant_i),.nw_addr(nw_addr_o),.nw_beats(nw_beats_o),.nw_data(nw_data_o),.nw_strb(nw_strb_o),
  .nw_take(nw_take_i),.nw_done(nw_done_i),.nw_error(nw_error_i),.nw_pending_b(nw_pending_b_i));
endmodule
