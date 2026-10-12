`timescale 1ns/1ps
module bbl_mesh_16x16 #(
    parameter integer ROWS = 16,
    parameter integer COLS = 16,
    parameter integer DATA_W = 8,
    parameter integer ACC_W = 32,
    parameter integer STRIPE_ELEMS = 4,
    parameter integer DRAIN_COUNT = ROWS*((COLS+STRIPE_ELEMS-1)/STRIPE_ELEMS),
    parameter integer DRAIN_W = (DRAIN_COUNT <= 2) ? 1 : $clog2(DRAIN_COUNT)
) (
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           clear_i,
    input  wire                           snapshot_i,
    input  wire                           in_valid_i,
    input  wire                           boundary_i,
    input  wire [ROWS*DATA_W-1:0]         a_vec_i,
    input  wire [COLS*DATA_W-1:0]         b_vec_i,
    input  wire [DRAIN_W-1:0]             drain_index_i,
    output reg  [STRIPE_ELEMS*ACC_W-1:0] drain_data_o
);
    // Local-neighbour systolic wavefront. Payload registers intentionally have
    // no reset; v_pipe_r is the only MAC enable and is synchronously cleared.
    reg signed [DATA_W-1:0] a_skew_data_r [0:ROWS-1][0:ROWS-1];
    reg signed [DATA_W-1:0] b_skew_data_r [0:COLS-1][0:COLS-1];
    reg                     v_skew_r      [0:ROWS-1][0:ROWS-1];
    reg                     boundary_skew_r [0:ROWS-1][0:ROWS-1];

    reg signed [DATA_W-1:0] a_pipe_r [0:ROWS-1][0:COLS-1];
    reg signed [DATA_W-1:0] b_pipe_r [0:ROWS-1][0:COLS-1];
    reg                     v_pipe_r [0:ROWS-1][0:COLS-1];
    reg                     boundary_pipe_r [0:ROWS-1][0:COLS-1];

    // The LUT accumulator remains single-context. shadow_r is an adjacent
    // register snapshot used only by the narrow P4 drain path. It allows the
    // accumulator to be cleared for command N+1 while command N drains.
    reg signed [ACC_W-1:0] acc_r [0:ROWS-1][0:COLS-1];
    reg signed [ACC_W-1:0] shadow_r [0:ROWS-1][0:COLS-1];

    integer r,c,d;

    always @(posedge clk) begin
        for (r=0; r<ROWS; r=r+1) begin
            a_skew_data_r[r][0] <= $signed(a_vec_i[r*DATA_W +: DATA_W]);
            for (d=1; d<ROWS; d=d+1)
                if (d <= r) a_skew_data_r[r][d] <= a_skew_data_r[r][d-1];
        end
        for (c=0; c<COLS; c=c+1) begin
            b_skew_data_r[c][0] <= $signed(b_vec_i[c*DATA_W +: DATA_W]);
            for (d=1; d<COLS; d=d+1)
                if (d <= c) b_skew_data_r[c][d] <= b_skew_data_r[c][d-1];
        end

        for (r=0; r<ROWS; r=r+1) begin
            for (c=0; c<COLS; c=c+1) begin
                if (c == 0)
                    a_pipe_r[r][c] <= a_skew_data_r[r][r];
                else
                    a_pipe_r[r][c] <= a_pipe_r[r][c-1];

                if (r == 0)
                    b_pipe_r[r][c] <= b_skew_data_r[c][c];
                else
                    b_pipe_r[r][c] <= b_pipe_r[r-1][c];
            end
        end
    end

    always @(posedge clk) begin
        if (!rst_n || clear_i) begin
            for (r=0; r<ROWS; r=r+1) begin
                for (d=0; d<ROWS; d=d+1) begin
                    v_skew_r[r][d] <= 1'b0;
                    boundary_skew_r[r][d] <= 1'b0;
                end
                for (c=0; c<COLS; c=c+1) begin
                    v_pipe_r[r][c] <= 1'b0;
                    boundary_pipe_r[r][c] <= 1'b0;
                end
            end
        end else begin
            for (r=0; r<ROWS; r=r+1) begin
                v_skew_r[r][0] <= in_valid_i;
                boundary_skew_r[r][0] <= boundary_i;
                for (d=1; d<ROWS; d=d+1)
                    if (d <= r) begin
                        v_skew_r[r][d] <= v_skew_r[r][d-1];
                        boundary_skew_r[r][d] <= boundary_skew_r[r][d-1];
                    end
            end
            for (r=0; r<ROWS; r=r+1) begin
                for (c=0; c<COLS; c=c+1) begin
                    if (c == 0) begin
                        v_pipe_r[r][c] <= v_skew_r[r][r];
                        boundary_pipe_r[r][c] <= boundary_skew_r[r][r];
                    end else begin
                        v_pipe_r[r][c] <= v_pipe_r[r][c-1];
                        boundary_pipe_r[r][c] <= boundary_pipe_r[r][c-1];
                    end
                end
            end
        end
    end

    genvar gr,gc;
    generate
        for (gr=0; gr<ROWS; gr=gr+1) begin : G_ACC_R
            for (gc=0; gc<COLS; gc=gc+1) begin : G_ACC_C
                wire signed [(2*DATA_W)-1:0] product_w /* synthesis syn_dspstyle = "block_mult" */;
                assign product_w = $signed(a_pipe_r[gr][gc]) *
                                   $signed(b_pipe_r[gr][gc]);
                // Synthesis exploration: keep APM for multiplication, not the
                // standalone accumulator add. The unannotated addition retains
                // the exact signed ACC_W modular result and original registers.
                wire signed [ACC_W-1:0] sum_w;
                assign sum_w = $signed(acc_r[gr][gc]) + $signed(product_w);
                always @(posedge clk) begin
                    if (!rst_n || clear_i)
                        acc_r[gr][gc] <= {ACC_W{1'b0}};
                    else if (v_pipe_r[gr][gc]) begin
                        // A boundary-tagged product is the first product of the
                        // next command at this PE.  The preceding command is now
                        // complete locally: capture it into the existing drain
                        // shadow and reuse the accumulator immediately.
                        if (boundary_pipe_r[gr][gc])
                            acc_r[gr][gc] <= $signed(product_w);
                        else
                            acc_r[gr][gc] <= sum_w;
                    end

                    if (!rst_n)
                        shadow_r[gr][gc] <= {ACC_W{1'b0}};
                    else if (snapshot_i)
                        shadow_r[gr][gc] <= acc_r[gr][gc];
                    else if (v_pipe_r[gr][gc] && boundary_pipe_r[gr][gc])
                        shadow_r[gr][gc] <= acc_r[gr][gc];
                end
            end
        end
    endgenerate

    integer drain_row_v;
    integer drain_group_v;
    integer lane;
    integer drain_col_v;
    always @* begin
        drain_data_o = {(STRIPE_ELEMS*ACC_W){1'b0}};
        drain_row_v = drain_index_i /
                      ((COLS+STRIPE_ELEMS-1)/STRIPE_ELEMS);
        drain_group_v = drain_index_i %
                        ((COLS+STRIPE_ELEMS-1)/STRIPE_ELEMS);
        for (lane=0; lane<STRIPE_ELEMS; lane=lane+1) begin
            drain_col_v = drain_group_v*STRIPE_ELEMS + lane;
            if ((drain_row_v < ROWS) && (drain_col_v < COLS))
                drain_data_o[lane*ACC_W +: ACC_W] =
                    shadow_r[drain_row_v][drain_col_v];
        end
    end
endmodule
