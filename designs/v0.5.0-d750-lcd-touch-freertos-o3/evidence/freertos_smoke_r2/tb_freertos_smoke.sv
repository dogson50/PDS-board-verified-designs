`timescale 1ns/1ps
// Restored real CPU/cache/Boot SRAM/interconnect/peripheral regression.
// No RTL forces, zero-latency bus substitutes, or clock/constraint changes.
module tb_freertos_smoke;
  localparam CACHED_BOOT=1;
  reg clk = 0;
  reg rst = 1;
  always #2.94117647 clk = !clk;
  reg rx=1; reg touch_pin=1;
  wire [7:0] led;
  wire uart_tx;
  wire sdclk;
  tri1 sdcmd;
  tri1 [3:0] sddat;
  cpu_ddr_storage_subsystem #(
    .RESET_VECTOR_ADDR(32'h2000), .BOOT_INIT_FILE("smoke.memh"),
    .PERIPHERAL_RESET_SEPARATE(1), 
    .UART_CLOCK_HZ(170000000), .UART_BAUD_RATE(921600),
    .SD_CLOCK_HZ(170000000), .SD_DATA_CLK_HZ(50000000), .SD_IO_PIPELINE(1),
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
    .touch_int_i(touch_pin), .cpu_intr_i(1'b0), .cpu_timer_intr_i(1'b0),
    .led_bus_value_o(led), .led_bus_override_o(), .uart_rxd_i(rx), .uart_txd_o(uart_tx),
    .sdclk_o(sdclk), .sdcmd_io(sdcmd), .sddat_io(sddat),
    .dma_r3_tvalid_i(1'b0), .dma_r3_tdata_i(32'b0), .dma_r3_tlast_i(1'b0),
    .dma_r2_tvalid_i(1'b0), .dma_r2_tdata_i(32'b0), .dma_r2_tlast_i(1'b0),
    .dma_w1_tready_i(1'b1), .dma_w1_done_i(1'b0), .dma_w1_error_i(1'b0),
    .dma_w2_tready_i(1'b1), .dma_w2_done_i(1'b0), .dma_w2_error_i(1'b0)
  );




 initial begin repeat(30)@(negedge clk);rst=0;end
 integer ticks=0;reg previous_mtip=0;
 initial begin
  repeat(11)begin
   repeat(170000)@(negedge clk);
   $display("PROGRESS time=%d ticks=%d led=%h iaddr=%h daddr=%h",dut.d2el_time,ticks,led,dut.c_i_araddr,dut.c_d_araddr);
  end
 end
 always @(posedge clk) if(!rst)begin
  previous_mtip<=dut.machine_timer_irq;
  if(dut.machine_timer_irq && !previous_mtip)ticks<=ticks+1;
 end
 initial begin
  wait(led==8'ha5 || led==8'hee);
  if(led==8'hee)$fatal(1,"FreeRTOS exception/context failure");
  if(ticks<5)$fatal(1,"insufficient MTIP deadlines %d",ticks);
  $display("PASS D750 FreeRTOS: production kernel/port/timer, two tasks, yield, vTaskDelay, stack/context guards, >=5 real 1kHz MTIP ticks (%d)",ticks);$finish;
 end
 initial begin repeat(1800000)@(negedge clk);$fatal(1,"FreeRTOS timeout led=%h ticks=%d",led,ticks);end
endmodule
