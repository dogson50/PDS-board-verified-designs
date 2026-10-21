//------------------------------------------------------------------------------
// A095 compact UART reporter for the accepted-R0 Ethernet mirror path.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module pc_video_bringup_uart #(
    parameter [31:0] FW_ID = 32'h0928A268,
    parameter integer CLK_HZ = 27_000_000,
    parameter integer BAUD   = 115_200
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ddr_done,
    input  wire        pll_done,
    input  wire        hdmi_done,
    input  wire        pc_ready,
    input  wire        pc_frame_done,
    input  wire        phy_rx_seen,
    input  wire [31:0] frame_count,
    input  wire [31:0] packet_count,
    input  wire [31:0] pixel_count,
    input  wire [31:0] error_count,
    input  wire [31:0] header_reject_count,
    input  wire [31:0] raw_byte_count,
    input  wire [31:0] raw_frame_count,
    input  wire [31:0] sfd_count,
    input  wire [31:0] raw_error_count,
    input  wire [31:0] magic_count,
    input  wire [31:0] w0_commit_count,
    input  wire [31:0] axi_write_count,
    input  wire [31:0] axi_read_count,
    input  wire [31:0] r0_pixel_count,
    input  wire [31:0] r0_frame_count,
    input  wire [31:0] w0_last_hash,
    input  wire [31:0] r0_last_hash,
    input  wire [31:0] hdmi_pixel_count,
    input  wire [31:0] hdmi_frame_count,
    input  wire [31:0] hdmi_last_hash,
    input  wire [31:0] rx_clock_count,
    input  wire [31:0] r0_tap_pixel_count,
    input  wire [31:0] r0_tap_frame_count,
    input  wire [31:0] r0_tap_complete_count,
    input  wire [31:0] r0_tap_drop_count,
    input  wire [31:0] r0_tap_overflow_count,
    input  wire [31:0] r0_tap_fifo_high_water,
    input  wire [31:0] mirror_packet_count,
    input  wire [31:0] mirror_frame_count,
    input  wire [31:0] mirror_drop_count,
    input  wire [31:0] fcs_good_count,
    input  wire [31:0] fcs_bad_count,
    input  wire [31:0] fcs_malformed_count,
    // Kept as an explicit interface for source compatibility; the production
    // top drives this input to zero because ENABLE_R1=0.
    input  wire [31:0] gate_debug,
    input  wire [31:0] parser_eof_pixels, gate_eof_pixels, w0_input_debug,
    input  wire [31:0] parser_eof_errors, w0_state_debug,
    input  wire [31:0] recovered_fcs_bad, gmii_cdc_status,
    input  wire [31:0] rx_filtered_packets,
    input  wire [31:0] rx_pll_status,
    input  wire [31:0] rx_tap_status,
    input  wire [31:0] mirror_control_status,
    input  wire [31:0] phy_status,phy_delays,
    input wire [31:0] staged_fcs_bad, staged_fcs_malformed,
    input wire [31:0] mac_filtered_packets,mac_storage_drops,gated_fcs_bad,gated_fcs_malformed,
    output wire        uart_tx
);

    localparam integer REPORT_CYCLES = CLK_HZ;
    localparam integer WORDS = 58;

    reg [31:0] timer;
    reg [31:0] words [0:WORDS-1];
    reg [5:0]  word_index;
    reg [3:0]  char_index;
    reg        sending;
    reg [7:0]  tx_byte;
    wire       tx_busy;
    wire       tx_start = sending && !tx_busy;
    wire [31:0] current_word = words[word_index];
    reg [39:0] label;
    reg [3:0] nibble;

    always @* begin
        case (word_index)
             0: label = "IDEN=";
             1: label = "FRSH=";
             2: label = "STAT=";
             3: label = "PCFR=";
             4: label = "PCPK=";
             5: label = "PCPX=";
             6: label = "PCER=";
             7: label = "RXCY=";
             8: label = "PCLT=";
             9: label = "PHDR=";
            10: label = "RSTA=";
            11: label = "RBYT=";
            12: label = "RFRA=";
            13: label = "SFDC=";
            14: label = "RERR=";
            15: label = "MCAM=";
            16: label = "WCOM=";
            17: label = "AXIW=";
            18: label = "AXIR=";
            19: label = "RPIX=";
            20: label = "RFRM=";
            21: label = "WCRC=";
            22: label = "RCRC=";
            23: label = "HDMP=";
            24: label = "HDMF=";
            25: label = "HDMC=";
            26: label = "TAPP=";
            27: label = "TAPF=";
            28: label = "TAPS=";
            29: label = "TAPD=";
            30: label = "TAPO=";
            31: label = "TAPH=";
            32: label = "MIRP=";
            33: label = "MIRF=";
            34: label = "MIRD=";
            35: label = "R1RD=";
            36: label = "FCSG=";
            37: label = "FCSB=";
            38: label = "FCSM=";
            39: label = "PEND=";
            40: label = "GEND=";
            41: label = "WFIN=";
            42: label = "PERR=";
            43: label = "WFST=";
            44: label = "RFCS=";
            45: label = "GCDB=";
            46: label = "PHST=";
            47: label = "PHDT=";
            48: label = "FILT=";
            49: label = "RXPL=";
            50: label = "TSET=";
            51: label = "MCTL=";
            52: label = "SFCS=";
            53: label = "SMAL=";
            54: label = "MFIL=";
            55: label = "MFDL=";
            56: label = "GFCB=";
            default: label = "GFCM=";
        endcase
        nibble = 4'd0;
        if (char_index < 5)
            tx_byte = label[(4-char_index)*8 +: 8];
        else if (char_index < 13) begin
            nibble = current_word[(12-char_index)*4 +: 4];
            tx_byte = (nibble < 10) ? (8'h30 + nibble) : (8'h41 + nibble - 10);
        end else if (char_index == 14)
            tx_byte = 8'h0A;
        else
            tx_byte = (word_index == WORDS-1) ? 8'h0D : 8'h20;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            timer <= 32'd0;
            sending <= 1'b0;
            word_index <= 6'd0;
            char_index <= 4'd0;
             words[0] <= FW_ID;
            words[1] <= 32'h0000003F;
            words[2] <= 32'd0;
            words[3] <= 32'd0;
            words[4] <= 32'd0;
            words[5] <= 32'd0;
            words[6] <= 32'd0;
            words[7] <= 32'd0;
            words[8] <= 32'd0;
            words[9] <= 32'd0;
            words[10] <= 32'd0;
            words[11] <= 32'd0;
            words[12] <= 32'd0;
            words[13] <= 32'd0;
            words[14] <= 32'd0;
            words[15] <= 32'd0;
            words[16] <= 32'd0;
            words[17] <= 32'd0;
            words[18] <= 32'd0;
            words[19] <= 32'd0;
            words[20] <= 32'd0;
            words[21] <= 32'd0;
            words[22] <= 32'd0;
            words[23] <= 32'd0;
            words[24] <= 32'd0;
            words[25] <= 32'd0;
            words[26] <= 32'd0;
            words[27] <= 32'd0;
            words[28] <= 32'd0;
            words[29] <= 32'd0;
            words[30] <= 32'd0;
            words[31] <= 32'd0;
            words[32] <= 32'd0;
            words[33] <= 32'd0;
            words[34] <= 32'd0;
            words[35] <= 32'd0;
            words[36] <= 32'd0;
            words[37] <= 32'd0;
            words[38] <= 32'd0;
            words[39] <= 32'd0;
            words[40] <= 32'd0;
            words[41] <= 32'd0;
            words[42] <= 32'd0;
            words[43] <= 32'd0;
            words[44] <= 32'd0;
            words[45] <= 32'd0;
            words[46] <= 32'd0;
            words[47] <= 32'd0;
            words[48] <= 32'd0;
            words[49] <= 32'd0;
            words[50] <= 32'd0;
            words[51] <= 32'd0;
            words[52] <= 32'd0;
            words[53] <= 32'd0;
            words[54] <= 32'd0;
            words[55] <= 32'd0;
            words[56] <= 32'd0;
            words[57] <= 32'd0;
        end else begin
            if (timer < REPORT_CYCLES-1)
                timer <= timer + 1'b1;
            else if (!sending && !tx_busy) begin
                timer <= 32'd0;
                 words[0] <= FW_ID;
                words[1] <= 32'h0000003F;
                words[2] <= {26'd0, pc_frame_done, phy_rx_seen,
                             hdmi_done, pll_done, ddr_done, pc_ready};
                words[3] <= frame_count;
                words[4] <= packet_count;
                words[5] <= pixel_count;
                words[6] <= error_count;
                words[7] <= rx_clock_count;
                words[8] <= {31'd0, pc_ready};
                words[9] <= header_reject_count;
                words[10] <= 32'h00000000;
                words[11] <= raw_byte_count;
                words[12] <= raw_frame_count;
                words[13] <= sfd_count;
                words[14] <= raw_error_count;
                words[15] <= magic_count;
                words[16] <= w0_commit_count;
                words[17] <= axi_write_count;
                words[18] <= axi_read_count;
                words[19] <= r0_pixel_count;
                words[20] <= r0_frame_count;
                words[21] <= w0_last_hash;
                words[22] <= r0_last_hash;
                words[23] <= hdmi_pixel_count;
                words[24] <= hdmi_frame_count;
                words[25] <= hdmi_last_hash;
                words[26] <= r0_tap_pixel_count;
                words[27] <= r0_tap_frame_count;
                words[28] <= r0_tap_complete_count;
                words[29] <= r0_tap_drop_count;
                words[30] <= r0_tap_overflow_count;
                words[31] <= r0_tap_fifo_high_water;
                words[32] <= mirror_packet_count;
                words[33] <= mirror_frame_count;
                words[34] <= mirror_drop_count;
                words[35] <= gate_debug;
                words[36] <= fcs_good_count;
                words[37] <= fcs_bad_count;
                words[38] <= fcs_malformed_count;
                words[39] <= parser_eof_pixels;
                words[40] <= gate_eof_pixels;
                words[41] <= w0_input_debug;
                words[42] <= parser_eof_errors;
                words[43] <= w0_state_debug;
                words[44] <= recovered_fcs_bad;
                words[45] <= gmii_cdc_status;
                words[46] <= phy_status;
                words[47] <= phy_delays;
                words[48] <= rx_filtered_packets;
                words[49] <= rx_pll_status;
                words[50] <= rx_tap_status;
                words[51] <= mirror_control_status;
                words[52] <= staged_fcs_bad;
                words[53] <= staged_fcs_malformed;
                words[54] <= mac_filtered_packets;
                words[55] <= mac_storage_drops;
                words[56] <= gated_fcs_bad;
                words[57] <= gated_fcs_malformed;
                sending <= 1'b1;
                word_index <= 6'd0;
                char_index <= 4'd0;
            end
            if (tx_start) begin
                if (char_index == 4'd14) begin
                    char_index <= 4'd0;
                    sending <= 1'b0;
                end else if ((char_index == 4'd13) && (word_index != WORDS-1)) begin
                    char_index <= 4'd0;
                    word_index <= word_index + 1'b1;
                end else begin
                    char_index <= char_index + 1'b1;
                end
            end
        end
    end

    // diag_uart_tx is a compact legacy module with ports named
    // (clk, rst_n, start, data, busy, tx), not the camera module's aliases.
    diag_uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_tx (
        .clk  (clk),
        .rst_n(rst_n),
        .start(tx_start),
        .data (tx_byte),
        .busy (tx_busy),
        .tx   (uart_tx)
    );

endmodule

