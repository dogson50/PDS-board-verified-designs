// SPDX-License-Identifier: BSD-3-Clause
// Experimental clean D-side L2 at the existing 32-bit DMA stream boundary.
// A private aligned 32-byte read can allocate. Shared/MMIO bypass; CPU stores
// continue to DDR and invalidate the matching clean line. Maintenance sweeps
// tags before a subsequent request can use the cache. No dirty L2 ownership.
// Single clock; integration must explicitly reject asynchronous CPU mode.
`timescale 1ns/1ps
module l2_dma_read_cache #(
    parameter integer INDEX_BITS = 11,
    parameter [31:0] PRIVATE_LOCAL_MIN = 32'h04000000,
    parameter [31:0] PRIVATE_LOCAL_MAX = 32'h0fffffff
)(
    input wire clk_i, rst_i,
    input wire invalidate_i,
    input wire write_start_i, write_done_i,
    input wire [31:0] write_addr_i, write_words_i,
    input wire [31:0] cmd_addr_i, cmd_words_i,
    input wire cmd_start_i,
    output wire data_valid_o, output wire [31:0] data_o,
    output wire data_last_o, input wire data_ready_i,
    output wire [31:0] mem_addr_o, mem_words_o,
    output wire mem_start_o,
    input wire mem_valid_i, input wire [31:0] mem_data_i,
    input wire mem_last_i, output wire mem_ready_o,
    output wire busy_o, hit_event_o, miss_event_o
);
    localparam integer LINES = 1 << INDEX_BITS;
    localparam integer TAG_BITS = 27 - INDEX_BITS;
    localparam [2:0] CLEAR=0, IDLE=1, LOOKUP=2, FETCH=3,
                     HIT=4, MISS_START=5, MISS_STREAM=6;
    reg [2:0] state_q;
    reg [INDEX_BITS-1:0] clear_index_q;
    reg invalidate_pending_q, pending_valid_q, write_busy_q;
    reg [31:0] pending_addr_q, pending_words_q, addr_q, words_q;
    reg [31:0] remaining_q;
    reg [2:0] word_q;
    reg eligible_q, fill_suppressed_q, fill_bad_q;

    // No reset on RAM arrays. CLEAR writes invalid tag entries sequentially.
    reg [TAG_BITS:0] tags [0:LINES-1];
    reg [31:0] data [0:(LINES*8)-1];
    reg [TAG_BITS:0] tag_read_q;
    reg [31:0] data_read_q;
    wire [INDEX_BITS-1:0] index_w = addr_q[INDEX_BITS+4:5];
    wire [TAG_BITS-1:0] tag_w = addr_q[31:INDEX_BITS+5];
    wire snoop_private_w = write_start_i && write_addr_i>=PRIVATE_LOCAL_MIN &&
                           write_addr_i<=PRIVATE_LOCAL_MAX;
    wire snoop_line_w = snoop_private_w && write_words_i==8 && write_addr_i[4:0]==0;
    wire invalidate_w = invalidate_i || (snoop_private_w && !snoop_line_w);
    wire start_allowed_w = !write_busy_q && !write_start_i;
    wire tag_hit_w = eligible_q && tag_read_q[TAG_BITS] &&
                     tag_read_q[TAG_BITS-1:0]==tag_w;
    wire hit_w = state_q==LOOKUP && tag_hit_w && !invalidate_pending_q &&
                 !invalidate_w && !write_start_i;
    wire stream_hs_w = state_q==MISS_STREAM && mem_valid_i && data_ready_i;
    wire allocate_w = stream_hs_w && remaining_q==1 && mem_last_i &&
                      eligible_q && !fill_suppressed_q && !fill_bad_q &&
                      !invalidate_w && !write_start_i;
    assign hit_event_o = hit_w && start_allowed_w;
    assign miss_event_o = state_q==LOOKUP && !hit_w && start_allowed_w;
    assign busy_o = state_q!=IDLE || pending_valid_q || invalidate_pending_q || write_busy_q;
    assign mem_addr_o = addr_q;
    assign mem_words_o = words_q;
    assign mem_start_o = state_q==MISS_START && start_allowed_w;
    assign mem_ready_o = state_q==MISS_STREAM && data_ready_i;
    assign data_valid_o = state_q==HIT || (state_q==MISS_STREAM && mem_valid_i);
    assign data_o = state_q==HIT ? data_read_q : mem_data_i;
    assign data_last_o = state_q==HIT ? word_q==7 : mem_last_i;

    always @(posedge clk_i) begin
        if (state_q==IDLE && pending_valid_q && !invalidate_pending_q &&
            !invalidate_w && start_allowed_w)
            tag_read_q <= tags[pending_addr_q[INDEX_BITS+4:5]];
        if (snoop_line_w)
            tags[write_addr_i[INDEX_BITS+4:5]] <= 0;
        else if (state_q==CLEAR)
            tags[clear_index_q] <= 0;
        else if (state_q==LOOKUP && start_allowed_w && !hit_w && eligible_q)
            // A failed/partial replacement must not leave the old tag valid
            // after any of its data words have been overwritten.
            tags[index_w] <= 0;
        else if (allocate_w)
            tags[index_w] <= {1'b1,tag_w};
        if (stream_hs_w && eligible_q)
            data[{index_w,word_q}] <= mem_data_i;
        if (state_q==FETCH)
            data_read_q <= data[{index_w,word_q}];
    end

    always @(posedge clk_i) begin
        if (rst_i) begin
            state_q<=CLEAR; clear_index_q<=0;
            invalidate_pending_q<=0; pending_valid_q<=0; write_busy_q<=0;
            pending_addr_q<=0; pending_words_q<=0; addr_q<=0; words_q<=0;
            remaining_q<=0; word_q<=0; eligible_q<=0;
            fill_suppressed_q<=0; fill_bad_q<=0;
        end else begin
            if (write_done_i) write_busy_q<=0;
            if (write_start_i) write_busy_q<=1;
            if (cmd_start_i) begin
                pending_valid_q<=1;
                pending_addr_q<=cmd_addr_i; pending_words_q<=cmd_words_i;
            end
            if (invalidate_w && state_q!=CLEAR) invalidate_pending_q<=1;
            if (invalidate_w || write_start_i) fill_suppressed_q<=1;
            case (state_q)
                CLEAR: if (!snoop_line_w) begin
                    if (&clear_index_q) begin
                        clear_index_q<=0; invalidate_pending_q<=0; state_q<=IDLE;
                    end else clear_index_q<=clear_index_q+1'b1;
                end
                IDLE: if (invalidate_pending_q || invalidate_w) begin
                    clear_index_q<=0; state_q<=CLEAR;
                end else if (pending_valid_q && start_allowed_w) begin
                    pending_valid_q<=0;
                    addr_q<=pending_addr_q; words_q<=pending_words_q;
                    remaining_q<=pending_words_q; word_q<=0;
                    eligible_q<=pending_words_q==8 && pending_addr_q[4:0]==0 &&
                        pending_addr_q>=PRIVATE_LOCAL_MIN && pending_addr_q<=PRIVATE_LOCAL_MAX;
                    fill_suppressed_q<=0; fill_bad_q<=0; state_q<=LOOKUP;
                end
                LOOKUP: if (start_allowed_w) begin
                    if (hit_w) state_q<=FETCH;
                    else state_q<=MISS_START;
                end
                FETCH: state_q<=HIT;
                HIT: if (data_ready_i) begin
                    if (word_q==7) state_q<=IDLE;
                    else begin word_q<=word_q+1'b1; state_q<=FETCH; end
                end
                MISS_START: if (start_allowed_w) state_q<=MISS_STREAM;
                MISS_STREAM: if (stream_hs_w) begin
                    if (mem_last_i != (remaining_q==1)) fill_bad_q<=1;
                    if (remaining_q==1) state_q<=IDLE;
                    else begin remaining_q<=remaining_q-1'b1; word_q<=word_q+1'b1; end
                end
                default: begin state_q<=CLEAR; clear_index_q<=0; end
            endcase
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk_i) if (!rst_i) begin
        if (cmd_start_i && pending_valid_q) $fatal(1,"L2 command queue overflow");
        if (cmd_start_i && cmd_words_i==0) $fatal(1,"L2 zero length command");
        if (write_start_i && write_busy_q && !write_done_i) $fatal(1,"L2 overlapping write commands");
    end
`endif
endmodule
