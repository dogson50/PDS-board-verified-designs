`timescale 1ns/1ps
module bbl_spad_lane64_tdp #(
    parameter integer DEPTH = 256,
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 a_en_i,
    input  wire [7:0]           a_we_i,
    input  wire [ADDR_W-1:0]    a_addr_i,
    input  wire [63:0]          a_wdata_i,
    output reg  [63:0]          a_rdata_o,
    input  wire                 b_en_i,
    input  wire [7:0]           b_we_i,
    input  wire [ADDR_W-1:0]    b_addr_i,
    input  wire [63:0]          b_wdata_i,
    output reg  [63:0]          b_rdata_o
);
    (* ram_style = "block" *) reg [63:0] mem [0:DEPTH-1];
    integer ba,bb;

    // Symmetric-width true-dual-port RAM template. Each port has synchronous
    // read and byte write enables; no reset touches the memory or read data.
    always @(posedge clk) begin
        if (a_en_i) begin
            a_rdata_o <= mem[a_addr_i];
            for (ba=0; ba<8; ba=ba+1)
                if (a_we_i[ba]) mem[a_addr_i][ba*8 +: 8] <= a_wdata_i[ba*8 +: 8];
        end
    end
    always @(posedge clk) begin
        if (b_en_i) begin
            b_rdata_o <= mem[b_addr_i];
            for (bb=0; bb<8; bb=bb+1)
                if (b_we_i[bb]) mem[b_addr_i][bb*8 +: 8] <= b_wdata_i[bb*8 +: 8];
        end
    end
endmodule

// Private S2 lowered-A slot.  IM2COL and GEMM never access the same slot at
// the same time, so a single-port byte-write BRAM is sufficient.  Requests
// are registered before the synchronous RAM read and responses are registered
// once more afterwards, matching bbl_banked_scratchpad's two-cycle latency.
module bbl_shadow_slot_128 #(
    parameter integer DEPTH = 256,
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 wr_valid_i,
    input  wire [ADDR_W-1:0]    wr_row_i,
    input  wire [127:0]         wr_data_i,
    input  wire [15:0]          wr_strb_i,
    input  wire                 rd_valid_i,
    input  wire [ADDR_W-1:0]    rd_row_i,
    output reg                  rsp_valid_o,
    output reg  [127:0]         rsp_data_o
);
    (* ram_style = "block" *) reg [127:0] mem [0:DEPTH-1];
    reg                 rd_req_valid_r;
    reg [ADDR_W-1:0]    rd_req_row_r;
    reg                 mem_rsp_valid_r;
    reg [127:0]         mem_rsp_data_r;
    integer byte_i;

    // One physical port per private slot.  No reset touches the memory or its
    // synchronous read register, preserving block-RAM inference.
    always @(posedge clk) begin
        if (wr_valid_i) begin
            for (byte_i=0; byte_i<16; byte_i=byte_i+1)
                if (wr_strb_i[byte_i])
                    mem[wr_row_i][byte_i*8 +: 8] <= wr_data_i[byte_i*8 +: 8];
        end else if (rd_req_valid_r) begin
            mem_rsp_data_r <= mem[rd_req_row_r];
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_req_valid_r <= 1'b0;
            rd_req_row_r <= {ADDR_W{1'b0}};
            mem_rsp_valid_r <= 1'b0;
            rsp_valid_o <= 1'b0;
            rsp_data_o <= 128'b0;
        end else begin
            rd_req_valid_r <= rd_valid_i;
            // S112: row payload is don't-care when valid is low, so sampling it
            // unconditionally avoids a long request-valid clock-enable path.
            rd_req_row_r <= rd_row_i;
            mem_rsp_valid_r <= rd_req_valid_r && !wr_valid_i;
            rsp_valid_o <= mem_rsp_valid_r;
            if (mem_rsp_valid_r) rsp_data_o <= mem_rsp_data_r;
        end
    end

`ifndef SYNTHESIS
    // A slot is exclusively owned by either the producer or consumer.  The
    // second slot, not a second port, supplies IM2COL/GEMM concurrency.
    always @(posedge clk) begin
        if (rst_n && wr_valid_i &&
            (rd_valid_i || rd_req_valid_r || mem_rsp_valid_r || rsp_valid_o))
            $fatal(1,"S2 shadow slot read/write ownership overlap");
    end
`endif
endmodule