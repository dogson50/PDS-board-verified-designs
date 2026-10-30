 wire[31:0]card_commands,card_sectors;
 sd_file_card_model card(.clk(sd_clk),.rst_n(rst_n),.cmd(sd_cmd),.dat(sd_dat),
                         .commands(card_commands),.sectors(card_sectors));
 localparam BASE=32'h12800000, BYTES=72378368, SPANS=687;
 reg[7:0]expected[0:BYTES-1];
 reg[31:0]span_addr[0:SPANS-1],span_size[0:SPANS-1],span_kind[0:SPANS-1];
 longint unsigned cycles=0,last_activity=0;
 integer sd_starts=0,sd_done=0,sd_words=0,sd_received=0;
 integer zero_words=0,zero_done=0,crc_reads=0,span=0,span_words=0;
 integer w1_index=0,w2_index=0,w2_words=0,fd,phase=0;
 integer completed_phases=0,last_commands=0,last_sectors=0;
 reg[31:0]previous=0,w1_base=0,w2_base=0;
 reg[31:0]read_address;
 reg sd_active=0,zero_active=0;

 task automatic advance(input integer words);
  if(span>=SPANS || span_words+words>span_size[span])$fatal(1,"Span overflow");
  span_words+=words;
  if(span_words==span_size[span])begin span++;span_words=0;end
 endtask

 task automatic finish_pass;
  if(sd_active||zero_active||span!=SPANS||sd_words!=4585728||sd_received!=sd_words||
     sd_starts!=sd_done||zero_words!=13508864||zero_done!=zero_words||
     crc_reads!=18094592||ram.aw_count!=ram.b_count||ram.ar_count!=crc_reads||
     completed_phases!=3||card_sectors<35826)
   $fatal(1,"Incomplete full model coverage spans=%0d SD=%0d/%0d zero=%0d CRC=%0d",span,sd_words,sd_received,zero_words,crc_reads);
  for(integer i=0;i<BYTES;i++)
   if(ram.mem[i+32]!==expected[i])$fatal(1,"Final full-address DDR mismatch offset=%h",i);
  for(integer i=0;i<32;i++)
   if(ram.mem[i]!==8'ha5||ram.mem[BYTES+32+i]!==8'ha5)$fatal(1,"Full model guard modified");
  fd=$fopen("metrics.json","w");
  $fwrite(fd,"{\"cycles\":%0d,\"commands\":%0d,\"sectors\":%0d,\"sd_starts\":%0d,\"sd_done\":%0d,\"sd_words\":%0d,\"sd_received\":%0d,\"zero_words\":%0d,\"zero_done\":%0d,\"crc_reads\":%0d,\"axi_aw\":%0d,\"axi_b\":%0d,\"axi_ar\":%0d,\"verified_bytes\":%0d,\"phases\":%0d}\n",
   cycles,card_commands,card_sectors,sd_starts,sd_done,sd_words,sd_received,
   zero_words,zero_done,crc_reads,ram.aw_count,ram.b_count,ram.ar_count,BYTES,completed_phases);
  $fclose(fd);
  fd=$fopen("qualification.done","w");$fwrite(fd,"CPU_SD_FULL_MODEL_PARTS_PASS\n");$fclose(fd);
  $display("CPU_SD_FULL_MODEL_PARTS_PASS cycles=%0d bytes=%0d SD=%0d ZERO=%0d CRC=%0d AW/B/AR=%0d/%0d/%0d",
   cycles,BYTES,sd_words,zero_words,crc_reads,ram.aw_count,ram.b_count,ram.ar_count);$finish;
 endtask

 initial begin
  string model_path;
  if(!$value$plusargs("MODEL=%s",model_path))$fatal(1,"Missing independent model oracle");
  fd=$fopen(model_path,"rb");
  if(!fd||$fread(expected,fd)!=BYTES||$fgetc(fd)!=-1)$fatal(1,"Model oracle size");
  $fclose(fd);
  $readmemh("span_addr.memh",span_addr);
  $readmemh("span_size.memh",span_size);
  $readmemh("span_kind.memh",span_kind);
  // The DUT DDR starts dirty. Only actual AXI writes may create the model.
  for(integer i=0;i<BYTES+64;i++)ram.mem[i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end

 always@(posedge ui_clk)if(rst_n)begin
  cycles++;
  if(card_commands!=last_commands||card_sectors!=last_sectors)begin
   last_activity=cycles;last_commands=card_commands;last_sectors=card_sectors;
  end
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
   marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!==previous)begin
   $display("FULL_MODEL_STAGE cycle=%0d marker=%h span=%0d SD=%0d ZERO=%0d CRC=%0d",
    cycles,marker,span,sd_received,zero_words,crc_reads);$fflush();previous=marker;
   if(marker>=32'h58000001&&marker<=32'h58000003)begin
    if(marker[3:0]!=phase+1||sd_active||zero_active)$fatal(1,"Model phase ownership");
    phase=marker[3:0];
   end
   if(marker>=32'h58000101&&marker<=32'h58000103)begin
    if(marker[3:0]!=phase||ram.aw_count!=ram.b_count||sd_active||zero_active)
     $fatal(1,"Model phase returned before drain");
    if(phase==1)begin
     if(span!=685||crc_reads!=11803136)$fatal(1,"Weight phase incomplete");
     for(integer i=0;i<25165824;i++)if(ram.mem[i+32]!==8'ha5)$fatal(1,"Weights clobber frame region %h",i);
    end
    if(phase==2&&(span!=686||crc_reads!=12494336))$fatal(1,"Camera phase incomplete");
    if(phase==3&&(span!=687||crc_reads!=18094592))$fatal(1,"Scratch phase incomplete");
    completed_phases++;
   end
  end
  if(dma_r3_read_start_o||npu_wr_valid_o||npu_rd_valid_o)
   $fatal(1,"Unexpected instruction DDR or NPU access in loader-only test");
  if(dma_w2_write_start_o)begin
   if(span>=SPANS||span_kind[span]!=0||sd_active||zero_active||zero_done!=zero_words||
      dma_w2_addr_base_o!==span_addr[span]+span_words*4||dma_w2_filesize_o==0||
      dma_w2_filesize_o>1024||dma_w2_filesize_o>span_size[span]-span_words)
    $fatal(1,"DATA destination/length/lifecycle span=%0d address=%h words=%0d",span,dma_w2_addr_base_o,dma_w2_filesize_o);
   w2_base=dma_w2_addr_base_o;w2_words=dma_w2_filesize_o;w2_index=0;
   sd_words+=w2_words;sd_starts++;sd_active=1;last_activity=cycles;
  end
  if(dma_w2_tvalid_o&&dma_w2_tready_i)begin
   if(!sd_active||w2_index>=w2_words||dma_w2_tstrb_o!=15)$fatal(1,"SD stream owner/size");
   for(integer b=0;b<4;b++)
    if(dma_w2_tdata_o[b*8+:8]!==expected[w2_base-BASE+w2_index*4+b])
     $fatal(1,"Actual SD input mismatch address=%h",w2_base+w2_index*4+b);
   w2_index++;sd_received++;last_activity=cycles;
  end
  if(dma_w2_done_i)begin
   if(!sd_active||w2_index!=w2_words||ram.b_count+int'(ram.bvalid&&ram.bready)!=ram.aw_count)
    $fatal(1,"SD done without complete data/BRESP");
   advance(w2_words);sd_active=0;sd_done++;last_activity=cycles;
  end
  if(dma_w1_write_start_o)begin
   if(span>=SPANS||span_kind[span]!=1||sd_active||zero_active||
      dma_w1_addr_base_o!==((span_addr[span]+span_words*4)&32'hffffffe0)||
      dma_w1_filesize_o!=8)$fatal(1,"ZERO destination/lifecycle span=%0d",span);
   w1_base=dma_w1_addr_base_o;w1_index=0;zero_active=1;
  end
  if(dma_w1_tvalid_o&&dma_w1_tready_i)begin
   if(!zero_active||w1_index>=8)$fatal(1,"ZERO stream owner");
   if(dma_w1_tstrb_o!=0)begin
    if(dma_w1_tstrb_o!=15||dma_w1_tdata_o!=0||span>=SPANS||span_kind[span]!=1||
       w1_base+w1_index*4!==span_addr[span]+span_words*4)
     $fatal(1,"ZERO data/strobe/order");
    zero_words++;advance(1);
   end
   w1_index++;last_activity=cycles;
  end
  if(dma_w1_done_i)begin
   if(!zero_active||w1_index!=8)$fatal(1,"ZERO completion without owner/data");
   zero_active=0;zero_done++;last_activity=cycles;
  end
  if(dma_r2_read_start_o)begin
   if(crc_reads<11803136)read_address=32'h14000000+crc_reads*4;
   else if(crc_reads<12494336)read_address=BASE+(crc_reads-11803136)*4;
   else read_address=32'h12aa3000+(crc_reads-12494336)*4;
   if(dma_r2_addr_base_o!==(read_address&32'hffffffe0)||crc_reads>=18094592||
      sd_active||zero_active||zero_done!=zero_words||dma_r2_filesize_o!=8||
      span!=(phase==1?685:phase==2?686:687))
    $fatal(1,"Full CPU uncached CRC order phase=%0d read=%0d addr=%h",phase,crc_reads,dma_r2_addr_base_o);
   crc_reads++;last_activity=cycles;
  end
  if(cycles%20000000==0)begin
   $display("FULL_MODEL_PROGRESS cycle=%0d phase=%0d span=%0d SD=%0d ZERO=%0d CRC=%0d AW/B/AR=%0d/%0d/%0d",
    cycles,phase,span,sd_received,zero_words,crc_reads,ram.aw_count,ram.b_count,ram.ar_count);$fflush();
  end
  if(marker===32'h600d5800)finish_pass();
  else if(marker[31:16]===16'hbad0)$fatal(1,"CPU full model failure marker=%h",marker);
  if(cycles>10000000&&cycles-last_activity>5000000)
   $fatal(1,"Model transport stalled marker=%h phase=%0d span=%0d",marker,phase,span);
  if(cycles>64'd3500000000)$fatal(1,"Full model cycle budget exceeded");
 end
endmodule
