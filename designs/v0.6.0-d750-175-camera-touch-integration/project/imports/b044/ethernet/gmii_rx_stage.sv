// One shared rising-edge byte/control register before CRC and packet RAM.
// Neither ECC nor CRC repair: every input bit/error is preserved for one cycle.
// Original pre-stage FCS monitor remains independently visible as RFCS.
`timescale 1ns/1ps
module gmii_rx_stage (
    input wire clk, rst_n,
    input wire [7:0] data_in,
    input wire valid_in, error_in,
    output reg [7:0] data_out,
    output reg valid_out, error_out
);
    wire stage_rst_n;
    rst_sync #(.STAGES(3)) u_reset (.clk(clk),.rst_n_in(rst_n),.rst_n_out(stage_rst_n));
    always @(posedge clk or negedge stage_rst_n) begin
        if(!stage_rst_n) begin data_out<=0;valid_out<=0;error_out<=0;end
        else begin data_out<=data_in;valid_out<=valid_in;error_out<=error_in;end
    end
endmodule
