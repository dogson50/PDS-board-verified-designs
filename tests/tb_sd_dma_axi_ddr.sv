`timescale 1ns/1ps

// Real production writer, W2/AXI write path and R2 readback. The card and PHY
// are outside this test; the source is a hashed 2 KiB feature payload.
module tb_sd_dma_axi_ddr;
  localparam integer WORDS = 512;
  localparam [31:0] CPU_DEST = 32'h90400000, LOCAL_DEST = 32'h10400000;
  localparam [31:0] EXPECTED_CRC = 32'h5a19e07e;
  logic clk = 0, rst_n = 0, start = 0;
  always #5 clk = ~clk;
  logic [31:0] payload[0:WORDS-1];
  wire src_pop, src_valid = src_index < WORDS;
  wire [31:0] src_data = payload[src_index < WORDS ? src_index : 0];
  wire [31:0] c2_addr, c2_words, c2_data;
  wire [3:0] c2_strb;
  wire c2_start, c2_valid, c2_ready, c2_done, c2_error;
  wire writer_busy, writer_done, writer_error;
  logic cr_start = 0, cr_ready = 0;
  wire [31:0] cr_data;
  wire cr_valid, cr_last;
  integer src_index = 0, stream_words = 0, cycles = 0;
  integer starts = 0, stream_completions = 0, dma_completions = 0;
  integer write_beats = 0, read_beats = 0, aw_next = LOCAL_DEST, ar_next = LOCAL_DEST;
  integer source_stalls = 0, w_stalls = 0, r_stalls = 0, delayed_b_cycles = 0;
  logic inject_write_error = 0;
  logic corrupt_readback = 0;
  logic dma_error_seen = 0;
  logic [31:0] crc = 32'hffffffff;
  integer received = 0;
  integer result_fd;

  sd_dma_axis_writer writer(
    .clk_i(clk), .rst_i(!rst_n), .start_i(start), .dst_addr_i(CPU_DEST),
    .payload_words_i(32'(WORDS)), .src_valid_i(src_valid), .src_data_i(src_data),
    .src_pop_o(src_pop), .dma_addr_base_o(c2_addr), .dma_filesize_o(c2_words),
    .dma_write_start_o(c2_start), .dma_tvalid_o(c2_valid), .dma_tready_i(c2_ready),
    .dma_tdata_o(c2_data), .dma_tstrb_o(c2_strb), .busy_o(writer_busy),
    .stream_done_o(writer_done), .error_o(writer_error));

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
    for (integer i = 0; i < 2080; i++) ram.mem[i] = 8'ha5;
    repeat (8) @(negedge clk);
    rst_n = 1;
    repeat (8) @(negedge clk);
    start = 1;
    @(negedge clk); start = 0;
    wait (dma_completions == 1);
    @(negedge clk);
    if (inject_write_error) begin
      if (!dma_error_seen) $fatal(1, "missing injected BRESP error");
      $display("SD_AXI_DDR_EXPECTED_BRESP_ERROR_PASS");
      $finish;
    end else begin
    if (writer_error || dma_error_seen || starts != 1 || stream_completions != 1 || src_index != WORDS || stream_words != WORDS)
      $fatal(1, "write completion/count/error");
    for (integer i = 0; i < 2048; i++)
      if (ram.mem[i] !== payload[i/4][(i%4)*8+:8]) $fatal(1, "DDR byte mismatch index=%0d", i);
    for (integer i = 2048; i < 2080; i++)
      if (ram.mem[i] !== 8'ha5) $fatal(1, "DDR guard overwrite");
    if (corrupt_readback) ram.mem[17] = ram.mem[17] ^ 8'h01;
    cr_start = 1;
    @(negedge clk); cr_start = 0;
    while (received < WORDS) begin
      @(negedge clk); cr_ready = (cycles % 7 != 1 && cycles % 7 != 2);
    end
    @(negedge clk); cr_ready = 0;
    if (~crc !== EXPECTED_CRC || write_beats != 64 || read_beats != 64 || aw_next != LOCAL_DEST+2048 || ar_next != LOCAL_DEST+2048)
      $fatal(1, "CRC or AXI coverage got=%h w=%0d r=%0d aw_end=%h ar_end=%h", ~crc, write_beats, read_beats, aw_next, ar_next);
    if (!source_stalls || !w_stalls || !r_stalls || !delayed_b_cycles) $fatal(1, "backpressure coverage missing");
    result_fd = $fopen("metrics.json", "w");
    $fdisplay(result_fd, "{\"bytes\":2048,\"words\":512,\"crc32\":\"%h\",\"cycles\":%0d,\"aw\":%0d,\"b\":%0d,\"ar\":%0d,\"w_beats\":%0d,\"r_beats\":%0d,\"source_stalls\":%0d,\"axi_w_stalls\":%0d,\"readback_stalls\":%0d,\"delayed_b_cycles\":%0d}", ~crc, cycles, ram.aw_count, ram.b_count, ram.ar_count, write_beats, read_beats, source_stalls, w_stalls, r_stalls, delayed_b_cycles);
    $fclose(result_fd);
    $display("SD_AXI_DDR_READBACK_CRC_PASS bytes=2048 words=512 crc=%h cycles=%0d aw=%0d b=%0d ar=%0d", ~crc, cycles, ram.aw_count, ram.b_count, ram.ar_count);
    $finish;
    end
  end
  initial begin
    #2000000;
    $fatal(1, "SD AXI DDR timeout src=%0d stream=%0d done=%0d read=%0d aw=%0d b=%0d ar=%0d", src_index, stream_words, dma_completions, received, ram.aw_count, ram.b_count, ram.ar_count);
  end
endmodule
