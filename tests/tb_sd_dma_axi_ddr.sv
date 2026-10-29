`timescale 1ns/1ps

// Real production writer, W2/AXI write path and R2 readback. The card and PHY
// are outside this test; the source is a hashed 2 KiB feature payload.
module tb_sd_dma_axi_ddr #(parameter WITH_SD=0, parameter SD_EXPECTED_CRC=32'h0);
  localparam integer WORDS = WITH_SD ? 128 : 512;
  localparam integer BYTES = WORDS*4;
  localparam [31:0] CPU_DEST = 32'h90400000, LOCAL_DEST = 32'h10400000;
  localparam [31:0] EXPECTED_CRC = WITH_SD ? SD_EXPECTED_CRC : 32'h5a19e07e;
  logic clk = 0, rst_n = 0, start = 0;
  always #(WITH_SD ? 4 : 5) clk = ~clk;
  logic [31:0] payload[0:WORDS-1];
  integer src_index = 0;
  wire src_pop;
  wire src_valid = src_index < WORDS;
  wire [31:0] src_data = payload[src_index < WORDS ? src_index : 0];
  wire [31:0] c2_addr, c2_words, c2_data;
  wire [3:0] c2_strb;
  wire c2_start, c2_valid, c2_ready, c2_done, c2_error;
  wire writer_busy, writer_done, writer_error;
  logic cr_start = 0, cr_ready = 0;
  wire [31:0] cr_data;
  wire cr_valid, cr_last;
  integer stream_words = 0, cycles = 0;
  integer starts = 0, stream_completions = 0, dma_completions = 0;
  integer write_beats = 0, read_beats = 0, aw_next = LOCAL_DEST, ar_next = LOCAL_DEST;
  integer source_stalls = 0, w_stalls = 0, r_stalls = 0, delayed_b_cycles = 0;
  logic inject_write_error = 0;
  logic corrupt_readback = 0;
  logic dma_error_seen = 0;
  logic [31:0] crc = 32'hffffffff;
  integer received = 0;
  integer result_fd;
  logic [31:0] sd_awaddr=0,sd_wdata=0,sd_araddr=0;
  logic sd_awvalid=0,sd_wvalid=0,sd_arvalid=0;
  wire sd_awready,sd_wready,sd_bvalid,sd_arready,sd_rvalid;
  wire [31:0] sd_rdata;
  wire [1:0] sd_bresp,sd_rresp;
  wire sdclk,sd_busy,sd_done,sd_error;
  wire [3:0] sd_card_stat;
  tri1 sdcmd;
  tri1 [3:0] sddat;
  wire [31:0] card_commands,card_sectors;

  generate if(!WITH_SD)begin:no_card
  sd_dma_axis_writer writer(
    .clk_i(clk), .rst_i(!rst_n), .start_i(start), .dst_addr_i(CPU_DEST),
    .payload_words_i(32'(WORDS)), .src_valid_i(src_valid), .src_data_i(src_data),
    .src_pop_o(src_pop), .dma_addr_base_o(c2_addr), .dma_filesize_o(c2_words),
    .dma_write_start_o(c2_start), .dma_tvalid_o(c2_valid), .dma_tready_i(c2_ready),
    .dma_tdata_o(c2_data), .dma_tstrb_o(c2_strb), .busy_o(writer_busy),
    .stream_done_o(writer_done), .error_o(writer_error));
  end else begin:with_card
    AXI2SD #(.INIT_PRECLOCKS(80),.CLK_FREQ_HZ(125000000),.SD_DATA_CLK_HZ(6250000)) controller(
      .clk(clk),.resetn(rst_n),.s_awaddr(sd_awaddr),.s_awvalid(sd_awvalid),.s_awready(sd_awready),
      .s_wdata(sd_wdata),.s_wstrb(4'hf),.s_wvalid(sd_wvalid),.s_wready(sd_wready),
      .s_bresp(sd_bresp),.s_bvalid(sd_bvalid),.s_bready(1'b1),
      .s_araddr(sd_araddr),.s_arvalid(sd_arvalid),.s_arready(sd_arready),
      .s_rdata(sd_rdata),.s_rresp(sd_rresp),.s_rvalid(sd_rvalid),.s_rready(1'b1),
      .sdclk(sdclk),.sdcmd(sdcmd),.sddat(sddat),.card_stat_o(sd_card_stat),.card_type_o(),
      .busy_o(sd_busy),.done_o(sd_done),.error_o(sd_error),
      .dma_addr_base_o(c2_addr),.dma_filesize_o(c2_words),.dma_write_start_o(c2_start),
      .dma_tvalid_o(c2_valid),.dma_tready_i(c2_ready),.dma_tdata_o(c2_data),.dma_tstrb_o(c2_strb),
      .dma_done_i(c2_done),.dma_error_i(c2_error));
    sd_card_read_model card(.clk(sdclk),.rst_n(rst_n),.cmd(sdcmd),.dat(sddat),
      .commands(card_commands),.sectors(card_sectors));
    assign writer_done=controller.dma_stream_done;
    assign writer_error=controller.dma_stream_error;
    assign writer_busy=controller.dma_stream_busy;
    assign src_pop=controller.dma_fifo_pop;
  end endgenerate

  task automatic csr_write(input [31:0] address,input [31:0] data);
    begin
      @(negedge clk);sd_awaddr=address;sd_wdata=data;sd_awvalid=1;sd_wvalid=1;
      // AW and W are sampled independently, exactly as a CPU bus master.
      fork
        begin do @(posedge clk);while(!sd_awready);@(negedge clk);sd_awvalid=0;end
        begin do @(posedge clk);while(!sd_wready);@(negedge clk);sd_wvalid=0;end
      join
      wait(sd_bvalid);if(sd_bresp!=0)$fatal(1,"SD CSR BRESP");
      @(negedge clk);
    end
  endtask

  task automatic csr_read(input [31:0] address,output [31:0] value);
    begin
      @(negedge clk);sd_araddr=address;sd_arvalid=1;
      do @(posedge clk);while(!sd_arready);
      @(negedge clk);sd_arvalid=0;
      wait(sd_rvalid);value=sd_rdata;
      if(sd_rresp!=0)$fatal(1,"SD CSR RRESP");
      @(negedge clk);
    end
  endtask

  shared_dma_fixture #(.DELAY(37), .W2_DEPTH(2048)) ram(
    .clk(clk), .rst_n(rst_n), .inject_read_error(1'b0),
    .inject_write_error(inject_write_error), .cpu_error(1'b0),
    .c1_addr(32'd0), .c1_words(32'd0), .c1_start(1'b0), .c1_valid(1'b0),
    .c1_data(32'd0), .c1_strb(4'd0), .c1_ready(), .c1_done(), .c1_error(),
    .c2_addr(c2_addr), .c2_words(c2_words), .c2_start(c2_start), .c2_valid(c2_valid),
    .c2_data(c2_data), .c2_strb(c2_strb), .c2_ready(c2_ready), .c2_done(c2_done),
    .c2_error(c2_error), .cr_addr(LOCAL_DEST), .cr_words(32'(WORDS)),
    .cr_start(cr_start), .cr_ready(cr_ready), .cr_data(cr_data),
    .cr_valid(cr_valid), .cr_last(cr_last),
    .nw_req_o(1'b0), .nw_grant_i(), .nw_addr_o(32'd0), .nw_beats_o(16'd0),
    .nw_data_o(256'd0), .nw_strb_o(32'd0), .nw_take_i(), .nw_done_i(),
    .nw_error_i(), .nw_pending_b_i(), .nr_req_o(1'b0), .nr_grant_i(),
    .nr_addr_o(32'd0), .nr_beats_o(16'd0), .nr_data_i(), .nr_valid_i(),
    .nr_done_i(), .nr_error_i());

  function automatic [31:0] crc_word(input [31:0] previous, input [31:0] data);
    reg [31:0] c;
    begin
      c = previous;
      for (integer i = 0; i < 4; i++) begin
        c = c ^ {24'd0, data[i*8+:8]};
        for (integer j = 0; j < 8; j++)
          c = c[0] ? (c >> 1) ^ 32'hedb88320 : c >> 1;
      end
      return c;
    end
  endfunction

  // All checks sample the pre-edge handshake. Data producers change only
  // on negedges or with NBA so no result depends on active-region ordering.
  always @(posedge clk) if (rst_n) begin
    cycles <= cycles + 1;
    if (src_pop) src_index <= src_index + 1;
    if (c2_start) begin
      starts <= starts + 1;
      if (c2_addr !== LOCAL_DEST || c2_words != WORDS) $fatal(1, "writer address/size");
    end
    if (c2_valid && !c2_ready) source_stalls <= source_stalls + 1;
    if (c2_valid && c2_ready) begin
      if (stream_words >= WORDS || c2_data !== payload[stream_words] || c2_strb !== 4'hf)
        $fatal(1, "writer stream order/strobe word=%0d", stream_words);
      stream_words <= stream_words + 1;
    end
    if (writer_done) begin
      stream_completions <= stream_completions + 1;
      $display("SD_STREAM_DONE cycle=%0d b=%0d aw=%0d", cycles, ram.b_count, ram.aw_count);
    end
    if (c2_done) begin
      dma_completions <= dma_completions + 1;
      dma_error_seen <= c2_error;
      if (ram.b_count + int'(ram.bvalid && ram.bready) != ram.aw_count || ram.btimer != 0)
        $fatal(1, "DMA completion before final B response");
      $display("SD_DMA_DONE cycle=%0d b=%0d aw=%0d error=%b", cycles, ram.b_count, ram.aw_count, c2_error);
    end
    if (ram.awvalid && ram.awready) begin
      if (ram.awaddr !== 30'(aw_next)) $fatal(1, "physical AW alias/order got=%h expected=%h", ram.awaddr, aw_next);
      aw_next <= aw_next + (int'(ram.awlen)+1)*32;
    end
    if (ram.wvalid && !ram.wready) w_stalls <= w_stalls + 1;
    if (ram.wvalid && ram.wready) begin
      if (ram.wstrb !== 32'hffffffff) $fatal(1, "AXI byte strobes lost");
      for (integer lane = 0; lane < 8; lane++)
        if (ram.wdata[lane*32+:32] !== payload[write_beats*8+lane]) $fatal(1, "AXI write data order");
      write_beats <= write_beats + 1;
    end
    if (ram.btimer > 0) delayed_b_cycles <= delayed_b_cycles + 1;
    if (ram.arvalid && ram.arready) begin
      if (ram.araddr !== 30'(ar_next)) $fatal(1, "physical AR alias/order got=%h expected=%h", ram.araddr, ar_next);
      ar_next <= ar_next + (int'(ram.arlen)+1)*32;
    end
    if (ram.rvalid && ram.rready) read_beats <= read_beats + 1;
    if (cr_valid && !cr_ready) r_stalls <= r_stalls + 1;
    if (cr_valid && cr_ready) begin
      if (received >= WORDS || cr_data !== payload[received]) $fatal(1, "DDR readback mismatch word=%0d got=%h expected=%h", received, cr_data, payload[received]);
      if (cr_last !== (received == WORDS-1)) $fatal(1, "readback LAST mismatch");
      crc <= crc_word(crc, cr_data);
      received <= received + 1;
    end
  end

  initial begin
    $readmemh("feature_2k.memh", payload);
    inject_write_error = $test$plusargs("inject_bresp");
    corrupt_readback = $test$plusargs("corrupt_readback");
    for (integer i = 0; i < BYTES+32; i++) ram.mem[i] = 8'ha5;
    repeat (8) @(negedge clk);
    rst_n = 1;
    repeat (8) @(negedge clk);
    if(WITH_SD)begin
      wait(sd_card_stat==11&&!sd_busy);
      csr_write(32'h10001004,32'h00000123);
      csr_write(32'h10001008,1);
      csr_write(32'h10001024,CPU_DEST);
      csr_write(32'h10001000,8);
    end else begin
      start = 1;
      @(negedge clk); start = 0;
    end
    wait (dma_completions == 1);
    @(negedge clk);
    if (inject_write_error) begin
      if (!dma_error_seen) $fatal(1, "missing injected BRESP error");
      if(WITH_SD)begin
        reg [31:0] status;
        repeat(4)@(negedge clk);
        csr_read(32'h10001028,status);
        if(!status[3]||status[1])$fatal(1,"SD controller lost DMA fault status=%h",status);
      end
      $display("SD_AXI_DDR_EXPECTED_BRESP_ERROR_PASS");
      $finish;
    end else begin
    if (writer_error || dma_error_seen || starts != 1 || stream_completions != 1 || src_index != WORDS || stream_words != WORDS)
      $fatal(1, "write completion/count/error");
    for (integer i = 0; i < BYTES; i++)
      if (ram.mem[i] !== payload[i/4][(i%4)*8+:8]) $fatal(1, "DDR byte mismatch index=%0d", i);
    for (integer i = BYTES; i < BYTES+32; i++)
      if (ram.mem[i] !== 8'ha5) $fatal(1, "DDR guard overwrite");
    if (corrupt_readback) ram.mem[17] = ram.mem[17] ^ 8'h01;
    cr_start = 1;
    @(negedge clk); cr_start = 0;
    while (received < WORDS) begin
      @(negedge clk); cr_ready = (cycles % 7 != 1 && cycles % 7 != 2);
    end
    @(negedge clk); cr_ready = 0;
    if (~crc !== EXPECTED_CRC || write_beats != WORDS/8 || read_beats != WORDS/8 || aw_next != LOCAL_DEST+BYTES || ar_next != LOCAL_DEST+BYTES)
      $fatal(1, "CRC or AXI coverage got=%h w=%0d r=%0d aw_end=%h ar_end=%h", ~crc, write_beats, read_beats, aw_next, ar_next);
    if ((!WITH_SD&&!source_stalls) || !w_stalls || !r_stalls || !delayed_b_cycles) $fatal(1, "backpressure coverage missing");
    if(WITH_SD)begin
      reg [31:0] status;
      wait(sd_done);
      // The independent card increments its count after the final tail edge.
      wait(card_sectors==1);
      csr_read(32'h10001028,status);
      if(status[3]||!status[2]||status[1]||card_sectors!=1||sd_error)
        $fatal(1,"SD completion/sector/error status=%h sectors=%0d",status,card_sectors);
      $display("SD_CONTROLLER_AXI_DDR_CRC_PASS bytes=%0d crc=%h commands=%0d sectors=%0d cycles=%0d",BYTES,~crc,card_commands,card_sectors,cycles);
    end
    result_fd = $fopen("metrics.json", "w");
    $fdisplay(result_fd, "{\"bytes\":%0d,\"words\":%0d,\"crc32\":\"%h\",\"cycles\":%0d,\"aw\":%0d,\"b\":%0d,\"ar\":%0d,\"w_beats\":%0d,\"r_beats\":%0d,\"source_stalls\":%0d,\"axi_w_stalls\":%0d,\"readback_stalls\":%0d,\"delayed_b_cycles\":%0d}", BYTES,WORDS,~crc, cycles, ram.aw_count, ram.b_count, ram.ar_count, write_beats, read_beats, source_stalls, w_stalls, r_stalls, delayed_b_cycles);
    $fclose(result_fd);
    $display("SD_AXI_DDR_READBACK_CRC_PASS bytes=%0d words=%0d crc=%h cycles=%0d aw=%0d b=%0d ar=%0d",BYTES,WORDS, ~crc, cycles, ram.aw_count, ram.b_count, ram.ar_count);
    $finish;
    end
  end
  initial begin
    if(WITH_SD) #100000000; else #2000000;
    $fatal(1, "SD AXI DDR timeout src=%0d stream=%0d done=%0d read=%0d aw=%0d b=%0d ar=%0d", src_index, stream_words, dma_completions, received, ram.aw_count, ram.b_count, ram.ar_count);
  end
endmodule
