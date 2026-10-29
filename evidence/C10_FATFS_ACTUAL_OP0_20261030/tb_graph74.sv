`timescale 1ns/1ps
`include "soc_address_map.vh"
module tb_graph74 #(parameter DDR_STRESS=0);
 reg clk=0;always #10 clk=~clk;reg ui_clk=0;always #4 ui_clk=~ui_clk;
 reg rst_n=0;wire op0_visible,op1_visible,protocol_error;wire[63:0]useful_products;wire[10:0]products;
 wire nr_req,nr_grant,nr_valid,nr_done,nr_error,nw_req,nw_grant,nw_take,nw_done,nw_error,nw_pending;
 wire[31:0]nr_addr,nw_addr,nw_strb;wire[15:0]nr_beats,nw_beats;wire[255:0]nr_data,nw_data;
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
wire [31:0] dma_w2_addr_base_o;
wire [31:0] dma_w2_filesize_o;
wire  dma_w2_write_start_o;
wire  dma_w2_tvalid_o;
wire  dma_w2_tready_i;
wire [31:0] dma_w2_tdata_o;
wire [3:0] dma_w2_tstrb_o;
wire  dma_w2_done_i;
wire  dma_w2_error_i;
wire [31:0] dma_r3_addr_base_o;
wire [31:0] dma_r3_filesize_o;
wire  dma_r3_read_start_o;
wire  dma_r3_tvalid_i;
wire  dma_r3_tready_o;
wire [31:0] dma_r3_tdata_i;
wire  dma_r3_tlast_i;
wire [31:0] dma_r2_addr_base_o;
wire [31:0] dma_r2_filesize_o;
wire  dma_r2_read_start_o;
wire  dma_r2_tvalid_i;
wire  dma_r2_tready_o;
wire [31:0] dma_r2_tdata_i;
wire  dma_r2_tlast_i;
wire [31:0] dma_w1_addr_base_o;
wire [31:0] dma_w1_filesize_o;
wire  dma_w1_write_start_o;
wire  dma_w1_tvalid_o;
wire  dma_w1_tready_i;
wire [31:0] dma_w1_tdata_o;
wire [3:0] dma_w1_tstrb_o;
wire  dma_w1_done_i;
wire  dma_w1_error_i;
 cpu_ddr_storage_subsystem #(
        .PERIPHERAL_RESET_SEPARATE(1),
        .RESET_VECTOR_ADDR (32'h84300000),
        .BOOT_INIT_FILE(""),
        .CPU_ASYNC_CLOCK(0),
         .CPU_REGISTER_I_READ_RESP(1), .CPU_REGISTER_D_READ_RESP(1), .CPU_REGISTER_D_WRITE_RESP(1), .CPU_SYNC_DRAIN_HALT(1),
        .UART_CLOCK_HZ(125_000_000), .SD_CLOCK_HZ(125_000_000),
        .SD_DATA_CLK_HZ(6_250_000), .SD_IO_PIPELINE(0),
        .CPU_SUPPORT_LOAD_BYPASS(1), .CPU_SUPPORT_MUL_BYPASS(1),
        .CPU_SUPPORT_MUL_E1_BYPASS(0), .CPU_REGISTER_MEM_COMPLETE(1),
        .CPU_EXTRA_DECODE_STAGE(1), .CPU_USE_PARTIAL_MULTIPLIER(1),
        .CPU_MUL_REDUCE_AT_WB(1),
        .CPU_REGISTERED_BRANCH_REDIRECT(1), .CPU_REGISTER_DIV_COMPLETE(1),
        .CPU_SUPPORT_REGFILE_DISTRIBUTED(2),
        .CPU_ENABLE_BRANCH_PREDICTOR(1), .CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT(1),
        // DDR private data uses L1; Boot SRAM, video, MMIO and shared DMA bypass it.
        .CPU_CACHE_BOOT_ENABLE(1), .CPU_CACHE_DMA_ENABLE(0), .CPU_CHECK_EXECUTE(1),
        .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10),
        .CPU_CACHE_ADDR_MIN(`SOC_CPU_PRIVATE_CACHE_BASE), .CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT),
        .ENABLE_NPU(1)
    ) cpu(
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
.clk_i(ui_clk),
.rst_i(!rst_n),
.ddr_init_done_i(1'b1),
.peripheral_rst_i(!rst_n),
.cpu_clk_i(ui_clk),
.cpu_intr_i(irq),
.cpu_timer_intr_i(1'b0),
.uart_rxd_i(1'b1),
.uart_txd_o(),
.sdclk_o(sd_clk),
.sdcmd_io(sd_cmd),
.sddat_io(sd_dat),
.led_bus_value_o(),
.led_bus_override_o(),
.dma_w2_addr_base_o(dma_w2_addr_base_o),
.dma_w2_filesize_o(dma_w2_filesize_o),
.dma_w2_write_start_o(dma_w2_write_start_o),
.dma_w2_tvalid_o(dma_w2_tvalid_o),
.dma_w2_tready_i(dma_w2_tready_i),
.dma_w2_tdata_o(dma_w2_tdata_o),
.dma_w2_tstrb_o(dma_w2_tstrb_o),
.dma_w2_done_i(dma_w2_done_i),
.dma_w2_error_i(dma_w2_error_i),
.dma_r3_addr_base_o(dma_r3_addr_base_o),
.dma_r3_filesize_o(dma_r3_filesize_o),
.dma_r3_read_start_o(dma_r3_read_start_o),
.dma_r3_tvalid_i(dma_r3_tvalid_i),
.dma_r3_tready_o(dma_r3_tready_o),
.dma_r3_tdata_i(dma_r3_tdata_i),
.dma_r3_tlast_i(dma_r3_tlast_i),
.dma_r2_addr_base_o(dma_r2_addr_base_o),
.dma_r2_filesize_o(dma_r2_filesize_o),
.dma_r2_read_start_o(dma_r2_read_start_o),
.dma_r2_tvalid_i(dma_r2_tvalid_i),
.dma_r2_tready_o(dma_r2_tready_o),
.dma_r2_tdata_i(dma_r2_tdata_i),
.dma_r2_tlast_i(dma_r2_tlast_i),
.dma_w1_addr_base_o(dma_w1_addr_base_o),
.dma_w1_filesize_o(dma_w1_filesize_o),
.dma_w1_write_start_o(dma_w1_write_start_o),
.dma_w1_tvalid_o(dma_w1_tvalid_o),
.dma_w1_tready_i(dma_w1_tready_i),
.dma_w1_tdata_o(dma_w1_tdata_o),
.dma_w1_tstrb_o(dma_w1_tstrb_o),
.dma_w1_done_i(dma_w1_done_i),
.dma_w1_error_i(dma_w1_error_i));
 p125_graph74_cpu_endpoint ep(
 .clk(ui_clk),.rst_n(endpoint_ui_rst_n),.npu_clk(clk),.npu_rst_n(endpoint_npu_rst_n),
 .wr_valid_i(npu_wr_valid_o&&!block_new),.wr_ready_o(ep_wr_ready),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
 .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
 .rd_valid_i(npu_rd_valid_o&&!block_new),.rd_ready_o(ep_rd_ready),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
 .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(irq),.op0_visible,.op1_visible,.protocol_error,.useful_products,.products,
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

 assign nr_req=nr_req_o;assign nr_grant_i=nr_grant;assign nr_addr=nr_addr_o;assign nr_beats=nr_beats_o;
 assign nr_data_i=nr_data;assign nr_valid_i=nr_valid;assign nr_done_i=nr_done;assign nr_error_i=nr_error;
 assign nw_req=nw_req_o;assign nw_grant_i=nw_grant;assign nw_addr=nw_addr_o;assign nw_beats=nw_beats_o;assign nw_data=nw_data_o;assign nw_strb=nw_strb_o;
 assign nw_take_i=nw_take;assign nw_done_i=nw_done;assign nw_error_i=nw_error;assign nw_pending_b_i=nw_pending;
 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;
 shared_dma_fixture #(.DELAY(DDR_STRESS?113:37),.READ_LATENCY(DDR_STRESS?19:7),.STALL(1)) ddr(
  .clk(ui_clk),.rst_n,.inject_read_error(1'b0),.inject_write_error(inject_bresp),.cpu_error(1'b0),
  .c1_addr(dma_w1_addr_base_o),.c1_words(dma_w1_filesize_o),.c1_start(dma_w1_write_start_o),.c1_valid(dma_w1_tvalid_o),.c1_data(dma_w1_tdata_o),.c1_strb(dma_w1_tstrb_o),.c1_ready(dma_w1_tready_i),.c1_done(dma_w1_done_i),.c1_error(dma_w1_error_i),
  .c2_addr(dma_w2_addr_base_o),.c2_words(dma_w2_filesize_o),.c2_start(dma_w2_write_start_o),.c2_valid(dma_w2_tvalid_o),.c2_data(dma_w2_tdata_o),.c2_strb(dma_w2_tstrb_o),.c2_ready(dma_w2_tready_i),.c2_done(dma_w2_done_i),.c2_error(dma_w2_error_i),
  .cr_addr(dma_r2_addr_base_o),.cr_words(dma_r2_filesize_o),.cr_start(dma_r2_read_start_o),.cr_ready(dma_r2_tready_o),.cr_data(dma_r2_tdata_i),.cr_valid(dma_r2_tvalid_i),.cr_last(dma_r2_tlast_i),
  .nw_req_o(nw_req),.nw_grant_i(nw_grant),.nw_addr_o(nw_addr),.nw_beats_o(nw_beats),
  .nw_data_o(nw_data),.nw_strb_o(nw_strb),.nw_take_i(nw_take),.nw_done_i(nw_done),.nw_error_i(nw_error),.nw_pending_b_i(nw_pending),
  .nr_req_o(nr_req),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),.nr_grant_i(nr_grant),.nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));




 wire ep_wr_ready,ep_rd_ready;
 assign npu_wr_ready_i=ep_wr_ready&&!block_new;
 assign npu_rd_ready_i=ep_rd_ready&&!block_new;
 integer raw_count[0:1];
 reg[31:0]raw[0:2457599];reg[7:0]quant[0:2457599],act[0:2457599];
 bit seen[0:2457599];reg previous_run=0,previous_ui_reset=0;
 string file_name;integer file_handle,nread;reg[31:0]weight_crc_before;
 function automatic integer tileoff(input integer y,x,c,h,w);
  return (((((c/16)*(h/4)+y/4)*(w/4)+x/4)*4+y%4)*4+x%4)*16+c%16;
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
     $fatal(1,"FatFs op0 numeric op=%0d index=%0d raw=%h expected=%h",op,index,r[(t*8+lane)*32+:32],expected);
    seen[index]=1;raw_count[op]++;
   end
  end
 endtask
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
