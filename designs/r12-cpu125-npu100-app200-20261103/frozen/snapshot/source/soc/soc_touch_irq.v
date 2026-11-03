// GT911 INT synchronizer and software-selectable trigger for IRQ2.
// mode_i matches GT911 Module_Switch1[1:0]: rising/falling/low/high.
`timescale 1ns/1ps
module soc_touch_irq (
    input wire clk_i, input wire rst_i,
    input wire int_i, input wire drive_i, input wire panel_reset_i,
    input wire enable_i, input wire [1:0] mode_i,
    output wire irq_o,
    output wire sample_o, output wire ready_o
);
    (* PAP_ASYNC_REG = 1 *) reg int_meta_q, int_sync_q;
    reg int_prev_q;
    reg [2:0] valid_q;
    reg [1:0] mode_prev_q;
    wire blocked = !enable_i || drive_i || panel_reset_i;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            int_meta_q <= 1'b1;
            int_sync_q <= 1'b1;
            int_prev_q <= 1'b1;
            valid_q <= 3'b0;
            mode_prev_q <= 2'b0;
        end else begin
            int_meta_q <= int_i;
            int_sync_q <= int_meta_q;
            int_prev_q <= int_sync_q;
            mode_prev_q <= mode_i;
            // Drain all driven/reset samples before admitting an edge.
            if (blocked || mode_i != mode_prev_q)
                valid_q <= 3'b0;
            else
                valid_q <= {valid_q[1:0], 1'b1};
        end
    end
    assign sample_o = int_sync_q;
    assign ready_o = valid_q[2] && !blocked && (mode_i == mode_prev_q);
    assign irq_o = ready_o &&
        ((mode_i == 2'd0 && int_sync_q && !int_prev_q) ||
         (mode_i == 2'd1 && !int_sync_q && int_prev_q) ||
         (mode_i == 2'd2 && !int_sync_q) ||
         (mode_i == 2'd3 && int_sync_q));
endmodule
