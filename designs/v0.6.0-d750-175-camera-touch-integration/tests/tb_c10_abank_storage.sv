`timescale 1ns/1ps
module tb_c10_abank_storage #(
    parameter integer BANKS = 4,
    parameter integer USE_LUTRAM = 0,
    parameter integer LUTRAM_MASK = 0
);
    logic clk = 0, wr_valid = 0, rd_valid = 0;
    logic [8:0] wr_addr = 0, rd_addr = 0;
    logic [255:0] wr_be = 0;
    logic [2303:0] wr_data = 0, rd_data;
    logic [2303:0] model [0:511];
    c10_abank_storage #(.BANKS(BANKS), .USE_LUTRAM(USE_LUTRAM), .LUTRAM_MASK(LUTRAM_MASK)) dut(.*);
    always #5 clk = ~clk;

    task automatic write_mask(input integer address, input integer seed);
        begin
            @(negedge clk);
            wr_addr = address[8:0]; wr_valid = 1'b1;
            for (integer row = 0; row < 32; row = row + 1)
                for (integer lane = 0; lane < 8; lane = lane + 1) begin
                    wr_be[row*8+lane] = ((row + lane + seed) % 5) != 0;
                    wr_data[row*72+lane*9 +: 9] = (seed + row*13 + lane*7 + address) & 9'h1ff;
                    if (wr_be[row*8+lane])
                        model[address][row*72+lane*9 +: 9] = wr_data[row*72+lane*9 +: 9];
                end
            @(posedge clk); #1;
            wr_valid = 1'b0; wr_be = '0;
        end
    endtask

    task automatic read_check(input integer address);
        begin
            @(negedge clk); rd_addr = address[8:0]; rd_valid = 1'b1;
            @(posedge clk); #1;
            if (rd_data !== model[address])
                $fatal(1, "A-bank mismatch BANKS=%0d LUTRAM=%0d addr=%0d", BANKS, USE_LUTRAM, address);
            rd_valid = 1'b0;
        end
    endtask

    initial begin
        for (integer a = 0; a < 512; a = a + 1) model[a] = '0;
        repeat (3) @(negedge clk);
        for (integer n = 0; n < 24; n = n + 1) begin
            write_mask((n*37) & 9'h1ff, n + 3);
            read_check((n*37) & 9'h1ff);
        end
        // Same-address transaction must be read-first, matching nonblocking
        // mem write plus q<=mem[rd_addr] in the source contract.
        @(negedge clk);
        wr_addr = 9'd17; rd_addr = 9'd17; wr_valid = 1'b1; rd_valid = 1'b1;
        wr_be = {256{1'b1}}; wr_data = {2304{1'b1}};
        @(posedge clk); #1;
        if (rd_data !== model[17]) $fatal(1, "read-first RAW behavior changed");
        wr_valid = 1'b0; rd_valid = 1'b0; wr_be = '0;
        $display("C10_ABANK_PASS BANKS=%0d USE_LUTRAM=%0d LUTRAM_MASK=%0d read_latency=1 raw=read_first", BANKS, USE_LUTRAM, LUTRAM_MASK);
        $finish;
    end
    initial begin #200000; $fatal(1, "A-bank test timeout"); end
endmodule
