 // SIM_ONLY real-weight preload, exclusively a CPU/DDR readback cost test.
 reg [7:0] expected[0:4095];
 integer cycles=0,start_cycle=0,stop_cycle=0,start_ar=0,end_ar=0;
 integer reads=0,fd,expected_reads;
 reg [31:0] previous=0,observed_crc=0;
 reg started=0,stopped=0,corrupt=0;
 initial begin
  corrupt=$test$plusargs("corrupt");
  if(!$value$plusargs("expected_reads=%d",expected_reads))$fatal(1,"Missing read budget");
  $readmemh("expected.memh",expected);
  for(integer i=0;i<1048576;i++)ram.mem[i]=8'h5a;
  for(integer i=0;i<4096;i++)ram.mem['h20600+i]=expected[i];
  if(corrupt)ram.mem['h20611]=ram.mem['h20611]^1;
  repeat(12)@(negedge ui_clk);rst_n=1;
 end
 always @(posedge ui_clk)begin
  #1;cycles=cycles+1;
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
    marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!==previous)begin
   $display("CRC_CPU_MARKER cycles=%0d value=%h",cycles,marker);$fflush();
   if(marker===32'h55000001)begin
    if(started)$fatal(1,"Repeated start");
    started=1;start_cycle=cycles;start_ar=ram.ar_count;
   end else if(marker===32'h55000002)begin
    if(!started||stopped)$fatal(1,"Completion ordering");
    stopped=1;stop_cycle=cycles;end_ar=ram.ar_count;
   end else if(stopped&&previous===32'h55000002)observed_crc=marker;
   previous=marker;
  end
  if(dma_r2_read_start_o)begin
   if(!started||stopped||dma_r2_addr_base_o<32'h14020600||
       dma_r2_addr_base_o>=32'h14021600)$fatal(1,"Out-of-range DDR read %h",dma_r2_addr_base_o);
   reads=reads+1;
  end
  if(dma_w2_write_start_o||dma_w1_write_start_o||dma_r3_read_start_o||
     npu_wr_valid_o||npu_rd_valid_o)$fatal(1,"Unexpected SD/write/NPU traffic");
  if(marker===32'h600d5500||marker===32'hbad05506)begin
   if(!stopped||reads!=expected_reads||end_ar-start_ar!=reads||
       ram.aw_count!=0||ram.b_count!=0)$fatal(1,"Incomplete CPU/AXI coverage reads=%0d ar=%0d",reads,end_ar-start_ar);
   if((corrupt&&marker!==32'hbad05506)||(!corrupt&&marker!==32'h600d5500))
     $fatal(1,"CRC result mismatch corrupt=%0d crc=%h",corrupt,observed_crc);
   fd=$fopen("metrics.json","w");
   $fwrite(fd,"{\"cycles\":%0d,\"crc_cycles\":%0d,\"reads\":%0d,\"axi_ar\":%0d,\"crc32\":\"%08h\",\"corrupt_rejected\":%0d}\n",
       cycles,stop_cycle-start_cycle,reads,end_ar-start_ar,observed_crc,corrupt);
   $fclose(fd);
   fd=$fopen("qualification.done","w");$fwrite(fd,"CPU_CRC32_READBACK_PASS\n");$fclose(fd);
   $display("CPU_CRC32_READBACK_PASS cycles=%0d crc_cycles=%0d reads=%0d",cycles,stop_cycle-start_cycle,reads);
   $finish;
  end else if(marker[31:16]===16'hbad0)$fatal(1,"CPU exception %h",marker);
  if(cycles>6000000)$fatal(1,"CPU CRC timeout marker=%h",marker);
 end
endmodule
