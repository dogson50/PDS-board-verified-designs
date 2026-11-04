`timescale 1ns/1ps
module shared_dma_fixture #(parameter DELAY=23, parameter READ_LATENCY=7, parameter MEM_BYTES=134217728, parameter STALL=1)(
 input wire clk,ddr_clk,video_clk,npu_clk,rst_n,input wire video_enable,
 input wire video_acquire,output wire video_valid_o,output wire[31:0]video_base_o,
 input wire inject_read_error,inject_write_error,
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

 wire[29:0]s_awaddr,s_araddr;wire[7:0]s_awid,s_arid,s_bid,s_rid,s_awlen,s_arlen;
 wire[2:0]s_awsize,s_arsize;wire[1:0]s_awburst,s_arburst,s_bresp,s_rresp;
 wire s_awvalid,s_awready,s_wvalid,s_wready,s_wlast,s_bvalid,s_bready;
 wire s_arvalid,s_arready,s_rvalid,s_rready,s_rlast;
 wire[255:0]s_wdata,s_rdata;wire[31:0]s_wstrb;
 reg[7:0]bid=0,rid=0;wire cdc_source_error,cdc_destination_error;
 p125_ddr_axi_cdc #(.ADDR_WIDTH(30),.DATA_WIDTH(256),.ID_WIDTH(8),.FIFO_ADDR_WIDTH(3)) ddr_cdc(
 .s_clk_i(clk),.m_clk_i(ddr_clk),.common_rst_i(!rst_n),
 .s_awid_i(s_awid),.m_awid_o(awid),
 .s_awaddr_i(s_awaddr),.m_awaddr_o(awaddr),
 .s_awlen_i(s_awlen),.m_awlen_o(awlen),
 .s_awsize_i(s_awsize),.m_awsize_o(awsize),
 .s_awburst_i(s_awburst),.m_awburst_o(awburst),
 .s_awvalid_i(s_awvalid),.m_awvalid_o(awvalid),
 .s_awready_o(s_awready),.m_awready_i(awready),
 .s_wdata_i(s_wdata),.m_wdata_o(wdata),
 .s_wstrb_i(s_wstrb),.m_wstrb_o(wstrb),
 .s_wlast_i(s_wlast),.m_wlast_o(wlast),
 .s_wvalid_i(s_wvalid),.m_wvalid_o(wvalid),
 .s_wready_o(s_wready),.m_wready_i(wready),
 .s_bresp_o(s_bresp),.m_bresp_i(bresp),
 .s_bvalid_o(s_bvalid),.m_bvalid_i(bvalid),
 .s_bready_i(s_bready),.m_bready_o(bready),
 .s_arid_i(s_arid),.m_arid_o(arid),
 .s_araddr_i(s_araddr),.m_araddr_o(araddr),
 .s_arlen_i(s_arlen),.m_arlen_o(arlen),
 .s_arsize_i(s_arsize),.m_arsize_o(arsize),
 .s_arburst_i(s_arburst),.m_arburst_o(arburst),
 .s_arvalid_i(s_arvalid),.m_arvalid_o(arvalid),
 .s_arready_o(s_arready),.m_arready_i(arready),
 .s_rdata_o(s_rdata),.m_rdata_i(rdata),
 .s_rresp_o(s_rresp),.m_rresp_i(rresp),
 .s_rlast_o(s_rlast),.m_rlast_i(rlast),
 .s_rvalid_o(s_rvalid),.m_rvalid_i(rvalid),
 .s_rready_i(s_rready),.m_rready_o(rready),
 .s_bid_o(s_bid),.m_bid_i(bid),
 .s_rid_o(s_rid),.m_rid_i(rid),
 .s_awlock_i(1'd0),.m_awlock_o(),
 .s_awcache_i(4'd0),.m_awcache_o(),
 .s_awprot_i(3'd0),.m_awprot_o(),
 .s_awqos_i(4'd0),.m_awqos_o(),
 .s_awregion_i(4'd0),.m_awregion_o(),
 .s_arlock_i(1'd0),.m_arlock_o(),
 .s_arcache_i(4'd0),.m_arcache_o(),
 .s_arprot_i(3'd0),.m_arprot_o(),
 .s_arqos_i(4'd0),.m_arqos_o(),
 .s_arregion_i(4'd0),.m_arregion_o(),
 .s_protocol_error_o(cdc_source_error),.m_protocol_error_o(cdc_destination_error));
 wire [29:0] awaddr,araddr;
 wire [7:0] awid,arid,awlen,arlen;
 wire [2:0] awsize,arsize;wire [1:0] awburst,arburst;
 wire awvalid,arvalid,wvalid,wlast,bready,rready;
 reg awready=0,arready=0,wready=0,bvalid=0,rvalid=0,rlast=0;
 reg [1:0] bresp=0,rresp=0;
 wire [255:0] wdata;wire [31:0] wstrb;reg [255:0] rdata=0;
 reg [7:0] mem[0:MEM_BYTES-1];
 integer cycles=0,aw_count=0,ar_count=0,npu_aw_count=0,npu_ar_count=0,b_count=0;
 integer all_aw_count=0,all_b_count=0,all_ar_count=0;
 integer waddr=0,wremaining=0,raddr=0,rremaining=0,btimer=0,rtimer=0;
 integer i,k;reg wactive=0,ractive=0;reg wbad=0,rbad=0;
 integer grants=0,npu_grants=0,legacy_grants=0;
 reg [10:0] waited=0;integer grant_wait[0:10];integer max_wait=0;
 initial for(i=0;i<11;i=i+1)grant_wait[i]=0;

 // Verification traffic only: actual video FIFO clients and strict frame
 // commit; buffer1 is written with a repeating coordinate pattern. Camera,
 // display pipeline and rotating triple-buffer management are not modeled.
 integer vx=0,vy=0,video_frames=0;longint video_pixels=0,video_underflows=0;
 wire video_sync=video_enable&&vy<5;
 wire video_active=video_enable&&vy>=25&&vy<745&&vx<1280;
 // Actual R0 requires a committed W0 frame. Warm up one camera frame,
 // then release CPU boot; its upload finishes after display prefetch starts.
 wire video_read_active=video_active&&video_frames>0;
 wire video_last=video_active&&vx==1279;
 reg[7:0]camera_input[0:1843199];
 initial begin
  string path;integer fd,n;
  if(!$value$plusargs("CAMERA565=%s",path))$fatal(1,"missing RGB565 video source");
  fd=$fopen(path,"rb");n=$fread(camera_input,fd);$fclose(fd);
  if(n!=1843200)$fatal(1,"RGB565 camera input length");
 end
 function automatic[15:0]video_word(input integer idx);
  if(idx<0||idx>=921600)return 0;
  return {camera_input[idx*2+1],camera_input[idx*2]};
 endfunction
 wire[15:0]video_pixel=video_word((vy-25)*1280+vx);
 wire[15:0]video_out;wire video_valid,video_user,video_out_last;
 reg[7:0]video_mem[0:5529599];reg wvideo=0,rvideo=0;
 function automatic integer video_index(input[29:0]a);
  // Actual DMA uses {8bit_buffer,24bit_offset}: buffers are16MiB apart,
  // while the independent sparse backing store holds only three real frames.
  if(a>=30'h03000000||a[23:0]>=1843200)$fatal(1,"VIDEO_ADDRESS_RANGE %h",a);
  video_index=int'(a[25:24])*1843200+int'(a[23:0]);
 endfunction
 initial for(integer z=0;z<5529600;z++)video_mem[z]=8'ha5;
 always@(posedge video_clk)begin
  if(!rst_n)begin vx<=0;vy<=0;video_frames<=0;video_pixels<=0;video_underflows<=0;end
  else begin
   if(vx==1649)begin vx<=0;vy<=(vy==749)?0:vy+1;if(vy==749)video_frames<=video_frames+1;end else vx<=vx+1;
   if(video_read_active)begin
    if(!video_valid)begin video_underflows<=video_underflows+1;$fatal(1,"VIDEO_UNDERFLOW x=%0d y=%0d",vx,vy);end
    if(video_out!==video_pixel||video_user!==(vx==0&&vy==25)||video_out_last!==(vx==1279))
      $fatal(1,"VIDEO_ORACLE x=%0d y=%0d got=%h want=%h user=%b last=%b",vx,vy,video_out,video_pixel,video_user,video_out_last);
    video_pixels<=video_pixels+1;
   end
  end
 end
 always@(posedge clk)if(rst_n&&cdc_source_error)$fatal(1,"DDR_CDC_SOURCE_PROTOCOL");
 always@(posedge ddr_clk)if(rst_n&&cdc_destination_error)$fatal(1,"DDR_CDC_DESTINATION_PROTOCOL");
 always@(posedge video_clk)if(rst_n&&video_enable&&u_ddr.g_w0_enabled.u_W0FIFO_VIDEO.w0fifo_wen&&u_ddr.g_w0_enabled.u_W0FIFO_VIDEO.O_W0_full)
   $fatal(1,"VIDEO_WRITE_FIFO_OVERFLOW");
 longint read_bytes=0,write_bytes=0,video_read_bytes=0,video_write_bytes=0;
 longint npu_requested_read_bytes=0,npu_requested_write_bytes=0;
 always@(posedge clk)if(rst_n)begin
  if(nr_req_o&&nr_grant_i)npu_requested_read_bytes+=nr_beats_o*32;
  if(nw_req_o&&nw_grant_i)npu_requested_write_bytes+=nw_beats_o*32;
 end
 final $display("DDR_REALISM native_mhz=125 read_bytes=%0d write_bytes=%0d video_read_bytes=%0d video_write_bytes=%0d npu_requested_read_bytes=%0d npu_requested_write_bytes=%0d video_pixels=%0d video_underflows=%0d model_board_calibrated=0 vendor_ddr_controller=0",read_bytes,write_bytes,video_read_bytes,video_write_bytes,npu_requested_read_bytes,npu_requested_write_bytes,video_pixels,video_underflows);

 final if(video_enable&&video_pixels>0)begin
  if(video_write_bytes<1843200||video_read_bytes<video_pixels*2)
    $fatal(1,"VIDEO_TRANSFER_COVERAGE write=%0d read=%0d pixels=%0d",video_write_bytes,video_read_bytes,video_pixels);
  $display("VIDEO_POISON_COVERAGE write=%0d read=%0d pixels=%0d expected_preloaded=0",video_write_bytes,video_read_bytes,video_pixels);
 end
 wire video_frame_done,video_frame_error,lease_error;
 wire[7:0]video_frame_bank,video_write_bank,video_display_bank;
 wire[31:0]lease_frames;
 p232_video_lease lease(.ui_clk(clk),.ui_rst_n(rst_n),.npu_clk,.npu_rst_n(rst_n),
  .frame_done_i(video_frame_done),.frame_error_i(video_frame_error),.frame_bank_i(video_frame_bank),
  .acquire_i(video_acquire),.write_bank_o(video_write_bank),.display_bank_o(video_display_bank),
  .valid_o(video_valid_o),.base_o(video_base_o),.frames_o(lease_frames),.error_o(lease_error));
 longint camera_read_bytes=0;
 always@(posedge clk)if(rst_n)begin
  if(lease_error)$fatal(1,"RGB565 video lease error");
  if(nr_req_o&&nr_grant_i&&nr_addr_o<32'h03000000)begin
   if(!lease.grant||nr_addr_o[25:24]!=lease.pinned_bank||
      nr_addr_o[23:0]+nr_beats_o*32>1843200)$fatal(1,"RGB565 NPU read outside pinned video bank");
   camera_read_bytes+=nr_beats_o*32;
  end
 end
 final if(camera_read_bytes!=921600)$fatal(1,"RGB565 actual video DDR read coverage %0d",camera_read_bytes);
 final $display("RGB565_LIVE_VIDEO source_read_bytes=%0d completed_frames=%0d pinned_bank=%0d",camera_read_bytes,lease_frames,lease.pinned_bank);
 DMA4DDR_ctrl_v1 #(.ENABLE_NPU(1),.ENABLE_VSYNC(1),
  .ENABLE_W0(1),.ENABLE_W3(0),.ENABLE_R0(1),.ENABLE_R1(0),.ENABLE_R4(0),
  .W0_DATAWIDTH(16),.W0_XSIZE(1280),.W0_XSTRIDE(1280),.W0_YSIZE(720),.W0_XDIV(2),.W0_BUFSIZE(3),.W0_BASEADDR(30'd0),
  .R0_DATAWIDTH(16),.R0_XSIZE(1280),.R0_XSTRIDE(1280),.R0_YSIZE(720),.R0_XDIV(2),.R0_BUFSIZE(3),.R0_BASEADDR(30'd0),
  .W1_BUFDEPTH(256),.W2_BUFDEPTH(256),.R2_BUFDEPTH(256),.R3_BUFDEPTH(256)) u_ddr(
 .O_VIDEO_frame_done(video_frame_done),.O_VIDEO_frame_error(video_frame_error),.O_VIDEO_frame_bank(video_frame_bank),
 .I_ui_clk(clk),
 .I_ui_rstn(rst_n),
 .sys_rst_n(rst_n),
 .I_W0_en(video_enable),
 .I_W0_wclk(video_clk),
 .I_W0_tuser(video_sync),
 .I_W0_tvalid(video_active),
 .I_W0_tdata(video_pixel),
 .I_W0_tlast(video_last),
 .O_W0_tready(),
 .O_W0_sync_cnt(),
 .I_W0_buf(video_write_bank),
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
 .I_R0_en(video_sync),
 .I_R0sync_en(1'b0),
 .I_R0_rclk(video_clk),
 .I_R0_tready(video_read_active),
 .O_R0_tuser(video_user),
 .O_R0_tvalid(video_valid),
 .O_R0_tdata(video_out),
 .O_R0_vrst(),
 .O_R0_tlast(video_out_last),
 .O_R0_sync_cnt(),
 .I_R0_buf(video_display_bank),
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
 .M_AXI_AWID(s_awid),
 .M_AXI_AWADDR(s_awaddr),
 .M_AXI_AWLEN(s_awlen),
 .M_AXI_AWSIZE(s_awsize),
 .M_AXI_AWBURST(s_awburst),
 .M_AXI_AWLOCK(),
 .M_AXI_AWCACHE(),
 .M_AXI_AWPROT(),
 .M_AXI_AWQOS(),
 .M_AXI_AWVALID(s_awvalid),
 .M_AXI_AWREADY(s_awready),
 .M_AXI_WDATA(s_wdata),
 .M_AXI_WSTRB(s_wstrb),
 .M_AXI_WLAST(s_wlast),
 .M_AXI_WVALID(s_wvalid),
 .M_AXI_WREADY(s_wready),
 .M_AXI_BID(s_bid),
 .M_AXI_BRESP(s_bresp),
 .M_AXI_BVALID(s_bvalid),
 .M_AXI_BREADY(s_bready),
 .M_AXI_ARID(s_arid),
 .M_AXI_ARADDR(s_araddr),
 .M_AXI_ARLEN(s_arlen),
 .M_AXI_ARSIZE(s_arsize),
 .M_AXI_ARBURST(s_arburst),
 .M_AXI_ARLOCK(),
 .M_AXI_ARCACHE(),
 .M_AXI_ARPROT(),
 .M_AXI_ARQOS(),
 .M_AXI_ARVALID(s_arvalid),
 .M_AXI_ARREADY(s_arready),
 .M_AXI_RID(s_rid),
 .M_AXI_RDATA(s_rdata),
 .M_AXI_RRESP(s_rresp),
 .M_AXI_RLAST(s_rlast),
 .M_AXI_RVALID(s_rvalid),
 .M_AXI_RREADY(s_rready));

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
 always@(posedge clk)if(rst_n)begin
   if(u_ddr.WR_S==0 && u_ddr.arb_valid)begin
    grants<=grants+1;
    if(|u_ddr.arb_grant_oh[10:9])npu_grants<=npu_grants+1;else legacy_grants<=legacy_grants+1;
    for(k=0;k<11;k=k+1)begin
     if(!u_ddr.arb_requests[k] || u_ddr.arb_grant_oh[k])grant_wait[k]=0;
     else begin
      grant_wait[k]=grant_wait[k]+1;
      if(grant_wait[k]>max_wait)max_wait=grant_wait[k];
      if(grant_wait[k]>10)$fatal(1,"bounded arbitration starvation client=%0d",k);
     end
    end
   end
 end
 // A byte-addressed independent AXI RAM. AW/W, R and delayed B all stall.
 // The physical address remains checked; only storage indexing is sparse.
 always @(posedge ddr_clk)begin
  cycles<=cycles+1;
  if(!rst_n)begin
   awready<=0;arready<=0;wready<=0;bvalid<=0;rvalid<=0;rlast<=0;
   wactive<=0;ractive<=0;btimer<=0;wremaining<=0;rremaining<=0;
  end else begin
   awready<=!wactive&&!bvalid&&btimer==0&&(!STALL||cycles%5!=1);
   arready<=!ractive&&!rvalid&&(!STALL||cycles%7!=2);
   wready<=wactive&&(!STALL||cycles%4!=1);
   if(awvalid&&awready)begin
    if(wactive)$fatal(1,"AW while write busy");
    if(awaddr[4:0]!=0 || awsize!=5 || awburst!=1 || (awaddr[11:0]+(awlen+1)*32)>4096)$fatal(1,"bad AW shape");
    wactive<=1;awready<=0;waddr<=(awaddr<30'h03000000)?video_index(awaddr):memory_index(awaddr);wvideo<=(awaddr<30'h03000000);bid<=awid;wremaining<=awlen+1;
    all_aw_count<=all_aw_count+1;if(awaddr>=30'h03000000)aw_count<=aw_count+1;wbad<=(awaddr[29:28]==1)?inject_write_error:cpu_error;
    if(awaddr[29:28]==1)npu_aw_count<=npu_aw_count+1;
   end
   if(wvalid&&wready)begin
    if(!wactive || wlast!=(wremaining==1))$fatal(1,"bad W owner/last");
    for(k=0;k<32;k=k+1)if(wstrb[k])begin if(wvideo)video_mem[waddr+k]<=wdata[k*8+:8];else mem[waddr+k]<=wdata[k*8+:8];write_bytes++;if(wvideo)video_write_bytes++;end
    waddr<=waddr+32;wremaining<=wremaining-1;
    if(wremaining==1)begin wactive<=0;wready<=0;btimer<=DELAY;bresp<=wbad?2:0;end
   end
   if(btimer>0)begin
    btimer<=btimer-1;if(btimer==1)bvalid<=1;
   end
   if(bvalid&&bready)begin bvalid<=0;all_b_count<=all_b_count+1;if(!wvideo)b_count<=b_count+1;end
   if(arvalid&&arready)begin
    if(ractive)$fatal(1,"AR while read busy");
    if(araddr[4:0]!=0 || arsize!=5 || arburst!=1 || (araddr[11:0]+(arlen+1)*32)>4096)$fatal(1,"bad AR shape");
    ractive<=1;arready<=0;raddr<=(araddr<30'h03000000)?video_index(araddr):memory_index(araddr);rvideo<=(araddr<30'h03000000);rid<=arid;rremaining<=arlen+1;rtimer<=READ_LATENCY;
    all_ar_count<=all_ar_count+1;if(araddr>=30'h03000000)ar_count<=ar_count+1;rbad<=inject_read_error&&(araddr[29:28]==1);
    if(araddr[29:28]==1)npu_ar_count<=npu_ar_count+1;
   end
   if(rvalid&&rready)begin
    read_bytes+=32;if(rvideo)video_read_bytes+=32;
    rvalid<=0;raddr<=raddr+32;rremaining<=rremaining-1;
    if(rremaining==1)ractive<=0;
   end
   if(rtimer>0)rtimer<=rtimer-1;
   if(ractive&&!rvalid&&rtimer==0&&(!STALL||cycles%3!=1))begin
    rvalid<=1;rlast<=(rremaining==1);rresp<=rbad?2:0;
    for(k=0;k<32;k=k+1)rdata[k*8+:8]<=rvideo?video_mem[raddr+k]:mem[raddr+k];
   end
  end
 end
endmodule
