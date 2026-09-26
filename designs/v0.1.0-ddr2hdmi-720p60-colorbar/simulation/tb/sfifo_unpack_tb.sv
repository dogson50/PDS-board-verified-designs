`timescale 1ns/1ps

// Directed regression for sfifo's 256-bit to 32-bit read-side unpacker.
// Checks both sustained one-pixel-per-clock operation and AXI-style stalls.
module sfifo_unpack_tb;
    localparam integer W_WORDS = 32;
    localparam integer RATIO   = 8;
    localparam integer N_PIX   = W_WORDS * RATIO;

    reg          rst  = 1'b1;
    reg          clkw = 1'b0;
    reg          clkr = 1'b0;
    reg          we   = 1'b0;
    reg  [255:0] di   = 256'd0;
    wire         full_flag;
    wire         afull;
    reg          re   = 1'b0;
    wire [31:0]  dout;
    wire         empty_flag;
    wire [8:0]   rdusedw;
    wire [5:0]   wrusedw;

    integer errors = 0;
    integer got = 0;
    integer first_cycle = -1;
    integer last_cycle = -1;
    integer read_cycle = 0;
    integer i;
    reg     started = 1'b0;
    reg     stall_mode = 1'b0;
    reg     prev_valid = 1'b0;
    reg     prev_ready = 1'b0;
    reg [31:0] prev_data = 32'd0;

    always #5.0 clkw = ~clkw;   // 100 MHz writer
    always #6.5 clkr = ~clkr;   // asynchronous ~76.9 MHz reader

    function automatic [255:0] make_word(input integer word_index);
        integer k;
        begin
            make_word = 256'd0;
            for (k = 0; k < RATIO; k = k + 1)
                make_word[k*32 +: 32] = word_index*RATIO + k;
        end
    endfunction

    sfifo #(
        .DATA_WIDTH_W (256),
        .DATA_WIDTH_R (32),
        .ADDR_WIDTH_W (6),
        .ADDR_WIDTH_R (9),
        .AL_FULL_NUM  (2),
        .AL_EMPTY_NUM (2),
        .SHOW_AHEAD_EN(1'b1),
        .OUTREG_EN    ("NOREG")
    ) u_dut (
        .rst       (rst),
        .clkw      (clkw),
        .we        (we),
        .di        (di),
        .full_flag (full_flag),
        .afull     (afull),
        .clkr      (clkr),
        .re        (re),
        .dout      (dout),
        .empty_flag(empty_flag),
        .rdusedw   (rdusedw),
        .wrusedw   (wrusedw)
    );

    task automatic write_words;
        integer w;
        begin
            for (w = 0; w < W_WORDS; w = w + 1) begin
                @(negedge clkw);
                if (full_flag) begin
                    $display("ERROR: FIFO unexpectedly full while writing word %0d", w);
                    errors = errors + 1;
                end
                di = make_word(w);
                we = 1'b1;
            end
            @(negedge clkw);
            we = 1'b0;
            di = 256'd0;
        end
    endtask

    // Sample at the read edge before the DUT's nonblocking state updates.
    always @(posedge clkr) begin
        if (rst) begin
            got         = 0;
            started     = 1'b0;
            first_cycle = -1;
            last_cycle  = -1;
            read_cycle  = 0;
            prev_valid  = 1'b0;
            prev_ready  = 1'b0;
            prev_data   = 32'd0;
        end else begin
            read_cycle = read_cycle + 1;

            // Once valid is offered while ready is low, data and valid must be
            // held until the transfer is accepted.
            if (prev_valid && !prev_ready) begin
                if (empty_flag) begin
                    $display("ERROR @%0t: valid dropped during a stall", $time);
                    errors = errors + 1;
                end
                if (dout !== prev_data) begin
                    $display("ERROR @%0t: data changed during stall: %08x -> %08x",
                             $time, prev_data, dout);
                    errors = errors + 1;
                end
            end

            if (!empty_flag && re) begin
                if (!started) begin
                    started = 1'b1;
                    first_cycle = read_cycle;
                end
                if (dout !== got[31:0]) begin
                    $display("ERROR @%0t: pixel %0d, got %08x", $time, got, dout);
                    errors = errors + 1;
                end
                got = got + 1;
                last_cycle = read_cycle;
            end else if (started && !stall_mode && re && (got < N_PIX)) begin
                // In the continuous-ready phase there must be no bubbles after
                // the first valid pixel has appeared.
                $display("ERROR @%0t: unexpected unpack bubble after pixel %0d", $time, got-1);
                errors = errors + 1;
            end

            prev_valid = !empty_flag;
            prev_ready = re;
            prev_data  = dout;
        end
    end

    initial begin
        $display("sfifo_unpack_tb: continuous-ready phase");
        repeat (5) @(posedge clkw);
        rst = 1'b0;
        write_words();
        repeat (6) @(posedge clkr);
        @(negedge clkr); re = 1'b1;
        wait (got == N_PIX);
        @(negedge clkr); re = 1'b0;
        if ((last_cycle - first_cycle + 1) != N_PIX) begin
            $display("ERROR: %0d transfers occupied %0d cycles (expected no bubbles)",
                     N_PIX, last_cycle-first_cycle+1);
            errors = errors + 1;
        end else begin
            $display("PASS: %0d pixels transferred in %0d consecutive read clocks",
                     N_PIX, last_cycle-first_cycle+1);
        end

        // Reset and repeat with deterministic backpressure.  The stream must
        // pause without changing the offered pixel and resume in exact order.
        repeat (3) @(posedge clkr);
        rst = 1'b1;
        repeat (4) @(posedge clkw);
        rst = 1'b0;
        stall_mode = 1'b1;
        write_words();
        repeat (6) @(posedge clkr);

        while (got < N_PIX) begin
            @(negedge clkr);
            // Three-cycle stall every 17 reader clocks, otherwise ready.
            if ((read_cycle % 17) >= 7 && (read_cycle % 17) <= 9)
                re = 1'b0;
            else
                re = 1'b1;
        end
        @(negedge clkr); re = 1'b0;
        repeat (3) @(posedge clkr);

        if (errors == 0) begin
            $display("SFIFO_UNPACK_TB PASS: continuous and stalled transfers are correct");
            $finish;
        end else begin
            $fatal(1, "SFIFO_UNPACK_TB FAIL: %0d errors", errors);
        end
    end

    initial begin
        #500000;
        $fatal(1, "SFIFO_UNPACK_TB TIMEOUT: got %0d/%0d pixels", got, N_PIX);
    end
endmodule
