// Small boundary logic only; the existing compute, DMA and ISP stay separate.
module vision_video_frontend(
 input wire uclk,urst_n,nclk,nrst_n,pclk,prst_n,pixclk,pixrst_n,
 input wire frame_done,frame_error,input wire[7:0]frame_buf,
 output wire pause_parser,input wire parser_quiet,
 input wire start,release_frame,reader_rst_n,
 output wire frame_valid,output wire[31:0]frame_base,frame_id,
 output wire lease_fault,lease_busy,
 output wire tr_cmd,input wire tr_cmd_ready,output wire[31:0]tr_addr,
 output wire[15:0]tr_bytes,output wire[2:0]tr_blocks,output wire tr_wide,tr_quad,
 input wire tr_valid,output wire tr_take,input wire[255:0]tr_data,
 input wire[31:0]tr_keep,input wire tr_last,tr_error,
 output wire m_valid,input wire m_ready,output wire[47:0]m_pair,
 output wire m_last,reader_done,reader_error,
 output wire[31:0]source_bytes,source_pairs,accepted_frame_id,
 input wire cfg_wr,input wire[11:0]cfg_addr,input wire[31:0]cfg_data,
 input wire[11:0]cfg_rd_addr,output wire[31:0]cfg_rd_data,
 input wire frame_boundary,input wire[10:0]pixel_x,pixel_y,
 input wire de_i,hs_i,vs_i,input wire[23:0]rgb_i,
 output wire de_o,hs_o,vs_o,output wire[23:0]rgb_o,
 output wire[31:0]displayed_frame_id,display_age,display_generation,
 output wire osd_error
);
 vision_video_lease lease(.uclk,.urst_n,.nclk,.nrst_n,.pclk,.prst_n,
  .frame_done,.frame_error,.frame_buf,.pause_parser,.parser_quiet,
  .start,.release_frame,.frame_valid,.frame_base,.frame_id,.fault(lease_fault),.busy(lease_busy));
 vision_video32_reader reader(.clk(nclk),.rst_n(reader_rst_n),.frame_valid,.frame_base,.frame_id,
  .tr_cmd,.tr_cmd_ready,.tr_addr,.tr_bytes,.tr_blocks,.tr_wide,.tr_quad,.tr_valid,.tr_take,
  .tr_data,.tr_keep,.tr_last,.tr_error,.m_valid,.m_ready,.m_pair,.m_last,
  .done(reader_done),.protocol_error(reader_error),.source_bytes,.source_pairs,.accepted_frame_id);
 vision_detection_osd osd(.nclk,.nrst_n,.pclk(pixclk),.prst_n(pixrst_n),
  .cfg_wr,.cfg_addr,.cfg_data,.cfg_rd_addr,.cfg_rd_data,
  .frame_boundary,.pixel_x,.pixel_y,.de_i,.hs_i,.vs_i,.rgb_i,.de_o,.hs_o,.vs_o,.rgb_o,
  .displayed_frame_id,.display_age,.display_generation,.protocol_error(osd_error));
endmodule
