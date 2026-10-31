 assign npu_wr_ready_i=0;assign npu_wr_rsp_valid_i=0;
 assign npu_rd_ready_i=0;assign npu_rd_rsp_valid_i=0;assign npu_rd_data_i=0;
 assign nw_req_o=0;assign nw_addr_o=0;assign nw_beats_o=0;assign nw_data_o=0;assign nw_strb_o=0;
 assign nr_req_o=0;assign nr_addr_o=0;assign nr_beats_o=0;
 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;
 integer cycles=0,fetches=0,fd,uart_bytes=0;
 reg first_fetch=0;
 reg [7:0] byte_value;
 string text="";
 initial begin
  fd=$fopen("boot_uart.bin","wb");
  if(!fd)$fatal(1,"UART output capture open failed");
  for(integer i=0;i<8388608;i=i+1)ram.mem[i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always @(posedge ui_clk) if(rst_n)begin
  cycles=cycles+1;
  if(cpu.c_i_arvalid&&cpu.c_i_arready)begin
   if(!first_fetch)begin
    if(cpu.c_i_araddr!==32'h00002000)$fatal(1,"Wrong reset fetch %h",cpu.c_i_araddr);
    first_fetch=1;
    $display("RC_BOOT_RESET_FETCH addr=%h",cpu.c_i_araddr);
   end
   fetches=fetches+1;
  end
  if(cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==4'd9&&
     cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception)
   $fatal(1,"Boot exception PC=%h cause=%0d tval=%h",
    cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_pc,
    cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code,
    cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_tval);
  if(cycles>=1000000)$fatal(1,"Boot prefix timeout PC=%h UART=%0d fetch=%0d",
   cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,uart_bytes,fetches);
 end
 // Decode the external pin independently from the CPU's MMIO write values.
 initial begin
  wait(rst_n);
  forever begin
   @(negedge uart_tx);
   #(540); // half of 135 clocks at 125MHz
   if(uart_tx!==0)$fatal(1,"UART start bit");
   for(integer bit_index=0;bit_index<8;bit_index=bit_index+1)begin
    #(1080);byte_value[bit_index]=uart_tx;
   end
   #(1080);
   if(uart_tx!==1)$fatal(1,"UART stop bit");
   $fwrite(fd,"%c",byte_value);$fflush(fd);
   uart_bytes=uart_bytes+1;text={text,byte_value};
   $display("RC_BOOT_UART index=%0d value=%02h",uart_bytes,byte_value);
   if(text.len()>=13&&text.substr(text.len()-13,text.len()-1)=="FREERTOS_BOOT")begin
    if(!first_fetch||fetches<10)$fatal(1,"Insufficient real Boot fetch coverage");
    $fclose(fd);
    $display("RC_BOOT_PREFIX_PASS cycles=%0d bytes=%0d fetches=%0d",cycles,uart_bytes,fetches);
    fd=$fopen("qualification.done","w");$fwrite(fd,"RC_BOOT_PREFIX_PASS\n");$fclose(fd);
    $finish(0);
   end
  end
 end
endmodule
