`timescale 1ns/1ps
module bbl_fifo #(
    parameter integer WIDTH = 64,
    parameter integer DEPTH = 8,
    parameter integer PTR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 in_valid_i,
    output wire                 in_ready_o,
    input  wire [WIDTH-1:0]     in_data_i,
    output wire                 out_valid_o,
    input  wire                 out_ready_i,
    output wire [WIDTH-1:0]     out_data_o,
    output wire [$clog2(DEPTH+1)-1:0] count_o
);
    localparam integer CNT_W = $clog2(DEPTH+1);
    reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [PTR_W-1:0] wr_ptr_r;
    reg [PTR_W-1:0] rd_ptr_r;
    reg [CNT_W-1:0] count_r;

    wire push_w = in_valid_i && in_ready_o;
    wire pop_w  = out_valid_o && out_ready_i;

    assign in_ready_o = (count_r != DEPTH[CNT_W-1:0]);
    assign out_valid_o = (count_r != {CNT_W{1'b0}});
    assign out_data_o = mem[rd_ptr_r];
    assign count_o = count_r;

    function automatic [PTR_W-1:0] ptr_next;
        input [PTR_W-1:0] ptr;
        begin
            if (ptr == DEPTH-1) ptr_next = {PTR_W{1'b0}};
            else                ptr_next = ptr + {{(PTR_W-1){1'b0}},1'b1};
        end
    endfunction

    // Keep the memory outside the asynchronous-reset process. Small command
    // FIFOs may map to registers/LUTRAM without contaminating BRAM templates.
    always @(posedge clk) begin
        if (push_w) mem[wr_ptr_r] <= in_data_i;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr_r <= {PTR_W{1'b0}};
            rd_ptr_r <= {PTR_W{1'b0}};
            count_r  <= {CNT_W{1'b0}};
        end else begin
            if (push_w) wr_ptr_r <= ptr_next(wr_ptr_r);
            if (pop_w) rd_ptr_r <= ptr_next(rd_ptr_r);
            case ({push_w,pop_w})
                2'b10: count_r <= count_r + {{(CNT_W-1){1'b0}},1'b1};
                2'b01: count_r <= count_r - {{(CNT_W-1){1'b0}},1'b1};
                default: count_r <= count_r;
            endcase
        end
    end
endmodule

// Two-entry register FIFO for the wide preprocess configuration record.
// Kept in this always-included source so legacy directed benches see it too.
module bbl_cfg_fifo2 #(
    parameter integer WIDTH = 430
) (
    input wire clk,input wire rst_n,
    input wire in_valid_i,output wire in_ready_o,input wire [WIDTH-1:0] in_data_i,
    input wire in_bad_i,
    output wire out_valid_o,input wire out_ready_i,output wire [WIDTH-1:0] out_data_o,
    output wire out_bad_o,
    output wire [1:0] count_o
);
    // S52: the preprocess producer never needs two queued configurations at
    // this boundary.  A single registered record preserves the launch order,
    // exact full-workload cadence and metadata alignment while removing the
    // wide tail slot and its muxing.
    reg [WIDTH-1:0] slot0_r;
    reg valid0_r;
    reg bad0_r;
    wire pop_w=valid0_r&&out_ready_i;
    wire push_w=in_valid_i&&in_ready_o;
    assign in_ready_o=!valid0_r||pop_w;
    assign out_valid_o=valid0_r;
    assign out_data_o=slot0_r;
    assign out_bad_o=bad0_r;
    assign count_o={1'b0,valid0_r};
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            slot0_r<=0;valid0_r<=0;bad0_r<=1'b0;
        end else begin
            case({push_w,pop_w})
                2'b10: begin slot0_r<=in_data_i;valid0_r<=1'b1;bad0_r<=in_bad_i;end
                2'b01: valid0_r<=1'b0;
                2'b11: begin slot0_r<=in_data_i;valid0_r<=1'b1;bad0_r<=in_bad_i;end
                default: begin end
            endcase
        end
    end
endmodule
