// SPDX-License-Identifier: BSD-3-Clause
// Ready/valid wrapper around the project Gray-pointer FIFO.
// The source FIFO's registered read strobe is absorbed into two elastic slots,
// retaining payload/valid under backpressure and permitting one beat per clock.
module p125_ddr_cdc_channel #(
    parameter WIDTH = 32,
    parameter FIFO_ADDR_WIDTH = 3
) (
    input wire wr_clk_i,
    input wire wr_rst_n_i,
    input wire wr_valid_i,
    output wire wr_ready_o,
    input wire [WIDTH-1:0] wr_payload_i,
    input wire rd_clk_i,
    input wire rd_rst_n_i,
    output wire rd_valid_o,
    input wire rd_ready_i,
    output wire [WIDTH-1:0] rd_payload_o,
    output wire rd_empty_o
);
    wire fifo_full, fifo_empty, fifo_overflow;
    wire [WIDTH-1:0] fifo_data;
    wire fifo_valid;
    wire fifo_read;
    reg [WIDTH-1:0] payload_q, next_payload_q;
    reg [1:0] count_q;
    reg read_pending_q;
    wire rd_pop = rd_valid_o && rd_ready_i;
    wire [2:0] reserved = {1'b0, count_q} + read_pending_q;

    assign wr_ready_o = wr_rst_n_i && !fifo_full;
    // count_q is asynchronously zero for the complete reset interval.
    assign rd_valid_o = (count_q != 0);
    assign rd_payload_o = payload_q;
    // A launched synchronous read reserves one slot until fifo_valid arrives.
    // Consuming an existing output on this edge frees a slot for a new read.
    assign fifo_read = rd_rst_n_i && !fifo_empty && ((reserved < 3'd2) || rd_pop);
    assign rd_empty_o = rd_rst_n_i && fifo_empty && (count_q == 0) &&
                        !read_pending_q && !fifo_valid;

    async_fifo_gray #(.DATA_WIDTH(WIDTH), .ADDR_WIDTH(FIFO_ADDR_WIDTH)) u_fifo (
        .wr_clk(wr_clk_i), .wr_rst_n(wr_rst_n_i),
        .wr_en(wr_valid_i && wr_ready_o), .wr_data(wr_payload_i),
        .wr_full(fifo_full), .wr_overflow(fifo_overflow),
        .rd_clk(rd_clk_i), .rd_rst_n(rd_rst_n_i), .rd_en(fifo_read),
        .rd_data(fifo_data), .rd_valid(fifo_valid), .rd_empty(fifo_empty)
    );

    always @(posedge rd_clk_i or negedge rd_rst_n_i) begin
        if (!rd_rst_n_i) begin
            count_q <= 2'd0;
            read_pending_q <= 1'b0;
            payload_q <= {WIDTH{1'b0}};
            next_payload_q <= {WIDTH{1'b0}};
        end else begin
            read_pending_q <= fifo_read;
            // Keep the offered AXI payload in a dedicated output register.
            // A second register holds the next beat. No payload selection mux
            // sits between this clock boundary and the fabric/CPU consumer.
            if (rd_pop) begin
                if (count_q == 2) begin
                    payload_q <= next_payload_q;
                    if (fifo_valid) next_payload_q <= fifo_data;
                end else if (fifo_valid) payload_q <= fifo_data;
            end else if (fifo_valid) begin
                if (count_q == 0) payload_q <= fifo_data;
                else next_payload_q <= fifo_data;
            end
            case ({fifo_valid, rd_pop})
            2'b10: count_q <= count_q + 2'd1;
            2'b01: count_q <= count_q - 2'd1;
            default: ;
            endcase
        end
    end
`ifndef SYNTHESIS
    always @(negedge rd_clk_i)begin
        if(!rd_rst_n_i && count_q!==2'd0)$fatal(1,"P06_CHANNEL_RESET_EMPTY");
        if(rd_valid_o !== (rd_rst_n_i && count_q!=0))$fatal(1,"P06_CHANNEL_VALID_EDGE");
    end
`endif
endmodule
