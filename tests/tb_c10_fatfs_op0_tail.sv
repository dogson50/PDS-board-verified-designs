 tri1 sd_cmd;tri1[3:0]sd_dat;wire sd_clk;
 wire[31:0]card_commands,card_sectors;
 bit inject_bresp,corrupt_zero,changed=0;
 initial begin inject_bresp=$test$plusargs("inject_bresp");corrupt_zero=$test$plusargs("corrupt_zero");end
 sd_fatfs_card_model card(.clk(sd_clk),.rst_n,.cmd(sd_cmd),.dat(sd_dat),.commands(card_commands),.sectors(card_sectors));
 wire endpoint_ui_rst_n=rst_n,endpoint_npu_rst_n=rst_n,block_new=0;
 integer sd_starts=0,sd_done=0,cpu_crc_reads=0,output_reads=0,npu_starts=0,weight_axi_reads=0;
 integer zero_words=0,zero_commands=0,zero_stream_words=0,cycles=0;
 integer private_reads=0,private_writes=0;
 bit c1_zero=0;
 reg[31:0]marker=0,previous_marker=0;
 reg[7:0]expected[0:1535];
 task automatic complete(input string tag);
  integer f;
  begin
   f=$fopen("metrics.json","w");
   $fwrite(f,"{\"cycles\":%0d,\"sd_commands\":%0d,\"sectors\":%0d,\"sd_starts\":%0d,\"sd_done\":%0d,\"crc_reads\":%0d,\"output_reads\":%0d,\"zero_words\":%0d,\"zero_commands\":%0d,\"zero_stream_words\":%0d,\"npu_starts\":%0d,\"weight_axi_reads\":%0d,\"raw_op0\":%0d,\"aw\":%0d,\"b\":%0d,\"ar\":%0d,\"private_reads\":%0d,\"private_writes\":%0d}\n",
    cycles,card_commands,card_sectors,sd_starts,sd_done,cpu_crc_reads,output_reads,zero_words,zero_commands,zero_stream_words,npu_starts,weight_axi_reads,raw_count[0],ddr.aw_count,ddr.b_count,ddr.ar_count,private_reads,private_writes);
   $fclose(f);$display("%s cycles=%0d SD=%0d/%0d CRC_reads=%0d output_reads=%0d NPU=%0d raw=%0d aw/b/ar=%0d/%0d/%0d",tag,cycles,card_commands,card_sectors,cpu_crc_reads,output_reads,npu_starts,raw_count[0],ddr.aw_count,ddr.b_count,ddr.ar_count);$finish;
  end
 endtask
 always@(posedge clk)if(ep.run_n)begin
  if(protocol_error)$fatal(1,"actual endpoint protocol error");
  if(ep.engine.prefix01.cv[0]&&ep.engine.prefix01.cr[0])
   check_raw(0,ep.engine.prefix01.craw[0],ep.engine.prefix01.cq[0],ep.engine.prefix01.ca[0],ep.engine.prefix01.cmask[0],ep.engine.prefix01.ctag[0]);
 end
 always@(posedge ui_clk)if(rst_n)begin
  cycles++;
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
   marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!=previous_marker)begin
   $display("FATFS_OP0_STAGE marker=%h cycles=%0d SD=%0d/%0d crc_reads=%0d",marker,cycles,card_commands,card_sectors,cpu_crc_reads);$fflush();previous_marker=marker;
  end
  if(dma_w2_write_start_o)begin
   if(sd_starts>=2||dma_w2_addr_base_o!==(32'h14000000+sd_starts*512)||dma_w2_filesize_o!=128)
    $fatal(1,"wrong fragmented file DMA address/size");
   sd_starts++;
  end
  if(dma_w2_done_i)begin
   sd_done++;
   if(ddr.b_count+int'(ddr.bvalid&&ddr.bready)!=ddr.aw_count)$fatal(1,"SD done precedes B");
  end
  if(dma_w1_write_start_o)begin
   c1_zero=0;
   if(dma_w1_addr_base_o>=32'h04200000&&dma_w1_addr_base_o+dma_w1_filesize_o*4<=32'h04400000)private_writes++;
   else begin
    if(dma_w1_addr_base_o<32'h14000400||dma_w1_addr_base_o+dma_w1_filesize_o*4>32'h14000600)
     $fatal(1,"CPU ZERO outside declared span");
    c1_zero=1;zero_commands++;zero_stream_words+=dma_w1_filesize_o;
   end
  end
  if(c1_zero&&dma_w1_tvalid_o&&dma_w1_tready_i&&(|dma_w1_tstrb_o))begin
   if(dma_w1_tstrb_o!==4'hf||dma_w1_tdata_o!==0)$fatal(1,"invalid actual ZERO write");
   zero_words++;
  end
  if(dma_r2_read_start_o)begin
   if(dma_r2_addr_base_o>=32'h14000000&&dma_r2_addr_base_o<32'h14000600)begin
    cpu_crc_reads++;
    if(corrupt_zero&&!changed)begin
     if(zero_words!=128||ddr.mem['h04000411]!==0)$fatal(1,"ZERO not initialized before injection");
     ddr.mem['h04000411]=1;changed=1;
    end
   end else if(dma_r2_addr_base_o>=32'h11140100&&dma_r2_addr_base_o<32'h11140140)output_reads++;
   else if(dma_r2_addr_base_o>=32'h04200000&&dma_r2_addr_base_o+dma_r2_filesize_o*4<=32'h04400000)private_reads++;
   else $fatal(1,"unexpected CPU shared read %h",dma_r2_addr_base_o);
  end
  if(npu_wr_valid_o&&npu_wr_ready_i&&npu_wr_addr_o==8&&npu_wr_data_o==1)begin
   if(inject_bresp||corrupt_zero||sd_done!=2||cpu_crc_reads!=1536||zero_words!=128)
    $fatal(1,"NPU started before real FatFs payload CRC");
   for(integer i=0;i<1536;i++)if(ddr.mem['h04000000+i]!==expected[i])$fatal(1,"loaded model byte mismatch %0d",i);
   for(integer i=0;i<32;i++)if(ddr.mem['h03ffffe0+i]!==8'ha5||ddr.mem['h04000600+i]!==8'ha5)$fatal(1,"payload boundary overwrite");
   npu_starts++;
  end
  if(npu_starts&&ddr.arvalid&&ddr.arready&&ddr.araddr>=30'h14000000&&ddr.araddr<30'h14000200)weight_axi_reads++;
  if(inject_bresp&&marker==32'hbad05405)begin
   if(npu_starts||sd_starts!=1||sd_done!=1||zero_words||cpu_crc_reads||ddr.aw_count!=ddr.b_count)$fatal(1,"vacuous BRESP reject");
   complete("CPU_FATFS_SD_ACTUAL_OP0_BRESP_REJECT_PASS");
  end else if(corrupt_zero&&marker==32'hbad05406)begin
   if(npu_starts||!changed||sd_done!=2||cpu_crc_reads!=1536||zero_words!=128)$fatal(1,"vacuous CRC reject");
   complete("CPU_FATFS_SD_ACTUAL_OP0_ZERO_CRC_REJECT_PASS");
  end else if(marker[31:16]==16'hbad0)$fatal(1,"actual firmware failure %h",marker);
  if(marker==32'h600d5400)begin
   if(inject_bresp||corrupt_zero||npu_starts!=1||weight_axi_reads==0||card_sectors<6||
      raw_count[0]!=1638400||sd_starts!=2||sd_done!=2||cpu_crc_reads!=1536||output_reads!=16||
      zero_words!=128||zero_commands!=128||zero_stream_words!=1024||ddr.aw_count!=ddr.b_count||!ep.op0_visible)
    $fatal(1,"incomplete FatFs SD DDR actual op0 exercise");
   for(integer i=0;i<1638400;i++)if(ddr.mem['h01140100+i]!==act[i])$fatal(1,"actual op0 DDR Golden mismatch");
   complete("CPU_FATFS_SD_ACTUAL_OP0_GOLDEN_PASS");
  end
  if(cycles>16000000)$fatal(1,"CPU FatFs actual op0 cycle budget marker=%h",marker);
 end
 always@(posedge ui_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==9)
  $fatal(1,"unexpected CPU trap");
 initial begin
  $readmemh("expected.memh",expected);
  if(!$value$plusargs("RAW=%s",file_name))$fatal(1,"missing raw reference");
  file_handle=$fopen(file_name,"rb");nread=$fread(raw,file_handle);$fclose(file_handle);
  if(nread!=9830400)$fatal(1,"raw reference length");
  if(!$value$plusargs("QUANT=%s",file_name))$fatal(1,"missing quant reference");
  file_handle=$fopen(file_name,"rb");nread=$fread(quant,file_handle);$fclose(file_handle);
  if(nread!=2457600)$fatal(1,"quant reference length");
  if(!$value$plusargs("REFERENCE=%s",file_name))$fatal(1,"missing activation reference");
  file_handle=$fopen(file_name,"rb");
  if($fseek(file_handle,6553600,0)!=0)$fatal(1,"activation reference seek");
  nread=$fread(act,file_handle);$fclose(file_handle);
  if(nread!=2457600)$fatal(1,"activation reference length");
  raw_count[0]=0;raw_count[1]=0;
  for(integer i=0;i<2457600;i++)seen[i]=0;
  #0.001;
  for(integer i=0;i<1536;i++)ddr.mem['h04000000+i]=8'h5a;
  for(integer i=0;i<32;i++)begin ddr.mem['h03ffffe0+i]=8'ha5;ddr.mem['h04000600+i]=8'ha5;end
  repeat(12)@(negedge ui_clk);rst_n=1;
 end
endmodule
