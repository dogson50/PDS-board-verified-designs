// Actual frozen model DDR weights and biases for op0/op1. No golden values
// or testbench writes enter the frontends. Independent 128-bit B-bank writes.
module p125_prefix_weights(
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

 input logic clk,rst_n,ui_clk,ui_rst_n,
 output logic[1:0]enabled,w_valid,bias_valid,output logic[1:0][1:0]w_part_mask,
 output logic[1:0][7:0]w_addr,bias_addr,output logic[1:0][255:0]w_data,
 output logic[1:0][31:0]bias_data,output logic protocol_error,output logic[31:0]loaded_bytes,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,input logic nr_valid,nr_done,nr_error
);
 logic[2:0]desc;logic active,read_finished;logic[7:0]index,bindex;
 logic[127:0]bshift;logic[2:0]bleft;
 wire cmdready,rv,rr,rl,re,be;wire[127:0]rd;wire[15:0]keep;
 wire isbias=desc==1||desc==4;wire owner=desc>=2;
 wire[31:0]addr=desc==0?32'h04000000:desc==1?32'h06d00000:desc==2?32'h04020000:desc==3?32'h04040000:32'h06d00100;
 wire[15:0]len=desc==0?16'd432:desc==1?16'd64:desc==4?16'd128:16'd2304;
 assign rr=rst_n&&active&&(!isbias||bleft==0);
 always_comb begin
  w_valid=0;bias_valid=0;w_addr='0;w_data='0;w_part_mask='0;bias_addr='0;bias_data='0;
  if(rv&&rr&&!isbias)begin
   w_valid[owner]=1;w_addr[owner]=index;
   w_data[owner]=desc==3?{rd,128'd0}:{128'd0,rd};w_part_mask[owner]=desc==3?2'b10:2'b01;
  end
  if(bleft!=0)begin bias_valid[owner]=1;bias_addr[owner]=bindex;bias_data[owner]=bshift[31:0];end
 end
 p125_tagged_read_client reader(.tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,.tr_data,.tr_keep,.tr_last,.tr_error,.rd_blocks_i(3'd1),.clk,.rst_n,.ui_clk,.ui_rst_n,.clear_error_i(1'b0),
  .rd_cmd_valid_i(rst_n&&desc<5&&!active),.rd_cmd_ready_o(cmdready),.rd_wide_i(1'b1),.rd_addr_i(addr),.rd_bytes_i(len),
  .rd_valid_o(),.rd_ready_i(1'b0),.rd_data_o(),.rd_keep_o(),.rd_last_o(rl),.rd_error_o(re),
  .rd128_valid_o(rv),.rd128_ready_i(rr),.rd128_data_o(rd),.rd128_keep_o(keep),
  .wr_compact_i(1'b0),.wr_wide_i(1'b0),.wr_cmd_valid_i(1'b0),.wr_cmd_ready_o(),.wr_addr_i(32'd0),.wr_bytes_i(16'd0),
  .wr_valid_i(1'b0),.wr_ready_o(),.wr_data_i(128'd0),.wr_keep_i(16'd0),.wr_last_i(1'b0),.wr_error_o(),.fenced_o(),.busy_o(),.bus_error_o(be),
  .bg_start_i(1'b0),.bg_addr_i(32'd0),.bg_words_i(32'd0),.bg_busy_o(),.rd_bytes_count_o(),.wr_bytes_count_o(),.pending_b_o(),
  .nw_req_o(),.nw_grant_i(1'b0),.nw_addr_o(),.nw_beats_o(),.nw_data_o(),.nw_strb_o(),.nw_take_i(1'b0),.nw_done_i(1'b0),.nw_error_i(1'b0),.nw_pending_b_i(1'b0),
  .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),.nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
 always_ff@(posedge clk)begin
  if(!rst_n)begin desc<=0;active<=0;read_finished<=0;index<=0;bindex<=0;bshift<=0;bleft<=0;enabled<=0;protocol_error<=0;loaded_bytes<=0;end
  else begin
   if(desc<5&&!active&&cmdready)begin active<=1;index<=0;bindex<=0;read_finished<=0;end
   if(re||be)protocol_error<=1;
   if(bleft!=0)begin bshift<=bshift>>32;bleft<=bleft-1'b1;bindex<=bindex+1'b1;end
   if(rv&&rr)begin
    if(keep!=16'hffff||rl!=(index==len/16-1))protocol_error<=1;
    index<=index+1'b1;loaded_bytes<=loaded_bytes+16;
    if(isbias)begin bshift<=rd;bleft<=4;end
    if(rl)read_finished<=1;
   end
   if(active&&read_finished&&bleft==0)begin
    active<=0;desc<=desc+1'b1;
    if(desc==1)enabled[0]<=1;
    if(desc==4)enabled[1]<=1;
   end
  end
 end
endmodule
