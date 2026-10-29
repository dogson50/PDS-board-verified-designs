 wire[31:0]card_commands,card_sectors;
 sd_file_card_model card(.clk(sd_clk),.rst_n(rst_n),.cmd(sd_cmd),.dat(sd_dat),
                         .commands(card_commands),.sectors(card_sectors));
 reg[7:0]expected[0:8191];
 integer cycles=0,starts=0,done=0,words=0,reads=0,fd;
 reg[31:0]previous=0;
 reg corrupt=0,changed=0;
 task automatic complete(input string tag);
  fd=$fopen("metrics.json","w");
  $fwrite(fd,"{\"cycles\":%0d,\"commands\":%0d,\"sectors\":%0d,\"sd_dma_starts\":%0d,\"sd_dma_done\":%0d,\"written_words\":%0d,\"cpu_crc_reads\":%0d,\"axi_aw\":%0d,\"axi_b\":%0d,\"axi_ar\":%0d}\n",
   cycles,card_commands,card_sectors,starts,done,words,reads,ram.aw_count,ram.b_count,ram.ar_count);
  $fclose(fd);
  fd=$fopen("qualification.done","w");$fwrite(fd,"%s\n",tag);$fclose(fd);
  $display("%s cycles=%0d SD=%0d/%0d writes=%0d reads=%0d",tag,cycles,card_commands,card_sectors,words,reads);
  $finish;
 endtask
 initial begin
  $readmemh("expected.memh",expected);
  corrupt=$test$plusargs("corrupt");
  inject_write_error=$test$plusargs("inject_bresp");
  for(integer i=0;i<1048576;i++)ram.mem[i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always@(posedge ui_clk)if(rst_n)begin
  cycles++;
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
   marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!==previous)begin
   $display("CPU_MODEL_SEEK_STAGE cycle=%0d marker=%h reads=%0d",cycles,marker,reads);$fflush();previous=marker;
  end
  if(dma_w1_write_start_o||dma_r3_read_start_o||npu_wr_valid_o||npu_rd_valid_o)
   $fatal(1,"Unexpected CPU write/NPU/instruction DDR request");
  if(dma_w2_write_start_o)begin
   if(dma_w2_addr_base_o!==(32'h14020600+words*4)||dma_w2_filesize_o==0||
       words+dma_w2_filesize_o>2048)$fatal(1,"Nonconsecutive bounded DDR payload");
   words+=dma_w2_filesize_o;starts++;
  end
  if(dma_w2_done_i)begin
   done++;
   if(ram.b_count+int'(ram.bvalid&&ram.bready)!=ram.aw_count)$fatal(1,"Done before BRESP");
  end
  if(dma_r2_read_start_o)begin
   // The production scalar adapter reads a32-byte DMA line and discards
   // leading lanes; successive word loads therefore repeat a line address.
   if(dma_r2_addr_base_o!==((32'h14020600+reads*4)&32'hffffffe0)||
       dma_r2_addr_base_o>=32'h14022600)$fatal(1,"CRC read range/order violation");
   if(reads<8)$display("CRC_DMA_LINE read=%0d addr=%h words=%0d",reads,dma_r2_addr_base_o,dma_r2_filesize_o);
   if(corrupt&&!changed)begin
    if(done!=1||words!=1024||ram.mem['h20611]!==expected[17])$fatal(1,"Cannot inject before actual SD data");
    ram.mem['h20611]=ram.mem['h20611]^1;changed=1;
   end
   reads++;
  end
  if(marker===32'h600d5600)begin
   if(inject_write_error||corrupt||starts!=3||done!=3||words!=2048||reads!=2048||
       ram.aw_count!=ram.b_count||ram.ar_count!=2048||card_sectors<16)
    $fatal(1,"Incomplete full-card seek coverage");
   for(integer i=0;i<8192;i++)if(ram.mem['h20600+i]!==expected[i])$fatal(1,"Full-card byte mismatch %0d",i);
   for(integer i=0;i<32;i++)if(ram.mem['h205e0+i]!==8'ha5||ram.mem['h22600+i]!==8'ha5)$fatal(1,"DDR guard overwritten");
   complete("CPU_FULL_MODEL_CARD_SEEK_PASS");
  end else if(inject_write_error&&marker===32'hbad05605)begin
   if(starts!=1||done!=1||reads||ram.aw_count!=ram.b_count)$fatal(1,"Vacuous BRESP injection");
   complete("CPU_FULL_MODEL_CARD_BRESP_REJECT_PASS");
  end else if(corrupt&&marker===32'hbad05606)begin
   if(!changed||done!=1||reads!=1024||words!=1024)$fatal(1,"Vacuous CRC injection");
   complete("CPU_FULL_MODEL_CARD_CRC_REJECT_PASS");
  end else if(marker[31:16]===16'hbad0)$fatal(1,"Firmware fault %h",marker);
  if(cycles>12000000)$fatal(1,"Full card seek timeout marker=%h commands=%0d",marker,card_commands);
 end
endmodule
