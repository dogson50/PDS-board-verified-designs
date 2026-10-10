`timescale 1ns / 1ps
// Standalone legacy UART shifter retained for the PC-video UART formatter.
module diag_uart_tx #(parameter integer CLK_HZ = 27000000, BAUD = 115200) (
    input wire clk, rst_n, start,
    input wire [7:0] data,
    output reg busy,
    output wire tx
);
    localparam integer DIVISOR = (CLK_HZ + BAUD/2) / BAUD;
    localparam integer CW = $clog2(DIVISOR + 1);
    reg [CW-1:0] timer;
    reg [9:0] shifter;
    reg [3:0] bits_left;
    assign tx = busy ? shifter[0] : 1'b1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin busy <= 0; timer <= 0; shifter <= 10'h3ff; bits_left <= 0; end
        else if (!busy) begin
            if (start) begin
                shifter <= {1'b1, data, 1'b0}; busy <= 1;
                timer <= DIVISOR-1; bits_left <= 10;
            end
        end else if (timer != 0) timer <= timer - 1'b1;
        else begin
            shifter <= {1'b1, shifter[9:1]}; timer <= DIVISOR-1;
            bits_left <= bits_left - 1'b1;
            if (bits_left == 1) busy <= 0;
        end
    end
endmodule
