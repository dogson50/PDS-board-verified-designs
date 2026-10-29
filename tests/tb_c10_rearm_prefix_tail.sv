 reg request=0,consumed=0,irq_cleared=0;
 wire block_new,quiesce,endpoint_ui_rst_n,endpoint_npu_rst_n,rearmed,rearm_error;
 wire[31:0]generation;
 wire mmio_idle=wr_pending==0&&rd_pending==0;
 wire dma_idle=!nw_req&&!nr_req&&!nw_pending&&!ddr.wactive&&!ddr.ractive&&
  !ddr.awvalid&&!ddr.arvalid&&!ddr.wvalid&&!ddr.bvalid&&!ddr.rvalid&&ddr.aw_count==ddr.b_count;
 c10_frame_rearm #(.TIMEOUT_UI(4096)) rearm(
  .ui_clk,.npu_clk(clk),.sys_rst_n(rst_n),.request_i(request),.results_consumed_i(consumed),
  .dma_idle_i(dma_idle),.mmio_idle_i(mmio_idle),.irq_cleared_i(irq_cleared),
  .npu_quiescent_i(ep.op1_visible&&ep.engine.prefix_rgb_idle&&ep.engine.ci),
  .block_new_o(block_new),.quiesce_npu_o(quiesce),.endpoint_ui_rst_n,.endpoint_npu_rst_n,
  .done_o(rearmed),.error_o(rearm_error),.generation_o(generation));
 integer wr_pending=0,rd_pending=0,starts=0,rearms=0,frame_checks=0,cpu_output_reads=0;
 integer raw_count[0:1];reg[31:0]marker=0,previous_marker=0;
 reg[31:0]raw[0:2457599];reg[7:0]quant[0:2457599],act[0:2457599];
 bit seen[0:2457599];reg previous_run=0,previous_ui_reset=0;
 string file_name;integer file_handle,nread;reg[31:0]weight_crc_before;
 function automatic integer tileoff(input integer y,x,c,h,w);
  return (((((c/16)*(h/4)+y/4)*(w/4)+x/4)*4+y%4)*4+x%4)*16+c%16;
 endfunction
 function automatic[31:0] crc_static_weights;
  reg[31:0]value;begin
   value=32'hffffffff;
   for(integer i='h04000000;i<'h06d06800;i++)begin
    value^=ddr.mem[i];
    for(integer b=0;b<8;b++)value=(value>>1)^(32'(-(value&1))&32'hedb88320);
   end
   return ~value;
  end
 endfunction
 task automatic check_raw(input integer op,input logic[1023:0]r,
  input logic[255:0]q,a,input logic[31:0]mask,input logic[23:0]tag);
  integer p,pixel,ch,off,index,h,w;reg[31:0]expected;
  begin
   h=op==0?320:160;w=h;
   for(integer t=0;t<4;t++)for(integer lane=0;lane<8;lane++)begin
    p=int'(tag[4:0])*8+lane;
    if(op==0)begin pixel=int'(tag[20:5])*64+t*16+p/16;ch=p%16;end
    else begin pixel=int'(tag[20:5])*32+(t/2)*16+p/16;ch=(t%2)*16+p%16;end
    if(mask[t*8+lane]!==1'b1||pixel>=h*w||ch>=(op==0?16:32))$fatal(1,"rearm prefix mask/tag");
    off=tileoff(pixel/w,pixel%w,ch,h,w);index=(op==0?0:1638400)+off;
    expected={raw[index][7:0],raw[index][15:8],raw[index][23:16],raw[index][31:24]};
    if(seen[index]||r[(t*8+lane)*32+:32]!==expected||q[(t*8+lane)*8+:8]!==quant[index]||a[(t*8+lane)*8+:8]!==act[index])
     $fatal(1,"rearm numeric frame=%0d op=%0d index=%0d raw=%h expected=%h",generation,op,index,r[(t*8+lane)*32+:32],expected);
    seen[index]=1;raw_count[op]++;
   end
  end
 endtask
 always@(posedge clk)begin
  if(ep.run_n&&!previous_run)begin
   raw_count[0]=0;raw_count[1]=0;
   for(integer i=0;i<2457600;i++)seen[i]=0;
  end
  previous_run=ep.run_n;
  if(ep.run_n)begin
   if(protocol_error)$fatal(1,"actual endpoint protocol error");
   if(ep.engine.prefix01.cv[0]&&ep.engine.prefix01.cr[0])check_raw(0,ep.engine.prefix01.craw[0],ep.engine.prefix01.cq[0],ep.engine.prefix01.ca[0],ep.engine.prefix01.cmask[0],ep.engine.prefix01.ctag[0]);
   if(ep.engine.prefix01.cv[1]&&ep.engine.prefix01.cr[1])check_raw(1,ep.engine.prefix01.craw[1],ep.engine.prefix01.cq[1],ep.engine.prefix01.ca[1],ep.engine.prefix01.cmask[1],ep.engine.prefix01.ctag[1]);
  end
 end
 always@(posedge ui_clk)if(rst_n)begin
  request<=0;
  if(npu_wr_rsp_valid_i&&npu_wr_rsp_ready_o)wr_pending--;
  if(npu_rd_rsp_valid_i&&npu_rd_rsp_ready_o)rd_pending--;
  if(npu_wr_valid_o&&npu_wr_ready_i)begin
   wr_pending++;
   if(npu_wr_addr_o==8&&npu_wr_data_o==1)starts++;
  end
  if(npu_rd_valid_o&&npu_rd_ready_i)rd_pending++;
  if(wr_pending<0||rd_pending<0||wr_pending>1||rd_pending>1)$fatal(1,"MMIO ownership");
  if(cpu.c_d_arvalid&&cpu.c_d_arready&&cpu.c_d_araddr>=32'h91140100&&cpu.c_d_araddr<32'h91140140)cpu_output_reads++;
  if(ddr.awvalid&&ddr.awready&&ddr.awaddr[29:28]==1&&
     ddr.awaddr[27:0]<'h06d06800&&ddr.awaddr[27:0]+(int'(ddr.awlen)+1)*32>'h04000000)
   $fatal(1,"write to resident static weights");
  if(previous_ui_reset&&!endpoint_ui_rst_n)begin
   if(!dma_idle||!mmio_idle||!consumed||!irq_cleared)$fatal(1,"endpoint reset discarded outstanding work");
   $display("ACTUAL_ENDPOINT_RESET aw=%0d b=%0d ar=%0d MMIO=%0d/%0d cpu_reset=0 ddr_reset=0",ddr.aw_count,ddr.b_count,ddr.ar_count,wr_pending,rd_pending);
  end
  previous_ui_reset=endpoint_ui_rst_n;
  if(rearmed)begin
   rearms++;
   // Poison only produced outputs after drain; input and static weights stay.
   for(integer i=0;i<1638400;i++)ddr.mem['h01140100+i]=8'h5a;
   for(integer i=0;i<819200;i++)ddr.mem['h012d0200+i]=8'h5a;
   $display("ACTUAL_ENDPOINT_REARM generation=%0d weights_crc=%h",generation,crc_static_weights());
  end
  if(rearm_error)$fatal(1,"actual endpoint failed rearm drain");
  if(cpu.u_peripherals.wr_complete&&!cpu.u_peripherals.wr_internal_done_r&&
     cpu.u_peripherals.wr_target_r==2&&cpu.u_peripherals.wr_addr_r==32'h10002000)
   marker=cpu.u_peripherals.wr_wdata_r;
  if(marker!=previous_marker)begin
   $display("CPU_REARM_STAGE marker=%h generation=%0d raw=%0d/%0d",marker,generation,raw_count[0],raw_count[1]);
   if(marker[31:16]==16'hbad0)$fatal(1,"CPU rearm firmware failure %h",marker);
   if(marker==32'h53000020||marker==32'h600d5300)begin
    if(raw_count[0]!=1638400||raw_count[1]!=819200||!ep.op1_visible||ddr.aw_count!=ddr.b_count)$fatal(1,"prefix completion/Fence missing");
    for(integer i=0;i<1638400;i++)if(ddr.mem['h01140100+i]!==act[i])$fatal(1,"op0 DDR Golden");
    for(integer i=0;i<819200;i++)if(ddr.mem['h012d0200+i]!==act[1638400+i])$fatal(1,"op1 DDR Golden");
    if(crc_static_weights()!==weight_crc_before)$fatal(1,"resident static weights changed");
    frame_checks++;
    $display("ACTUAL_PREFIX_FRAME_GOLDEN frame=%0d ops=2 raw=2457600 cpu_output_reads=%0d",generation,cpu_output_reads);
   end
   if(marker==32'h53000020)begin consumed<=1;irq_cleared<=1;request<=1;end
   if(marker==32'h600d5300)begin
    if(starts!=2||rearms!=1||frame_checks!=2||generation!=1||cpu_output_reads!=32)$fatal(1,"vacuous actual rearm");
    $display("C10_CPU_ACTUAL_PREFIX_REARM_PASS frames=2 ops_each=2 starts=%0d rearms=%0d weight_crc=%h aw=%0d b=%0d ar=%0d SIM_ONLY=1 NOT_FULL74=1",starts,rearms,weight_crc_before,ddr.aw_count,ddr.b_count,ddr.ar_count);
    $finish;
   end
   previous_marker=marker;
  end
 end
 always@(posedge ui_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==9)
  $fatal(1,"actual CPU trap");
 initial begin
  if(!$value$plusargs("RAW=%s",file_name))$fatal(1,"missing raw reference");
  file_handle=$fopen(file_name,"rb");nread=$fread(raw,file_handle);$fclose(file_handle);
  if(nread!=9830400)$fatal(1,"raw reference length");
  if(!$value$plusargs("QUANT=%s",file_name))$fatal(1,"missing quant reference");
  file_handle=$fopen(file_name,"rb");nread=$fread(quant,file_handle);$fclose(file_handle);
  if(nread!=2457600)$fatal(1,"quant reference length");
  if(!$value$plusargs("REFERENCE=%s",file_name))$fatal(1,"missing activation reference");
  // The frozen reference begins with 6553600 preprocessed input bytes;
  // op0/op1 activations follow. RAW/QUANT files have no such prefix.
  file_handle=$fopen(file_name,"rb");
  if($fseek(file_handle,6553600,0)!=0)$fatal(1,"activation reference seek");
  nread=$fread(act,file_handle);$fclose(file_handle);
  if(nread!=2457600)$fatal(1,"activation reference length");
  #0.001;weight_crc_before=crc_static_weights();
  $display("RESIDENT_WEIGHTS_CRC crc=%h bytes=%0d",weight_crc_before,'h02d06800);
  repeat(12)@(negedge ui_clk);rst_n=1;
 end
 initial begin #200000000;$fatal(1,"actual prefix rearm timeout marker=%h",marker);end
endmodule
