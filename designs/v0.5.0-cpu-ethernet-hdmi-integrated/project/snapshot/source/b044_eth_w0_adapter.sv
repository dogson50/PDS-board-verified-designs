// B044 Ethernet video island adapter for the C09 shared-DMA top.
//
// The adapter keeps all RGMII/UDP/CDC logic in the frozen B044 island and
// exposes the same AXI-stream shaped W0/R0 endpoints used by C09's
// DMA4DDR_ctrl_v1.  R0 remains owned by the HDMI readout; the optional TX
// mirror observes accepted R0 beats and never arbitrates DDR.
`timescale 1ns / 1ps

module b044_eth_w0_adapter #(
    parameter integer H_ACTIVE = 1280,
    parameter integer V_ACTIVE = 720,
    parameter [7:0] RX_TAP = 8'h40,
    parameter integer MAX_PAYLOAD = 1400
) (
    input  wire        pix_clk,
    input  wire        pix_rst_n,
    input  wire        rst_n,
    input  wire        ref_clk,
    input  wire        phy0_rxc,
    input  wire        phy0_rxctrl,
    input  wire [3:0]  phy0_rxd,
    output wire        phy0_txc,
    output wire        phy0_txctrl,
    output wire [3:0]  phy0_txd,
    output wire        phy0_mdc,
    inout  wire        phy0_mdio,

    // W0: accepted PC Ethernet RGB565 pixels, in the C09 DMA framing.
    output wire        w0_tuser,
    output wire        w0_tvalid,
    output wire [31:0] w0_tdata,
    output wire        w0_tlast,
    output wire        packet0_pending,
    input  wire        w0_frame_ready,

    // R0 observation for the B044 PC return path.  C09 remains the only
    // consumer of R0 and therefore remains the only DDR read owner.
    input  wire        r0_tuser,
    input  wire        r0_tvalid,
    input  wire [31:0] r0_tdata,
    input  wire        r0_tlast,
    input  wire        r0_tready,
    input  wire [31:0] r0_frame_sequence,
    input  wire        r0_frame_sequence_valid,

    output wire [31:0] frame_count,
    output wire [31:0] packet_count,
    output wire [31:0] pixel_count,
    output wire [31:0] error_count,
    output wire [31:0] fcs_bad_count,
    output wire [31:0] fcs_malformed_count,
    output wire        frame_start,
    output wire        frame_done,
    output wire        frame_bad
);
    wire pc_rx_clk;
    wire recovered_rx_clk, recovered_rx_valid, recovered_rx_error;
    wire [7:0] recovered_rx_data;
    wire recovered_pll_locked, recovered_packet_good;
    wire [31:0] recovered_fcs_bad;
    wire [31:0] staged_fcs_bad, staged_fcs_malformed;
    wire [31:0] mac_filtered_packets, mac_storage_drops;
    wire [31:0] gated_fcs_bad, gated_fcs_malformed;
    wire phy_init_done, phy_found;
    wire [31:0] phy_status, phy_delays, rx_filtered_packets, gmii_cdc_status;
    wire pc_rx_valid, pc_rx_error;
    wire [7:0] pc_rx_data;
    wire [31:0] pc_rx_clock_count, pc_fcs_good_count;
    wire [31:0] pc_fcs_bad_count, pc_fcs_malformed_count;
    wire pc_ready_sticky;
    wire [31:0] active_frame_id, raw_byte_count, raw_frame_count, sfd_count;
    wire [31:0] raw_error_count, magic_count;
    wire [31:0] r0_tap_pixel_count, r0_tap_frame_count, r0_tap_complete_count;
    wire [31:0] r0_tap_drop_count, r0_tap_overflow_count, r0_tap_fifo_high_water;
    wire [31:0] mirror_packet_count, mirror_frame_count, mirror_drop_count;

    ethernet_video_link #(
        .H_ACTIVE(H_ACTIVE), .V_ACTIVE(V_ACTIVE), .RX_TAP(RX_TAP),
        .MAX_PAYLOAD(MAX_PAYLOAD),
        // 4096 pixels, IEEE minimum IFG; full 720p60 two-frame
        // regression checks all pixels/FCS, measured high-water 182.
        .R0_FIFO_ADDR_WIDTH(12), .R0_TX_IFG_CYCLES(12)
    ) u_b044_link (
        .r0_pix_clk(pix_clk), .r0_pix_rst_n(pix_rst_n),
        .r0_tvalid(r0_tvalid), .r0_tready(r0_tready),
        .r0_tuser(r0_tuser), .r0_tlast(r0_tlast), .r0_tdata(r0_tdata),
        .r0_frame_sequence(r0_frame_sequence),
        .r0_frame_sequence_valid(r0_frame_sequence_valid),
        .r0_tap_pixel_count(r0_tap_pixel_count),
        .r0_tap_frame_count(r0_tap_frame_count),
        .r0_tap_complete_count(r0_tap_complete_count),
        .r0_tap_drop_count(r0_tap_drop_count),
        .r0_tap_overflow_count(r0_tap_overflow_count),
        .r0_tap_fifo_high_water(r0_tap_fifo_high_water),
        .mirror_packet_count(mirror_packet_count),
        .mirror_frame_count(mirror_frame_count), .mirror_drop_count(mirror_drop_count),
        .rst_n(rst_n), .ref_clk(ref_clk),
        .phy0_rxc(phy0_rxc), .phy0_rxctrl(phy0_rxctrl), .phy0_rxd(phy0_rxd),
        .phy0_txc(phy0_txc), .phy0_txctrl(phy0_txctrl), .phy0_txd(phy0_txd),
        .phy0_mdc(phy0_mdc), .phy0_mdio(phy0_mdio),
        .pc_rx_clk(pc_rx_clk), .recovered_rx_clk(recovered_rx_clk),
        .recovered_rx_valid(recovered_rx_valid), .recovered_rx_error(recovered_rx_error),
        .recovered_rx_data(recovered_rx_data),
        .recovered_pll_locked(recovered_pll_locked),
        .recovered_packet_good(recovered_packet_good), .recovered_fcs_bad(recovered_fcs_bad),
        .staged_fcs_bad(staged_fcs_bad), .staged_fcs_malformed(staged_fcs_malformed),
        .mac_filtered_packets(mac_filtered_packets), .mac_storage_drops(mac_storage_drops),
        .gated_fcs_bad(gated_fcs_bad), .gated_fcs_malformed(gated_fcs_malformed),
        .phy_init_done(phy_init_done), .phy_found(phy_found), .phy_status(phy_status),
        .phy_delays(phy_delays), .rx_filtered_packets(rx_filtered_packets),
        .gmii_cdc_status(gmii_cdc_status), .pc_rx_valid(pc_rx_valid),
        .pc_rx_error(pc_rx_error), .pc_rx_data(pc_rx_data),
        .pc_rx_clock_count(pc_rx_clock_count), .pc_fcs_good_count(pc_fcs_good_count),
        .pc_fcs_bad_count(pc_fcs_bad_count), .pc_fcs_malformed_count(pc_fcs_malformed_count),
        .pc_w0_tuser(w0_tuser), .pc_w0_tvalid(w0_tvalid), .pc_w0_tdata(w0_tdata),
        .pc_w0_tlast(w0_tlast), .pc_frame_start_pulse(frame_start),
        .pc_frame_done_pulse(frame_done), .pc_frame_bad_pulse(frame_bad),
        .pc_slot_ready(w0_frame_ready), .pc_packet0_pending(packet0_pending),
        .pc_ready_sticky(pc_ready_sticky), .pc_frame_count(frame_count),
        .pc_packet_count(packet_count), .pc_pixel_count(pixel_count),
        .pc_error_count(error_count), .pc_header_reject_count(),
        .pc_active_frame_id(active_frame_id), .pc_raw_byte_count(raw_byte_count),
        .pc_raw_frame_count(raw_frame_count), .pc_sfd_count(sfd_count),
        .pc_raw_error_count(raw_error_count), .pc_magic_count(magic_count)
    );
    assign fcs_bad_count = pc_fcs_bad_count;
    assign fcs_malformed_count = pc_fcs_malformed_count;
endmodule
