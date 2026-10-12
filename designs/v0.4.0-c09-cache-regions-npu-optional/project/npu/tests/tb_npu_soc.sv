`timescale 1ns/1ps
module tb_npu_soc;
 parameter N_HALF=10,U_HALF=2.5,DELAY=37;
 reg ui_clk=0,npu_clk=0,rst_n=0;
 always #(U_HALF)ui_clk=~ui_clk;
 initial begin #1.3;forever #(N_HALF)npu_clk=~npu_clk;end
wire nw_req_o;
wire nw_grant_i;
wire [31:0] nw_addr_o;
wire [15:0] nw_beats_o;
wire [255:0] nw_data_o;
wire [31:0] nw_strb_o;
wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i;
wire nr_req_o;
wire nr_grant_i;
wire [31:0] nr_addr_o;
wire [15:0] nr_beats_o;
wire [255:0] nr_data_i;
wire nr_valid_i,nr_done_i,nr_error_i;
reg  s_awvalid_i=0;
wire  s_awready_o;
reg [31:0] s_awaddr_i=0;
reg [3:0] s_awid_i=0;
reg [7:0] s_awlen_i=0;
reg [2:0] s_awsize_i=0;
reg [1:0] s_awburst_i=0;
reg  s_awlock_i=0;
reg [3:0] s_awcache_i=0;
reg [2:0] s_awprot_i=0;
reg [3:0] s_awqos_i=0;
reg [3:0] s_awregion_i=0;
reg  s_wvalid_i=0;
wire  s_wready_o;
reg [31:0] s_wdata_i=0;
reg [3:0] s_wstrb_i=0;
reg  s_wlast_i=0;
wire  s_bvalid_o;
reg  s_bready_i=0;
wire [1:0] s_bresp_o;
wire [3:0] s_bid_o;
reg  s_arvalid_i=0;
wire  s_arready_o;
reg [31:0] s_araddr_i=0;
reg [3:0] s_arid_i=0;
reg [7:0] s_arlen_i=0;
reg [2:0] s_arsize_i=0;
reg [1:0] s_arburst_i=0;
reg  s_arlock_i=0;
reg [3:0] s_arcache_i=0;
reg [2:0] s_arprot_i=0;
reg [3:0] s_arqos_i=0;
reg [3:0] s_arregion_i=0;
wire  s_rvalid_o;
reg  s_rready_i=0;
wire [31:0] s_rdata_o;
wire [1:0] s_rresp_o;
wire [3:0] s_rid_o;
wire  s_rlast_o;
wire  npu_wr_valid_o;
wire  npu_wr_ready_i;
wire [11:0] npu_wr_addr_o;
wire [31:0] npu_wr_data_o;
wire  npu_wr_rsp_valid_i;
wire  npu_wr_rsp_ready_o;
wire  npu_rd_valid_o;
wire  npu_rd_ready_i;
wire [11:0] npu_rd_addr_o;
wire [31:0] npu_rd_data_i;
wire  npu_rd_rsp_valid_i;
wire  npu_rd_rsp_ready_o;
 wire irq;
 soc_peripheral_subsystem #(.ENABLE_NPU(1),.SD_CLOCK_HZ(200000000)) periph(
.clk_i(ui_clk),
.rst_i(!rst_n),
.s_awvalid_i(s_awvalid_i),
.s_awready_o(s_awready_o),
.s_awaddr_i(s_awaddr_i),
.s_awid_i(s_awid_i),
.s_awlen_i(s_awlen_i),
.s_awsize_i(s_awsize_i),
.s_awburst_i(s_awburst_i),
.s_awlock_i(s_awlock_i),
.s_awcache_i(s_awcache_i),
.s_awprot_i(s_awprot_i),
.s_awqos_i(s_awqos_i),
.s_awregion_i(s_awregion_i),
.s_wvalid_i(s_wvalid_i),
.s_wready_o(s_wready_o),
.s_wdata_i(s_wdata_i),
.s_wstrb_i(s_wstrb_i),
.s_wlast_i(s_wlast_i),
.s_bvalid_o(s_bvalid_o),
.s_bready_i(s_bready_i),
.s_bresp_o(s_bresp_o),
.s_bid_o(s_bid_o),
.s_arvalid_i(s_arvalid_i),
.s_arready_o(s_arready_o),
.s_araddr_i(s_araddr_i),
.s_arid_i(s_arid_i),
.s_arlen_i(s_arlen_i),
.s_arsize_i(s_arsize_i),
.s_arburst_i(s_arburst_i),
.s_arlock_i(s_arlock_i),
.s_arcache_i(s_arcache_i),
.s_arprot_i(s_arprot_i),
.s_arqos_i(s_arqos_i),
.s_arregion_i(s_arregion_i),
.s_rvalid_o(s_rvalid_o),
.s_rready_i(s_rready_i),
.s_rdata_o(s_rdata_o),
.s_rresp_o(s_rresp_o),
.s_rid_o(s_rid_o),
.s_rlast_o(s_rlast_o),
.uart_rxd_i(1'b1),
.uart_txd_o(),
.uart_tx_ready_i(1'b1),
.uart_tx_valid_o(),
.uart_tx_data_o(),
.uart_tx_block_i(32'd0),
.uart_rx_flush_i(32'd0),
.uart_rx_valid_i(32'd0),
.uart_rx_data_i(32'd0),
.uart_rx_irq_o(),
.sd_clk_o(),
.sd_cmd_io(),
.sd_dat_io(),
.sd_card_detect_i(32'd0),
.sd_card_stat_o(),
.sd_card_type_o(),
.sd_busy_o(),
.sd_done_o(),
.sd_error_o(),
.sd_dma_addr_base_o(),
.sd_dma_filesize_o(),
.sd_dma_write_start_o(),
.sd_dma_tvalid_o(),
.sd_dma_tready_i(32'd0),
.sd_dma_tdata_o(),
.sd_dma_tstrb_o(),
.sd_dma_done_i(32'd0),
.sd_dma_error_i(32'd0),
.npu_wr_valid_o(npu_wr_valid_o),
.npu_wr_ready_i(npu_wr_ready_i),
.npu_wr_addr_o(npu_wr_addr_o),
.npu_wr_data_o(npu_wr_data_o),
.npu_wr_rsp_valid_i(npu_wr_rsp_valid_i),
.npu_wr_rsp_ready_o(npu_wr_rsp_ready_o),
.npu_rd_valid_o(npu_rd_valid_o),
.npu_rd_ready_i(npu_rd_ready_i),
.npu_rd_addr_o(npu_rd_addr_o),
.npu_rd_data_i(npu_rd_data_i),
.npu_rd_rsp_valid_i(npu_rd_rsp_valid_i),
.npu_rd_rsp_ready_o(npu_rd_rsp_ready_o),
.led_value_o(),
.led_override_o());
 npu_soc_endpoint ep(
 .clk(ui_clk),.rst_n(rst_n),.npu_clk(npu_clk),.npu_rst_n(rst_n),
 .wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
 .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
 .rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
 .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(irq),
.nw_req_o(nw_req_o),
.nw_grant_i(nw_grant_i),
.nw_addr_o(nw_addr_o),
.nw_beats_o(nw_beats_o),
.nw_data_o(nw_data_o),
.nw_strb_o(nw_strb_o),
.nw_take_i(nw_take_i),
.nw_done_i(nw_done_i),
.nw_error_i(nw_error_i),
.nw_pending_b_i(nw_pending_b_i),
.nr_req_o(nr_req_o),
.nr_grant_i(nr_grant_i),
.nr_addr_o(nr_addr_o),
.nr_beats_o(nr_beats_o),
.nr_data_i(nr_data_i),
.nr_valid_i(nr_valid_i),
.nr_done_i(nr_done_i),
.nr_error_i(nr_error_i));
 reg inject_read_error=0,inject_write_error=0;
 shared_dma_fixture #(.DELAY(DELAY)) ram(
 .clk(ui_clk),.rst_n(rst_n),.inject_read_error(inject_read_error),.inject_write_error(inject_write_error),.cpu_error(1'b0),
 .c1_addr(32'd0),.c1_words(32'd0),.c1_data(32'd0),.c1_strb(4'd0),.c1_start(1'b0),.c1_valid(1'b0),
 .c2_addr(32'd0),.c2_words(32'd0),.c2_data(32'd0),.c2_strb(4'd0),.c2_start(1'b0),.c2_valid(1'b0),
 .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b1),
.nw_req_o(nw_req_o),
.nw_grant_i(nw_grant_i),
.nw_addr_o(nw_addr_o),
.nw_beats_o(nw_beats_o),
.nw_data_o(nw_data_o),
.nw_strb_o(nw_strb_o),
.nw_take_i(nw_take_i),
.nw_done_i(nw_done_i),
.nw_error_i(nw_error_i),
.nw_pending_b_i(nw_pending_b_i),
.nr_req_o(nr_req_o),
.nr_grant_i(nr_grant_i),
.nr_addr_o(nr_addr_o),
.nr_beats_o(nr_beats_o),
.nr_data_i(nr_data_i),
.nr_valid_i(nr_valid_i),
.nr_done_i(nr_done_i),
.nr_error_i(nr_error_i));
 integer writes=0,reads=0,nwrites=0,nreads=0,checks=0;
 always @(posedge npu_clk)if(rst_n)begin
  if(ep.n_wr_en)nwrites<=nwrites+1;
  if(ep.n_rd_en)nreads<=nreads+1;
 end
 task automatic aw(input [31:0]a);
  begin @(negedge ui_clk);s_awaddr_i=a;s_awid_i=4'ha;s_awvalid_i=1;
   do @(posedge ui_clk);while(!s_awready_o);@(negedge ui_clk);s_awvalid_i=0;end
 endtask
 task automatic wd(input [31:0]d,input [3:0]strb);
  begin @(negedge ui_clk);s_wdata_i=d;s_wstrb_i=strb;s_wvalid_i=1;
   do @(posedge ui_clk);while(!s_wready_o);@(negedge ui_clk);s_wvalid_i=0;end
 endtask
 task automatic axi_write(input [31:0]a,d,input [3:0]strb,input [1:0]resp);
  reg [5:0]saved;
  begin
   if(writes%2)begin wd(d,strb);repeat(3)@(negedge ui_clk);aw(a);end
   else begin aw(a);repeat(4)@(negedge ui_clk);wd(d,strb);end
   wait(s_bvalid_o);@(negedge ui_clk);
   if(s_bresp_o!==resp||s_bid_o!==4'ha)$fatal(1,"AXI B a=%h resp=%h",a,s_bresp_o);
   saved={s_bid_o,s_bresp_o};repeat(4)begin @(negedge ui_clk);if(!s_bvalid_o||{s_bid_o,s_bresp_o}!==saved)$fatal(1,"B unstable");end
   s_bready_i=1;@(negedge ui_clk);s_bready_i=0;writes=writes+1;
  end
 endtask
 task automatic axi_read(input [31:0]a,output [31:0]d,input [1:0]resp);
  reg [38:0]saved;
  begin
   @(negedge ui_clk);s_araddr_i=a;s_arid_i=4'h9;s_arvalid_i=1;
   do @(posedge ui_clk);while(!s_arready_o);@(negedge ui_clk);s_arvalid_i=0;
   wait(s_rvalid_o);@(negedge ui_clk);d=s_rdata_o;
   if(s_rresp_o!==resp||s_rid_o!==4'h9||s_rlast_o!==1)$fatal(1,"AXI R a=%h",a);
   saved={s_rid_o,s_rresp_o,s_rlast_o,s_rdata_o};
   repeat(5)begin @(negedge ui_clk);if(!s_rvalid_o||{s_rid_o,s_rresp_o,s_rlast_o,s_rdata_o}!==saved)$fatal(1,"R unstable");end
   s_rready_i=1;@(negedge ui_clk);s_rready_i=0;reads=reads+1;
  end
 endtask
 task automatic cw(input [11:0]a,input [31:0]d);
  axi_write(32'h10003000+{20'd0,a},d,15,0);
 endtask
 task automatic cr(input [11:0]a,output [31:0]d);
  axi_read(32'h10003000+{20'd0,a},d,0);
 endtask
 reg start_background=0;
 task automatic native(input integer channels,source,dest,status);
  integer count;reg [31:0] d;
  begin
   cw('h204,source);cw('h208,dest);cw('h20c,16);cw('h214,channels);cw('h218,3);cw('h200,1);
   if(start_background)begin cw('h084,'h6008);cw('h088,131);cw('h080,1);end
   count=0;d=0;
   while(!d[1]&&count<3000)begin cr('h200,d);count=count+1;end
   if(!d[1]||d[3:2]!=status)$fatal(1,"native completion got=%h expected=%d",d,status);
   if(!ep.dma_fenced_i||ram.btimer||ram.bvalid||ram.wactive)$fatal(1,"native completion before fence");
   repeat(9)@(negedge ui_clk);if(!irq)$fatal(1,"IRQ not held");
   cw('h200,2);repeat(20)@(negedge ui_clk);if(irq)$fatal(1,"IRQ failed to clear");
  end
 endtask
 integer i,j,wc0,rc0,side0;reg [31:0] d;
 initial begin
  s_awsize_i=2;s_awburst_i=1;s_wlast_i=1;s_arsize_i=2;s_arburst_i=1;
  for(i=0;i<1048576;i=i+1)ram.mem[i]=8'h5a;
  for(i=0;i<16;i=i+1)ram.mem['h108+i]=8'h81+i*7;
  repeat(8)@(negedge npu_clk);rst_n=1;repeat(8)@(negedge npu_clk);
  cr(0,d);if(d!==32'h4e505532)$fatal(1,"ID mismatch %h",d);
  cw('h204,'h108);side0=nwrites;
  axi_write('h10003204,'hdeadcafe,1,2);cr('h204,d);
  if(d!=='h108||nwrites!=side0)$fatal(1,"partial write caused side effect");
  axi_read('h10013000,d,3);
  axi_write('h10002000,'h5a,15,0);axi_read('h10002000,d,0);
  if(d!=='h5a)$fatal(1,"LED regression");
  $display("PASS MMIO address decode, partial write rejection, independent AW/W, ID and stalled responses");
  for(j=1;j<=16;j=j+1)begin
   native(j,'h108,'h2008,0);
   for(i=0;i<j*16;i=i+1)begin
    if(ram.mem['h2008+i]!==((i%16==0)?ram.mem['h108+i/16]:8'h00))$fatal(1,"vector golden ch=%0d i=%0d",j,i);
    checks=checks+1;
   end
   if(ram.mem['h2007]!==8'h5a||ram.mem['h2008+j*16]!==8'h5a)$fatal(1,"native byte guards");
   for(i=0;i<512;i=i+1)ram.mem['h2000+i]=8'h5a;
  end
  $display("PASS real PF26 native tensor, 16 channel counts, relocated shared DDR and guards");
  wc0=ram.aw_count;inject_read_error=1;native(8,'h108,'h2008,2);inject_read_error=0;
  if(ram.aw_count!=wc0)$fatal(1,"read error caused a write");
  inject_write_error=1;native(8,'h108,'h2008,2);inject_write_error=0;
  native(8,'h108,'h2008,0);
  rc0=ram.ar_count;wc0=ram.aw_count;native(17,'h108,'h2008,3);
  if(ram.ar_count!=rc0||ram.aw_count!=wc0)$fatal(1,"invalid shape accessed DDR");
  start_background=1;native(8,'h108,'h2008,0);start_background=0;
  for(j=0;j<131;j=j+1)for(i=0;i<8;i=i+1)
   if(ram.mem['h6008+j*8+i]!==((64'h51a7000000000000+j)>>(i*8)&255))$fatal(1,"public background payload");
  $display("PASS real NPU error propagation, recovery, background writer and fence");
  cw('h110,1);repeat(50)@(negedge ui_clk);side0=nreads;
  cr('h120,d);if(!d[31]||d[1:0]==0)$fatal(1,"raw rejection mailbox");
  repeat(50)@(negedge ui_clk);
  if(irq||nreads!=side0+1)$fatal(1,"mailbox read side effect repeated or IRQ stayed high");
  if(nwrites<100||nreads<30||ram.npu_ar_count<18||ram.npu_aw_count<18)$fatal(1,"vacuous integration");
  $display("NPU_SOC_PASS checks=%0d axi_writes=%0d axi_reads=%0d npu_writes=%0d npu_reads=%0d DDR_R=%0d DDR_W=%0d",checks,writes,reads,nwrites,nreads,ram.ar_count,ram.aw_count);
  $finish;
 end
 initial begin #10000000;$fatal(1,"integration timeout native=%h dma_rs=%d dma_ws=%d",ep.u_npu.u_engine.native_busy,ep.u_dma.rs,ep.u_dma.ws);end
endmodule
