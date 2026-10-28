`include "soc_address_map.vh"
//----------------------------------------------------------------------------
// d750_b044_lcd_touch_integration.sv
//
// Project top level: colorbar -> DDR3 -> HDMI.
//
// CPU/cache, Boot SRAM, AXI fabric, DMA and UART/SD control share 175 MHz.
// The vendor DDR IP retains its 125 MHz native user clock. Its single 256-bit
// AXI port is crossed in all five channels. Video keeps its 74.25 MHz pixel
// clock and crosses to/from the application DMA through the video FIFOs.
//
// The IP instantiation below is deliberately a copy of the one in
// ddr3_bist/rtl/ddr3_bist_top.sv, which is proven to train: PLL locks, CPD
// locks, ddr_init_done asserts at ~154.9us in simulation. In particular the
// debug/calibration INPUTS are all driven -- leaving any of them floating makes
// the PHY come up with X on its reset/calibration controls and training never
// completes, while PLL and CPD still lock and make it look like a timing
// problem.
//
// Board clocking (from the vendor .fdc for this board):
//   sys_clk  D18  27 MHz   LVCMOS33
//   clk_p    N3   125 MHz  HSTL15D_I   } DDR reference clock, differential
//   clk_n    N2   125 MHz  HSTL15D_I   }
//   rst_in   C22           LVCMOS33
//
// NOTE ON CONSTRAINTS: the vendor's create_generated_clock lines reach into the
// IP by instance path, e.g. {u_ddr3_test_h.u_ddrphy_top.rst_clk_gpll/clkout0}.
// The instance here is named u_ddr3_ip, so those paths must be renamed to match
// when the .fdc is adapted from the 4_10 reference project.
//----------------------------------------------------------------------------
`timescale 1ns / 1ps

module d750_b044_lcd_touch_integration #(
    // DDR3 geometry -- must match the generated IP (see ipcore/ddr3_bist/para.vh)
    parameter integer MEM_ROW_WIDTH    = 15,
    parameter integer MEM_COLUMN_WIDTH = 10,
    parameter integer MEM_BANK_WIDTH   = 3,
    parameter integer MEM_DQ_WIDTH     = 32,
    parameter integer MEM_DQS_WIDTH    = 4,
    parameter integer CTRL_ADDR_WIDTH  = MEM_ROW_WIDTH + MEM_COLUMN_WIDTH + MEM_BANK_WIDTH,
    parameter integer AXI_ADDR_SHIFT   = 2,
    parameter integer AXI_ADDR_WIDTH   = CTRL_ADDR_WIDTH + AXI_ADDR_SHIFT,
    parameter integer AXI_DATA_WIDTH   = 8*MEM_DQ_WIDTH,
    parameter integer AXI_ID_WIDTH     = 8,
    parameter integer DEVICE_ID        = 0,
    // Active video geometry -- 720p60. Must match the DDR frame buffer.
    parameter integer H_ACTIVE         = 1280,
    parameter integer V_ACTIVE         = 720,
    // CPU application frequency for the first complete NPU build.  The
    // verified 175 MHz CPU remains available through the explicit 175 value;
    // the NPU=1 delivery candidate uses a real 150 MHz PLL and matching FDC.
    parameter integer CPU_FREQ_MHZ = 125,
    // DDR initialization watchdog, in the application domain.
    parameter integer INIT_WDOG_CYCLES = CPU_FREQ_MHZ*1_000_000/10,
    // Only the exact value 1 elaborates the NPU, its PLL, CDC and DMA.
    parameter integer ENABLE_NPU = 1
)(
    // ---- board clocks and reset ----------------------------------------
    input  wire                       sys_clk,        // D18, 27 MHz
    input  wire                       clk_p,          // N3, 125 MHz, HSTL15D_I
    input  wire                       clk_n,          // N2, 125 MHz, HSTL15D_I
    input  wire                       rst_in,         // C22 / KEY0, active low
    // RTL8211F RGMII receive path for the remote USB-camera host.
    input  wire                       phy0_rxc,
    input  wire                       phy0_rxctrl,
    input  wire [3:0]                 phy0_rxd,
    output wire                       phy0_txc,
    output wire                       phy0_txctrl,
    output wire [3:0]                 phy0_txd,
    output wire                       phy0_mdc,
    inout  wire                       phy0_mdio,
    input  wire                       uart_rxd,       // Board UART RX (B24)
    output wire                       uart_txd,       // Board UART TX (C24)
    // ZJY350P20CTG21 8-bit 8080 LCD on MES-FMC-LPC-IO J3.
    output wire                       lcd_blk,
    output wire                       lcd_res,
    output wire                       lcd_cs,
    output wire                       lcd_dc,
    output wire                       lcd_wr,
    output wire                       lcd_rd,
    inout  wire [7:0]                 lcd_d,
    // GT911 touch lines. CRES is shared with lcd_res on the panel connector.
    inout  wire                       touch_int,
    inout  wire                       touch_scl,
    inout  wire                       touch_sda,

    // Native SD card interface.  Pin locations are fixed in the board FDC;
    // the MES2L676 manual maps CLK/CMD/D0..D3 to F19/H14/F18/F20/H17/H15.
    output wire                       sdclk,
    inout  wire                       sdcmd,
    inout  wire [3:0]                 sddat,

    // ---- video timing + RGB out to the HDMI transmitter -----------------
    output wire                       pixclk_out,     // 74.25 MHz pixel clock
    output wire                       vs_out,
    output wire                       hs_out,
    output wire                       de_out,
    output wire [7:0]                 r_out,
    output wire [7:0]                 g_out,
    output wire [7:0]                 b_out,

    // ---- HDMI transmitter I2C init --------------------------------------
    output wire                       rstn_out,
    output wire                       hd_scl,
    inout  wire                       hd_sda,

    // ---- status LEDs, 8 on this board (led[0] = A20, ..., led[7] = B17) --
    // Bring-up observability. Without these the DDR status outputs would be
    // unconstrained, and a board that fails to train would look identical to
    // one that trained and is displaying nothing.
    //   led[0] HDMI I2C init done        led[4] ddrphy_cpd_lock
    //   led[1] ddr_init_done             led[5] frame heartbeat (toggles per frame)
    //   led[2] ddr_error (init never finished)   led[6] R0 stream active
    //   led[3] pll_lock                  led[7] reserved, tied 0
    output wire [7:0]                 led,

    // ---- DDR3 device pins ----------------------------------------------
    output wire                       mem_rst_n,
    output wire                       mem_ck,
    output wire                       mem_ck_n,
    output wire                       mem_cke,
    output wire                       mem_cs_n,
    output wire                       mem_ras_n,
    output wire                       mem_cas_n,
    output wire                       mem_we_n,
    output wire                       mem_odt,
    output wire [MEM_ROW_WIDTH-1:0]   mem_a,
    output wire [MEM_BANK_WIDTH-1:0]  mem_ba,
    inout  wire [MEM_DQ_WIDTH-1:0]    mem_dq,
    inout  wire [MEM_DQS_WIDTH-1:0]   mem_dqs,
    inout  wire [MEM_DQS_WIDTH-1:0]   mem_dqs_n,
    output wire [MEM_DQS_WIDTH-1:0]   mem_dm

    // NOTE: the DDR status signals (ddr_init_done / pll_lock / ddrphy_cpd_lock /
    // ddr_error) are deliberately NOT top-level ports. On a board build an
    // unconstrained output is either an error or gets auto-placed somewhere
    // meaningless, and all four are already visible on the status LEDs
    // (led[1..4]). For simulation they remain reachable by hierarchical
    // reference, e.g. u_dut.ddr_init_done.
);

    //------------------------------------------------------------------------
    // Reference clock: the board supplies it differentially (HSTL15D_I).
    //------------------------------------------------------------------------
    wire ref_clk;

    GTP_INBUFDS u_refclk_inbuf (
        .O  (ref_clk),
        .I  (clk_p),
        .IB (clk_n)
    );

    //------------------------------------------------------------------------
    // Application clock comes from the separately verified 125-to-200 GPLL.
    wire core_clk, soc_clk_175, soc_pll_locked;
    wire ddr_ip_reset_n,pll_lock;
    wire npu_clk_50,npu_pll_locked,npu_rst_n,npu_irq;
    wire npu_link_rst_n;

    // NPU control endpoint, synchronous to the peripheral/core clock.
    wire npu_wr_valid_o;
    wire npu_wr_ready_i;
    wire [11:0] npu_wr_addr_o;
    wire [31:0] npu_wr_data_o;
    wire npu_wr_rsp_valid_i;
    wire npu_wr_rsp_ready_o;
    wire npu_rd_valid_o;
    wire npu_rd_ready_i;
    wire [11:0] npu_rd_addr_o;
    wire [31:0] npu_rd_data_i;
    wire npu_rd_rsp_valid_i;
    wire npu_rd_rsp_ready_o;
wire  nw_req_o;
wire  nw_grant_i;
wire [31:0] nw_addr_o;
wire [15:0] nw_beats_o;
wire [255:0] nw_data_o;
wire [31:0] nw_strb_o;
wire  nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i;
wire  nr_req_o;
wire  nr_grant_i;
wire [31:0] nr_addr_o;
wire [15:0] nr_beats_o;
wire [255:0] nr_data_i;
wire  nr_valid_i,nr_done_i,nr_error_i;
    generate if (ENABLE_NPU == 1) begin : g_npu
    npu50_pll u_npu_pll(.clkin1(ref_clk),.clkout0(npu_clk_50),.lock(npu_pll_locked));
    // Flush both ends of every NPU link from the same hardware-reset event.
    // A CPU loader halt/reset must not erase NPU's DDR transaction ownership.
    rst_sync #(.STAGES(8)) u_npu_link_rst(.clk(core_clk),
      .rst_n_in(ddr_ip_reset_n&&pll_lock&&npu_pll_locked),.rst_n_out(npu_link_rst_n));
    rst_sync #(.STAGES(8)) u_npu_rst(.clk(npu_clk_50),
      .rst_n_in(ddr_ip_reset_n&&pll_lock&&npu_pll_locked),.rst_n_out(npu_rst_n));

    p125_graph74_cpu_endpoint u_npu_endpoint(
      .clk(core_clk),.rst_n(npu_link_rst_n),.npu_clk(npu_clk_50),.npu_rst_n(npu_rst_n),
      .wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
      .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
      .rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
      .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(npu_irq),
.nw_req_o(nw_req_o),
.nw_grant_i(nw_grant_i),
.nw_addr_o(nw_addr_o),
.nw_beats_o(nw_beats_o),
.nw_data_o(nw_data_o),
.nw_strb_o(nw_strb_o),
.nw_take_i(nw_take_i),
.nw_done_i(nw_done_i),
.nw_error_i(nw_error_i),
.nw_pending_b_i(nw_pending_b_i),
.nr_req_o(nr_req_o),
.nr_grant_i(nr_grant_i),
.nr_addr_o(nr_addr_o),
.nr_beats_o(nr_beats_o),
.nr_data_i(nr_data_i),
.nr_valid_i(nr_valid_i),
.nr_done_i(nr_done_i),
.nr_error_i(nr_error_i),
.op0_visible(),.op1_visible(),.protocol_error(),.useful_products(),.products());
    end else begin : g_no_npu
        // DDR/DMA resets must not depend on a removed NPU PLL/link.
        assign npu_clk_50 = 1'b0;
        assign npu_pll_locked = 1'b1;
        assign npu_link_rst_n = 1'b1;
        assign npu_rst_n = 1'b0;
        assign npu_irq = 1'b0;
        assign npu_wr_ready_i = 1'b0;
        assign npu_wr_rsp_valid_i = 1'b0;
        assign npu_rd_ready_i = 1'b0;
        assign npu_rd_data_i = 32'b0;
        assign npu_rd_rsp_valid_i = 1'b0;
        assign nw_req_o = 1'b0;
        assign nw_addr_o = 32'b0;
        assign nw_beats_o = 16'b0;
        assign nw_data_o = 256'b0;
        assign nw_strb_o = 32'b0;
        assign nr_req_o = 1'b0;
        assign nr_addr_o = 32'b0;
        assign nr_beats_o = 16'b0;
    end endgenerate
    wire core_clk_rst_n, ddr_ui_clk, ddr_ui_rst_n;
    assign core_clk = soc_clk_175;
    // The NPU=1 delivery candidate is intentionally fixed to the real
    // 150 MHz PLL.  The separately verified 175 MHz CPU remains archived in
    // its own project and is not silently reused by this full-SoC build.
    cpu125_pll u_soc_pll (
        .clkin1(ref_clk), .clkout0(soc_clk_175), .lock(soc_pll_locked)
    );

    // DDR status, observed on the LEDs rather than exported as pins
    // (see the note in the port list).
    wire ddr_init_done;
    wire ddrphy_cpd_lock;
    wire ddr_error;
    wire dbg_ddrphy_init_fail;

    // A DDR-only PLL failure requires a cold restart. Once lock has been
    // observed, latch loss until KEY0 or application PLL reset. The vendor IP
    // reset must not depend directly on its own lock during initial acquisition.
    wire ddr_global_reset_n = rst_in && soc_pll_locked && npu_pll_locked;
    reg ddr_lock_seen_q;
    reg ddr_lock_fault_q;
    // An asynchronous loss asserts both monitor stages low immediately.
    // Release takes two live application-clock edges, so a short loss remains
    // visible to the sticky fault logic even between application-clock edges.
    // Arm only after this initial two-stage release has completed.
    wire ddr_lock_monitor_reset_n = ddr_global_reset_n && pll_lock;
    (* PAP_ASYNC_REG = 1 *) reg [1:0] ddr_lock_monitor_q;
    always @(posedge core_clk or negedge ddr_lock_monitor_reset_n) begin
        if (!ddr_lock_monitor_reset_n)
            ddr_lock_monitor_q <= 2'b00;
        else
            ddr_lock_monitor_q <= {ddr_lock_monitor_q[0], 1'b1};
    end
    always @(posedge core_clk or negedge ddr_global_reset_n) begin
        if (!ddr_global_reset_n) begin
            ddr_lock_seen_q  <= 1'b0;
            ddr_lock_fault_q <= 1'b0;
        end else begin
            if (ddr_lock_monitor_q[1])
                ddr_lock_seen_q <= 1'b1;
            if (ddr_lock_seen_q && !ddr_lock_monitor_q[1])
                ddr_lock_fault_q <= 1'b1;
        end
    end
    assign ddr_ip_reset_n = ddr_global_reset_n && !ddr_lock_fault_q;

    rst_sync #(.STAGES(8)) u_core_rst (
        .clk      (core_clk),
        .rst_n_in (ddr_ip_reset_n && pll_lock),
        .rst_n_out(core_clk_rst_n)
    );
    // Both application and DDR UI endpoints assert reset on either PLL loss.
    // A latched DDR-only fault then holds the vendor IP in reset until KEY0
    // (or application PLL reset); do not attempt automatic PHY retraining.
    // Each CDC endpoint releases synchronously only after its clock is stable.
    // Independent reset drivers reduce the shared reset recovery route.
    // All use the same raw assertion and eight main-clock release edges, so
    // CPU, stream controls and AXI ports retain the original reset relationship.
    wire dma_ui_rst_n, dma_axi_rst_n, dma_sys_rst_n;
    rst_sync #(.STAGES(8)) u_dma_ui_rst (
        .clk(core_clk), .rst_n_in(ddr_ip_reset_n && pll_lock),
        .rst_n_out(dma_ui_rst_n)
    );
    rst_sync #(.STAGES(8)) u_dma_axi_rst (
        .clk(core_clk), .rst_n_in(ddr_ip_reset_n && pll_lock),
        .rst_n_out(dma_axi_rst_n)
    );
    rst_sync #(.STAGES(8)) u_dma_sys_rst (
        .clk(core_clk), .rst_n_in(ddr_ip_reset_n && pll_lock),
        .rst_n_out(dma_sys_rst_n)
    );

    // SD/UART AXI controls retain eight-edge reset release, with a driver
    // close to their local registers rather than the CPU/storage fanout net.
    wire peripheral_rst_n;
    rst_sync #(.STAGES(8)) u_peripheral_rst (
        .clk(core_clk), .rst_n_in(ddr_ip_reset_n && pll_lock),
        .rst_n_out(peripheral_rst_n)
    );

    rst_sync #(.STAGES(8)) u_ddr_ui_rst (
        .clk(ddr_ui_clk), .rst_n_in(ddr_ip_reset_n && pll_lock),
        .rst_n_out(ddr_ui_rst_n)
    );
    (* PAP_ASYNC_REG = 1 *) reg ddr_init_meta_q, ddr_init_soc_q;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            ddr_init_meta_q <= 1'b0;
            ddr_init_soc_q <= 1'b0;
        end else begin
            ddr_init_meta_q <= ddr_init_done;
            ddr_init_soc_q <= ddr_init_meta_q;
        end
    end


    //------------------------------------------------------------------------
    // Pixel domain: 27 MHz board clock -> 74.25 MHz pixel clock (720p60).
    // Both the colourbar source and the HDMI readout run on this clock; the
    // frame buffer crosses it into core_clk inside DMA4DDR_ctrl_v1's async
    // FIFOs, so the two domains must be genuinely independent.
    //------------------------------------------------------------------------
    wire pix_clk;
    wire cfg_clk;
    wire clk25_unused;
    wire pll_locked;

    pll u_pll (
        .clkin1  (sys_clk),
        .clkout0 (pix_clk),         // 74.25 MHz, 720p60 pixel clock
        .clkout1 (cfg_clk),         // 10 MHz, MS7210 I2C timing
        .clkout2 (clk25_unused),    // 25 MHz, unused
        .lock    (pll_locked)
    );

    assign pixclk_out = pix_clk;

    // Pixel-domain power-on reset, generated locally from PLL lock so the
    // 10 MHz MS7210 reset is never used as an async reset in the video domain.
    reg [7:0] pix_por_count;
    always @(posedge pix_clk or negedge pll_locked) begin
        if (!pll_locked)
            pix_por_count <= 8'd0;
        else if (!pix_por_count[7])
            pix_por_count <= pix_por_count + 8'd1;
    end
    wire pix_reset_n = pix_por_count[7];

    //------------------------------------------------------------------------
    // HDMI transmitter (MS7210) I2C init, on the 10 MHz config clock.
    // Release it 1 ms after PLL lock.
    //------------------------------------------------------------------------
    reg [15:0] reset_count;
    always @(posedge cfg_clk or negedge pll_locked) begin
        if (!pll_locked)
            reset_count <= 16'd0;
        else if (reset_count < 16'd10000)
            reset_count <= reset_count + 16'd1;
    end
    assign rstn_out = (reset_count == 16'd10000);

    wire tx_init_done;
    wire rx_init_unused;
    ms72xx_ctl u_ms72xx_ctl (
        .clk          (cfg_clk),
        .rst_n        (rstn_out),
        .init_over_rx (rx_init_unused),
        .init_over    (tx_init_done),
        .iic_scl      (hd_scl),
        .iic_sda      (hd_sda)
    );

    //------------------------------------------------------------------------
    // Remote USB camera -> RGMII -> checked UDP/RGB565 parser -> W0.
    // Detection and rectangle drawing happen on the host; the FPGA receives
    // ordinary CAM0 RGB565 frames and therefore keeps the existing video ABI.
    //------------------------------------------------------------------------
    wire        video_wclk;
    wire        video_w0_tuser, video_w0_tvalid, video_w0_tlast;
    wire [31:0] video_w0_tdata;
    wire        pc_w0_tuser, pc_w0_tvalid, pc_w0_tlast;
    wire [31:0] pc_w0_tdata;
    wire        pc_frame_start_pulse, pc_frame_done_pulse, pc_frame_bad_pulse;
    wire        pc_w0_frame_enable, pc_slot_ready, pc_packet0_pending;
    wire        pc_rx_clk;
    wire        recovered_rx_clk, recovered_rx_valid, recovered_rx_error;
    wire [7:0]  recovered_rx_data;
    wire        recovered_pll_locked, recovered_packet_good;
    wire [31:0] recovered_fcs_bad, staged_fcs_bad, staged_fcs_malformed;
    wire [31:0] mac_filtered_packets, mac_storage_drops;
    wire [31:0] gated_fcs_bad, gated_fcs_malformed, rx_filtered_packets;
    wire [31:0] gmii_cdc_status;
    wire        phy_init_done, phy_found;
    wire [31:0] phy_status_ref, phy_delays_ref;
    wire        pc_rx_valid, pc_rx_error;
    wire [7:0]  pc_rx_data;
    wire [31:0] pc_rx_clock_count, pc_fcs_good_count, pc_fcs_bad_count;
    wire [31:0] pc_fcs_malformed_count, pc_frame_count, pc_packet_count;
    wire [31:0] pc_pixel_count, pc_error_count, pc_header_reject_count;
    wire [31:0] pc_active_frame_id, pc_raw_byte_count, pc_raw_frame_count;
    wire [31:0] pc_sfd_count, pc_raw_error_count, pc_magic_count;
    wire [31:0] r0_tap_pixel_count, r0_tap_frame_count, r0_tap_complete_count;
    wire [31:0] r0_tap_drop_count, r0_tap_overflow_count, r0_tap_fifo_high_water;
    wire [31:0] r0_mirror_packet_count, r0_mirror_frame_count, r0_mirror_drop_count;
    wire        pc_w0_abort_toggle, pc_w0_abort_done_toggle;
    wire [31:0] pc_gate_debug;
    wire [31:0] w0_input_debug, w0_state_debug;
    wire [7:0]  diag_w0_bufn;
    wire        diag_w0_done, diag_w0_flush, diag_w0_full;
    wire        video_w0_tready;
    reg         w0_commit_toggle_core;
    // R0 is consumed by both the HDMI readout and the Ethernet mirror. These
    // nets are declared before either instance so strict Verilog compilers do
    // not create implicit one-bit nets from the early mirror connection.
    wire        r0_en, r0_tready;
    wire        r0_tuser, r0_tvalid, r0_tlast, r0_vrst;
    wire [31:0] r0_tdata;
    wire [31:0] r0_frame_sequence;
    wire        r0_frame_sequence_valid;
    wire [7:0]  r0_sync_cnt;
    wire [2:0]  wr_ring;

    assign video_wclk     = pc_rx_clk;
    assign video_w0_tuser = pc_w0_tuser && pc_w0_frame_enable;
    assign video_w0_tvalid= pc_w0_tvalid && pc_w0_frame_enable;
    assign video_w0_tdata = pc_w0_tdata;
    assign video_w0_tlast = pc_w0_tlast && pc_w0_frame_enable;

    ethernet_video_link #(.H_ACTIVE(H_ACTIVE), .V_ACTIVE(V_ACTIVE),
        .RX_TAP(8'h40), .MAX_PAYLOAD(1400),
        // RX/video is the integration acceptance path.  R0 Ethernet return
        // remains available in the standalone B044 build, but is disabled
        // here to remove diagnostic FIFO/TX congestion from CPU timing.
        .ENABLE_R0_RETURN(0),
        // Keep the parameter explicit for reproducibility if R0 diagnostics
        // are re-enabled in a later standalone Ethernet candidate.
        .R0_FIFO_ADDR_WIDTH(16)) u_ethernet_video_link (
        .r0_pix_clk(pix_clk), .r0_pix_rst_n(pix_reset_n),
        .r0_tvalid(r0_tvalid), .r0_tready(r0_tready), .r0_tuser(r0_tuser),
        .r0_tlast(r0_tlast), .r0_tdata(r0_tdata),
        .r0_frame_sequence(r0_frame_sequence),
        .r0_frame_sequence_valid(r0_frame_sequence_valid),
        .r0_tap_pixel_count(r0_tap_pixel_count), .r0_tap_frame_count(r0_tap_frame_count),
        .r0_tap_complete_count(r0_tap_complete_count), .r0_tap_drop_count(r0_tap_drop_count),
        .r0_tap_overflow_count(r0_tap_overflow_count), .r0_tap_fifo_high_water(r0_tap_fifo_high_water),
        .mirror_packet_count(r0_mirror_packet_count), .mirror_frame_count(r0_mirror_frame_count),
        .mirror_drop_count(r0_mirror_drop_count), .rst_n(rst_in), .ref_clk(ref_clk),
        .phy0_rxc(phy0_rxc), .phy0_rxctrl(phy0_rxctrl), .phy0_rxd(phy0_rxd),
        .phy0_txc(phy0_txc), .phy0_txctrl(phy0_txctrl), .phy0_txd(phy0_txd),
        .phy0_mdc(phy0_mdc), .phy0_mdio(phy0_mdio), .pc_rx_clk(pc_rx_clk),
        .recovered_rx_clk(recovered_rx_clk), .recovered_rx_valid(recovered_rx_valid),
        .recovered_rx_error(recovered_rx_error), .recovered_rx_data(recovered_rx_data),
        .recovered_pll_locked(recovered_pll_locked), .recovered_packet_good(recovered_packet_good),
        .recovered_fcs_bad(recovered_fcs_bad), .staged_fcs_bad(staged_fcs_bad),
        .staged_fcs_malformed(staged_fcs_malformed), .mac_filtered_packets(mac_filtered_packets),
        .mac_storage_drops(mac_storage_drops), .gated_fcs_bad(gated_fcs_bad),
        .gated_fcs_malformed(gated_fcs_malformed), .phy_init_done(phy_init_done),
        .phy_found(phy_found), .phy_status(phy_status_ref), .phy_delays(phy_delays_ref),
        .rx_filtered_packets(rx_filtered_packets), .gmii_cdc_status(gmii_cdc_status),
        .pc_rx_valid(pc_rx_valid), .pc_rx_error(pc_rx_error), .pc_rx_data(pc_rx_data),
        .pc_rx_clock_count(pc_rx_clock_count), .pc_fcs_good_count(pc_fcs_good_count),
        .pc_fcs_bad_count(pc_fcs_bad_count), .pc_fcs_malformed_count(pc_fcs_malformed_count),
        .pc_w0_tuser(pc_w0_tuser), .pc_w0_tvalid(pc_w0_tvalid), .pc_w0_tdata(pc_w0_tdata),
        .pc_w0_tlast(pc_w0_tlast), .pc_frame_start_pulse(pc_frame_start_pulse),
        .pc_frame_done_pulse(pc_frame_done_pulse), .pc_frame_bad_pulse(pc_frame_bad_pulse),
        .pc_slot_ready(pc_slot_ready), .pc_packet0_pending(pc_packet0_pending),
        .pc_ready_sticky(), .pc_frame_count(pc_frame_count), .pc_packet_count(pc_packet_count),
        .pc_pixel_count(pc_pixel_count), .pc_error_count(pc_error_count),
        .pc_header_reject_count(pc_header_reject_count), .pc_active_frame_id(pc_active_frame_id),
        .pc_raw_byte_count(pc_raw_byte_count), .pc_raw_frame_count(pc_raw_frame_count),
        .pc_sfd_count(pc_sfd_count), .pc_raw_error_count(pc_raw_error_count),
        .pc_magic_count(pc_magic_count));

    pc_w0_admission #(.PREPARSER_FENCE(1)) u_pc_w0_admission (
        .clk(video_wclk), .rst_n(rst_in), .frame_start(pc_frame_start_pulse),
        .frame_bad(pc_frame_bad_pulse), .fifo_overflow(diag_w0_full),
        .pixel_valid(pc_w0_tvalid), .pixel_last(pc_w0_tlast),
        .commit_toggle(w0_commit_toggle_core), .abort_done_toggle(pc_w0_abort_done_toggle),
        .packet0_pending(pc_packet0_pending), .can_start_frame(pc_slot_ready),
        .frame_enable(pc_w0_frame_enable), .abort_toggle(pc_w0_abort_toggle),
        .write_ring(wr_ring), .debug_word(pc_gate_debug));

    //------------------------------------------------------------------------
    // R0 -> HDMI readout, on the pixel clock.
    //------------------------------------------------------------------------
    hdmi_readout #(
        .H_ACTIVE (H_ACTIVE),
        .V_ACTIVE (V_ACTIVE)
    ) u_readout (
        .pix_clk  (pix_clk),
        .rst_n    (pix_reset_n),
        .s_tready (r0_tready),
        .s_tvalid (r0_tvalid),
        .s_tdata  (r0_tdata),
        .s_tuser  (r0_tuser),
        .s_tlast  (r0_tlast),
        .r0_en    (r0_en),
        .vs_out   (vs_out),
        .hs_out   (hs_out),
        .de_out   (de_out),
        .r_out    (r_out),
        .g_out    (g_out),
        .b_out    (b_out)
    );

    //------------------------------------------------------------------------
    // Status LEDs -- see the port comment for the mapping.
    //
    // Placed after the readout instance because led[5]/led[6] observe the R0
    // stream. The heartbeat distinguishes "DDR is fine but nothing is coming
    // out of R0" from "the whole datapath is dead".
    //------------------------------------------------------------------------
    reg [23:0] hb_div  = 24'd0;
    reg        hb      = 1'b0;
    reg        r0_seen = 1'b0;

    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n) begin
            hb_div  <= 24'd0;
            hb      <= 1'b0;
            r0_seen <= 1'b0;
        end else begin
            hb_div <= hb_div + 24'd1;
            if (hb_div == 24'hFF_FFFF)
                hb <= ~hb;
            if (r0_tvalid && r0_tready)
                r0_seen <= 1'b1;      // sticky: any pixel ever received
        end
    end

    // The diagnostic display remains the default.  Software can select the
    // LED peripheral override after it writes LED_VALUE/LED_CTRL over AXI.
    wire [7:0] cpu_led_value;
    wire       cpu_led_override;
    assign led[0] = cpu_led_override ? cpu_led_value[0] : tx_init_done;
    assign led[1] = cpu_led_override ? cpu_led_value[1] : ddr_init_done;
    assign led[2] = cpu_led_override ? cpu_led_value[2] : ddr_error;
    assign led[3] = cpu_led_override ? cpu_led_value[3] : (pll_lock && soc_pll_locked);
    assign led[4] = cpu_led_override ? cpu_led_value[4] : ddrphy_cpd_lock;
    assign led[5] = cpu_led_override ? cpu_led_value[5] : hb;
    assign led[6] = cpu_led_override ? cpu_led_value[6] : r0_seen;
    assign led[7] = cpu_led_override ? cpu_led_value[7] : dbg_ddrphy_init_fail;

    //------------------------------------------------------------------------
    // Debug / calibration control tie-offs -- see the header note. These are
    // INPUTS on the IP and are NOT optional.
    //
    // Values are the vendor example design's defaults (test_ddr.v:384-463):
    //   DFT_CTRL_BUS_0 = 32'h0000_1001 -> bit12 dbg_ddrphy_rst_n = 1
    //   DFT_CTRL_BUS_8 = 32'h0010_0000 -> bit20 ck_dly_en         = 1
    // All other control bits are 0 in the default configuration.
    //------------------------------------------------------------------------
    wire dbg_ddrphy_rst_n  = 1'b1;   // ctrl_bus_0[12] : PHY reset release
    wire dbg_gate_start    = 1'b0;   // ctrl_bus_0[4]
    wire dbg_cpd_start     = 1'b0;   // ctrl_bus_0[8]
    wire dbg_gpll_scan_rst = 1'b0;   // ctrl_bus_0[16]
    wire ck_dly_en         = 1'b1;   // ctrl_bus_8[20]

    // DMA4DDR_ctrl_v1 is the sole physical DDR AXI master.  Its M_AXI wires
    // are shared by video W0/R0 and the CPU W1/R2/R3 streams below.
    wire [AXI_ADDR_WIDTH-1:0]   dma_axi_awaddr;
    wire [AXI_ID_WIDTH-1:0]     dma_axi_awid;
    wire [7:0]                  dma_axi_awlen;
    wire [2:0]                  dma_axi_awsize;
    wire [1:0]                  dma_axi_awburst;
    wire                        dma_axi_awready, dma_axi_awvalid;
    wire [AXI_DATA_WIDTH-1:0]   dma_axi_wdata;
    wire [AXI_DATA_WIDTH/8-1:0] dma_axi_wstrb;
    wire                        dma_axi_wlast, dma_axi_wvalid, dma_axi_wready;
    wire [AXI_ID_WIDTH-1:0]     dma_axi_bid;
    wire [1:0]                  dma_axi_bresp;
    wire                        dma_axi_bvalid, dma_axi_bready;
    wire [AXI_ADDR_WIDTH-1:0]   dma_axi_araddr;
    wire [AXI_ID_WIDTH-1:0]     dma_axi_arid;
    wire [7:0]                  dma_axi_arlen;
    wire [2:0]                  dma_axi_arsize;
    wire [1:0]                  dma_axi_arburst;
    wire                        dma_axi_arready, dma_axi_arvalid;
    wire [AXI_ID_WIDTH-1:0]     dma_axi_rid;
    wire [AXI_DATA_WIDTH-1:0]   dma_axi_rdata;
    wire [1:0]                  dma_axi_rresp;
    wire                        dma_axi_rlast, dma_axi_rvalid, dma_axi_rready;

    // Native DDR-side bus; all application DMA signals cross here.
    wire [AXI_ADDR_WIDTH-1:0]   ddr_axi_awaddr;
    wire [AXI_ID_WIDTH-1:0]     ddr_axi_awid;
    wire [7:0]                  ddr_axi_awlen;
    wire [2:0]                  ddr_axi_awsize;
    wire [1:0]                  ddr_axi_awburst;
    wire                        ddr_axi_awready, ddr_axi_awvalid;
    wire [AXI_DATA_WIDTH-1:0]   ddr_axi_wdata;
    wire [AXI_DATA_WIDTH/8-1:0] ddr_axi_wstrb;
    wire                        ddr_axi_wlast, ddr_axi_wvalid, ddr_axi_wready;
    wire [AXI_ID_WIDTH-1:0]     ddr_axi_bid;
    wire [1:0]                  ddr_axi_bresp;
    wire                        ddr_axi_bvalid, ddr_axi_bready;
    wire [AXI_ADDR_WIDTH-1:0]   ddr_axi_araddr;
    wire [AXI_ID_WIDTH-1:0]     ddr_axi_arid;
    wire [7:0]                  ddr_axi_arlen;
    wire [2:0]                  ddr_axi_arsize;
    wire [1:0]                  ddr_axi_arburst;
    wire                        ddr_axi_arready, ddr_axi_arvalid;
    wire [AXI_ID_WIDTH-1:0]     ddr_axi_rid;
    wire [AXI_DATA_WIDTH-1:0]   ddr_axi_rdata;
    wire [1:0]                  ddr_axi_rresp;
    wire                        ddr_axi_rlast, ddr_axi_rvalid, ddr_axi_rready;

    // CPU storage AXIS boundary.  These are the only CPU/DDR signals that
    // leave this top-level block; DMA4DDR_ctrl_v1 converts them to its single
    // physical 256-bit M_AXI master below.
    wire [AXI_ADDR_WIDTH-1:0] cpu_dma_r3_addr_base, cpu_dma_r2_addr_base;
    wire [31:0] cpu_dma_r3_filesize, cpu_dma_r2_filesize;
    wire cpu_dma_r3_read_start, cpu_dma_r2_read_start;
    wire cpu_dma_r3_tvalid, cpu_dma_r3_tready, cpu_dma_r3_tlast;
    wire [31:0] cpu_dma_r3_tdata;
    wire cpu_dma_r2_tvalid, cpu_dma_r2_tready, cpu_dma_r2_tlast;
    wire [31:0] cpu_dma_r2_tdata;
    wire [AXI_ADDR_WIDTH-1:0] cpu_dma_w1_addr_base;
    wire [31:0] cpu_dma_w1_filesize;
    wire cpu_dma_w1_write_start, cpu_dma_w1_tvalid, cpu_dma_w1_tready;
    wire [31:0] cpu_dma_w1_tdata;
    wire [3:0] cpu_dma_w1_tstrb;
    wire cpu_dma_w1_done, cpu_dma_w1_error;
    // SD direct-to-DDR stream (W2).  It is enabled only when software starts
    // the AXI2SD DMA command; otherwise all signals remain idle.
    wire [AXI_ADDR_WIDTH-1:0] cpu_dma_w2_addr_base;
    wire [31:0] cpu_dma_w2_filesize;
    wire cpu_dma_w2_write_start, cpu_dma_w2_tvalid, cpu_dma_w2_tready;
    wire [31:0] cpu_dma_w2_tdata;
    wire [3:0] cpu_dma_w2_tstrb;
    wire cpu_dma_w2_done, cpu_dma_w2_error;

    //------------------------------------------------------------------------
    // The DDR3 IP
    //------------------------------------------------------------------------
    // NOTE: AXI_ADDR_SHIFT / AXI_ADDR_WIDTH / AXI_DATA_WIDTH are deliberately
    // NOT overridden here. In the generated IP they are declared inside
    // `ifdef AXI_STANDARD_EN, and that macro comes from the IP's own para.vh
    // (`include "./para.vh" at ddr3_bist.v:12). A tool whose include path does
    // not reach the IP directory never sees the macro, so those parameters do
    // not exist and naming them is a hard error.
    //
    // Nothing is lost by leaving them out: their defaults are exactly the
    // values needed here --
    //   AXI_ADDR_SHIFT  = 2
    //   AXI_ADDR_WIDTH  = CTRL_ADDR_WIDTH + AXI_ADDR_SHIFT = 28 + 2 = 30
    //   AXI_DATA_WIDTH  = 8*MEM_DQ_WIDTH = 256
    // CTRL_ADDR_WIDTH and MEM_DQ_WIDTH are outside the ifdef, so they are
    // passed explicitly.
    wire ddr_cdc_source_error, ddr_cdc_destination_error;
    axi32_async_cdc #(
        .ADDR_WIDTH(AXI_ADDR_WIDTH), .DATA_WIDTH(AXI_DATA_WIDTH),
        .ID_WIDTH(AXI_ID_WIDTH), .FIFO_ADDR_WIDTH(3)
    ) u_ddr_axi_cdc (
        .s_clk_i(core_clk), .m_clk_i(ddr_ui_clk),
        .common_rst_i(!core_clk_rst_n || !ddr_ui_rst_n),
        .s_active_o(), .m_active_o(),
        .s_awvalid_i(dma_axi_awvalid), .m_awvalid_o(ddr_axi_awvalid),
        .s_awaddr_i(dma_axi_awaddr), .m_awaddr_o(ddr_axi_awaddr),
        .s_awid_i(dma_axi_awid), .m_awid_o(ddr_axi_awid),
        .s_awlen_i(dma_axi_awlen), .m_awlen_o(ddr_axi_awlen),
        .s_awsize_i(dma_axi_awsize), .m_awsize_o(ddr_axi_awsize),
        .s_awburst_i(dma_axi_awburst), .m_awburst_o(ddr_axi_awburst),
        .s_wvalid_i(dma_axi_wvalid), .m_wvalid_o(ddr_axi_wvalid),
        .s_wdata_i(dma_axi_wdata), .m_wdata_o(ddr_axi_wdata),
        .s_wstrb_i(dma_axi_wstrb), .m_wstrb_o(ddr_axi_wstrb),
        .s_wlast_i(dma_axi_wlast), .m_wlast_o(ddr_axi_wlast),
        .s_arvalid_i(dma_axi_arvalid), .m_arvalid_o(ddr_axi_arvalid),
        .s_araddr_i(dma_axi_araddr), .m_araddr_o(ddr_axi_araddr),
        .s_arid_i(dma_axi_arid), .m_arid_o(ddr_axi_arid),
        .s_arlen_i(dma_axi_arlen), .m_arlen_o(ddr_axi_arlen),
        .s_arsize_i(dma_axi_arsize), .m_arsize_o(ddr_axi_arsize),
        .s_arburst_i(dma_axi_arburst), .m_arburst_o(ddr_axi_arburst),
        .s_bready_i(dma_axi_bready), .m_bready_o(ddr_axi_bready),
        .s_rready_i(dma_axi_rready), .m_rready_o(ddr_axi_rready),
        .s_awready_o(dma_axi_awready), .m_awready_i(ddr_axi_awready),
        .s_wready_o(dma_axi_wready), .m_wready_i(ddr_axi_wready),
        .s_arready_o(dma_axi_arready), .m_arready_i(ddr_axi_arready),
        .s_bvalid_o(dma_axi_bvalid), .m_bvalid_i(ddr_axi_bvalid),
        .s_bid_o(dma_axi_bid), .m_bid_i(ddr_axi_bid),
        .s_bresp_o(dma_axi_bresp), .m_bresp_i(ddr_axi_bresp),
        .s_rvalid_o(dma_axi_rvalid), .m_rvalid_i(ddr_axi_rvalid),
        .s_rdata_o(dma_axi_rdata), .m_rdata_i(ddr_axi_rdata),
        .s_rid_o(dma_axi_rid), .m_rid_i(ddr_axi_rid),
        .s_rresp_o(dma_axi_rresp), .m_rresp_i(ddr_axi_rresp),
        .s_rlast_o(dma_axi_rlast), .m_rlast_i(ddr_axi_rlast),
        .s_awlock_i(1'b0), .m_awlock_o(),
        .s_awcache_i(4'b0), .m_awcache_o(),
        .s_awprot_i(3'b0), .m_awprot_o(),
        .s_awqos_i(4'b0), .m_awqos_o(),
        .s_awregion_i(4'b0), .m_awregion_o(),
        .s_arlock_i(1'b0), .m_arlock_o(),
        .s_arcache_i(4'b0), .m_arcache_o(),
        .s_arprot_i(3'b0), .m_arprot_o(),
        .s_arqos_i(4'b0), .m_arqos_o(),
        .s_arregion_i(4'b0), .m_arregion_o(),
        .s_idle_o(), .m_idle_o(),
        .s_write_outstanding_o(), .s_write_data_outstanding_o(),
        .s_read_outstanding_o(), .s_write_partial_o(),
        .m_write_outstanding_o(), .m_write_data_outstanding_o(),
        .m_read_outstanding_o(), .m_write_partial_o(),
        .s_protocol_error_o(ddr_cdc_source_error),
        .m_protocol_error_o(ddr_cdc_destination_error)
    );

    ddr3_bist #(
        .MEM_ROW_WIDTH     (MEM_ROW_WIDTH),
        .MEM_COLUMN_WIDTH  (MEM_COLUMN_WIDTH),
        .MEM_BANK_WIDTH    (MEM_BANK_WIDTH),
        .MEM_DQ_WIDTH      (MEM_DQ_WIDTH),
        .MEM_DM_WIDTH      (MEM_DQS_WIDTH),
        .MEM_DQS_WIDTH     (MEM_DQS_WIDTH),
        .CTRL_ADDR_WIDTH   (CTRL_ADDR_WIDTH),
        .DEVICE_ID         (DEVICE_ID)
    ) u_ddr3_ip (
        .ref_clk           (ref_clk),
        .resetn            (ddr_ip_reset_n),         // KEY0 and IP reset are both active low
        .core_clk          (ddr_ui_clk),
        .pll_lock          (pll_lock),
        .phy_pll_lock      (),
        .gpll_lock         (),
        .rst_gpll_lock     (),
        .ddrphy_cpd_lock   (ddrphy_cpd_lock),
        .ddr_init_done     (ddr_init_done),
        // The PHY's own "training did not converge" flag. Was left dangling,
        // which both warns (vopt-2718) and throws away the single most useful
        // bring-up signal the IP exports.
        .dbg_ddrphy_init_fail (dbg_ddrphy_init_fail),

        // write channel
        .axi_awaddr        (ddr_axi_awaddr),
        .axi_awid          (ddr_axi_awid),
        .axi_awlen         (ddr_axi_awlen),
        .axi_awsize        (ddr_axi_awsize),
        .axi_awburst       (ddr_axi_awburst),
        .axi_awready       (ddr_axi_awready),
        .axi_awvalid       (ddr_axi_awvalid),
        .axi_wdata         (ddr_axi_wdata),
        .axi_wstrb         (ddr_axi_wstrb),
        .axi_wlast         (ddr_axi_wlast),
        .axi_wvalid        (ddr_axi_wvalid),
        .axi_wready        (ddr_axi_wready),
        .axi_bready        (ddr_axi_bready),
        .axi_bid           (ddr_axi_bid),
        .axi_bresp         (ddr_axi_bresp),
        .axi_bvalid        (ddr_axi_bvalid),
        // read channel
        .axi_araddr        (ddr_axi_araddr),
        .axi_arid          (ddr_axi_arid),
        .axi_arlen         (ddr_axi_arlen),
        .axi_arsize        (ddr_axi_arsize),
        .axi_arburst       (ddr_axi_arburst),
        .axi_arvalid       (ddr_axi_arvalid),
        .axi_arready       (ddr_axi_arready),
        .axi_rready        (ddr_axi_rready),
        .axi_rdata         (ddr_axi_rdata),
        .axi_rvalid        (ddr_axi_rvalid),
        .axi_rlast         (ddr_axi_rlast),
        .axi_rid           (ddr_axi_rid),
        .axi_rresp         (ddr_axi_rresp),

        // APB debug/config port: unused, parked inactive on a stable clock.
        .apb_clk           (sys_clk),
        .apb_rst_n         (rst_in),
        .apb_sel           (1'b0),
        .apb_enable        (1'b0),
        .apb_addr          (8'h00),
        .apb_write         (1'b0),
        .apb_ready         (),
        .apb_wdata         (16'h0000),
        .apb_rdata         (),

        // debug/calibration control -- must be driven, see above
        .dbg_ddrphy_rst_n  (dbg_ddrphy_rst_n),
        .dbg_gate_start    (dbg_gate_start),
        .dbg_cpd_start     (dbg_cpd_start),
        .dbg_gpll_scan_rst (dbg_gpll_scan_rst),
        .ck_dly_en         (ck_dly_en),

        // remaining calibration overrides: 0 in the vendor default config
        .samp_position_dyn_adj     (1'b0),
        .wrcal_position_dyn_adj    (1'b0),
        .force_read_clk_ctrl       (1'b0),
        .init_samp_position_even   ({8*MEM_DQS_WIDTH{1'b0}}),
        .init_samp_position_odd    ({8*MEM_DQS_WIDTH{1'b0}}),
        .init_wrcal_position       ({8*MEM_DQS_WIDTH{1'b0}}),
        .init_slip_step            ({4*MEM_DQS_WIDTH{1'b0}}),
        .init_read_clk_ctrl        ({3*MEM_DQS_WIDTH{1'b0}}),
        .init_ck_dly_step          (8'h00),
        .debug_cpd_offset          (10'h000),
        .debug_cpd_offset_adj      (1'b0),
        .debug_cpd_offset_dir      (1'b0),

        // DDR3 device
        .mem_rst_n         (mem_rst_n),
        .mem_ck            (mem_ck),
        .mem_ck_n          (mem_ck_n),
        .mem_cke           (mem_cke),
        .mem_cs_n          (mem_cs_n),
        .mem_ras_n         (mem_ras_n),
        .mem_cas_n         (mem_cas_n),
        .mem_we_n          (mem_we_n),
        .mem_odt           (mem_odt),
        .mem_a             (mem_a),
        .mem_ba            (mem_ba),
        .mem_dq            (mem_dq),
        .mem_dqs           (mem_dqs),
        .mem_dqs_n         (mem_dqs_n),
        .mem_dm            (mem_dm)
    );

    //------------------------------------------------------------------------
    // Frame buffer index (double buffering)
    //
    // I_W0_buf / I_R0_buf are INPUTS on DMA4DDR_ctrl_v1 -- the controller does
    // NOT export its buffer index (O_fdma_wbuf is an internal debug register,
    // not a port), so the integrator generates it. The write side takes the
    // current buffer; the read side takes the same index delayed by one buffer
    // through uisetvbuf, so the display reads the frame written one buffer ago
    // while the sensor writes the current one.
    //------------------------------------------------------------------------
    localparam integer N_BUFS = 3;      // must match W0_BUFSIZE / R0_BUFSIZE

    // The frame counter lives in the Ethernet parser clock domain, where the
    // admitted W0 frame header is generated, and is handed to core_clk as a
    // one-hot ring.
    //
    // Two reasons for that shape rather than a binary counter sampled directly:
    //   * a one-cycle tuser pulse cannot be reliably sampled by an unrelated
    //     clock, so the count has to be done where the pulse is born;
    //   * a binary 0/1/2 counter changes two bits at the 1->2 and 2->0 edges,
    //     so an asynchronous sample could land on an out-of-range value. A
    //     one-hot ring changes TWO bits at each rotation. Per-bit synchronisers
    //     may observe all-zero or two-hot intermediate states. Decode only
    //     legal one-hot samples and retain the previous legal buffer otherwise.
    // This filter assumes frame rotations are separated by settling time;
    // it is not an atomic event/payload handshake for arbitrary-rate changes.
    // Two-flop synchroniser into core_clk, then decode.
    reg [N_BUFS-1:0] wr_ring_s1, wr_ring_s2;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            wr_ring_s1 <= 3'b001;
            wr_ring_s2 <= 3'b001;
        end else begin
            wr_ring_s1 <= wr_ring;
            wr_ring_s2 <= wr_ring_s1;
        end
    end

    reg [7:0] wr_bufn;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            wr_bufn <= 8'd0;
        end else begin
            case (wr_ring_s2)
                3'b001:  wr_bufn <= 8'd0;
                3'b010:  wr_bufn <= 8'd1;
                3'b100:  wr_bufn <= 8'd2;
                default: wr_bufn <= wr_bufn;
            endcase
        end
    end

    wire [7:0] rd_bufn;
    reg [7:0] rd_bufn_committed_core;
    assign rd_bufn = rd_bufn_committed_core;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            rd_bufn_committed_core <= 8'd0;
            w0_commit_toggle_core <= 1'b0;
        end else if (diag_w0_done) begin
            rd_bufn_committed_core <= diag_w0_bufn;
            w0_commit_toggle_core <= ~w0_commit_toggle_core;
        end
    end

    //------------------------------------------------------------------------
    // The DMA / frame-buffer controller
    //------------------------------------------------------------------------
    DMA4DDR_ctrl_v1 #(
        .ENABLE_NPU(ENABLE_NPU == 1),
        .AXI_DATA_WIDTH   (AXI_DATA_WIDTH),
        .AXI_ADDR_WIDTH   (AXI_ADDR_WIDTH),
        .AXI_ID_WIDTH     (AXI_ID_WIDTH),
        .R3_DATAWIDTH     (32),

        .ENABLE_W0        (1),
        .W0_PACKET_MODE   (1),
        .ENABLE_R0        (1),
        .R0_FRAME_DESCRIPTOR_ENABLE (1),
        // CPU storage uses W1/R2/R3; video continues to use W0/R0.
        .ENABLE_W1        (1),
        .ENABLE_W2        (1),
        .ENABLE_W3        (0),
        .ENABLE_R1        (0),
        .ENABLE_R2        (1),
        .ENABLE_R3        (1),
        .ENABLE_R4        (0),

        .W0_DATAWIDTH     (32),
        .W0_XSIZE         (H_ACTIVE),
        .W0_XSTRIDE       (H_ACTIVE),
        .W0_YSIZE         (V_ACTIVE),
        .W0_XDIV          (2),
        .W0_BUFSIZE       (N_BUFS),
        .W0_BASEADDR      (30'h0),

        .R0_DATAWIDTH     (32),
        .R0_XSIZE         (H_ACTIVE),
        .R0_XSTRIDE       (H_ACTIVE),
        .R0_YSIZE         (V_ACTIVE),
        .R0_XDIV          (2),
        .R0_BUFSIZE       (N_BUFS),
        .R0_BASEADDR      (30'h0)
    ) u_dma (
        // Both DMA clock ports use the application clock: I_ui_clk clocks
        // the stream/FIFO controls and M_AXI_ACLK clocks uiFDMA. The complete
        // AXI bridge above connects this master to the DDR IP's native clock.
        .I_ui_clk         (core_clk),
        .I_ui_rstn        (dma_ui_rst_n && npu_link_rst_n),
        .sys_rst_n        (dma_sys_rst_n),

        .M_AXI_ACLK       (core_clk),
        .M_AXI_ARESETn    (dma_axi_rst_n && npu_link_rst_n),

        .M_AXI_AWID       (dma_axi_awid),
        .M_AXI_AWADDR     (dma_axi_awaddr),
        .M_AXI_AWLEN      (dma_axi_awlen),
        .M_AXI_AWSIZE     (dma_axi_awsize),
        .M_AXI_AWBURST    (dma_axi_awburst),
        .M_AXI_AWLOCK     (),
        .M_AXI_AWCACHE    (),
        .M_AXI_AWPROT     (),
        .M_AXI_AWQOS      (),
        .M_AXI_AWVALID    (dma_axi_awvalid),
        .M_AXI_AWREADY    (dma_axi_awready),

        .M_AXI_WDATA      (dma_axi_wdata),
        .M_AXI_WSTRB      (dma_axi_wstrb),
        .M_AXI_WLAST      (dma_axi_wlast),
        .M_AXI_WVALID     (dma_axi_wvalid),
        .M_AXI_WREADY     (dma_axi_wready),

        .M_AXI_BID        (dma_axi_bid),
        .M_AXI_BRESP      (dma_axi_bresp),
        .M_AXI_BVALID     (dma_axi_bvalid),
        .M_AXI_BREADY     (dma_axi_bready),

        .M_AXI_ARID       (dma_axi_arid),
        .M_AXI_ARADDR     (dma_axi_araddr),
        .M_AXI_ARLEN      (dma_axi_arlen),
        .M_AXI_ARSIZE     (dma_axi_arsize),
        .M_AXI_ARBURST    (dma_axi_arburst),
        .M_AXI_ARLOCK     (),
        .M_AXI_ARCACHE    (),
        .M_AXI_ARPROT     (),
        .M_AXI_ARQOS      (),
        .M_AXI_ARVALID    (dma_axi_arvalid),
        .M_AXI_ARREADY    (dma_axi_arready),

        .M_AXI_RID        (dma_axi_rid),
        .M_AXI_RDATA      (dma_axi_rdata),
        .M_AXI_RRESP      (dma_axi_rresp),
        .M_AXI_RLAST      (dma_axi_rlast),
        .M_AXI_RVALID     (dma_axi_rvalid),
        .M_AXI_RREADY     (dma_axi_rready),

        // ---- CPU D writeback stream (W1) -------------------------------
        .I_NW_req(nw_req_o),
        .O_NW_grant(nw_grant_i),
        .I_NW_addr(nw_addr_o),
        .I_NW_beats(nw_beats_o),
        .I_NW_data(nw_data_o),
        .I_NW_strb(nw_strb_o),
        .O_NW_take(nw_take_i),
        .O_NW_done(nw_done_i),
        .O_NW_error(nw_error_i),
        .O_NW_pending_b(nw_pending_b_i),
        .I_NR_req(nr_req_o),
        .O_NR_grant(nr_grant_i),
        .I_NR_addr(nr_addr_o),
        .I_NR_beats(nr_beats_o),
        .O_NR_data(nr_data_i),
        .O_NR_valid(nr_valid_i),
        .O_NR_done(nr_done_i),
        .O_NR_error(nr_error_i),
        .W1_addr_base     (cpu_dma_w1_addr_base),
        .W1_filesize      (cpu_dma_w1_filesize),
        .W1_write_start   (cpu_dma_w1_write_start),
        .I_W1_wclk        (core_clk),
        .I_W1_tvalid      (cpu_dma_w1_tvalid),
        .I_W1_tdata       (cpu_dma_w1_tdata),
        .I_W1_tstrb       (cpu_dma_w1_tstrb),
        .O_W1_tready      (cpu_dma_w1_tready),
        .O_W1_done        (cpu_dma_w1_done),
        .O_W1_error       (cpu_dma_w1_error),
        .W1_MS            (),

        // ---- SD direct-to-DDR write stream (W2) -------------------------
        .W2_addr_base     (cpu_dma_w2_addr_base),
        .W2_filesize      (cpu_dma_w2_filesize),
        .W2_write_start   (cpu_dma_w2_write_start),
        .I_W2_wclk        (core_clk),
        .I_W2_tvalid      (cpu_dma_w2_tvalid),
        .I_W2_tdata       (cpu_dma_w2_tdata),
        .I_W2_tstrb       (cpu_dma_w2_tstrb),
        .O_W2_tready      (cpu_dma_w2_tready),
        .O_W2_done        (cpu_dma_w2_done),
        .O_W2_error       (cpu_dma_w2_error),
        .W2_MS            (),

        // ---- CPU D read stream (R2) -----------------------------------
        .R2_addr_base     (cpu_dma_r2_addr_base),
        .R2_filesize      (cpu_dma_r2_filesize),
        .R2_read_start    (cpu_dma_r2_read_start),
        .I_R2_rclk        (core_clk),
        .I_R2_tready      (cpu_dma_r2_tready),
        .O_R2_tdata       (cpu_dma_r2_tdata),
        .R2_MS            (),
        .R2_rdusedw       (),
        .O_R2_tvalid      (cpu_dma_r2_tvalid),
        .O_R2_tlast       (cpu_dma_r2_tlast),
        .O_R2_tuser       (),

        // ---- CPU I read stream (R3) -----------------------------------
        .R3_addr_base     (cpu_dma_r3_addr_base),
        .R3_filesize      (cpu_dma_r3_filesize),
        .R3_read_start    (cpu_dma_r3_read_start),
        .I_R3_rclk        (core_clk),
        .I_R3_tready      (cpu_dma_r3_tready),
        .O_R3_tdata       (cpu_dma_r3_tdata),
        .R3_MS            (),
        .O_R3_tvalid      (cpu_dma_r3_tvalid),
        .O_R3_tuser       (),
        .O_R3_tlast       (cpu_dma_r3_tlast),

        // ---- W0 pixel stream (remote USB camera via RGMII) -------------
        // video_wclk is the parser clock (recovered RGMII/GMII domain), not
        // core_clk. The async FIFO inside the controller crosses into the
        // 175 MHz application/DDR domain.
        .I_W0_en          (1'b1),
        .I_W0_wclk        (video_wclk),
        .I_W0_tuser       (video_w0_tuser),
        .I_W0_tvalid      (video_w0_tvalid),
        .I_W0_tdata       (video_w0_tdata),
        .I_W0_tlast       (video_w0_tlast),
        .I_W0_abort_toggle(pc_w0_abort_toggle),
        .O_W0_abort_done_toggle(pc_w0_abort_done_toggle),
        .O_W0_tready      (video_w0_tready),
        .O_W0_sync_cnt    (),
        .I_W0_buf         (wr_bufn),
        .O_diag_w0_done   (diag_w0_done),
        .O_diag_w0_flush  (diag_w0_flush),
        .O_diag_w0_full   (diag_w0_full),
        .O_diag_w0_input  (w0_input_debug),
        .O_diag_w0_state  (w0_state_debug),
        .O_diag_w0_bufn   (diag_w0_bufn),

        // ---- R0 pixel stream (to the HDMI readout) ----------------------
        .I_R0_en          (r0_en),
        .I_R0sync_en      (1'b1),
        .I_R0_rclk        (pix_clk),
        .I_R0_tready      (r0_tready),
        .O_R0_tuser       (r0_tuser),
        .O_R0_tvalid      (r0_tvalid),
        .O_R0_tdata       (r0_tdata),
        .O_R0_vrst        (r0_vrst),
        .O_R0_tlast       (r0_tlast),
        .O_R0_sync_cnt    (r0_sync_cnt),
        .O_R0_frame_sequence(r0_frame_sequence),
        .O_R0_frame_sequence_valid(r0_frame_sequence_valid),
        .I_R0_buf         (rd_bufn)
    );

    //------------------------------------------------------------------------
    // CPU storage path.  The wrapper exposes only the three CPU AXIS channels
    // consumed above; DMA4DDR_ctrl_v1 remains the sole physical DDR master.
    // The CPU starts from shared Boot SRAM at 0x00002000 and can enter the
    // DDR window after training completes.
    //------------------------------------------------------------------------
    // Release the CPU with the core clock reset.  Imemory/Dmemory hold only
    // their DDR request handshakes until ddr_init_done; Boot SRAM can thus be
    // used by a loader before DDR training finishes.
    // CPU/cache and all application endpoints share core_clk. HALT still
    // drains accepted CPU transactions before the loader resets the caches.
    wire cpu_storage_rst = !core_clk_rst_n;

    wire [7:0] lcd_d_out;
    wire lcd_cint_out, lcd_cint_oe, lcd_cscl_out, lcd_csda_out;
    // LCD reads use the 8-bit panel bus. During normal LCD_RD=1 cycles the
    // same MMIO sample register exposes the two touch inputs for bit-banged
    // GT911 access (bit 0=SDA, bit 1=INT).
    wire [7:0] lcd_touch_sample = lcd_rd ? {6'b0, touch_int, touch_sda} : lcd_d;

    cpu_ddr_storage_subsystem #(
        .PERIPHERAL_RESET_SEPARATE(1),
        .RESET_VECTOR_ADDR (32'h00002000),
        // Keep the boot image inside this candidate so PDS and simulation do
        // not depend on the original developer's absolute drive path.
        .BOOT_INIT_FILE("snapshot/source/soc/boot_image.memh"),
        .CPU_ASYNC_CLOCK(0),
         .CPU_REGISTER_I_READ_RESP(1), .CPU_REGISTER_D_READ_RESP(1), .CPU_REGISTER_D_WRITE_RESP(1), .CPU_SYNC_DRAIN_HALT(1),
        .UART_CLOCK_HZ(CPU_FREQ_MHZ*1_000_000), .SD_CLOCK_HZ(CPU_FREQ_MHZ*1_000_000),
        .SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1),
        .CPU_SUPPORT_LOAD_BYPASS(1), .CPU_SUPPORT_MUL_BYPASS(1),
        .CPU_SUPPORT_MUL_E1_BYPASS(0), .CPU_REGISTER_MEM_COMPLETE(1),
        .CPU_EXTRA_DECODE_STAGE(1), .CPU_USE_PARTIAL_MULTIPLIER(1),
        .CPU_MUL_REDUCE_AT_WB(1),
        .CPU_REGISTERED_BRANCH_REDIRECT(1), .CPU_REGISTER_DIV_COMPLETE(1),
        .CPU_SUPPORT_REGFILE_DISTRIBUTED(2),
        .CPU_ENABLE_BRANCH_PREDICTOR(1), .CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT(1),
        // Boot uses L1D; private DDR and explicitly owned DMA buffers use L1/L2.
        // Video, MMIO and the original NPU shared buffers remain uncached.
        .CPU_CACHE_BOOT_ENABLE(1), .CPU_CACHE_DMA_ENABLE(0), .CPU_CHECK_EXECUTE(1),
        .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10),
        .CPU_CACHE_ADDR_MIN(`SOC_CPU_PRIVATE_CACHE_BASE), .CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT),
        .ENABLE_NPU(ENABLE_NPU == 1)
    ) u_cpu_ddr_storage (
        .npu_wr_valid_o(npu_wr_valid_o),
        .npu_wr_ready_i(npu_wr_ready_i),
        .npu_wr_addr_o(npu_wr_addr_o),
        .npu_wr_data_o(npu_wr_data_o),
        .npu_wr_rsp_valid_i(npu_wr_rsp_valid_i),
        .npu_wr_rsp_ready_o(npu_wr_rsp_ready_o),
        .npu_rd_valid_o(npu_rd_valid_o),
        .npu_rd_ready_i(npu_rd_ready_i),
        .npu_rd_addr_o(npu_rd_addr_o),
        .npu_rd_data_i(npu_rd_data_i),
        .npu_rd_rsp_valid_i(npu_rd_rsp_valid_i),
        .npu_rd_rsp_ready_o(npu_rd_rsp_ready_o),
        .clk_i             (core_clk), .cpu_clk_i(core_clk), .rst_i             (cpu_storage_rst),
        .peripheral_rst_i(!peripheral_rst_n),
         .ddr_init_done_i   (ddr_init_soc_q), .cpu_intr_i   (npu_irq), .cpu_timer_intr_i (1'b0),
         .uart_rxd_i        (uart_rxd), .uart_txd_o       (uart_txd),
         .sdclk_o           (sdclk), .sdcmd_io            (sdcmd), .sddat_io (sddat),
         .led_bus_value_o   (cpu_led_value), .led_bus_override_o(cpu_led_override),
         .lcd_blk_o         (lcd_blk), .lcd_res_o(lcd_res), .lcd_cs_o(lcd_cs),
         .lcd_dc_o          (lcd_dc), .lcd_wr_o(lcd_wr), .lcd_rd_o(lcd_rd),
         .lcd_d_o           (lcd_d_out), .lcd_d_i(lcd_touch_sample), .lcd_cres_o(),
         .lcd_cint_o(lcd_cint_out), .lcd_cint_oe_o(lcd_cint_oe),
         .lcd_cscl_o(lcd_cscl_out), .lcd_csda_o(lcd_csda_out),
         .touch_int_i(touch_int),
        .dma_r3_addr_base_o(cpu_dma_r3_addr_base), .dma_r3_filesize_o(cpu_dma_r3_filesize),
        .dma_r3_read_start_o(cpu_dma_r3_read_start), .dma_r3_tvalid_i(cpu_dma_r3_tvalid),
        .dma_r3_tready_o(cpu_dma_r3_tready), .dma_r3_tdata_i(cpu_dma_r3_tdata),
        .dma_r3_tlast_i(cpu_dma_r3_tlast), .dma_r2_addr_base_o(cpu_dma_r2_addr_base),
        .dma_r2_filesize_o(cpu_dma_r2_filesize), .dma_r2_read_start_o(cpu_dma_r2_read_start),
        .dma_r2_tvalid_i(cpu_dma_r2_tvalid), .dma_r2_tready_o(cpu_dma_r2_tready),
        .dma_r2_tdata_i(cpu_dma_r2_tdata), .dma_r2_tlast_i(cpu_dma_r2_tlast),
        .dma_w1_addr_base_o(cpu_dma_w1_addr_base), .dma_w1_filesize_o(cpu_dma_w1_filesize),
        .dma_w1_write_start_o(cpu_dma_w1_write_start), .dma_w1_tvalid_o(cpu_dma_w1_tvalid),
        .dma_w1_tready_i(cpu_dma_w1_tready), .dma_w1_tdata_o(cpu_dma_w1_tdata),
         .dma_w1_tstrb_o(cpu_dma_w1_tstrb),
         .dma_w1_done_i(cpu_dma_w1_done), .dma_w1_error_i(cpu_dma_w1_error),
         .dma_w2_addr_base_o(cpu_dma_w2_addr_base),
         .dma_w2_filesize_o(cpu_dma_w2_filesize),
         .dma_w2_write_start_o(cpu_dma_w2_write_start),
         .dma_w2_tvalid_o(cpu_dma_w2_tvalid), .dma_w2_tready_i(cpu_dma_w2_tready),
         .dma_w2_tdata_o(cpu_dma_w2_tdata), .dma_w2_tstrb_o(cpu_dma_w2_tstrb),
         .dma_w2_done_i(cpu_dma_w2_done), .dma_w2_error_i(cpu_dma_w2_error)
    );

    assign lcd_d = lcd_rd ? lcd_d_out : 8'bz;
    // CINT is push-pull only during the short GT911 address/reset sequence;
    // it is released afterward. SCL/SDA are open-drain master lines.
    assign touch_int = lcd_cint_oe ? lcd_cint_out : 1'bz;
    assign touch_scl = lcd_cscl_out ? 1'bz : 1'b0;
    assign touch_sda = lcd_csda_out ? 1'bz : 1'b0;


    //------------------------------------------------------------------------
    // Init watchdog: raise ddr_error if the controller never finishes training.
    // A silent DDR failure is otherwise indistinguishable from a dead datapath
    // on the bench.
    //------------------------------------------------------------------------
    reg [31:0] wdog_cnt = 32'd0;
    reg        init_failed = 1'b0;

    // Count even while the DDR lock holds the application in reset.
    always @(posedge core_clk or negedge ddr_global_reset_n) begin
        if (!ddr_global_reset_n) begin
            wdog_cnt    <= 32'd0;
            init_failed <= 1'b0;
        end else if (!ddr_init_soc_q && !init_failed) begin
            if (wdog_cnt >= INIT_WDOG_CYCLES[31:0])
                init_failed <= 1'b1;
            else
                wdog_cnt <= wdog_cnt + 32'd1;
        end
    end

    assign ddr_error = ddr_lock_fault_q || init_failed || ddr_cdc_source_error || ddr_cdc_destination_error;

endmodule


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
    // Official ADS UG990102 sections 8.2.17/8.2.39: protect identical
    // registers from merging; PAP_ASYNC_REG also groups each release chain.
    (* PAP_ASYNC_REG = 1, syn_preserve = 1 *) reg [STAGES-1:0] sync;

    always @(posedge clk or negedge rst_n_in) begin
        if (!rst_n_in)
            sync <= {STAGES{1'b0}};
        else
            sync <= {sync[STAGES-2:0], 1'b1};
    end

    assign rst_n_out = sync[STAGES-1];

endmodule

