`timescale 1ns/1ps
// Restored real CPU/cache/Boot SRAM/interconnect/peripheral regression.
// No RTL forces, zero-latency bus substitutes, or clock/constraint changes.
module tb_boot_reload;
  localparam CACHED_BOOT=1;
  reg clk = 0;
  reg rst = 1;
  always #2.5 clk = !clk;
  reg rx=1;
  wire [7:0] led;
  wire uart_tx;
  wire sdclk;
  tri1 sdcmd;
  tri1 [3:0] sddat;
  cpu_ddr_storage_subsystem #(
    .RESET_VECTOR_ADDR(32'h2000), .BOOT_INIT_FILE("tests/reload_v1.memh"),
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
    .led_bus_value_o(led), .led_bus_override_o(), .uart_rxd_i(rx), .uart_txd_o(uart_tx),
    .sdclk_o(sdclk), .sdcmd_io(sdcmd), .sddat_io(sddat),
    .dma_r3_tvalid_i(1'b0), .dma_r3_tdata_i(32'b0), .dma_r3_tlast_i(1'b0),
    .dma_r2_tvalid_i(1'b0), .dma_r2_tdata_i(32'b0), .dma_r2_tlast_i(1'b0),
    .dma_w1_tready_i(1'b1), .dma_w1_done_i(1'b0), .dma_w1_error_i(1'b0),
    .dma_w2_tready_i(1'b1), .dma_w2_done_i(1'b0), .dma_w2_error_i(1'b0)
  );

 localparam DIVISOR=200000000/921600;
 integer cycles=0,responses=0;reg [7:0] last_response=0;reg [31:0] crc;
 reg [7:0] image[0:23];integer version=1,cache_reads=0;
 always @(posedge clk)if(!rst)begin
  cycles++;
  if(cycles>2000000)$fatal(1,"reload timeout led=%h loader=%h",led,dut.loader_status);
  if(dut.loader_tx_valid&&dut.loader_tx_ready)begin responses++;last_response=dut.loader_tx_data;end
  if(dut.loader_route&&!dut.cpu_rst_i)$fatal(1,"loader acquired fabric before CPU reset");
  if(dut.u_l2_unified.l2_req_valid_w&&dut.u_l2_unified.l2_req_addr_w<32'h10000)$fatal(1,"Boot allocated in L2");
  if(dut.d_arvalid&&dut.d_arready&&dut.d_araddr==32'h4000)begin
   if(dut.d_arlen!=7)$fatal(1,"Boot data was uncached");cache_reads++;
  end
 end
 function [31:0] crc32_byte(input [31:0] c0,input [7:0] b);
  reg [31:0] c;begin c=c0^b;for(integer k=0;k<8;k++)c=c[0]?((c>>1)^32'hedb88320):(c>>1);crc32_byte=c;end
 endfunction
 task automatic uart_byte(input [7:0] b);
  begin
   @(negedge clk);rx=0;repeat(DIVISOR)@(negedge clk);
   for(integer k=0;k<8;k++)begin rx=b[k];repeat(DIVISOR)@(negedge clk);end
   rx=1;repeat(DIVISOR)@(negedge clk);
  end
 endtask
 task automatic crc_byte(input [7:0] b);begin uart_byte(b);crc=crc32_byte(crc,b);end endtask
 task automatic header(input [7:0] cmd,input [31:0] addr,input [31:0] bytes);
  begin
   uart_byte(8'h55);uart_byte(8'haa);uart_byte(8'h5a);uart_byte(8'ha5);crc=32'hffffffff;
   crc_byte(cmd);
   for(integer k=0;k<4;k++)crc_byte(addr[k*8+:8]);
   for(integer k=0;k<4;k++)crc_byte(bytes[k*8+:8]);
  end
 endtask
 task automatic finish_frame(input bit bad,input [7:0] expect_response,input integer prior);
  reg [31:0] c;
  begin
   c=~crc;if(bad)c=c^1;
   for(integer k=0;k<4;k++)uart_byte(c[k*8+:8]);
   wait(responses>prior);if(last_response!==expect_response)$fatal(1,"loader response %h expected %h",last_response,expect_response);
   repeat(DIVISOR*12)@(negedge clk);
  end
 endtask
 task automatic write_data(input [31:0] data,input bit bad);
  integer prior;
  begin
   prior=responses;header(1,32'h4000,4);
   for(integer k=0;k<4;k++)crc_byte(data[k*8+:8]);
   finish_frame(bad,bad?8'h1f:8'h79,prior);
  end
 endtask
 task automatic reload(input integer ver,input [31:0] data,input [31:0] expected);
  integer prior;reg [31:0] old_data;
  begin
   old_data=dut.u_boot_sram.mem_d[4096];
   rx=0;repeat(DIVISOR*13)@(negedge clk);rx=1;repeat(DIVISOR*15)@(negedge clk);
   prior=responses;header(4,0,0);finish_frame(0,8'h79,prior);
   if(!dut.cpu_rst_i||dut.loader_cpu_run)$fatal(1,"CPU not stopped for download");
   write_data(32'hdeadbeef,1);
   if(dut.u_boot_sram.mem_d[4096]!==old_data)$fatal(1,"bad CRC modified memory");
   begin
    integer fd,c;string path;
    path=$sformatf("tests/reload_v%0d.bin",ver);fd=$fopen(path,"rb");if(!fd)$fatal(1,"missing image");
    for(integer k=0;k<24;k++)begin c=$fgetc(fd);image[k]=c;end
    $fclose(fd);
   end
   prior=responses;header(1,32'h2000,24);
   for(integer k=0;k<24;k++)crc_byte(image[k]);finish_frame(0,8'h79,prior);
   write_data(data,0);
   prior=responses;header(2,0,0);finish_frame(0,8'h79,prior);
   wait(led==expected[7:0]);repeat(3000)@(negedge clk);
   if(led!==expected[7:0])$fatal(1,"unstable reloaded program");
   $display("BOOT_RELOAD_VERSION_PASS version=%0d led=%h",ver,led);
  end
 endtask
 initial begin
  repeat(30)@(negedge clk);rst=0;
  wait(led==8'h33);repeat(3000)@(negedge clk);
  reload(2,32'h33334444,32'h33334444^32'h222);
  reload(3,32'h55556666,32'h55556666^32'h333);
  if(cache_reads!=3)$fatal(1,"Boot D-cache failed to retain each image reads=%0d",cache_reads);
  $display("BOOT_RELOAD_PASS versions=3 bad_CRC=2 real_UART=1 cache_line_fills=%0d cycles=%0d",cache_reads,cycles);$finish;
 end
endmodule
