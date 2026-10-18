//----------------------------------------------------------------------------
// colorbar_gen.sv
//
// 720p60 colourbar source, packaged as a streaming (AXIS-like) pixel source
// instead of the raw video timing that hdmi_loop.v emits.
//
// The pattern logic is lifted from source/hdmi_loop.v (eight vertical bars
// W Y C G M R B K, a 4-pixel white border, and a moving 64x64 inverted square
// that proves the stream is live rather than frozen). Only the output framing
// changed: the same pixels are emitted as tuser/tvalid/tdata/tlast so they can
// be pushed into DMA4DDR_ctrl_v1's W0 channel.
//
// tdata is 32 bits ({8'h00, R, G, B}). 32-bit pixels matter: sfifo's width
// ratio is an integer division, and 256/32 = 8 exactly, whereas a 24-bit pixel
// would give 256/24 = 10 and silently misalign the unpacked stream.
//
// Timing is CEA-861 720p60 (74.25 MHz pixel clock):
//   H_TOTAL 1650 / H_SYNC 40 / H_BP 220 / H_ACTIVE 1280
//   V_TOTAL  750 / V_SYNC  5 / V_BP  20 / V_ACTIVE  720
//----------------------------------------------------------------------------
`timescale 1ns / 1ps

module colorbar_gen #(
    parameter integer H_ACTIVE = 1280,
    parameter integer V_ACTIVE = 720
)(
    input  wire        pix_clk,
    input  wire        rst_n,        // pixel-domain reset, active low
    input  wire        enable,       // hold 0 to suppress the stream

    output reg         m_tuser,      // 1 on the first pixel of a frame
    output reg         m_tvalid,
    output reg  [31:0] m_tdata,
    output reg         m_tlast,

    // convenience timing taps, for constraints / debug
    output wire        vs_out,
    output wire        hs_out,
    output wire        de_out
);

    // CEA-861 720p60
    localparam [11:0] H_TOTAL = 12'd1650;
    localparam [11:0] H_SYNC  = 12'd40;
    localparam [11:0] H_BP    = 12'd220;
    localparam [11:0] H_START = H_SYNC + H_BP;          // 260
    localparam [11:0] H_END   = H_START + H_ACTIVE;     // 1540

    localparam [11:0] V_TOTAL = 12'd750;
    localparam [11:0] V_SYNC  = 12'd5;
    localparam [11:0] V_BP    = 12'd20;
    localparam [11:0] V_START = V_SYNC + V_BP;          // 25
    localparam [11:0] V_END   = V_START + V_ACTIVE;     // 745

    reg [11:0] h_count;
    reg [11:0] v_count;
    reg [5:0]  frame_div;
    reg [10:0] marker_x;
    reg        marker_dir;

    wire        active_now = (h_count >= H_START) && (h_count < H_END) &&
                             (v_count >= V_START) && (v_count < V_END);
    wire [10:0] active_x   = h_count - H_START;
    wire [9:0]  active_y   = v_count - V_START;

    wire        first_px   = active_now && (h_count == H_START) && (v_count == V_START);
    wire        last_px    = active_now && (h_count == H_END - 11'd1) && (v_count == V_END - 12'd1);

    // ---- eight vertical bars: W Y C G M R B K --------------------------
    reg [7:0] bar_r, bar_g, bar_b;

    always @(*) begin
        case (active_x[10:8])
            3'd0: begin bar_r=8'hff; bar_g=8'hff; bar_b=8'hff; end
            3'd1: begin bar_r=8'hff; bar_g=8'hff; bar_b=8'h00; end
            3'd2: begin bar_r=8'h00; bar_g=8'hff; bar_b=8'hff; end
            3'd3: begin bar_r=8'h00; bar_g=8'hff; bar_b=8'h00; end
            3'd4: begin bar_r=8'hff; bar_g=8'h00; bar_b=8'hff; end
            3'd5: begin bar_r=8'hff; bar_g=8'h00; bar_b=8'h00; end
            3'd6: begin bar_r=8'h00; bar_g=8'h00; bar_b=8'hff; end
            default: begin bar_r=8'h00; bar_g=8'h00; bar_b=8'h00; end
        endcase
    end

    // ---- pixel + timing -------------------------------------------------
    reg [7:0] r_px, g_px, b_px;

    always @(posedge pix_clk) begin
        if (!rst_n) begin
            h_count    <= 12'd0;
            v_count    <= 12'd0;
            frame_div  <= 6'd0;
            marker_x   <= 11'd0;
            marker_dir <= 1'b0;
            r_px       <= 8'd0;
            g_px       <= 8'd0;
            b_px       <= 8'd0;
            m_tuser    <= 1'b0;
            m_tvalid   <= 1'b0;
            m_tdata    <= 32'd0;
            m_tlast    <= 1'b0;
        end else begin
            // Values presented for the CURRENT cycle, sampled at the end of it.
            m_tvalid <= enable && active_now;
            m_tuser  <= enable && first_px;
            m_tlast  <= enable && last_px;

            if (active_now) begin
                // 4-pixel white border: proves every active-area edge is visible.
                if ((active_x < 11'd4) || (active_x >= H_ACTIVE-4) ||
                    (active_y < 10'd4) || (active_y >= V_ACTIVE-4)) begin
                    r_px <= 8'hff; g_px <= 8'hff; b_px <= 8'hff;
                end
                // Moving 64-wide inverted square: proves the stream is live.
                else if ((active_y >= 10'd620) && (active_y < 10'd684) &&
                         (active_x >= marker_x) && (active_x < marker_x + 11'd64)) begin
                    r_px <= ~bar_r; g_px <= ~bar_g; b_px <= ~bar_b;
                end else begin
                    r_px <= bar_r; g_px <= bar_g; b_px <= bar_b;
                end
            end else begin
                r_px <= 8'h00; g_px <= 8'h00; b_px <= 8'h00;
            end

            m_tdata <= {8'h00, r_px, g_px, b_px};

            // ---- counters ----
            if (h_count == H_TOTAL - 12'd1) begin
                h_count <= 12'd0;
                if (v_count == V_TOTAL - 12'd1) begin
                    v_count <= 12'd0;
                    // Move 8 pixels every two frames (~30 updates/s).
                    if (frame_div == 6'd1) begin
                        frame_div <= 6'd0;
                        if (!marker_dir) begin
                            if (marker_x >= 11'd1208) begin
                                marker_x   <= 11'd1208;
                                marker_dir <= 1'b1;
                            end else begin
                                marker_x <= marker_x + 11'd8;
                            end
                        end else begin
                            if (marker_x <= 11'd8) begin
                                marker_x   <= 11'd0;
                                marker_dir <= 1'b0;
                            end else begin
                                marker_x <= marker_x - 11'd8;
                            end
                        end
                    end else begin
                        frame_div <= frame_div + 6'd1;
                    end
                end else begin
                    v_count <= v_count + 12'd1;
                end
            end else begin
                h_count <= h_count + 12'd1;
            end
        end
    end

    // Registered timing taps, aligned with the stream above.
    reg vs_r, hs_r, de_r;
    always @(posedge pix_clk) begin
        if (!rst_n) begin
            vs_r <= 1'b0; hs_r <= 1'b0; de_r <= 1'b0;
        end else begin
            vs_r <= (v_count < V_SYNC);
            hs_r <= (h_count < H_SYNC);
            de_r <= active_now;
        end
    end
    assign vs_out = vs_r;
    assign hs_out = hs_r;
    assign de_out = de_r;

endmodule
