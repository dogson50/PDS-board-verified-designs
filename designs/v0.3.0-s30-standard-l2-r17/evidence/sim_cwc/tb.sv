`include "soc_address_map.vh"
`timescale 1ns/1ps
// Restored real CPU/cache/Boot SRAM/interconnect/peripheral regression.
// No RTL forces, zero-latency bus substitutes, or clock/constraint changes.
module tb_ddr_boot;
 reg uart_rx=1;
 wire[31:0]r3_addr,r3_words,r3_data,r2_addr,r2_words,r2_data,w_addr,w_words,w_data;
 wire r3_start,r3_valid,r3_last,r3_ready,r2_start,r2_valid,r2_last,r2_ready,w_start,w_valid,w_ready,w_done;
 wire[3:0]w_strb;
  reg clk = 0;
  reg rst = 1;
  always #2.5 clk = !clk;
  wire uart_tx;
  wire sdclk;
  tri1 sdcmd;
  tri1 [3:0] sddat;
  cpu_ddr_storage_subsystem #(
    .RESET_VECTOR_ADDR(32'h2000), .BOOT_INIT_FILE("firmware.memh"),
    .PERIPHERAL_RESET_SEPARATE(1),
    .UART_CLOCK_HZ(200000000), .UART_BAUD_RATE(12500000),
    .SD_CLOCK_HZ(200000000), .SD_DATA_CLK_HZ(50000000), .SD_IO_PIPELINE(1),
    .CPU_ASYNC_CLOCK(0), .CPU_SYNC_DRAIN_HALT(1),
    .CPU_REGISTER_I_READ_RESP(1), .CPU_REGISTER_D_READ_RESP(1),
    .CPU_REGISTER_I_WRITE_RESP(0), .CPU_REGISTER_D_WRITE_RESP(1),
    .CPU_SUPPORT_LOAD_BYPASS(1), .CPU_SUPPORT_MUL_BYPASS(1),
    .CPU_SUPPORT_MUL_E1_BYPASS(0), .CPU_REGISTER_MEM_COMPLETE(1),
    .CPU_EXTRA_DECODE_STAGE(1), .CPU_USE_PARTIAL_MULTIPLIER(1),
    .CPU_MUL_REDUCE_AT_WB(1), .CPU_REGISTERED_BRANCH_REDIRECT(1),
    .CPU_REGISTER_DIV_COMPLETE(1), .CPU_SUPPORT_REGFILE_DISTRIBUTED(2),
    .CPU_ENABLE_BRANCH_PREDICTOR(1), .CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT(1),
    .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10), .CPU_CACHE_ADDR_MIN(`SOC_CPU_PRIVATE_CACHE_BASE), .CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT)
  ) dut (
    .clk_i(clk), .rst_i(rst), .peripheral_rst_i(rst),
    .cpu_clk_i(clk), .ddr_init_done_i(1'b1),
    .cpu_intr_i(1'b0), .cpu_timer_intr_i(1'b0),
    .uart_rxd_i(uart_rx), .uart_txd_o(uart_tx),
    .sdclk_o(sdclk), .sdcmd_io(sdcmd), .sddat_io(sddat),
    .dma_r3_tvalid_i(r3_valid), .dma_r3_tready_o(r3_ready), .dma_r3_addr_base_o(r3_addr), .dma_r3_filesize_o(r3_words), .dma_r3_read_start_o(r3_start), .dma_r3_tdata_i(r3_data), .dma_r3_tlast_i(r3_last),
    .dma_r2_tvalid_i(r2_valid), .dma_r2_tready_o(r2_ready), .dma_r2_addr_base_o(r2_addr), .dma_r2_filesize_o(r2_words), .dma_r2_read_start_o(r2_start), .dma_r2_tdata_i(r2_data), .dma_r2_tlast_i(r2_last),
    .dma_w1_tready_i(w_ready), .dma_w1_addr_base_o(w_addr), .dma_w1_filesize_o(w_words), .dma_w1_write_start_o(w_start), .dma_w1_tvalid_o(w_valid), .dma_w1_tdata_o(w_data), .dma_w1_tstrb_o(w_strb), .dma_w1_done_i(w_done), .dma_w1_error_i(1'b0),
    .dma_w2_tready_i(1'b1), .dma_w2_done_i(1'b0), .dma_w2_error_i(1'b0)
  );
  ddr_stream_memory memory(.clk(clk),.rst(rst),
    .r3_addr(r3_addr),.r3_words(r3_words),.r3_start(r3_start),
    .r3_valid(r3_valid),.r3_data(r3_data),.r3_last(r3_last),.r3_ready(r3_ready),
    .r2_addr(r2_addr),.r2_words(r2_words),.r2_start(r2_start),
    .r2_valid(r2_valid),.r2_data(r2_data),.r2_last(r2_last),.r2_ready(r2_ready),
    .w_addr(w_addr),.w_words(w_words),.w_start(w_start),.w_valid(w_valid),
    .w_data(w_data),.w_strb(w_strb),.w_ready(w_ready),.w_done(w_done));
  integer cycles=0,ack_count=0,nak_count=0,ddr_retired=0,packet_count=0;
  reg boot_ready=0,app_done=0;
  reg protocol_active=0;
  integer private_store_accepts=0,maintenance_retired=0,corruption_events=0;
  reg corrupt_armed=0,corrupt_pending=0;
  wire[31:0]wbop=dut.u_cpu.u_cpu.u_core.u_issue.pipe_opc_wb_w;
  reg[31:0]saved_word;
  string line="";
  reg[7:0]wire_bytes[0:262143];
  reg[31:0]expected_words[0:65535];
  integer check_words;
  initial begin
    $readmemh("wire.memh",wire_bytes);
    $readmemh("expected.memh",expected_words);
    if(!$value$plusargs("CHECKWORDS=%d",check_words))$fatal(1,"missing memory check size");
    repeat(30)@(negedge clk);rst=0;
  end
  always@(posedge clk)if(!rst)begin
    cycles<=cycles+1;
    if(dut.u_cpu.u_cpu.dcache_accept_w && |dut.u_cpu.u_cpu.dcache_wr_w &&
       dut.u_cpu.u_cpu.dcache_addr_w>=32'h84000000 && dut.u_cpu.u_cpu.dcache_addr_w<=32'h8fffffff)
      private_store_accepts=private_store_accepts+1;
    if(dut.u_cpu.u_cpu.u_core.u_issue.pipe_instruction_retired_w &&
       (wbop&32'hfff0707f)==32'h3a001073)begin
      maintenance_retired=maintenance_retired+1;
      $display("CWC_MAINT_RETIRE c=%0d pc=%h armed=%b mem0=%h writes=%0d wleft=%0d dw=%0d maint_req=%b maint_pend=%b maint_ready=%b maint_done=%b l2wait=%b l1done=%b coreack=%b l2state=%0d l2core=%0d l2busy=%b dcstate=%0d dcflush=%b dcack=%b dcreq=%b", cycles, dut.u_cpu.u_cpu.u_core.u_issue.pipe_pc_wb_w, corrupt_armed, memory.read_word(32'h04000000), memory.writes, memory.w_left, memory.dw, dut.cpu_l2_maint_req, dut.l2_maint_pending_q, dut.l2_maint_ready, dut.l2_maint_done, dut.u_cpu.u_cpu.l2_maint_wait_q, dut.u_cpu.u_cpu.l2_maint_l1_done_q, dut.u_cpu.u_cpu.l2_maint_core_ack_q, dut.u_l2_unified.state_q, dut.u_l2_unified.u_l2_core.state_q, dut.u_l2_unified.l2_busy_w, dut.u_cpu.u_cpu.u_dcache.u_core.state_q, dut.u_cpu.u_cpu.u_dcache.u_core.flushing_q, dut.u_cpu.u_cpu.dcache_ack_w, dut.u_cpu.u_cpu.dcache_accept_w);
      if(memory.w_left||memory.dw)$fatal(1,"DFLUSH retired before DDR write drain");
      // CSR retirement is issued before the two-level maintenance handshake
      // completes.  The external perturbation is scheduled below on the
      // actual L2 completion token, so a later writeback cannot overwrite it.
    end
    if(dut.u_cpu.u_cpu.u_core.u_issue.pipe_instruction_retired_w&&
       dut.u_cpu.u_cpu.u_core.u_issue.pipe_pc_wb_w>=32'h84000000)
      ddr_retired<=ddr_retired+1;
    if(dut.app_tx_valid&&dut.app_tx_ready)begin
      if(protocol_active&&dut.app_tx_data==8'h79)ack_count<=ack_count+1;
      else if(protocol_active&&dut.app_tx_data==8'h1f)nak_count<=nak_count+1;
      else if(dut.app_tx_data==10)begin
        $display("BOOT_UART:%s",line);
        if(line=="XINGSHU_BOOT_V1 READY")boot_ready<=1;
        if(line.len()>=12&&line.substr(0,11)=="DDR_APP_PASS")app_done<=1;
        if(line.len()>=8&&line.substr(0,7)=="BOOT_TRA")$fatal(1,"CPU trapped: %s",line);
        if(line.len()>=12&&line.substr(0,11)=="DDR_APP_FAIL")$fatal(1,"application failed: %s",line);
        line="";
      end else if(dut.app_tx_data!=13)line={line,dut.app_tx_data};
    end
    if(dut.led_bus_value_o==8'hfe)app_done<=1;
    if(cycles==600000000)$fatal(1,"boot timeout packets=%0d ack=%0d nak=%0d pc=%h",packet_count,ack_count,nak_count,dut.u_cpu.u_cpu.u_core.u_issue.pipe_pc_wb_w);
  end
  // Inject the external change only after the L1+L2 maintenance completion
  // token is visible.  At this point all L2 writeback responses are drained.
  always @(posedge clk) if (!rst && corrupt_armed &&
                            dut.u_cpu.u_cpu.l2_maint_core_ack_q) begin
    $display("CWC_MAINT_COMPLETE c=%0d mem0=%h writes=%0d wleft=%0d dw=%0d", cycles, memory.read_word(32'h04000000), memory.writes, memory.w_left, memory.dw);
    if (memory.w_left || memory.dw) $fatal(1, "L2 maintenance ack before DDR write drain");
    corrupt_pending = 1'b1;
    corrupt_armed = 1'b0;
  end
  // External writer acts after a real maintenance retirement and before
  // the subsequent CRC loads. Never force or alter a DUT signal.
  always@(negedge clk)if(corrupt_pending)begin
    saved_word=memory.read_word(32'h04000000);
    $display("CWC_EXTERNAL_CORRUPT c=%0d before=%h after=%h", cycles, saved_word, saved_word^1);
    memory.mem[32'h04000000]=saved_word^1;
    corrupt_pending=0;corruption_events=corruption_events+1;
  end
  task automatic send_byte(input[7:0]value);
    integer bitno;
    @(negedge clk);uart_rx=0;repeat(16)@(negedge clk);
    for(bitno=0;bitno<8;bitno=bitno+1)begin uart_rx=value[bitno];repeat(16)@(negedge clk);end
    uart_rx=1;repeat(16)@(negedge clk);
    // Only the UART divisor is accelerated; CPU timing remains 5ns. Extra
    // idle models the host pacing required by the one-byte receive mailbox.
    repeat(1024)@(negedge clk);
  endtask
  integer f,result,offset,count,expected,flags,i,old_ack,old_nak,old_writes,old_stores,spin;
  initial begin
    wait(boot_ready);repeat(1000)@(negedge clk);
    f=$fopen("packets.txt","r");if(!f)$fatal(1,"missing packet plan");protocol_active=1;
    while(!$feof(f))begin
      result=$fscanf(f,"%d %d %d %d\n",offset,count,expected,flags);
      if(result!=4)$fatal(1,"malformed packet plan");
      old_ack=ack_count;old_nak=nak_count;old_writes=memory.writes;
      old_stores=private_store_accepts;
      $display("CWC_PACKET_BEGIN idx=%0d cmd=%0d off=%h len=%0d exp=%0d flags=%0d mem0=%h writes=%0d r2=%0d r3=%0d l2v0=%b l2d0=%b l2tag0=%h", packet_count, offset, offset, count, expected, flags, memory.read_word(32'h04000000), memory.writes, memory.read2_commands, memory.read3_commands, dut.u_l2_unified.u_l2_core.valid0[0], dut.u_l2_unified.u_l2_core.dirty0[0], dut.u_l2_unified.u_l2_core.tag0[0]);
      if(flags==4)corrupt_armed=1;
      if(flags==2)begin saved_word=memory.read_word(32'h04000000);memory.mem[32'h04000000]=saved_word^1;end
      if(flags==3)memory.mem[32'h04000000]=saved_word;
      if(flags==4)begin
        $display("CWC_BEFORE_CORRUPT mem40=%h mem40_20=%h mem100=%h writes=%0d l2v0=%b l2d0=%b l2tag0=%h l2data0=%h l2v1=%b l2d1=%b l2tag1=%h dc_state=%0d dc_flush=%b dc_tag0=%h dc_data0=%h", memory.read_word(32'h04000000), memory.read_word(32'h04000020), memory.read_word(32'h10000000), memory.writes, dut.u_l2_unified.u_l2_core.valid0[0], dut.u_l2_unified.u_l2_core.dirty0[0], dut.u_l2_unified.u_l2_core.tag0[0], dut.u_l2_unified.u_l2_core.data0[0][31:0], dut.u_l2_unified.u_l2_core.valid1[0], dut.u_l2_unified.u_l2_core.dirty1[0], dut.u_l2_unified.u_l2_core.tag1[0], dut.u_cpu.u_cpu.u_dcache.u_core.state_q, dut.u_cpu.u_cpu.u_dcache.u_core.flushing_q, dut.u_cpu.u_cpu.u_dcache.u_core.tag0_raw_a_m_w, dut.u_cpu.u_cpu.u_dcache.u_core.data0_data_out_m_w);
      end
      for(i=0;i<count;i=i+1)send_byte(wire_bytes[offset+i]);
      spin=0;
      while(ack_count==old_ack&&nak_count==old_nak)begin
        @(negedge clk);spin=spin+1;
        if(spin==100000000)begin
          $display("TIMEOUT_DIAG packet=%0d ack=%0d nak=%0d pc=%h wrap_state=%0d core_state=%0d l2req_v=%b l2req_r=%b memrsp_v=%b memrsp_r=%b r2start=%b r2valid=%b r2ready=%b r2left=%0d", packet_count,ack_count,nak_count,dut.u_cpu.u_cpu.u_core.u_issue.pipe_pc_wb_w,dut.u_l2_unified.state_q,dut.u_l2_unified.u_l2_core.state_q,dut.u_l2_unified.l2_mem_req_valid_w,dut.u_l2_unified.l2_mem_req_ready_w,dut.u_l2_unified.l2_mem_rsp_valid_w,dut.u_l2_unified.l2_mem_rsp_ready_w,r2_start,r2_valid,r2_ready,memory.r2_left);
          $fatal(1,"packet response timeout packet=%0d",packet_count);
        end
      end
      $display("CWC_PACKET_RESP idx=%0d ack=%0d nak=%0d mem0=%h writes=%0d r2=%0d r3=%0d l2v0=%b l2d0=%b l2tag0=%h", packet_count, ack_count, nak_count, memory.read_word(32'h04000000), memory.writes, memory.read2_commands, memory.read3_commands, dut.u_l2_unified.u_l2_core.valid0[0], dut.u_l2_unified.u_l2_core.dirty0[0], dut.u_l2_unified.u_l2_core.tag0[0]);
      if((expected==1&&ack_count!=old_ack+1)||(expected==0&&nak_count!=old_nak+1)) begin
        $display("CWC_PACKET_FAIL packet=%0d expected=%0d ack=%0d nak=%0d writes=%0d mem40=%h saved=%h maint_req=%b maint_pend=%b maint_ready=%b maint_done=%b maint_err=%b l2wait=%b l1done=%b coreack=%b l2state=%0d l2core=%0d l2busy=%b l2valid=%b l2dirty=%b l2tag=%h dcstate=%0d dcflush=%b dcack=%b dcreq=%b pc=%h", packet_count, expected, ack_count, nak_count, memory.writes, memory.read_word(32'h04000000), saved_word, dut.cpu_l2_maint_req, dut.l2_maint_pending_q, dut.l2_maint_ready, dut.l2_maint_done, dut.l2_maint_error, dut.u_cpu.u_cpu.l2_maint_wait_q, dut.u_cpu.u_cpu.l2_maint_l1_done_q, dut.u_cpu.u_cpu.l2_maint_core_ack_q, dut.u_l2_unified.state_q, dut.u_l2_unified.u_l2_core.state_q, dut.u_l2_unified.l2_busy_w, dut.u_l2_unified.u_l2_core.valid0[0], dut.u_l2_unified.u_l2_core.dirty0[0], dut.u_l2_unified.u_l2_core.tag0[0], dut.u_cpu.u_cpu.u_dcache.u_core.state_q, dut.u_cpu.u_cpu.u_dcache.u_core.flushing_q, dut.u_cpu.u_cpu.dcache_ack_w, dut.u_cpu.u_cpu.dcache_accept_w, dut.u_cpu.u_cpu.u_core.u_issue.pipe_pc_wb_w);
        $fatal(1,"wrong packet response packet=%0d expected_ack=%0d",packet_count,expected);
      end
      if(flags==4)begin
        $display("CWC_AFTER_CORRUPT mem=%h l2v0=%b l2d0=%b l2tag0=%h l2v1=%b l2d1=%b l2tag1=%h", memory.read_word(32'h04000000), dut.u_l2_unified.u_l2_core.valid0[0], dut.u_l2_unified.u_l2_core.dirty0[0], dut.u_l2_unified.u_l2_core.tag0[0], dut.u_l2_unified.u_l2_core.valid1[0], dut.u_l2_unified.u_l2_core.dirty1[0], dut.u_l2_unified.u_l2_core.tag1[0]);
      end
      if((flags==1||(expected==0&&flags!=4))&&memory.writes!=old_writes)
        $fatal(1,"rejected or duplicate packet changed DDR write count");
      if((flags==1||expected==0)&&private_store_accepts!=old_stores)
        $fatal(1,"rejected or duplicate packet issued CPU-private store");
      if(flags==4&&(corruption_events!=1||corrupt_armed||corrupt_pending))
        $fatal(1,"post-DFLUSH external corruption was not exercised");
      packet_count=packet_count+1;
      if(packet_count%16==0)$display("BOOT_PROGRESS packets=%0d cycles=%0d",packet_count,cycles);
    end
    $fclose(f);protocol_active=0;
    for(i=0;i<check_words;i=i+1)
      if(memory.read_word(32'h04000000+i*4)!==expected_words[i])
        $fatal(1,"loaded image/zero tail mismatch word=%0d",i);
    wait(app_done);repeat(100)@(negedge clk);
    // Unified L2 services both I and D DDR line fills through the D-side
    // R2 stream, so an R3-only assertion is not valid for this topology.
    if(ddr_retired==0||(memory.read2_commands+memory.read3_commands)==0)$fatal(1,"no actual DDR instruction execution ddr_retired=%0d r2=%0d r3=%0d app_done=%b led=%h pc=%h",ddr_retired,memory.read2_commands,memory.read3_commands,app_done,dut.led_bus_value_o,dut.u_cpu.u_cpu.u_core.u_issue.pipe_pc_wb_w);
    l2_finish_audit();
    $display("DDR_BOOT_SIM_PASS cycles=%0d packets=%0d ack=%0d nak=%0d ddr_retired=%0d writes=%0d r2=%0d r3=%0d maint=%0d private_stores=%0d post_flush_corruptions=%0d",cycles,packet_count,ack_count,nak_count,ddr_retired,memory.writes,memory.read2_commands,memory.read3_commands,maintenance_retired,private_store_accepts,corruption_events);
    $finish;
  end
  // Transaction scoreboard at the actual integrated L2 boundary. A complete
  // DMA stream is drained even if the CPU later squashes its load owner.
  longint unsigned l2_commands=0,l2_hits=0,l2_misses=0,l2_mem_commands=0,l2_transfers=0,l2_expected_words=0;
  integer l2_left=0;
  initial if(dut.CPU_L2_ENABLE!=1 || dut.CPU_L2_INDEX_BITS!=10 || dut.u_l2_unified.u_l2_core.SET_BITS!=10)
    $fatal(1,"integrated L2 disabled or wrong capacity");
  always@(posedge clk)if(!rst)begin
    if(dut.l2_data_valid && dut.l2_data_ready)begin
      if(l2_left<=0)$fatal(1,"L2 unsolicited stream word");
      if(dut.l2_data_last!=(l2_left==1))$fatal(1,"L2 integrated TLAST mismatch");
      l2_left=l2_left-1;l2_transfers=l2_transfers+1;
    end
    if(dut.l2_cmd_start)begin
      if(l2_left!=0)$fatal(1,"overlapping integrated L2 commands");
      if(dut.l2_cmd_words==0)$fatal(1,"zero integrated L2 command");
      l2_left=dut.l2_cmd_words;
      l2_commands=l2_commands+1;l2_expected_words=l2_expected_words+dut.l2_cmd_words;
    end
    if(dut.u_l2_unified.u_l2_core.hit_event_o)l2_hits=l2_hits+1;
    if(dut.u_l2_unified.u_l2_core.miss_event_o)l2_misses=l2_misses+1;
    if(r2_start)l2_mem_commands=l2_mem_commands+1;
  end
  task l2_finish_audit;
    begin
      // l2_cmd_start is the external-memory burst stream.  Hits are served
      // internally and therefore do not produce a command on this port.
      if(l2_left!=0 || l2_commands!=l2_misses || l2_misses!=l2_mem_commands || l2_transfers!=l2_expected_words)
        $fatal(1,"L2 command/hit/miss/word conservation failed");
      $display("L2_INTEGRATION_COUNTS commands=%0d hits=%0d misses=%0d memory_commands=%0d transfers=%0d",l2_commands,l2_hits,l2_misses,l2_mem_commands,l2_transfers);
    end
  endtask

endmodule

