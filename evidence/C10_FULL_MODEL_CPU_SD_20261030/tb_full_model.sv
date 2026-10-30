`timescale 1ns/1ps
`include "soc_address_map.vh"
module tb_full_model;
 parameter N_HALF=10,U_HALF=4,DELAY=37;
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
 wire irq=0;
 tri1 sd_cmd;tri1[3:0]sd_dat;
 wire sd_clk;reg[31:0]marker=0;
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
        .RESET_VECTOR_ADDR (32'h00002000),
        .BOOT_INIT_FILE("boot.memh"),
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
        .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10),
        .CPU_CACHE_DMA_ENABLE(0),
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
.dma_w1_error_i(dma_w1_error_i),
// The integrated CPU wrapper exposes the board touch/LCD inputs.  This
// native CPU+NPU test has no panel model, so bind them to the inactive state
// instead of leaving asynchronous IRQ inputs floating at Z/X.
.touch_int_i(1'b0),
.lcd_d_i(8'h00));

 assign npu_wr_ready_i=0;assign npu_wr_rsp_valid_i=0;
 assign npu_rd_ready_i=0;assign npu_rd_rsp_valid_i=0;assign npu_rd_data_i=0;
 assign nw_req_o=0;assign nw_addr_o=0;assign nw_beats_o=0;assign nw_data_o=0;assign nw_strb_o=0;
 assign nr_req_o=0;assign nr_addr_o=0;assign nr_beats_o=0;
 reg inject_read_error=0,inject_write_error=0;
 // Simulation-only startup acceleration, identical to the frozen pin-level SD test.
 // Native command/data timing and all CRC/DMA semantics remain active.

 shared_dma_fixture #(.DELAY(DELAY),.W2_DEPTH(2048)) ram(
 .clk(ui_clk),.rst_n(rst_n),.inject_read_error(inject_read_error),.inject_write_error(inject_write_error),.cpu_error(1'b0),
 .c1_addr(dma_w1_addr_base_o),.c1_words(dma_w1_filesize_o),.c1_data(dma_w1_tdata_o),.c1_strb(dma_w1_tstrb_o),.c1_start(dma_w1_write_start_o),.c1_valid(dma_w1_tvalid_o),
 .c1_ready(dma_w1_tready_i),.c1_done(dma_w1_done_i),.c1_error(dma_w1_error_i),
 .c2_addr(dma_w2_addr_base_o),.c2_words(dma_w2_filesize_o),.c2_data(dma_w2_tdata_o),.c2_strb(dma_w2_tstrb_o),.c2_start(dma_w2_write_start_o),.c2_valid(dma_w2_tvalid_o),
 .c2_ready(dma_w2_tready_i),.c2_done(dma_w2_done_i),.c2_error(dma_w2_error_i),
 .cr_addr(dma_r2_addr_base_o),.cr_words(dma_r2_filesize_o),.cr_start(dma_r2_read_start_o),.cr_ready(dma_r2_tready_o),
 .cr_data(dma_r2_tdata_i),.cr_valid(dma_r2_tvalid_i),.cr_last(dma_r2_tlast_i),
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


 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;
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
