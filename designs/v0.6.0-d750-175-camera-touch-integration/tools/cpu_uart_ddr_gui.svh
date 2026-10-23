  reg [7:0] gui_application[0:GUI_APPLICATION_BYTES-1];
  reg [511:0] gui_uart_tail=0;
  integer gui_responses=0,gui_fetches=0;
  reg [7:0] gui_last_response=0;
  reg gui_loader_ready=0,gui_crc_ok=0,gui_scheduler=0;
  integer gui_start_cycle=0,gui_uart_bytes=0,gui_cycles=0;
  always @(posedge ui_clk) if(rst_n) begin
    gui_cycles=gui_cycles+1;
    if(cpu.u_cpu.core.fetch_logic_ctrls_3_up_Fetch_WORD_PC>=GUI_APPLICATION_ADDRESS &&
       cpu.u_cpu.core.fetch_logic_ctrls_3_up_Fetch_WORD_PC<GUI_APPLICATION_ADDRESS+32'h40000)
      gui_fetches=gui_fetches+1;
    if(cpu.app_tx_valid && cpu.app_tx_ready) begin
      if(gui_uart_bytes<128)$display("GUI_UART_BYTE cycle=%0d value=%h",gui_cycles,cpu.app_tx_data);
      gui_uart_bytes=gui_uart_bytes+1;
      gui_uart_tail={gui_uart_tail[503:0],cpu.app_tx_data};
      if(cpu.app_tx_data==8'h79 || cpu.app_tx_data==8'h1f) begin
        gui_responses=gui_responses+1;
        gui_last_response=cpu.app_tx_data;
      end
      if(gui_uart_tail[18*8-1:0]=={"DDR_LOADER_READY",8'h0d,8'h0a})gui_loader_ready=1;
      if(gui_uart_tail[39*8-1:0]=={"APP_DDR_LOAD_OK CRC_OK entry=84300000",8'h0d,8'h0a})gui_crc_ok=1;
      if(gui_uart_tail[26*8-1:0]=={"FREERTOS_SCHEDULER_START",8'h0d,8'h0a})gui_scheduler=1;
      if(gui_uart_tail[18*8-1:0]=="FREERTOS_EXCEPTION" ||
         gui_uart_tail[24*8-1:0]=={"APP_DDR_LOAD_FAIL trap",8'h0d,8'h0a})
        $fatal(1,"DDR loader or GUI firmware exception");
    end
    if(gui_start_cycle!=0 && !gui_loader_ready && gui_cycles-gui_start_cycle>500000)
      $fatal(1,"DDR loader ready timeout pc=%h uart_tail=%h cpu_reset=%b uart_bytes=%0d",
             cpu.u_cpu.core.fetch_logic_ctrls_3_up_Fetch_WORD_PC,gui_uart_tail,cpu.cpu_rst_i,gui_uart_bytes);
    if(gui_scheduler) begin
      if(!gui_crc_ok || gui_fetches<10)$fatal(1,"vacuous DDR GUI progress");
      $display("GUI_DDR_BOOT_PASS application_bytes=%0d ddr_fetch_cycles=%0d cpu_cycles=%0d",GUI_APPLICATION_BYTES,gui_fetches,gui_cycles);
      $finish;
    end
  end

  task gui_packet(input [7:0] command,input [31:0] address,input integer offset,input integer length);
    integer prior;
    reg [31:0] crc;
    begin
      prior=gui_responses;
      loader_uart_byte("X");loader_uart_byte("S");loader_uart_byte("D");loader_uart_byte("1");
      loader_crc=32'hffffffff;loader_body_byte(command);
      for(integer k=0;k<4;k=k+1)loader_body_byte(address[k*8+:8]);
      for(integer k=0;k<4;k=k+1)loader_body_byte(length[k*8+:8]);
      for(integer k=0;k<length;k=k+1)loader_body_byte(gui_application[offset+k]);
      crc=~loader_crc;
      for(integer k=0;k<4;k=k+1)loader_uart_byte(crc[k*8+:8]);
      wait(gui_responses>prior);
      if(gui_last_response!==8'h79)$fatal(1,"XSD1 response=%h command=%0d",gui_last_response,command);
      repeat(LOADER_DIVISOR*12)@(negedge ui_clk);
    end
  endtask

  task gui_load_application;
    integer fd,count,length;
    begin
      fd=$fopen("GUI_APPLICATION_PATH","rb");
      if(!fd)$fatal(1,"missing compiled GUI application");
      count=$fread(gui_application,fd);$fclose(fd);
      if(count!=GUI_APPLICATION_BYTES)$fatal(1,"GUI application size mismatch");
      gui_start_cycle=gui_cycles;
      wait(gui_loader_ready);
      $display("GUI_SECOND_STAGE_READY");
      gui_packet(4,0,0,0);
      if(GUI_BULK_PRELOAD)begin
        for(integer index=0;index<count;index=index+1)
          ram.mem[(GUI_APPLICATION_ADDRESS+index)%1048576]=gui_application[index];
        $display("GUI_DDR_MODEL_PRELOADED bytes=%0d; full UART transfer NOT covered",count);
      end
      for(integer offset=0;offset<count;offset=offset+1024)begin
        length=(count-offset>1024)?1024:count-offset;
        if(!GUI_BULK_PRELOAD || offset==0 || offset+length==count)
          gui_packet(1,GUI_APPLICATION_ADDRESS+offset,offset,length);
        if(offset%8192==0)begin $display("GUI_DDR_LOAD_PROGRESS bytes=%0d/%0d",offset+length,count);$fflush();end
      end
      gui_packet(2,0,0,0);
      $display("GUI_DDR_RUN_ACK_PASS");
    end
  endtask
