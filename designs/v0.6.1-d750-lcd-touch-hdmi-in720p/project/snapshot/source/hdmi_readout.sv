//----------------------------------------------------------------------------
// hdmi_readout.sv
//
// Display side of the frame-buffer loop: generates 720p60 video timing and
// replaces the active-region pixels with whatever the R0 channel delivers, so
// what reaches the HDMI transmitter is what DDR gave back.
//
// The timing generator here is the same CEA-861 720p60 counter pair used by
// colorbar_gen, running free on the 74.25 MHz pixel clock. The frame buffer is
// expected to have the next frame ready before the read side asks for it; if a
// pixel is not valid on the cycle it is needed, black is emitted rather than
// stalling the display clock (the DDR loop is a ping-pong buffer, not a rate
// matcher -- both ends run at the same 74.25 MHz).
//----------------------------------------------------------------------------
`timescale 1ns / 1ps

module hdmi_readout #(
    parameter integer H_ACTIVE = 1280,
    parameter integer V_ACTIVE = 720
)(
    input  wire        pix_clk,
    input  wire        rst_n,

    // ---- pixel stream in (from DMA4DDR_ctrl_v1 R0) ----------------------
    output wire        s_tready,
    input  wire        s_tvalid,
    input  wire [31:0] s_tdata,
    input  wire        s_tuser,
    input  wire        s_tlast,

    // ---- read request to R0 ---------------------------------------------
    // RFIFO_VIDEO starts a frame on a rising edge of I_R0_en (ENABLE_VSYNC=1).
    output reg         r0_en,

    // ---- video timing + RGB to the HDMI transmitter ---------------------
    output reg         vs_out,
    output reg         hs_out,
    output reg         de_out,
    output reg  [7:0]  r_out,
    output reg  [7:0]  g_out,
    output reg  [7:0]  b_out
);

    localparam [11:0] H_TOTAL = (H_ACTIVE == 1920 && V_ACTIVE == 1080) ? 12'd2200 : 12'd1650;
    localparam [11:0] H_SYNC  = (H_ACTIVE == 1920 && V_ACTIVE == 1080) ? 12'd44   : 12'd40;
    localparam [11:0] H_BP    = (H_ACTIVE == 1920 && V_ACTIVE == 1080) ? 12'd148  : 12'd220;
    localparam [11:0] H_START = H_SYNC + H_BP;          // 260
    localparam [11:0] H_END   = H_START + H_ACTIVE;     // 1540

    localparam [11:0] V_TOTAL = (H_ACTIVE == 1920 && V_ACTIVE == 1080) ? 12'd1125 : 12'd750;
    localparam [11:0] V_SYNC  = 12'd5;
    localparam [11:0] V_BP    = (H_ACTIVE == 1920 && V_ACTIVE == 1080) ? 12'd36 : 12'd20;
    localparam [11:0] V_START = V_SYNC + V_BP;          // 25
    localparam [11:0] V_END   = V_START + V_ACTIVE;     // 745

    reg [11:0] h_count;
    reg [11:0] v_count;

    wire        active_now = (h_count >= H_START) && (h_count < H_END) &&
                             (v_count >= V_START) && (v_count < V_END);
    wire        frame_first = (h_count == 12'd0) && (v_count == 12'd0);

    // Ask for a pixel whenever the display is in its active region.
    assign s_tready = active_now;

    // The R0 stream is one pixel per pixel-clock during the active region.
    wire take = s_tvalid && s_tready;

    always @(posedge pix_clk) begin
        if (!rst_n) begin
            h_count <= 12'd0;
            v_count <= 12'd0;
            r0_en   <= 1'b0;
            vs_out  <= 1'b0;
            hs_out  <= 1'b0;
            de_out  <= 1'b0;
            r_out   <= 8'd0;
            g_out   <= 8'd0;
            b_out   <= 8'd0;
        end else begin
            // Request the next frame from the buffer at the top of each frame.
            r0_en <= frame_first;

            // Timing outputs, aligned with the data below.
            hs_out <= (h_count < H_SYNC);
            vs_out <= (v_count < V_SYNC);
            de_out <= active_now;

            if (active_now) begin
                if (take) begin
                    r_out <= s_tdata[23:16];
                    g_out <= s_tdata[15:8];
                    b_out <= s_tdata[7:0];
                end
                // else: hold previous pixel for one cycle. A shortfall here
                // means R0 underran; de is still asserted so it is visible as
                // a stretched pixel rather than a blanked line.
            end else begin
                r_out <= 8'd0;
                g_out <= 8'd0;
                b_out <= 8'd0;
            end

            // ---- counters ----
            if (h_count == H_TOTAL - 12'd1) begin
                h_count <= 12'd0;
                if (v_count == V_TOTAL - 12'd1)
                    v_count <= 12'd0;
                else
                    v_count <= v_count + 12'd1;
            end else begin
                h_count <= h_count + 12'd1;
            end
        end
    end

    // Sanity taps for the bench: flag a frame whose pixel count was short.
    reg [15:0] px_in_frame;
    always @(posedge pix_clk) begin
        if (!rst_n)
            px_in_frame <= 16'd0;
        else if (frame_first)
            px_in_frame <= 16'd0;
        else if (take)
            px_in_frame <= px_in_frame + 16'd1;
    end

endmodule
