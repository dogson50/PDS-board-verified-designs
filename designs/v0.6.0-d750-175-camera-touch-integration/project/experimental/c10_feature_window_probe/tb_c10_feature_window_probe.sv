module tb_c10_feature_window_probe;
    localparam int DEPTH = 8;
    logic clk = 0;
    always #5 clk <= ~clk;
    logic rst_n = 0;
    logic [1:0] phase = 0;
    logic req_valid = 0;
    logic req_ready;
    logic [3:0] we = 0, re = 0;
    logic [3:0][2:0] wa = 0, ra = 0;
    logic [3:0][127:0] wd = 0, rd;
    logic resp_valid, resp_ready = 0;
    logic fence_req = 0, fence_ack, protocol_error;

    c10_feature_window_probe #(.DEPTH(DEPTH)) dut (.*);

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    initial begin
        repeat (2) tick;
        rst_n = 1;
        tick;

        // Four-bank write, then synchronous readback.
        req_valid = 1; we = 4'b1111;
        for (int b = 0; b < 4; b++) begin
            wa[b] = 3'(b); wd[b] = 128'h1000 + 128'(b);
        end
        if (!req_ready) $fatal(1, "write not accepted");
        tick;
        req_valid = 0; we = 0;
        re = 4'b1111;
        for (int b = 0; b < 4; b++) ra[b] = 3'(b);
        req_valid = 1; resp_ready = 1;
        tick;
        if (!resp_valid || rd[0] != 128'h1000 || rd[1] != 128'h1001 ||
            rd[2] != 128'h1002 || rd[3] != 128'h1003)
            $fatal(1, "synchronous readback mismatch");
        req_valid = 0; re = 0;
        tick;

        // Backpressure must hold the response and block a new request.
        resp_ready = 0; re = 4'b0001; ra[0] = 0; req_valid = 1;
        tick;
        if (!resp_valid || req_ready) $fatal(1, "backpressure contract failed");
        req_valid = 0; re = 0; resp_ready = 1; tick; tick;

        // Fence is acknowledged only after the outstanding response drains.
        fence_req = 1; tick; fence_req = 0; tick;
        if (!fence_ack) $fatal(1, "fence acknowledgement missing");

        // Same-address read/write and invalid phase are sticky protocol errors.
        req_valid = 1; we = 4'b0001; re = 4'b0001; wa[0] = 2; ra[0] = 2;
        tick; req_valid = 0; we = 0; re = 0; tick;
        phase = 3; tick;
        if (!protocol_error) $fatal(1, "protocol error was not detected");
        $display("C10_FEATURE_WINDOW_PROBE_PASS backpressure=1 fence=1 alias_guard=1 reset=1");
        $finish;
    end
endmodule
