`timescale 1ns/1ps
// Restored real CPU/cache/Boot SRAM/interconnect/peripheral regression.
// No RTL forces, zero-latency bus substitutes, or clock/constraint changes.
module tb_coremark_crc_smoke;
  localparam CACHED_BOOT=1;
  reg clk = 0;
  reg rst = 1;
  always #2.5 clk = !clk;
  wire uart_tx;
  wire sdclk;
  tri1 sdcmd;
  tri1 [3:0] sddat;
  cpu_ddr_storage_subsystem #(
    .RESET_VECTOR_ADDR(32'h2000), .BOOT_INIT_FILE("tests/coremark.memh"),
    .PERIPHERAL_RESET_SEPARATE(1),
    .UART_CLOCK_HZ(200000000), .UART_BAUD_RATE(921600),
    .SD_CLOCK_HZ(200000000), .SD_DATA_CLK_HZ(50000000), .SD_IO_PIPELINE(1),
    .CPU_ASYNC_CLOCK(0), .CPU_SYNC_DRAIN_HALT(1),
    .CPU_REGISTER_I_READ_RESP(1), .CPU_REGISTER_D_READ_RESP(1),
    .CPU_REGISTER_I_WRITE_RESP(0), .CPU_REGISTER_D_WRITE_RESP(1),
    .CPU_SUPPORT_LOAD_BYPASS(1), .CPU_SUPPORT_MUL_BYPASS(1),
    .CPU_SUPPORT_MUL_E1_BYPASS(0), .CPU_REGISTER_MEM_COMPLETE(1),
    .CPU_EXTRA_DECODE_STAGE(1), .CPU_USE_PARTIAL_MULTIPLIER(1),
    .CPU_MUL_REDUCE_AT_WB(1), .CPU_REGISTERED_BRANCH_REDIRECT(1),
    .CPU_REGISTER_DIV_COMPLETE(1), .CPU_SUPPORT_REGFILE_DISTRIBUTED(2),
    .CPU_ENABLE_BRANCH_PREDICTOR(1), .CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT(1),
    .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10),
    .CPU_CACHE_ADDR_MIN(32'h84000000),
    .CPU_CACHE_ADDR_MAX(32'h8fffffff)
  ) dut (
    .clk_i(clk), .rst_i(rst), .peripheral_rst_i(rst),
    .cpu_clk_i(clk), .ddr_init_done_i(1'b1),
    .cpu_intr_i(1'b0), .cpu_timer_intr_i(1'b0),
    .uart_rxd_i(1'b1), .uart_txd_o(uart_tx),
    .sdclk_o(sdclk), .sdcmd_io(sdcmd), .sddat_io(sddat),
    .dma_r3_tvalid_i(1'b0), .dma_r3_tdata_i(32'b0), .dma_r3_tlast_i(1'b0),
    .dma_r2_tvalid_i(1'b0), .dma_r2_tdata_i(32'b0), .dma_r2_tlast_i(1'b0),
    .dma_w1_tready_i(1'b1), .dma_w1_done_i(1'b0), .dma_w1_error_i(1'b0),
    .dma_w2_tready_i(1'b1), .dma_w2_done_i(1'b0), .dma_w2_error_i(1'b0)
  );
  integer source_cycles = 0;
  integer uart_bytes = 0;
  string line = "";
  initial begin
    repeat (30) @(negedge clk);
    rst = 0;
    $display("R17_SIM_CONFIG CPU_PERIOD_NS=5 FABRIC_PERIOD_NS=5 BP=1 REDIRECT=1 CACHED_BOOT=%0d I_RESP=1 D_RESP=1 L2_STANDARD=1 MUL_REDUCE_AT_WB=1",CACHED_BOOT);
  end
  always @(posedge clk) begin
    if (!rst) begin
      source_cycles <= source_cycles + 1;
      if (dut.app_tx_valid && dut.app_tx_ready) begin
        uart_bytes <= uart_bytes + 1;
        if (dut.app_tx_data == 8'h0a) begin
          $display("UART:%s", line);
          if (line.len() >= 16 && line.substr(0,15) == "COREMARK_METRICS") begin
            $display("COREMARK_CRC_SMOKE_COMPLETE source_cycles=%0d uart_bytes=%0d", source_cycles, uart_bytes + 1);
            $finish;
          end
          line = "";
        end else if (dut.app_tx_data != 8'h0d) line = {line, dut.app_tx_data};
      end
      if (source_cycles == 12000000) begin
        $display("BACKEND_COREMARK_TIMEOUT source_cycles=%0d uart_bytes=%0d line=%s", source_cycles, uart_bytes, line);
        $fatal(1, "CoreMark timeout");
      end
    end
  end

 // The two markers are the actual mcycle CSR reads in the supplied ELF.
 // Snapshot pre-edge counters together. Count retirement events independently,
 // with the same pre-edge convention, and require agreement with CSR minstret.
 reg audit_started=0,audit_stopped=0;
 reg[63:0] passive_retired=0,audit_retired_begin=0;
 reg[31:0] audit_cycle_begin=0,audit_csr_retired_begin=0;
 integer audit_i_ar=0,audit_d_ar=0,audit_d_aw=0;
 wire audit_csr_valid=dut.u_cpu.u_cpu.u_core.u_csr.opcode_valid_i;
 wire[31:0] audit_csr_pc=dut.u_cpu.u_cpu.u_core.u_csr.opcode_pc_i;
 wire[31:0] audit_csr_instruction=dut.u_cpu.u_cpu.u_core.u_csr.opcode_opcode_i;
 wire[31:0] audit_cycle=dut.u_cpu.u_cpu.u_core.u_csr.u_csrfile.csr_mcycle_q;
 wire[31:0] audit_csr_retired=dut.u_cpu.u_cpu.u_core.u_csr.u_csrfile.csr_minstret_q;
 wire audit_retire=dut.u_cpu.u_cpu.u_core.instruction_retired_w;
 wire audit_start=audit_csr_valid&&audit_csr_pc==32'h91c8&&audit_csr_instruction==32'hb00027f3;
 wire audit_stop=audit_csr_valid&&audit_csr_pc==32'h91e4&&audit_csr_instruction==32'hb00027f3;
 always @(posedge clk)if(!rst)begin
  if(dut.u_l2_unified.l2_req_valid_w && dut.u_l2_unified.l2_req_addr_w<32'h10000)$fatal(1,"Boot allocated in L2");
  if(audit_retire)passive_retired<=passive_retired+1;
  if(audit_start&&!audit_started)begin
   audit_started<=1;audit_cycle_begin<=audit_cycle;
   audit_csr_retired_begin<=audit_csr_retired;audit_retired_begin<=passive_retired;
  end
  if(audit_started&&!audit_stopped)begin
   if(dut.i_arvalid&&dut.i_arready)audit_i_ar<=audit_i_ar+1;
   if(dut.d_arvalid&&dut.d_arready)audit_d_ar<=audit_d_ar+1;
   if(dut.d_awvalid&&dut.d_awready)audit_d_aw<=audit_d_aw+1;
  end
  if(audit_stop&&!audit_stopped)begin
   if(!audit_started)$fatal(1,"audit stop without start");
   if(passive_retired-audit_retired_begin!=audit_csr_retired-audit_csr_retired_begin)
     $fatal(1,"passive retirement count disagrees with CSR delta");
   audit_stopped<=1;
   $display("ALIGNED_METRICS cycles=%0d retired=%0d csr_retired=%0d i_ar=%0d d_ar=%0d d_aw=%0d",
    audit_cycle-audit_cycle_begin,passive_retired-audit_retired_begin,
    audit_csr_retired-audit_csr_retired_begin,audit_i_ar,audit_d_ar,audit_d_aw);
  end
 end

endmodule
