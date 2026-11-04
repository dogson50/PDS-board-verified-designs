// Reuse the frozen shared-DMA read client. Only selected even camera rows
// are fetched; every six bytes form an adjacent raw RGB pair. The frozen
// DMA supplies bounded read chunks/CDC and retains the shared DDR arbiter.
// Fixed workload ABI: 1280x720 RGB, 640 pairs from each of 360 even rows.
module p125_camera_reader #(
 parameter VIDEO_RGB565=0, CAMERA=32'h02800000
)(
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

 input wire[31:0]video_base_i,input wire video_valid_i,
 input logic clk,rst_n,ui_clk,ui_rst_n,
 output logic m_valid,input logic m_ready,output logic[47:0]m_pair,
 output logic m_last,output logic protocol_error,output logic done,
 output logic[31:0]source_bytes,source_pairs,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,
 input logic nr_valid,nr_done,nr_error
);
 generate if(VIDEO_RGB565)begin:g_live

 logic[8:0]row;logic in_row;
 wire cmdready,rv,rr,rl,re,buserror;
 wire[127:0]rd;wire[15:0]keep;
 p125_tagged_read_client reader(.tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,.tr_data,.tr_keep,.tr_last,.tr_error,.rd_blocks_i(3'd1),.clk,.rst_n,.ui_clk,.ui_rst_n,.clear_error_i(1'b0),
  .rd_cmd_valid_i(rst_n&&video_valid_i&&!in_row&&row<360),.rd_cmd_ready_o(cmdready),.rd_wide_i(1'b1),
  .rd_addr_i(video_base_i+32'(row)*5120),.rd_bytes_i(16'd2560),
  .rd_valid_o(),.rd_ready_i(1'b0),.rd_data_o(),.rd_keep_o(),.rd_last_o(rl),.rd_error_o(re),
  .rd128_valid_o(rv),.rd128_ready_i(rr),.rd128_data_o(rd),.rd128_keep_o(keep),
  .wr_compact_i(1'b0),.wr_wide_i(1'b0),.wr_cmd_valid_i(1'b0),.wr_cmd_ready_o(),
  .wr_addr_i(32'd0),.wr_bytes_i(16'd0),.wr_valid_i(1'b0),.wr_ready_o(),.wr_data_i(128'd0),
  .wr_keep_i(16'd0),.wr_last_i(1'b0),.wr_error_o(),.fenced_o(),.busy_o(),.bus_error_o(buserror),
  .bg_start_i(1'b0),.bg_addr_i(32'd0),.bg_words_i(32'd0),.bg_busy_o(),
  .rd_bytes_count_o(),.wr_bytes_count_o(),.pending_b_o(),
  .nw_req_o(),.nw_grant_i(1'b0),.nw_addr_o(),.nw_beats_o(),.nw_data_o(),.nw_strb_o(),
  .nw_take_i(1'b0),.nw_done_i(1'b0),.nw_error_i(1'b0),.nw_pending_b_i(1'b0),
  .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),
  .nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));

 p232_rgb565_pairs pixels(.clk,.rst_n,.s_valid(rv),.s_ready(rr),.s_data(rd),
  .m_valid,.m_ready,.m_pair);
 logic[7:0]row_beats;
 wire pop=m_valid&&m_ready;
 assign m_last=source_pairs==230399;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   row<=0;in_row<=0;row_beats<=0;protocol_error<=0;done<=0;
   source_bytes<=0;source_pairs<=0;
  end else begin
   if(!in_row&&row<360&&video_valid_i&&cmdready)begin in_row<=1;row_beats<=0;end
   if(buserror||re)protocol_error<=1;
   if(rv&&rr)begin
    if(keep!=16'hffff||rl!=(row_beats==159))protocol_error<=1;
    row_beats<=row_beats+1;source_bytes<=source_bytes+16;
    if(rl)begin row<=row+1;in_row<=0;end
   end
   if(pop)begin
    source_pairs<=source_pairs+1;
    if(m_last)begin
     done<=1;
     if(source_bytes!=921600)protocol_error<=1;
    end
   end
  end
 end

 end else begin:g_rgb24
 logic[8:0]row;logic in_row;
 wire cmdready,rv,rr,rl,re,buserror;
 wire[127:0]rd;wire[15:0]keep;
 p125_tagged_read_client reader(.tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,.tr_data,.tr_keep,.tr_last,.tr_error,.rd_blocks_i(3'd1),.clk,.rst_n,.ui_clk,.ui_rst_n,.clear_error_i(1'b0),
  .rd_cmd_valid_i(rst_n&&!in_row&&row<360),.rd_cmd_ready_o(cmdready),.rd_wide_i(1'b1),
  .rd_addr_i(CAMERA+32'(row)*7680),.rd_bytes_i(16'd3840),
  .rd_valid_o(),.rd_ready_i(1'b0),.rd_data_o(),.rd_keep_o(),.rd_last_o(rl),.rd_error_o(re),
  .rd128_valid_o(rv),.rd128_ready_i(rr),.rd128_data_o(rd),.rd128_keep_o(keep),
  .wr_compact_i(1'b0),.wr_wide_i(1'b0),.wr_cmd_valid_i(1'b0),.wr_cmd_ready_o(),
  .wr_addr_i(32'd0),.wr_bytes_i(16'd0),.wr_valid_i(1'b0),.wr_ready_o(),.wr_data_i(128'd0),
  .wr_keep_i(16'd0),.wr_last_i(1'b0),.wr_error_o(),.fenced_o(),.busy_o(),.bus_error_o(buserror),
  .bg_start_i(1'b0),.bg_addr_i(32'd0),.bg_words_i(32'd0),.bg_busy_o(),
  .rd_bytes_count_o(),.wr_bytes_count_o(),.pending_b_o(),
  .nw_req_o(),.nw_grant_i(1'b0),.nw_addr_o(),.nw_beats_o(),.nw_data_o(),.nw_strb_o(),
  .nw_take_i(1'b0),.nw_done_i(1'b0),.nw_error_i(1'b0),.nw_pending_b_i(1'b0),
  .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),
  .nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
 logic[175:0]reservoir;logic[4:0]bytes;
 logic[8:0]row_beats;
 wire pop=m_valid&&m_ready;
 wire[4:0]remaining=bytes-(pop?6:0);
 wire[175:0]after_pop=pop?reservoir>>48:reservoir;
 wire[175:0]insert_word=remaining==0?{48'd0,rd}:
   remaining==2?{32'd0,rd,16'd0}:{16'd0,rd,32'd0};
 assign rr=rst_n&&remaining<6&&!done;
 assign m_valid=rst_n&&bytes>=6&&!done;
 assign m_pair=reservoir[47:0]
`ifndef SYNTHESIS
 ^48'($test$plusargs("FAULT_DATA"))
`endif
 ;assign m_last=(source_pairs==230399)
`ifndef SYNTHESIS
 ^$test$plusargs("FAULT_CONTROL")
`endif
 ;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   row<=0;in_row<=0;reservoir<=0;bytes<=0;row_beats<=0;
   protocol_error<=0;done<=0;source_bytes<=0;source_pairs<=0;
  end else begin
   if(!in_row&&row<360&&cmdready)begin in_row<=1;row_beats<=0;end
   if(buserror||re)protocol_error<=1;
   if(pop)begin
    source_pairs<=source_pairs+1;
    if(m_last)begin done<=1;if(remaining!=0||source_bytes!=1382400)protocol_error<=1;end
   end
   if(rv&&rr)begin
    if(keep!=16'hffff||rl!=(row_beats==239))protocol_error<=1;
    row_beats<=row_beats+1;source_bytes<=source_bytes+16;
    reservoir<=after_pop|insert_word;bytes<=remaining+16;
    if(rl)begin row<=row+1;in_row<=0;end
   end else if(pop)begin reservoir<=after_pop;bytes<=remaining;end
  end
 end
`ifndef SYNTHESIS
 logic p221_initialized=0;
 integer p221_reads=0,p221_residue0=0,p221_residue2=0,p221_residue4=0;
 always_ff@(posedge clk)begin
  if(!rst_n)p221_initialized<=0;
  else begin
   if(bytes>20||bytes[0])$fatal(1,"P221_REACHABLE_BYTES");
   if(m_valid&&!p221_initialized)$fatal(1,"P221_READ_BEFORE_WRITE");
   if(m_valid)p221_reads++;
   if(rv&&rr)begin
    p221_initialized<=1;
    case(remaining)
     0:p221_residue0++;
     2:p221_residue2++;
     4:p221_residue4++;
     default:$fatal(1,"P221_INSERT_RESIDUE");
    endcase
   end
  end
 end
`endif

 end endgenerate
endmodule
