// SPDX-License-Identifier: BSD-3-Clause
// Pending, priority, and nested-service controller for SoC external IRQs.
//
// The original four signals remain the basic interface:
//   irq_i       : source requests
//   irq_o       : aggregated MEIP request
//   irq_clear_i : W1C/claim bits from software
//   pending_o   : raw pending state for MMIO observation
//
// A clear of a pending bit also claims that source and pushes its priority on
// the active-service stack. irq_eoi_i pops one stack level. While a source is
// active, only a strictly higher-priority pending source can assert irq_o.
// External inputs are level sources. Once software claims a still-high source,
// suppress it until the input returns low; otherwise a correctly acknowledged
// NPU ready indication would immediately re-pend on the next clock and starve
// the RTOS task that is responsible for consuming that indication.
// This permits software to re-enable MIE for nested interrupts without
// repeatedly re-entering the same or a lower-priority source.
`timescale 1ns/1ps

module soc_irq_controller #(
    parameter integer IRQ_COUNT = 32,
    parameter integer PRIORITY_WIDTH = 5,
    parameter integer NESTING_DEPTH = 4,
    // 0: priority is fixed by IRQ number (IRQ 0 is highest).
    // 1: use the packed priority_i input (larger value is higher priority).
    parameter integer USE_PRIORITY_INPUT = 0
) (
    input  wire                                      clk_i,
    input  wire                                      rst_i,
    input  wire [IRQ_COUNT-1:0]                     irq_i,
    output wire                                      irq_o,
    input  wire [IRQ_COUNT-1:0]                     irq_clear_i,
    output wire [IRQ_COUNT-1:0]                     pending_o,
    // Optional programmable priorities, packed as IRQ n at
    // priority_i[n*PRIORITY_WIDTH +: PRIORITY_WIDTH].
    input  wire [IRQ_COUNT*PRIORITY_WIDTH-1:0]      priority_i,
    // End-of-interrupt: pop one active nested-service level.
    input  wire                                      irq_eoi_i,
    // Debug/status view of the active nested-service stack.
    output wire [IRQ_COUNT-1:0]                     active_o,
    output wire [((IRQ_COUNT < 2) ? 1 : $clog2(IRQ_COUNT))-1:0] active_id_o,
    output wire [PRIORITY_WIDTH-1:0]                active_priority_o
);

    localparam integer IRQ_ID_WIDTH = (IRQ_COUNT < 2) ? 1 : $clog2(IRQ_COUNT);
    localparam integer DEPTH_WIDTH = (NESTING_DEPTH < 2) ? 1 : $clog2(NESTING_DEPTH + 1);

    reg [IRQ_COUNT-1:0] pending_q;
    reg [IRQ_COUNT-1:0] level_hold_q;
    reg [DEPTH_WIDTH-1:0] active_depth_q;
    reg [IRQ_ID_WIDTH-1:0] active_id_stack [0:NESTING_DEPTH-1];
    reg [PRIORITY_WIDTH-1:0] active_prio_stack [0:NESTING_DEPTH-1];

    reg pending_best_valid_r;
    reg [IRQ_ID_WIDTH-1:0] pending_best_id_r;
    reg [PRIORITY_WIDTH-1:0] pending_best_prio_r;
    reg claim_valid_r;
    reg [IRQ_ID_WIDTH-1:0] claim_id_r;
    reg [PRIORITY_WIDTH-1:0] claim_prio_r;
    reg [IRQ_COUNT-1:0] active_mask_r;
    reg [IRQ_ID_WIDTH-1:0] active_id_r;
    reg [PRIORITY_WIDTH-1:0] active_prio_r;
    reg eoi_active_r;

    integer i;
    integer j;

    function [PRIORITY_WIDTH-1:0] priority_for_irq;
        input integer irq_index;
        begin
            if (USE_PRIORITY_INPUT != 0)
                priority_for_irq = priority_i[irq_index*PRIORITY_WIDTH +: PRIORITY_WIDTH];
            else
                // Lower IRQ number is higher priority in the fixed map.
                // 0..31 fit in five bits; IRQ0 must not wrap from 32 to 0.
                priority_for_irq = IRQ_COUNT - 1 - irq_index;
        end
    endfunction

    // Select the highest-priority pending source and the highest-priority
    // pending source being acknowledged. irq_clear_i is normally one-hot;
    // selecting the highest-priority bit makes multi-bit writes deterministic.
    always @* begin
        pending_best_valid_r = 1'b0;
        pending_best_id_r    = {IRQ_ID_WIDTH{1'b0}};
        pending_best_prio_r  = {PRIORITY_WIDTH{1'b0}};
        claim_valid_r        = 1'b0;
        claim_id_r           = {IRQ_ID_WIDTH{1'b0}};
        claim_prio_r         = {PRIORITY_WIDTH{1'b0}};
        for (i = 0; i < IRQ_COUNT; i = i + 1) begin
            if (pending_q[i] &&
                (!pending_best_valid_r ||
                 priority_for_irq(i) > pending_best_prio_r)) begin
                pending_best_valid_r = 1'b1;
                pending_best_id_r    = i;
                pending_best_prio_r  = priority_for_irq(i);
            end
            if (pending_q[i] && irq_clear_i[i] &&
                (!claim_valid_r || priority_for_irq(i) > claim_prio_r)) begin
                claim_valid_r = 1'b1;
                claim_id_r    = i;
                claim_prio_r  = priority_for_irq(i);
            end
        end
    end

    // The active stack is a debug/status view. The top entry controls the
    // nesting threshold used by irq_o.
    always @* begin
        active_mask_r = {IRQ_COUNT{1'b0}};
        active_id_r   = {IRQ_ID_WIDTH{1'b0}};
        active_prio_r = {PRIORITY_WIDTH{1'b0}};
        if (active_depth_q != 0) begin
            active_id_r   = active_id_stack[active_depth_q - 1'b1];
            active_prio_r = active_prio_stack[active_depth_q - 1'b1];
        end
        for (j = 0; j < NESTING_DEPTH; j = j + 1)
            if (j < active_depth_q)
                active_mask_r[active_id_stack[j]] = 1'b1;
    end

    // An omitted irq_eoi_i in a legacy instantiation is inactive in the
    // procedural condition below. A full stack accepts a claim only when the
    // same cycle pops one level, preserving the depth bound.
    always @* begin
        eoi_active_r = 1'b0;
        if (irq_eoi_i && (active_depth_q != 0))
            eoi_active_r = 1'b1;
    end

    wire claim_accept_w = claim_valid_r &&
                          ((active_depth_q < NESTING_DEPTH) || eoi_active_r);

    assign pending_o         = pending_q;
    assign active_o          = active_mask_r;
    assign active_id_o       = active_id_r;
    assign active_priority_o = active_prio_r;
    assign irq_o             = pending_best_valid_r &&
                               ((active_depth_q == 0) ||
                                (pending_best_prio_r > active_prio_r));

    integer k;
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            pending_q      <= {IRQ_COUNT{1'b0}};
            level_hold_q   <= {IRQ_COUNT{1'b0}};
            active_depth_q <= {DEPTH_WIDTH{1'b0}};
            for (k = 0; k < NESTING_DEPTH; k = k + 1) begin
                active_id_stack[k]   <= {IRQ_ID_WIDTH{1'b0}};
                active_prio_stack[k] <= {PRIORITY_WIDTH{1'b0}};
            end
        end else begin
            // A claimed level source is held off while it remains asserted.
            // It is re-armed only after the source has gone low. This keeps
            // a level IRQ from becoming an interrupt storm while preserving
            // new events after the source is deasserted and asserted again.
            level_hold_q <= (level_hold_q & irq_i) | (pending_q & irq_clear_i & irq_i);
            pending_q <= (pending_q & ~irq_clear_i) |
                         (irq_i & ~level_hold_q & ~irq_clear_i);

            if (eoi_active_r && claim_accept_w) begin
                // Return from the current handler and enter a nested handler
                // in the same cycle, keeping the stack depth unchanged.
                active_id_stack[active_depth_q - 1'b1]   <= claim_id_r;
                active_prio_stack[active_depth_q - 1'b1] <= claim_prio_r;
            end else if (eoi_active_r) begin
                active_depth_q <= active_depth_q - 1'b1;
            end else if (claim_accept_w) begin
                active_id_stack[active_depth_q]   <= claim_id_r;
                active_prio_stack[active_depth_q] <= claim_prio_r;
                active_depth_q <= active_depth_q + 1'b1;
            end
        end
    end

endmodule
