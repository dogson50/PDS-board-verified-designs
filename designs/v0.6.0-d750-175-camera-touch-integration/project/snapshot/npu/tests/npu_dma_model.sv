`timescale 1ns/1ps
// Behavioral DDR backend for the NPU-only regression.
// It implements the exact NW/NR handshake exposed by npu_shared_dma and
// deliberately avoids the legacy B044 DMA4DDR fixture whose ports drifted.
module npu_dma_model #(
    parameter integer MEM_BYTES = 1 << 20
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        inject_read_error,
    input  wire        inject_write_error,
    input  wire        nw_req_i,
    output wire        nw_grant_o,
    input  wire [31:0] nw_addr_i,
    input  wire [15:0] nw_beats_i,
    input  wire [255:0] nw_data_i,
    input  wire [31:0] nw_strb_i,
    output wire        nw_take_o,
    output wire        nw_done_o,
    output wire        nw_error_o,
    output wire        nw_pending_b_o,
    input  wire        nr_req_i,
    output wire        nr_grant_o,
    input  wire [31:0] nr_addr_i,
    input  wire [15:0] nr_beats_i,
    output reg [255:0] nr_data_o,
    output wire        nr_valid_o,
    output wire        nr_done_o,
    output wire        nr_error_o
);
    reg [7:0] mem [0:MEM_BYTES-1];
    reg nw_active, nr_active;
    reg [31:0] nw_base, nr_base;
    reg [15:0] nw_beats, nr_beats, nw_index, nr_index;
    integer k;

    assign nw_grant_o = nw_req_i && !nw_active && !nr_active;
    assign nr_grant_o = nr_req_i && !nw_active && !nr_active;
    assign nw_take_o = nw_active;
    assign nw_done_o = nw_active && (nw_index + 16'd1 >= nw_beats);
    assign nw_error_o = nw_active && inject_write_error;
    assign nw_pending_b_o = 1'b0;
    assign nr_valid_o = nr_active;
    assign nr_done_o = nr_active && (nr_index + 16'd1 >= nr_beats);
    assign nr_error_o = nr_active && inject_read_error;

    always @* begin
        nr_data_o = 256'd0;
        for (k = 0; k < 32; k = k + 1)
            nr_data_o[k*8 +: 8] = mem[(nr_base + nr_index*32 + k) % MEM_BYTES];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            nw_active <= 1'b0;
            nr_active <= 1'b0;
            nw_base <= 0;
            nr_base <= 0;
            nw_beats <= 0;
            nr_beats <= 0;
            nw_index <= 0;
            nr_index <= 0;
        end else begin
            if (!nw_active && !nr_active) begin
                if (nw_req_i) begin
                    nw_active <= 1'b1;
                    nw_base <= nw_addr_i;
                    nw_beats <= (nw_beats_i == 0) ? 16'd1 : nw_beats_i;
                    nw_index <= 0;
                end else if (nr_req_i) begin
                    nr_active <= 1'b1;
                    nr_base <= nr_addr_i;
                    nr_beats <= (nr_beats_i == 0) ? 16'd1 : nr_beats_i;
                    nr_index <= 0;
                end
            end else if (nw_active) begin
                if (nw_take_o) begin
                    for (k = 0; k < 32; k = k + 1)
                        if (nw_strb_i[k])
                            mem[(nw_base + nw_index*32 + k) % MEM_BYTES] <= nw_data_i[k*8 +: 8];
                    if (nw_done_o) nw_active <= 1'b0;
                    else nw_index <= nw_index + 16'd1;
                end
            end else if (nr_active) begin
                if (nr_done_o) nr_active <= 1'b0;
                else nr_index <= nr_index + 16'd1;
            end
        end
    end
endmodule
