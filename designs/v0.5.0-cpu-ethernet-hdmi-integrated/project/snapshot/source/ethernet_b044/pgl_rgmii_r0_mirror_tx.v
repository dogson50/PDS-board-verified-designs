//------------------------------------------------------------------------------
// pgl_rgmii_r0_mirror_tx.v
//
// Ethernet transmitter for the accepted-R0 mirror branch. The HDMI reader
// remains the owner of R0 ready; this block receives a frame-aware stream from
// the R0 tap FIFO, fills one of two on-chip packet buffers, and transmits the
// other buffer concurrently over RGMII. No DDR R1 read request exists here.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module pgl_rgmii_r0_mirror_tx #(
    parameter integer PHY_RX_DELAY_ENABLE = 0,
    parameter integer MANAGE_PHY = 1,
    parameter integer H_ACTIVE            = 1280,
    parameter integer V_ACTIVE            = 720,
    parameter integer MAX_PAYLOAD_BYTES   = 1400,
    parameter integer FRAME_PERIOD_CYCLES = 1,
    // Bounded physical idle byte times, independent of HDMI ready.
    parameter integer TX_IFG_CYCLES       = 12,
    parameter [31:0] SRC_IP              = 32'hC0A88902,
    parameter [31:0] DST_IP              = 32'hC0A88901,
    parameter [15:0] SRC_PORT            = 16'd5001,
    parameter [15:0] DST_PORT            = 16'd5001
) (
    input  wire        tx_clk,
    input  wire        rst_n,
    input  wire        enable,
    input  wire        phy_ready_external,

    input  wire        s_tvalid,
    output wire        s_tready,
    input  wire [31:0] s_tdata,
    input  wire        s_tuser,
    input  wire        s_tlast,

    output wire [3:0]  rgmii_txd,
    output wire        rgmii_txctrl,
    output wire        rgmii_txc,
    output wire        phy_mdc,
    inout  wire        phy_mdio,

    output wire        r1_read_enable,
    output reg  [31:0] packet_count,
    output reg  [31:0] frame_count,
    output reg  [31:0] drop_count,
    output wire [31:0] phy_diag_status,
    output wire [15:0] phy_id1,
    output wire [15:0] phy_id2,
    output wire [15:0] phy_bmsr,
    output wire [15:0] phy_delay_tx,
    output wire [15:0] phy_delay_rx
);
    localparam integer TOTAL_PIXELS       = H_ACTIVE * V_ACTIVE;
    localparam integer TOTAL_BYTES        = TOTAL_PIXELS * 2;
    localparam integer PACKET_COUNT       = (TOTAL_BYTES + MAX_PAYLOAD_BYTES - 1) / MAX_PAYLOAD_BYTES;
    localparam integer MAX_PAYLOAD_PIXELS = MAX_PAYLOAD_BYTES / 2;
    localparam integer ETH_DATA_START    = 8;
    localparam integer APP_HEADER_BYTES  = 20;
    localparam integer PAYLOAD_START     = ETH_DATA_START + 14 + 20 + 8 + APP_HEADER_BYTES;
    // IEEE 802.3 minimum inter-frame gap: 12 idle byte times on RGMII.
    // The previous transmitter launched the next packet after only the
    // synchronizer latency, which made the host NIC accept only a subset of
    // the advertised packet IDs under continuous video load.
    localparam integer IFG_BYTES        = TX_IFG_CYCLES < 12 ? 12 : TX_IFG_CYCLES;
    localparam integer IFG_COUNT_WIDTH  = $clog2(IFG_BYTES + 1);

    reg [15:0] payload_mem0 [0:MAX_PAYLOAD_PIXELS-1];
    reg [15:0] payload_mem1 [0:MAX_PAYLOAD_PIXELS-1];
    reg        bank_ready0, bank_ready1;
    reg        bank_last0, bank_last1;
    reg        bank_frame_done0, bank_frame_done1;
    reg [15:0] bank_len0, bank_len1;
    reg [15:0] bank_packet_id0, bank_packet_id1;
    reg [31:0] bank_frame_id0, bank_frame_id1;

    reg        frame_in_progress;
    reg        cap_have_bank;
    reg        cap_bank;
    reg [15:0] cap_len;
    reg [15:0] cap_packet_id;
    reg [31:0] cap_frame_id;
    reg [31:0] cap_pixel_count;
    // Frame sequence assigned when a complete input frame starts.  Keep this
    // independent of the serializer's current header frame_id; otherwise the
    // first implementation reused frame ID 0 forever.
    reg [31:0] ingest_frame_id;

    reg        tx_bank;
    reg        next_tx_bank;
    reg        tx_packet_last;
    reg        tx_frame_done;
    reg [31:0] frame_id;
    reg [15:0] packet_id;
    reg [15:0] payload_len;
    reg [15:0] tx_total_length;
    reg [15:0] tx_udp_length;
    reg [15:0] tx_payload_end;
    // The byte serializer runs on the falling edge.  Keep a local copy of
    // the packet boundary in that domain so the large byte-select mux does
    // not route directly from the posedge packet-launch register.
    reg [15:0] tx_payload_end_neg;
    reg [15:0] tx_ip_checksum;
    reg [11:0] frame_length;
    reg [11:0] byte_index;
    reg        tx_start_req;
    reg        tx_wait_done;
    reg        tx_active;
    reg [IFG_COUNT_WIDTH-1:0] tx_ifg_count;
    reg        tx_done_toggle;
    reg        tx_done_sync1, tx_done_sync2, tx_done_sync2_d;
    reg [31:0] crc_reg;
    reg [7:0]  tx_byte_reg;
    // Output-only pipeline registers. They are clocked on the same falling
    // edge as the serializer, but capture the previous byte. This adds one
    // byte of latency while allowing the placer to keep the short fanout-only
    // path next to the RGMII I/O cells.
    reg [7:0]  tx_byte_ioddr_reg;
    reg        tx_active_ioddr_reg;
    reg [9:0]  payload_read_addr;
    reg        payload_read_bank;
    (* KEEP = "TRUE" *) reg [7:0] payload_read_word_hi_reg;
    (* KEEP = "TRUE" *) reg [7:0] payload_read_word_lo_reg;
    reg [7:0]  payload_read_byte_reg;

    wire phy_init_done;
    wire phy_found;
    wire packet_accept = s_tvalid && s_tready;
    // This port is the compact r0_mirror_tap output, NOT native R0 RGB888.
    // The tap quantizes RGB888 once, before its 18-bit async FIFO, and emits
    // {16'd0, RGB565}. Preserve that packed word; quantizing again corrupts
    // every channel. s_tlast here means EOF (native R0 tlast means EOL).
    wire [15:0] pixel_rgb565 = s_tdata[15:0];
    // Posedge ownership spans launch -> synchronized completion ACK.
    // Bank ready stays set during serialization. Keep negedge tx_active
    // out of source-ready/packet-RAM-WE's high-fanout combinational cone.
    wire tx_busy_bank0 = tx_wait_done && (tx_bank == 1'b0);
    wire tx_busy_bank1 = tx_wait_done && (tx_bank == 1'b1);
    wire cap_busy_bank0 = cap_have_bank && (cap_bank == 1'b0);
    wire cap_busy_bank1 = cap_have_bank && (cap_bank == 1'b1);
    wire free_bank0 = !bank_ready0 && !tx_busy_bank0 && !cap_busy_bank0;
    wire free_bank1 = !bank_ready1 && !tx_busy_bank1 && !cap_busy_bank1;
    wire launch_bank = (bank_ready0 && bank_ready1) ? next_tx_bank :
                       (bank_ready1 ? 1'b1 : 1'b0);
    wire tx_done_event = tx_done_sync2 ^ tx_done_sync2_d;
    // At a rising edge the synchronizer registers update after the sequential
    // block has evaluated.  When sync1 differs from sync2, the completion
    // event is therefore about to become visible; suppress a new launch in
    // that edge as well.  Without this look-ahead a ready bank can be
    // relaunched once before the old bank is cleared, which is observable
    // when the source packet is small or the tap FIFO presents a short burst.
    wire tx_done_event_pending = tx_done_event || (tx_done_sync1 ^ tx_done_sync2);

    // The tap may drop a tail on overflow. The next accepted SOF must
    // terminate that partial frame, not concatenate its pixels. Reuse ONLY
    // the currently owned, unpublished capture bank; published/serializing
    // banks and their completion ownership are never cleared by restart.
    wire capture_sof_restart = packet_accept && frame_in_progress && s_tuser;
    wire completed_bad_frame = tx_done_event && tx_packet_last && !tx_frame_done;
    wire capture_link_abort = frame_in_progress && (!enable || !phy_init_done);
    wire capture_start_bank = frame_in_progress ? cap_bank : (free_bank0 ? 1'b0 : 1'b1);
    wire [31:0] capture_start_frame_id = ingest_frame_id + {31'd0, capture_sof_restart};

    assign r1_read_enable = 1'b0;
    assign s_tready = enable && phy_init_done &&
                      ((cap_have_bank) ||
                       (!frame_in_progress && (!s_tuser || free_bank0 || free_bank1)));

    // These header fields are calculated once when a packet is selected.
    // Keeping them registered removes the checksum/addition tree from the
    // half-cycle serializer path.

    function [31:0] crc32_next;
        input [31:0] crc_in;
        input [7:0]  data_in;
        integer bit_no;
        reg [31:0] c;
        begin
            c = crc_in ^ data_in;
            for (bit_no = 0; bit_no < 8; bit_no = bit_no + 1) begin
                if (c[0]) c = (c >> 1) ^ 32'hEDB88320;
                else      c = c >> 1;
            end
            crc32_next = c;
        end
    endfunction

    function [15:0] ipv4_checksum;
        input [15:0] total_len;
        reg [31:0] sum;
        reg [16:0] fold;
        begin
            sum = 32'h0000_0000;
            sum = sum + 16'h4500;
            sum = sum + total_len;
            sum = sum + 16'h0000;
            sum = sum + 16'h4000;
            sum = sum + 16'h4011;
            sum = sum + SRC_IP[31:16];
            sum = sum + SRC_IP[15:0];
            sum = sum + DST_IP[31:16];
            sum = sum + DST_IP[15:0];
            fold = sum[15:0] + sum[31:16];
            fold = fold[15:0] + fold[16];
            ipv4_checksum = ~fold[15:0];
        end
    endfunction

    // Header and FCS byte selection. Payload bytes are supplied by the
    // separately pipelined packet-memory read below, keeping the variable
    // memory address out of this large compare tree.
    function [7:0] tx_non_payload_byte;
        input [11:0] idx;
        begin
            tx_non_payload_byte = 8'h00;
            if (idx < 12'd7) tx_non_payload_byte = 8'h55;
            else if (idx == 12'd7) tx_non_payload_byte = 8'hD5;
            else if (idx == 12'd8)  tx_non_payload_byte = 8'hB0;
            else if (idx == 12'd9)  tx_non_payload_byte = 8'h25;
            else if (idx == 12'd10) tx_non_payload_byte = 8'hAA;
            else if (idx == 12'd11) tx_non_payload_byte = 8'h9B;
            else if (idx == 12'd12) tx_non_payload_byte = 8'hFC;
            else if (idx == 12'd13) tx_non_payload_byte = 8'h6A;
            else if (idx == 12'd14) tx_non_payload_byte = 8'h02;
            else if (idx == 12'd15) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd16) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd17) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd18) tx_non_payload_byte = 8'h56;
            else if (idx == 12'd19) tx_non_payload_byte = 8'h40;
            else if (idx == 12'd20) tx_non_payload_byte = 8'h08;
            else if (idx == 12'd21) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd22) tx_non_payload_byte = 8'h45;
            else if (idx == 12'd23) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd24) tx_non_payload_byte = tx_total_length[15:8];
            else if (idx == 12'd25) tx_non_payload_byte = tx_total_length[7:0];
            else if (idx == 12'd26) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd27) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd28) tx_non_payload_byte = 8'h40;
            else if (idx == 12'd29) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd30) tx_non_payload_byte = 8'h40;
            else if (idx == 12'd31) tx_non_payload_byte = 8'h11;
            else if (idx == 12'd32) tx_non_payload_byte = tx_ip_checksum[15:8];
            else if (idx == 12'd33) tx_non_payload_byte = tx_ip_checksum[7:0];
            else if (idx == 12'd34) tx_non_payload_byte = SRC_IP[31:24];
            else if (idx == 12'd35) tx_non_payload_byte = SRC_IP[23:16];
            else if (idx == 12'd36) tx_non_payload_byte = SRC_IP[15:8];
            else if (idx == 12'd37) tx_non_payload_byte = SRC_IP[7:0];
            else if (idx == 12'd38) tx_non_payload_byte = DST_IP[31:24];
            else if (idx == 12'd39) tx_non_payload_byte = DST_IP[23:16];
            else if (idx == 12'd40) tx_non_payload_byte = DST_IP[15:8];
            else if (idx == 12'd41) tx_non_payload_byte = DST_IP[7:0];
            else if (idx == 12'd42) tx_non_payload_byte = SRC_PORT[15:8];
            else if (idx == 12'd43) tx_non_payload_byte = SRC_PORT[7:0];
            else if (idx == 12'd44) tx_non_payload_byte = DST_PORT[15:8];
            else if (idx == 12'd45) tx_non_payload_byte = DST_PORT[7:0];
            else if (idx == 12'd46) tx_non_payload_byte = tx_udp_length[15:8];
            else if (idx == 12'd47) tx_non_payload_byte = tx_udp_length[7:0];
            else if (idx == 12'd48) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd49) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd50) tx_non_payload_byte = 8'h56;
            else if (idx == 12'd51) tx_non_payload_byte = 8'h49;
            else if (idx == 12'd52) tx_non_payload_byte = 8'h44;
            else if (idx == 12'd53) tx_non_payload_byte = 8'h30;
            else if (idx >= 12'd54 && idx <= 12'd57)
                tx_non_payload_byte = frame_id[31 - (idx-12'd54)*8 -: 8];
            else if (idx == 12'd58) tx_non_payload_byte = packet_id[15:8];
            else if (idx == 12'd59) tx_non_payload_byte = packet_id[7:0];
            else if (idx == 12'd60) tx_non_payload_byte = PACKET_COUNT[15:8];
            else if (idx == 12'd61) tx_non_payload_byte = PACKET_COUNT[7:0];
            else if (idx == 12'd62) tx_non_payload_byte = H_ACTIVE[15:8];
            else if (idx == 12'd63) tx_non_payload_byte = H_ACTIVE[7:0];
            else if (idx == 12'd64) tx_non_payload_byte = V_ACTIVE[15:8];
            else if (idx == 12'd65) tx_non_payload_byte = V_ACTIVE[7:0];
            else if (idx == 12'd66) tx_non_payload_byte = 8'h01;
            else if (idx == 12'd67) tx_non_payload_byte = 8'h00;
            else if (idx == 12'd68) tx_non_payload_byte = payload_len[15:8];
            else if (idx == 12'd69) tx_non_payload_byte = payload_len[7:0];
            else if (idx == tx_payload_end_neg) tx_non_payload_byte = ~crc_reg[7:0];
            else if (idx == tx_payload_end_neg + 1) tx_non_payload_byte = ~crc_reg[15:8];
            else if (idx == tx_payload_end_neg + 2) tx_non_payload_byte = ~crc_reg[23:16];
            else if (idx == tx_payload_end_neg + 3) tx_non_payload_byte = ~crc_reg[31:24];
        end
    endfunction

    // The byte currently on RGMII is already registered in tx_byte_reg.
    // Reusing that register for CRC avoids routing the large header/payload
    // mux (and payload_len compare tree) into the CRC feedback path.
    wire [31:0] crc_after_byte_reg = crc32_next(crc_reg, tx_byte_reg);
    wire [11:0] next_byte_index = byte_index + 1'b1;
    // Register the complete payload word before selecting its byte.  The
    // extra cycle is intentional: it keeps the inferred 16-bit RAM read out
    // of the falling-edge serializer path and avoids relying on a marginal
    // combinational RAM-output/byte-select phase in hardware.
    wire [11:0] prefetch_byte_index = byte_index + 12'd3;
    wire next_is_payload =
        (next_byte_index >= PAYLOAD_START) && (next_byte_index < tx_payload_end);
    wire next_is_payload_neg =
        (next_byte_index >= PAYLOAD_START) &&
        (next_byte_index < tx_payload_end_neg);
    wire prefetch_is_payload =
        (prefetch_byte_index >= PAYLOAD_START) &&
        (prefetch_byte_index < tx_payload_end);
    wire [11:0] payload_next_byte_offset = next_byte_index - PAYLOAD_START;
    wire [15:0] payload_read_mem_word = payload_read_bank ?
        payload_mem1[payload_read_addr] : payload_mem0[payload_read_addr];
    wire [7:0] payload_prefetch_byte = payload_next_byte_offset[0] ?
        payload_read_word_lo_reg : payload_read_word_hi_reg;


    // Two packet buffers are independent of the R0 FIFO. While one bank is
    // on the wire, the other bank is filled from the accepted-R0 stream.
    always @(posedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            bank_ready0          <= 1'b0;
            bank_ready1          <= 1'b0;
            bank_last0           <= 1'b0;
            bank_last1           <= 1'b0;
            bank_frame_done0     <= 1'b0;
            bank_frame_done1     <= 1'b0;
            bank_len0            <= 16'd0;
            bank_len1            <= 16'd0;
            bank_packet_id0      <= 16'd0;
            bank_packet_id1      <= 16'd0;
            bank_frame_id0       <= 32'd0;
            bank_frame_id1       <= 32'd0;
            frame_in_progress    <= 1'b0;
            cap_have_bank        <= 1'b0;
            cap_bank             <= 1'b0;
            cap_len              <= 16'd0;
            cap_packet_id        <= 16'd0;
            cap_frame_id         <= 32'd0;
            cap_pixel_count      <= 32'd0;
            ingest_frame_id      <= 32'd0;
            tx_bank              <= 1'b0;
            next_tx_bank         <= 1'b0;
            tx_packet_last       <= 1'b0;
            tx_frame_done        <= 1'b0;
            frame_id             <= 32'd0;
            packet_id            <= 16'd0;
            payload_len          <= 16'd0;
            tx_total_length      <= 16'd0;
            tx_udp_length        <= 16'd0;
            tx_payload_end       <= 16'd0;
            tx_ip_checksum       <= 16'd0;
            frame_length         <= 12'd0;
            tx_start_req         <= 1'b0;
            tx_wait_done         <= 1'b0;
            tx_ifg_count   <= {IFG_COUNT_WIDTH{1'b0}};
            tx_done_sync1        <= 1'b0;
            tx_done_sync2        <= 1'b0;
            tx_done_sync2_d      <= 1'b0;
            packet_count         <= 32'd0;
            frame_count          <= 32'd0;
            drop_count           <= 32'd0;
        end else begin
            tx_done_sync1   <= tx_done_toggle;
            tx_done_sync2   <= tx_done_sync1;
            tx_done_sync2_d <= tx_done_sync2;
            tx_start_req    <= 1'b0;
            if (tx_ifg_count != 0)
                tx_ifg_count <= tx_ifg_count - 1'b1;

            if (tx_done_event) begin
                tx_wait_done <= 1'b0;
                tx_ifg_count <= IFG_BYTES;
                if (tx_bank == 1'b0)
                    bank_ready0 <= 1'b0;
                else
                    bank_ready1 <= 1'b0;
                packet_count <= packet_count + 1'b1;
                if (tx_packet_last && tx_frame_done)
                    frame_count <= frame_count + 1'b1;
            end

            // Preserve bad-EOF accounting and additionally count a real SOF
            // abandonment. Two independent events in one edge count as two.
            if (completed_bad_frame || capture_sof_restart || capture_link_abort)
                drop_count <= drop_count + {31'd0, completed_bad_frame} +
                                           {31'd0, capture_sof_restart} +
                                           {31'd0, capture_link_abort};

            // Allocate the other packet bank between packets of a frame.
            if (enable && phy_init_done && frame_in_progress && !cap_have_bank) begin
                if (free_bank0) begin
                    cap_have_bank <= 1'b1;
                    cap_bank      <= 1'b0;
                    cap_len       <= 16'd0;
                end else if (free_bank1) begin
                    cap_have_bank <= 1'b1;
                    cap_bank      <= 1'b1;
                    cap_len       <= 16'd0;
                end
            end

            if (!enable || !phy_init_done) begin
                if (capture_link_abort)
                    ingest_frame_id <= ingest_frame_id + 1'b1;
                frame_in_progress <= 1'b0;
                cap_have_bank     <= 1'b0;
            end

            // Idle orphan pixels are consumed without touching packet RAM
            // or starting a frame. Otherwise a lost link can strand a non-
            // SOF word forever at the FIFO head and hide all later markers.
            if (packet_accept && (frame_in_progress || s_tuser)) begin
                if (!frame_in_progress || s_tuser) begin
                    frame_in_progress <= 1'b1;
                    cap_have_bank     <= 1'b1;
                    cap_bank          <= capture_start_bank;
                    cap_len           <= 16'd2;
                    cap_packet_id     <= 16'd0;
                    cap_frame_id      <= capture_start_frame_id;
                    cap_pixel_count   <= 32'd1;
                    if (capture_sof_restart)
                        ingest_frame_id <= capture_start_frame_id;
                    if (!capture_start_bank) begin
                        payload_mem0[0] <= pixel_rgb565;
                        bank_frame_id0  <= capture_start_frame_id;
                        bank_packet_id0 <= 16'd0;
                    end else begin
                        payload_mem1[0] <= pixel_rgb565;
                        bank_frame_id1  <= capture_start_frame_id;
                        bank_packet_id1 <= 16'd0;
                    end
                    if (s_tlast) begin
                        frame_in_progress <= 1'b0;
                        ingest_frame_id   <= capture_start_frame_id + 1'b1;
                        cap_have_bank     <= 1'b0;
                        if (!capture_start_bank) begin
                            bank_len0        <= 16'd2;
                            bank_last0       <= 1'b1;
                            bank_frame_done0 <= (TOTAL_PIXELS == 1);
                            bank_ready0      <= 1'b1;
                        end else begin
                            bank_len1        <= 16'd2;
                            bank_last1       <= 1'b1;
                            bank_frame_done1 <= (TOTAL_PIXELS == 1);
                            bank_ready1      <= 1'b1;
                        end
                    end
                end else begin
                    if (cap_bank == 1'b0)
                        payload_mem0[cap_len >> 1] <= pixel_rgb565;
                    else
                        payload_mem1[cap_len >> 1] <= pixel_rgb565;
                    cap_pixel_count <= cap_pixel_count + 1'b1;

                    if (s_tlast || (cap_len + 16'd2 >= MAX_PAYLOAD_BYTES)) begin
                        if (cap_bank == 1'b0) begin
                            bank_len0        <= cap_len + 16'd2;
                            bank_last0       <= s_tlast;
                            bank_frame_done0 <= s_tlast &&
                                                ((cap_pixel_count + 1'b1) == TOTAL_PIXELS);
                            bank_frame_id0   <= cap_frame_id;
                            bank_packet_id0  <= cap_packet_id;
                            bank_ready0      <= 1'b1;
                        end else begin
                            bank_len1        <= cap_len + 16'd2;
                            bank_last1       <= s_tlast;
                            bank_frame_done1 <= s_tlast &&
                                                ((cap_pixel_count + 1'b1) == TOTAL_PIXELS);
                            bank_frame_id1   <= cap_frame_id;
                            bank_packet_id1  <= cap_packet_id;
                            bank_ready1      <= 1'b1;
                        end
                        cap_have_bank <= 1'b0;
                        if (s_tlast) begin
                            frame_in_progress <= 1'b0;
                            ingest_frame_id   <= ingest_frame_id + 1'b1;
                        end else begin
                            cap_packet_id <= cap_packet_id + 1'b1;
                            cap_len       <= 16'd0;
                        end
                    end else begin
                        cap_len <= cap_len + 16'd2;
                    end
                end
            end

            // Launch a ready packet whenever the serializer is idle.
            if (enable && phy_init_done && !tx_active && !tx_start_req &&
                !tx_wait_done && !tx_done_event_pending && (tx_ifg_count == 0)) begin
                // If both packet banks are ready, use the bank opposite the
                // previous launch. This preserves capture order without a
                // second DDR channel or any HDMI backpressure.
                if ((bank_ready0 || bank_ready1) &&
                    (!launch_bank ? !tx_busy_bank0 : !tx_busy_bank1)) begin
                    tx_bank          <= launch_bank;
                    next_tx_bank     <= ~launch_bank;
                    packet_id        <= launch_bank ? bank_packet_id1 : bank_packet_id0;
                    frame_id         <= launch_bank ? bank_frame_id1 : bank_frame_id0;
                    payload_len      <= launch_bank ? bank_len1 : bank_len0;
                    tx_total_length  <= 16'd28 + APP_HEADER_BYTES +
                                        (launch_bank ? bank_len1 : bank_len0);
                    tx_udp_length    <= 16'd8 + APP_HEADER_BYTES +
                                        (launch_bank ? bank_len1 : bank_len0);
                    tx_payload_end   <= PAYLOAD_START +
                                        (launch_bank ? bank_len1 : bank_len0);
                    tx_ip_checksum   <= ipv4_checksum(16'd28 + APP_HEADER_BYTES +
                                        (launch_bank ? bank_len1 : bank_len0));
                    frame_length     <= PAYLOAD_START +
                                        (launch_bank ? bank_len1 : bank_len0) + 4;
                    tx_packet_last   <= launch_bank ? bank_last1 : bank_last0;
                    tx_frame_done    <= launch_bank ? bank_frame_done1 : bank_frame_done0;
                    tx_start_req     <= 1'b1;
                    tx_wait_done     <= 1'b1;
                end
            end
        end
    end

    // R candidate: three-stage word/byte prefetch.  The address is issued
    // three byte times ahead, the complete 16-bit word is registered on the
    // following rising edge, and only then is the high/low byte registered.
    // The negedge serializer consumes payload_read_byte_reg, so no RAM read
    // or byte-select mux remains on its half-cycle critical path.
    always @(posedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            payload_read_addr      <= 10'd0;
            payload_read_bank      <= 1'b0;
            payload_read_word_hi_reg <= 8'h00;
            payload_read_word_lo_reg <= 8'h00;
            payload_read_byte_reg    <= 8'h00;
        end else begin
            // The address register is always harmless during the header/idle
            // portion of a packet; reading every active cycle removes a
            // separate valid gate from the critical placement/routing cone.
            if (tx_active) begin
                payload_read_word_hi_reg <= payload_read_mem_word[15:8];
                payload_read_word_lo_reg <= payload_read_mem_word[7:0];
            end

            // The serializer consumes this register only in the payload.
            // Sampling unconditionally removes a half-cycle length/index
            // comparator from its CE; idle/header samples are never emitted.
            payload_read_byte_reg <= payload_prefetch_byte;

            if (tx_active && prefetch_is_payload) begin
                payload_read_addr <= (prefetch_byte_index - PAYLOAD_START) >> 1;
                payload_read_bank <= tx_bank;
            end
        end
    end

    always @(negedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            byte_index <= 12'd0;
            tx_active  <= 1'b0;
            tx_byte_reg      <= 8'h00;
            tx_byte_ioddr_reg <= 8'h00;
            tx_active_ioddr_reg <= 1'b0;
            crc_reg          <= 32'hFFFF_FFFF;
            tx_done_toggle   <= 1'b0;
            tx_payload_end_neg <= 16'd0;
        end else begin
            // tx_payload_end is launched on the preceding rising edge.  The
            // first byte does not depend on the boundary; from the next
            // falling edge onward this copy is the complete current value.
            tx_payload_end_neg <= tx_payload_end;
            if (!tx_active) begin
            // Keep the output pipeline aligned with tx_active. The old byte
            // is intentionally captured here; the I/O serializer will emit
            // it on the following edge while the internal state advances.
            tx_byte_ioddr_reg   <= tx_byte_reg;
            tx_active_ioddr_reg <= tx_active;
            // In idle, a retained FCS byte can have unequal nibbles. Feeding
            // it forever to ODDR makes unused TXD pins toggle at125MHz even
            // with TX_EN=0. Zero ONLY the idle next-byte register: preserve
            // the final FCS/valid pipeline and the free-running PHY TX clock.
            tx_byte_reg <= 8'h00;
            if (tx_start_req) begin
                byte_index <= 12'd0;
                tx_active  <= 1'b1;
                tx_byte_reg      <= tx_non_payload_byte(12'd0);
                crc_reg          <= 32'hFFFF_FFFF;
            end
        end else if (byte_index == frame_length - 1'b1) begin
            tx_byte_ioddr_reg   <= tx_byte_reg;
            tx_active_ioddr_reg <= tx_active;
            byte_index <= 12'd0;
            tx_active  <= 1'b0;
            // Data is don't-care while tx_active is low. Do not mux a
            // frame_length-dependent zero into tx_byte_reg: that comparator
            // otherwise lands on the RGMII data output path at 125 MHz.
            tx_done_toggle <= ~tx_done_toggle;
        end else begin
            tx_byte_ioddr_reg   <= tx_byte_reg;
            tx_active_ioddr_reg <= tx_active;
            if (byte_index >= ETH_DATA_START && byte_index < tx_payload_end_neg)
                crc_reg <= crc_after_byte_reg;
            byte_index <= byte_index + 1'b1;
            if ((byte_index + 1'b1) == tx_payload_end_neg)
                tx_byte_reg <= ~crc_after_byte_reg[7:0];
            else if (next_is_payload_neg)
                tx_byte_reg <= payload_read_byte_reg;
            else
                tx_byte_reg <= tx_non_payload_byte(byte_index + 1'b1);
        end
    end
    end

    // Fabric resets data/valid inputs; ODDR clocks through reset and TXC
    // stays free-running. No fabric reset release crosses into IO serializers.
    genvar b;
    generate
        for (b = 0; b < 4; b = b + 1) begin : g_rgmii_video_data
            GTP_ODDR_E1 #(
                // Opposite-edge data mode matches the proven RGMII data path
                // used by the earlier Ethernet transmitter and can give the
                // output I/O path a full-cycle data relationship.
                .GRS_EN("TRUE"), .ODDR_MODE("OPPOSITE_EDGE"), .RS_TYPE("ASYNC_RESET")
            ) u_txd_oddr (
                .Q(rgmii_txd[b]), .D0(tx_byte_ioddr_reg[b]), .D1(tx_byte_ioddr_reg[b+4]),
                .CLK(tx_clk), .CE(1'b1), .RS(1'b0)
            );
        end
    endgenerate

    GTP_ODDR_E1 #(
        // A060: match the historical A022 working RGMII TXCTRL phase.
        .GRS_EN("TRUE"), .ODDR_MODE("SAME_EDGE"), .RS_TYPE("ASYNC_RESET")
    ) u_txctrl_oddr (
        .Q(rgmii_txctrl), .D0(tx_active_ioddr_reg), .D1(tx_active_ioddr_reg),
        .CLK(tx_clk), .CE(1'b1), .RS(1'b0)
    );

    GTP_ODDR_E1 #(
        .GRS_EN("TRUE"), .ODDR_MODE("SAME_EDGE"), .RS_TYPE("ASYNC_RESET")
    ) u_txc_oddr (
        .Q(rgmii_txc), .D0(1'b1), .D1(1'b0),
        .CLK(tx_clk), .CE(1'b1), .RS(1'b0)
    );

    generate if (MANAGE_PHY) begin : g_owned_mdio
    rtl8211f_mdio_init #(
        .RX_DELAY_ENABLE(PHY_RX_DELAY_ENABLE),
        .STARTUP_WAIT_CYCLES(12_500_000),
        .POLL_PERIOD_CYCLES(12_500_000)
    ) u_rtl8211f_mdio_init (
        .clk(tx_clk), .rst_n(rst_n), .mdc(phy_mdc), .mdio(phy_mdio),
        .init_done(phy_init_done), .phy_found(phy_found),
        .phy_id1(phy_id1), .phy_id2(phy_id2), .phy_bmsr(phy_bmsr),
        .phy_delay_tx(phy_delay_tx), .phy_delay_rx(phy_delay_rx),
        .diag_status(phy_diag_status)
    );
    end else begin : g_external_phy
        assign phy_init_done = phy_ready_external;
        assign phy_found = phy_ready_external;
        assign phy_mdc = 1'b0;
        assign phy_mdio = 1'bz;
        assign phy_diag_status = 32'd0;
        assign phy_id1 = 16'd0;
        assign phy_id2 = 16'd0;
        assign phy_bmsr = 16'd0;
        assign phy_delay_tx = 16'd0;
        assign phy_delay_rx = 16'd0;
    end endgenerate
endmodule
