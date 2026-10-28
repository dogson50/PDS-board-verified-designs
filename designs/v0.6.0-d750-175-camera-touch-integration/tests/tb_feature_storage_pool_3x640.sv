`timescale 1ns/1ps
module tb_feature_storage_pool_3x640;
  logic clk = 0;
  logic rst_n = 0;
  logic [1:0] phase = 0;
  logic [2:0][3:0] s_we = 0, s_re = 0;
  logic [2:0][3:0][10:0] s_wa = 0, s_ra = 0;
  logic [2:0][3:0][127:0] s_wd = 0, s_rd;
  logic protocol_error;
  always #5 clk = ~clk;

  p125_feature_storage_pool dut(.*);

  function automatic [127:0] pattern(input integer bank, input integer address);
    pattern = 128'h5a000000000000000000000000000000 |
              (128'(bank) << 64) | 128'(address);
  endfunction

  task automatic write_word(input integer bank, input integer address);
    integer client;
    begin
      client = phase;
      @(negedge clk);
      s_we = '0;
      s_wa[client][bank] = 11'(address);
      s_wd[client][bank] = pattern(bank, address);
      s_we[client][bank] = 1'b1;
      @(posedge clk);
      #1;
      @(negedge clk);
      s_we = '0;
    end
  endtask

  task automatic read_word(input integer bank, input integer address);
    integer client;
    reg [127:0] expected;
    begin
      client = phase;
      expected = pattern(bank, address);
      @(negedge clk);
      s_re = '0;
      s_ra[client][bank] = 11'(address);
      s_re[client][bank] = 1'b1;
      @(posedge clk);
      #1;
      if (s_rd[client][bank] !== expected)
        $fatal(1, "feature read mismatch phase=%0d bank=%0d address=%0d got=%032h expected=%032h",
               client, bank, address, s_rd[client][bank], expected);
      @(negedge clk);
      s_re = '0;
    end
  endtask

  initial begin
    repeat (3) @(negedge clk);
    rst_n = 1'b1;
    for (integer client = 0; client < 3; client = client + 1) begin
      phase = client[1:0];
      for (integer bank = 0; bank < 4; bank = bank + 1) begin
        write_word(bank, 0);
        write_word(bank, 639);
        write_word(bank, 640);
        write_word(bank, 1279);
        write_word(bank, 1280);
        write_word(bank, 1919);
        read_word(bank, 0);
        read_word(bank, 639);
        read_word(bank, 640);
        read_word(bank, 1279);
        read_word(bank, 1280);
        read_word(bank, 1919);
      end
    end
    if (protocol_error) $fatal(1, "protocol error during valid traffic");

    // Invalid address must set the same sticky protocol error as the baseline.
    @(negedge clk);
    s_wa[phase][0] = 11'd1920;
    s_we[phase][0] = 1'b1;
    @(posedge clk);
    #1;
    @(negedge clk);
    s_we = '0;
    if (!protocol_error) $fatal(1, "invalid address was not reported");
    $display("FEATURE_POOL_3X640_PASS valid_edges=72 invalid_guard=1 read_latency=1");
    $finish;
  end

  initial begin
    #500000;
    $fatal(1, "feature pool test timeout");
  end
endmodule
