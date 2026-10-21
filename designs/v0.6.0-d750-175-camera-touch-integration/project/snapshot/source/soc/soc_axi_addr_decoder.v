// SPDX-License-Identifier: BSD-3-Clause
// Pure AXI address/transaction decoder used by the D-side interconnect.
//
// This block has no handshake or state.  It classifies the address window and
// checks the AXI shape accepted by the current storage endpoints.  The
// transaction mux consumes target_o/legal_o and decides whether to forward a
// request or generate a local DECERR response.
`include "soc_address_map.vh"

module soc_axi_addr_decoder #(
    parameter [31:0] BOOT_BASE_ADDR = 32'h00000000,
    parameter [31:0] BOOT_LIMIT_ADDR = 32'h0000ffff,
    parameter [31:0] DDR_BASE_ADDR = `SOC_CPU_DDR_BASE_ADDR,
    parameter [31:0] DDR_LIMIT_ADDR = `SOC_CPU_DDR_LIMIT_ADDR,
    parameter [31:0] MMIO_BASE_ADDR = `SOC_MMIO_BASE_ADDR,
    parameter [31:0] MMIO_LIMIT_ADDR = `SOC_MMIO_LIMIT_ADDR
) (
    input wire [31:0] addr_i,
    input wire [7:0] len_i,
    input wire [2:0] size_i,
    input wire [1:0] burst_i,
    output wire [1:0] target_o,
    output wire legal_o
);
    // Target encoding is deliberately stable for future peripheral windows.
    localparam [1:0] TARGET_BOOT = 2'd0;
    localparam [1:0] TARGET_DDR  = 2'd1;
    localparam [1:0] TARGET_MMIO = 2'd2;
    localparam [1:0] TARGET_ERR  = 2'd3;

    reg [1:0] target_r;
    reg legal_r;
    reg [32:0] bytes_total;
    reg [32:0] last_addr;
    reg in_window;
    reg crosses_4k;

    always @(*) begin
        bytes_total = ({25'b0, len_i} + 33'd1) << size_i;
        last_addr = {1'b0, addr_i} + bytes_total - 33'd1;
        crosses_4k = (addr_i[31:12] != last_addr[31:12]);

        if ((addr_i >= BOOT_BASE_ADDR) &&
            (last_addr <= {1'b0, BOOT_LIMIT_ADDR})) begin
            target_r = TARGET_BOOT;
            in_window = 1'b1;
        end else if ((addr_i >= DDR_BASE_ADDR) &&
                     (last_addr <= {1'b0, DDR_LIMIT_ADDR})) begin
            target_r = TARGET_DDR;
            in_window = 1'b1;
        end else if ((addr_i >= MMIO_BASE_ADDR) &&
                     (last_addr <= {1'b0, MMIO_LIMIT_ADDR})) begin
            target_r = TARGET_MMIO;
            in_window = 1'b1;
        end else begin
            target_r = TARGET_ERR;
            in_window = 1'b0;
        end

        // Current storage endpoints accept aligned INCR word bursts of one
        // or eight beats.  A request may not cross a 4 KiB AXI boundary.
        legal_r = in_window && (burst_i == 2'b01) &&
                  (size_i == 3'd2) &&
                  ((len_i == 8'd0) || (len_i == 8'd7)) &&
                  ((target_r != TARGET_MMIO) || (len_i == 8'd0)) &&
                  !crosses_4k && (addr_i[1:0] == 2'b00);
    end

    // Only word INCR requests of one/eight beats can be legal. Their span
    // is a constant3/31 bytes, so compare the start against constant limits
    // instead of placing the generic33bit last-address adder before legality.
    // Procedural if intentionally retains original unknown-input rejection:
    // unknown addr/size/len makes the original window decode fall through.
    reg fast_word_window_r;
    reg fast_line_storage_r;
    reg fast_legal_r;
    always @(*) begin
        fast_word_window_r = 1'b0;
        fast_line_storage_r = 1'b0;
        fast_legal_r = 1'b0;

        if (((BOOT_LIMIT_ADDR >= 32'd3) &&
             (addr_i >= BOOT_BASE_ADDR) && (addr_i <= BOOT_LIMIT_ADDR-32'd3)) ||
            ((DDR_LIMIT_ADDR >= 32'd3) &&
             (addr_i >= DDR_BASE_ADDR) && (addr_i <= DDR_LIMIT_ADDR-32'd3)) ||
            ((MMIO_LIMIT_ADDR >= 32'd3) &&
             (addr_i >= MMIO_BASE_ADDR) && (addr_i <= MMIO_LIMIT_ADDR-32'd3)))
            fast_word_window_r = 1'b1;

        if (((BOOT_LIMIT_ADDR >= 32'd31) &&
             (addr_i >= BOOT_BASE_ADDR) && (addr_i <= BOOT_LIMIT_ADDR-32'd31)) ||
            ((DDR_LIMIT_ADDR >= 32'd31) &&
             (addr_i >= DDR_BASE_ADDR) && (addr_i <= DDR_LIMIT_ADDR-32'd31)))
            fast_line_storage_r = 1'b1;

        if (size_i == 3'd2) begin
            if (len_i == 8'd0)
                fast_legal_r = fast_word_window_r && (burst_i == 2'b01) &&
                               (addr_i[1:0] == 2'b00);
            else if (len_i == 8'd7)
                fast_legal_r = fast_line_storage_r && (burst_i == 2'b01) &&
                               (addr_i[1:0] == 2'b00) &&
                               (addr_i[11:2] <= 10'd1016);
        end else if ((size_i == 3'd0) || (size_i == 3'd1)) begin
            // The CPU cacheless path can issue byte/halfword reads to the
            // shared DDR window.  The AXI32 DMA adapter aligns the physical
            // transfer to a 32-bit word and the CPU performs lane extraction;
            // admit only single-beat aligned requests here.
            fast_legal_r = fast_word_window_r && (len_i == 8'd0) &&
                           (burst_i == 2'b01) &&
                           ((size_i == 3'd0) || (addr_i[0] == 1'b0));
        end
    end

    assign target_o = target_r;
    assign legal_o = fast_legal_r;
endmodule
