`timescale 1ns/1ps
module integrated_dma_fixture #(parameter H=64,V=16,DELAY=37,PIPELINED_B=0)(
 input wire vclk,pclk,mclk,
 input wire vu,vv,vl,abort_toggle,
 input wire [31:0] vd,
 input wire [7:0] wb,rb,
 output wire commit,full,abort_done,
 output wire [7:0] committed_buf,
 input wire ren,rready_pixel,
 output wire ru,rv,rl,
 output wire [31:0] rd,rseq,
 output wire rseq_valid,
 input wire [31:0] ci_addr,ci_words,
 input wire ci_start,ci_ready,
 output wire [31:0] ci_data,
 output wire ci_valid,ci_last,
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
 wire [29:0] d_awaddr,d_araddr;
 wire [7:0] d_awid,d_arid,d_awlen,d_arlen,d_bid,d_rid;
 wire [2:0] d_awsize,d_arsize; wire [1:0] d_awburst,d_arburst,d_bresp,d_rresp;
 wire d_awvalid,d_arvalid,d_wvalid,d_wlast,d_bready,d_rready;
 wire d_awready,d_arready,d_wready,d_bvalid,d_rvalid,d_rlast;
 wire [255:0] d_wdata,d_rdata; wire [31:0] d_wstrb;
 reg [7:0] bid=0,rid=0; wire memory_active;
 wire [29:0] awaddr,araddr;
 wire [7:0] awid,arid,awlen,arlen;
 wire [2:0] awsize,arsize;wire [1:0] awburst,arburst;
 wire awvalid,arvalid,wvalid,wlast,bready,rready;
 reg awready=0,arready=0,wready=0,bvalid=0,rvalid=0,rlast=0;
 reg [1:0] bresp=0,rresp=0;
 wire [255:0] wdata;wire [31:0] wstrb;reg [255:0] rdata=0;
 reg [7:0] mem[0:16777215];
 function automatic integer memory_index(input [29:0] a);
  // Production frame slots are 16 MiB apart; compact their first 4 MiB
  // separately so all three 720p RGB888 slots fit this functional model.
  if(a<30'h03000000 && a[23:0]<24'h400000)
    memory_index=(a[25:24]*4194304)+a[21:0];
  else if(a>=30'h04000000&&a<30'h04100000)memory_index=12582912+a[19:0];
  else if(a>=30'h10000000&&a<30'h10100000)memory_index=13631488+a[19:0];
  else begin $fatal(1,"unmodelled joint DDR address %h",a);memory_index=0;end
 endfunction
 integer response_write=0,response_read=0,max_pending_B=0;
 integer response_due[0:255];reg [1:0] response_status[0:255];reg [7:0] response_id[0:255],write_id=0;
 integer cycles=0,aw_count=0,ar_count=0,npu_aw_count=0,npu_ar_count=0,b_count=0;
 integer waddr=0,wremaining=0,raddr=0,rremaining=0,btimer=0;
 integer i,k;reg wactive=0,ractive=0;reg wbad=0,rbad=0;
 integer grants=0,npu_grants=0,legacy_grants=0;
 reg [10:0] waited=0;integer grant_wait[0:10];integer max_wait=0;
 initial for(i=0;i<11;i=i+1)grant_wait[i]=0;
 DMA4DDR_ctrl_v1 #(.ENABLE_NPU(0),.ENABLE_VSYNC(1),
 .W0_PACKET_MODE(1),.R0_FRAME_DESCRIPTOR_ENABLE(1),
 .W0_XSIZE(H),.W0_XSTRIDE(H),.W0_YSIZE(V),.W0_BUFSIZE(3),
 .R0_XSIZE(H),.R0_XSTRIDE(H),.R0_YSIZE(V),.R0_BUFSIZE(3),
  .ENABLE_W0(1),.ENABLE_W3(0),.ENABLE_R0(1),.ENABLE_R1(0),.ENABLE_R4(0),
  .W1_BUFDEPTH(256),.W2_BUFDEPTH(256),.R2_BUFDEPTH(256),.R3_BUFDEPTH(256)) u_ddr(
 .I_ui_clk(clk),
 .I_W0_abort_toggle(abort_toggle),.O_W0_abort_done_toggle(abort_done),
 .O_diag_w0_done(commit),.O_diag_w0_full(full),.O_diag_w0_bufn(committed_buf),
 .O_R0_frame_sequence(rseq),.O_R0_frame_sequence_valid(rseq_valid),
 .I_ui_rstn(rst_n),
 .sys_rst_n(rst_n),
 .I_W0_en(1'b1),
 .I_W0_wclk(vclk),
 .I_W0_tuser(vu),
 .I_W0_tvalid(vv),
 .I_W0_tdata(vd),
 .I_W0_tlast(vl),
 .O_W0_tready(),
 .O_W0_sync_cnt(),
 .I_W0_buf(wb),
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
 .I_R0_en(ren),
 .I_R0sync_en(32'd0),
 .I_R0_rclk(pclk),
 .I_R0_tready(rready_pixel),
 .O_R0_tuser(ru),
 .O_R0_tvalid(rv),
 .O_R0_tdata(rd),
 .O_R0_vrst(),
 .O_R0_tlast(rl),
 .O_R0_sync_cnt(),
 .I_R0_buf(rb),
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
 .R3_addr_base(ci_addr),
 .R3_read_start(ci_start),
 .R3_filesize(ci_words),
 .I_R3_rclk(clk),
 .I_R3_tready(ci_ready),
 .O_R3_tdata(ci_data),
 .R3_MS(),
 .O_R3_tvalid(ci_valid),
 .O_R3_tuser(),
 .O_R3_tlast(ci_last),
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
 .M_AXI_AWID(d_awid),
 .M_AXI_AWADDR(d_awaddr),
 .M_AXI_AWLEN(d_awlen),
 .M_AXI_AWSIZE(d_awsize),
 .M_AXI_AWBURST(d_awburst),
 .M_AXI_AWLOCK(),
 .M_AXI_AWCACHE(),
 .M_AXI_AWPROT(),
 .M_AXI_AWQOS(),
 .M_AXI_AWVALID(d_awvalid),
 .M_AXI_AWREADY(d_awready),
 .M_AXI_WDATA(d_wdata),
 .M_AXI_WSTRB(d_wstrb),
 .M_AXI_WLAST(d_wlast),
 .M_AXI_WVALID(d_wvalid),
 .M_AXI_WREADY(d_wready),
 .M_AXI_BID(d_bid),
 .M_AXI_BRESP(d_bresp),
 .M_AXI_BVALID(d_bvalid),
 .M_AXI_BREADY(d_bready),
 .M_AXI_ARID(d_arid),
 .M_AXI_ARADDR(d_araddr),
 .M_AXI_ARLEN(d_arlen),
 .M_AXI_ARSIZE(d_arsize),
 .M_AXI_ARBURST(d_arburst),
 .M_AXI_ARLOCK(),
 .M_AXI_ARCACHE(),
 .M_AXI_ARPROT(),
 .M_AXI_ARQOS(),
 .M_AXI_ARVALID(d_arvalid),
 .M_AXI_ARREADY(d_arready),
 .M_AXI_RID(d_rid),
 .M_AXI_RDATA(d_rdata),
 .M_AXI_RRESP(d_rresp),
 .M_AXI_RLAST(d_rlast),
 .M_AXI_RVALID(d_rvalid),
 .M_AXI_RREADY(d_rready));

    wire ddr_cdc_source_error, ddr_cdc_destination_error;
    axi32_async_cdc #(
        .ADDR_WIDTH(30), .DATA_WIDTH(256),
        .ID_WIDTH(8), .FIFO_ADDR_WIDTH(3)
    ) u_cdc (
        .s_clk_i(clk), .m_clk_i(mclk),
        .common_rst_i(!rst_n),
        .s_active_o(), .m_active_o(memory_active),
        .s_awvalid_i(d_awvalid), .m_awvalid_o(awvalid),
        .s_awaddr_i(d_awaddr), .m_awaddr_o(awaddr),
        .s_awid_i(d_awid), .m_awid_o(awid),
        .s_awlen_i(d_awlen), .m_awlen_o(awlen),
        .s_awsize_i(d_awsize), .m_awsize_o(awsize),
        .s_awburst_i(d_awburst), .m_awburst_o(awburst),
        .s_wvalid_i(d_wvalid), .m_wvalid_o(wvalid),
        .s_wdata_i(d_wdata), .m_wdata_o(wdata),
        .s_wstrb_i(d_wstrb), .m_wstrb_o(wstrb),
        .s_wlast_i(d_wlast), .m_wlast_o(wlast),
        .s_arvalid_i(d_arvalid), .m_arvalid_o(arvalid),
        .s_araddr_i(d_araddr), .m_araddr_o(araddr),
        .s_arid_i(d_arid), .m_arid_o(arid),
        .s_arlen_i(d_arlen), .m_arlen_o(arlen),
        .s_arsize_i(d_arsize), .m_arsize_o(arsize),
        .s_arburst_i(d_arburst), .m_arburst_o(arburst),
        .s_bready_i(d_bready), .m_bready_o(bready),
        .s_rready_i(d_rready), .m_rready_o(rready),
        .s_awready_o(d_awready), .m_awready_i(awready),
        .s_wready_o(d_wready), .m_wready_i(wready),
        .s_arready_o(d_arready), .m_arready_i(arready),
        .s_bvalid_o(d_bvalid), .m_bvalid_i(bvalid),
        .s_bid_o(d_bid), .m_bid_i(bid),
        .s_bresp_o(d_bresp), .m_bresp_i(bresp),
        .s_rvalid_o(d_rvalid), .m_rvalid_i(rvalid),
        .s_rdata_o(d_rdata), .m_rdata_i(rdata),
        .s_rid_o(d_rid), .m_rid_i(rid),
        .s_rresp_o(d_rresp), .m_rresp_i(rresp),
        .s_rlast_o(d_rlast), .m_rlast_i(rlast),
        .s_awlock_i(1'b0), .m_awlock_o(),
        .s_awcache_i(4'b0), .m_awcache_o(),
        .s_awprot_i(3'b0), .m_awprot_o(),
        .s_awqos_i(4'b0), .m_awqos_o(),
        .s_awregion_i(4'b0), .m_awregion_o(),
        .s_arlock_i(1'b0), .m_arlock_o(),
        .s_arcache_i(4'b0), .m_arcache_o(),
        .s_arprot_i(3'b0), .m_arprot_o(),
        .s_arqos_i(4'b0), .m_arqos_o(),
        .s_arregion_i(4'b0), .m_arregion_o(),
        .s_idle_o(), .m_idle_o(),
        .s_write_outstanding_o(), .s_write_data_outstanding_o(),
        .s_read_outstanding_o(), .s_write_partial_o(),
        .m_write_outstanding_o(), .m_write_data_outstanding_o(),
        .m_read_outstanding_o(), .m_write_partial_o(),
        .s_protocol_error_o(ddr_cdc_source_error),
        .m_protocol_error_o(ddr_cdc_destination_error)
    );

 // A byte-addressed independent AXI RAM. AW/W, R and delayed B all stall.
 // The physical address remains checked; only storage indexing is sparse.
 always @(posedge mclk)begin
  cycles<=cycles+1;
  if(!rst_n || !memory_active)begin
   awready<=0;arready<=0;wready<=0;bvalid<=0;rvalid<=0;rlast<=0;
   wactive<=0;ractive<=0;btimer<=0;wremaining<=0;rremaining<=0;response_write<=0;response_read<=0;
   aw_count<=0;ar_count<=0;b_count<=0;max_pending_B<=0;npu_aw_count<=0;npu_ar_count<=0;
  end else begin
   awready<=!wactive&&(PIPELINED_B?(response_write-response_read<16):(!bvalid&&btimer==0))&&(cycles%5!=1);
   arready<=!ractive&&!rvalid&&(cycles%7!=2);
   wready<=wactive&&(cycles%4!=1);
   if(awvalid&&awready)begin
    if(wactive)$fatal(1,"AW while write busy");
    if(awaddr[4:0]!=0 || awsize!=5 || awburst!=1 || (awaddr[11:0]+(awlen+1)*32)>4096)$fatal(1,"bad AW shape addr=%h len=%0d size=%0d burst=%0d",awaddr,awlen,awsize,awburst);
    write_id<=awid;if(!PIPELINED_B)bid<=awid;wactive<=1;awready<=0;waddr<=memory_index(awaddr);wremaining<=awlen+1;
    aw_count<=aw_count+1;wbad<=(awaddr[29:28]==1)?inject_write_error:cpu_error;
    if(awaddr[29:28]==1)npu_aw_count<=npu_aw_count+1;
   end
   if(wvalid&&wready)begin
    if(!wactive || wlast!=(wremaining==1))$fatal(1,"bad W owner/last");
    for(k=0;k<32;k=k+1)if(wstrb[k])mem[waddr+k]<=wdata[k*8+:8];
    waddr<=waddr+32;wremaining<=wremaining-1;
    if(wremaining==1)begin
      wactive<=0;wready<=0;
      if(PIPELINED_B)begin
        response_due[response_write%256]<=cycles+DELAY;
        response_status[response_write%256]<=wbad?2:0;
        response_id[response_write%256]<=write_id;
        response_write<=response_write+1;
      end else begin btimer<=DELAY;bresp<=wbad?2:0;end
    end
   end
   if(PIPELINED_B && !bvalid && response_read<response_write && cycles>=response_due[response_read%256])begin
     bvalid<=1;bresp<=response_status[response_read%256];bid<=response_id[response_read%256];
   end
   if(response_write-response_read>max_pending_B)max_pending_B<=response_write-response_read;
   if(!PIPELINED_B && btimer>0)begin
    btimer<=btimer-1;if(btimer==1)bvalid<=1;
   end
   if(bvalid&&bready)begin bvalid<=0;b_count<=b_count+1;if(PIPELINED_B)response_read<=response_read+1;end
   if(arvalid&&arready)begin
    if(ractive)$fatal(1,"AR while read busy");
    if(araddr[4:0]!=0 || arsize!=5 || arburst!=1 || (araddr[11:0]+(arlen+1)*32)>4096)$fatal(1,"bad AR shape addr=%h len=%0d size=%0d burst=%0d",araddr,arlen,arsize,arburst);
    rid<=arid;ractive<=1;arready<=0;raddr<=memory_index(araddr);rremaining<=arlen+1;
    ar_count<=ar_count+1;rbad<=inject_read_error&&(araddr[29:28]==1);
    if(araddr[29:28]==1)npu_ar_count<=npu_ar_count+1;
   end
   if(rvalid&&rready)begin
    rvalid<=0;raddr<=raddr+32;rremaining<=rremaining-1;
    if(rremaining==1)ractive<=0;
   end
   if(ractive&&!rvalid&&(cycles%3!=1))begin
    rvalid<=1;rlast<=(rremaining==1);rresp<=rbad?2:0;
    for(k=0;k<32;k=k+1)rdata[k*8+:8]<=mem[raddr+k];
   end
  end
 end
 integer source_pending_B=0;reg fdma_busy_d=0;
 always @(posedge clk)if(!rst_n)begin
   // Global reset aborts both AXI endpoints and their outstanding ledger.
   // Keep this monitor aligned with the real reset contract across rounds.
   source_pending_B=0;fdma_busy_d<=0;max_wait=0;grants<=0;
   for(integer k=0;k<11;k=k+1)grant_wait[k]=0;
 end else begin
   case({d_awvalid&&d_awready,d_bvalid&&d_bready})
    2'b10:source_pending_B++;
    2'b01:source_pending_B--;
   endcase
   if(source_pending_B<0)$fatal(1,"B response without an outstanding AW");
   if(fdma_busy_d && !u_ddr.u_uiFDMA.O_fdma_wbusy && source_pending_B!=0)
     $fatal(1,"FDMA ownership released with %0d pending responses",source_pending_B);
   fdma_busy_d<=u_ddr.u_uiFDMA.O_fdma_wbusy;
   if(ddr_cdc_source_error || ddr_cdc_destination_error)$fatal(1,"DDR CDC transaction accounting");
   if(u_ddr.WR_S==0 && u_ddr.arb_valid)begin
    grants<=grants+1;
    for(integer k=0;k<11;k=k+1)begin
      if(!u_ddr.arb_requests[k] || u_ddr.arb_grant_oh[k])grant_wait[k]=0;
      else begin
        grant_wait[k]=grant_wait[k]+1;
        if(grant_wait[k]>max_wait)max_wait=grant_wait[k];
        if(grant_wait[k]>10)$fatal(1,"round robin starvation client=%0d",k);
      end
    end
   end
 end
endmodule


