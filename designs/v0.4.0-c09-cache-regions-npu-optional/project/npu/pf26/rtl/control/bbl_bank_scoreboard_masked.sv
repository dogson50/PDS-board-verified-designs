`timescale 1ns/1ps
// Physical-bank dependency tracker for decoupled Load/Compute/Post/Store engines.
// One descriptor may be allocated and one architectural completion accepted per
// cycle.  A compute engine may additionally retire only its source-read ownership
// before result drain completes; destination-write ownership remains live until
// architectural completion.
module bbl_bank_scoreboard_masked #(
    parameter integer BANKS = 8,
    parameter integer MAX_READERS = 8,
    parameter integer RD_CNT_W = (MAX_READERS <= 1) ? 1 : $clog2(MAX_READERS+1)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 query_valid_i,
    input  wire [BANKS-1:0]     query_rd_mask_i,
    input  wire [BANKS-1:0]     query_wr_mask_i,
    output wire                 query_hazard_o,

    input  wire                 alloc_valid_i,
    input  wire [BANKS-1:0]     alloc_rd_mask_i,
    input  wire [BANKS-1:0]     alloc_wr_mask_i,

    input  wire                 complete_valid_i,
    input  wire [BANKS-1:0]     complete_rd_mask_i,
    input  wire [BANKS-1:0]     complete_wr_mask_i,

    // Early retirement is read-only.  It is used after GEMM snapshot, when A/B
    // will never be read again but the P4 shadow result still has to drain.
    input  wire                 early_rd_complete_valid_i,
    input  wire [BANKS-1:0]     early_rd_complete_mask_i,

    output wire [BANKS-1:0]     rd_busy_mask_o,
    output wire [BANKS-1:0]     wr_busy_mask_o
);
    reg [RD_CNT_W-1:0] rd_count_r [0:BANKS-1];
    reg [BANKS-1:0] wr_busy_r;
    wire [BANKS-1:0] rd_busy_w;
    integer i;

    generate
        genvar g;
        for (g=0; g<BANKS; g=g+1) begin : G_RD_BUSY
            assign rd_busy_w[g] = (rd_count_r[g] != {RD_CNT_W{1'b0}});
        end
    endgenerate

    assign rd_busy_mask_o = rd_busy_w;
    assign wr_busy_mask_o = wr_busy_r;
    assign query_hazard_o = query_valid_i &&
                            (|(query_rd_mask_i & wr_busy_r) ||
                             |(query_wr_mask_i & (wr_busy_r | rd_busy_w)));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_busy_r <= {BANKS{1'b0}};
            for (i=0; i<BANKS; i=i+1)
                rd_count_r[i] <= {RD_CNT_W{1'b0}};
        end else begin
            for (i=0; i<BANKS; i=i+1) begin
                // Up to one allocation, one ordinary completion and one early
                // read retirement can touch a reader count in the same cycle.
                case ({alloc_valid_i && alloc_rd_mask_i[i],
                       complete_valid_i && complete_rd_mask_i[i],
                       early_rd_complete_valid_i && early_rd_complete_mask_i[i]})
                    3'b100: rd_count_r[i] <= rd_count_r[i] + 1'b1;
                    3'b010,
                    3'b001,
                    3'b111: rd_count_r[i] <= rd_count_r[i] - 1'b1;
                    3'b011: rd_count_r[i] <= rd_count_r[i] - 2'd2;
                    default: rd_count_r[i] <= rd_count_r[i];
                endcase

                // Allocation winning a same-cycle completion is required for
                // back-to-back writers to the same physical bank.
                if (alloc_valid_i && alloc_wr_mask_i[i])
                    wr_busy_r[i] <= 1'b1;
                else if (complete_valid_i && complete_wr_mask_i[i])
                    wr_busy_r[i] <= 1'b0;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) if (rst_n) begin
        // A validated in-place POST ADD32 intentionally owns read and write
        // reservations for the same bank. Opcode legality is checked by the
        // core validator; this generic dependency counter cannot distinguish
        // that legal case from an illegal descriptor, so do not flag overlap.
        for (i=0; i<BANKS; i=i+1) begin
            if (((complete_valid_i && complete_rd_mask_i[i]) &&
                 (early_rd_complete_valid_i && early_rd_complete_mask_i[i]) &&
                 (rd_count_r[i] < 2)) ||
                (((complete_valid_i && complete_rd_mask_i[i]) ^
                  (early_rd_complete_valid_i && early_rd_complete_mask_i[i])) &&
                 (rd_count_r[i] == 0)))
                $display("BBL_R2_SCOREBOARD error: read-count underflow bank=%0d", i);
            if (alloc_valid_i && alloc_rd_mask_i[i] &&
                rd_count_r[i] == MAX_READERS[RD_CNT_W-1:0] &&
                !(complete_valid_i && complete_rd_mask_i[i]) &&
                !(early_rd_complete_valid_i && early_rd_complete_mask_i[i]))
                $display("BBL_R2_SCOREBOARD error: read-count overflow bank=%0d", i);
        end
    end
`endif
endmodule
