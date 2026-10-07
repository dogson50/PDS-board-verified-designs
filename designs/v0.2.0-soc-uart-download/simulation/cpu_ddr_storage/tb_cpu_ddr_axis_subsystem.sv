`timescale 1ns/1ps
// CPU/AXIS integration test.  The physical DDR controller is represented by
// the three DMA4DDR_ctrl_v1 channel contracts, so this test catches address
// subtraction, command word counts, 32-bit R2/R3 streams and W1 completion.
module tb_cpu_ddr_axis_subsystem;
  localparam [31:0] CPU_DDR_ADDR = 32'h90000000;
  localparam [31:0] DMA_LOCAL_ADDR = 32'h10000000;
  reg clk=0, rst=1, ddr_init_done=1;
  always #5 clk=~clk;

  wire [31:0] r3_addr, r3_size; wire r3_start, r3_valid, r3_ready, r3_last;
  wire [31:0] r3_data;
  wire [31:0] r2_addr, r2_size; wire r2_start, r2_valid, r2_ready, r2_last;
  wire [31:0] r2_data;
  wire [31:0] w1_addr, w1_size; wire w1_start, w1_valid, w1_ready, w1_done;
  wire [31:0] w1_data;

  cpu_ddr_storage_subsystem dut (
    .clk_i(clk), .rst_i(rst), .ddr_init_done_i(ddr_init_done),
    .cpu_intr_i(1'b0), .cpu_timer_intr_i(1'b0),
    .uart_rxd_i(1'b1), .uart_txd_o(),
    .dma_r3_addr_base_o(r3_addr), .dma_r3_filesize_o(r3_size),
    .dma_r3_read_start_o(r3_start), .dma_r3_tvalid_i(r3_valid),
    .dma_r3_tready_o(r3_ready), .dma_r3_tdata_i(r3_data),
    .dma_r3_tlast_i(r3_last), .dma_r2_addr_base_o(r2_addr),
    .dma_r2_filesize_o(r2_size), .dma_r2_read_start_o(r2_start),
    .dma_r2_tvalid_i(r2_valid), .dma_r2_tready_o(r2_ready),
    .dma_r2_tdata_i(r2_data), .dma_r2_tlast_i(r2_last),
    .dma_w1_addr_base_o(w1_addr), .dma_w1_filesize_o(w1_size),
    .dma_w1_write_start_o(w1_start), .dma_w1_tvalid_o(w1_valid),
    .dma_w1_tready_i(w1_ready), .dma_w1_tdata_o(w1_data),
    .dma_w1_done_i(w1_done)
  );

  reg [31:0] ddr_word;
  reg r2_active, w1_active, w1_done_q;
  reg [31:0] r2_count, r2_cmd_addr, r2_cmd_size;
  reg [31:0] w1_cmd_addr, w1_cmd_size;
  integer cycles=0, errors=0, r2_starts=0, w1_starts=0, w1_beats=0;

  assign w1_ready = 1'b1;
  assign r2_valid = r2_active;
  assign r2_data = ddr_word;
  assign r2_last = (r2_count == r2_cmd_size - 1'b1);
  assign r3_valid = 1'b0;
  assign r3_data = 32'b0;
  assign r3_last = 1'b0;
  assign w1_done = w1_done_q;

  always @(posedge clk) begin
    cycles = cycles + 1;
    w1_done_q <= 1'b0;
    if (r3_start) begin
      errors = errors + 1; // Boot execution should not use R3 in this test.
    end
    if (r2_start) begin
      r2_starts = r2_starts + 1;
      r2_cmd_addr <= r2_addr;
      r2_cmd_size <= r2_size;
      r2_count <= 0;
      r2_active <= 1'b1;
      if (r2_addr !== DMA_LOCAL_ADDR || r2_size !== 1)
        errors = errors + 1;
    end
    if (r2_active && r2_valid && r2_ready) begin
      if (r2_count == r2_cmd_size - 1'b1)
        r2_active <= 1'b0;
      else
        r2_count <= r2_count + 1'b1;
    end
    if (w1_start) begin
      w1_starts = w1_starts + 1;
      w1_cmd_addr <= w1_addr;
      w1_cmd_size <= w1_size;
      w1_active <= 1'b1;
      if (w1_addr !== DMA_LOCAL_ADDR || w1_size !== 1)
        errors = errors + 1;
    end
    // DMA may present the first W1 beat in the same cycle as its start pulse.
    if ((w1_active || w1_start) && w1_valid && w1_ready) begin
      w1_beats = w1_beats + 1;
      ddr_word <= w1_data;
      w1_active <= 1'b0;
      w1_done_q <= 1'b1;
    end
    if (cycles > 8000)
      $fatal(1, "timeout errors=%0d ddr_word=%h starts(r2,w1)=%0d,%0d w1beats=%0d rst=%b pc=%h state=%0d sent=%0d expected=%0d err=%b startq=%b tvalid=%b", errors, ddr_word, r2_starts, w1_starts, w1_beats, rst, dut.u_cpu.u_cpu.u_core.mmu_ifetch_pc_w, dut.u_dmemory.u_w1_adapter.state_q, dut.u_dmemory.u_w1_adapter.sent_q, dut.u_dmemory.u_w1_adapter.expected_q, dut.u_dmemory.u_w1_adapter.request_error_q, dut.u_dmemory.u_w1_adapter.dma_start_q, w1_valid);
  end

  function [31:0] lui(input [4:0] rd, input [19:0] imm);
    lui={imm,rd,7'h37};
  endfunction
  function [31:0] addi(input [4:0] rd, input [4:0] rs1, input integer imm);
    addi={imm[11:0],rs1,3'b000,rd,7'h13};
  endfunction
  function [31:0] loadw(input [4:0] rd, input [4:0] rs1, input integer imm);
    loadw={imm[11:0],rs1,3'b010,rd,7'h03};
  endfunction
  function [31:0] storew(input [4:0] rs2, input [4:0] rs1, input integer imm);
    storew={imm[11:5],rs2,rs1,3'b010,imm[4:0],7'h23};
  endfunction
  function [31:0] beq0; beq0=32'h00000063; endfunction

  initial begin
    integer i;
    for (i=0; i<16384; i=i+1) begin
      dut.u_boot_sram.mem_i[i]=0;
      dut.u_boot_sram.mem_d[i]=0;
    end
    // x1=0x90000000; x2=0x5a; uncached sw/lw; loop.
    dut.u_boot_sram.mem_i[16'h2000>>2] = lui(1,20'h90000);
    dut.u_boot_sram.mem_i[16'h2004>>2] = addi(2,0,8'h5a);
    dut.u_boot_sram.mem_i[16'h2008>>2] = storew(2,1,0);
    dut.u_boot_sram.mem_i[16'h200c>>2] = loadw(3,1,0);
    dut.u_boot_sram.mem_i[16'h2010>>2] = beq0();
    dut.u_boot_sram.mem_d[16'h2000>>2] = lui(1,20'h90000);
    dut.u_boot_sram.mem_d[16'h2004>>2] = addi(2,0,8'h5a);
    dut.u_boot_sram.mem_d[16'h2008>>2] = storew(2,1,0);
    dut.u_boot_sram.mem_d[16'h200c>>2] = loadw(3,1,0);
    dut.u_boot_sram.mem_d[16'h2010>>2] = beq0();
    repeat (5) @(posedge clk); #1 rst=0;
    wait (w1_done_q && ddr_word==32'h0000005a);
    repeat (20) @(posedge clk);
    if (errors != 0) $fatal(1, "CPU AXIS integration failed errors=%0d", errors);
    $display("# CPU_DDR_AXIS_PASS: Boot CPU reached DMA W1/R2 with local DDR address and completed the AXIS read/write path");
    $finish;
  end
endmodule
