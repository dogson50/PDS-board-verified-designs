`timescale 1ns/1ps

// RTL-only SD payload stage check. The source words are the first 2 KiB of
// the staged C10 feature payload; the SD card protocol itself is intentionally
// outside this bounded test. It exercises the production SD FIFO -> AXIS DDR
// writer, alignment, backpressure, byte strobes, and completion/error guards.
module tb_sd_dma_payload;
  localparam integer WORDS = 512;
  localparam [31:0] DEST = 32'h9040_0000;
  localparam [31:0] LOCAL_DEST = 32'h1040_0000;
  localparam [31:0] EXPECTED_CRC32 = 32'h5a19_e07e;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst = 1;
  logic start = 0;
  logic [31:0] dst = DEST, payload_words = WORDS;
  logic src_valid, src_pop;
  logic [31:0] src_data;
  logic dma_tvalid, dma_tready;
  logic [31:0] dma_addr_base, dma_filesize, dma_tdata;
  logic dma_write_start;
  logic [3:0] dma_tstrb;
  logic busy, done, error;
  logic [31:0] payload [0:WORDS-1];
  logic [7:0] ddr [0:2047];
  integer src_index = 0, out_words = 0, cycles = 0;
  integer saw_start = 0;
  logic done_seen = 0;
  logic busy_fell = 0;
  logic busy_prev = 0;
  logic hs_pending = 0;
  logic pop_pending = 0;
  logic [31:0] data_pending = 0;
  logic [3:0] strb_pending = 0;

  initial $readmemh("feature_2k.memh", payload);
  assign src_valid = src_index < WORDS;
  assign src_data = payload[src_index];
  assign dma_tready = (cycles % 11) != 0;

  sd_dma_axis_writer dut(
    .clk_i(clk), .rst_i(rst), .start_i(start), .dst_addr_i(dst),
    .payload_words_i(payload_words), .src_valid_i(src_valid),
    .src_data_i(src_data), .src_pop_o(src_pop),
    .dma_addr_base_o(dma_addr_base), .dma_filesize_o(dma_filesize),
    .dma_write_start_o(dma_write_start), .dma_tvalid_o(dma_tvalid),
    .dma_tready_i(dma_tready), .dma_tdata_o(dma_tdata),
    .dma_tstrb_o(dma_tstrb), .busy_o(busy), .stream_done_o(done),
    .error_o(error));

  function automatic [31:0] crc32_ddr;
    reg [31:0] c;
    reg [7:0] v;
    integer i, j;
    begin
      c = 32'hffff_ffff;
      for (i = 0; i < 2048; i = i + 1) begin
        v = ddr[i];
        c = c ^ v;
        for (j = 0; j < 8; j = j + 1)
          c = c[0] ? ((c >> 1) ^ 32'hedb8_8320) : (c >> 1);
      end
      crc32_ddr = ~c;
    end
  endfunction

  always @(posedge clk) begin
    // Capture the pre-edge handshake.  Advance the source index on the
    // following negedge, keeping src_valid stable for the DUT's next sample.
    hs_pending <= dma_tvalid && dma_tready;
    pop_pending <= src_pop;
    data_pending <= dma_tdata;
    strb_pending <= dma_tstrb;
  end

  always @(negedge clk) begin
    cycles = cycles + 1;
    if (done) done_seen = 1;
    if (busy_prev && !busy) busy_fell = 1;
    busy_prev = busy;
    if (dma_write_start) begin
      if (dma_addr_base !== LOCAL_DEST || dma_filesize !== WORDS)
        $fatal(1, "SD_DMA command mismatch base=%h words=%0d", dma_addr_base, dma_filesize);
      saw_start = saw_start + 1;
    end
    if (pop_pending) src_index = src_index + 1;
    if (hs_pending) begin
      if (out_words >= WORDS) $fatal(1, "SD_DMA output overflow");
      if (strb_pending !== 4'hf) $fatal(1, "SD_DMA payload strobe lost");
      if (out_words < 8)
        $display("SD_DMA_WORD index=%0d src=%h out=%h", out_words, src_data, data_pending);
      ddr[out_words*4+0] = data_pending[7:0];
      ddr[out_words*4+1] = data_pending[15:8];
      ddr[out_words*4+2] = data_pending[23:16];
      ddr[out_words*4+3] = data_pending[31:24];
      out_words = out_words + 1;
    end
    if ((done_seen || busy_fell) && src_index == WORDS && out_words == WORDS && !busy) begin
      $writememh("sd_ddr_dump.memh", ddr);
      if (error || busy || saw_start != 1)
        $fatal(1, "SD_DMA completion invalid error=%b busy=%b src=%0d out=%0d start=%0d",
               error, busy, src_index, out_words, saw_start);
      if (crc32_ddr() !== EXPECTED_CRC32)
        $fatal(1, "SD_DMA CRC mismatch got=%h expected=%h", crc32_ddr(), EXPECTED_CRC32);
      $display("SD_DMA_PAYLOAD_RTL_PASS bytes=2048 dst=%h crc32=%h source=FEATURE.BIN:first2048",
               DEST, crc32_ddr());
      $finish;
    end
  end

  initial begin
    repeat (3) @(negedge clk);
    rst = 0;
    @(negedge clk);
    start = 1;
    @(negedge clk);
    start = 0;
    repeat (20000) @(negedge clk);
    $fatal(1, "SD_DMA timeout src=%0d out=%0d", src_index, out_words);
  end
endmodule
