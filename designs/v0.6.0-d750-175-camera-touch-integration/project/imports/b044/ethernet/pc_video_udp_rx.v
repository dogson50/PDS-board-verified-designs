//------------------------------------------------------------------------------
// A049_RXERR_BYPASS: fixed-format IPv4/UDP RGB565 video receiver.
//
// Input is GMII-like: one byte per recovered 125 MHz clock, with rx_valid
// asserted for the complete Ethernet frame (including preamble/SFD).  The
// parser intentionally supports the exact packet emitted by
// tools/pc_video_sender.py:
//
//   Ethernet II, IPv4/IHL=5, UDP, payload:
//     "CAM0" + frame_id + packet_id + packet_count + width + height +
//     pixel_format(1) + reserved(1) + payload_len + RGB565 bytes
//
// RGB565 bytes are big-endian on the wire.  Accepted pixels are converted to
// the existing DMA format 00RRGGBB.  A missing/out-of-order packet suppresses
// the remainder of that frame; the next packet-0 tuser resets the write FIFO
// before the next complete frame is committed.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module pc_video_udp_rx #(
    parameter [31:0] LOCAL_IP       = 32'hC0A88902, // 192.168.137.2
    parameter [31:0] BROADCAST_IP   = 32'hC0A889FF, // 192.168.137.255
    parameter [15:0] LOCAL_UDP_PORT = 16'd5000,
    parameter integer H_ACTIVE      = 1280,
    parameter integer V_ACTIVE      = 720,
    parameter integer MAX_PAYLOAD   = 1400
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  rx_data,
    input  wire        rx_valid,
    input  wire        rx_error,

    output reg         w0_tuser,
    output reg         w0_tvalid,
    output reg [31:0]  w0_tdata,
    output reg         w0_tlast,

    output reg         frame_start_pulse,
    output reg         frame_done_pulse,
    output reg         frame_bad_pulse,
    output reg         ready_sticky,
    output reg [31:0]  frame_count,
    output reg [31:0]  packet_count,
    output reg [31:0]  pixel_count,
    output reg [31:0]  error_count,
    output reg [31:0]  header_reject_count,
    output reg [31:0]  active_frame_id,

    // Raw ingress evidence. These counters are deliberately independent of
    // packet acceptance so a bad RGMII timing tap cannot look like a quiet
    // Ethernet link.
    output reg [31:0]  raw_byte_count,
    output reg [31:0]  raw_frame_count,
    output reg [31:0]  sfd_count,
    output reg [31:0]  raw_error_count,
    output reg [31:0]  magic_count
);

    localparam integer TOTAL_PIXELS = H_ACTIVE * V_ACTIVE;

    reg        in_eth_frame;
    reg        sfd_seen;
    reg [3:0]  preamble_count;
    reg [15:0] l2_index;

    reg [15:0] eth_type;
    reg [7:0]  ip_version_ihl;
    reg [7:0]  ip_protocol;
    reg [31:0] dst_ip;
    reg [15:0] udp_dst_port;

    reg [31:0] magic_word;
    reg [31:0] header_frame_id;
    reg [15:0] header_packet_id;
    reg [15:0] header_packet_count;
    reg [15:0] header_width;
    reg [15:0] header_height;
    reg [7:0]  header_format;
    reg [15:0] header_payload_len;

    reg        packet_accept;
    reg        packet_last;
    reg        frame_active;
    reg        frame_bad;
    reg [15:0] expected_packet_id;
    reg [15:0] payload_index;
    reg [7:0]  pixel_hi;
    reg        have_pixel_hi;
    reg [31:0] frame_pixel_count;

    wire [15:0] current_payload_len = {header_payload_len[15:8], rx_data};
    wire        magic_is_cam0 = (magic_word == 32'h43414D30); // "CAM0"
    wire        packet_header_shape_ok =
        (eth_type == 16'h0800) &&
        (ip_version_ihl == 8'h45) &&
        (ip_protocol == 8'h11) &&
        (dst_ip == LOCAL_IP || dst_ip == BROADCAST_IP) &&
        (udp_dst_port == LOCAL_UDP_PORT) &&
        magic_is_cam0 &&
        (header_format == 8'h01) &&
        (header_width == H_ACTIVE) &&
        (header_height == V_ACTIVE) &&
        (header_packet_count != 16'd0) &&
        (current_payload_len != 16'd0) &&
        (current_payload_len <= MAX_PAYLOAD) &&
        (current_payload_len[0] == 1'b0);

    function [7:0] expand_r5;
        input [4:0] v;
        begin expand_r5 = {v, v[4:2]}; end
    endfunction
    function [7:0] expand_g6;
        input [5:0] v;
        begin expand_g6 = {v, v[5:4]}; end
    endfunction
    function [7:0] expand_b5;
        input [4:0] v;
        begin expand_b5 = {v, v[4:2]}; end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            in_eth_frame    <= 1'b0;
            sfd_seen        <= 1'b0;
            preamble_count  <= 4'd0;
            l2_index        <= 16'd0;
            eth_type        <= 16'd0;
            ip_version_ihl  <= 8'd0;
            ip_protocol     <= 8'd0;
            dst_ip          <= 32'd0;
            udp_dst_port    <= 16'd0;
            magic_word      <= 32'd0;
            header_frame_id <= 32'd0;
            header_packet_id <= 16'd0;
            header_packet_count <= 16'd0;
            header_width    <= 16'd0;
            header_height   <= 16'd0;
            header_format   <= 8'd0;
            header_payload_len <= 16'd0;
            packet_accept   <= 1'b0;
            packet_last     <= 1'b0;
            frame_active    <= 1'b0;
            frame_bad       <= 1'b0;
            expected_packet_id <= 16'd0;
            payload_index   <= 16'd0;
            pixel_hi        <= 8'd0;
            have_pixel_hi   <= 1'b0;
            frame_pixel_count <= 32'd0;
            w0_tuser        <= 1'b0;
            w0_tvalid       <= 1'b0;
            w0_tdata        <= 32'd0;
            w0_tlast        <= 1'b0;
            frame_start_pulse <= 1'b0;
            frame_done_pulse  <= 1'b0;
            frame_bad_pulse   <= 1'b0;
            ready_sticky    <= 1'b0;
            frame_count     <= 32'd0;
            packet_count    <= 32'd0;
            pixel_count        <= 32'd0;
            error_count        <= 32'd0;
            header_reject_count <= 32'd0;
            active_frame_id    <= 32'd0;
            raw_byte_count     <= 32'd0;
            raw_frame_count    <= 32'd0;
            sfd_count          <= 32'd0;
            raw_error_count    <= 32'd0;
            magic_count        <= 32'd0;
        end else begin
            // All AXIS/control pulses are one clock wide.
            w0_tuser          <= 1'b0;
            w0_tvalid         <= 1'b0;
            w0_tlast          <= 1'b0;
            frame_start_pulse <= 1'b0;
            frame_done_pulse  <= 1'b0;
            frame_bad_pulse   <= 1'b0;

            // Count the recovered GMII stream before any Ethernet/header
            // qualification. One valid cycle is one recovered byte.
            if (rx_valid) begin
                raw_byte_count <= raw_byte_count + 1'b1;
                if (rx_error)
                    raw_error_count <= raw_error_count + 1'b1;
            end

            if (!rx_valid) begin
                // Ethernet frame gap. Keep frame_active so packet order can
                // be checked across the UDP packets belonging to one image.
                in_eth_frame   <= 1'b0;
                sfd_seen       <= 1'b0;
                preamble_count <= 4'd0;
                l2_index       <= 16'd0;
                packet_accept  <= 1'b0;
                packet_last    <= 1'b0;
                payload_index  <= 16'd0;
                have_pixel_hi  <= 1'b0;
            end else if (!in_eth_frame) begin
                in_eth_frame   <= 1'b1;
                raw_frame_count <= raw_frame_count + 1'b1;
                sfd_seen       <= 1'b0;
                preamble_count <= (rx_data == 8'h55) ? 4'd1 : 4'd0;
                l2_index       <= 16'd0;
                packet_accept  <= 1'b0;
                packet_last    <= 1'b0;
                payload_index  <= 16'd0;
                have_pixel_hi  <= 1'b0;
            end else if (!sfd_seen) begin
                if ((preamble_count < 4'd7) && (rx_data == 8'h55)) begin
                    preamble_count <= preamble_count + 1'b1;
                end else if ((preamble_count >= 4'd7) && (rx_data == 8'hD5)) begin
                    sfd_seen <= 1'b1;
                    sfd_count <= sfd_count + 1'b1;
                    l2_index <= 16'd0;
                end else begin
                    preamble_count <= (rx_data == 8'h55) ? 4'd1 : 4'd0;
                end
            end else begin
                // Capture the fixed Ethernet/IP/UDP/video header.
                case (l2_index)
                    16'd12: eth_type[15:8] <= rx_data;
                    16'd13: eth_type[7:0]  <= rx_data;
                    16'd14: ip_version_ihl <= rx_data;
                    16'd23: ip_protocol    <= rx_data;
                    16'd30: dst_ip[31:24]  <= rx_data;
                    16'd31: dst_ip[23:16]  <= rx_data;
                    16'd32: dst_ip[15:8]   <= rx_data;
                    16'd33: dst_ip[7:0]    <= rx_data;
                    16'd36: udp_dst_port[15:8] <= rx_data;
                    16'd37: udp_dst_port[7:0]  <= rx_data;
                    16'd42: magic_word[31:24] <= rx_data;
                    16'd43: magic_word[23:16] <= rx_data;
                    16'd44: magic_word[15:8]  <= rx_data;
                    16'd45: begin
                        magic_word[7:0] <= rx_data;
                        if ({magic_word[31:8], rx_data} == 32'h43414D30)
                            magic_count <= magic_count + 1'b1;
                    end
                    16'd46: header_frame_id[31:24] <= rx_data;
                    16'd47: header_frame_id[23:16] <= rx_data;
                    16'd48: header_frame_id[15:8]  <= rx_data;
                    16'd49: header_frame_id[7:0]   <= rx_data;
                    16'd50: header_packet_id[15:8] <= rx_data;
                    16'd51: header_packet_id[7:0]  <= rx_data;
                    16'd52: header_packet_count[15:8] <= rx_data;
                    16'd53: header_packet_count[7:0]  <= rx_data;
                    16'd54: header_width[15:8] <= rx_data;
                    16'd55: header_width[7:0]  <= rx_data;
                    16'd56: header_height[15:8] <= rx_data;
                    16'd57: header_height[7:0]  <= rx_data;
                    16'd58: header_format <= rx_data;
                    16'd60: header_payload_len[15:8] <= rx_data;
                    16'd61: begin
                        header_payload_len[7:0] <= rx_data;
                        payload_index <= 16'd0;
                        have_pixel_hi <= 1'b0;
                        packet_accept <= 1'b0;
                        packet_last <= 1'b0;

                        if (packet_header_shape_ok) begin
                            if (header_packet_id == 16'd0) begin
                                // A new packet-0 is also the recovery point
                                // after a lost/invalid previous frame.  Tell
                                // the whole-frame admission gate when the
                                // previous frame was abandoned without an
                                // in-band packet-order error; otherwise its
                                // W0 slot token can remain held forever.
                                if (frame_active &&
                                    (frame_pixel_count != TOTAL_PIXELS)) begin
                                    frame_bad_pulse <= 1'b1;
                                    if (!frame_bad)
                                        error_count <= error_count + 1'b1;
                                end
                                frame_active       <= 1'b1;
                                frame_bad          <= 1'b0;
                                active_frame_id    <= header_frame_id;
                                expected_packet_id <= 16'd1;
                                frame_pixel_count  <= 32'd0;
                                frame_start_pulse  <= 1'b1;
                                ready_sticky       <= 1'b1;
                                packet_accept      <= 1'b1;
                                packet_last        <= (header_packet_count == 16'd1);
                            end else if (frame_active && !frame_bad &&
                                         (header_frame_id == active_frame_id) &&
                                         (header_packet_id == expected_packet_id)) begin
                                packet_accept      <= 1'b1;
                                packet_last        <= (header_packet_id == (header_packet_count - 1'b1));
                                expected_packet_id <= expected_packet_id + 1'b1;
                            end else begin
                                frame_bad       <= 1'b1;
                                frame_bad_pulse <= 1'b1;
                                error_count     <= error_count + 1'b1;
                            end
                            packet_count <= packet_count + 1'b1;
                        end else if (magic_is_cam0) begin
                            frame_bad_pulse    <= 1'b1;
                            error_count        <= error_count + 1'b1;
                            header_reject_count <= header_reject_count + 1'b1;
                        end
                    end
                    default: begin end
                endcase

                // Payload begins at L2 byte 62. The parser emits one RGB565
                // pixel for each complete high/low byte pair.
                if ((l2_index >= 16'd62) && packet_accept &&
                    (payload_index < header_payload_len)) begin
                    if (!payload_index[0]) begin
                        pixel_hi      <= rx_data;
                        have_pixel_hi <= 1'b1;
                    end else if (have_pixel_hi) begin
                        w0_tvalid <= 1'b1;
                        w0_tuser  <= (header_packet_id == 16'd0) &&
                                     (payload_index == 16'd1) && !frame_bad;
                        w0_tdata  <= {8'h00,
                                      expand_r5({pixel_hi[7:3]}),
                                      expand_g6({pixel_hi[2:0], rx_data[7:5]}),
                                      expand_b5(rx_data[4:0])};
                        if (packet_last &&
                            (payload_index == (header_payload_len - 1'b1)) &&
                            ((frame_pixel_count + 1'b1) == TOTAL_PIXELS) &&
                            !frame_bad) begin
                            w0_tlast         <= 1'b1;
                            frame_done_pulse <= 1'b1;
                            frame_count      <= frame_count + 1'b1;
                            frame_active     <= 1'b0;
                            frame_pixel_count <= frame_pixel_count + 1'b1;
                        end else begin
                            frame_pixel_count <= frame_pixel_count + 1'b1;
                        end
                        pixel_count <= pixel_count + 1'b1;
                    end
                    payload_index <= payload_index + 1'b1;
                end

                l2_index <= l2_index + 1'b1;
            end
        end
    end

endmodule
