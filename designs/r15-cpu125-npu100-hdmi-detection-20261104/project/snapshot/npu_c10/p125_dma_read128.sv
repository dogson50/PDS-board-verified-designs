// Thin binding to the frozen shared DMA. There is no new AXI master.
module p125_dma_read128 #(parameter ALLOW_READ256=0)(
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

 input logic rd256,output logic[255:0]rd256_data,output logic[31:0]rd256_keep,
 input logic[2:0]rd_blocks,
 input logic clk,rst_n,ui_clk,ui_rst_n,
 input logic rd_cmd,output logic rd_cmd_ready,input logic[31:0]rd_addr,
 input logic[15:0]rd_bytes,output logic rd_valid,input logic rd_ready,
 output logic[127:0]rd_data,output logic[15:0]rd_keep,output logic rd_last,rd_error,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,
 input logic nr_valid,nr_done,nr_error
);
 wire read_error,bus_error;
 assign rd_error=read_error||bus_error;
 wire read128_valid,read256_valid;
 assign rd_valid=read128_valid||read256_valid;
 p125_tagged_read_client #(.ARRIVAL_FRONTIER(ALLOW_READ256),.ALLOW_READ256(ALLOW_READ256)) reader(.tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,.tr_data,.tr_keep,.tr_last,.tr_error,
 .rd256_i(rd256),.rd256_valid_o(read256_valid),.rd256_ready_i(rd_ready),
 .rd256_data_o(rd256_data),.rd256_keep_o(rd256_keep),.clk,.rst_n,.ui_clk,.ui_rst_n,.clear_error_i(1'b0),
  .rd_blocks_i(rd_blocks),.rd_cmd_valid_i(rd_cmd),.rd_cmd_ready_o(rd_cmd_ready),.rd_wide_i(1'b1),
  .rd_addr_i(rd_addr),.rd_bytes_i(rd_bytes),
  .rd_valid_o(),.rd_ready_i(1'b0),.rd_data_o(),.rd_keep_o(),.rd_last_o(rd_last),.rd_error_o(read_error),
  .rd128_valid_o(read128_valid),.rd128_ready_i(rd_ready),.rd128_data_o(rd_data),.rd128_keep_o(rd_keep),
  .wr_compact_i(1'b0),.wr_wide_i(1'b0),.wr_cmd_valid_i(1'b0),.wr_cmd_ready_o(),
  .wr_addr_i(32'd0),.wr_bytes_i(16'd0),.wr_valid_i(1'b0),.wr_ready_o(),.wr_data_i(128'd0),
  .wr_keep_i(16'd0),.wr_last_i(1'b0),.wr_error_o(),.fenced_o(),.busy_o(),.bus_error_o(bus_error),
  .bg_start_i(1'b0),.bg_addr_i(32'd0),.bg_words_i(32'd0),.bg_busy_o(),
  .rd_bytes_count_o(),.wr_bytes_count_o(),.pending_b_o(),
  .nw_req_o(),.nw_grant_i(1'b0),.nw_addr_o(),.nw_beats_o(),.nw_data_o(),.nw_strb_o(),
  .nw_take_i(1'b0),.nw_done_i(1'b0),.nw_error_i(1'b0),.nw_pending_b_i(1'b0),
  .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),
  .nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
endmodule
