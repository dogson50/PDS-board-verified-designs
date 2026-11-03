// SPDX-License-Identifier: BSD-3-Clause
//
// Peripheral endpoint for the CPU D-side AXI fabric.
//
// The CPU/interconnect exposes one full AXI endpoint for the MMIO window.  A
// UART and an SD controller are AXI-Lite-like slaves (no AXI IDs), while the
// CPU still expects the response ID it used for the original transaction.
// This block therefore performs the small amount of protocol adaptation here:
//
//   0x1000_0000 .. 0x1000_0fff : UART (local offset = address[11:0])
//   0x1000_1000 .. 0x1000_1fff : SD   (local offset = address[11:0])
//   0x1000_2000 .. 0x1000_2fff : LED  (local offset = address[11:0])
//
// The region is selected with address[15:12].  Looking at only address[11:0]
// would alias all three blocks, because the block bases are 4 KiB apart.
//
// This module intentionally has one outstanding write and one outstanding read
// at a time.  AW and W are collected independently, as required by AXI.
// The SD side is converted to a no-ID AXI-Lite-like interface internally and
// is consumed by AXI2SD.  The SD pins are therefore owned by this subsystem;
// the board top only needs to expose them and assign their physical pins.

`timescale 1ns / 1ps

module soc_peripheral_subsystem #(
    parameter integer ENABLE_NPU=0,
    parameter [31:0] UART_BASE_ADDR = 32'h1000_0000,
    parameter [31:0] SD_BASE_ADDR   = 32'h1000_1000,
    parameter [31:0] LED_BASE_ADDR  = 32'h1000_2000,
    parameter [31:0] LCD_BASE_ADDR = 32'h1000_6000,
    parameter [31:0] IRQ_BASE_ADDR = 32'h1000_5000,
    // The SD command engine derives its native SD clock from this SoC clock.
    // Keep this explicit so a future clock-rate change cannot silently use
    // the old 125 MHz divider.
    parameter integer SD_CLOCK_HZ   = 125_000_000,
    parameter integer SD_DATA_CLK_HZ = 6_250_000,
    parameter integer SD_IO_PIPELINE = 0
) (
    output wire l2_maint_valid_o,input wire l2_maint_ready_i,
    output wire [1:0] l2_maint_cmd_o,output wire [31:0] l2_maint_addr_o,
    input wire l2_maint_done_i,l2_maint_error_i,
    input  wire        clk_i,
    input  wire        rst_i,             // active high, same as soc_interconnect

    // ------------------------------------------------------------------
    // CPU/interconnect full AXI endpoint.
    // ------------------------------------------------------------------
    input  wire        s_awvalid_i,
    output wire        s_awready_o,
    input  wire [31:0] s_awaddr_i,
    input  wire [3:0]  s_awid_i,
    input  wire [7:0]  s_awlen_i,
    input  wire [2:0]  s_awsize_i,
    input  wire [1:0]  s_awburst_i,
    input  wire        s_awlock_i,
    input  wire [3:0]  s_awcache_i,
    input  wire [2:0]  s_awprot_i,
    input  wire [3:0]  s_awqos_i,
    input  wire [3:0]  s_awregion_i,
    input  wire        s_wvalid_i,
    output wire        s_wready_o,
    input  wire [31:0] s_wdata_i,
    input  wire [3:0]  s_wstrb_i,
    input  wire        s_wlast_i,
    output wire        s_bvalid_o,
    input  wire        s_bready_i,
    output wire [1:0]  s_bresp_o,
    output wire [3:0]  s_bid_o,
    input  wire        s_arvalid_i,
    output wire        s_arready_o,
    input  wire [31:0] s_araddr_i,
    input  wire [3:0]  s_arid_i,
    input  wire [7:0]  s_arlen_i,
    input  wire [2:0]  s_arsize_i,
    input  wire [1:0]  s_arburst_i,
    input  wire        s_arlock_i,
    input  wire [3:0]  s_arcache_i,
    input  wire [2:0]  s_arprot_i,
    input  wire [3:0]  s_arqos_i,
    input  wire [3:0]  s_arregion_i,
    output wire        s_rvalid_o,
    input  wire        s_rready_i,
    output wire [31:0] s_rdata_o,
    output wire [1:0]  s_rresp_o,
    output wire [3:0]  s_rid_o,
    output wire        s_rlast_o,

    // ------------------------------------------------------------------
    // UART physical sideband.  The UART AXI-Lite slave is instantiated here.
    // ------------------------------------------------------------------
    input  wire        uart_rxd_i,
    output wire        uart_txd_o,
    input  wire        uart_tx_ready_i,
    output wire        uart_tx_valid_o,
    output wire [7:0]  uart_tx_data_o,
    input  wire        uart_tx_block_i,
    input  wire        uart_rx_flush_i,
    input  wire        uart_rx_valid_i,
    input  wire [7:0]  uart_rx_data_i,
    output wire        uart_rx_irq_o,

    // SD physical pins.  AXI2SD is instantiated below and consumes the SD
    // region of the CPU MMIO endpoint internally.
    output wire        sd_clk_o,
    inout  wire        sd_cmd_io,
    inout  wire [3:0]  sd_dat_io,
    // Optional socket detect.  The current native host reports card state
    // through CARD_STAT; this input is reserved until the board socket's
    // detect polarity is confirmed.
    input  wire        sd_card_detect_i,
    output wire [3:0]  sd_card_stat_o,
    output wire [1:0]  sd_card_type_o,
    output wire        sd_busy_o,
    output wire        sd_done_o,
    output wire        sd_error_o,

    // Hardware SD -> DDR stream.  The CPU starts it through AXI2SD CSRs;
    // this endpoint only forwards the resulting W2 AXIS channel to the
    // board-level DMA4DDR_ctrl_v1 instance.
    output wire [31:0] sd_dma_addr_base_o,
    output wire [31:0] sd_dma_filesize_o,
    output wire        sd_dma_write_start_o,
    output wire        sd_dma_tvalid_o,
    input  wire        sd_dma_tready_i,
    output wire [31:0] sd_dma_tdata_o,
    output wire [3:0]  sd_dma_tstrb_o,
    input  wire        sd_dma_done_i,
    input  wire        sd_dma_error_i,

    // ------------------------------------------------------------------

    // NPU control endpoint, synchronous to the peripheral/core clock.
    output wire npu_wr_valid_o,input wire npu_wr_ready_i,
    output wire [11:0] npu_wr_addr_o,output wire [31:0] npu_wr_data_o,
    input wire npu_wr_rsp_valid_i,output wire npu_wr_rsp_ready_o,
    output wire npu_rd_valid_o,input wire npu_rd_ready_i,
    output wire [11:0] npu_rd_addr_o,input wire [31:0] npu_rd_data_i,
    input wire npu_rd_rsp_valid_i,output wire npu_rd_rsp_ready_o,
    // LED CSR outputs.
    // ------------------------------------------------------------------
    output wire [7:0]  led_value_o,
    output wire        led_override_o,
    // CPU-controlled ZJY350P20CTG21 / ST7796 8-bit LCD pins.
    output wire        lcd_blk_o, output wire lcd_res_o, output wire lcd_cs_o,
    output wire        lcd_dc_o, output wire lcd_wr_o, output wire lcd_rd_o,
    output wire [7:0]  lcd_d_o,
    input  wire [7:0]  lcd_d_i,
    output wire        lcd_cres_o, output wire lcd_cint_o,
    output wire        lcd_cint_oe_o,
    output wire        lcd_cscl_o, output wire lcd_csda_o,
    input wire [31:0]  irq_pending_i,
    output wire [31:0] irq_clear_o,
    output wire        irq_eoi_o,
    output wire        touch_irq_enable_o,
    output wire [1:0]  touch_irq_mode_o,
    input wire         touch_irq_sample_i, touch_irq_ready_i,
    input wire [63:0] timer_time_i,
    output wire timer_irq_o
);

    
    
    
    
    
    

    localparam [3:0] TARGET_UART=0, TARGET_SD=1, TARGET_LED=2,
        TARGET_NPU=3, TARGET_MAINT=4, TARGET_LCD=5, TARGET_IRQ=6,
        TARGET_TIMER=7, TARGET_BAD=8;

    // The AXI sideband fields are deliberately accepted and discarded.  The
    // current UART and SD register windows are single-beat AXI-Lite-like
    // slaves; bursts are completed with one response and are not forwarded.
    wire unused_sideband = ^{s_awlen_i, s_awsize_i, s_awburst_i, s_awlock_i,
                             s_awcache_i, s_awprot_i, s_awqos_i, s_awregion_i,
                             s_wlast_i, s_arlen_i, s_arsize_i, s_arburst_i,
                             s_arlock_i, s_arcache_i, s_arprot_i, s_arqos_i,
                             s_arregion_i, sd_card_detect_i, uart_rxd_i};

    function [3:0] decode_target;
        input [31:0] addr;
        begin
            // Parameters are retained for board-level remapping.  The default
            // map is selected by the 4 KiB region nibble described above.
            if ((addr[15:12] == UART_BASE_ADDR[15:12]))
                decode_target = TARGET_UART;
            else if ((addr[15:12] == SD_BASE_ADDR[15:12]))
                decode_target = TARGET_SD;
            else if ((addr[15:12] == LED_BASE_ADDR[15:12]))
                decode_target = TARGET_LED;
            else if (ENABLE_NPU!=0 && addr[31:12]==20'h10003)
                decode_target = TARGET_NPU;
            else if(addr[31:12]==20'h10004)
                decode_target = TARGET_MAINT;
            else if(addr[31:12]==LCD_BASE_ADDR[31:12]) decode_target=TARGET_LCD;
            else if(addr[31:12]==IRQ_BASE_ADDR[31:12]) decode_target=TARGET_IRQ;
            else if(addr[31:12]==20'h10007) decode_target=TARGET_TIMER;
            else
                decode_target = TARGET_BAD;
        end
    endfunction

    // ------------------------------------------------------------------
    // UART AXI-Lite-like local wires and the proven UART register block.
    // ------------------------------------------------------------------
    wire       uart_awvalid_r;
    wire       uart_awready_w;
    wire [31:0] uart_awaddr_r;
    wire       uart_wvalid_r;
    wire       uart_wready_w;
    wire [31:0] uart_wdata_r;
    wire [3:0]  uart_wstrb_r;
    wire       uart_bvalid_w;
    wire       uart_bready_r;
    wire [1:0] uart_bresp_w;
    wire       uart_arvalid_r;
    wire       uart_arready_w;
    wire [31:0] uart_araddr_r;
    wire       uart_rvalid_w;
    wire       uart_rready_r;
    wire [31:0] uart_rdata_w;
    wire [1:0]  uart_rresp_w;

    soc_uart_axi u_uart_axi (
        .clk(clk_i), .resetn(!rst_i),
        .s_awaddr(uart_awaddr_r), .s_awvalid(uart_awvalid_r), .s_awready(uart_awready_w),
        .s_wdata(uart_wdata_r), .s_wstrb(uart_wstrb_r),
        .s_wvalid(uart_wvalid_r), .s_wready(uart_wready_w),
        .s_bresp(uart_bresp_w), .s_bvalid(uart_bvalid_w), .s_bready(uart_bready_r),
        .s_araddr(uart_araddr_r), .s_arvalid(uart_arvalid_r), .s_arready(uart_arready_w),
        .s_rdata(uart_rdata_w), .s_rresp(uart_rresp_w),
        .s_rvalid(uart_rvalid_w), .s_rready(uart_rready_r),
        .tx_valid_o(uart_tx_valid_o), .tx_data_o(uart_tx_data_o),
        .tx_ready_i(uart_tx_ready_i), .tx_block_i(uart_tx_block_i),
        .rx_flush_i(uart_rx_flush_i), .rx_valid_i(uart_rx_valid_i),
        .rx_data_i(uart_rx_data_i), .rx_irq_o(uart_rx_irq_o)
    );

    // AXI2SD has the same AXI-Lite-like local protocol as the UART.  Keep its
    // wires private to this subsystem so the CPU-facing endpoint remains a
    // single, ID-bearing AXI interface.
    wire        sd_axi_awvalid_o;
    wire        sd_axi_awready_i;
    wire [31:0] sd_axi_awaddr_o;
    wire        sd_axi_wvalid_o;
    wire        sd_axi_wready_i;
    wire [31:0] sd_axi_wdata_o;
    wire [3:0]  sd_axi_wstrb_o;
    wire        sd_axi_bready_o;
    wire        sd_axi_bvalid_i;
    wire [1:0]  sd_axi_bresp_i;
    wire        sd_axi_arvalid_o;
    wire        sd_axi_arready_i;
    wire [31:0] sd_axi_araddr_o;
    wire        sd_axi_rready_o;
    wire        sd_axi_rvalid_i;
    wire [31:0] sd_axi_rdata_i;
    wire [1:0]  sd_axi_rresp_i;

    AXI2SD #(
        .CLK_FREQ_HZ(SD_CLOCK_HZ), .SD_DATA_CLK_HZ(SD_DATA_CLK_HZ), .SD_IO_PIPELINE(SD_IO_PIPELINE)
    ) u_axi2sd (
        .clk       (clk_i),
        .resetn    (!rst_i),
        .s_awaddr  (sd_axi_awaddr_o),
        .s_awvalid (sd_axi_awvalid_o),
        .s_awready (sd_axi_awready_i),
        .s_wdata   (sd_axi_wdata_o),
        .s_wstrb   (sd_axi_wstrb_o),
        .s_wvalid  (sd_axi_wvalid_o),
        .s_wready  (sd_axi_wready_i),
        .s_bresp   (sd_axi_bresp_i),
        .s_bvalid  (sd_axi_bvalid_i),
        .s_bready  (sd_axi_bready_o),
        .s_araddr  (sd_axi_araddr_o),
        .s_arvalid (sd_axi_arvalid_o),
        .s_arready  (sd_axi_arready_i),
        .s_rdata   (sd_axi_rdata_i),
        .s_rresp   (sd_axi_rresp_i),
        .s_rvalid  (sd_axi_rvalid_i),
        .s_rready  (sd_axi_rready_o),
        .sdclk     (sd_clk_o),
        .sdcmd     (sd_cmd_io),
        .sddat     (sd_dat_io),
        .card_stat_o(sd_card_stat_o),
        .card_type_o(sd_card_type_o),
        .busy_o    (sd_busy_o),
        .done_o    (sd_done_o),
        .error_o   (sd_error_o),
        .dma_addr_base_o   (sd_dma_addr_base_o),
        .dma_filesize_o    (sd_dma_filesize_o),
        .dma_write_start_o (sd_dma_write_start_o),
        .dma_tvalid_o      (sd_dma_tvalid_o),
        .dma_tready_i      (sd_dma_tready_i),
        .dma_tdata_o       (sd_dma_tdata_o),
        .dma_tstrb_o       (sd_dma_tstrb_o),
        .dma_done_i        (sd_dma_done_i),
        .dma_error_i       (sd_dma_error_i)
    );

    // ------------------------------------------------------------------
    // Write path: independently collect AW and W, then issue both local
    // channels and hold the transaction until its response is available.
    // ------------------------------------------------------------------
    reg        wr_aw_hold_r, wr_w_hold_r;
    reg        wr_aw_sent_r, wr_w_sent_r;
    reg        wr_bvalid_r, wr_internal_done_r;
    reg [31:0] wr_addr_r, wr_wdata_r;
    reg [3:0]  wr_wstrb_r, wr_id_r;
    reg [3:0] wr_target_r;reg [1:0] wr_bresp_r;
    // This predicate owns exactly the same accepted AW as wr_target_r.
    // Keeping the decoded bit avoids a target-code LUT on the SD write
    // request/commit/FIFO-clear cone; AW/W ordering and latency are unchanged.
    reg wr_sd_selected_q /* synthesis syn_preserve=1 syn_keep=1 */;

    wire wr_complete = wr_aw_hold_r && wr_w_hold_r;
    (* syn_preserve=1 *) reg wr_sd_issue_q;
    always @(posedge clk_i) begin
        if (rst_i || (wr_bvalid_r && s_bready_i)) wr_sd_issue_q<=1'b0;
        else if (s_awvalid_i && s_awready_o)
            wr_sd_issue_q<=(decode_target(s_awaddr_i)==TARGET_SD) &&
                (wr_w_hold_r || (s_wvalid_i && s_wready_o));
        else if (s_wvalid_i && s_wready_o)
            wr_sd_issue_q<=wr_aw_hold_r && wr_sd_selected_q;
    end
    wire wr_local_done = wr_aw_sent_r && wr_w_sent_r;
    wire wr_uart_selected = (wr_target_r == TARGET_UART);
    wire wr_sd_selected   = wr_sd_selected_q;

    assign s_awready_o = !wr_aw_hold_r && !wr_bvalid_r;
    assign s_wready_o  = !wr_w_hold_r  && !wr_bvalid_r;
    assign s_bvalid_o  = wr_bvalid_r;
    assign s_bresp_o   = wr_bresp_r;
    assign s_bid_o     = wr_id_r;

    assign uart_awvalid_r = wr_complete && wr_uart_selected && !wr_aw_sent_r;
    assign uart_awaddr_r  = {20'd0, wr_addr_r[11:0]};
    assign uart_wvalid_r  = wr_complete && wr_uart_selected && !wr_w_sent_r;
    assign uart_wdata_r   = wr_wdata_r;
    assign uart_wstrb_r   = wr_wstrb_r;
    assign uart_bready_r  = wr_local_done && wr_uart_selected && !wr_bvalid_r;

    assign sd_axi_awvalid_o = wr_sd_issue_q && !wr_aw_sent_r;
    assign sd_axi_awaddr_o  = {20'd0, wr_addr_r[11:0]};
    assign sd_axi_wvalid_o = wr_sd_issue_q && !wr_w_sent_r;
    assign sd_axi_wdata_o   = wr_wdata_r;
    assign sd_axi_wstrb_o   = wr_wstrb_r;
    assign sd_axi_bready_o  = wr_local_done && wr_sd_selected && !wr_bvalid_r;

    // ------------------------------------------------------------------
    // Read path: one outstanding read; local responses have their request ID
    // restored at the CPU-facing boundary.
    // ------------------------------------------------------------------
    reg        rd_active_r, rd_sent_r, rd_rvalid_r, rd_internal_done_r;
    reg [31:0] rd_addr_r, rd_rdata_r;
    reg [15:0] rd_offset_q;
    integer offset_index;
    always @(posedge clk_i) begin
        if(rst_i) rd_offset_q<=0;
        else if(s_arvalid_i && s_arready_o)
            for(offset_index=0;offset_index<16;offset_index=offset_index+1)
                rd_offset_q[offset_index] <= (s_araddr_i[11:0]==12'(offset_index*4));
    end
    reg [3:0]  rd_id_r;
    reg [3:0] rd_target_r;reg [1:0] rd_rresp_r;
    wire       rd_uart_selected = (rd_target_r == TARGET_UART);
    wire       rd_sd_selected   = (rd_target_r == TARGET_SD);

    assign s_arready_o = !rd_active_r && !rd_rvalid_r;
    assign s_rvalid_o  = rd_rvalid_r;
    assign s_rdata_o   = rd_rdata_r;
    assign s_rresp_o   = rd_rresp_r;
    assign s_rid_o     = rd_id_r;
    assign s_rlast_o   = rd_rvalid_r;

    assign uart_arvalid_r = rd_active_r && rd_uart_selected && !rd_sent_r;
    assign uart_araddr_r  = {20'd0, rd_addr_r[11:0]};
    assign uart_rready_r  = rd_sent_r && rd_uart_selected && !rd_rvalid_r;
    assign sd_axi_arvalid_o = rd_active_r && rd_sd_selected && !rd_sent_r;
    assign sd_axi_araddr_o  = {20'd0, rd_addr_r[11:0]};
    assign sd_axi_rready_o  = rd_sent_r && rd_sd_selected && !rd_rvalid_r;

    wire wr_npu_selected=(wr_target_r==TARGET_NPU);
    wire rd_npu_selected=(rd_target_r==TARGET_NPU);
    assign npu_wr_valid_o=wr_complete&&wr_npu_selected&&!wr_aw_sent_r&&(wr_wstrb_r==4'hf);
    assign npu_wr_addr_o=wr_addr_r[11:0];
    assign npu_wr_data_o=wr_wdata_r;
    assign npu_wr_rsp_ready_o=wr_aw_sent_r&&wr_npu_selected&&!wr_bvalid_r;
    assign npu_rd_valid_o=rd_active_r&&rd_npu_selected&&!rd_sent_r;
    assign npu_rd_addr_o=rd_addr_r[11:0];
    assign npu_rd_rsp_ready_o=rd_sent_r&&rd_npu_selected&&!rd_rvalid_r;
    wire wr_maint_selected=(wr_target_r==TARGET_MAINT);
    wire rd_maint_selected=(rd_target_r==TARGET_MAINT);
    wire mc_awready,mc_wready,mc_bvalid,mc_arready,mc_rvalid;
    wire [1:0] mc_bresp,mc_rresp;
    wire [31:0] mc_rdata;
    d2el_l2_maint_csr u_l2_maint_csr(
        .clk(clk_i),.reset(rst_i),
        .s_awvalid(wr_complete && wr_maint_selected && !wr_aw_sent_r),.s_awready(mc_awready),.s_awaddr(wr_addr_r[11:0]),
        .s_wvalid(wr_complete && wr_maint_selected && !wr_w_sent_r),.s_wready(mc_wready),.s_wdata(wr_wdata_r),.s_wstrb(wr_wstrb_r),
        .s_bvalid(mc_bvalid),.s_bready(wr_local_done && wr_maint_selected && !wr_bvalid_r),.s_bresp(mc_bresp),
        .s_arvalid(rd_active_r && rd_maint_selected && !rd_sent_r),.s_arready(mc_arready),.s_araddr(rd_addr_r[11:0]),
        .s_rvalid(mc_rvalid),.s_rready(rd_sent_r && rd_maint_selected && !rd_rvalid_r),.s_rdata(mc_rdata),.s_rresp(mc_rresp),
        .maint_valid(l2_maint_valid_o),.maint_ready(l2_maint_ready_i),.maint_cmd(l2_maint_cmd_o),.maint_addr(l2_maint_addr_o),
        .maint_done(l2_maint_done_i),.maint_error(l2_maint_error_i));
    // LED register state.  The override bit lets the board top decide whether
    // this software-controlled value replaces board-local status LEDs.
    reg [7:0] led_value_r;
    reg       led_override_r;
    assign led_value_o    = led_value_r;
    assign led_override_o = led_override_r;

    // Software-generated one-cycle commands for the IRQ controller.
    reg [31:0] irq_clear_r;
    reg        irq_eoi_r;
    assign irq_clear_o = irq_clear_r;
    assign irq_eoi_o   = irq_eoi_r;

    reg lcd_blk_r, lcd_res_r, lcd_cs_r, lcd_dc_r, lcd_wr_r, lcd_rd_r;
    reg [7:0] lcd_d_r;
    reg lcd_cres_r, lcd_cint_r, lcd_cint_oe_r, lcd_cscl_r, lcd_csda_r;
    reg [2:0] touch_irq_ctrl_r;
    assign touch_irq_enable_o = touch_irq_ctrl_r[0];
    assign touch_irq_mode_o = touch_irq_ctrl_r[2:1];
    assign lcd_blk_o=lcd_blk_r; assign lcd_res_o=lcd_res_r;
    assign lcd_cs_o=lcd_cs_r; assign lcd_dc_o=lcd_dc_r;
    assign lcd_wr_o=lcd_wr_r; assign lcd_rd_o=lcd_rd_r;
    assign lcd_d_o=lcd_d_r; assign lcd_cres_o=lcd_cres_r;
    assign lcd_cint_o=lcd_cint_r; assign lcd_cint_oe_o=lcd_cint_oe_r;
    assign lcd_cscl_o=lcd_cscl_r;
    assign lcd_csda_o=lcd_csda_r;

    wire timer_write = wr_complete && !wr_internal_done_r && wr_target_r==TARGET_TIMER;
    wire [31:0] timer_read_data;
    wire [1:0] timer_write_resp, timer_read_resp;
    soc_machine_timer u_machine_timer(
        .clk_i(clk_i), .rst_i(rst_i), .time_i(timer_time_i),
        .wr_valid_i(timer_write), .wr_addr_i(wr_addr_r[11:0]),
        .wr_data_i(wr_wdata_r), .wr_strb_i(wr_wstrb_r), .wr_resp_o(timer_write_resp),
        .rd_addr_i(rd_addr_r[11:0]), .rd_data_o(timer_read_data), .rd_resp_o(timer_read_resp),
        .irq_o(timer_irq_o));

    // UART serialization remains owned by the existing SoC TX arbiter.  This
    // endpoint exports uart_tx_valid_o/uart_tx_data_o for that arbiter; the
    // legacy direct pin is intentionally quiescent here.
    assign uart_txd_o = 1'b0;

    always @(posedge clk_i) begin
        if (rst_i) begin
            wr_aw_hold_r       <= 1'b0;
            wr_w_hold_r        <= 1'b0;
            wr_aw_sent_r       <= 1'b0;
            wr_w_sent_r        <= 1'b0;
            wr_bvalid_r        <= 1'b0;
            wr_internal_done_r <= 1'b0;
            wr_addr_r          <= 32'd0;
            wr_wdata_r         <= 32'd0;
            wr_wstrb_r         <= 4'd0;
            wr_id_r            <= 4'd0;
            wr_target_r        <= TARGET_BAD;
            wr_sd_selected_q   <= 1'b0;
            wr_bresp_r         <= 2'b00;
            rd_active_r        <= 1'b0;
            rd_sent_r          <= 1'b0;
            rd_rvalid_r        <= 1'b0;
            rd_internal_done_r <= 1'b0;
            rd_addr_r          <= 32'd0;
            rd_rdata_r         <= 32'd0;
            rd_id_r            <= 4'd0;
            rd_target_r        <= TARGET_BAD;
            rd_rresp_r         <= 2'b00;
            led_value_r        <= 8'd0;
            led_override_r     <= 1'b0;
            irq_clear_r        <= 32'd0;
            irq_eoi_r          <= 1'b0;
            lcd_blk_r          <= 1'b0;
            lcd_res_r          <= 1'b0;
            lcd_cs_r           <= 1'b1;
            lcd_dc_r           <= 1'b0;
            lcd_wr_r           <= 1'b1;
            lcd_rd_r           <= 1'b1;
            lcd_d_r            <= 8'd0;
            lcd_cres_r         <= 1'b0;
            lcd_cint_r         <= 1'b1;
            lcd_cint_oe_r      <= 1'b0;
            touch_irq_ctrl_r   <= 3'b0; // Disabled until software reads GT911 mode.
            lcd_cscl_r         <= 1'b1;
            lcd_csda_r         <= 1'b1;

        end else begin
            irq_clear_r<=0; irq_eoi_r<=0;
            // Capture AW and W independently.  The address determines the
            // route; all AXI sideband fields are intentionally single-beat.
            if (s_awvalid_i && s_awready_o) begin
                wr_aw_hold_r <= 1'b1;
                wr_addr_r    <= s_awaddr_i;
                wr_id_r      <= s_awid_i;
                wr_target_r  <= decode_target(s_awaddr_i);
                wr_sd_selected_q <= (decode_target(s_awaddr_i) == TARGET_SD);
            end
            if (s_wvalid_i && s_wready_o) begin
                wr_w_hold_r    <= 1'b1;
                wr_wdata_r     <= s_wdata_i;
                wr_wstrb_r     <= s_wstrb_i;
            end

            if (wr_complete && wr_uart_selected) begin
                if (uart_awvalid_r && uart_awready_w)
                    wr_aw_sent_r <= 1'b1;
                if (uart_wvalid_r && uart_wready_w)
                    wr_w_sent_r <= 1'b1;
                if (uart_bvalid_w && uart_bready_r) begin
                    wr_bresp_r <= uart_bresp_w;
                    wr_bvalid_r <= 1'b1;
                end
            end else if (wr_complete && wr_sd_selected) begin
                if (sd_axi_awvalid_o && sd_axi_awready_i)
                    wr_aw_sent_r <= 1'b1;
                if (sd_axi_wvalid_o && sd_axi_wready_i)
                    wr_w_sent_r <= 1'b1;
                if (sd_axi_bvalid_i && sd_axi_bready_o) begin
                    wr_bresp_r <= sd_axi_bresp_i;
                    wr_bvalid_r <= 1'b1;
                end
            end else if(wr_complete && wr_maint_selected) begin
                if(!wr_aw_sent_r && mc_awready)wr_aw_sent_r<=1;
                if(!wr_w_sent_r && mc_wready)wr_w_sent_r<=1;
                if(mc_bvalid && wr_local_done && !wr_bvalid_r)begin wr_bvalid_r<=1;wr_bresp_r<=mc_bresp;end
            end else if (wr_complete && wr_npu_selected) begin
                if(wr_wstrb_r!=4'hf && !wr_internal_done_r)begin
                    wr_internal_done_r<=1;wr_bvalid_r<=1;wr_bresp_r<=2'b10;
                end
                if(npu_wr_valid_o&&npu_wr_ready_i)begin wr_aw_sent_r<=1;wr_w_sent_r<=1;end
                if(npu_wr_rsp_valid_i&&npu_wr_rsp_ready_o)begin wr_bvalid_r<=1;wr_bresp_r<=0;end
            end else if (wr_complete && !wr_internal_done_r &&
                         (wr_target_r == TARGET_LED || wr_target_r == TARGET_LCD ||
                          wr_target_r == TARGET_IRQ || wr_target_r == TARGET_TIMER || wr_target_r == TARGET_BAD)) begin
                wr_internal_done_r <= 1'b1;
                wr_bvalid_r <= 1'b1;
                wr_bresp_r <= (wr_target_r == TARGET_BAD) ? 2'b11 : 2'b00;
                if (wr_target_r == TARGET_TIMER) begin
                    wr_bresp_r <= timer_write_resp;
                end else if (wr_target_r == TARGET_LED) begin
                    if (wr_addr_r[11:0] == 12'h000) begin
                        if (wr_wstrb_r[0]) led_value_r[7:0] <= wr_wdata_r[7:0];
                    end else if (wr_addr_r[11:0] == 12'h004) begin
                        if (wr_wstrb_r[0]) led_override_r <= wr_wdata_r[0];
                    end else begin
                        wr_bresp_r <= 2'b11;
                    end
                end else if (wr_target_r == TARGET_LCD) begin
                    if (wr_wstrb_r[0]) begin
                        case (wr_addr_r[11:0])
                            12'h000: lcd_d_r <= wr_wdata_r[7:0];
                            12'h004: lcd_wr_r <= wr_wdata_r[0];
                            12'h008: lcd_rd_r <= wr_wdata_r[0];
                            12'h00c: lcd_dc_r <= wr_wdata_r[0];
                            12'h010: lcd_cs_r <= wr_wdata_r[0];
                            12'h014: lcd_res_r <= wr_wdata_r[0];
                            12'h018: lcd_blk_r <= wr_wdata_r[0];
                            12'h01c: lcd_cres_r <= wr_wdata_r[0];
                            12'h020: lcd_cint_r <= wr_wdata_r[0];
                            // CINT value and output-enable are separate so
                            // the CPU can release the line for GT911 input.
                            12'h030: lcd_cint_oe_r <= wr_wdata_r[0];
                            12'h034: touch_irq_ctrl_r <= wr_wdata_r[2:0];
                            12'h024: lcd_cscl_r <= wr_wdata_r[0];
                            12'h028: lcd_csda_r <= wr_wdata_r[0];
                            default: wr_bresp_r <= 2'b11;
                        endcase
                    end
                end else if (wr_target_r == TARGET_IRQ) begin
                    if (wr_wstrb_r == 4'hf) begin
                        case (wr_addr_r[11:0])
                            12'h000: irq_clear_r <= wr_wdata_r;
                            12'h004: irq_eoi_r   <= wr_wdata_r[0];
                            default: wr_bresp_r <= 2'b11;
                        endcase
                    end else begin
                        wr_bresp_r <= 2'b10;
                    end
                end
            end

            if (wr_bvalid_r && s_bready_i) begin
                wr_aw_hold_r       <= 1'b0;
                wr_w_hold_r        <= 1'b0;
                wr_aw_sent_r       <= 1'b0;
                wr_w_sent_r        <= 1'b0;
                wr_bvalid_r        <= 1'b0;
                wr_internal_done_r <= 1'b0;
            end

            if (s_arvalid_i && s_arready_o) begin
                rd_active_r <= 1'b1;
                rd_addr_r   <= s_araddr_i;
                rd_id_r     <= s_arid_i;
                rd_target_r <= decode_target(s_araddr_i);
            end

            if (rd_active_r && rd_uart_selected) begin
                if (uart_arvalid_r && uart_arready_w)
                    rd_sent_r <= 1'b1;
                if (uart_rvalid_w && uart_rready_r) begin
                    rd_rdata_r  <= uart_rdata_w;
                    rd_rresp_r  <= uart_rresp_w;
                    rd_rvalid_r <= 1'b1;
                end
            end else if (rd_active_r && rd_sd_selected) begin
                if (sd_axi_arvalid_o && sd_axi_arready_i)
                    rd_sent_r <= 1'b1;
                if (sd_axi_rvalid_i && sd_axi_rready_o) begin
                    rd_rdata_r  <= sd_axi_rdata_i;
                    rd_rresp_r  <= sd_axi_rresp_i;
                    rd_rvalid_r <= 1'b1;
                end
            end else if(rd_active_r && rd_maint_selected) begin
                if(!rd_sent_r && mc_arready)rd_sent_r<=1;
                if(mc_rvalid && rd_sent_r && !rd_rvalid_r)begin rd_rvalid_r<=1;rd_rdata_r<=mc_rdata;rd_rresp_r<=mc_rresp;end
            end else if (rd_active_r && rd_npu_selected) begin
                if(npu_rd_valid_o&&npu_rd_ready_i)rd_sent_r<=1;
                if(npu_rd_rsp_valid_i&&npu_rd_rsp_ready_o)begin
                    rd_rdata_r<=npu_rd_data_i;rd_rresp_r<=0;rd_rvalid_r<=1;
                end
            end else if (rd_active_r && !rd_internal_done_r &&
                         (rd_target_r == TARGET_LED || rd_target_r == TARGET_LCD ||
                          rd_target_r == TARGET_IRQ || rd_target_r == TARGET_TIMER || rd_target_r == TARGET_BAD)) begin
                rd_internal_done_r <= 1'b1;
                rd_rvalid_r <= 1'b1;
                rd_rresp_r <= (rd_target_r == TARGET_BAD) ? 2'b11 : 2'b00;
                if (rd_target_r == TARGET_TIMER) begin
                    rd_rdata_r <= timer_read_data; rd_rresp_r <= timer_read_resp;
                end else if (rd_target_r == TARGET_LED) begin
                    case (1'b1)
                        rd_offset_q[0]: rd_rdata_r <= {24'd0, led_value_r};
                        rd_offset_q[1]: rd_rdata_r <= {31'd0, led_override_r};
                        default: begin
                            rd_rdata_r <= 32'd0;
                            rd_rresp_r <= 2'b11;
                        end
                    endcase
                end else if (rd_target_r == TARGET_LCD) begin
                    case (1'b1)
                        rd_offset_q[0]: rd_rdata_r <= {24'd0,lcd_d_r};
                        rd_offset_q[1]: rd_rdata_r <= {31'd0,lcd_wr_r};
                        rd_offset_q[2]: rd_rdata_r <= {31'd0,lcd_rd_r};
                        rd_offset_q[3]: rd_rdata_r <= {31'd0,lcd_dc_r};
                        rd_offset_q[4]: rd_rdata_r <= {31'd0,lcd_cs_r};
                        rd_offset_q[5]: rd_rdata_r <= {31'd0,lcd_res_r};
                        rd_offset_q[6]: rd_rdata_r <= {31'd0,lcd_blk_r};
                        rd_offset_q[7]: rd_rdata_r <= {31'd0,lcd_cres_r};
                        rd_offset_q[8]: rd_rdata_r <= {31'd0,lcd_cint_r};
                        rd_offset_q[12]: rd_rdata_r <= {31'd0,lcd_cint_oe_r};
                        rd_offset_q[13]: rd_rdata_r <= {29'd0,touch_irq_ctrl_r};
                        rd_offset_q[14]: rd_rdata_r <= {30'd0,touch_irq_ready_i,touch_irq_sample_i};
                        rd_offset_q[9]: rd_rdata_r <= {31'd0,lcd_cscl_r};
                        rd_offset_q[10]: rd_rdata_r <= {31'd0,lcd_csda_r};
                        // 0x02c samples the physical LCD data bus.  The board
                        // wrapper tri-states lcd_d_o while RD is asserted low.
                        rd_offset_q[11]: rd_rdata_r <= {24'd0,lcd_d_i};
                        default: begin rd_rdata_r<=32'd0; rd_rresp_r<=2'b11; end
                    endcase
                end else if (rd_target_r == TARGET_IRQ) begin
                    case (1'b1)
                        rd_offset_q[0]: rd_rdata_r <= irq_pending_i;
                        default: begin rd_rdata_r<=32'd0; rd_rresp_r<=2'b11; end
                    endcase
                end else begin
                    rd_rdata_r <= 32'd0;
                end
            end

            if (rd_rvalid_r && s_rready_i) begin
                rd_active_r        <= 1'b0;
                rd_sent_r          <= 1'b0;
                rd_rvalid_r        <= 1'b0;
                rd_internal_done_r <= 1'b0;
            end
        end
    end

    // Keep lint tools aware that sideband inputs are intentionally ignored.
    // This is a combinational reduction only; it has no functional effect.
    wire unused_sideband_keep = unused_sideband;

endmodule
