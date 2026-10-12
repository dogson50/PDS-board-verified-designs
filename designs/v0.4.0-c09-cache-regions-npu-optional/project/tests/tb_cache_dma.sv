`include "soc_address_map.vh"
`timescale 1ns/1ps
module tb_cache_dma;
 parameter N_HALF=10,U_HALF=2.5,DELAY=37;
 reg ui_clk=0,npu_clk=0,rst_n=0;
 always #(U_HALF)ui_clk=~ui_clk;
 initial begin #1.3;forever #(N_HALF)npu_clk=~npu_clk;end
wire nw_req_o;
wire nw_grant_i;
wire [31:0] nw_addr_o;
wire [15:0] nw_beats_o;
wire [255:0] nw_data_o;
wire [31:0] nw_strb_o;
wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i;
wire nr_req_o;
wire nr_grant_i;
wire [31:0] nr_addr_o;
wire [15:0] nr_beats_o;
wire [255:0] nr_data_i;
wire nr_valid_i,nr_done_i,nr_error_i;
reg  s_awvalid_i=0;
wire  s_awready_o;
reg [31:0] s_awaddr_i=0;
reg [3:0] s_awid_i=0;
reg [7:0] s_awlen_i=0;
reg [2:0] s_awsize_i=0;
reg [1:0] s_awburst_i=0;
reg  s_awlock_i=0;
reg [3:0] s_awcache_i=0;
reg [2:0] s_awprot_i=0;
reg [3:0] s_awqos_i=0;
reg [3:0] s_awregion_i=0;
reg  s_wvalid_i=0;
wire  s_wready_o;
reg [31:0] s_wdata_i=0;
reg [3:0] s_wstrb_i=0;
reg  s_wlast_i=0;
wire  s_bvalid_o;
reg  s_bready_i=0;
wire [1:0] s_bresp_o;
wire [3:0] s_bid_o;
reg  s_arvalid_i=0;
wire  s_arready_o;
reg [31:0] s_araddr_i=0;
reg [3:0] s_arid_i=0;
reg [7:0] s_arlen_i=0;
reg [2:0] s_arsize_i=0;
reg [1:0] s_arburst_i=0;
reg  s_arlock_i=0;
reg [3:0] s_arcache_i=0;
reg [2:0] s_arprot_i=0;
reg [3:0] s_arqos_i=0;
reg [3:0] s_arregion_i=0;
wire  s_rvalid_o;
reg  s_rready_i=0;
wire [31:0] s_rdata_o;
wire [1:0] s_rresp_o;
wire [3:0] s_rid_o;
wire  s_rlast_o;
wire  npu_wr_valid_o;
wire  npu_wr_ready_i;
wire [11:0] npu_wr_addr_o;
wire [31:0] npu_wr_data_o;
wire  npu_wr_rsp_valid_i;
wire  npu_wr_rsp_ready_o;
wire  npu_rd_valid_o;
wire  npu_rd_ready_i;
wire [11:0] npu_rd_addr_o;
wire [31:0] npu_rd_data_i;
wire  npu_rd_rsp_valid_i;
wire  npu_rd_rsp_ready_o;
 wire irq;
wire [31:0] dma_w2_addr_base_o;
wire [31:0] dma_w2_filesize_o;
wire  dma_w2_write_start_o;
wire  dma_w2_tvalid_o;
wire  dma_w2_tready_i;
wire [31:0] dma_w2_tdata_o;
wire [3:0] dma_w2_tstrb_o;
wire  dma_w2_done_i;
wire  dma_w2_error_i;
wire [31:0] dma_r3_addr_base_o;
wire [31:0] dma_r3_filesize_o;
wire  dma_r3_read_start_o;
wire  dma_r3_tvalid_i;
wire  dma_r3_tready_o;
wire [31:0] dma_r3_tdata_i;
wire  dma_r3_tlast_i;
wire [31:0] dma_r2_addr_base_o;
wire [31:0] dma_r2_filesize_o;
wire  dma_r2_read_start_o;
wire  dma_r2_tvalid_i;
wire  dma_r2_tready_o;
wire [31:0] dma_r2_tdata_i;
wire  dma_r2_tlast_i;
wire [31:0] dma_w1_addr_base_o;
wire [31:0] dma_w1_filesize_o;
wire  dma_w1_write_start_o;
wire  dma_w1_tvalid_o;
wire  dma_w1_tready_i;
wire [31:0] dma_w1_tdata_o;
wire [3:0] dma_w1_tstrb_o;
wire  dma_w1_done_i;
wire  dma_w1_error_i;
 cpu_ddr_storage_subsystem #(
        .PERIPHERAL_RESET_SEPARATE(1),
        .RESET_VECTOR_ADDR (32'h00002000),
        .BOOT_INIT_FILE(""),
        .CPU_ASYNC_CLOCK(0),
         .CPU_REGISTER_I_READ_RESP(1), .CPU_REGISTER_D_READ_RESP(1), .CPU_REGISTER_D_WRITE_RESP(1), .CPU_SYNC_DRAIN_HALT(1),
        .UART_CLOCK_HZ(200_000_000), .SD_CLOCK_HZ(200_000_000),
        .SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1),
        .CPU_SUPPORT_LOAD_BYPASS(1), .CPU_SUPPORT_MUL_BYPASS(1),
        .CPU_SUPPORT_MUL_E1_BYPASS(0), .CPU_REGISTER_MEM_COMPLETE(1),
        .CPU_EXTRA_DECODE_STAGE(1), .CPU_USE_PARTIAL_MULTIPLIER(1),
        .CPU_MUL_REDUCE_AT_WB(1),
        .CPU_REGISTERED_BRANCH_REDIRECT(1), .CPU_REGISTER_DIV_COMPLETE(1),
        .CPU_SUPPORT_REGFILE_DISTRIBUTED(2),
        .CPU_ENABLE_BRANCH_PREDICTOR(1), .CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT(1),
        // DDR private data uses L1; Boot SRAM, video, MMIO and shared DMA bypass it.
        .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10),
        .CPU_CACHE_ADDR_MIN(`SOC_CPU_PRIVATE_CACHE_BASE), .CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT),
        .ENABLE_NPU(1)
    ) cpu(
.npu_wr_valid_o(npu_wr_valid_o),
.npu_wr_ready_i(npu_wr_ready_i),
.npu_wr_addr_o(npu_wr_addr_o),
.npu_wr_data_o(npu_wr_data_o),
.npu_wr_rsp_valid_i(npu_wr_rsp_valid_i),
.npu_wr_rsp_ready_o(npu_wr_rsp_ready_o),
.npu_rd_valid_o(npu_rd_valid_o),
.npu_rd_ready_i(npu_rd_ready_i),
.npu_rd_addr_o(npu_rd_addr_o),
.npu_rd_data_i(npu_rd_data_i),
.npu_rd_rsp_valid_i(npu_rd_rsp_valid_i),
.npu_rd_rsp_ready_o(npu_rd_rsp_ready_o),
.clk_i(ui_clk),
.rst_i(!rst_n),
.ddr_init_done_i(1'b1),
.peripheral_rst_i(!rst_n),
.cpu_clk_i(ui_clk),
.cpu_intr_i(irq),
.cpu_timer_intr_i(1'b0),
.uart_rxd_i(1'b1),
.uart_txd_o(),
.sdclk_o(),
.sdcmd_io(),
.sddat_io(),
.led_bus_value_o(),
.led_bus_override_o(),
.dma_w2_addr_base_o(dma_w2_addr_base_o),
.dma_w2_filesize_o(dma_w2_filesize_o),
.dma_w2_write_start_o(dma_w2_write_start_o),
.dma_w2_tvalid_o(dma_w2_tvalid_o),
.dma_w2_tready_i(dma_w2_tready_i),
.dma_w2_tdata_o(dma_w2_tdata_o),
.dma_w2_tstrb_o(dma_w2_tstrb_o),
.dma_w2_done_i(dma_w2_done_i),
.dma_w2_error_i(dma_w2_error_i),
.dma_r3_addr_base_o(dma_r3_addr_base_o),
.dma_r3_filesize_o(dma_r3_filesize_o),
.dma_r3_read_start_o(dma_r3_read_start_o),
.dma_r3_tvalid_i(dma_r3_tvalid_i),
.dma_r3_tready_o(dma_r3_tready_o),
.dma_r3_tdata_i(dma_r3_tdata_i),
.dma_r3_tlast_i(dma_r3_tlast_i),
.dma_r2_addr_base_o(dma_r2_addr_base_o),
.dma_r2_filesize_o(dma_r2_filesize_o),
.dma_r2_read_start_o(dma_r2_read_start_o),
.dma_r2_tvalid_i(dma_r2_tvalid_i),
.dma_r2_tready_o(dma_r2_tready_o),
.dma_r2_tdata_i(dma_r2_tdata_i),
.dma_r2_tlast_i(dma_r2_tlast_i),
.dma_w1_addr_base_o(dma_w1_addr_base_o),
.dma_w1_filesize_o(dma_w1_filesize_o),
.dma_w1_write_start_o(dma_w1_write_start_o),
.dma_w1_tvalid_o(dma_w1_tvalid_o),
.dma_w1_tready_i(dma_w1_tready_i),
.dma_w1_tdata_o(dma_w1_tdata_o),
.dma_w1_tstrb_o(dma_w1_tstrb_o),
.dma_w1_done_i(dma_w1_done_i),
.dma_w1_error_i(dma_w1_error_i));
 npu_soc_endpoint ep(
 .clk(ui_clk),.rst_n(rst_n),.npu_clk(npu_clk),.npu_rst_n(rst_n),
 .wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
 .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
 .rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
 .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(irq),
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
 reg inject_read_error=0,inject_write_error=0;
 shared_dma_fixture #(.DELAY(DELAY)) ram(
 .clk(ui_clk),.rst_n(rst_n),.inject_read_error(inject_read_error),.inject_write_error(inject_write_error),.cpu_error(1'b0),
 .c1_addr(dma_w1_addr_base_o),.c1_words(dma_w1_filesize_o),.c1_data(dma_w1_tdata_o),.c1_strb(dma_w1_tstrb_o),.c1_start(dma_w1_write_start_o),.c1_valid(dma_w1_tvalid_o),
 .c1_ready(dma_w1_tready_i),.c1_done(dma_w1_done_i),.c1_error(dma_w1_error_i),
 .c2_addr(dma_w2_addr_base_o),.c2_words(dma_w2_filesize_o),.c2_data(dma_w2_tdata_o),.c2_strb(dma_w2_tstrb_o),.c2_start(dma_w2_write_start_o),.c2_valid(dma_w2_tvalid_o),
 .c2_ready(dma_w2_tready_i),.c2_done(dma_w2_done_i),.c2_error(dma_w2_error_i),
 .cr_addr(dma_r2_addr_base_o),.cr_words(dma_r2_filesize_o),.cr_start(dma_r2_read_start_o),.cr_ready(dma_r2_tready_o),
 .cr_data(dma_r2_tdata_i),.cr_valid(dma_r2_tvalid_i),.cr_last(dma_r2_tlast_i),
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

 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;

 integer cycles=0,irq_cycles=0,ctrl_writes=0,ctrl_reads=0;
 integer legacy=0;
 initial begin if($value$plusargs("LEGACY=%d",legacy))begin end end
 integer boot_write_lines=0,managed_reads=0,managed_writes=0,uncached_reads=0;
 always @(posedge ui_clk)if(rst_n)begin
  if(cpu.u_l2_unified.l2_req_valid_w && cpu.u_l2_unified.l2_req_addr_w<32'h10000)
   $fatal(1,"Boot transaction incorrectly allocated in L2");
  if(cpu.l2_m_d_awvalid&&cpu.l2_m_d_awready&&cpu.l2_m_d_awaddr<32'h10000)begin
   if(cpu.l2_m_d_awlen!=7)$fatal(1,"Boot writeback was truncated");
   boot_write_lines=boot_write_lines+1;
  end
  if(dma_r2_read_start_o&&dma_r2_addr_base_o>=32'h18000000)managed_reads++;
  if(dma_w1_write_start_o&&dma_w1_addr_base_o>=32'h18000000)managed_writes++;
  if(cpu.d_arvalid&&cpu.d_arready&&cpu.d_araddr>=32'h90000000&&cpu.d_araddr<32'h98000000)begin
   if(cpu.d_arlen!=0)$fatal(1,"legacy shared request cached unexpectedly");
   uncached_reads++;
  end
 end
 initial begin
  for(integer i=0;i<2097152;i=i+1)ram.mem[i]=8'h5a;
  begin
   string boot;
   if(!$value$plusargs("BOOT=%s",boot))$fatal(1,"missing BOOT image");
   $readmemh(boot,cpu.u_boot_sram.mem_i);$readmemh(boot,cpu.u_boot_sram.mem_d);
  end
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always @(posedge ui_clk)if(rst_n)begin
  cycles=cycles+1;
  if(cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_w!=0 && cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_w!=6'h34)
   $fatal(1,"CPU trap cause=%h PC=%h addr=%h",cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_w,cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_pc_w,cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_addr_w);
  if(cycles%100000==0)begin $display("CPU_PROGRESS cycles=%0d ctrl_writes=%0d ctrl_reads=%0d",cycles,ctrl_writes,ctrl_reads);$fflush();end
  if(irq)irq_cycles=irq_cycles+1;
  if(npu_wr_valid_o&&npu_wr_ready_i)ctrl_writes=ctrl_writes+1;
  if(npu_rd_valid_o&&npu_rd_ready_i)ctrl_reads=ctrl_reads+1;
  if(dma_r3_read_start_o)$fatal(1,"unexpected DDR instruction fetch");
  if(cpu.u_boot_sram.d_bvalid_o && cpu.u_boot_sram.d_bready_i && cpu.u_boot_sram.mem_d[1024]===32'hbad00001)$fatal(1,"CPU firmware failed code=%h PC=%h",cpu.u_boot_sram.mem_d[1025],cpu.u_cpu.u_cpu.u_core.lsu_opcode_pc_w);
  if(cpu.u_boot_sram.d_bvalid_o && cpu.u_boot_sram.d_bready_i && cpu.u_boot_sram.mem_d[1024]===32'h600d600d)begin
   if(cpu.u_boot_sram.mem_d[1025]!==32'h00050003)$fatal(1,"CPU signature incomplete");
   if(irq_cycles<10||ctrl_writes<21||ctrl_reads<10||ram.legacy_grants<20||ram.npu_grants<6)$fatal(1,"vacuous CPU integration");
   if(!legacy&&(boot_write_lines<5||managed_reads<3||managed_writes<3||uncached_reads<32))$fatal(1,"missing cache path coverage");
   $display("CACHE_PATH_COUNTS boot_write_lines=%0d managed_reads=%0d managed_writes=%0d uncached_reads=%0d",boot_write_lines,managed_reads,managed_writes,uncached_reads);
   $display("CACHE_DMA_PASS cycles=%0d ctrl_writes=%0d ctrl_reads=%0d irq_cycles=%0d DDR_R=%0d DDR_W=%0d legacy_grants=%0d npu_grants=%0d",cycles,ctrl_writes,ctrl_reads,irq_cycles,ram.ar_count,ram.aw_count,ram.legacy_grants,ram.npu_grants);
   $finish;
  end
  if(cycles>2000000)$fatal(1,"CPU timeout PC=%h result=%h detail=%h dma=%d/%d",cpu.u_cpu.u_cpu.u_core.lsu_opcode_pc_w,cpu.u_boot_sram.mem_d[1024],cpu.u_boot_sram.mem_d[1025],ep.u_dma.rs,ep.u_dma.ws);
 end
endmodule
