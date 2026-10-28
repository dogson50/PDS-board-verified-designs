// Ordered publication of the speculative op1 quant mirror. Start only after
// the public op0 quant region has been fenced and acknowledged by the host.
// Read-back and rewrite are real shared-DDR traffic, included in elapsed time.
module p125_quant_copy #(
 parameter SRC=32'h07190000,DST=32'h17000000,BYTES=819200,CHUNK=32768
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

 input logic clk,rst_n,ui_clk,ui_rst_n,input logic start,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,output logic[31:0]m_addr,
 output logic m_fence,m_flush,output logic protocol_error,output logic[31:0]source_bytes,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,input logic nr_valid,nr_done,nr_error
);
 logic active,fence_sent;logic[31:0]offset;
 wire cr,rv,rr,rl,re,be; wire[255:0]rd;wire[31:0]keep;
 assign rr=rst_n&&(!m_valid||m_ready);
 p125_tagged_read_client #(.ALLOW_READ256(1),.ARRIVAL_FRONTIER(1)) reader(.tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,.tr_data,.tr_keep,.tr_last,.tr_error,.rd256_i(1'b1),.rd256_valid_o(rv),.rd256_ready_i(rr),.rd256_data_o(rd),.rd256_keep_o(keep),.rd_blocks_i(3'd1),.clk,.rst_n,.ui_clk,.ui_rst_n,.clear_error_i(1'b0),
  .rd_cmd_valid_i(rst_n&&start&&!active&&offset<BYTES&&!protocol_error&&!re&&!be),.rd_cmd_ready_o(cr),.rd_wide_i(1'b1),
  .rd_addr_i(SRC+offset),.rd_bytes_i(16'(CHUNK)),
  .rd_valid_o(),.rd_ready_i(1'b0),.rd_data_o(),.rd_keep_o(),.rd_last_o(rl),.rd_error_o(re),
  .rd128_valid_o(),.rd128_ready_i(1'b0),.rd128_data_o(),.rd128_keep_o(),
  .wr_compact_i(1'b0),.wr_wide_i(1'b0),.wr_cmd_valid_i(1'b0),.wr_cmd_ready_o(),.wr_addr_i(32'd0),.wr_bytes_i(16'd0),
  .wr_valid_i(1'b0),.wr_ready_o(),.wr_data_i(128'd0),.wr_keep_i(16'd0),.wr_last_i(1'b0),.wr_error_o(),.fenced_o(),.busy_o(),.bus_error_o(be),
  .bg_start_i(1'b0),.bg_addr_i(32'd0),.bg_words_i(32'd0),.bg_busy_o(),.rd_bytes_count_o(),.wr_bytes_count_o(),.pending_b_o(),
  .nw_req_o(),.nw_grant_i(1'b0),.nw_addr_o(),.nw_beats_o(),.nw_data_o(),.nw_strb_o(),.nw_take_i(1'b0),.nw_done_i(1'b0),.nw_error_i(1'b0),.nw_pending_b_i(1'b0),
  .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),.nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;fence_sent<=0;offset<=0;m_valid<=0;m_fence<=0;m_flush<=0;source_bytes<=0;protocol_error<=0;end
  else begin
   if(start&&!active&&offset<BYTES&&cr)active<=1;
   if(re||be)protocol_error<=1;
   if(m_valid&&m_ready)m_valid<=0;
   if(rv&&rr)begin
    if(keep!=32'hffffffff||rl!=(source_bytes%CHUNK==CHUNK-32))protocol_error<=1;
    source_bytes<=source_bytes+32;
    m_valid<=1;m_fence<=0;m_flush<=rl;m_addr<=DST+source_bytes;m_data<=rd;
    if(rl)begin active<=0;offset<=offset+CHUNK;end
   end
   if(source_bytes==BYTES&&!m_valid&&!fence_sent&&!protocol_error&&!re&&!be)begin m_valid<=1;m_fence<=1;m_flush<=0;fence_sent<=1;end
  end
 end
endmodule
