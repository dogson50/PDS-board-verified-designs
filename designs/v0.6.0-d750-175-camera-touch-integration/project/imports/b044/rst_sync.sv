//----------------------------------------------------------------------------
// Async-assert / sync-release reset for the core_clk domain.
//----------------------------------------------------------------------------
module rst_sync #(
    parameter integer STAGES = 8
)(
    input  wire clk,
    input  wire rst_n_in,
    output wire rst_n_out
);
    reg [STAGES-1:0] sync;

    always @(posedge clk or negedge rst_n_in) begin
        if (!rst_n_in)
            sync <= {STAGES{1'b0}};
        else
            sync <= {sync[STAGES-2:0], 1'b1};
    end

    assign rst_n_out = sync[STAGES-1];

endmodule

