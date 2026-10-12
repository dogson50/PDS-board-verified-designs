`timescale 1ns/1ps
// Real local multichannel controller + 64-bit NPU stream adapter.
// 128-bit AXI alignment/strobes and DMA-to-BRESP visibility are explicit.
module npu_ddr_stream_adapter(
 input wire clk,rst_n,clear_error_i,
 input wire rd_cmd_valid_i,output wire rd_cmd_ready_o,input wire[31:0]rd_addr_i,input wire[15:0]rd_bytes_i,
 output wire rd_valid_o,input wire rd_ready_i,output wire[63:0]rd_data_o,output wire[7:0]rd_keep_o,output wire rd_last_o,rd_error_o,
 input wire wr_cmd_valid_i,output wire wr_cmd_ready_o,input wire[31:0]wr_addr_i,input wire[15:0]wr_bytes_i,
 input wire wr_valid_i,output wire wr_ready_o,input wire[63:0]wr_data_i,input wire[7:0]wr_keep_i,input wire wr_last_i,
 output wire wr_error_o,fenced_o,busy_o,output reg bus_error_o,
 input wire bg_start_i,input wire[31:0]bg_addr_i,input wire[31:0]bg_words_i,output reg bg_busy_o,
 output wire[3:0]awid,output wire[31:0]awaddr,output wire[7:0]awlen,output wire[2:0]awsize,output wire[1:0]awburst,
 output wire awvalid,input wire awready,output wire[127:0]wdata,output reg[15:0]wstrb,output wire wlast,wvalid,input wire wready,
 input wire[3:0]bid,input wire[1:0]bresp,input wire bvalid,output wire bready,
 output wire[3:0]arid,output wire[31:0]araddr,output wire[7:0]arlen,output wire[2:0]arsize,output wire[1:0]arburst,
 output wire arvalid,input wire arready,input wire[3:0]rid,input wire[127:0]rdata,input wire[1:0]rresp,input wire rlast,rvalid,output wire rready,
 output reg[31:0]rd_bytes_count_o,wr_bytes_count_o,output reg[31:0]pending_b_o
);
reg ra,wa,wsaw,rsaw,rd_error;
reg rstart,wstart,bg_start;
reg[31:0]rbase,wbase,orig_waddr,orig_wend,bg_addr_r,bg_words_r;
reg[31:0]rwords,wwords,rindex,windex,rown, wown,bg_index;
reg rprefix,wprefix;
wire[1:0]rms,wms,bgms;
wire[63:0]rtdata;
wire rtvalid,rtlast,rtready,wtready,wdone,bgready,bgdone;
wire[29:0]ddr_awaddr,ddr_araddr;
wire[15:0]ddr_wstrb;
assign awaddr={2'b0,ddr_awaddr};assign araddr={2'b0,ddr_araddr};
wire rforward=ra && (rindex>=(rprefix?1:0)) && (rindex<(rprefix?1:0)+rown);
assign rd_valid_o=rtvalid&&rforward;
assign rd_data_o=rtdata;
assign rd_last_o=rindex+1'b1==(rprefix?1:0)+rown;
reg[7:0]rkeep_last;
assign rd_keep_o=rd_last_o?rkeep_last:8'hff;
assign rd_error_o=rd_error;
assign rtready=ra && (!rforward || rd_ready_i);
wire wforward=wa && (windex>=(wprefix?1:0)) && (windex<(wprefix?1:0)+wown);
wire wenabled=wa && (wms==2 || wms==3);
wire wtvalid=wenabled && (windex<wwords) && (wforward?wr_valid_i:1'b1);
wire[63:0]wtdata=wforward?wr_data_i:64'd0;
assign wr_ready_o=wenabled&&wforward&&wtready;
assign wr_error_o=bus_error_o;
assign rd_cmd_ready_o=!ra && rms==0 && !rstart;
assign wr_cmd_ready_o=!wa && wms==0 && !wstart;
assign fenced_o=!ra && !wa && pending_b_o==0 && !bg_busy_o;
assign busy_o=wa||ra||bg_busy_o||pending_b_o!=0;
reg[31:0]axi_waddr_r;
reg mask_current_wburst;
integer k;
always@*begin
 wstrb=ddr_wstrb;
 if(mask_current_wburst)begin
  for(k=0;k<16;k=k+1)wstrb[k]=(axi_waddr_r+k>=orig_waddr)&&(axi_waddr_r+k<orig_wend);
 end
end
always@(posedge clk)begin
 if(!rst_n)begin
  ra<=0;wa<=0;wsaw<=0;rsaw<=0;rstart<=0;wstart<=0;rbase<=0;wbase<=0;
  rwords<=0;wwords<=0;rindex<=0;windex<=0;rown<=0;wown<=0;rprefix<=0;wprefix<=0;
  orig_waddr<=0;orig_wend<=0;rkeep_last<=0;rd_error<=0;bus_error_o<=0;pending_b_o<=0;
  rd_bytes_count_o<=0;wr_bytes_count_o<=0;axi_waddr_r<=0;mask_current_wburst<=0;
  bg_start<=0;bg_busy_o<=0;bg_addr_r<=0;bg_words_r<=0;bg_index<=0;
 end else begin
  rstart<=0;wstart<=0;bg_start<=0;
  if(clear_error_i)begin bus_error_o<=0;rd_bytes_count_o<=0;wr_bytes_count_o<=0;end
  if(rd_cmd_valid_i&&rd_cmd_ready_o)begin
   ra<=1;rstart<=1;rd_error<=0;rbase<={2'b0,rd_addr_i[29:4],4'b0};rprefix<=rd_addr_i[3];rindex<=0;
   rown<=({16'd0,rd_bytes_i}+7)>>3;rwords<=((rd_bytes_i+{12'd0,rd_addr_i[3:0]}+15)>>4)*2;
   rkeep_last<=rd_bytes_i[2:0]==0?8'hff:(8'hff>>(8-rd_bytes_i[2:0]));
   rd_bytes_count_o<=rd_bytes_count_o+rd_bytes_i;
  end
  if(ra&&rtvalid&&rtready)begin rindex<=rindex+1;if(rtlast)ra<=0;end
  if(wr_cmd_valid_i&&wr_cmd_ready_o)begin
   wa<=1;wstart<=1;wsaw<=0;wbase<={2'b0,wr_addr_i[29:4],4'b0};wprefix<=wr_addr_i[3];windex<=0;
   wown<=({16'd0,wr_bytes_i}+7)>>3;wwords<=((wr_bytes_i+{12'd0,wr_addr_i[3:0]}+15)>>4)*2;
   orig_waddr<={2'b0,wr_addr_i[29:0]};orig_wend<={2'b0,wr_addr_i[29:0]}+wr_bytes_i;
   wr_bytes_count_o<=wr_bytes_count_o+wr_bytes_i;
  end
  if(wa&&(wms==2||wms==3))wsaw<=1;
  if(wtvalid&&wtready)windex<=windex+1;
  if(wa&&wsaw&&wdone)wa<=0;
  if(bg_start_i&&!bg_busy_o)begin bg_busy_o<=1;bg_start<=1;bg_addr_r<=bg_addr_i;bg_words_r<=bg_words_i;bg_index<=0;end
  if(bg_busy_o&&(bg_index<bg_words_r)&&(bgms==2||bgms==3)&&bgready)bg_index<=bg_index+1;
  if(bg_busy_o&&bg_index>=bg_words_r&&bgdone)bg_busy_o<=0;
  case({awvalid&&awready,bvalid&&bready})
   2'b10:pending_b_o<=pending_b_o+1;
   2'b01:pending_b_o<=pending_b_o-1;
   default:begin end
  endcase
  if(awvalid&&awready)begin
   axi_waddr_r<=awaddr;
   mask_current_wburst<=wa&&(awaddr>=wbase)&&(awaddr<wbase+wwords*8);
  end else if(wvalid&&wready)axi_waddr_r<=axi_waddr_r+16;
  if(bvalid&&bready&&bresp!=0)bus_error_o<=1;
  if(rvalid&&rready&&rresp!=0)begin rd_error<=1;bus_error_o<=1;end
 end
end
`ifndef SYNTHESIS
always@(posedge clk)if(rst_n)begin
 if(rd_cmd_valid_i&&rd_cmd_ready_o&&(rd_addr_i[2:0]!=0||rd_bytes_i==0))$fatal(1,"bad NPU read alignment/length");
 if(wr_cmd_valid_i&&wr_cmd_ready_o&&(wr_addr_i[2:0]!=0||wr_bytes_i==0))$fatal(1,"bad NPU write alignment/length");
 if(bvalid&&bready&&pending_b_o==0)$fatal(1,"BRESP without AW owner");
 if(wr_valid_i&&wr_ready_o&&(wr_last_i !== (windex+1==(wprefix?1:0)+wown)))$fatal(1,"NPU store stream count/last mismatch");
end
`endif
DMA4DDR_ctrl_v1 #(.AXI_DATA_WIDTH(128),.AXI_ADDR_WIDTH(32),.ENABLE_VSYNC(0),
 .ENABLE_W0(0),.ENABLE_W1(1),.ENABLE_W2(1),.ENABLE_W3(0),
 .ENABLE_R0(0),.ENABLE_R1(0),.ENABLE_R2(1),.ENABLE_R3(0),.ENABLE_R4(0),
 .W1_DATAWIDTH(64),.W2_DATAWIDTH(64),.R2_DATAWIDTH(64),.W1_BUFDEPTH(256),.W2_BUFDEPTH(256),.R2_BUFDEPTH(256)) u_ddr(
 .I_ui_clk(clk),
 .I_ui_rstn(rst_n),
 .sys_rst_n(rst_n),
 .I_W0_en('0),
 .I_W0_wclk('0),
 .I_W0_tuser('0),
 .I_W0_tvalid('0),
 .I_W0_tdata('0),
 .I_W0_tlast('0),
 .O_W0_tready(),
 .O_W0_sync_cnt(),
 .I_W0_buf('0),
 .W1_addr_base(wbase),
 .W1_filesize(wwords),
 .W1_write_start(wstart),
 .I_W1_wclk(clk),
 .I_W1_tvalid(wtvalid),
 .I_W1_tdata(wtdata),
 .O_W1_tready(wtready),
 .O_W1_done(wdone),
 .W1_MS(wms),
 .W2_addr_base(bg_addr_r),
 .W2_filesize(bg_words_r),
 .W2_write_start(bg_start),
 .I_W2_wclk(clk),
 .I_W2_tvalid(bg_busy_o&&(bg_index<bg_words_r)&&(bgms==2||bgms==3)),
 .I_W2_tdata(64'h51a7000000000000+bg_index),
 .O_W2_tready(bgready),
 .O_W2_done(bgdone),
 .W2_MS(bgms),
 .I_W3_en('0),
 .I_W3_wclk('0),
 .I_W3_tuser('0),
 .I_W3_tvalid('0),
 .I_W3_tdata('0),
 .I_W3_tlast('0),
 .O_W3_tready(),
 .O_W3_sync_cnt(),
 .I_W3_buf('0),
 .I_R0_en('0),
 .I_R0sync_en('0),
 .I_R0_rclk('0),
 .I_R0_tready('0),
 .O_R0_tuser(),
 .O_R0_tvalid(),
 .O_R0_tdata(),
 .O_R0_vrst(),
 .O_R0_tlast(),
 .O_R0_sync_cnt(),
 .I_R0_buf('0),
 .I_R1_en('0),
 .I_R1sync_en('0),
 .I_R1_rclk('0),
 .I_R1_tready('0),
 .O_R1_tuser(),
 .O_R1_tvalid(),
 .O_R1_tdata(),
 .O_R1_vrst(),
 .O_R1_tlast(),
 .O_R1_sync_cnt(),
 .I_R1_buf('0),
 .R2_addr_base(rbase),
 .R2_filesize(rwords),
 .R2_read_start(rstart),
 .I_R2_rclk(clk),
 .I_R2_tready(rtready),
 .O_R2_tdata(rtdata),
 .R2_MS(rms),
 .R2_rdusedw(),
 .O_R2_tvalid(rtvalid),.O_R2_tlast(rtlast),.O_R2_done(),
 .R3_addr_base('0),
 .R3_read_start('0),
 .R3_filesize('0),
 .I_R3_rclk('0),
 .I_R3_tready('0),
 .O_R3_tdata(),
 .R3_MS(),
 .O_R3_tvalid(),
 .O_R3_tuser(),
 .O_R3_tlast(),
 .R4_addr_base('0),
 .R4_read_start('0),
 .R4_filesize('0),
 .I_R4_rclk('0),
 .I_R4_tready('0),
 .O_R4_tdata(),
 .R4_MS(),
 .O_R4_tvalid(),
 .O_R4_tuser(),
 .O_R4_tlast(),
 .O_R4_done(),
 .M_AXI_ACLK(clk),
 .M_AXI_ARESETn(rst_n),
 .M_AXI_AWID(awid),
 .M_AXI_AWADDR(ddr_awaddr),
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
 .M_AXI_WSTRB(ddr_wstrb),
 .M_AXI_WLAST(wlast),
 .M_AXI_WVALID(wvalid),
 .M_AXI_WREADY(wready),
 .M_AXI_BID(bid),
 .M_AXI_BRESP(bresp),
 .M_AXI_BVALID(bvalid),
 .M_AXI_BREADY(bready),
 .M_AXI_ARID(arid),
 .M_AXI_ARADDR(ddr_araddr),
 .M_AXI_ARLEN(arlen),
 .M_AXI_ARSIZE(arsize),
 .M_AXI_ARBURST(arburst),
 .M_AXI_ARLOCK(),
 .M_AXI_ARCACHE(),
 .M_AXI_ARPROT(),
 .M_AXI_ARQOS(),
 .M_AXI_ARVALID(arvalid),
 .M_AXI_ARREADY(arready),
 .M_AXI_RID(rid),
 .M_AXI_RDATA(rdata),
 .M_AXI_RRESP(rresp),
 .M_AXI_RLAST(rlast),
 .M_AXI_RVALID(rvalid),
 .M_AXI_RREADY(rready)
);
endmodule
