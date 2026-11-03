module async_module_top #(
 parameter integer ASYNC_VIDEO=1
)(
 input wire uclk,wclk,nclk,pclk,rst_n,
 input wire write_accept,write_pending,frame_done,frame_error,abort_done_toggle,
 input wire [7:0] frame_bank,
 input wire [31:0] write_network_id,
 input wire display_take,start,release_frame,
 output wire write_available,latest_valid,frame_valid,fault,
 output wire [7:0] write_bank,latest_bank,
 output wire [31:0] latest_sequence,frame_base,frame_id,frame_stamp,frame_network_id,
 input wire cfg_wr,input wire [11:0] cfg_addr,cfg_rd_addr,
 input wire [31:0] cfg_data,video_sequence,
 input wire video_sequence_valid,frame_boundary,de_i,hs_i,vs_i,
 input wire [10:0] pixel_x,pixel_y,input wire [23:0] rgb_i,
 output wire [31:0] cfg_rd_data,displayed_frame_id,display_age,display_generation,
 output wire de_o,hs_o,vs_o,protocol_error,output wire [23:0] rgb_o
);
 wire [31:0] time_gray;
 generate if(ASYNC_VIDEO)begin:new_owner
  vision_async_banks owner(.uclk,.urst_n(rst_n),.wclk,.wrst_n(rst_n),.nclk,.nrst_n(rst_n),
   .write_accept,.write_pending,.write_network_id,.write_available,.write_bank,
   .frame_done,.frame_error,.frame_bank,.abort_done_toggle,.display_take,
   .latest_valid,.latest_bank,.latest_sequence,.latest_stamp(),.start,.release_frame,
   .frame_valid,.frame_base,.frame_id,.frame_stamp,.frame_network_id,.fault,.time_gray,
   .commits(),.reclaimed(),.display_owned(),.display_bank());
 end else begin:old_owner
  vision_video_lease owner(.uclk,.urst_n(rst_n),.nclk,.nrst_n(rst_n),.pclk(wclk),.prst_n(rst_n),
   .frame_done,.frame_error,.frame_buf(frame_bank),.pause_parser(write_available),
   .parser_quiet(write_pending),.start,.release_frame,.frame_valid,.frame_base,.frame_id,.fault,.busy());
  assign write_bank=0;assign latest_valid=0;assign latest_bank=0;assign latest_sequence=0;
  assign frame_stamp=0;assign frame_network_id=0;assign time_gray=0;
 end endgenerate
 vision_detection_osd #(.ASYNC_VIDEO(ASYNC_VIDEO)) osd(
  .nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n),.video_sequence_valid,.video_sequence,.time_gray,
  .cfg_wr,.cfg_addr,.cfg_data,.cfg_rd_addr,.cfg_rd_data,.frame_boundary,.pixel_x,.pixel_y,
  .de_i,.hs_i,.vs_i,.rgb_i,.de_o,.hs_o,.vs_o,.rgb_o,.displayed_frame_id,.display_age,
  .display_generation,.protocol_error);
endmodule
