 reg[7:0] expected[0:1535];
 reg corrupt_zero=0,changed=0;
 integer cycles=0,sd_starts=0,sd_done=0,read_starts=0,zero_words=0,zero_stream_words=0,zero_commands=0;
 reg[31:0]previous=0;
 task automatic complete(input string tag);
  integer f;
  begin
   f=$fopen("qualification.done","w");$fwrite(f,"%s\n",tag);$fclose(f);
   f=$fopen("metrics.json","w");
   $fwrite(f,"{\"cycles\":%0d,\"sd_commands\":%0d,\"sectors\":%0d,\"sd_dma\":%0d,\"sd_done\":%0d,\"cpu_zero_words\":%0d,\"cpu_zero_stream_words\":%0d,\"cpu_zero_commands\":%0d,\"cpu_reads\":%0d,\"aw\":%0d,\"b\":%0d,\"ar\":%0d}\n",
    cycles,card_commands,card_sectors,sd_starts,sd_done,zero_words,zero_stream_words,zero_commands,read_starts,ram.aw_count,ram.b_count,ram.ar_count);
   $fclose(f);$display("%s",tag);$finish;
  end
 endtask
 initial begin
  $readmemh("expected.memh",expected);
  inject_write_error=$test$plusargs("inject_bresp");
  corrupt_zero=$test$plusargs("corrupt_zero");
  for(integer i=0;i<1048576;i++)ram.mem[i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always@(posedge ui_clk)if(rst_n)begin
  cycles=cycles+1;
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
   marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!==previous)begin
   $display("CPU_FATFS_MARKER cycle=%0d value=%h",cycles,marker);previous=marker;$fflush();
  end
  if(npu_wr_valid_o||npu_rd_valid_o||dma_r3_read_start_o)
   $fatal(1,"Unexpected NPU or DDR instruction request in loader-only test");
  if(dma_w2_write_start_o)begin
   if(sd_starts>=2||dma_w2_addr_base_o!==(32'h14020600+sd_starts*512)||dma_w2_filesize_o!=128)
    $fatal(1,"Incorrect FatFs payload DMA addr=%h words=%0d",dma_w2_addr_base_o,dma_w2_filesize_o);
   sd_starts=sd_starts+1;
  end
  if(dma_w2_done_i)begin
   sd_done=sd_done+1;
   if(ram.b_count+int'(ram.bvalid&&ram.bready)!=ram.aw_count)
    $fatal(1,"SD DMA completion precedes B response");
  end
  if(dma_w1_write_start_o)begin
   if(dma_w1_addr_base_o<32'h14020a00||
      dma_w1_addr_base_o+dma_w1_filesize_o*4>32'h14020c00)
    $fatal(1,"CPU ZERO write outside declared span addr=%h",dma_w1_addr_base_o);
   zero_commands=zero_commands+1;
   zero_stream_words=zero_stream_words+dma_w1_filesize_o;
  end
  // The production adapter pads each scalar store to a256-bit DMA line.
  // Only accepted nonzero-strobe words actually initialize DDR bytes.
  if(dma_w1_tvalid_o&&dma_w1_tready_i&&(|dma_w1_tstrb_o))begin
   if(dma_w1_tstrb_o!==4'hf||dma_w1_tdata_o!==0)
    $fatal(1,"CPU ZERO stream wrote nonzero data or partial word");
   zero_words=zero_words+1;
  end
  if(dma_r2_read_start_o)begin
   read_starts=read_starts+1;
   if(dma_r2_addr_base_o<32'h14020600||
      dma_r2_addr_base_o+dma_r2_filesize_o*4>32'h14020c00)
    $fatal(1,"CPU CRC read outside uncached slice addr=%h",dma_r2_addr_base_o);
   if(corrupt_zero&&!changed)begin
    if(zero_words!=128||ram.mem[20'h20a11]!==0)$fatal(1,"ZERO not actually initialized before injection");
    ram.mem[20'h20a11]=1;changed=1;
   end
  end
  if(inject_write_error&&marker===32'hbad05205)begin
   if(sd_starts!=1||sd_done!=1||zero_words||read_starts||ram.aw_count!=ram.b_count)
    $fatal(1,"Vacuous FatFs DMA error qualification");
   complete("CPU_FATFS_SEGMENT_BRESP_REJECT_PASS");
  end else if(corrupt_zero&&marker===32'hbad05206)begin
   if(!changed||zero_words!=128||read_starts==0||sd_done!=2)
    $fatal(1,"Vacuous ZERO corruption qualification");
   complete("CPU_FATFS_SEGMENT_ZERO_CRC_REJECT_PASS");
  end else if(marker[31:16]===16'hbad0)$fatal(1,"CPU/FatFs failure marker=%h",marker);
  else if(marker===32'h600d5200)begin
   if(inject_write_error||corrupt_zero||card_sectors<6||sd_starts!=2||sd_done!=2||
      zero_words!=128||zero_stream_words!=1024||zero_commands!=128||read_starts==0||ram.aw_count!=ram.b_count)
    $fatal(1,"Vacuous CPU FatFs segment PASS sd=%0d done=%0d zero=%0d padded=%0d commands=%0d reads=%0d aw=%0d b=%0d sectors=%0d",
     sd_starts,sd_done,zero_words,zero_stream_words,zero_commands,read_starts,ram.aw_count,ram.b_count,card_sectors);
   for(integer i=0;i<1536;i++)if(ram.mem[20'h20600+i]!==expected[i])
    $fatal(1,"Reconstructed model byte mismatch offset=%0d",i);
   for(integer i=0;i<32;i++)if(ram.mem[20'h205e0+i]!==8'ha5||ram.mem[20'h20c00+i]!==8'ha5)
    $fatal(1,"Model write crossed slice boundary");
   complete("CPU_FATFS_SEGMENT_DDR_CRC_PASS");
  end
  if(cycles>8000000)$fatal(1,"CPU FatFs timeout marker=%h commands=%0d sectors=%0d",marker,card_commands,card_sectors);
 end
endmodule
