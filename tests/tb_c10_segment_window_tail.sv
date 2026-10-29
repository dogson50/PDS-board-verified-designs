 wire[31:0]card_commands,card_sectors;
 sd_file_card_model card(.clk(sd_clk),.rst_n(rst_n),.cmd(sd_cmd),.dat(sd_dat),
                         .commands(card_commands),.sectors(card_sectors));
 reg[7:0]expected[0:133631];
 integer cycles=0,sd_starts=0,sd_done=0,sd_words=0,zero_words=0,zero_done=0;
 integer crc_reads=0,w1_index=0,fd;
 reg[31:0]previous=0,w1_base=0;
 reg corrupt=0,changed=0;
 task automatic complete(input string tag);
  fd=$fopen("metrics.json","w");
  $fwrite(fd,"{\"cycles\":%0d,\"commands\":%0d,\"sectors\":%0d,\"sd_starts\":%0d,\"sd_done\":%0d,\"sd_words\":%0d,\"zero_words\":%0d,\"zero_done\":%0d,\"crc_reads\":%0d,\"axi_aw\":%0d,\"axi_b\":%0d,\"axi_ar\":%0d}\n",
   cycles,card_commands,card_sectors,sd_starts,sd_done,sd_words,zero_words,
   zero_done,crc_reads,ram.aw_count,ram.b_count,ram.ar_count);
  $fclose(fd);
  fd=$fopen("qualification.done","w");$fwrite(fd,"%s\n",tag);$fclose(fd);
  $display("%s cycles=%0d sd_words=%0d zero_words=%0d crc_words=%0d AW/B=%0d/%0d",
   tag,cycles,sd_words,zero_words,crc_reads,ram.aw_count,ram.b_count);$finish;
 endtask
 initial begin
  $readmemh("expected.memh",expected);
  corrupt=$test$plusargs("corrupt_zero");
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
   $display("CPU_SEGMENT_WINDOW_STAGE cycle=%0d marker=%h zero=%0d crc=%0d",cycles,marker,zero_words,crc_reads);
   $fflush();previous=marker;
  end
  if(dma_r3_read_start_o||npu_wr_valid_o||npu_rd_valid_o)
   $fatal(1,"Unexpected instruction DDR or NPU request");
  if(dma_w2_write_start_o)begin
   if(sd_starts==0)begin
    if(dma_w2_addr_base_o!==32'h14000000||dma_w2_filesize_o!=128)
     $fatal(1,"First original weight segment mapping");
   end else if(sd_starts==1)begin
    if(dma_w2_addr_base_o!==32'h14020000||dma_w2_filesize_o!=640||zero_words!=32640)
     $fatal(1,"Second original weight segment/zero lifecycle");
   end else $fatal(1,"Extra SD segment");
   sd_words+=dma_w2_filesize_o;sd_starts++;
  end
  if(dma_w2_done_i)begin
   sd_done++;
   if(ram.b_count+int'(ram.bvalid&&ram.bready)!=ram.aw_count)$fatal(1,"SD done before BRESP");
  end
  if(dma_w1_write_start_o)begin
   if(dma_w1_addr_base_o!==((32'h14000200+zero_words*4)&32'hffffffe0)||
      dma_w1_filesize_o!=8||sd_done!=1)$fatal(1,"Zero store address/ordering");
   w1_base=dma_w1_addr_base_o;w1_index=0;
  end
  if(dma_w1_tvalid_o&&dma_w1_tready_i)begin
   if(dma_w1_tstrb_o!=0)begin
    if(dma_w1_tstrb_o!=15||dma_w1_tdata_o!=0||
       w1_base+w1_index*4!==32'h14000200+zero_words*4||zero_words>=32640)
     $fatal(1,"Zero byte strobe/data/range/order");
    zero_words++;
   end
   w1_index++;
  end
  if(dma_w1_done_i)zero_done++;
  if(dma_r2_read_start_o)begin
   if(dma_r2_addr_base_o!==((32'h14000000+crc_reads*4)&32'hffffffe0)||
      crc_reads>=33408||sd_done!=2||zero_done!=32640)$fatal(1,"Full logical CRC read order");
   if(corrupt&&!changed)begin
    if(ram.mem['h211]!==0)$fatal(1,"ZERO corruption requires actual initialized DDR");
    ram.mem['h211]=1;changed=1;
   end
   crc_reads++;
  end
  if(cycles%1000000==0)begin
   $display("WINDOW_PROGRESS cycle=%0d zero=%0d crc=%0d SD=%0d/%0d",cycles,zero_words,crc_reads,card_commands,card_sectors);$fflush();
  end
  if(marker===32'h600d5700)begin
   if(inject_write_error||corrupt||sd_starts!=2||sd_done!=2||sd_words!=768||
      zero_words!=32640||zero_done!=32640||crc_reads!=33408||
      ram.aw_count!=ram.b_count||ram.ar_count!=33408||card_sectors<6)
    $fatal(1,"Incomplete original-address segment coverage");
   for(integer i=0;i<133632;i++)if(ram.mem[i]!==expected[i])$fatal(1,"Logical DDR byte mismatch %0d",i);
   for(integer i=133632;i<133664;i++)if(ram.mem[i]!==8'ha5)$fatal(1,"Logical window overrun");
   complete("CPU_SD_SEGMENT_WINDOW_PASS");
  end else if(inject_write_error&&marker===32'hbad05705)begin
   if(sd_starts!=1||sd_done!=1||sd_words!=128||zero_words||crc_reads||ram.aw_count!=ram.b_count)
    $fatal(1,"Vacuous segment BRESP injection");
   complete("CPU_SD_SEGMENT_WINDOW_BRESP_REJECT_PASS");
  end else if(corrupt&&marker===32'hbad05706)begin
   if(!changed||sd_done!=2||zero_words!=32640||crc_reads!=33408)$fatal(1,"Vacuous ZERO CRC injection");
   complete("CPU_SD_SEGMENT_WINDOW_ZERO_CRC_REJECT_PASS");
  end else if(marker[31:16]===16'hbad0)$fatal(1,"Firmware fault %h",marker);
  if(cycles>35000000)$fatal(1,"Window timeout marker=%h zero=%0d crc=%0d",marker,zero_words,crc_reads);
 end
endmodule
