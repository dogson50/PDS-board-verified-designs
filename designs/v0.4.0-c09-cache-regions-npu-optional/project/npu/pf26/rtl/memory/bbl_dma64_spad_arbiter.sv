`timescale 1ns/1ps
// Fairly shares the scratchpad 64-bit side between the Load writer and Store
// reader.  Compute/Post use the independent 128-bit local side.
//
// R2a adds an elastic registered request boundary before the banked
// scratchpad.  Arbitration and producer-side count/ready logic therefore end
// at this register instead of driving every BRAM bank's address/write-enable
// network combinationally.  Since the scratchpad host port is ready every
// cycle, the register can retire request N and capture request N+1 on the same
// edge: steady-state bandwidth remains one 64-bit operation per cycle.
module bbl_dma64_spad_arbiter #(
    parameter integer BANK_W = 3,
    parameter integer ADDR_W = 8
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 load_valid_i,
    output wire                 load_ready_o,
    input  wire [BANK_W-1:0]    load_bank_i,
    input  wire [ADDR_W-1:0]    load_row_i,
    input  wire                 load_half_i,
    input  wire [63:0]          load_data_i,
    input  wire [7:0]           load_strb_i,

    input  wire                 store_valid_i,
    output wire                 store_ready_o,
    input  wire [BANK_W-1:0]    store_bank_i,
    input  wire [ADDR_W-1:0]    store_row_i,
    input  wire                 store_half_i,
    output wire                 store_rsp_valid_o,
    output wire [63:0]          store_rsp_data_o,

    output wire                 spad_valid_o,
    input  wire                 spad_ready_i,
    output wire                 spad_write_o,
    output wire [BANK_W-1:0]    spad_bank_o,
    output wire [ADDR_W-1:0]    spad_row_o,
    output wire                 spad_half_o,
    output wire [63:0]          spad_wdata_o,
    output wire [7:0]           spad_wstrb_o,
    input  wire                 spad_rvalid_i,
    input  wire [63:0]          spad_rdata_i
);
    // 0: previous captured request was Load; 1: previous was Store.
    reg last_store_r;

    reg                 req_valid_r;
    reg                 req_write_r;
    reg [BANK_W-1:0]    req_bank_r;
    reg [ADDR_W-1:0]    req_row_r;
    reg                 req_half_r;
    reg [63:0]          req_wdata_r;
    reg [7:0]           req_wstrb_r;

    wire both_w = load_valid_i && store_valid_i;
    wire choose_load_w = load_valid_i &&
                         (!store_valid_i || (both_w && last_store_r));
    wire choose_store_w = store_valid_i &&
                          (!load_valid_i || (both_w && !last_store_r));

    // The output register is elastic: it may be filled when empty, or replaced
    // on the same edge that the previous request is accepted by scratchpad.
    wire retire_w = req_valid_r && spad_ready_i;
    wire slot_ready_w = !req_valid_r || spad_ready_i;
    wire capture_load_w = slot_ready_w && choose_load_w;
    wire capture_store_w = slot_ready_w && choose_store_w;
    wire capture_w = capture_load_w || capture_store_w;

    assign load_ready_o = capture_load_w;
    assign store_ready_o = capture_store_w;

    assign spad_valid_o = req_valid_r;
    assign spad_write_o = req_write_r;
    assign spad_bank_o = req_bank_r;
    assign spad_row_o = req_row_r;
    assign spad_half_o = req_half_r;
    assign spad_wdata_o = req_wdata_r;
    assign spad_wstrb_o = req_wstrb_r;

    // Only Store creates a host-port read response.  The registered request
    // boundary does not alter the scratchpad response latency or ordering.
    assign store_rsp_valid_o = spad_rvalid_i;
    assign store_rsp_data_o = spad_rdata_i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            last_store_r <= 1'b1; // first tie goes to Load
            req_valid_r <= 1'b0;
            req_write_r <= 1'b0;
            req_bank_r <= {BANK_W{1'b0}};
            req_row_r <= {ADDR_W{1'b0}};
            req_half_r <= 1'b0;
            req_wdata_r <= 64'b0;
            req_wstrb_r <= 8'b0;
        end else begin
            // A captured request replaces a retiring request without a bubble.
            if (capture_w) begin
                req_valid_r <= 1'b1;
                req_write_r <= capture_load_w;
                req_bank_r <= capture_load_w ? load_bank_i : store_bank_i;
                req_row_r <= capture_load_w ? load_row_i : store_row_i;
                req_half_r <= capture_load_w ? load_half_i : store_half_i;
                req_wdata_r <= load_data_i;
                req_wstrb_r <= capture_load_w ? load_strb_i : 8'b0;
                last_store_r <= capture_store_w;
            end else if (retire_w) begin
                req_valid_r <= 1'b0;
            end
        end
    end
endmodule
