`timescale 1ns/1ps
module soc_rdtime_cdc #(
    parameter integer WIDTH = 64
) (
    input wire source_clk_i,
    input wire source_rst_i,
    input wire [WIDTH-1:0] source_time_i,
    input wire cpu_clk_i,
    input wire cpu_rst_i,
    output wire [WIDTH-1:0] rdtime_o
);
    // Register Gray code before crossing: source_time_i advances by one per
    // source edge. The fabric timer and its interrupt comparison stay local.
    (* syn_preserve=1 *) reg [WIDTH-1:0] source_gray_q;
    always @(posedge source_clk_i) begin
        if (source_rst_i) source_gray_q <= 0;
        else source_gray_q <= source_time_i ^ (source_time_i >> 1);
    end

    (* PAP_ASYNC_REG=1, syn_preserve=1 *) reg [WIDTH-1:0] time_meta_q;
    (* PAP_ASYNC_REG=1, syn_preserve=1 *) reg [WIDTH-1:0] time_sync_q;
    always @(posedge cpu_clk_i) begin
        if (cpu_rst_i) begin
            time_meta_q <= 0;
            time_sync_q <= 0;
        end else begin
            time_meta_q <= source_gray_q;
            time_sync_q <= time_meta_q;
        end
    end

    generate for (genvar b=0; b<WIDTH; b=b+1) begin : decode
        assign rdtime_o[b] = ^time_sync_q[WIDTH-1:b];
    end endgenerate
endmodule
