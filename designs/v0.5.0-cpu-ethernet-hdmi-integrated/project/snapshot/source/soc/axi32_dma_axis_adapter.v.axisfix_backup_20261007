// SPDX-License-Identifier: BSD-3-Clause
//
// AXI32 <-> DMA4DDR_ctrl_v1 AXIS adapters.
//
// The CPU cache ports use byte addressed, 32-bit AXI bursts.  DMA4DDR_ctrl_v1
// does not expose an AXI slave; its R2/R3/W1 ports are command-plus-AXIS
// streams.  These small adapters bridge one cache-line transaction at a time:
//
//   CPU AXI AR  -> addr_base/filesize/read_start -> DMA R2 or R3 -> CPU R
//   CPU AXI AW/W -> addr_base/filesize/write_start -> DMA W1 -> CPU B
//
// `addr_base` is a local DDR byte address.  The adapter subtracts the CPU
// window base (normally 0x8000_0000) exactly once.  Boot SRAM accesses are
// routed by Imemory_subsystem/Dmemory_subsystem and never enter this file.
//
// The DMA controller's R2 and R3 streams are configured as 32 bits in the
// board top.  The adapter remains parameterized so a future wider channel can
// use the same module.  W1 is a 32-bit input stream and has no TLAST pin;
// completion is reported by O_W1_done, represented here by dma_done_i.

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Read adapter: one CPU AXI read burst to one DMA R2/R3 transfer.
// ---------------------------------------------------------------------------
module axi32_dma_read_adapter #(
    parameter [31:0] CPU_DDR_BASE_ADDR = 32'h8000_0000,
    parameter integer DMA_DATA_WIDTH = 32,
    parameter integer MAX_CPU_BEATS = 16
) (
    input  wire        clk_i,
    input  wire        rst_i,

    input  wire        cpu_arvalid_i,
    output wire        cpu_arready_o,
    input  wire [31:0] cpu_araddr_i,
    input  wire [3:0]  cpu_arid_i,
    input  wire [7:0]  cpu_arlen_i,
    input  wire [2:0]  cpu_arsize_i,
    input  wire [1:0]  cpu_arburst_i,
    output wire        cpu_rvalid_o,
    input  wire        cpu_rready_i,
    output wire [31:0] cpu_rdata_o,
    output wire [1:0]  cpu_rresp_o,
    output wire [3:0]  cpu_rid_o,
    output wire        cpu_rlast_o,

    output wire [31:0] dma_addr_base_o,
    output wire [31:0] dma_filesize_o,
    output wire        dma_read_start_o,
    input  wire        dma_tvalid_i,
    output wire        dma_tready_o,
    input  wire [DMA_DATA_WIDTH-1:0] dma_tdata_i,
    input  wire        dma_tlast_i
);
    localparam [1:0] ST_IDLE = 2'd0;
    localparam [1:0] ST_WAIT = 2'd1;
    localparam [1:0] ST_OUT  = 2'd2;
    localparam [1:0] ST_ERR  = 2'd3;

    reg [1:0] state_q;
    reg [3:0] id_q;
    reg [7:0] beats_left_q;
    reg [7:0] dma_words_left_q;
    reg [7:0] err_beats_left_q;
    reg [31:0] dma_addr_q;
    reg [31:0] dma_filesize_q;
    reg [DMA_DATA_WIDTH-1:0] data_q;
    reg data_valid_q;
    reg lane_q;
    reg error_q;
    reg dma_start_q;

    wire [8:0] cpu_beats = {1'b0, cpu_arlen_i} + 9'd1;
    wire valid_size = (cpu_arsize_i == 3'd2);
    wire valid_burst = (cpu_arburst_i == 2'b01);
    wire valid_align = (cpu_araddr_i[1:0] == 2'b00);
    wire valid_count = (cpu_beats <= MAX_CPU_BEATS) &&
                       ((DMA_DATA_WIDTH != 64) || (cpu_beats[0] == 1'b0));
    wire ar_ok = valid_size && valid_burst && valid_align && valid_count;
    wire ar_hs = cpu_arvalid_i && cpu_arready_o;

    assign cpu_arready_o = (state_q == ST_IDLE);
    assign dma_addr_base_o = dma_addr_q;
    assign dma_filesize_o = dma_filesize_q;
    assign dma_read_start_o = dma_start_q;
    // The DMA FIFO is back-pressured while a received word is being
    // unpacked.  This is intentional: no data is dropped when CPU RREADY is
    // stalled by the cache.
    assign dma_tready_o = (state_q == ST_WAIT) && !data_valid_q;

    assign cpu_rvalid_o = (state_q == ST_OUT) ? data_valid_q :
                          (state_q == ST_ERR);
    // Keep the two width cases in separate generate branches.  A run-time
    // ternary still makes PDS/ModelSim elaborate data_q[63:32] for the
    // 32-bit R2 instance and produces a misleading out-of-range warning.
    generate
        if (DMA_DATA_WIDTH == 64) begin : gen_read_data64
            assign cpu_rdata_o = (state_q == ST_OUT) ?
                                  (lane_q ? data_q[63:32] : data_q[31:0]) :
                                  32'b0;
        end else begin : gen_read_data32
            assign cpu_rdata_o = (state_q == ST_OUT) ? data_q[31:0] : 32'b0;
        end
    endgenerate
    assign cpu_rresp_o = (state_q == ST_OUT) ? (error_q ? 2'b10 : 2'b00) :
                         2'b11; // DECERR for an invalid AXI request
    assign cpu_rid_o = id_q;
    assign cpu_rlast_o = (state_q == ST_OUT) ? (beats_left_q == 8'd1) :
                         (err_beats_left_q == 8'd1);

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            id_q <= 4'd0;
            beats_left_q <= 8'd0;
            dma_words_left_q <= 8'd0;
            err_beats_left_q <= 8'd0;
            dma_addr_q <= 32'd0;
            dma_filesize_q <= 32'd0;
            data_q <= {DMA_DATA_WIDTH{1'b0}};
            data_valid_q <= 1'b0;
            lane_q <= 1'b0;
            error_q <= 1'b0;
            dma_start_q <= 1'b0;
        end else begin
            dma_start_q <= 1'b0;

            if (state_q == ST_IDLE) begin
                data_valid_q <= 1'b0;
                if (ar_hs) begin
                    id_q <= cpu_arid_i;
                    if (ar_ok) begin
                        beats_left_q <= cpu_beats[7:0];
                        dma_words_left_q <= (DMA_DATA_WIDTH == 64) ?
                                            ((cpu_beats[8:1])) : cpu_beats[7:0];
                        dma_addr_q <= cpu_araddr_i - CPU_DDR_BASE_ADDR;
                        dma_filesize_q <= (DMA_DATA_WIDTH == 64) ?
                                          ((cpu_beats + 1'b1) >> 1) : cpu_beats;
                        error_q <= 1'b0;
                        lane_q <= 1'b0;
                        dma_start_q <= 1'b1;
                        state_q <= ST_WAIT;
                    end else begin
                        // Unsupported bursts are terminated with one
                        // DECERR beat.  In particular, ARLEN=8'hff would
                        // represent 256 beats and cannot be represented by
                        // the compact eight-bit error counter.
                        err_beats_left_q <= 8'd1;
                        state_q <= ST_ERR;
                    end
                end
            end else if (state_q == ST_WAIT) begin
                if (dma_tvalid_i && dma_tready_o) begin
                    data_q <= dma_tdata_i;
                    data_valid_q <= 1'b1;
                    lane_q <= 1'b0;
                    if (dma_words_left_q != 0)
                        dma_words_left_q <= dma_words_left_q - 1'b1;
                    // TLAST is checked at the DMA-word boundary.  A bad
                    // TLAST produces SLVERR while still draining the AXI
                    // burst, making the failure visible to software.
                    if (dma_tlast_i != (dma_words_left_q == 8'd1))
                        error_q <= 1'b1;
                    state_q <= ST_OUT;
                end
            end else if (state_q == ST_OUT) begin
                if (data_valid_q && cpu_rready_i) begin
                    data_valid_q <= 1'b0;
                    if (DMA_DATA_WIDTH == 64 && !lane_q) begin
                        // A wider (64-bit) configuration supplies two CPU words.
                        lane_q <= 1'b1;
                        beats_left_q <= beats_left_q - 1'b1;
                        data_valid_q <= 1'b1;
                    end else if (beats_left_q == 8'd1) begin
                        beats_left_q <= 8'd0;
                        state_q <= ST_IDLE;
                    end else begin
                        beats_left_q <= beats_left_q - 1'b1;
                        lane_q <= 1'b0;
                        state_q <= ST_WAIT;
                    end
                end
            end else begin // ST_ERR
                if (cpu_rready_i) begin
                    if (err_beats_left_q == 8'd1) begin
                        err_beats_left_q <= 8'd0;
                        state_q <= ST_IDLE;
                    end else begin
                        err_beats_left_q <= err_beats_left_q - 1'b1;
                    end
                end
            end
        end
    end
endmodule

// ---------------------------------------------------------------------------
// Write adapter: one CPU AXI write burst to DMA W1.
// ---------------------------------------------------------------------------
module axi32_dma_write_adapter #(
    parameter [31:0] CPU_DDR_BASE_ADDR = 32'h8000_0000,
    parameter integer MAX_CPU_BEATS = 16
) (
    input  wire        clk_i,
    input  wire        rst_i,

    input  wire        cpu_awvalid_i,
    output wire        cpu_awready_o,
    input  wire [31:0] cpu_awaddr_i,
    input  wire [3:0]  cpu_awid_i,
    input  wire [7:0]  cpu_awlen_i,
    input  wire [2:0]  cpu_awsize_i,
    input  wire [1:0]  cpu_awburst_i,
    input  wire        cpu_wvalid_i,
    output wire        cpu_wready_o,
    input  wire [31:0] cpu_wdata_i,
    input  wire [3:0]  cpu_wstrb_i,
    input  wire        cpu_wlast_i,
    output wire        cpu_bvalid_o,
    input  wire        cpu_bready_i,
    output wire [1:0]  cpu_bresp_o,
    output wire [3:0]  cpu_bid_o,

    output wire [31:0] dma_addr_base_o,
    output wire [31:0] dma_filesize_o,
    output wire        dma_write_start_o,
    output wire        dma_tvalid_o,
    input  wire        dma_tready_i,
    output wire [31:0] dma_tdata_o,
    input  wire        dma_done_i
);
    localparam [2:0] ST_IDLE = 3'd0;
    localparam [2:0] ST_COLLECT = 3'd1;
    localparam [2:0] ST_SEND = 3'd2;
    localparam [2:0] ST_RESP = 3'd3;
    localparam [2:0] ST_ERROR = 3'd4;

    reg [2:0] state_q;
    reg [3:0] id_q;
    reg [8:0] expected_q;
    reg [8:0] collect_q;
    reg [8:0] sent_q;
    reg [31:0] dma_addr_q;
    reg [31:0] dma_filesize_q;
    reg [31:0] data_mem [0:MAX_CPU_BEATS-1];
    reg request_error_q;
    reg dma_start_q;
    integer k;

    wire [8:0] aw_beats = {1'b0, cpu_awlen_i} + 9'd1;
    wire aw_ok = (cpu_awsize_i == 3'd2) &&
                 (cpu_awburst_i == 2'b01) &&
                 (cpu_awaddr_i[1:0] == 2'b00) &&
                 (aw_beats <= MAX_CPU_BEATS);
    wire aw_hs = cpu_awvalid_i && cpu_awready_o;
    wire w_hs = cpu_wvalid_i && cpu_wready_o;
    wire final_w = (collect_q + 1'b1 >= expected_q);

    assign cpu_awready_o = (state_q == ST_IDLE);
    // We consume the complete AXI burst before asserting DMA start.  This
    // permits rejecting partial WSTRB without ever writing corrupted bytes
    // through W1, whose interface has no byte strobe.
    assign cpu_wready_o = (state_q == ST_COLLECT);
    assign dma_addr_base_o = dma_addr_q;
    assign dma_filesize_o = dma_filesize_q;
    assign dma_write_start_o = dma_start_q;
    assign dma_tvalid_o = (state_q == ST_SEND) &&
                          !request_error_q && (sent_q < expected_q);
    assign dma_tdata_o = (sent_q < MAX_CPU_BEATS) ? data_mem[sent_q] : 32'd0;
    assign cpu_bvalid_o = (state_q == ST_RESP) || (state_q == ST_ERROR);
    assign cpu_bresp_o = (state_q == ST_RESP) ? 2'b00 : 2'b10;
    assign cpu_bid_o = id_q;

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            id_q <= 4'd0;
            expected_q <= 9'd0;
            collect_q <= 9'd0;
            sent_q <= 9'd0;
            dma_addr_q <= 32'd0;
            dma_filesize_q <= 32'd0;
            request_error_q <= 1'b0;
            dma_start_q <= 1'b0;
            for (k = 0; k < MAX_CPU_BEATS; k = k + 1)
                data_mem[k] <= 32'd0;
        end else begin
            dma_start_q <= 1'b0;

            if (state_q == ST_IDLE) begin
                if (aw_hs) begin
                    id_q <= cpu_awid_i;
                    expected_q <= aw_beats;
                    collect_q <= 9'd0;
                    sent_q <= 9'd0;
                    dma_addr_q <= cpu_awaddr_i - CPU_DDR_BASE_ADDR;
                    dma_filesize_q <= aw_beats;
                    request_error_q <= !aw_ok;
                    state_q <= ST_COLLECT;
                end
            end else if (state_q == ST_COLLECT) begin
                if (w_hs) begin
                    if ((collect_q < MAX_CPU_BEATS) && aw_ok)
                        data_mem[collect_q] <= cpu_wdata_i;
                    if (cpu_wstrb_i != 4'b1111)
                        request_error_q <= 1'b1;
                    if (cpu_wlast_i != final_w)
                        request_error_q <= 1'b1;

                    if (final_w) begin
                        if (request_error_q || (cpu_wstrb_i != 4'b1111) ||
                            (cpu_wlast_i != final_w) || !aw_ok) begin
                            state_q <= ST_ERROR;
                        end else begin
                            sent_q <= 9'd0;
                            dma_start_q <= 1'b1;
                            state_q <= ST_SEND;
                        end
                    end else begin
                        collect_q <= collect_q + 1'b1;
                    end
                end
            end else if (state_q == ST_SEND) begin
                if (dma_tvalid_o && dma_tready_i)
                    sent_q <= sent_q + 1'b1;

                // O_W1_done is generated after the DMA FIFO and DDR write
                // transaction drain.  Require all words to have been
                // accepted locally before exposing the AXI B response.
                if (dma_done_i &&
                    ((sent_q >= expected_q) ||
                     ((dma_tvalid_o && dma_tready_i) &&
                      (sent_q + 1'b1 >= expected_q))))
                    state_q <= ST_RESP;
            end else if ((state_q == ST_RESP) || (state_q == ST_ERROR)) begin
                if (cpu_bready_i)
                    state_q <= ST_IDLE;
            end
        end
    end
endmodule
