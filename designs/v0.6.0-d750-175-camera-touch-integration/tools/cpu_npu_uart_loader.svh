  localparam LOADER_DIVISOR=150000000/921600;
  reg loader_rx=1;
  reg [7:0] loader_image[0:65535];
  integer loader_responses=0;
  reg [7:0] loader_last_response=0;
  reg [31:0] loader_crc;
  always @(posedge ui_clk) if(rst_n) begin
    if(cpu.loader_tx_valid && cpu.loader_tx_ready) begin
      loader_responses=loader_responses+1;
      loader_last_response=cpu.loader_tx_data;
    end
    if(cpu.loader_route && !cpu.cpu_rst_i)
      $fatal(1,"UART loader owns fabric without CPU reset");
  end
  function [31:0] loader_crc_byte(input [31:0] previous,input [7:0] value);
    reg [31:0] c;
    begin
      c=previous^value;
      for(integer k=0;k<8;k=k+1)c=c[0]?((c>>1)^32'hedb88320):(c>>1);
      loader_crc_byte=c;
    end
  endfunction
  task loader_uart_byte(input [7:0] value);
    begin
      @(negedge ui_clk);loader_rx=0;
      repeat(LOADER_DIVISOR)@(negedge ui_clk);
      for(integer k=0;k<8;k=k+1)begin
        loader_rx=value[k];repeat(LOADER_DIVISOR)@(negedge ui_clk);
      end
      loader_rx=1;repeat(LOADER_DIVISOR)@(negedge ui_clk);
    end
  endtask
  task loader_body_byte(input [7:0] value);
    begin loader_uart_byte(value);loader_crc=loader_crc_byte(loader_crc,value);end
  endtask
  task loader_header(input [7:0] command,input [31:0] address,input [31:0] length);
    begin
      loader_uart_byte(8'h55);loader_uart_byte(8'haa);
      loader_uart_byte(8'h5a);loader_uart_byte(8'ha5);
      loader_crc=32'hffffffff;loader_body_byte(command);
      for(integer k=0;k<4;k=k+1)loader_body_byte(address[k*8+:8]);
      for(integer k=0;k<4;k=k+1)loader_body_byte(length[k*8+:8]);
    end
  endtask
  task loader_finish(input integer prior,input [7:0] expected);
    reg [31:0] crc;
    begin
      crc=~loader_crc;
      for(integer k=0;k<4;k=k+1)loader_uart_byte(crc[k*8+:8]);
      wait(loader_responses>prior);
      if(loader_last_response!==expected)
        $fatal(1,"UART loader response=%h expected=%h",loader_last_response,expected);
      repeat(LOADER_DIVISOR*12)@(negedge ui_clk);
    end
  endtask
  initial begin : real_uart_load
    integer fd,count,prior,length;
    fd=$fopen("LOADER_BINARY_PATH","rb");
    if(!fd)$fatal(1,"missing SRAM loader image");
    count=$fread(loader_image,fd);$fclose(fd);
    if(count!=LOADER_BINARY_BYTES)$fatal(1,"SRAM loader image length mismatch");
    wait(rst_n);repeat(1000)@(negedge ui_clk);
    loader_rx=0;repeat(LOADER_DIVISOR*13)@(negedge ui_clk);
    loader_rx=1;repeat(LOADER_DIVISOR*15)@(negedge ui_clk);
    prior=loader_responses;loader_header(4,0,0);loader_finish(prior,8'h79);
    if(!cpu.cpu_rst_i || cpu.loader_cpu_run)$fatal(1,"UART loader did not halt CPU");
    $display("UART_GUI_BOOT_HANDOFF_PASS responses=%0d",loader_responses);
    for(integer offset=0;offset<count;offset=offset+256)begin
      length=(count-offset>256)?256:count-offset;
      prior=loader_responses;loader_header(1,offset,length);
      for(integer k=0;k<length;k=k+1)loader_body_byte(loader_image[offset+k]);
      loader_finish(prior,8'h79);
      if(offset%2048==0)$display("UART_LOAD_PROGRESS bytes=%0d/%0d",offset+length,count);
    end
    for(integer index=0;index<(count+3)/4;index=index+1)begin
      for(integer lane=0;lane<4;lane=lane+1)if(index*4+lane<count)begin
        if(cpu.u_boot_sram.mem_i[index][lane*8+:8]!==loader_image[index*4+lane] ||
           cpu.u_boot_sram.mem_d[index][lane*8+:8]!==loader_image[index*4+lane])
          $fatal(1,"UART SRAM I/D mismatch byte=%h",index*4+lane);
      end
    end
    $display("UART_SRAM_IMAGE_PASS bytes=%0d copies=2 crc_ack=1",count);
    prior=loader_responses;loader_header(2,0,0);loader_finish(prior,8'h79);
    $display("UART_RUN_HANDOFF_PASS");
  end
