`timescale 1ns / 1ps
// Standalone CDC snapshot utility retained after removing camera bring-up RTL.
module diag_snapshot_mailbox #(parameter integer WIDTH = 32) (
    input wire src_clk, dst_clk, rst_n,
    input wire [WIDTH-1:0] src_data,
    output reg [WIDTH-1:0] dst_data,
    output reg updated
);
    reg req, ack;
    (* ASYNC_REG = "TRUE" *) reg [1:0] req_sync, ack_sync;
    reg [WIDTH-1:0] held_data;
    reg [1:0] phase;
    always @(posedge src_clk or negedge rst_n) begin
        if (!rst_n) begin req_sync <= 0; ack <= 0; held_data <= 0; end
        else begin
            req_sync <= {req_sync[0], req};
            if (req_sync[1] != ack) begin
                held_data <= src_data; ack <= req_sync[1];
            end
        end
    end
    always @(posedge dst_clk or negedge rst_n) begin
        if (!rst_n) begin req <= 0; ack_sync <= 0; dst_data <= 0; phase <= 0; updated <= 0; end
        else begin
            ack_sync <= {ack_sync[0], ack}; updated <= 0;
            case (phase)
                0: begin req <= ~req; phase <= 1; end
                1: if (ack_sync[1] == req) phase <= 2;
                2: begin dst_data <= held_data; updated <= 1; phase <= 0; end
                default: phase <= 0;
            endcase
        end
    end
endmodule
