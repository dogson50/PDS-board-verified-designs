// SPDX-License-Identifier: BSD-3-Clause
// CPU instruction storage endpoint.
//
// Boot addresses use the shared dual-port Boot SRAM.  CPU DDR addresses are
// converted into one DMA R3 command plus a 32-bit AXIS stream; this module no
// longer contains a direct 256-bit DDR AXI master.  The AXI32/DMA conversion
// is kept in axi32_dma_axis_adapter so the board DMA controller remains the
// only block connected to the physical DDR controller.
`include "soc_address_map.vh"

module Imemory_subsystem #(
    parameter [31:0] CPU_DDR_BASE_ADDR  = `SOC_CPU_DDR_BASE_ADDR,
    parameter [31:0] CPU_DDR_LIMIT_ADDR = `SOC_CPU_DDR_LIMIT_ADDR
) (
    input wire clk_i, input wire rst_i, input wire ddr_init_done_i,

    input wire cpu_awvalid_i, output wire cpu_awready_o,
    input wire [31:0] cpu_awaddr_i, input wire [3:0] cpu_awid_i,
    input wire [7:0] cpu_awlen_i, input wire [2:0] cpu_awsize_i,
    input wire [1:0] cpu_awburst_i,
    input wire cpu_wvalid_i, output wire cpu_wready_o,
    input wire [31:0] cpu_wdata_i, input wire [3:0] cpu_wstrb_i,
    input wire cpu_wlast_i, output wire cpu_bvalid_o,
    input wire cpu_bready_i, output wire [1:0] cpu_bresp_o,
    output wire [3:0] cpu_bid_o,
    input wire cpu_arvalid_i, output wire cpu_arready_o,
    input wire [31:0] cpu_araddr_i, input wire [3:0] cpu_arid_i,
    input wire [7:0] cpu_arlen_i, input wire [2:0] cpu_arsize_i,
    input wire [1:0] cpu_arburst_i,
    output wire cpu_rvalid_o, input wire cpu_rready_i,
    output wire [31:0] cpu_rdata_o, output wire [1:0] cpu_rresp_o,
    output wire [3:0] cpu_rid_o, output wire cpu_rlast_o,

    // Shared Boot SRAM I-read port.
    output wire boot_arvalid_o, input wire boot_arready_i,
    output wire [31:0] boot_araddr_o, output wire [3:0] boot_arid_o,
    output wire [7:0] boot_arlen_o, output wire [2:0] boot_arsize_o,
    output wire [1:0] boot_arburst_o,
    input wire boot_rvalid_i, output wire boot_rready_o,
    input wire [31:0] boot_rdata_i, input wire [1:0] boot_rresp_i,
    input wire [3:0] boot_rid_i, input wire boot_rlast_i,

    // DMA4DDR_ctrl_v1 R3 command and 32-bit AXIS read stream.
    output wire [31:0] dma_r3_addr_base_o,
    output wire [31:0] dma_r3_filesize_o,
    output wire dma_r3_read_start_o,
    input wire dma_r3_tvalid_i,
    output wire dma_r3_tready_o,
    input wire [31:0] dma_r3_tdata_i,
    input wire dma_r3_tlast_i
);
    localparam [1:0] ST_IDLE = 2'd0, ST_BOOT = 2'd1,
                     ST_DMA  = 2'd2, ST_ERR = 2'd3;
    reg [1:0] state_q;
    reg [7:0] err_beats_q;
    reg [3:0] err_id_q;

    wire boot_window = (cpu_araddr_i >= `SOC_BOOT_BASE_ADDR) &&
                       (cpu_araddr_i <= `SOC_BOOT_LIMIT_ADDR);
    wire ddr_window = (cpu_araddr_i >= CPU_DDR_BASE_ADDR) &&
                      (cpu_araddr_i <= CPU_DDR_LIMIT_ADDR);
    wire dma_arready;
    wire dma_rvalid, dma_rlast;
    wire [31:0] dma_rdata;
    wire [1:0] dma_rresp;
    wire [3:0] dma_rid;
    wire dma_ar_hs = cpu_arvalid_i && ddr_window && ddr_init_done_i &&
                     (state_q == ST_IDLE) && dma_arready;
    wire boot_ar_hs = boot_arvalid_o && boot_arready_i;
    wire err_ar_hs = (state_q == ST_IDLE) && cpu_arvalid_i &&
                     !boot_window && !ddr_window;

    // I-cache writes are intentionally inactive.
    assign cpu_awready_o = 1'b0;
    assign cpu_wready_o = 1'b0;
    assign cpu_bvalid_o = 1'b0;
    assign cpu_bresp_o = 2'b11;
    assign cpu_bid_o = 4'b0;

    assign boot_arvalid_o = (state_q == ST_IDLE) && cpu_arvalid_i &&
                            boot_window;
    assign boot_araddr_o = cpu_araddr_i;
    assign boot_arid_o = cpu_arid_i;
    assign boot_arlen_o = cpu_arlen_i;
    assign boot_arsize_o = cpu_arsize_i;
    assign boot_arburst_o = cpu_arburst_i;
    assign cpu_arready_o = (state_q == ST_IDLE) ?
                           (boot_window ? boot_arready_i :
                            ddr_window ? (ddr_init_done_i ? dma_arready : 1'b0) :
                            1'b1) : 1'b0;

    assign boot_rready_o = (state_q == ST_BOOT) && cpu_rready_i;
    assign cpu_rvalid_o = (state_q == ST_BOOT) ? boot_rvalid_i :
                          (state_q == ST_DMA) ? dma_rvalid :
                          (state_q == ST_ERR);
    assign cpu_rdata_o = (state_q == ST_BOOT) ? boot_rdata_i :
                         (state_q == ST_DMA) ? dma_rdata : 32'b0;
    assign cpu_rresp_o = (state_q == ST_BOOT) ? boot_rresp_i :
                         (state_q == ST_DMA) ? dma_rresp : 2'b11;
    assign cpu_rid_o = (state_q == ST_BOOT) ? boot_rid_i :
                       (state_q == ST_DMA) ? dma_rid : err_id_q;
    assign cpu_rlast_o = (state_q == ST_BOOT) ? boot_rlast_i :
                         (state_q == ST_DMA) ? dma_rlast :
                         (err_beats_q == 8'd1);

    axi32_dma_read_adapter #(
        .CPU_DDR_BASE_ADDR(CPU_DDR_BASE_ADDR),
        .DMA_DATA_WIDTH(32), .MAX_CPU_BEATS(16)
    ) u_r3_adapter (
        .clk_i(clk_i), .rst_i(rst_i),
        .cpu_arvalid_i(cpu_arvalid_i && (state_q == ST_IDLE) && ddr_window &&
                       ddr_init_done_i),
        .cpu_arready_o(dma_arready), .cpu_araddr_i(cpu_araddr_i),
        .cpu_arid_i(cpu_arid_i), .cpu_arlen_i(cpu_arlen_i),
        .cpu_arsize_i(cpu_arsize_i), .cpu_arburst_i(cpu_arburst_i),
        .cpu_rvalid_o(dma_rvalid), .cpu_rready_i(cpu_rready_i),
        .cpu_rdata_o(dma_rdata), .cpu_rresp_o(dma_rresp),
        .cpu_rid_o(dma_rid), .cpu_rlast_o(dma_rlast),
        .dma_addr_base_o(dma_r3_addr_base_o),
        .dma_filesize_o(dma_r3_filesize_o),
        .dma_read_start_o(dma_r3_read_start_o),
        .dma_tvalid_i(dma_r3_tvalid_i), .dma_tready_o(dma_r3_tready_o),
        .dma_tdata_i(dma_r3_tdata_i), .dma_tlast_i(dma_r3_tlast_i)
    );

    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            state_q <= ST_IDLE;
            err_beats_q <= 8'd0;
            err_id_q <= 4'd0;
        end else if (state_q == ST_IDLE) begin
            if (boot_ar_hs)
                state_q <= ST_BOOT;
            else if (dma_ar_hs)
                state_q <= ST_DMA;
            else if (err_ar_hs) begin
                state_q <= ST_ERR;
                err_beats_q <= 8'd1;
                err_id_q <= cpu_arid_i;
            end
        end else if (state_q == ST_BOOT) begin
            if (boot_rvalid_i && cpu_rready_i && boot_rlast_i)
                state_q <= ST_IDLE;
        end else if (state_q == ST_DMA) begin
            if (dma_rvalid && cpu_rready_i && dma_rlast)
                state_q <= ST_IDLE;
        end else if (state_q == ST_ERR) begin
            if (cpu_rready_i) begin
                if (err_beats_q == 8'd1) begin
                    err_beats_q <= 8'd0;
                    state_q <= ST_IDLE;
                end else
                    err_beats_q <= err_beats_q - 1'b1;
            end
        end
    end
endmodule
