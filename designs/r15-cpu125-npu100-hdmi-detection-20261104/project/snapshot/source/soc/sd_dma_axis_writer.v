// SPDX-License-Identifier: BSD-3-Clause
//
// SD-sector FIFO -> 32-bit AXIS write stream.
//
// DMA4DDR_ctrl_v1 accepts a stream of 32-bit words and packs eight words into
// one 256-bit DDR beat.  Its physical write address must therefore be
// 32-byte aligned.  An SD transfer normally contains an integral number of
// 512-byte sectors (128 words), but the destination supplied by software is
// not required to be line aligned.  This adapter does the same operation as
// the CPU write adapter:
//
//   * convert the CPU DDR address to the local DMA address;
//   * round the address down to a 32-byte boundary;
//   * emit zero-strobe words before/after the payload; and
//   * consume one FIFO word only after the AXIS handshake succeeds.
//
// A zero WSTRB is intentional for the padding words.  DMA4DDR_ctrl_v1 keeps
// that mask through WFIFOdma_v1 and uiFDMA, so bytes outside the requested SD
// payload are preserved in DDR.  The source FIFO and this module share the
// SoC clock; `src_pop_o` is the only read enable and is never asserted while
// AXIS backpressure is present.

`timescale 1ns/1ps

module sd_dma_axis_writer #(
    parameter [31:0] CPU_DDR_BASE_ADDR  = 32'h8000_0000,
    parameter [31:0] CPU_DDR_LIMIT_ADDR = 32'hbfff_ffff
) (
    input  wire        clk_i,
    input  wire        rst_i,

    input  wire        start_i,
    input  wire [31:0] dst_addr_i,
    input  wire [31:0] payload_words_i,

    input  wire        src_valid_i,
    input  wire [31:0] src_data_i,
    output wire        src_pop_o,

    output wire [31:0] dma_addr_base_o,
    output wire [31:0] dma_filesize_o,
    output wire        dma_write_start_o,
    output wire        dma_tvalid_o,
    input  wire        dma_tready_i,
    output wire [31:0] dma_tdata_o,
    output wire [3:0]  dma_tstrb_o,

    output wire        busy_o,
    output wire        stream_done_o,
    output wire        error_o
);
    localparam [1:0] ST_IDLE  = 2'd0;
    localparam [1:0] ST_SEND  = 2'd1;
    localparam [1:0] ST_ERROR = 2'd2;

    reg [1:0]  state_q;
    reg [31:0] base_q;
    reg [31:0] total_words_q;
    reg [31:0] payload_end_words_q;
    reg [31:0] offset_words_q;
    reg [31:0] position_q;
    reg        start_pulse_q;
    reg        done_pulse_q;
    reg        error_q;
    reg payload_phase_q;

    wire [31:0] local_dst_w = dst_addr_i - CPU_DDR_BASE_ADDR;
    wire [31:0] payload_words_safe_w =
        (payload_words_i == 32'd0) ? 32'd1 : payload_words_i;
    // The low three bits are the word offset inside a 32-byte line.  Rounding
    // to a multiple of eight is equivalent to clearing the low three bits
    // after adding seven.
    wire [31:0] total_words_w =
        (local_dst_w[4:2] + payload_words_safe_w + 32'd7) & 32'hfffffff8;
    // Validate the complete byte range, rather than only the first address.
    // The AXIS writer rounds the physical transfer down to a 32-byte line,
    // so accepting a payload that crosses the configured DDR limit would
    // otherwise issue a partially out-of-range burst.
    wire [32:0] payload_bytes_w = {1'b0, payload_words_safe_w} << 2;
    wire [32:0] payload_end_w = {1'b0, dst_addr_i} + payload_bytes_w - 33'd1;
    wire dst_range_valid_w = (dst_addr_i >= CPU_DDR_BASE_ADDR) &&
                             (dst_addr_i <= CPU_DDR_LIMIT_ADDR) &&
                             !payload_end_w[32] &&
                             (payload_end_w[31:0] <= CPU_DDR_LIMIT_ADDR);
    wire start_valid_w = dst_range_valid_w && (total_words_w != 32'd0);
    wire payload_phase_w = payload_phase_q;
    wire axis_valid_w = (state_q == ST_SEND) &&
                        (payload_phase_w ? src_valid_i : 1'b1);
    wire axis_hs_w = axis_valid_w && dma_tready_i;

    assign dma_addr_base_o  = base_q;
    assign dma_filesize_o   = total_words_q;
    assign dma_write_start_o = start_pulse_q;
    assign dma_tvalid_o     = axis_valid_w;
    assign dma_tdata_o      = payload_phase_w ? src_data_i : 32'd0;
    assign dma_tstrb_o      = payload_phase_w ? 4'hf : 4'h0;
    assign src_pop_o        = axis_hs_w && payload_phase_w;
    assign busy_o           = (state_q == ST_SEND);
    assign stream_done_o    = done_pulse_q;
    assign error_o          = error_q;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q          <= ST_IDLE;
            base_q           <= 32'd0;
            total_words_q    <= 32'd0;
            payload_end_words_q  <= 32'd0;
            offset_words_q   <= 32'd0;
            position_q       <= 32'd0;
            start_pulse_q    <= 1'b0;
            done_pulse_q     <= 1'b0;
            error_q          <= 1'b0;
            payload_phase_q <= 1'b0;
        end else begin
            start_pulse_q <= 1'b0;
            done_pulse_q  <= 1'b0;

            case (state_q)
                ST_IDLE: begin
                    if (start_i) begin
                        base_q          <= local_dst_w & 32'hffffffe0;
                        total_words_q   <= total_words_w;
                        payload_end_words_q <= {29'd0, local_dst_w[4:2]} + payload_words_safe_w;
                        payload_phase_q <= (local_dst_w[4:2] == 3'd0);
                        offset_words_q  <= {29'd0, local_dst_w[4:2]};
                        position_q      <= 32'd0;
                        error_q         <= !start_valid_w;
                        // Never start DMA for a rejected command.  The
                        // caller still receives stream_done_o/error_o from
                        // ST_ERROR, but DMA4DDR cannot be left waiting for a
                        // stream that will never arrive.
                        start_pulse_q   <= start_valid_w;
                        if (!start_valid_w) begin
                            state_q <= ST_ERROR;
                        end else begin
                            state_q <= ST_SEND;
                        end
                    end
                end

                ST_SEND: begin
                    if (axis_hs_w) begin
                        payload_phase_q <= ((position_q+32'd1)>=offset_words_q) &&
                            ((position_q+32'd1)<payload_end_words_q);
                        if (position_q + 32'd1 >= total_words_q) begin
                            position_q   <= position_q + 32'd1;
                            state_q       <= ST_IDLE;
                            done_pulse_q  <= 1'b1;
                        end else begin
                            position_q <= position_q + 32'd1;
                        end
                    end
                end

                ST_ERROR: begin
                    // An invalid command is reported as a one-cycle stream
                    // completion.  No AXIS beat is emitted and the caller can
                    // observe error_o until the next valid start/ reset.
                    state_q      <= ST_IDLE;
                    done_pulse_q <= 1'b1;
                end

                default: state_q <= ST_IDLE;
            endcase
        end
    end
endmodule
