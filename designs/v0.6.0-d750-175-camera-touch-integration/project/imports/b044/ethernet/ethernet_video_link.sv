//------------------------------------------------------------------------------
// ethernet_video_link.sv
// Receive-only Ethernet video island for PGL200Pro.
//
// This wrapper is deliberately the only module that knows the RGMII RX -> GMII
// -> checked CDC -> UDP/RGB565 parser chain. PHY TX is driven at idle only;
// RX, PHY management and accepted-R0 TX are in this aggregate.
// The fixed 0x40 input-delay point follows the exercised A217 RX topology.
// PORT mode is used with constant inputs: there is no run-time UART scan or
// tap update while packets are being received.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module ethernet_video_link #(
    parameter integer H_ACTIVE = 1280,
    parameter integer V_ACTIVE = 720,
    parameter [7:0] RX_TAP = 8'h40,
    parameter integer MAX_PAYLOAD = 1400,
    parameter integer R0_FIFO_ADDR_WIDTH = 19,
    // The R0 Ethernet mirror is a diagnostic return channel.  Integration
    // builds may disable it to remove the async frame FIFO and RGMII TX
    // packetizer from the timing-critical RX/video candidate.
    parameter integer ENABLE_R0_RETURN = 1,
    parameter integer R0_TX_IFG_CYCLES = 500,
    // The recovered RGMII clock can deliver a complete 720p frame in a
    // short Ethernet burst.  The old 4-KB CDC FIFO overflowed before the
    // 125-MHz parser could drain a 30-fps burst.  Keep the whole-packet
    // decision FIFO separate, but give the byte FIFO enough elastic storage
    // for the burst.  This is on-chip CDC buffering; it is not a DDR channel.
    parameter integer CDC_ADDR_WIDTH = 16,
    parameter integer CDC_META_ADDR_WIDTH = 8
)(
    input  wire        r0_pix_clk, r0_pix_rst_n,
    input  wire        r0_tvalid, r0_tready, r0_tuser, r0_tlast,
    input  wire [31:0] r0_tdata, r0_frame_sequence,
    input  wire        r0_frame_sequence_valid,
    output wire [31:0] r0_tap_pixel_count, r0_tap_frame_count, r0_tap_complete_count,
    output wire [31:0] r0_tap_drop_count, r0_tap_overflow_count, r0_tap_fifo_high_water,
    output wire [31:0] mirror_packet_count, mirror_frame_count, mirror_drop_count,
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

    output wire        pc_rx_clk,
    output wire        recovered_rx_clk,
    output wire        recovered_rx_valid,
    output wire        recovered_rx_error,
    output wire [7:0]  recovered_rx_data,
    output wire        recovered_pll_locked,
    output wire        recovered_packet_good,
    output wire [31:0] recovered_fcs_bad,
    output wire [31:0] staged_fcs_bad, staged_fcs_malformed,
    output wire [31:0] mac_filtered_packets, mac_storage_drops,
    output wire [31:0] gated_fcs_bad, gated_fcs_malformed,
    output wire        phy_init_done,
    output wire        phy_found,
    output wire [31:0] phy_status,
    output wire [31:0] phy_delays,
    output wire [31:0] rx_filtered_packets,
    output wire [31:0] gmii_cdc_status,

    output wire        pc_rx_valid,
    output wire        pc_rx_error,
    output wire [7:0]  pc_rx_data,
    output wire [31:0] pc_rx_clock_count,
    output wire [31:0] pc_fcs_good_count,
    output wire [31:0] pc_fcs_bad_count,
    output wire [31:0] pc_fcs_malformed_count,

    output wire        pc_w0_tuser,
    output wire        pc_w0_tvalid,
    output wire [31:0] pc_w0_tdata,
    output wire        pc_w0_tlast,
    output wire        pc_frame_start_pulse,
    output wire        pc_frame_done_pulse,
    output wire        pc_frame_bad_pulse,
    input wire pc_slot_ready,
    output wire pc_packet0_pending,
    output wire        pc_ready_sticky,
    output wire [31:0] pc_frame_count,
    output wire [31:0] pc_packet_count,
    output wire [31:0] pc_pixel_count,
    output wire [31:0] pc_error_count,
    output wire [31:0] pc_header_reject_count,
    output wire [31:0] pc_active_frame_id,
    output wire [31:0] pc_raw_byte_count,
    output wire [31:0] pc_raw_frame_count,
    output wire [31:0] pc_sfd_count,
    output wire [31:0] pc_raw_error_count,
    output wire [31:0] pc_magic_count
);

    assign pc_rx_clk = ref_clk;

    // One PHY-management owner: the RX island below. The return serializer
    // takes its ready status and never drives MDIO or a DDR request.
    generate
    if (ENABLE_R0_RETURN != 0) begin : g_r0_return
    ethernet_r0_return #(.H_ACTIVE(H_ACTIVE),.V_ACTIVE(V_ACTIVE),
        .FIFO_ADDR_WIDTH(R0_FIFO_ADDR_WIDTH),.MAX_PAYLOAD_BYTES(MAX_PAYLOAD),
        .TX_IFG_CYCLES(R0_TX_IFG_CYCLES)) u_r0_return (
        .pix_clk(r0_pix_clk), .pix_rst_n(r0_pix_rst_n),
        .tx_clk(ref_clk), .tx_rst_n(rst_n),
        .phy_ready(phy_init_done && phy_found && phy_status[2]),
        .r0_tvalid(r0_tvalid), .r0_tready(r0_tready), .r0_tuser(r0_tuser),
        .r0_tlast(r0_tlast), .r0_tdata(r0_tdata),
        .r0_frame_sequence(r0_frame_sequence),
        .r0_frame_sequence_valid(r0_frame_sequence_valid),
        .phy_txc(phy0_txc),.phy_txctrl(phy0_txctrl),.phy_txd(phy0_txd),
        .accepted_pixel_count(r0_tap_pixel_count),.accepted_frame_count(r0_tap_frame_count),
        .selected_complete_count(r0_tap_complete_count),.dropped_frame_count(r0_tap_drop_count),
        .overflow_count(r0_tap_overflow_count),.fifo_high_water(r0_tap_fifo_high_water),
        .packet_count(mirror_packet_count),.frame_count(mirror_frame_count),.drop_count(mirror_drop_count)
    );
    end else begin : g_r0_return_disabled
        assign phy0_txc = 1'b0;
        assign phy0_txctrl = 1'b0;
        assign phy0_txd = 4'b0;
        assign r0_tap_pixel_count = 32'b0;
        assign r0_tap_frame_count = 32'b0;
        assign r0_tap_complete_count = 32'b0;
        assign r0_tap_drop_count = 32'b0;
        assign r0_tap_overflow_count = 32'b0;
        assign r0_tap_fifo_high_water = 32'b0;
        assign mirror_packet_count = 32'b0;
        assign mirror_frame_count = 32'b0;
        assign mirror_drop_count = 32'b0;
    end
    endgenerate

    // Capture the RGMII data/control with the raw PHY RXC edge, while the
    // B008 removes the RX PLL entirely. The regional fabric clock and the IO
    // capture clock both derive from the raw PHY RXC. This is a deliberate
    // coherent-clock isolation experiment; RXPL is a constant compatibility
    // status in this mode, not a PLL health measurement.
    pgl_rgmii_rx #(
        .USE_REGIONAL_CLK(0),
        .USE_IO_CAPTURE_CLK(1),
        .USE_RAW_IO_CAPTURE_CLK(1),
        .BYPASS_INPUT_DELAY(0),
        .USE_RX_CLOCK_DELAY(0),
        .USE_RX_PLL(0),
        .USE_FEEDBACK_PLL(0),
        .DELAY_STEP_SEL("PORT"),
        .RX_CLOCK_DELAY_TAPS(8'h1C),
        // PDS analyzes the legal PORT primitive topology. The fixed 0x40
        // operating point is driven below through constant wrapper ports.
        .DELAY_STEP(8'h00),
        .DELAY_STEP_CTRL(8'h00),
        .DELAY_STEP_D0(8'h00),
        .DELAY_STEP_D1(8'h00),
        .DELAY_STEP_D2(8'h00),
        .DELAY_STEP_D3(8'h00)
    ) u_pc_rgmii_rx (
        .rst_n       (rst_n),
        .rgmii_rxc   (phy0_rxc),
        .rgmii_rxctrl(phy0_rxctrl),
        .rgmii_rxd   (phy0_rxd),
        .delay_step_ctrl_runtime(RX_TAP),
        .delay_step_d0_runtime  (RX_TAP),
        .delay_step_d1_runtime  (RX_TAP),
        .delay_step_d2_runtime  (RX_TAP),
        .delay_step_d3_runtime  (RX_TAP),
        .rx_clk      (recovered_rx_clk),
        .rx_pll_locked(recovered_pll_locked),
        .rx_valid    (recovered_rx_valid),
        .rx_error    (recovered_rx_error),
        .rx_data     (recovered_rx_data)
    );

    // PHY management is deliberately kept inside the Ethernet island. It
    // configures RX-ID after every FPGA/PHY reset and provides readback for
    // UART evidence; it has no TX packetizer or DDR connection.
    wire [15:0] phy_id1_unused, phy_id2_unused, phy_bmsr_unused;
    wire [15:0] phy_delay_tx_ref, phy_delay_rx_ref;
    rtl8211f_mdio_init #(
        .RX_DELAY_ENABLE(1),
        .STARTUP_WAIT_CYCLES(12_500_000),
        .POLL_PERIOD_CYCLES(12_500_000)
    ) u_rtl8211f_mdio_init (
        .clk          (ref_clk),
        .rst_n        (rst_n),
        .mdc          (phy0_mdc),
        .mdio         (phy0_mdio),
        .init_done    (phy_init_done),
        .phy_found    (phy_found),
        .phy_id1      (phy_id1_unused),
        .phy_id2      (phy_id2_unused),
        .phy_bmsr     (phy_bmsr_unused),
        .phy_delay_tx (phy_delay_tx_ref),
        .phy_delay_rx (phy_delay_rx_ref),
        .diag_status  (phy_status)
    );
    assign phy_delays = {phy_delay_tx_ref, phy_delay_rx_ref};

    // Only this byte FIFO crosses from recovered RGMII clock to the stable
    // 125-MHz reference clock. The UDP parser never sees the raw RX clock.
    // Packet bytes and {good,length} share a committed slot ownership ring.
    // Full/oversize packets are dropped atomically; no permanent quarantine.
    wire [7:0] staged_data;
    wire staged_valid, staged_error, staged_packet_good;
    gmii_rx_stage u_rx_shared_stage (
        .clk(recovered_rx_clk),.rst_n(rst_n),
        .data_in(recovered_rx_data),.valid_in(recovered_rx_valid),.error_in(recovered_rx_error),
        .data_out(staged_data),.valid_out(staged_valid),.error_out(staged_error)
    );
    gmii_fcs_monitor u_staged_fcs_monitor (
        .clk(recovered_rx_clk),.rst_n(rst_n),.data(staged_data),
        .valid(staged_valid),.error(staged_error),.good_count(),
        .bad_count(staged_fcs_bad),.malformed_count(staged_fcs_malformed),
        .packet_good(staged_packet_good)
    );
    gmii_packet_slot_cdc #(
        .SLOT_ADDR_WIDTH(5), .BYTE_ADDR_WIDTH(11)
    ) u_gmii_packet_cdc (
        .rst_n(rst_n), .rx_clk(recovered_rx_clk), .mac_clk(pc_rx_clk),
        .rx_data(staged_data), .rx_valid(staged_valid),
        .rx_error(staged_error), .rx_packet_good(staged_packet_good),
        .filtered_packets(rx_filtered_packets), .mac_data(pc_rx_data),
        .mac_valid(pc_rx_valid), .mac_error(pc_rx_error), .status(gmii_cdc_status)
    );

    gmii_fcs_monitor u_recovered_fcs_monitor (
        .clk(recovered_rx_clk), .rst_n(rst_n), .data(recovered_rx_data),
        .valid(recovered_rx_valid), .error(recovered_rx_error),
        .good_count(), .bad_count(recovered_fcs_bad), .malformed_count(),
        .packet_good(recovered_packet_good)
    );

    wire post_slot_packet_good;
    wire [7:0] parser_rx_data;
    wire parser_rx_valid,parser_rx_error;
    // Original monitor still observes unfiltered post-slot bytes and errors.
    gmii_fcs_monitor u_pc_gmii_fcs_monitor (
        .clk(pc_rx_clk), .rst_n(rst_n), .data(pc_rx_data),
        .valid(pc_rx_valid), .error(pc_rx_error),
        .good_count(pc_fcs_good_count), .bad_count(pc_fcs_bad_count),
        .malformed_count(pc_fcs_malformed_count),.packet_good(post_slot_packet_good)
    );

    gmii_mac_packet_filter #(.FRAME_ADMISSION_FENCE(1)) u_mac_packet_filter (
        .clk(pc_rx_clk),.rst_n(rst_n),.data_in(pc_rx_data),.valid_in(pc_rx_valid),.error_in(pc_rx_error),
        .packet_good(post_slot_packet_good),
        .frame_ready(pc_slot_ready), .packet0_pending(pc_packet0_pending),.data_out(parser_rx_data),.valid_out(parser_rx_valid),
        .error_out(parser_rx_error),.filtered_packets(mac_filtered_packets),
        .storage_drops(mac_storage_drops),.status()
    );
    gmii_fcs_monitor u_gated_fcs_monitor (
        .clk(pc_rx_clk),.rst_n(rst_n),.data(parser_rx_data),.valid(parser_rx_valid),.error(parser_rx_error),
        .good_count(),.bad_count(gated_fcs_bad),.malformed_count(gated_fcs_malformed),.packet_good()
    );
    pc_video_udp_rx #(
        .LOCAL_IP       (32'hA9FE5202),
        .BROADCAST_IP   (32'hA9FEFFFF),
        .LOCAL_UDP_PORT (16'd5000),
        .H_ACTIVE       (H_ACTIVE),
        .V_ACTIVE       (V_ACTIVE),
        .MAX_PAYLOAD    (MAX_PAYLOAD)
    ) u_pc_video_udp_rx (
        .clk              (pc_rx_clk),
        .rst_n            (rst_n),
        .rx_data          (parser_rx_data),
        .rx_valid         (parser_rx_valid),
        .rx_error         (parser_rx_error),
        .w0_tuser         (pc_w0_tuser),
        .w0_tvalid        (pc_w0_tvalid),
        .w0_tdata         (pc_w0_tdata),
        .w0_tlast         (pc_w0_tlast),
        .frame_start_pulse(pc_frame_start_pulse),
        .frame_done_pulse (pc_frame_done_pulse),
        .frame_bad_pulse  (pc_frame_bad_pulse),
        .ready_sticky     (pc_ready_sticky),
        .frame_count      (pc_frame_count),
        .packet_count     (pc_packet_count),
        .pixel_count      (pc_pixel_count),
        .error_count      (pc_error_count),
        .header_reject_count(pc_header_reject_count),
        .active_frame_id  (pc_active_frame_id),
        .raw_byte_count   (pc_raw_byte_count),
        .raw_frame_count  (pc_raw_frame_count),
        .sfd_count        (pc_sfd_count),
        .raw_error_count  (pc_raw_error_count),
        .magic_count      (pc_magic_count)
    );

    reg [31:0] pc_rx_clock_count_reg;
    assign pc_rx_clock_count = pc_rx_clock_count_reg;
    always @(posedge pc_rx_clk or negedge rst_n) begin
        if (!rst_n)
            pc_rx_clock_count_reg <= 32'd0;
        else
            pc_rx_clock_count_reg <= pc_rx_clock_count_reg + 1'b1;
    end

endmodule

