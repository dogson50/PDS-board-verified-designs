// Isolated protocol probe for a possible DDR-backed feature window.
// This is deliberately not wired into p125_graph74_fabric: it proves the
// 4-bank 1R1W, synchronous-read, fence and backpressure contract first.
module c10_feature_window_probe #(
    parameter integer DEPTH = 8,
    parameter integer ADDR_W = $clog2(DEPTH)
) (
    input  logic clk,
    input  logic rst_n,
    input  logic [1:0] phase,
    input  logic req_valid,
    output logic req_ready,
    input  logic [3:0] we,
    input  logic [3:0] re,
    input  logic [3:0][ADDR_W-1:0] wa,
    input  logic [3:0][ADDR_W-1:0] ra,
    input  logic [3:0][127:0] wd,
    output logic [3:0][127:0] rd,
    output logic resp_valid,
    input  logic resp_ready,
    input  logic fence_req,
    output logic fence_ack,
    output logic protocol_error
);
    localparam int unsigned DEPTH_LIMIT = DEPTH;
    logic [127:0] mem [0:3][0:DEPTH-1];
    logic [3:0][127:0] rd_q;
    logic fence_pending;

    assign rd = rd_q;
    // A response is held until the consumer accepts it. A fence is accepted
    // only after all prior read data has drained.
    assign req_ready = rst_n && !resp_valid && !fence_pending;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            rd_q <= '0;
            resp_valid <= 1'b0;
            fence_pending <= 1'b0;
            fence_ack <= 1'b0;
            protocol_error <= 1'b0;
        end else begin
            fence_ack <= 1'b0;
            if (phase > 2) protocol_error <= 1'b1;
            if (resp_valid && resp_ready) resp_valid <= 1'b0;

            if (fence_pending) begin
                fence_pending <= 1'b0;
                fence_ack <= 1'b1;
            end else if (fence_req && req_ready) begin
                fence_pending <= 1'b1;
            end

            if (req_valid && req_ready) begin
                for (integer b = 0; b < 4; b++) begin
                    if (int'(wa[b]) >= DEPTH_LIMIT || int'(ra[b]) >= DEPTH_LIMIT)
                        protocol_error <= 1'b1;
                    if (we[b] && re[b] && wa[b] == ra[b])
                        protocol_error <= 1'b1;
                    if (we[b] && int'(wa[b]) < DEPTH_LIMIT) mem[b][wa[b]] <= wd[b];
                    if (re[b] && int'(ra[b]) < DEPTH_LIMIT) rd_q[b] <= mem[b][ra[b]];
                end
                resp_valid <= |re;
            end
        end
    end
endmodule
