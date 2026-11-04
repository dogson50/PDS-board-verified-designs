// Single-request native register bridge. Requests and replies are queued in
// both directions; the read side effect and snapshot occur at the SAME NPU
// clock edge, once per accepted request. No read is repeated on CPU stalls.
module npu_mmio_cdc(
 input wire clk,rst_n,npu_clk,npu_rst_n,
 input wire wr_valid_i,output wire wr_ready_o,input wire [11:0] wr_addr_i,
 input wire [31:0] wr_data_i,output wire wr_rsp_valid_o,input wire wr_rsp_ready_i,
 input wire rd_valid_i,output wire rd_ready_o,input wire [11:0] rd_addr_i,
 output wire rd_rsp_valid_o,input wire rd_rsp_ready_i,output wire [31:0] rd_data_o,
 output wire n_wr_en_o,output wire [11:0] n_wr_addr_o,output wire [31:0] n_wr_data_o,
 output wire n_rd_en_o,output wire [11:0] n_rd_addr_o,input wire [31:0] n_rd_data_i
);
 wire wv,wready,rv,rready;wire [43:0] wp;wire [11:0] rp;wire unused_ack;
 axi_cdc_channel #(.WIDTH(44),.FIFO_ADDR_WIDTH(2)) u_wreq(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(wr_valid_i),.wr_ready_o(wr_ready_o),
  .wr_payload_i({wr_addr_i,wr_data_i}),.rd_clk_i(npu_clk),.rd_rst_n_i(npu_rst_n),
  .rd_valid_o(wv),.rd_ready_i(wready),.rd_payload_o(wp),.rd_empty_o());
 assign {n_wr_addr_o,n_wr_data_o}=wp;
 assign n_wr_en_o=wv&&wready;
 axi_cdc_channel #(.WIDTH(1),.FIFO_ADDR_WIDTH(2)) u_wrsp(
  .wr_clk_i(npu_clk),.wr_rst_n_i(npu_rst_n),.wr_valid_i(wv),.wr_ready_o(wready),
  .wr_payload_i(1'b0),.rd_clk_i(clk),.rd_rst_n_i(rst_n),.rd_valid_o(wr_rsp_valid_o),
  .rd_ready_i(wr_rsp_ready_i),.rd_payload_o(unused_ack),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(12),.FIFO_ADDR_WIDTH(2)) u_rreq(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(rd_valid_i),.wr_ready_o(rd_ready_o),
  .wr_payload_i(rd_addr_i),.rd_clk_i(npu_clk),.rd_rst_n_i(npu_rst_n),
  .rd_valid_o(rv),.rd_ready_i(rready),.rd_payload_o(rp),.rd_empty_o());
 assign n_rd_addr_o=rp;
 assign n_rd_en_o=rv&&rready;
 axi_cdc_channel #(.WIDTH(32),.FIFO_ADDR_WIDTH(2)) u_rrsp(
  .wr_clk_i(npu_clk),.wr_rst_n_i(npu_rst_n),.wr_valid_i(rv),.wr_ready_o(rready),
  .wr_payload_i(n_rd_data_i),.rd_clk_i(clk),.rd_rst_n_i(rst_n),.rd_valid_o(rd_rsp_valid_o),
  .rd_ready_i(rd_rsp_ready_i),.rd_payload_o(rd_data_o),.rd_empty_o());
endmodule
