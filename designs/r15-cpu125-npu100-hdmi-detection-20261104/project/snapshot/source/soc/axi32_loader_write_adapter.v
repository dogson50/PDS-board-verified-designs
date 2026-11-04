// SPDX-License-Identifier: BSD-3-Clause
// Convert one byte commit from the UART loader into a normal single-beat
// 32-bit AXI write.  The write then follows the same D-AXI path as a CPU
// store: soc_interconnect -> Dmemory_subsystem -> Boot SRAM or DDR DMA.
//
// The loader is deliberately backpressured.  It holds a commit request until
// this adapter is idle, and the adapter keeps AW/W stable until each channel
// handshakes.  This avoids adding a third write port to soc_boot_sram and
// keeps that RAM inferable as dual-read/single-write storage.
module axi32_loader_write_adapter #(
    parameter integer ADDR_WIDTH = 14
) (
    input  wire        clk_i,
    input  wire        rst_i,

    input  wire        loader_valid_i,
    output wire        loader_ready_o,
    input  wire [3:0]  loader_we_i,
    input  wire [ADDR_WIDTH-1:0] loader_addr_i,
    input  wire [31:0] loader_wdata_i,

    output wire        busy_o,
    output wire        awvalid_o,
    input  wire        awready_i,
    output wire [31:0] awaddr_o,
    output wire [3:0]  awid_o,
    output wire [7:0]  awlen_o,
    output wire [2:0]  awsize_o,
    output wire [1:0]  awburst_o,
    output wire        awlock_o,
    output wire [3:0]  awcache_o,
    output wire [2:0]  awprot_o,
    output wire [3:0]  awqos_o,
    output wire [3:0]  awregion_o,

    output wire        wvalid_o,
    input  wire        wready_i,
    output wire [31:0] wdata_o,
    output wire [3:0]  wstrb_o,
    output wire        wlast_o,

    input  wire        bvalid_i,
    output wire        bready_o,
    input  wire [1:0]  bresp_i,
    input  wire [3:0]  bid_i,
    output wire        error_o
);
    localparam [1:0] ST_IDLE = 2'd0, ST_SEND = 2'd1, ST_RESP = 2'd2;

    reg [1:0] state_q;
    reg aw_done_q, w_done_q;
    reg [31:0] addr_q, data_q;
    reg [3:0]  we_q;

    wire aw_hs = awvalid_o && awready_i;
    wire w_hs  = wvalid_o && wready_i;
    wire b_hs  = bvalid_i && bready_o;
    wire send_done = (aw_done_q || aw_hs) && (w_done_q || w_hs);

    assign loader_ready_o = (state_q == ST_IDLE);
    assign busy_o = (state_q != ST_IDLE);

    assign awvalid_o = (state_q == ST_SEND) && !aw_done_q;
    assign awaddr_o = addr_q;
    // A reserved ID keeps loader responses distinguishable during debug.
    assign awid_o = 4'hf;
    assign awlen_o = 8'd0;
    assign awsize_o = 3'd2;       // one 32-bit beat
    assign awburst_o = 2'b01;     // INCR
    assign awlock_o = 1'b0;
    assign awcache_o = 4'b0000;
    assign awprot_o = 3'b000;
    assign awqos_o = 4'b0000;
    assign awregion_o = 4'b0000;

    assign wvalid_o = (state_q == ST_SEND) && !w_done_q;
    assign wdata_o = data_q;
    assign wstrb_o = we_q;
    assign wlast_o = 1'b1;

    assign bready_o = (state_q == ST_RESP);
    assign error_o = b_hs && ((bresp_i != 2'b00) || (bid_i != 4'hf));

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            aw_done_q <= 1'b0;
            w_done_q <= 1'b0;
            addr_q <= 32'b0;
            data_q <= 32'b0;
            we_q <= 4'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    aw_done_q <= 1'b0;
                    w_done_q <= 1'b0;
                    if (loader_valid_i) begin
                        addr_q <= {{(30-ADDR_WIDTH){1'b0}}, loader_addr_i, 2'b00};
                        data_q <= loader_wdata_i;
                        we_q <= loader_we_i;
                        state_q <= ST_SEND;
                    end
                end
                ST_SEND: begin
                    if (aw_hs) aw_done_q <= 1'b1;
                    if (w_hs)  w_done_q <= 1'b1;
                    if (send_done) state_q <= ST_RESP;
                end
                ST_RESP: begin
                    if (b_hs) state_q <= ST_IDLE;
                end
                default: state_q <= ST_IDLE;
            endcase
        end
    end

endmodule
