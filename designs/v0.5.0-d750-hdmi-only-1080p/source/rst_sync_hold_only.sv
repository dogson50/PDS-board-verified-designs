// Reset synchronizer used by the Ethernet CDC islands.
// The d750 top-level already owns the rst_sync module name; this file keeps
// the software-quiesce variant separate so the frozen baseline is untouched.
`timescale 1ns / 1ps

module rst_sync_hold #(
    parameter integer STAGES = 4
)(
    input  wire clk,
    input  wire rst_n_in,
    input  wire hold_i,
    output wire rst_n_out
);
    (* ASYNC_REG = "TRUE" *) reg hold_meta_r;
    (* ASYNC_REG = "TRUE" *) reg hold_sync_r;
    reg [STAGES-1:0] release_pipe;

    always @(posedge clk or negedge rst_n_in) begin
        if (!rst_n_in) begin
            hold_meta_r <= 1'b1;
            hold_sync_r <= 1'b1;
            release_pipe <= {STAGES{1'b0}};
        end else begin
            hold_meta_r <= hold_i;
            hold_sync_r <= hold_meta_r;
            if (hold_sync_r)
                release_pipe <= {STAGES{1'b0}};
            else
                release_pipe <= {release_pipe[STAGES-2:0], 1'b1};
        end
    end

    assign rst_n_out = release_pipe[STAGES-1];
endmodule
