//----------------------------------------------------------------------------
// ethernet_video_hdmi_top.sv
//
// Ethernet RX-only HDMI top: PC RGMII RX -> DDR3 -> HDMI.
// No OV5640/DVP frontend. HDMI and PC see the accepted R0 stream.
// MDIO is retained solely for deterministic RTL8211F RX-delay management.
//
// The top-level datapath is PC Ethernet RX -> DDR3 -> HDMI.
//   Only the official HMIC_S IP is instantiated here. The AXI4 write/read
//   channels are brought out as internal nets and are driven by the Ethernet ingress and HDMI readout share the existing DDR interface.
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

module ethernet_video_hdmi_top #(
    parameter [31:0] FW_ID = 32'h0928B044,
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
    // PC Ethernet is the sole video source; W0 receives the parsed RGB565 stream.
    parameter integer PC_ETH_MODE     = 1,
    // ETHERNET_RX_ONLY: PC Ethernet is the sole video source; no DVP frontend.
    // How long to wait for DDR init before flagging an error, in sys_clk cycles.
    // PHY training takes ~155us; at 27MHz that is ~4200 cycles, so 27MHz/1MHz
    // scale is generous. Default ~100ms worth of 27MHz cycles.
    parameter integer INIT_WDOG_CYCLES = 27_000_000/10
)(
    // ---- board clocks and reset ----------------------------------------
    input  wire                       sys_clk,        // D18, 27 MHz
    input  wire                       clk_p,          // N3, 125 MHz, HSTL15D_I
    input  wire                       clk_n,          // N2, 125 MHz, HSTL15D_I
    input  wire                       rst_in,         // C22 / KEY0, active low
    
    // PC Ethernet is the only video source in this candidate.
    output wire                       uart_tx,       // official 200Pro C24, 115200 8N1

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

    // ---- RTL8211F / RGMII receive-only input ----------------------------
    input  wire                       phy0_rxc,
    input  wire                       phy0_rxctrl,
    input  wire [3:0]                 phy0_rxd,
    output wire                       phy0_txc,
    output wire                       phy0_txctrl,
    output wire [3:0]                 phy0_txd,
    output wire                       phy0_mdc,
    inout  wire                       phy0_mdio,

    // ---- status LEDs, 8 on this board (led[0] = A20, ..., led[7] = B17) --
    // Bring-up observability. Without these the DDR status outputs would be
    // unconstrained, and a board that fails to train would look identical to
    // one that trained and is displaying nothing.
    //   led[0] HDMI I2C init done        led[4] ddrphy_cpd_lock
    //   led[1] ddr_init_done             led[5] free-running pixel-clock heartbeat
    //   led[2] ddr_error (init never finished)   led[6] R0 stream active
    //   led[3] pll_lock                  led[7] DDR PHY training failed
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
    // core_clk domain reset.
    // core_clk is produced by the IP's internal PLL, so it does not exist at
    // power-up. Release rst_in into that domain with async assert / sync
    // release, otherwise the AXI logic can come out of reset before the PLL
    // has locked.
    //------------------------------------------------------------------------
    wire core_clk;
    wire core_clk_rst_n;

    // DDR status, observed on the LEDs rather than exported as pins
    // (see the note in the port list).
    wire ddr_init_done;
    wire pll_lock;
    wire ddrphy_cpd_lock;
    wire ddr_error;
    wire dbg_ddrphy_init_fail;

    rst_sync #(.STAGES(8)) u_core_rst (
        .clk      (core_clk),
        .rst_n_in (rst_in),         // KEY0 is active low; downstream reset is active low
        .rst_n_out(core_clk_rst_n)
    );

    //------------------------------------------------------------------------
    // Pixel domain: 27 MHz board clock -> 74.25 MHz pixel clock (720p60).
    // The HDMI readout runs on this clock; the Ethernet write path is in the
    // frame buffer crosses it into core_clk inside DMA4DDR_ctrl_v1's async
    // FIFOs, so the two domains must be genuinely independent.
    //------------------------------------------------------------------------
    wire pix_clk;
    wire cfg_clk;
    wire clk25_unused;
    wire pll_locked;

    // HDMI timing and transmitter initialization must not depend on Ethernet
    // traffic. DDR frame availability is handled by the DMA read path.
    wire pix_domain_rst_n = pll_locked & rst_in;
    wire cfg_domain_rst_n = pll_locked & rst_in;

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
    always @(posedge pix_clk or negedge pix_domain_rst_n) begin
        if (!pix_domain_rst_n)
            pix_por_count <= 8'd0;
        else if (!pix_por_count[7])
            pix_por_count <= pix_por_count + 8'd1;
    end

    wire pix_reset_n = pix_por_count[7];

    //------------------------------------------------------------------------
    // HDMI transmitter (MS7210) I2C init, on the 10 MHz config clock.
    // Release it 1 ms after PLL lock / external reset release.
    //------------------------------------------------------------------------
    reg [15:0] reset_count;
    always @(posedge cfg_clk or negedge cfg_domain_rst_n) begin
        if (!cfg_domain_rst_n) begin
            reset_count        <= 16'd0;
        end else begin
            if (reset_count < 16'd10000)
                reset_count <= reset_count + 16'd1;
        end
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

    // B017: HDMI is the ONLY ready driver. Ethernet observes accepted R0;
    // it cannot request DDR reads or backpressure HDMI.
    wire [31:0] r0_tap_pixel_count, r0_tap_frame_count, r0_tap_complete_count;
    wire [31:0] r0_tap_drop_count, r0_tap_overflow_count, r0_tap_fifo_high_water;
    wire [31:0] r0_mirror_packet_count, r0_mirror_frame_count, r0_mirror_drop_count;
    wire [191:0] r0_tap_probe_sys;
    wire [95:0] r0_tx_probe_sys;
    //------------------------------------------------------------------------
    // Named Ethernet RX island. All RGMII/GMII/FCS/UDP logic is contained in
    // ethernet_rx_video.sv; the top only connects its video stream to W0.
    //------------------------------------------------------------------------
    wire        w0_tready;
    wire [7:0]  w0_sync_cnt;
    wire        pc_rx_clk;
    wire        recovered_rx_clk, recovered_rx_valid, recovered_rx_error;
    wire [7:0]  recovered_rx_data;
    wire [31:0] gmii_cdc_status, recovered_fcs_bad;
    wire        recovered_pll_locked, recovered_packet_good;
    wire        phy_init_done, phy_found;
    wire [31:0] phy_status_ref, phy_delays_ref;
    wire [31:0] rx_filtered_packets;
    wire        pc_rx_valid, pc_rx_error;
    wire [7:0]  pc_rx_data;
    wire        pc_w0_tuser, pc_w0_tvalid, pc_w0_tlast;
    wire [31:0] pc_w0_tdata;
    wire        pc_frame_start_pulse, pc_frame_done_pulse, pc_frame_bad_pulse;
    wire        pc_w0_frame_enable;
    wire pc_slot_ready, pc_packet0_pending;
    wire        pc_ready_sticky;
    wire [31:0] pc_frame_count, pc_packet_count, pc_pixel_count;
    wire [31:0] pc_error_count, pc_header_reject_count, pc_active_frame_id;
    wire [31:0] pc_raw_byte_count, pc_raw_frame_count, pc_sfd_count;
    wire [31:0] pc_raw_error_count, pc_magic_count;
    wire [31:0] pc_fcs_good_count, pc_fcs_bad_count, pc_fcs_malformed_count;
    reg  [31:0] pc_w0_hash_rx, pc_w0_last_hash_rx;
    reg  [31:0] video_w0_hash, video_w0_last_hash;
    wire [31:0] pc_rx_clock_count;
    wire        diag_w0_done, diag_w0_flush, diag_w0_full;
    wire [7:0]  diag_w0_bufn;
    wire        video_wclk;
    wire        video_w0_tuser, video_w0_tvalid, video_w0_tlast;
    wire [31:0] video_w0_tdata;
    wire        pc_uart_tx;
    reg  [31:0] phy_rx_clk_count;
    wire [31:0] eth_rx_clk_count;

    assign video_wclk      = pc_rx_clk;
    assign video_w0_tuser  = pc_w0_tuser && pc_w0_frame_enable;
    assign video_w0_tvalid = pc_w0_tvalid && pc_w0_frame_enable;
    assign video_w0_tdata  = pc_w0_tdata;
    assign video_w0_tlast  = pc_w0_tlast && pc_w0_frame_enable;

    ethernet_video_link #(
        .H_ACTIVE    (H_ACTIVE),
        .V_ACTIVE    (V_ACTIVE),
        .RX_TAP      (8'h40),
        .MAX_PAYLOAD (1400)
    ) u_ethernet_rx_video (
        .r0_pix_clk            (pix_clk),
        .r0_pix_rst_n          (pix_reset_n),
        .r0_tvalid             (r0_tvalid),
        .r0_tready             (r0_tready), // INPUT: HDMI remains its sole driver
        .r0_tuser              (r0_tuser),
        .r0_tlast              (r0_tlast),
        .r0_tdata              (r0_tdata),
        .r0_frame_sequence     (r0_frame_sequence),
        .r0_frame_sequence_valid(r0_frame_sequence_valid),
        .r0_tap_pixel_count    (r0_tap_pixel_count),
        .r0_tap_frame_count    (r0_tap_frame_count),
        .r0_tap_complete_count (r0_tap_complete_count),
        .r0_tap_drop_count     (r0_tap_drop_count),
        .r0_tap_overflow_count (r0_tap_overflow_count),
        .r0_tap_fifo_high_water(r0_tap_fifo_high_water),
        .mirror_packet_count  (r0_mirror_packet_count),
        .mirror_frame_count   (r0_mirror_frame_count),
        .mirror_drop_count    (r0_mirror_drop_count),
        .rst_n                 (rst_in),
        .ref_clk               (ref_clk),
        .phy0_rxc              (phy0_rxc),
        .phy0_rxctrl           (phy0_rxctrl),
        .phy0_rxd              (phy0_rxd),
        .phy0_txc              (phy0_txc),
        .phy0_txctrl           (phy0_txctrl),
        .phy0_txd              (phy0_txd),
        .phy0_mdc              (phy0_mdc),
        .phy0_mdio             (phy0_mdio),
        .pc_rx_clk             (pc_rx_clk),
        .recovered_rx_clk      (recovered_rx_clk),
        .recovered_rx_valid    (recovered_rx_valid),
        .recovered_rx_error    (recovered_rx_error),
        .recovered_rx_data     (recovered_rx_data),
        .recovered_pll_locked  (recovered_pll_locked),
        .recovered_packet_good (recovered_packet_good),
        .recovered_fcs_bad     (recovered_fcs_bad),
        .staged_fcs_bad(staged_fcs_bad),.staged_fcs_malformed(staged_fcs_malformed),
        .mac_filtered_packets(mac_filtered_packets),.mac_storage_drops(mac_storage_drops),
        .gated_fcs_bad(gated_fcs_bad),.gated_fcs_malformed(gated_fcs_malformed),
        .phy_init_done         (phy_init_done),
        .phy_found             (phy_found),
        .phy_status            (phy_status_ref),
        .phy_delays            (phy_delays_ref),
        .rx_filtered_packets   (rx_filtered_packets),
        .gmii_cdc_status       (gmii_cdc_status),
        .pc_rx_valid           (pc_rx_valid),
        .pc_rx_error           (pc_rx_error),
        .pc_rx_data            (pc_rx_data),
        .pc_rx_clock_count     (pc_rx_clock_count),
        .pc_fcs_good_count     (pc_fcs_good_count),
        .pc_fcs_bad_count      (pc_fcs_bad_count),
        .pc_fcs_malformed_count(pc_fcs_malformed_count),
        .pc_w0_tuser           (pc_w0_tuser),
        .pc_w0_tvalid          (pc_w0_tvalid),
        .pc_w0_tdata           (pc_w0_tdata),
        .pc_w0_tlast           (pc_w0_tlast),
        .pc_frame_start_pulse  (pc_frame_start_pulse),
        .pc_frame_done_pulse   (pc_frame_done_pulse),
        .pc_frame_bad_pulse    (pc_frame_bad_pulse),
        .pc_slot_ready(pc_slot_ready), .pc_packet0_pending(pc_packet0_pending),
        .pc_ready_sticky       (pc_ready_sticky),
        .pc_frame_count        (pc_frame_count),
        .pc_packet_count       (pc_packet_count),
        .pc_pixel_count        (pc_pixel_count),
        .pc_error_count        (pc_error_count),
        .pc_header_reject_count(pc_header_reject_count),
        .pc_active_frame_id    (pc_active_frame_id),
        .pc_raw_byte_count     (pc_raw_byte_count),
        .pc_raw_frame_count    (pc_raw_frame_count),
        .pc_sfd_count          (pc_sfd_count),
        .pc_raw_error_count    (pc_raw_error_count),
        .pc_magic_count        (pc_magic_count)
    );

    // A compact rolling content fingerprint. XOR alone can cancel over the
    // repeated color bars, so rotate and fold both the old hash and pixel.
    function [31:0] video_hash_mix;
        input [31:0] hash_in;
        input [31:0] pixel_in;
        reg [31:0] x;
        begin
            x = hash_in ^ pixel_in ^ 32'h9E3779B9;
            video_hash_mix = {x[26:0], x[31:27]} ^
                             {pixel_in[15:0], pixel_in[31:16]} ^
                             (x << 7) ^ (x >> 3);
        end
    endfunction

    // Hash the accepted PC pixel stream before the asynchronous W0 FIFO.
    // This is a compact transport reference for comparison with the last
    // complete frame observed on the R0/HDMI side. It is not a cryptographic
    // checksum; it is deliberately accompanied by frame/pixel counters.
    always @(posedge pc_rx_clk or negedge rst_in) begin
        if (!rst_in) begin
            pc_w0_hash_rx      <= 32'h811C9DC5;
            pc_w0_last_hash_rx <= 32'd0;
        end else if (pc_w0_tvalid) begin
            if (pc_w0_tuser)
                pc_w0_hash_rx <= video_hash_mix(32'h811C9DC5, pc_w0_tdata);
            else
                pc_w0_hash_rx <= video_hash_mix(pc_w0_hash_rx, pc_w0_tdata);
            if (pc_w0_tlast) begin
                if (pc_w0_tuser)
                    pc_w0_last_hash_rx <= video_hash_mix(32'h811C9DC5, pc_w0_tdata);
                else
                    pc_w0_last_hash_rx <= video_hash_mix(pc_w0_hash_rx, pc_w0_tdata);
            end
        end
    end

    // Hash only accepted W0 beats. In PC_ETH_MODE this is the exact stream
    // seen by WFIFO_VIDEO after the whole-frame admission gate.
    always @(posedge video_wclk or negedge rst_in) begin
        if (!rst_in) begin
            video_w0_hash      <= 32'h811C9DC5;
            video_w0_last_hash <= 32'd0;
        end else if (video_w0_tvalid) begin
            if (video_w0_tuser)
                video_w0_hash <= video_hash_mix(32'h811C9DC5, video_w0_tdata);
            else
                video_w0_hash <= video_hash_mix(video_w0_hash, video_w0_tdata);
            if (video_w0_tlast) begin
                if (video_w0_tuser)
                    video_w0_last_hash <= video_hash_mix(32'h811C9DC5, video_w0_tdata);
                else
                    video_w0_last_hash <= video_hash_mix(video_w0_hash, video_w0_tdata);
            end
        end
    end

    //------------------------------------------------------------------------
    // R0 -> HDMI readout, on the pixel clock.
    //------------------------------------------------------------------------
    wire        r0_en_pix;
    wire        r0_tready;
    wire        r0_tuser, r0_tvalid, r0_tlast, r0_vrst;
    wire [31:0] r0_tdata;
    wire [31:0] r0_frame_sequence;
    wire r0_frame_sequence_valid;
    wire [7:0]  r0_sync_cnt;

    // RX-only isolation: HDMI owns r0_tready and there is no accepted-R0
    // Ethernet tap or second reader in this project.
    // Clock-activity witness after the RX clock buffer. Use the buffered
    // recovered clock, not the pad: A134 explicitly instantiates its INBUF.
    // Activity alone does not prove link negotiation; use PHY status readback.
    always @(posedge recovered_rx_clk or negedge rst_in) begin
        if (!rst_in)
            phy_rx_clk_count <= 32'd0;
        else
            phy_rx_clk_count <= phy_rx_clk_count + 1'b1;
    end

    diag_snapshot_mailbox #(.WIDTH(32)) u_eth_rx_clk_mailbox (
        .src_clk  (recovered_rx_clk),
        .dst_clk  (ref_clk),
        .rst_n    (rst_in),
        .src_data (phy_rx_clk_count),
        .dst_data (eth_rx_clk_count),
        .updated  ()
    );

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
        .r0_en    (r0_en_pix),
        .vs_out   (vs_out),
        .hs_out   (hs_out),
        .de_out   (de_out),
        .r_out    (r_out),
        .g_out    (g_out),
        .b_out    (b_out)
    );

    // Accepted-R0 tap and TX are inside ethernet_video_link.

    // r0_en is generated in pix_clk, while RFIFO_VIDEO detects it in
    // core_clk.  Do not pass the one-pixel-clock pulse directly across the
    // domain: convert it to a toggle and recreate a one-core-clock pulse.
    reg r0_req_toggle_pix;
    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n)
            r0_req_toggle_pix <= 1'b0;
        else if (r0_en_pix)
            r0_req_toggle_pix <= ~r0_req_toggle_pix;
    end

    reg r0_req_sync1_core;
    reg r0_req_sync2_core;
    reg r0_req_sync2_core_d;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            r0_req_sync1_core   <= 1'b0;
            r0_req_sync2_core   <= 1'b0;
            r0_req_sync2_core_d <= 1'b0;
        end else begin
            r0_req_sync1_core   <= r0_req_toggle_pix;
            r0_req_sync2_core   <= r0_req_sync1_core;
            r0_req_sync2_core_d <= r0_req_sync2_core;
        end
    end
    wire r0_en_core = r0_req_sync2_core ^ r0_req_sync2_core_d;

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

    //------------------------------------------------------------------------
    // AXI4 write channel -- driven by the PC Ethernet RGB565 stream.
    //------------------------------------------------------------------------
    wire [AXI_ADDR_WIDTH-1:0]   axi_awaddr;
    wire [AXI_ID_WIDTH-1:0]     axi_awid;
    wire [7:0]                  axi_awlen;
    wire [2:0]                  axi_awsize;
    wire [1:0]                  axi_awburst;
    wire                        axi_awready;
    wire                        axi_awvalid;

    wire [AXI_DATA_WIDTH-1:0]   axi_wdata;
    wire [AXI_DATA_WIDTH/8-1:0] axi_wstrb;
    wire                        axi_wlast;
    wire                        axi_wvalid;
    wire                        axi_wready;

    wire                        axi_bready;
    wire [AXI_ID_WIDTH-1:0]     axi_bid;
    wire [1:0]                  axi_bresp;
    wire                        axi_bvalid;

    //------------------------------------------------------------------------
    // AXI4 read channel -- driven by the HDMI readout (step 3).
    // Parked idle for now.
    //------------------------------------------------------------------------
    wire [AXI_ADDR_WIDTH-1:0]   axi_araddr;
    wire [AXI_ID_WIDTH-1:0]     axi_arid;
    wire [7:0]                  axi_arlen;
    wire [2:0]                  axi_arsize;
    wire [1:0]                  axi_arburst;
    wire                        axi_arvalid;
    wire                        axi_arready;

    wire                        axi_rready;
    wire [AXI_DATA_WIDTH-1:0]   axi_rdata;
    wire                        axi_rvalid;
    wire                        axi_rlast;
    wire [AXI_ID_WIDTH-1:0]     axi_rid;
    wire [1:0]                  axi_rresp;

    // A053 end-to-end DDR/HDMI witnesses. WCOM counts completed W0 DDR
    // transfers; AXIW/AXIR count actual AXI handshakes; RPIX/RFRM count
    // pixels/frames delivered by R0 into the HDMI readout.
    reg [31:0] w0_commit_count_core;
    reg [31:0] axi_write_count_core;
    reg [31:0] axi_read_count_core;
    reg        diag_w0_done_d;
    // R0 follows the write-ring slot selected by the synchronized ring at the
    // W0 commit event.  The controller's diagnostic buffer output is retained
    // for UART observation; the ring value is the slot supplied to both DMA
    // sides.
    reg [7:0]  rd_bufn_committed_core;
    wire       w0_commit_pulse_core = diag_w0_done && !diag_w0_done_d;
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) begin
            w0_commit_count_core <= 32'd0;
            axi_write_count_core <= 32'd0;
            axi_read_count_core  <= 32'd0;
            diag_w0_done_d       <= 1'b0;
            rd_bufn_committed_core <= 8'd0;
        end else begin
            diag_w0_done_d <= diag_w0_done;
            // O_diag_w0_done is a completion level in this controller, not a
            // guaranteed one-cycle pulse. Count and toggle only its rising
            // edge; otherwise one frame can create many CDC toggle edges and
            // an even number of toggles can disappear before the RX clock sees
            // them.
            if (w0_commit_pulse_core) begin
                w0_commit_count_core <= w0_commit_count_core + 1'b1;
                // Keep the read slot aligned with the ring value used for W0.
                rd_bufn_committed_core <= diag_w0_bufn;
            end
            if (axi_wvalid && axi_wready)
                axi_write_count_core <= axi_write_count_core + 1'b1;
            if (axi_rvalid && axi_rready)
                axi_read_count_core <= axi_read_count_core + 1'b1;
        end
    end

    localparam integer R0_TOTAL_PIXELS = H_ACTIVE * V_ACTIVE;
    reg [31:0] r0_pixel_count_pix;
    reg [31:0] r0_frame_count_pix;
    reg [31:0] r0_frame_pixel_index;
    reg [31:0] r0_hash_pix;
    reg [31:0] r0_last_hash_pix;
    reg [31:0] hdmi_pixel_count_pix;
    reg [31:0] hdmi_frame_count_pix;
    reg [31:0] hdmi_frame_pixel_index;
    reg [31:0] hdmi_hash_pix;
    reg [31:0] hdmi_last_hash_pix;
    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n) begin
            r0_pixel_count_pix <= 32'd0;
            r0_frame_count_pix <= 32'd0;
            r0_frame_pixel_index <= 32'd0;
            r0_hash_pix        <= 32'h811C9DC5;
            r0_last_hash_pix   <= 32'd0;
        end else if (r0_tvalid && r0_tready) begin
            r0_pixel_count_pix <= r0_pixel_count_pix + 1'b1;
            if (r0_tuser || (r0_frame_pixel_index == 32'd0))
                r0_hash_pix <= video_hash_mix(32'h811C9DC5, r0_tdata);
            else
                r0_hash_pix <= video_hash_mix(r0_hash_pix, r0_tdata);
            if (r0_frame_pixel_index == R0_TOTAL_PIXELS - 1) begin
                r0_frame_count_pix <= r0_frame_count_pix + 1'b1;
                if (r0_tuser)
                    r0_last_hash_pix <= video_hash_mix(32'h811C9DC5, r0_tdata);
                else
                    r0_last_hash_pix <= video_hash_mix(r0_hash_pix, r0_tdata);
                r0_frame_pixel_index <= 32'd0;
            end else begin
                r0_frame_pixel_index <= r0_frame_pixel_index + 1'b1;
            end
        end
    end

    // Hash the actual registered parallel RGB values consumed by the HDMI
    // transmitter, not only the upstream R0 stream. Keep this in a separate
    // sequential process so every telemetry register has one driver.
    always @(posedge pix_clk or negedge pix_reset_n) begin
        if (!pix_reset_n) begin
            hdmi_pixel_count_pix   <= 32'd0;
            hdmi_frame_count_pix   <= 32'd0;
            hdmi_frame_pixel_index <= 32'd0;
            hdmi_hash_pix          <= 32'h811C9DC5;
            hdmi_last_hash_pix     <= 32'd0;
        end else if (de_out) begin
            hdmi_pixel_count_pix <= hdmi_pixel_count_pix + 1'b1;
            if (hdmi_frame_pixel_index == 32'd0)
                hdmi_hash_pix <= video_hash_mix(32'h811C9DC5, {8'd0,r_out,g_out,b_out});
            else
                hdmi_hash_pix <= video_hash_mix(hdmi_hash_pix, {8'd0,r_out,g_out,b_out});
            if (hdmi_frame_pixel_index == R0_TOTAL_PIXELS - 1) begin
                hdmi_frame_count_pix <= hdmi_frame_count_pix + 1'b1;
                if (hdmi_frame_pixel_index == 32'd0)
                    hdmi_last_hash_pix <= video_hash_mix(32'h811C9DC5, {8'd0,r_out,g_out,b_out});
                else
                    hdmi_last_hash_pix <= video_hash_mix(hdmi_hash_pix, {8'd0,r_out,g_out,b_out});
                hdmi_frame_pixel_index <= 32'd0;
            end else begin
                hdmi_frame_pixel_index <= hdmi_frame_pixel_index + 1'b1;
            end
        end
    end

    assign led[0] = tx_init_done;      // HDMI transmitter initialised
    assign led[1] = ddr_init_done;     // DDR controller finished training
    assign led[2] = ddr_error;         // training never completed
    assign led[3] = pll_lock;          // DDR IP PLL locked
    assign led[4] = ddrphy_cpd_lock;   // PHY clock-phase detection locked
    assign led[5] = hb;                // free-running heartbeat
    assign led[6] = r0_seen;           // sticky: R0 delivered at least one pixel
    assign led[7] = dbg_ddrphy_init_fail;  // PHY training did not converge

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
        .resetn            (rst_in),         // KEY0 and IP reset are both active low
        .core_clk          (core_clk),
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
        .axi_awaddr        (axi_awaddr),
        .axi_awid          (axi_awid),
        .axi_awlen         (axi_awlen),
        .axi_awsize        (axi_awsize),
        .axi_awburst       (axi_awburst),
        .axi_awready       (axi_awready),
        .axi_awvalid       (axi_awvalid),
        .axi_wdata         (axi_wdata),
        .axi_wstrb         (axi_wstrb),
        .axi_wlast         (axi_wlast),
        .axi_wvalid        (axi_wvalid),
        .axi_wready        (axi_wready),
        .axi_bready        (axi_bready),
        .axi_bid           (axi_bid),
        .axi_bresp         (axi_bresp),
        .axi_bvalid        (axi_bvalid),
        // read channel
        .axi_araddr        (axi_araddr),
        .axi_arid          (axi_arid),
        .axi_arlen         (axi_arlen),
        .axi_arsize        (axi_arsize),
        .axi_arburst       (axi_arburst),
        .axi_arvalid       (axi_arvalid),
        .axi_arready       (axi_arready),
        .axi_rready        (axi_rready),
        .axi_rdata         (axi_rdata),
        .axi_rvalid        (axi_rvalid),
        .axi_rlast         (axi_rlast),
        .axi_rid           (axi_rid),
        .axi_rresp         (axi_rresp),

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

    wire [N_BUFS-1:0] wr_ring;
    reg w0_commit_toggle_core;
    wire pc_w0_abort_toggle, pc_w0_abort_done_toggle;
    wire [31:0] pc_gate_debug;
    wire [31:0] w0_input_debug, w0_state_debug;
    reg [19:0] parser_seen_pixels, gate_seen_pixels;
    reg [31:0] parser_eof_pixels, gate_eof_pixels, parser_eof_errors;
    wire [19:0] parser_seen_next = pc_w0_tuser ? 20'd1 : parser_seen_pixels+1'b1;
    wire [19:0] gate_seen_next = video_w0_tuser ? 20'd1 : gate_seen_pixels+1'b1;
    always @(posedge video_wclk or negedge rst_in) begin
        if (!rst_in) begin
            parser_seen_pixels<=0; gate_seen_pixels<=0;
            parser_eof_pixels<=0; gate_eof_pixels<=0; parser_eof_errors<=0;
        end else begin
            if (pc_w0_tvalid) begin
                parser_seen_pixels<=parser_seen_next;
                if (pc_w0_tlast) begin
                    parser_eof_pixels<={12'd0,parser_seen_next};
                    if (parser_seen_next != H_ACTIVE*V_ACTIVE)
                        parser_eof_errors<=parser_eof_errors+1'b1;
                end
            end
            if (video_w0_tvalid) begin
                gate_seen_pixels<=gate_seen_next;
                if (video_w0_tlast) gate_eof_pixels<={12'd0,gate_seen_next};
            end
        end
    end
    always @(posedge core_clk or negedge core_clk_rst_n) begin
        if (!core_clk_rst_n) w0_commit_toggle_core<=0;
        else if (w0_commit_pulse_core)
            w0_commit_toggle_core<=~w0_commit_toggle_core;
    end

    pc_w0_admission #(.PREPARSER_FENCE(1)) u_pc_w0_admission (
        .clk(video_wclk), .rst_n(rst_in),
        .frame_start(pc_frame_start_pulse),
        .frame_bad(pc_frame_bad_pulse),
        .packet0_pending(pc_packet0_pending), .can_start_frame(pc_slot_ready),
        .fifo_overflow(diag_w0_full),
        .pixel_valid(pc_w0_tvalid),
        .pixel_last(pc_w0_tlast),
        .commit_toggle(w0_commit_toggle_core),
        .abort_done_toggle(pc_w0_abort_done_toggle),
        .frame_enable(pc_w0_frame_enable),
        .abort_toggle(pc_w0_abort_toggle),
        .write_ring(wr_ring), .debug_word(pc_gate_debug)
    );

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
    always @(*) begin
        case (wr_ring_s2)
            3'b001:  wr_bufn = 8'd0;
            3'b010:  wr_bufn = 8'd1;
            3'b100:  wr_bufn = 8'd2;
            default: wr_bufn = 8'd0;      // unreachable: one-hot ring
        endcase
    end

    // Read the last buffer whose complete W0 transfer has been observed.
    // The write ring still advances only on that same commit event, so the
    // next source frame cannot overwrite the buffer being displayed.
    wire [7:0] rd_bufn = rd_bufn_committed_core;

    //------------------------------------------------------------------------
    // The DMA / frame-buffer controller
    //------------------------------------------------------------------------
    DMA4DDR_ctrl_v1 #(
        .AXI_DATA_WIDTH   (AXI_DATA_WIDTH),
        .AXI_ADDR_WIDTH   (AXI_ADDR_WIDTH),
        .AXI_ID_WIDTH     (AXI_ID_WIDTH),

        .ENABLE_W0        (1),
        .W0_PACKET_MODE   (PC_ETH_MODE),
        .ENABLE_R0        (1),
        .ENABLE_W1        (0),
        .ENABLE_W2        (0),
        .ENABLE_W3        (0),
        .ENABLE_R1        (0),
        .R0_FRAME_DESCRIPTOR_ENABLE(1),
        .ENABLE_R2        (0),
        .ENABLE_R3        (0),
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
        // M_AXI_ACLK / M_AXI_ARESETn are NOT the controller's clock. No always
        // block in DMA4DDR_ctrl_v1.v uses them; they are kept for interface
        // symmetry only. The real clock is I_ui_clk -- every register on the
        // AXI/FDMA/video-FIFO path is `always @(posedge I_ui_clk)`, and every
        // sub-module (uiFDMA, WFIFO_VIDEO, RFIFO_VIDEO) is clocked from it.
        //
        // Leaving I_ui_clk/I_ui_rstn unconnected ties them to 0, which holds the
        // entire controller in permanent reset and unclocked: DDR still trains
        // and the LEDs still look plausible, but O_R0_tvalid never asserts and
        // the HDMI output is a permanent black screen. Synthesis sees it as
        // r_out/g_out/b_out stuck at constant 0.
        //
        // It is the IP's core_clk because that is the clock the M_AXI_* port
        // talks to the HMIC_S IP on.
        .I_ui_clk         (core_clk),
        .I_ui_rstn        (core_clk_rst_n),
        .sys_rst_n        (core_clk_rst_n),
        .O_diag_w0_done   (diag_w0_done),
        .O_diag_w0_flush  (diag_w0_flush),
        .O_diag_w0_full   (diag_w0_full),
        .O_diag_w0_input  (w0_input_debug),
        .O_diag_w0_state  (w0_state_debug),
        .O_diag_w0_bufn   (diag_w0_bufn),

        .M_AXI_ACLK       (core_clk),
        .M_AXI_ARESETn    (core_clk_rst_n),

        .M_AXI_AWID       (axi_awid),
        .M_AXI_AWADDR     (axi_awaddr),
        .M_AXI_AWLEN      (axi_awlen),
        .M_AXI_AWSIZE     (axi_awsize),
        .M_AXI_AWBURST    (axi_awburst),
        .M_AXI_AWLOCK     (),
        .M_AXI_AWCACHE    (),
        .M_AXI_AWPROT     (),
        .M_AXI_AWQOS      (),
        .M_AXI_AWVALID    (axi_awvalid),
        .M_AXI_AWREADY    (axi_awready),

        .M_AXI_WDATA      (axi_wdata),
        .M_AXI_WSTRB      (axi_wstrb),
        .M_AXI_WLAST      (axi_wlast),
        .M_AXI_WVALID     (axi_wvalid),
        .M_AXI_WREADY     (axi_wready),

        .M_AXI_BID        (axi_bid),
        .M_AXI_BRESP      (axi_bresp),
        .M_AXI_BVALID     (axi_bvalid),
        .M_AXI_BREADY     (axi_bready),

        .M_AXI_ARID       (axi_arid),
        .M_AXI_ARADDR     (axi_araddr),
        .M_AXI_ARLEN      (axi_arlen),
        .M_AXI_ARSIZE     (axi_arsize),
        .M_AXI_ARBURST    (axi_arburst),
        .M_AXI_ARLOCK     (),
        .M_AXI_ARCACHE    (),
        .M_AXI_ARPROT     (),
        .M_AXI_ARQOS      (),
        .M_AXI_ARVALID    (axi_arvalid),
        .M_AXI_ARREADY    (axi_arready),

        .M_AXI_RID        (axi_rid),
        .M_AXI_RDATA      (axi_rdata),
        .M_AXI_RRESP      (axi_rresp),
        .M_AXI_RLAST      (axi_rlast),
        .M_AXI_RVALID     (axi_rvalid),
        .M_AXI_RREADY     (axi_rready),

        // ---- W0 pixel stream (PC Ethernet RX) ----------------
        // wclk is the selected source clock, not core_clk: the async FIFO
        // inside the controller crosses into the DDR domain.
        .I_W0_en          (1'b1),
        .I_W0_wclk        (video_wclk),
        .I_W0_tuser       (video_w0_tuser),
        .I_W0_tvalid      (video_w0_tvalid),
        .I_W0_tdata       (video_w0_tdata),
        .I_W0_tlast       (video_w0_tlast),
        .I_W0_abort_toggle(pc_w0_abort_toggle),
        .O_W0_abort_done_toggle(pc_w0_abort_done_toggle),
        .O_W0_tready      (w0_tready),
        .O_W0_sync_cnt    (w0_sync_cnt),
        .I_W0_buf         (wr_bufn),

        // ---- R0 pixel stream (to the HDMI readout) ----------------------
        .I_R0_en          (r0_en_core),
        .I_R0_rclk        (pix_clk),
        .I_R0_tready      (r0_tready),
        .O_R0_tuser       (r0_tuser),
        .O_R0_tvalid      (r0_tvalid),
        .O_R0_tdata       (r0_tdata),
        .O_R0_frame_sequence(r0_frame_sequence),
        .O_R0_frame_sequence_valid(r0_frame_sequence_valid),
        .O_R0_vrst        (r0_vrst),
        .O_R0_tlast       (r0_tlast),
        .O_R0_sync_cnt    (r0_sync_cnt),
        .I_R0_buf         (rd_bufn)
    );

    // R0 accepted-stream TX packetizer; no extra DDR reader are present; MDIO management is RX-only.

    //------------------------------------------------------------------------
    // Init watchdog: raise ddr_error if the controller never finishes training.
    // A silent DDR failure is otherwise indistinguishable from a dead datapath
    // on the bench.
    //------------------------------------------------------------------------
    reg [31:0] wdog_cnt = 32'd0;
    reg        init_failed = 1'b0;

    always @(posedge sys_clk) begin
        if (!rst_in) begin
            wdog_cnt    <= 32'd0;
            init_failed <= 1'b0;
        end else if (!ddr_init_done && !init_failed) begin
            if (wdog_cnt >= INIT_WDOG_CYCLES[31:0])
                init_failed <= 1'b1;
            else
                wdog_cnt <= wdog_cnt + 32'd1;
        end
    end

    assign ddr_error = init_failed;

    // Camera/DVP diagnostics are absent in the Ethernet-only build.
    // Snapshot the RX-domain counters into sys_clk for the A053 UART. These
    // mailboxes are telemetry only; they never gate the video path.
    wire [31:0] pc_frame_count_sys;
    wire [31:0] pc_packet_count_sys;
    wire [31:0] pc_pixel_count_sys;
    wire [31:0] pc_error_count_sys;
    wire [31:0] pc_header_reject_count_sys;
    wire [31:0] pc_rx_clock_count_sys;
    wire [31:0] pc_ready_sys;
    wire [31:0] pc_raw_byte_count_sys;
    wire [31:0] pc_raw_frame_count_sys;
    wire [31:0] pc_sfd_count_sys;
    wire [31:0] pc_raw_error_count_sys;
    wire [31:0] pc_magic_count_sys;
    wire [31:0] pc_fcs_good_count_sys;
    wire [31:0] pc_fcs_bad_count_sys;
    wire [31:0] pc_fcs_malformed_count_sys;
    wire [31:0] pc_w0_last_hash_sys;
    wire [31:0] video_w0_last_hash_sys;
    wire [31:0] w0_commit_count_sys;
    wire [31:0] axi_write_count_sys;
    wire [31:0] axi_read_count_sys;
    wire [31:0] r0_pixel_count_sys;
    wire [31:0] r0_frame_count_sys;
    wire [31:0] r0_last_hash_sys;
    wire [31:0] hdmi_pixel_count_sys;
    wire [31:0] hdmi_frame_count_sys;
    wire [31:0] hdmi_last_hash_sys;
    reg  [31:0] pc_frame_count_sys_d;

    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_frame_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_frame_count), .dst_data(pc_frame_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_packet_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_packet_count), .dst_data(pc_packet_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_pixel_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_pixel_count), .dst_data(pc_pixel_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_error_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_error_count), .dst_data(pc_error_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_header_reject_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_header_reject_count), .dst_data(pc_header_reject_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_rx_clock_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_rx_clock_count), .dst_data(pc_rx_clock_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_ready_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data({31'd0, pc_ready_sticky}), .dst_data(pc_ready_sys), .updated()
    );

    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_raw_byte_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_raw_byte_count), .dst_data(pc_raw_byte_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_raw_frame_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_raw_frame_count), .dst_data(pc_raw_frame_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_sfd_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_sfd_count), .dst_data(pc_sfd_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_raw_error_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_raw_error_count), .dst_data(pc_raw_error_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_magic_count_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_magic_count), .dst_data(pc_magic_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_fcs_good_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_fcs_good_count), .dst_data(pc_fcs_good_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_fcs_bad_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_fcs_bad_count), .dst_data(pc_fcs_bad_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_fcs_malformed_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_fcs_malformed_count), .dst_data(pc_fcs_malformed_count_sys), .updated()
    );

    diag_snapshot_mailbox #(.WIDTH(32)) u_pc_w0_last_hash_mailbox (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(pc_w0_last_hash_rx), .dst_data(pc_w0_last_hash_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_video_w0_last_hash_mailbox (
        .src_clk(video_wclk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(video_w0_last_hash), .dst_data(video_w0_last_hash_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_w0_commit_count_mailbox (
        .src_clk(core_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(w0_commit_count_core), .dst_data(w0_commit_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_axi_write_count_mailbox (
        .src_clk(core_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(axi_write_count_core), .dst_data(axi_write_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_axi_read_count_mailbox (
        .src_clk(core_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(axi_read_count_core), .dst_data(axi_read_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_r0_pixel_count_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(r0_pixel_count_pix), .dst_data(r0_pixel_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_r0_frame_count_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(r0_frame_count_pix), .dst_data(r0_frame_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_r0_last_hash_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(r0_last_hash_pix), .dst_data(r0_last_hash_sys), .updated()
    );

    diag_snapshot_mailbox #(.WIDTH(32)) u_hdmi_pixel_count_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(hdmi_pixel_count_pix), .dst_data(hdmi_pixel_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_hdmi_frame_count_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(hdmi_frame_count_pix), .dst_data(hdmi_frame_count_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_hdmi_last_hash_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(hdmi_last_hash_pix), .dst_data(hdmi_last_hash_sys), .updated()
    );

    // Counters are observed, not control signals. Six pixel-domain and
    // three TX-domain fields travel in their own snapshot mailboxes.
    diag_snapshot_mailbox #(.WIDTH(192)) u_r0_tap_probe_mailbox (
        .src_clk(pix_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data({r0_tap_pixel_count,r0_tap_frame_count,r0_tap_complete_count,
                   r0_tap_drop_count,r0_tap_overflow_count,r0_tap_fifo_high_water}),
        .dst_data(r0_tap_probe_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(96)) u_r0_tx_probe_mailbox (
        .src_clk(ref_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data({r0_mirror_packet_count,r0_mirror_frame_count,r0_mirror_drop_count}),
        .dst_data(r0_tx_probe_sys), .updated()
    );

    always @(posedge sys_clk or negedge rst_in) begin
        if (!rst_in)
            pc_frame_count_sys_d <= 32'd0;
        else
            pc_frame_count_sys_d <= pc_frame_count_sys;
    end

    wire [191:0] rx_probe_sys;
    wire [31:0] core_probe_sys;
    wire [31:0] staged_fcs_bad, staged_fcs_malformed;
    wire [31:0] mac_filtered_packets,mac_storage_drops,gated_fcs_bad,gated_fcs_malformed;
    wire [127:0] mac_filter_sys;
    wire [63:0] staged_fcs_sys;
    wire [31:0] recovered_fcs_bad_sys, gmii_cdc_status_sys;
    wire [31:0] phy_status_sys, phy_delays_sys;
    wire [63:0] checked_cdc_probe_sys;
    (* ASYNC_REG="TRUE" *) reg [1:0] rx_lock_sync_sys;
    reg rx_lock_was_set_sys;
    reg [30:0] rx_lock_losses_sys;
    always @(posedge sys_clk or negedge rst_in) begin
        if(!rst_in) begin rx_lock_sync_sys<=0;rx_lock_was_set_sys<=0;rx_lock_losses_sys<=0;end
        else begin
            rx_lock_sync_sys<={rx_lock_sync_sys[0],recovered_pll_locked};
            rx_lock_was_set_sys<=rx_lock_sync_sys[1];
            if(rx_lock_was_set_sys && !rx_lock_sync_sys[1])rx_lock_losses_sys<=rx_lock_losses_sys+1'b1;
        end
    end
    assign gmii_cdc_status_sys = checked_cdc_probe_sys[31:0];
    diag_snapshot_mailbox #(.WIDTH(32)) u_phy_status_mailbox (
        .src_clk(ref_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(phy_status_ref), .dst_data(phy_status_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_phy_delays_mailbox (
        .src_clk(ref_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(phy_delays_ref), .dst_data(phy_delays_sys), .updated()
    );

    diag_snapshot_mailbox #(.WIDTH(128)) u_mac_filter_probe (
        .src_clk(pc_rx_clk),.dst_clk(sys_clk),.rst_n(rst_in),
        .src_data({mac_filtered_packets,mac_storage_drops,gated_fcs_bad,gated_fcs_malformed}),
        .dst_data(mac_filter_sys),.updated()
    );
    diag_snapshot_mailbox #(.WIDTH(64)) u_staged_fcs_probe (
        .src_clk(recovered_rx_clk),.dst_clk(sys_clk),.rst_n(rst_in),
        .src_data({staged_fcs_bad,staged_fcs_malformed}),.dst_data(staged_fcs_sys),.updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_recovered_bad_probe (
        .src_clk(recovered_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(recovered_fcs_bad), .dst_data(recovered_fcs_bad_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(64)) u_cdc_status_probe (
        .src_clk(pc_rx_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data({rx_filtered_packets,gmii_cdc_status}), .dst_data(checked_cdc_probe_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(192)) u_w0_rx_probe (
        .src_clk(video_wclk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data({pc_gate_debug,parser_eof_pixels,gate_eof_pixels,w0_input_debug,
                   parser_eof_errors,pc_pixel_count}), .dst_data(rx_probe_sys), .updated()
    );
    diag_snapshot_mailbox #(.WIDTH(32)) u_w0_core_probe (
        .src_clk(core_clk), .dst_clk(sys_clk), .rst_n(rst_in),
        .src_data(w0_state_debug), .dst_data(core_probe_sys), .updated()
    );
    pc_video_bringup_uart #(.CLK_HZ(27_000_000), .BAUD(115_200), .FW_ID(FW_ID))
    u_pc_video_bringup_uart (
        .clk            (sys_clk),
        .rst_n          (rst_in),
        .ddr_done       (ddr_init_done),
        .pll_done       (pll_locked),
        .hdmi_done      (tx_init_done),
        .pc_ready       (pc_ready_sys[0]),
        .pc_frame_done  (pc_frame_count_sys != pc_frame_count_sys_d),
        .phy_rx_seen    (|pc_rx_clock_count_sys),
        .frame_count    (pc_frame_count_sys),
        .packet_count   (pc_packet_count_sys),
        .pixel_count    (pc_pixel_count_sys),
        .error_count    (pc_error_count_sys),
        .header_reject_count(pc_header_reject_count_sys),
        .raw_byte_count (pc_raw_byte_count_sys),
        .raw_frame_count(pc_raw_frame_count_sys),
        .sfd_count      (pc_sfd_count_sys),
        .raw_error_count(pc_raw_error_count_sys),
        .magic_count    (pc_magic_count_sys),
        .w0_commit_count(w0_commit_count_sys),
        .axi_write_count(axi_write_count_sys),
        .axi_read_count (axi_read_count_sys),
        .r0_pixel_count (r0_pixel_count_sys),
        .r0_frame_count (r0_frame_count_sys),
        .w0_last_hash   (video_w0_last_hash_sys),
        .r0_last_hash   (r0_last_hash_sys),
        .hdmi_pixel_count(hdmi_pixel_count_sys),
        .hdmi_frame_count(hdmi_frame_count_sys),
        .hdmi_last_hash (hdmi_last_hash_sys),
        .rx_clock_count (pc_rx_clock_count_sys),
        .r0_tap_pixel_count (r0_tap_probe_sys[191:160]),
        .r0_tap_frame_count (r0_tap_probe_sys[159:128]),
        .r0_tap_complete_count (r0_tap_probe_sys[127:96]),
        .r0_tap_drop_count (r0_tap_probe_sys[95:64]),
        .r0_tap_overflow_count (r0_tap_probe_sys[63:32]),
        .r0_tap_fifo_high_water (r0_tap_probe_sys[31:0]),
        .mirror_packet_count (r0_tx_probe_sys[95:64]),
        .mirror_frame_count (r0_tx_probe_sys[63:32]),
        .mirror_drop_count (r0_tx_probe_sys[31:0]),
        .fcs_good_count (pc_fcs_good_count_sys),
        .fcs_bad_count (pc_fcs_bad_count_sys),
        .fcs_malformed_count (pc_fcs_malformed_count_sys),
        .gate_debug     (rx_probe_sys[191:160]),
        .parser_eof_pixels(rx_probe_sys[159:128]),
        .gate_eof_pixels(rx_probe_sys[127:96]),
        .w0_input_debug(rx_probe_sys[95:64]),
        .parser_eof_errors(rx_probe_sys[63:32]),
        .w0_state_debug(core_probe_sys),
        .recovered_fcs_bad(recovered_fcs_bad_sys),
        .gmii_cdc_status(gmii_cdc_status_sys),
        .rx_filtered_packets(checked_cdc_probe_sys[63:32]),
        .rx_pll_status({rx_lock_losses_sys,rx_lock_sync_sys[1]}),
        .rx_tap_status(32'd0),
        .mirror_control_status(32'd0),
        .staged_fcs_bad(staged_fcs_sys[63:32]),.staged_fcs_malformed(staged_fcs_sys[31:0]),
        .mac_filtered_packets(mac_filter_sys[127:96]),.mac_storage_drops(mac_filter_sys[95:64]),
        .gated_fcs_bad(mac_filter_sys[63:32]),.gated_fcs_malformed(mac_filter_sys[31:0]),
        .phy_status(phy_status_sys),
        .phy_delays(phy_delays_sys),
        .uart_tx        (pc_uart_tx)
    );

    assign uart_tx = pc_uart_tx;

endmodule




