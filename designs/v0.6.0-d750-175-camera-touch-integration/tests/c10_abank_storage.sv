// Isolated A-bank contract model for mapping experiments.
// Logical contract copied from p125_graph74_frontend.sv:
// 32 rows x 512 words x 72 bits, eight 9-bit byte lanes per row,
// synchronous one-cycle read, and read-first behavior on same-address R/W.
module c10_abank_bank_block #(
    parameter integer BANK_ROWS = 8
) (
    input  logic clk,
    input  logic wr_valid,
    input  logic [8:0] wr_addr,
    input  logic [BANK_ROWS*8-1:0] wr_be,
    input  logic [BANK_ROWS*72-1:0] wr_data,
    input  logic rd_valid,
    input  logic [8:0] rd_addr,
    output logic [BANK_ROWS*72-1:0] rd_data
);
    (* syn_ramstyle = "block_ram" *) logic [BANK_ROWS*72-1:0] mem [0:511];
    logic [BANK_ROWS*72-1:0] q;
    always_ff @(posedge clk) begin
        if (wr_valid) begin
            for (integer row = 0; row < BANK_ROWS; row = row + 1)
                for (integer lane = 0; lane < 8; lane = lane + 1)
                    if (wr_be[row*8+lane])
                        mem[wr_addr][row*72+lane*9 +: 9] <= wr_data[row*72+lane*9 +: 9];
        end
        if (rd_valid)
            q <= mem[rd_addr];
    end
    assign rd_data = q;
endmodule

module c10_abank_bank_lutram #(
    parameter integer BANK_ROWS = 8
) (
    input  logic clk,
    input  logic wr_valid,
    input  logic [8:0] wr_addr,
    input  logic [BANK_ROWS*8-1:0] wr_be,
    input  logic [BANK_ROWS*72-1:0] wr_data,
    input  logic rd_valid,
    input  logic [8:0] rd_addr,
    output logic [BANK_ROWS*72-1:0] rd_data
);
    (* syn_ramstyle = "lut_ram" *) logic [BANK_ROWS*72-1:0] mem [0:511];
    logic [BANK_ROWS*72-1:0] q;
    always_ff @(posedge clk) begin
        if (wr_valid) begin
            for (integer row = 0; row < BANK_ROWS; row = row + 1)
                for (integer lane = 0; lane < 8; lane = lane + 1)
                    if (wr_be[row*8+lane])
                        mem[wr_addr][row*72+lane*9 +: 9] <= wr_data[row*72+lane*9 +: 9];
        end
        if (rd_valid)
            q <= mem[rd_addr];
    end
    assign rd_data = q;
endmodule

module c10_abank_storage #(
    parameter integer BANKS = 4,
    parameter integer USE_LUTRAM = 0,
    // Optional per-bank mask for a controlled hybrid mapping experiment.
    // Bit n selects LUTRAM for bank n when USE_LUTRAM is zero.
    parameter integer LUTRAM_MASK = 0
) (
    input  logic clk,
    input  logic wr_valid,
    input  logic [8:0] wr_addr,
    input  logic [32*8-1:0] wr_be,
    input  logic [32*72-1:0] wr_data,
    input  logic rd_valid,
    input logic [8:0] rd_addr,
    output logic [32*72-1:0] rd_data
);
    localparam integer BANK_ROWS = 32 / BANKS;
    initial if ((BANKS != 4) && (BANKS != 8)) $error("BANKS must be 4 or 8");
    for (genvar bank = 0; bank < BANKS; bank = bank + 1) begin : g_bank
        wire [BANK_ROWS*8-1:0] bank_be = wr_be[bank*BANK_ROWS*8 +: BANK_ROWS*8];
        wire [BANK_ROWS*72-1:0] bank_data = wr_data[bank*BANK_ROWS*72 +: BANK_ROWS*72];
        wire [BANK_ROWS*72-1:0] bank_q;
        if (USE_LUTRAM || (((LUTRAM_MASK >> bank) & 1) != 0)) begin : g_lutram
            c10_abank_bank_lutram #(.BANK_ROWS(BANK_ROWS)) u_bank(
                .clk, .wr_valid, .wr_addr, .wr_be(bank_be), .wr_data(bank_data),
                .rd_valid, .rd_addr, .rd_data(bank_q));
        end else begin : g_block
            c10_abank_bank_block #(.BANK_ROWS(BANK_ROWS)) u_bank(
                .clk, .wr_valid, .wr_addr, .wr_be(bank_be), .wr_data(bank_data),
                .rd_valid, .rd_addr, .rd_data(bank_q));
        end
        for (genvar row = 0; row < BANK_ROWS; row = row + 1)
            assign rd_data[(bank*BANK_ROWS+row)*72 +: 72] = bank_q[row*72 +: 72];
    end
endmodule
