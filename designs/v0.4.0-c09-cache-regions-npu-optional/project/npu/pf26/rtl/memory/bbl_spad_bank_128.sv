`timescale 1ns/1ps
module bbl_spad_bank_128 #(
    parameter integer DEPTH = 256,
    parameter integer ADDR_W = (DEPTH <= 2) ? 1 : $clog2(DEPTH)
) (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 host_valid_i,
    output wire                 host_ready_o,
    input  wire                 host_write_i,
    input  wire [ADDR_W-1:0]    host_row_i,
    input  wire                 host_half_i,
    input  wire [63:0]          host_wdata_i,
    input  wire [7:0]           host_wstrb_i,
    output reg                  host_rvalid_o,
    output wire [63:0]          host_rdata_o,

    input  wire                 local_rd_valid_i,
    output wire                 local_rd_ready_o,
    input  wire [ADDR_W-1:0]    local_rd_row_i,
    output reg                  local_rd_rvalid_o,
    output wire [127:0]         local_rd_rdata_o,

    input  wire                 local_wr_valid_i,
    output wire                 local_wr_ready_o,
    input  wire [ADDR_W-1:0]    local_wr_row_i,
    input  wire [127:0]         local_wr_data_i,
    input  wire [15:0]          local_wr_strb_i
);
    wire [63:0] port_a_lo_rdata_w,port_a_hi_rdata_w;
    wire [63:0] port_b_lo_rdata_w,port_b_hi_rdata_w;
    reg host_half_r;

    // Port A is shared by the narrow DMA host and the 128-bit local writer.
    // A registered local write has priority, so it can retire every cycle;
    // the host observes ordinary ready/valid backpressure only on that bank.
    // Port B is reserved for the 128-bit local reader.  Consequently an
    // in-place post operation can read row N+1 while row N is written back.
    wire local_wr_fire_w = local_wr_valid_i && local_wr_ready_o;
    wire host_fire_w = host_valid_i && host_ready_o;
    wire local_rd_fire_w = local_rd_valid_i && local_rd_ready_o;

    assign local_wr_ready_o = rst_n;
    assign local_rd_ready_o = rst_n;
    assign host_ready_o = rst_n && !local_wr_valid_i;
    assign host_rdata_o = host_half_r ? port_a_hi_rdata_w : port_a_lo_rdata_w;
    assign local_rd_rdata_o = {port_b_hi_rdata_w,port_b_lo_rdata_w};

    wire [ADDR_W-1:0] port_a_row_w = local_wr_fire_w ? local_wr_row_i : host_row_i;
    wire [63:0] port_a_lo_wdata_w = local_wr_fire_w ? local_wr_data_i[63:0] : host_wdata_i;
    wire [63:0] port_a_hi_wdata_w = local_wr_fire_w ? local_wr_data_i[127:64] : host_wdata_i;
    wire [7:0] port_a_lo_we_w = local_wr_fire_w ? local_wr_strb_i[7:0] :
        ((host_fire_w && host_write_i && !host_half_i) ? host_wstrb_i : 8'h00);
    wire [7:0] port_a_hi_we_w = local_wr_fire_w ? local_wr_strb_i[15:8] :
        ((host_fire_w && host_write_i && host_half_i) ? host_wstrb_i : 8'h00);

    bbl_spad_lane64_tdp #(.DEPTH(DEPTH),.ADDR_W(ADDR_W)) u_lane_lo (
        .clk(clk),
        .a_en_i(local_wr_fire_w || (host_fire_w && !host_half_i)),
        .a_we_i(port_a_lo_we_w),
        .a_addr_i(port_a_row_w),.a_wdata_i(port_a_lo_wdata_w),.a_rdata_o(port_a_lo_rdata_w),
        .b_en_i(local_rd_fire_w),.b_we_i(8'h00),
        .b_addr_i(local_rd_row_i),.b_wdata_i(64'b0),.b_rdata_o(port_b_lo_rdata_w)
    );
    bbl_spad_lane64_tdp #(.DEPTH(DEPTH),.ADDR_W(ADDR_W)) u_lane_hi (
        .clk(clk),
        .a_en_i(local_wr_fire_w || (host_fire_w && host_half_i)),
        .a_we_i(port_a_hi_we_w),
        .a_addr_i(port_a_row_w),.a_wdata_i(port_a_hi_wdata_w),.a_rdata_o(port_a_hi_rdata_w),
        .b_en_i(local_rd_fire_w),.b_we_i(8'h00),
        .b_addr_i(local_rd_row_i),.b_wdata_i(64'b0),.b_rdata_o(port_b_hi_rdata_w)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            host_rvalid_o <= 1'b0;
            host_half_r <= 1'b0;
        end else begin
            host_rvalid_o <= host_fire_w && !host_write_i;
            if (host_fire_w && !host_write_i) host_half_r <= host_half_i;
        end
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) local_rd_rvalid_o <= 1'b0;
        else local_rd_rvalid_o <= local_rd_fire_w;
    end
endmodule
