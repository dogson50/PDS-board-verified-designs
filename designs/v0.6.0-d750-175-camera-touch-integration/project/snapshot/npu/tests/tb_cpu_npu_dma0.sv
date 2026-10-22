`timescale 1ns/1ps
`include "soc_address_map.vh"
module tb_cpu_npu_dma0;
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
        .BOOT_INIT_FILE("npu/tests/cpu_npu.memh"),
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
        .CPU_CACHE_DMA_ENABLE(0),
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
.dma_w1_error_i(dma_w1_error_i),
// The integrated CPU wrapper exposes the board touch/LCD inputs.  This
// native CPU+NPU test has no panel model, so bind them to the inactive state
// instead of leaving asynchronous IRQ inputs floating at Z/X.
.touch_int_i(1'b0),
.lcd_d_i(8'h00));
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
 wire [31:0] shared_result = {ram.mem[20'hf003],ram.mem[20'hf002],ram.mem[20'hf001],ram.mem[20'hf000]};
 wire [31:0] shared_detail = {ram.mem[20'hf007],ram.mem[20'hf006],ram.mem[20'hf005],ram.mem[20'hf004]};
 initial begin
  for(integer i=0;i<1048576;i=i+1)ram.mem[i]=8'h5a;
  repeat(30)@(negedge ui_clk);rst_n=1'b1;
 end
 always @(posedge ui_clk)if(rst_n)begin
  cycles=cycles+1;
  if(cycles%100000==0)begin $display("CPU_PROGRESS cycles=%0d ctrl_writes=%0d ctrl_reads=%0d",cycles,ctrl_writes,ctrl_reads);$fflush();end
  if((npu_rd_valid_o&&npu_rd_ready_i) || npu_rd_rsp_valid_i || (npu_wr_valid_o&&npu_wr_ready_i) || npu_wr_rsp_valid_i)
    $display("NPU_TRACE cyc=%0d rd=%b/%b addr=%h data=%h rsp=%b/%b wr=%b/%b waddr=%h",cycles,npu_rd_valid_o,npu_rd_ready_i,npu_rd_addr_o,npu_rd_data_i,npu_rd_rsp_valid_i,npu_rd_rsp_ready_o,npu_wr_valid_o,npu_wr_ready_i,npu_wr_addr_o);
  if(cycles>=65650 && cycles<66000 && (cycles%10==0))
    $display("CPU_PIPE cyc=%0d pc=%h raw0=%h raw1=%h trap=%b code=%h pending=%h fsm=%h ioaddr=%h iosz=%h ioop=%h araddr=%h",cycles,cpu.u_cpu.core.fetch_logic_ctrls_3_up_Fetch_WORD_PC,cpu.u_cpu.core.decode_ctrls_0_down_Decode_INSTRUCTION_RAW_0,cpu.u_cpu.core.decode_ctrls_0_down_Decode_INSTRUCTION_RAW_1,cpu.u_cpu.core.FetchL1Plugin_logic_trapPort_payload_exception,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_exception_code,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg,cpu.u_cpu.core.LsuPlugin_logic_onPma_io_cmd_address,cpu.u_cpu.core.LsuPlugin_logic_onPma_io_cmd_size,cpu.u_cpu.core.LsuPlugin_logic_onPma_io_cmd_op,cpu.u_cpu.core.LsuCachelessAxi4Plugin_logic_axi_ar_payload_addr);
  if(irq)irq_cycles=irq_cycles+1;
  if(npu_wr_valid_o&&npu_wr_ready_i)ctrl_writes=ctrl_writes+1;
  if(npu_rd_valid_o&&npu_rd_ready_i)ctrl_reads=ctrl_reads+1;
  if(dma_r3_read_start_o)$fatal(1,"unexpected DDR instruction fetch");
  if(shared_result===32'hbad00001)$fatal(1,"CPU firmware failed code=%h",shared_detail);
  if(shared_result===32'h600d600d)begin
   if(shared_detail!==32'h00040003)$fatal(1,"CPU signature incomplete");
   if(irq_cycles<10||ctrl_writes<28||ctrl_reads<10||ram.legacy_grants<100||ram.npu_grants<8)$fatal(1,"vacuous CPU integration");
   $display("CPU_NPU_PASS cycles=%0d ctrl_writes=%0d ctrl_reads=%0d irq_cycles=%0d DDR_R=%0d DDR_W=%0d legacy_grants=%0d npu_grants=%0d",cycles,ctrl_writes,ctrl_reads,irq_cycles,ram.ar_count,ram.aw_count,ram.legacy_grants,ram.npu_grants);
   $finish;
  end
  if(cycles>2000000)$fatal(1,"CPU timeout result=%h detail=%h dma=%d/%d",shared_result,shared_detail,ep.u_dma.rs,ep.u_dma.ws);
 end
endmodule
