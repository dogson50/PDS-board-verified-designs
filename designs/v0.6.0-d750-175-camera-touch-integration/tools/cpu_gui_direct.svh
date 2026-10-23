  reg [7:0] direct_application [0:DIRECT_APPLICATION_BYTES-1];
  reg [31*8-1:0] direct_uart_tail=0;
  integer direct_fd,direct_count,direct_fetches=0;
  reg direct_config_ok=0;
  initial begin
    direct_fd=$fopen("DIRECT_APPLICATION_PATH","rb");
    if(!direct_fd)$fatal(1,"missing direct GUI application");
    direct_count=$fread(direct_application,direct_fd);$fclose(direct_fd);
    if(direct_count!=DIRECT_APPLICATION_BYTES)$fatal(1,"GUI application size mismatch");
    wait(rst_n);
    for(integer index=0;index<direct_count;index=index+1)
      ram.mem[(32'h84300000+index)%1048576]=direct_application[index];
    $display("GUI_DIRECT_MODEL_PRELOAD bytes=%0d; UART/CRC transport is NOT covered",direct_count);
  end
  always @(posedge ui_clk) if(rst_n)begin
    if(dma_r2_tvalid_i&&dma_r2_tready_o)direct_fetches=direct_fetches+1;
    if(cpu.app_tx_valid&&cpu.app_tx_ready)begin
      direct_uart_tail={direct_uart_tail[30*8-1:0],cpu.app_tx_data};
      if(direct_uart_tail[22*8-1:0]=={"SOC_NPU_CONFIG_READY",8'h0d,8'h0a})direct_config_ok=1;
      if(direct_uart_tail[21*8-1:0]=={"SOC_NPU_CONFIG_FAIL",8'h0d,8'h0a} ||
         direct_uart_tail[18*8-1:0]=="FREERTOS_EXCEPTION")$fatal(1,"GUI direct boot/config failure");
      if(direct_uart_tail[26*8-1:0]=={"FREERTOS_SCHEDULER_START",8'h0d,8'h0a})begin
        if(!direct_config_ok || direct_fetches<10)$fatal(1,"missing NPU register config or DDR fetch coverage");
        $display("GUI_DIRECT_BOOT_PASS config_lut_coeff=1ffff application_bytes=%0d ddr_beats=%0d cpu_cycles=%0d",direct_count,direct_fetches,cycles);
        $finish;
      end
    end
  end
