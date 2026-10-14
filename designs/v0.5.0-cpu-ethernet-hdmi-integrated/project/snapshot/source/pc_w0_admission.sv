// PC frame admission. A parser restart is NOT a DDR/FIFO reset acknowledgement.
// Release an aborted slot only after the W0 engine has drained outstanding AXI
// writes and reset both the FIFO pointers and its partial width-conversion word.
`timescale 1ns/1ps
module pc_w0_admission #(parameter integer PREPARSER_FENCE=0) (
    input wire clk, rst_n,
    input wire frame_start, frame_bad, fifo_overflow, pixel_valid, pixel_last,
    input wire commit_toggle, abort_done_toggle,
    input wire packet0_pending,
    output wire can_start_frame,
    output reg frame_enable,
    output reg abort_toggle,
    output reg [2:0] write_ring,
    output wire [31:0] debug_word
);
    (* PAP_ASYNC_REG=1, syn_preserve=1, syn_keep=1 *) reg commit_meta_q, commit_sync_q, abort_meta_q, abort_sync_q;
    reg commit_seen, abort_seen;
    reg slot_available, incomplete_frame, abort_pending, overflow_sticky;
    reg [7:0] accepts, drops, tails;
    wire committed = commit_sync_q != commit_seen;
    wire aborted = abort_sync_q != abort_seen;
    wire do_abort = (frame_bad || fifo_overflow ||
                     (PREPARSER_FENCE != 0 && packet0_pending)) && incomplete_frame && !abort_pending;
    // A complete frame waits for real commit. An abandoned partial frame
    // waits for the existing real drain/reset ACK; never synthesize an ACK.
    assign can_start_frame = (slot_available || committed || aborted) &&
                             (!abort_pending || aborted) && !do_abort;
    assign debug_word = {accepts, drops, tails,
                         abort_pending, incomplete_frame, overflow_sticky, 1'b0,
                         slot_available, frame_enable, commit_seen, write_ring[0]};
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            commit_meta_q<=0;commit_sync_q<=0;abort_meta_q<=0;abort_sync_q<=0; commit_seen<=0; abort_seen<=0;
            frame_enable<=0; abort_toggle<=0; write_ring<=3'b001;
            slot_available<=1; incomplete_frame<=0; abort_pending<=0; overflow_sticky<=0;
            accepts<=0; drops<=0; tails<=0;
        end else begin
            commit_meta_q<=commit_toggle;commit_sync_q<=commit_meta_q;
            abort_meta_q<=abort_done_toggle;abort_sync_q<=abort_meta_q;
            if (fifo_overflow) overflow_sticky<=1;
            if (committed) begin
                commit_seen <= commit_sync_q;
                write_ring <= {write_ring[1:0],write_ring[2]};
                if (!abort_pending && !do_abort) slot_available<=1;
            end
            if (aborted) begin
                abort_seen<=abort_sync_q;
                abort_pending<=0;
                slot_available<=1;
            end
            if (frame_enable && pixel_valid && pixel_last) begin
                tails<=tails+1'b1;
                incomplete_frame<=0;
            end
            if (frame_start) begin
                // Never let simultaneous abort/new-packet-0 skip quiescence.
                if ((slot_available || committed || aborted) && !do_abort &&
                    (!abort_pending || aborted)) begin
                    frame_enable<=1; incomplete_frame<=1;
                    slot_available<=0; accepts<=accepts+1'b1;
                end else begin
                    frame_enable<=0; drops<=drops+1'b1;
                end
            end
            if (do_abort) begin
                frame_enable<=0; incomplete_frame<=0;
                slot_available<=0; abort_pending<=1;
                abort_toggle<=~abort_toggle;
                if (!frame_start) drops<=drops+1'b1;
            end
        end
    end
endmodule
