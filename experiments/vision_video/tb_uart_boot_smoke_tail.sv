 localparam real BIT_NS=1000000000.0/921600;
 reg [7:0] stimulus[0:STIMULUS_BYTES-1];
 reg [7:0] expected_uart[0:60];
 integer lengths[0:PACKET_COUNT-1]='{PACKET_LENGTHS};
 reg [7:0] received[$];
 reg [7:0] byte_value;
 reg application=0,first_fetch=0;
 integer cycles=0,fetches=0,acks=0,naks=0,app_bytes=0,fd,raw;
 reg[31:0] expected;
 task send_byte(input [7:0] value);
  uart_rx=0;#(BIT_NS);
  for(integer b=0;b<8;b++)begin uart_rx=value[b];#(BIT_NS);end
  uart_rx=1;#(BIT_NS*2);
 endtask
 task response(input [7:0] value);
  reg[7:0] actual;
  wait(received.size()>0);actual=received.pop_front();
  if(actual!==value)$fatal(1,"Loader response actual=%02x expected=%02x PC=%h",actual,value,cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state);
  if(value==8'h79)acks++;else naks++;
 endtask
 initial begin
  $readmemh("stimulus.memh",stimulus);$readmemh("expected_uart.memh",expected_uart);
  raw=$fopen("raw_uart.bin","wb");fd=$fopen("application_uart.bin","wb");
  if(!fd||!raw)$fatal(1,"UART file open failed");
  for(integer i=0;i<16777216;i++)ram.mem[i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
  #100000;
  // Allow the receiver to finish the last BREAK framing-error byte.
  uart_rx=0;#(BIT_NS*32);uart_rx=1;#(BIT_NS*20);
  received.delete();
  begin
   integer offset=0;
   for(integer packet=0;packet<PACKET_COUNT;packet++)begin
    for(integer n=0;n<lengths[packet];n++)send_byte(stimulus[offset+n]);
    offset+=lengths[packet];
    response(packet==2?8'h1f:8'h79);
    if(packet==2&&cpu.loader_bytes_written!==0)$fatal(1,"Bad CRC committed SRAM bytes");
    if(packet==PACKET_COUNT-2&&cpu.loader_bytes_written!==IMAGE_BYTES)$fatal(1,"Loader byte coverage mismatch");
   end
  end
  application=1;
 end
 always @(posedge ui_clk)if(rst_n)begin
  cycles++;
  if(cpu.uart_break)$display("LOADER_BREAK time=%0t",$time);
  if(cpu.loader_entry_request)$display("LOADER_ENTRY time=%0t",$time);
  if(cpu.c_i_arvalid&&cpu.c_i_arready)begin
   if(!first_fetch)begin
    if(cpu.c_i_araddr!==32'h2000)$fatal(1,"Wrong original Boot entry");first_fetch=1;
   end
   fetches++;
  end
  if(cycles>=5000000)$fatal(1,"UART Boot timeout PC=%h ACK/NAK=%0d/%0d bytes=%0d AW/AR/B=%0d/%0d/%0d",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,acks,naks,cpu.loader_bytes_written,ram.aw_count,ram.ar_count,ram.b_count);
 end
 initial begin
  wait(rst_n);
  forever begin
   @(negedge uart_tx);#540;if(uart_tx!==0)$fatal(1,"UART start bit");
   for(integer b=0;b<8;b++)begin #1080;byte_value[b]=uart_tx;end
   #1080;if(uart_tx!==1)$fatal(1,"UART stop bit");
   $fwrite(raw,"%c",byte_value);$fflush(raw);
   if(!application)received.push_back(byte_value);
   else begin
    if(app_bytes>=61||byte_value!==expected_uart[app_bytes])$fatal(1,"Application UART mismatch byte=%0d actual=%02x expected=%02x",app_bytes,byte_value,expected_uart[app_bytes]);
    $fwrite(fd,"%c",byte_value);$fflush(fd);app_bytes++;
    if(app_bytes==61)begin
     if(!first_fetch||fetches<10||acks!=7||naks!=1||cpu.loader_bytes_written!=IMAGE_BYTES||ram.smoke_aw!=2048||ram.smoke_ar!=2048||ram.smoke_b!=2048||ram.aw_count!=ram.b_count)$fatal(1,"Required protocol coverage absent");
     for(integer i=0;i<1024;i++)begin
      expected=(32'h9e3779b9*i)^32'ha5c30000^32'hffffffff;
      for(integer b=0;b<4;b++)if(ram.mem['h820000+i*4+b]!==((expected>>(8*b))&255))$fatal(1,"Physical DDR data mismatch i=%0d b=%0d",i,b);
     end
     for(integer i=0;i<16;i++)if(ram.mem['h81fff0+i]!==8'ha5||ram.mem['h821000+i]!==8'ha5)$fatal(1,"DDR guard overwritten");
     fd=$fopen("qualification.done","w");$fwrite(fd,"RC2_UART_BOOT_DDR_PASS\n");$fclose(fd);
     $display("RC2_UART_BOOT_DDR_PASS cycles=%0d fetches=%0d ACK/NAK=%0d/%0d SRAM=%0d AW/AR/B=%0d/%0d/%0d smoke=%0d/%0d/%0d UART=%0d",cycles,fetches,acks,naks,cpu.loader_bytes_written,ram.aw_count,ram.ar_count,ram.b_count,ram.smoke_aw,ram.smoke_ar,ram.smoke_b,app_bytes);$finish(0);
    end
   end
  end
 end
endmodule
