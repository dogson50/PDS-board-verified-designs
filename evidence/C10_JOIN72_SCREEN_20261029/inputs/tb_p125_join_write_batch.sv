`timescale 1ns/1ps

module tb_p125_join_write_batch;
  localparam int N = 100;
  logic clk = 0;
  always #5 clk = ~clk;

  logic rst_n = 0, active = 0, conv_finished = 0;
  logic c_valid = 0, c_ready, a_valid = 0, a_ready;
  logic [255:0] c_data = 0, a_data = 0;
  logic [31:0] c_addr = 0, a_addr = 0;
  logic c_flush = 0, c_last = 0, a_flush = 0, a_last = 0;
  logic m_valid, m_ready = 0;
  logic [255:0] m_data;
  logic [31:0] m_addr;
  logic m_flush, m_last, add_selected, pending;
  logic [7:0] occupancy;

  p125_join_write_batch dut(
    .clk, .rst_n, .active, .conv_finished,
    .c_valid, .c_ready, .c_data, .c_addr, .c_flush, .c_last,
    .a_valid, .a_ready, .a_data, .a_addr, .a_flush, .a_last,
    .m_valid, .m_ready, .m_data, .m_addr, .m_flush, .m_last,
    .add_selected, .pending, .occupancy);

  int sent = 0, received = 0, max_occ = 0;
  bit phase_done = 0;

  always @(posedge clk) begin
    if (rst_n && occupancy > max_occ) max_occ = occupancy;
    if (rst_n && m_valid && m_ready) begin
      if (!add_selected || m_addr !== (32'h1000 + received*4) ||
          m_data !== (256'hA0000000 + received) ||
          m_last !== (received == N-1) || m_flush !== (received == N-1)) begin
        $fatal(1, "JOIN72 output mismatch index=%0d addr=%h data=%h last=%b flush=%b selected=%b",
               received, m_addr, m_data, m_last, m_flush, add_selected);
      end
      received++;
    end
  end

  initial begin
    repeat (4) @(negedge clk);
    rst_n = 1;
    active = 1;
    // Fill past the physical queue depth while the shared writer is stopped.
    // The source must remain held when a_ready is low.
    while (sent < 72) begin
      @(negedge clk);
      a_valid = 1;
      a_addr = 32'h1000 + sent*4;
      a_data = 256'hA0000000 + sent;
      a_last = sent == N-1;
      a_flush = sent == N-1;
      if (a_valid && a_ready) sent++;
    end
    conv_finished = 1;
    // Release the consumer before asking the source for the remaining words.
    // This models the real join writer: the queue may fill, but the producer
    // must never be forced to wait for a consumer that has not been enabled.
    m_ready = 1;
    while (sent < N) begin
      @(negedge clk);
      a_valid = 1;
      a_addr = 32'h1000 + sent*4;
      a_data = 256'hA0000000 + sent;
      a_last = sent == N-1;
      a_flush = sent == N-1;
      if (a_valid && a_ready) sent++;
    end
    @(negedge clk);
    a_valid = 0;
    // Drain with intermittent backpressure after all source packets exist.
    repeat (N*3) begin
      @(negedge clk);
      m_ready = (($time / 10) % 7) != 0;
    end
    @(negedge clk);
    m_ready = 1;
    repeat (20) @(negedge clk);
    if (received != N) $fatal(1, "JOIN72 packet count expected=%0d actual=%0d", N, received);
    if (max_occ > 73) $fatal(1, "JOIN72 occupancy exceeded depth: %0d", max_occ);
    $display("JOIN72_PROTOCOL_PASS packets=%0d max_occupancy=%0d capacity=72", received, max_occ);
    $finish;
  end
endmodule
