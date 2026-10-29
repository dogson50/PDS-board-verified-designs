`timescale 1ns/1ps

module tb_upper_sppf_storage_lut16;
  logic clk = 0, rst_n = 0, a_phase = 0, prefix_phase = 0;
  logic [6:0] rgb_we = 0, rgb_re = 0;
  logic [6:0][12:0] rgb_wa = 0, rgb_ra = 0;
  logic [6:0][23:0] rgb_wd = 0, rgb_rd;
  logic [31:0] a_we = 0, a_re = 0;
  logic [31:0][8:0] a_wa = 0, a_ra = 0;
  logic [31:0][71:0] a_wd = 0, a_rd;
  logic [2:0] mirror_we = 0, mirror_re = 0;
  logic [2:0][10:0] mirror_wa = 0, mirror_ra = 0;
  logic [2:0][127:0] mirror_wd = 0, mirror_rd;
  logic [2:0] history_we = 0, history_re = 0;
  logic [2:0][9:0] history_wa = 0, history_ra = 0;
  logic [2:0][127:0] history_wd = 0, history_rd;
  logic align_we = 0, align_re = 0;
  logic [8:0] align_wa = 0, align_ra = 0;
  logic [143:0] align_wd = 0, align_rd;
  logic rgb_pair_pending, protocol_error;
  always #5 clk = ~clk;

  p125_upper_sppf_storage_pool dut(.*);

  function automatic [71:0] a_pattern(input integer bank, input integer addr);
    a_pattern = 72'h5a0000000000000000 ^ (72'(bank) << 40) ^ 72'(addr);
  endfunction

  task automatic a_write(input integer bank, input integer addr);
    begin
      @(negedge clk); a_we = 0; a_wa[bank] = 9'(addr); a_wd[bank] = a_pattern(bank, addr); a_we[bank] = 1;
      @(posedge clk); @(negedge clk); a_we = 0;
    end
  endtask

  task automatic a_read(input integer bank, input integer addr);
    begin
      @(negedge clk); a_re = 0; a_ra[bank] = 9'(addr); a_re[bank] = 1;
      @(posedge clk); #1;
      if (a_rd[bank] !== a_pattern(bank, addr))
        $fatal(1, "upper A mismatch bank=%0d addr=%0d got=%h expected=%h", bank, addr, a_rd[bank], a_pattern(bank, addr));
      @(negedge clk); a_re = 0;
    end
  endtask

  initial begin
    repeat (3) @(negedge clk);
    rst_n = 1;
    a_phase = 1;
    for (integer b = 0; b < 32; b = b + 1) begin
      a_write(b, 0); a_write(b, 255); a_write(b, 511);
      a_read(b, 0); a_read(b, 255); a_read(b, 511);
    end

    a_phase = 0;
    @(negedge clk);
    mirror_wd[0] = 128'h00112233445566778899aabbccddeeff;
    mirror_wa[0] = 0; mirror_we[0] = 1;
    history_wd[0] = 128'hfedcba98765432100123456789abcdef;
    history_wa[0] = 0; history_we[0] = 1;
    align_wd = 144'h000102030405060708090a0b0c0d0e0f1011;
    align_wa = 0; align_we = 1;
    @(posedge clk); @(negedge clk); mirror_we = 0; history_we = 0; align_we = 0;

    mirror_ra[0] = 0; mirror_re[0] = 1;
    history_ra[0] = 0; history_re[0] = 1;
    align_ra = 0; align_re = 1;
    // Address selectors and the physical RAM read are both registered.
    @(posedge clk); @(posedge clk); #1;
    if (mirror_rd[0] !== 128'h00112233445566778899aabbccddeeff)
      $fatal(1, "mirror mismatch got=%h", mirror_rd[0]);
    if (history_rd[0] !== 128'hfedcba98765432100123456789abcdef)
      $fatal(1, "history mismatch got=%h", history_rd[0]);
    if (align_rd !== 144'h000102030405060708090a0b0c0d0e0f1011)
      $fatal(1, "align mismatch got=%h", align_rd);
    if (protocol_error) $fatal(1, "protocol_error on valid A/SPPF traffic");
    $display("UPPER_SPPF_LUT16_PROTOCOL_PASS banks=32 a_edges=288 sppf=mirror_history_align");
    $finish;
  end

  initial begin
    #100000;
    $fatal(1, "upper SPPF test timeout");
  end
endmodule
