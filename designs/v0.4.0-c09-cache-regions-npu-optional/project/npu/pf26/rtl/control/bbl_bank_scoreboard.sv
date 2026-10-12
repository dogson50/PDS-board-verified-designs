`timescale 1ns/1ps
module bbl_bank_scoreboard #(
    parameter integer BANKS = 8,
    parameter integer BANK_W = (BANKS <= 2) ? 1 : $clog2(BANKS),
    parameter integer MAX_READERS = 8,
    parameter integer RD_CNT_W = $clog2(MAX_READERS+1)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 query_valid_i,
    input  wire [BANK_W-1:0]    query_src0_bank_i,
    input  wire [BANK_W-1:0]    query_src1_bank_i,
    input  wire [BANK_W-1:0]    query_dst_bank_i,
    output wire                 query_hazard_o,

    input  wire                 alloc_valid_i,
    input  wire [BANK_W-1:0]    alloc_src0_bank_i,
    input  wire [BANK_W-1:0]    alloc_src1_bank_i,
    input  wire [BANK_W-1:0]    alloc_dst_bank_i,

    input  wire                 complete_valid_i,
    input  wire [BANK_W-1:0]    complete_src0_bank_i,
    input  wire [BANK_W-1:0]    complete_src1_bank_i,
    input  wire [BANK_W-1:0]    complete_dst_bank_i,

    output wire [BANKS-1:0]     rd_busy_mask_o,
    output wire [BANKS-1:0]     wr_busy_mask_o
);
    reg [RD_CNT_W-1:0] rd_count_r [0:BANKS-1];
    reg [BANKS-1:0] wr_busy_r;
    integer i;

    wire src0_wr_hazard_w = wr_busy_r[query_src0_bank_i];
    wire src1_wr_hazard_w = wr_busy_r[query_src1_bank_i];
    wire dst_wr_hazard_w  = wr_busy_r[query_dst_bank_i];
    wire dst_rd_hazard_w  = (rd_count_r[query_dst_bank_i] != {RD_CNT_W{1'b0}});

    assign query_hazard_o = query_valid_i &&
                            (src0_wr_hazard_w || src1_wr_hazard_w ||
                             dst_wr_hazard_w || dst_rd_hazard_w);
    assign wr_busy_mask_o = wr_busy_r;

    generate
        genvar g;
        for (g=0; g<BANKS; g=g+1) begin : G_RD_MASK
            assign rd_busy_mask_o[g] = (rd_count_r[g] != {RD_CNT_W{1'b0}});
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_busy_r <= {BANKS{1'b0}};
            for (i=0; i<BANKS; i=i+1) rd_count_r[i] <= {RD_CNT_W{1'b0}};
        end else begin
            for (i=0; i<BANKS; i=i+1) begin
                rd_count_r[i] <= rd_count_r[i]
                    + ((alloc_valid_i && alloc_src0_bank_i == i[BANK_W-1:0]) ? 1'b1 : 1'b0)
                    + ((alloc_valid_i && alloc_src1_bank_i == i[BANK_W-1:0]) ? 1'b1 : 1'b0)
                    - ((complete_valid_i && complete_src0_bank_i == i[BANK_W-1:0]) ? 1'b1 : 1'b0)
                    - ((complete_valid_i && complete_src1_bank_i == i[BANK_W-1:0]) ? 1'b1 : 1'b0);

                // A same-cycle allocation wins over an old completion.
                if (alloc_valid_i && alloc_dst_bank_i == i[BANK_W-1:0])
                    wr_busy_r[i] <= 1'b1;
                else if (complete_valid_i && complete_dst_bank_i == i[BANK_W-1:0])
                    wr_busy_r[i] <= 1'b0;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) if (rst_n) begin
        if (alloc_valid_i &&
            ((alloc_src0_bank_i == alloc_dst_bank_i) ||
             (alloc_src1_bank_i == alloc_dst_bank_i)))
            $display("BBL_SCOREBOARD warning: in-place bank allocation is unsupported");
        for (i=0; i<BANKS; i=i+1) begin
            if (complete_valid_i &&
                ((complete_src0_bank_i == i[BANK_W-1:0]) ||
                 (complete_src1_bank_i == i[BANK_W-1:0])) &&
                rd_count_r[i] == 0)
                $display("BBL_SCOREBOARD error: read-count underflow bank=%0d", i);
        end
    end
`endif
endmodule
