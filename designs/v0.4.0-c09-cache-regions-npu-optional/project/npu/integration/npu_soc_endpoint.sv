`timescale 1ns/1ps
module npu_soc_endpoint(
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
 input wire nr_valid_i,nr_done_i,nr_error_i
);
 wire n_wr_en,n_rd_en;wire [11:0] n_wr_addr,n_rd_addr;
 wire [31:0] n_wr_data,n_rd_data;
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
wire dma_clear_error_o;
wire dma_rd_cmd_valid_o;
wire dma_rd_cmd_ready_i;
wire [31:0] dma_rd_addr_o;
wire [15:0] dma_rd_bytes_o;
wire dma_rd_valid_i;
wire dma_rd_ready_o;
wire [63:0] dma_rd_data_i;
wire [7:0] dma_rd_keep_i;
wire dma_rd_last_i;
wire dma_rd_error_i;
wire dma_wr_cmd_valid_o;
wire dma_wr_cmd_ready_i;
wire [31:0] dma_wr_addr_o;
wire [15:0] dma_wr_bytes_o;
wire dma_wr_valid_o;
wire dma_wr_ready_i;
wire [63:0] dma_wr_data_o;
wire [7:0] dma_wr_keep_o;
wire dma_wr_last_o;
wire dma_wr_error_i;
wire dma_fenced_i;
wire dma_busy_i;
wire dma_bus_error_i;
wire [31:0] dma_pending_b_i;
wire dma_bg_start_o;
wire [31:0] dma_bg_addr_o;
wire [31:0] dma_bg_words_o;
wire dma_bg_busy_i;
wire [31:0] dma_rd_bytes_count_i;
wire [31:0] dma_wr_bytes_count_i;
 npu_subsystem u_npu(
 .clk(npu_clk),.rst_n(npu_rst_n),.wr_en_i(n_wr_en),.wr_addr_i(n_wr_addr),
 .wr_data_i(n_wr_data),.wr_strb_i(4'hf),.rd_en_i(n_rd_en),.rd_addr_i(n_rd_addr),
 .rd_data_o(n_rd_data),.irq_o(n_irq),.report_o(),.sim_fault_o(),
 .phase0_o(),.phase1_o(),.phase2_o(),.phase3_o(),
 .dma_clear_error_o(dma_clear_error_o),
 .dma_rd_cmd_valid_o(dma_rd_cmd_valid_o),
 .dma_rd_cmd_ready_i(dma_rd_cmd_ready_i),
 .dma_rd_addr_o(dma_rd_addr_o),
 .dma_rd_bytes_o(dma_rd_bytes_o),
 .dma_rd_valid_i(dma_rd_valid_i),
 .dma_rd_ready_o(dma_rd_ready_o),
 .dma_rd_data_i(dma_rd_data_i),
 .dma_rd_keep_i(dma_rd_keep_i),
 .dma_rd_last_i(dma_rd_last_i),
 .dma_rd_error_i(dma_rd_error_i),
 .dma_wr_cmd_valid_o(dma_wr_cmd_valid_o),
 .dma_wr_cmd_ready_i(dma_wr_cmd_ready_i),
 .dma_wr_addr_o(dma_wr_addr_o),
 .dma_wr_bytes_o(dma_wr_bytes_o),
 .dma_wr_valid_o(dma_wr_valid_o),
 .dma_wr_ready_i(dma_wr_ready_i),
 .dma_wr_data_o(dma_wr_data_o),
 .dma_wr_keep_o(dma_wr_keep_o),
 .dma_wr_last_o(dma_wr_last_o),
 .dma_wr_error_i(dma_wr_error_i),
 .dma_fenced_i(dma_fenced_i),
 .dma_busy_i(dma_busy_i),
 .dma_bus_error_i(dma_bus_error_i),
 .dma_pending_b_i(dma_pending_b_i),
 .dma_bg_start_o(dma_bg_start_o),
 .dma_bg_addr_o(dma_bg_addr_o),
 .dma_bg_words_o(dma_bg_words_o),
 .dma_bg_busy_i(dma_bg_busy_i),
 .dma_rd_bytes_count_i(dma_rd_bytes_count_i),
 .dma_wr_bytes_count_i(dma_wr_bytes_count_i));
 npu_shared_dma u_dma(
 .clk(npu_clk),.rst_n(npu_rst_n),.ui_clk(clk),.ui_rst_n(rst_n),
 .clear_error_i(dma_clear_error_o),
 .bus_error_o(dma_bus_error_i),
 .pending_b_o(dma_pending_b_i),
 .bg_start_i(dma_bg_start_o),
 .bg_addr_i(dma_bg_addr_o),
 .bg_words_i(dma_bg_words_o),
 .bg_busy_o(dma_bg_busy_i),
 .fenced_o(dma_fenced_i),
 .busy_o(dma_busy_i),
 .rd_bytes_count_o(dma_rd_bytes_count_i),
 .wr_bytes_count_o(dma_wr_bytes_count_i),
 .rd_cmd_valid_i(dma_rd_cmd_valid_o),
 .rd_cmd_ready_o(dma_rd_cmd_ready_i),
 .rd_addr_i(dma_rd_addr_o),
 .rd_bytes_i(dma_rd_bytes_o),
 .rd_valid_o(dma_rd_valid_i),
 .rd_ready_i(dma_rd_ready_o),
 .rd_data_o(dma_rd_data_i),
 .rd_keep_o(dma_rd_keep_i),
 .rd_last_o(dma_rd_last_i),
 .rd_error_o(dma_rd_error_i),
 .wr_cmd_valid_i(dma_wr_cmd_valid_o),
 .wr_cmd_ready_o(dma_wr_cmd_ready_i),
 .wr_addr_i(dma_wr_addr_o),
 .wr_bytes_i(dma_wr_bytes_o),
 .wr_valid_i(dma_wr_valid_o),
 .wr_ready_o(dma_wr_ready_i),
 .wr_data_i(dma_wr_data_o),
 .wr_keep_i(dma_wr_keep_o),
 .wr_last_i(dma_wr_last_o),
 .wr_error_o(dma_wr_error_i),
 .nw_req_o(nw_req_o),
 .nw_grant_i(nw_grant_i),
 .nw_addr_o(nw_addr_o),
 .nw_beats_o(nw_beats_o),
 .nw_data_o(nw_data_o),
 .nw_strb_o(nw_strb_o),
 .nw_take_i(nw_take_i),
 .nw_done_i(nw_done_i),
 .nw_error_i(nw_error_i),
 .nw_pending_b_i(nw_pending_b_i),
 .nr_req_o(nr_req_o),
 .nr_grant_i(nr_grant_i),
 .nr_addr_o(nr_addr_o),
 .nr_beats_o(nr_beats_o),
 .nr_data_i(nr_data_i),
 .nr_valid_i(nr_valid_i),
 .nr_done_i(nr_done_i),
 .nr_error_i(nr_error_i));
endmodule
