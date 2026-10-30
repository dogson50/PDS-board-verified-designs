// Simulation exposure only; the post block is the unchanged production RTL.
module vision_graph_sim(
 input wire clock,reset,cmd_valid,input wire[6:0]cmd_op,
 output wire cmd_ready,done,error,output wire[3:0]error_code,
 output wire rd_cmd,input wire rd_cmd_ready,output wire[31:0]rd_addr,
 output wire[8:0]rd_words,input wire rd_valid,output wire rd_ready,
 input wire[127:0]rd_data,input wire rd_last,rd_error,
 output wire wr_cmd,input wire wr_cmd_ready,output wire[31:0]wr_addr,
 output wire[8:0]wr_words,output wire wr_valid,input wire wr_ready,
 output wire[127:0]wr_data,output wire wr_last,
 input wire wr_rsp_valid,wr_rsp_error,output wire wr_rsp_ready,
 output wire obs_valid,output wire[6:0]obs_op,output wire[4:0]obs_group,
 output wire[31:0]obs_pixel,output wire[511:0]obs_raw,
 output wire[127:0]obs_quant,obs_activated,
 input wire[2:0]post_heads,input wire post_cfg_wr,
 input wire[11:0]post_cfg_addr,post_cfg_rd_addr,input wire[31:0]post_cfg_data,
 output wire[31:0]post_cfg_read,input wire post_cmd,
 output wire post_ready,post_done,post_busy,
 output wire post_rd_cmd,input wire post_rd_cmd_ready,output wire[31:0]post_rd_addr,
 output wire[15:0]post_rd_bytes,input wire post_rd_valid,output wire post_rd_ready,
 input wire[63:0]post_rd_data,input wire post_rd_last,post_rd_error
);
 vision_graph_kernel kernel(
  .clock(clock),.reset(reset),.cmd_valid(cmd_valid),.cmd_op(cmd_op),.cmd_ready(cmd_ready),.done(done),.error(error),.error_code(error_code),
  .rd_cmd(rd_cmd),.rd_cmd_ready(rd_cmd_ready),.rd_addr(rd_addr),.rd_words(rd_words),.rd_valid(rd_valid),.rd_ready(rd_ready),.rd_data(rd_data),.rd_last(rd_last),.rd_error(rd_error),
  .wr_cmd(wr_cmd),.wr_cmd_ready(wr_cmd_ready),.wr_addr(wr_addr),.wr_words(wr_words),.wr_valid(wr_valid),.wr_ready(wr_ready),.wr_data(wr_data),.wr_last(wr_last),
  .wr_rsp_valid(wr_rsp_valid),.wr_rsp_error(wr_rsp_error),.wr_rsp_ready(wr_rsp_ready),
  .obs_valid(obs_valid),.obs_op(obs_op),.obs_group(obs_group),.obs_pixel(obs_pixel),.obs_raw(obs_raw),.obs_quant(obs_quant),.obs_activated(obs_activated));
 npu_yolo_post_candidate post(
  .head_ready_i(post_heads),.clk(clock),.rst_n(!reset),.cfg_wr_i(post_cfg_wr),.cfg_addr_i(post_cfg_addr),.cfg_data_i(post_cfg_data),
  .cfg_rd_addr_i(post_cfg_rd_addr),.cfg_rd_data_o(post_cfg_read),.cmd_valid_i(post_cmd),.cmd_ready_o(post_ready),.done_valid_o(post_done),.done_ready_i(1'b1),.busy_o(post_busy),
  .rd_cmd_valid_o(post_rd_cmd),.rd_cmd_ready_i(post_rd_cmd_ready),.rd_addr_o(post_rd_addr),.rd_bytes_o(post_rd_bytes),
  .rd_valid_i(post_rd_valid),.rd_ready_o(post_rd_ready),.rd_data_i(post_rd_data),.rd_keep_i(8'hff),.rd_last_i(post_rd_last),.rd_error_i(post_rd_error));
endmodule
