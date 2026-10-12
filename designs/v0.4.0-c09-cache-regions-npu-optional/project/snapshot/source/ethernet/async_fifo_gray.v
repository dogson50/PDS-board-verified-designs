`timescale 1ns / 1ps

// Dual-clock Gray-pointer FIFO used to cross sampled camera pixels into the
// 125 MHz Ethernet clock domain. DATA_WIDTH=17 carries {sof,rgb565}.
module async_fifo_gray #(
    parameter DATA_WIDTH = 17,
    parameter ADDR_WIDTH = 12
)(
    input                       wr_clk,
    input                       wr_rst_n,
    input                       wr_en,
    input      [DATA_WIDTH-1:0] wr_data,
    output                      wr_full,
    output reg                  wr_overflow,

    input                       rd_clk,
    input                       rd_rst_n,
    input                       rd_en,
    output reg [DATA_WIDTH-1:0] rd_data /* synthesis syn_preserve=1 */,
    output reg                  rd_valid,
    output                      rd_empty
);
    localparam PTR_WIDTH = ADDR_WIDTH + 1;
    localparam DEPTH = (1 << ADDR_WIDTH);

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    reg [PTR_WIDTH-1:0] wr_bin;
    reg [PTR_WIDTH-1:0] wr_gray;
    reg [PTR_WIDTH-1:0] rd_bin;
    wire [DATA_WIDTH-1:0] rd_payload /* synthesis syn_keep=1 */;
    assign rd_payload=mem[rd_bin[ADDR_WIDTH-1:0]];
    reg [PTR_WIDTH-1:0] rd_gray;

    (* PAP_ASYNC_REG = 1 *) reg [PTR_WIDTH-1:0] rd_gray_wr_sync1;
    (* PAP_ASYNC_REG = 1 *) reg [PTR_WIDTH-1:0] rd_gray_wr_sync2;
    (* PAP_ASYNC_REG = 1 *) reg [PTR_WIDTH-1:0] wr_gray_rd_sync1;
    (* PAP_ASYNC_REG = 1 *) reg [PTR_WIDTH-1:0] wr_gray_rd_sync2;

    wire [PTR_WIDTH-1:0] wr_bin_next  = wr_bin + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
    wire [PTR_WIDTH-1:0] wr_gray_next = (wr_bin_next >> 1) ^ wr_bin_next;
    wire [PTR_WIDTH-1:0] rd_bin_next  = rd_bin + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
    wire [PTR_WIDTH-1:0] rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;

    // Current-pointer full/empty tests. Full uses the standard two-MSB
    // inversion needed by a Gray-coded circular pointer.
    assign wr_full = (wr_gray == {
        ~rd_gray_wr_sync2[PTR_WIDTH-1:PTR_WIDTH-2],
         rd_gray_wr_sync2[PTR_WIDTH-3:0]
    });
    assign rd_empty = (rd_gray == wr_gray_rd_sync2);

    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            rd_gray_wr_sync1 <= {PTR_WIDTH{1'b0}};
            rd_gray_wr_sync2 <= {PTR_WIDTH{1'b0}};
        end else begin
            rd_gray_wr_sync1 <= rd_gray;
            rd_gray_wr_sync2 <= rd_gray_wr_sync1;
        end
    end

    always @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            wr_gray_rd_sync1 <= {PTR_WIDTH{1'b0}};
            wr_gray_rd_sync2 <= {PTR_WIDTH{1'b0}};
        end else begin
            wr_gray_rd_sync1 <= wr_gray;
            wr_gray_rd_sync2 <= wr_gray_rd_sync1;
        end
    end

    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin      <= {PTR_WIDTH{1'b0}};
            wr_gray     <= {PTR_WIDTH{1'b0}};
            wr_overflow <= 1'b0;
        end else begin
            wr_overflow <= 1'b0;
            if (wr_en) begin
                if (!wr_full) begin
                    mem[wr_bin[ADDR_WIDTH-1:0]] <= wr_data;
                    wr_bin  <= wr_bin_next;
                    wr_gray <= wr_gray_next;
                end else begin
                    wr_overflow <= 1'b1;
                end
            end
        end
    end

    always @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin   <= {PTR_WIDTH{1'b0}};
            rd_gray  <= {PTR_WIDTH{1'b0}};
            rd_data  <= {DATA_WIDTH{1'b0}};
            rd_valid <= 1'b0;
        end else begin
            rd_valid <= 1'b0;
            if (rd_en && !rd_empty) begin
                rd_data  <= rd_payload;
                rd_bin   <= rd_bin_next;
                rd_gray  <= rd_gray_next;
                rd_valid <= 1'b1;
            end
        end
    end
endmodule
