`timescale 1ns/1ps
// P07 explicit BRAM-friendly 128-bit tile-row memory.
// No reset is applied to the storage; every row is written before post reads.
module post_tile_ram128 #(
    parameter integer DEPTH = 16,
    parameter integer ADDR_W = 4
) (
    input wire clk,
    input wire we_i,
    input wire [ADDR_W-1:0] waddr_i,
    input wire [127:0] wdata_i,
    input wire [ADDR_W-1:0] raddr_i,
    output reg [127:0] rdata_o
);
    (* syn_ramstyle="lut_ram" *) reg [127:0] mem [0:DEPTH-1];
    always @(posedge clk) begin
        if (we_i) mem[waddr_i] <= wdata_i;
        rdata_o <= mem[raddr_i];
    end
endmodule
