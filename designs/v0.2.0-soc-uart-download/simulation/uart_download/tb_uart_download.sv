`timescale 1ns/1ps

// Protocol-level regression for the current 64 KiB Boot SRAM configuration.
// It also checks that a normal byte is visible to the application path before
// and after a loader session, while the BREAK/PING session is being consumed.
module tb_uart_download;
    localparam integer CLOCK_HZ = 125000000;
    localparam integer BAUD = 921600;
    localparam integer DIVISOR = CLOCK_HZ / BAUD;
    reg clk = 0, resetn = 0, rx = 1;
    always #4 clk = ~clk;

    wire rx_valid, rx_error, break_pulse;
    wire [7:0] rx_data;
    wire remote_request, suppress_app;
    wire loader_tx_valid, loader_tx_ready;
    wire [7:0] loader_tx_data;
    wire app_tx_ready, uart_tx;
    reg [7:0] app_tx_data = 8'h00;
    reg app_tx_valid = 1'b0;
    wire loader_active, cpu_run;
    wire loader_en;
    wire loader_ready = 1'b1;
    wire loader_error = 1'b0;
    wire [3:0] loader_we;
    wire [13:0] loader_addr;
    wire [31:0] loader_wdata;
    wire [31:0] bytes_written;
    wire [7:0] loader_status;
    reg [31:0] mem [0:16383];
    integer i, bit_i, errors = 0;
    reg [31:0] crc;
    reg app_seen = 0;
    reg [7:0] app_last = 0;
    reg [7:0] last_response = 0;

    function [31:0] crc32_byte;
        input [31:0] crc_i; input [7:0] data_i;
        integer k; reg [31:0] c;
        begin
            c = crc_i ^ data_i;
            for (k=0; k<8; k=k+1)
                c = c[0] ? ((c >> 1) ^ 32'hedb8_8320) : (c >> 1);
            crc32_byte = c;
        end
    endfunction

    task automatic send_uart_byte(input [7:0] value);
        begin
            rx = 1'b0; repeat (DIVISOR) @(posedge clk);
            for (bit_i=0; bit_i<8; bit_i=bit_i+1) begin
                rx = value[bit_i]; repeat (DIVISOR) @(posedge clk);
            end
            rx = 1'b1; repeat (DIVISOR) @(posedge clk);
        end
    endtask

    task automatic send_crc_byte(input [7:0] value);
        begin send_uart_byte(value); crc = crc32_byte(crc, value); end
    endtask

    task automatic begin_frame(input [7:0] cmd, input [31:0] addr,
                               input [31:0] length);
        begin
            send_uart_byte(8'h55); send_uart_byte(8'haa);
            send_uart_byte(8'h5a); send_uart_byte(8'ha5);
            crc = 32'hffff_ffff; send_crc_byte(cmd);
            send_crc_byte(addr[7:0]); send_crc_byte(addr[15:8]);
            send_crc_byte(addr[23:16]); send_crc_byte(addr[31:24]);
            send_crc_byte(length[7:0]); send_crc_byte(length[15:8]);
            send_crc_byte(length[23:16]); send_crc_byte(length[31:24]);
        end
    endtask

    task automatic finish_crc(input bit bad);
        reg [31:0] final_crc;
        begin
            final_crc = ~crc; if (bad) final_crc = final_crc ^ 32'h1;
            send_uart_byte(final_crc[7:0]); send_uart_byte(final_crc[15:8]);
            send_uart_byte(final_crc[23:16]); send_uart_byte(final_crc[31:24]);
            repeat (200) @(posedge clk);
        end
    endtask

    task automatic send_ping;
        begin
            send_uart_byte(8'h55); send_uart_byte(8'haa);
            send_uart_byte(8'h5a); send_uart_byte(8'ha5);
            send_uart_byte(8'h04);
            send_uart_byte(0); send_uart_byte(0); send_uart_byte(0); send_uart_byte(0);
            send_uart_byte(0); send_uart_byte(0); send_uart_byte(0); send_uart_byte(0);
            send_uart_byte(8'ha2); send_uart_byte(8'h45);
            send_uart_byte(8'he5); send_uart_byte(8'hbb);
        end
    endtask

    task automatic send_app_tx_byte(input [7:0] value);
        integer tx_bit;
        begin
            // The application side must be able to submit a byte before and
            // after a loader session.  Decode the resulting 8N1 waveform to
            // verify that the shared TX PHY actually emitted the byte.
            repeat (DIVISOR*2) @(posedge clk);
            app_tx_data = value; app_tx_valid = 1'b1;
            while (!app_tx_ready) @(posedge clk);
            @(posedge clk); app_tx_valid = 1'b0;
            @(negedge uart_tx);
            repeat (DIVISOR + DIVISOR/2) @(posedge clk);
            for (tx_bit = 0; tx_bit < 8; tx_bit = tx_bit + 1) begin
                if (uart_tx !== value[tx_bit]) begin
                    $display("UART_DOWNLOAD_FAIL: normal TX bit %0d mismatch", tx_bit); $finish;
                end
                repeat (DIVISOR) @(posedge clk);
            end
            if (uart_tx !== 1'b1) begin
                $display("UART_DOWNLOAD_FAIL: normal TX stop bit mismatch"); $finish;
            end
            repeat (DIVISOR) @(posedge clk);
        end
    endtask

    soc_uart_rx_phy #(.CLOCK_HZ(CLOCK_HZ), .BAUD_RATE(BAUD)) u_rx (
        .clk(clk), .resetn(resetn), .rx_i(rx), .valid_o(rx_valid),
        .data_o(rx_data), .framing_error_o(rx_error), .break_o(break_pulse)
    );
    soc_uart_remote_entry #(
        .INTERBYTE_TIMEOUT_CYCLES(CLOCK_HZ/100), .ARM_TIMEOUT_CYCLES(CLOCK_HZ/10)
    ) u_entry (
        .clk(clk), .resetn(resetn), .enable_i(!loader_active), .break_i(break_pulse),
        .rx_valid_i(rx_valid), .rx_data_i(rx_data), .rx_error_i(rx_error),
        .request_o(remote_request), .suppress_app_rx_o(suppress_app)
    );
    soc_uart_loader #(.FRAME_TIMEOUT_CYCLES(CLOCK_HZ/10), .LOCAL_ADDR_WIDTH(16),
                      .LOCAL_LIMIT_ADDR(32'h0001_0000)) u_loader (
        .clk(clk), .resetn(resetn), .boot_hold_i(1'b0),
        .entry_request_i(remote_request), .entry_ack_i(remote_request),
        .cpu_bus_idle_i(1'b1), .rx_valid_i(rx_valid), .rx_data_i(rx_data),
        .rx_error_i(rx_error), .tx_valid_o(loader_tx_valid), .tx_data_o(loader_tx_data),
        .tx_ready_i(loader_tx_ready), .loader_ready_i(loader_ready),
        .loader_error_i(loader_error),
        .loader_en_o(loader_en), .loader_we_o(loader_we),
        .loader_addr_o(loader_addr), .loader_wdata_o(loader_wdata),
        .cpu_run_o(cpu_run), .loader_active_o(loader_active),
        .bytes_written_o(bytes_written), .last_status_o(loader_status)
    );
    soc_uart_tx_arbiter #(.CLOCK_HZ(CLOCK_HZ), .BAUD_RATE(BAUD)) u_tx_arb (
        .clk(clk), .resetn(resetn), .loader_owns_i(loader_active && !cpu_run),
        .loader_valid_i(loader_tx_valid), .loader_data_i(loader_tx_data),
        .loader_ready_o(loader_tx_ready), .cpu_valid_i(app_tx_valid),
        .cpu_data_i(app_tx_data), .cpu_ready_o(app_tx_ready), .idle_o(), .tx_o(uart_tx)
    );

    always @(posedge clk) begin
        if (loader_en) begin
            if (loader_we[0]) mem[loader_addr][7:0] <= loader_wdata[7:0];
            if (loader_we[1]) mem[loader_addr][15:8] <= loader_wdata[15:8];
            if (loader_we[2]) mem[loader_addr][23:16] <= loader_wdata[23:16];
            if (loader_we[3]) mem[loader_addr][31:24] <= loader_wdata[31:24];
        end
        if (loader_tx_valid && loader_tx_ready) last_response <= loader_tx_data;
        if (rx_valid && !suppress_app && !loader_active) begin
            app_seen <= 1'b1; app_last <= rx_data;
        end
    end

    initial begin
        for (i=0; i<16384; i=i+1) mem[i] = 0;
        repeat (8) @(posedge clk); resetn = 1;
        send_app_tx_byte(8'hA5);
        send_uart_byte(8'h55);
        if (!app_seen || app_last != 8'h55) begin
            $display("UART_DOWNLOAD_FAIL: normal RX was not transparent"); $finish;
        end

        // BREAK opens the remote entry window; only the fixed PING requests it.
        rx = 1'b0; repeat (DIVISOR*12+20) @(posedge clk); rx = 1'b1;
        // Let the RX state machine finish any framing-error byte generated by
        // the trailing edge of BREAK before sending the PING frame.
        repeat (DIVISOR*15) @(posedge clk); send_ping();
        repeat (1000) @(posedge clk);
        if (last_response != 8'h79 || cpu_run !== 1'b0) begin
            $display("UART_DOWNLOAD_FAIL: BREAK+PING entry ack=%02x run=%b", last_response, cpu_run); $finish;
        end

        begin_frame(8'h01, 32'h0000_2000, 4);
        send_crc_byte(8'hef); send_crc_byte(8'hbe);
        send_crc_byte(8'had); send_crc_byte(8'hde); finish_crc(0);
        if (last_response != 8'h79 || mem[14'h0800] !== 32'hdead_beef) begin
            $display("UART_DOWNLOAD_FAIL: WRITE ack=%02x mem=%08x", last_response, mem[14'h0800]); $finish;
        end

        begin_frame(8'h01, 32'h0000_2004, 4);
        send_crc_byte(8'h11); send_crc_byte(8'h22);
        send_crc_byte(8'h33); send_crc_byte(8'h44); finish_crc(1);
        if (last_response != 8'h1f || mem[14'h0801] !== 0) begin
            $display("UART_DOWNLOAD_FAIL: bad CRC modified memory"); $finish;
        end

        begin_frame(8'h01, 32'h0000_fffc, 4);
        send_crc_byte(8'h11); send_crc_byte(8'h22);
        send_crc_byte(8'h33); send_crc_byte(8'h44); finish_crc(0);
        if (last_response != 8'h79 || mem[14'h3fff] !== 32'h44332211) begin
            $display("UART_DOWNLOAD_FAIL: 64KiB boundary write"); $finish;
        end

        begin_frame(8'h02, 0, 0); finish_crc(0);
        if (last_response != 8'h79 || cpu_run !== 1'b1) begin
            $display("UART_DOWNLOAD_FAIL: RUN ack=%02x run=%b", last_response, cpu_run); $finish;
        end
        app_seen = 0; send_uart_byte(8'h55);
        if (!app_seen || app_last != 8'h55) begin
            $display("UART_DOWNLOAD_FAIL: normal RX was not restored"); $finish;
        end
        send_app_tx_byte(8'h3C);
        $display("# UART_DOWNLOAD_PASS: normal RX/TX transparency, BREAK+PING, CRC-safe 64KiB writes, and RUN passed");
        $finish;
    end
    initial begin repeat (2000000) @(posedge clk); $display("UART_DOWNLOAD_FAIL: watchdog"); $finish; end
endmodule
