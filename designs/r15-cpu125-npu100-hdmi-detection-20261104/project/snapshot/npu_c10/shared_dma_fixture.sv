`timescale 1ns/1ps
module shared_dma_fixture #(parameter DELAY=23, parameter READ_LATENCY=7, parameter MEM_BYTES=134217728, parameter STALL=1)(
 input wire clk,rst_n,input wire inject_read_error,inject_write_error,
 input wire cpu_error,
 input wire [31:0] c1_addr,c1_words,input wire c1_start,c1_valid,
 input wire [31:0] c1_data,input wire [3:0] c1_strb,
 output wire c1_ready,c1_done,c1_error,
 input wire [31:0] c2_addr,c2_words,input wire c2_start,c2_valid,
 input wire [31:0] c2_data,input wire [3:0] c2_strb,
 output wire c2_ready,c2_done,c2_error,
 input wire [31:0] cr_addr,cr_words,input wire cr_start,cr_ready,
 output wire [31:0] cr_data,output wire cr_valid,cr_last,
 input wire nw_req_o,output wire nw_grant_i,input wire [31:0] nw_addr_o,
 input wire [15:0] nw_beats_o,input wire [255:0] nw_data_o,
 input wire [31:0] nw_strb_o,output wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i,
 input wire nr_req_o,output wire nr_grant_i,input wire [31:0] nr_addr_o,
 input wire [15:0] nr_beats_o,output wire [255:0] nr_data_i,
 output wire nr_valid_i,nr_done_i,nr_error_i
);
 wire [29:0] awaddr,araddr;
 wire [7:0] awid,arid,awlen,arlen;
 wire [2:0] awsize,arsize;wire [1:0] awburst,arburst;
 wire awvalid,arvalid,wvalid,wlast,bready,rready;
 reg awready=0,arready=0,wready=0,bvalid=0,rvalid=0,rlast=0;
 reg [1:0] bresp=0,rresp=0;
 wire [255:0] wdata;wire [31:0] wstrb;reg [255:0] rdata=0;
 reg [7:0] mem[0:MEM_BYTES-1];
 integer cycles=0,aw_count=0,ar_count=0,npu_aw_count=0,npu_ar_count=0,b_count=0;
 integer waddr=0,wremaining=0,raddr=0,rremaining=0,btimer=0,rtimer=0;
 integer i,k;reg wactive=0,ractive=0;reg wbad=0,rbad=0;
 integer grants=0,npu_grants=0,legacy_grants=0;
 reg [10:0] waited=0;integer grant_wait[0:10];integer max_wait=0;
 initial for(i=0;i<11;i=i+1)grant_wait[i]=0;
 DMA4DDR_ctrl_v1 #(.ENABLE_NPU(1),.ENABLE_VSYNC(0),
  .ENABLE_W0(0),.ENABLE_W3(0),.ENABLE_R0(0),.ENABLE_R1(0),.ENABLE_R4(0),
  .W1_BUFDEPTH(256),.W2_BUFDEPTH(256),.R2_BUFDEPTH(256),.R3_BUFDEPTH(256)) u_ddr(
 .I_ui_clk(clk),
 .I_ui_rstn(rst_n),
 .sys_rst_n(rst_n),
 .I_W0_en(32'd0),
 .I_W0_wclk(32'd0),
 .I_W0_tuser(32'd0),
 .I_W0_tvalid(32'd0),
 .I_W0_tdata(32'd0),
 .I_W0_tlast(32'd0),
 .O_W0_tready(),
 .O_W0_sync_cnt(),
 .I_W0_buf(32'd0),
 .W1_addr_base(c1_addr),
 .W1_filesize(c1_words),
 .W1_write_start(c1_start),
 .I_W1_wclk(clk),
 .I_W1_tvalid(c1_valid),
 .I_W1_tdata(c1_data),
 .I_W1_tstrb(c1_strb),
 .O_W1_tready(c1_ready),
 .O_W1_done(c1_done),
 .O_W1_error(c1_error),
 .W1_MS(),
 .W2_addr_base(c2_addr),
 .W2_filesize(c2_words),
 .W2_write_start(c2_start),
 .I_W2_wclk(clk),
 .I_W2_tvalid(c2_valid),
 .I_W2_tdata(c2_data),
 .I_W2_tstrb(c2_strb),
 .O_W2_tready(c2_ready),
 .O_W2_done(c2_done),
 .O_W2_error(c2_error),
 .W2_MS(),
 .I_W3_en(32'd0),
 .I_W3_wclk(32'd0),
 .I_W3_tuser(32'd0),
 .I_W3_tvalid(32'd0),
 .I_W3_tdata(32'd0),
 .I_W3_tlast(32'd0),
 .O_W3_tready(),
 .O_W3_sync_cnt(),
 .I_W3_buf(32'd0),
 .I_R0_en(32'd0),
 .I_R0sync_en(32'd0),
 .I_R0_rclk(32'd0),
 .I_R0_tready(32'd0),
 .O_R0_tuser(),
 .O_R0_tvalid(),
 .O_R0_tdata(),
 .O_R0_vrst(),
 .O_R0_tlast(),
 .O_R0_sync_cnt(),
 .I_R0_buf(32'd0),
 .I_R1_en(32'd0),
 .I_R1sync_en(32'd0),
 .I_R1_rclk(32'd0),
 .I_R1_tready(32'd0),
 .O_R1_tuser(),
 .O_R1_tvalid(),
 .O_R1_tdata(),
 .O_R1_vrst(),
 .O_R1_tlast(),
 .O_R1_sync_cnt(),
 .I_R1_buf(32'd0),
 .R2_addr_base(cr_addr),
 .R2_filesize(cr_words),
 .R2_read_start(cr_start),
 .I_R2_rclk(clk),
 .I_R2_tready(cr_ready),
 .O_R2_tdata(cr_data),
 .R2_MS(),
 .R2_rdusedw(),
 .O_R2_tvalid(cr_valid),
 .O_R2_tlast(cr_last),
 .O_R2_tuser(),
 .R3_addr_base(32'd0),
 .R3_read_start(32'd0),
 .R3_filesize(32'd0),
 .I_R3_rclk(32'd0),
 .I_R3_tready(32'd0),
 .O_R3_tdata(),
 .R3_MS(),
 .O_R3_tvalid(),
 .O_R3_tuser(),
 .O_R3_tlast(),
 .R4_addr_base(32'd0),
 .R4_read_start(32'd0),
 .R4_filesize(32'd0),
 .I_R4_rclk(32'd0),
 .I_R4_tready(32'd0),
 .O_R4_tdata(),
 .R4_MS(),
 .O_R4_tvalid(),
 .O_R4_tuser(),
 .O_R4_tlast(),
 .O_R4_done(),
 .I_NW_req(nw_req_o),
 .I_NW_addr(nw_addr_o),
 .I_NW_beats(nw_beats_o),
 .O_NW_grant(nw_grant_i),
 .I_NW_data(nw_data_o),
 .I_NW_strb(nw_strb_o),
 .O_NW_take(nw_take_i),
 .O_NW_done(nw_done_i),
 .O_NW_error(nw_error_i),
 .O_NW_pending_b(nw_pending_b_i),
 .I_NR_req(nr_req_o),
 .I_NR_addr(nr_addr_o),
 .I_NR_beats(nr_beats_o),
 .O_NR_grant(nr_grant_i),
 .O_NR_data(nr_data_i),
 .O_NR_valid(nr_valid_i),
 .O_NR_done(nr_done_i),
 .O_NR_error(nr_error_i),
 .M_AXI_ACLK(clk),
 .M_AXI_ARESETn(rst_n),
 .M_AXI_AWID(awid),
 .M_AXI_AWADDR(awaddr),
 .M_AXI_AWLEN(awlen),
 .M_AXI_AWSIZE(awsize),
 .M_AXI_AWBURST(awburst),
 .M_AXI_AWLOCK(),
 .M_AXI_AWCACHE(),
 .M_AXI_AWPROT(),
 .M_AXI_AWQOS(),
 .M_AXI_AWVALID(awvalid),
 .M_AXI_AWREADY(awready),
 .M_AXI_WDATA(wdata),
 .M_AXI_WSTRB(wstrb),
 .M_AXI_WLAST(wlast),
 .M_AXI_WVALID(wvalid),
 .M_AXI_WREADY(wready),
 .M_AXI_BID(8'd0),
 .M_AXI_BRESP(bresp),
 .M_AXI_BVALID(bvalid),
 .M_AXI_BREADY(bready),
 .M_AXI_ARID(arid),
 .M_AXI_ARADDR(araddr),
 .M_AXI_ARLEN(arlen),
 .M_AXI_ARSIZE(arsize),
 .M_AXI_ARBURST(arburst),
 .M_AXI_ARLOCK(),
 .M_AXI_ARCACHE(),
 .M_AXI_ARPROT(),
 .M_AXI_ARQOS(),
 .M_AXI_ARVALID(arvalid),
 .M_AXI_ARREADY(arready),
 .M_AXI_RID(8'd0),
 .M_AXI_RDATA(rdata),
 .M_AXI_RRESP(rresp),
 .M_AXI_RLAST(rlast),
 .M_AXI_RVALID(rvalid),
 .M_AXI_RREADY(rready));

 function automatic integer memory_index(input [29:0] a);
  if(a<30'h10000000 || a>=30'h18000000)$fatal(1,"DDR address outside full-model window %h",a);
  memory_index=a-30'h10000000;
 endfunction
 initial begin : load_model
  string model_file;integer fd,addr,n;reg[127:0]word128;
  for(integer z=0;z<MEM_BYTES;z=z+1)mem[z]=0;
  if(!$value$plusargs("MODEL=%s",model_file))model_file="results/connected_model.hex";
  fd=$fopen(model_file,"r");if(fd==0)$fatal(1,"missing model image %s",model_file);
  while(!$feof(fd))begin
   if($fscanf(fd,"%h %h\n",addr,word128)==2)begin
    if(addr<0||addr+16>MEM_BYTES)$fatal(1,"model address overflow %h",addr);
    for(n=0;n<16;n=n+1)mem[addr+n]=word128[n*8+:8];
   end
  end
  $fclose(fd);
  // Poison all producer outputs. References are separate simulation-private
  // files, never loaded into DUT-accessible DDR.
  for(integer z='h400000;z<'ha40000;z=z+1)mem[z]=8'ha5;
  for(integer z='hb00000;z<'h2400000;z=z+1)mem[z]=8'ha5;
  for(integer z='h2400000;z<'h252c000;z=z+1)mem[z]=8'ha5;
 end
 // A byte-addressed independent AXI RAM. AW/W, R and delayed B all stall.
 // The physical address remains checked; only storage indexing is sparse.
 always @(posedge clk)begin
  cycles<=cycles+1;
  if(!rst_n)begin
   awready<=0;arready<=0;wready<=0;bvalid<=0;rvalid<=0;rlast<=0;
   wactive<=0;ractive<=0;btimer<=0;wremaining<=0;rremaining<=0;
  end else begin
   awready<=!wactive&&!bvalid&&btimer==0&&(!STALL||cycles%5!=1);
   arready<=!ractive&&!rvalid&&(!STALL||cycles%7!=2);
   wready<=wactive&&(!STALL||cycles%4!=1);
   if(u_ddr.WR_S==0 && u_ddr.arb_valid)begin
    grants<=grants+1;
    if(|u_ddr.arb_grant_oh[10:9])npu_grants<=npu_grants+1;else legacy_grants<=legacy_grants+1;
    for(k=0;k<11;k=k+1)begin
     if(!u_ddr.arb_requests[k] || u_ddr.arb_grant_oh[k])grant_wait[k]=0;
     else begin
      grant_wait[k]=grant_wait[k]+1;
      if(grant_wait[k]>max_wait)max_wait=grant_wait[k];
      if(grant_wait[k]>10)$fatal(1,"round robin starvation client=%0d",k);
     end
    end
   end
   if(awvalid&&awready)begin
    if(wactive)$fatal(1,"AW while write busy");
    if(awaddr[4:0]!=0 || awsize!=5 || awburst!=1 || (awaddr[11:0]+(awlen+1)*32)>4096)$fatal(1,"bad AW shape");
    wactive<=1;awready<=0;waddr<=memory_index(awaddr);wremaining<=awlen+1;
    aw_count<=aw_count+1;wbad<=(awaddr[29:28]==1)?inject_write_error:cpu_error;
    if(awaddr[29:28]==1)npu_aw_count<=npu_aw_count+1;
   end
   if(wvalid&&wready)begin
    if(!wactive || wlast!=(wremaining==1))$fatal(1,"bad W owner/last");
    for(k=0;k<32;k=k+1)if(wstrb[k])mem[waddr+k]<=wdata[k*8+:8];
    waddr<=waddr+32;wremaining<=wremaining-1;
    if(wremaining==1)begin wactive<=0;wready<=0;btimer<=DELAY;bresp<=wbad?2:0;end
   end
   if(btimer>0)begin
    btimer<=btimer-1;if(btimer==1)bvalid<=1;
   end
   if(bvalid&&bready)begin bvalid<=0;b_count<=b_count+1;end
   if(arvalid&&arready)begin
    if(ractive)$fatal(1,"AR while read busy");
    if(araddr[4:0]!=0 || arsize!=5 || arburst!=1 || (araddr[11:0]+(arlen+1)*32)>4096)$fatal(1,"bad AR shape");
    ractive<=1;arready<=0;raddr<=memory_index(araddr);rremaining<=arlen+1;rtimer<=READ_LATENCY;
    ar_count<=ar_count+1;rbad<=inject_read_error&&(araddr[29:28]==1);
    if(araddr[29:28]==1)npu_ar_count<=npu_ar_count+1;
   end
   if(rvalid&&rready)begin
    rvalid<=0;raddr<=raddr+32;rremaining<=rremaining-1;
    if(rremaining==1)ractive<=0;
   end
   if(rtimer>0)rtimer<=rtimer-1;
   if(ractive&&!rvalid&&rtimer==0&&(!STALL||cycles%3!=1))begin
    rvalid<=1;rlast<=(rremaining==1);rresp<=rbad?2:0;
    for(k=0;k<32;k=k+1)rdata[k*8+:8]<=mem[raddr+k];
   end
  end
 end
endmodule
