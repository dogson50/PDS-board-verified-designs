`timescale 1ns/1ps
// Restored real CPU/cache/Boot SRAM/interconnect/peripheral regression.
// No RTL forces, zero-latency bus substitutes, or clock/constraint changes.
module tb_d750_irq_timer_cpu;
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
    .RESET_VECTOR_ADDR(32'h2000), .BOOT_INIT_FILE("irq_timer_cpu.memh"),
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



    task uart_byte(input [7:0] data);
        begin
            rx=0;repeat(184)@(negedge clk);
            for(integer i=0;i<8;i=i+1)begin rx=data[i];repeat(184)@(negedge clk);end
            rx=1;repeat(184)@(negedge clk);
        end
    endtask
    initial begin
        repeat(30)@(negedge clk);rst=0;
        wait(dut.u_touch_irq.ready_o);repeat(100)@(negedge clk);touch_pin=0;
        wait(dut.u_irq_controller.active_depth_q!=0);
        wait(dut.u_irq_controller.active_depth_q==0);
        repeat(1500)@(negedge clk);
        if(dut.irq_pending!=0)$fatal(1,"held falling-edge touch retriggered");
        touch_pin=1;repeat(500)@(negedge clk);touch_pin=0;
        repeat(1500)@(negedge clk);uart_byte(8'h63);
    end
    initial begin
        wait(led==8'ha5 || led==8'hee);
        if(led==8'hee)$fatal(1,"D750 CPU trap/register/claim/timer failure");
        repeat(100)@(negedge clk);
        if(dut.irq_pending!=0 || dut.u_irq_controller.active_depth_q!=0)$fatal(1,"IRQ not drained");
        $display("PASS actual D750 Vexii CPU: L2 CSR, LCD MMIO, 2 touch IRQ2, UART IRQ0, >=3 MTIP, claim/EOI/mret");$finish;
    end
    initial begin repeat(200000)@(negedge clk);$fatal(1,"CPU timeout led=%h pending=%h",led,dut.irq_pending);end
endmodule
