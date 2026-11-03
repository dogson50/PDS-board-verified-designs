module tb_npu_target_mirror(
 input wire clk,rst_n,s_valid,m_ready,
 input wire[23:0]s_rgb,input wire[63:0]s_tag,input wire s_last,
 output wire s_ready,m_valid,output wire[255:0]m_data,
 output wire[31:0]m_addr,output wire m_last,error
);
 p125_rgb_mirror_packets #(.TILED(1),.BASE(32'h10400000)) dut(
  .clk,.rst_n,.epoch(8'd19),.s_valid,.s_ready,.s_rgb,.s_tag,.s_last,
  .m_valid,.m_ready,.m_data,.m_addr,.m_flush(),.m_last,
  .protocol_error(error),.accepted_pixels(),.released_stripes(),
  .memory_we(),.memory_re(),.memory_wa(),.memory_ra(),.memory_wd(),
  .memory_rd(48'd0),.memory_idle());
endmodule
