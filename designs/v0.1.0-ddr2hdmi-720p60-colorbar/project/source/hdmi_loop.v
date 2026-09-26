`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Pangu 200 Pro+ HDMI acceptance test
// Fixed mode: 1280x720 @ 60 Hz, 74.25 MHz pixel clock
// Source: FPGA generated bars; no camera, DDR3, HDMI input, or Ethernet required.
//////////////////////////////////////////////////////////////////////////////////
module hdmi_loop(
    input  wire       sys_clk,       // 27 MHz
    output wire       rstn_out,
    output wire       hd_scl,
    inout  wire       hd_sda,
    output wire       led_int,

    output wire       pixclk_out,
    output reg        vs_out,
    output reg        hs_out,
    output reg        de_out,
    output reg [7:0]  r_out,
    output reg [7:0]  g_out,
    output reg [7:0]  b_out
);

    // CEA-861 720p60 timing (positive HS/VS)
    localparam [11:0] H_TOTAL  = 12'd1650;
    localparam [11:0] H_SYNC   = 12'd40;
    localparam [11:0] H_BP     = 12'd220;
    localparam [11:0] H_ACTIVE = 12'd1280;
    localparam [11:0] H_START  = H_SYNC + H_BP; // 260
    localparam [11:0] H_END    = H_START + H_ACTIVE; // 1540

    localparam [11:0] V_TOTAL  = 12'd750;
    localparam [11:0] V_SYNC   = 12'd5;
    localparam [11:0] V_BP     = 12'd20;
    localparam [11:0] V_ACTIVE = 12'd720;
    localparam [11:0] V_START  = V_SYNC + V_BP; // 25
    localparam [11:0] V_END    = V_START + V_ACTIVE; // 745

    wire pix_clk;
    wire cfg_clk;
    wire clk_25m_unused;
    wire pll_locked;

    // PDS 2025.2 PLL: 27 MHz -> 74.25 MHz / 10 MHz / 25 MHz
    pll u_pll (
        .clkin1  (sys_clk),
        .clkout0 (pix_clk),
        .clkout1 (cfg_clk),
        .clkout2 (clk_25m_unused),
        .lock    (pll_locked)
    );

    assign pixclk_out = pix_clk;

    // Release the external MS7210 after 1 ms at 10 MHz.
    reg [15:0] reset_count;
    always @(posedge cfg_clk or negedge pll_locked) begin
        if (!pll_locked)
            reset_count <= 16'd0;
        else if (reset_count < 16'd10000)
            reset_count <= reset_count + 1'b1;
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
    assign led_int = tx_init_done;

    // Pixel-domain power-on reset.  It is generated locally from PLL lock so the
    // 10 MHz MS7210 reset is never used as an asynchronous reset in the
    // 74.25 MHz video domain.
    reg [7:0] pix_por_count;
    always @(posedge pix_clk or negedge pll_locked) begin
        if (!pll_locked)
            pix_por_count <= 8'd0;
        else if (!pix_por_count[7])
            pix_por_count <= pix_por_count + 1'b1;
    end
    wire pix_reset_n = pix_por_count[7];

    reg [11:0] h_count;
    reg [11:0] v_count;
    reg [5:0]  frame_div;
    reg [10:0] marker_x;
    reg        marker_dir;

    wire active_now = (h_count >= H_START) && (h_count < H_END) &&
                      (v_count >= V_START) && (v_count < V_END);
    wire [10:0] active_x = h_count - H_START;
    wire [9:0]  active_y = v_count - V_START;

    reg [7:0] bar_r;
    reg [7:0] bar_g;
    reg [7:0] bar_b;

    // Eight unambiguous vertical bars: W Y C G M R B K.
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

    always @(posedge pix_clk) begin
        if (!pix_reset_n) begin
            h_count    <= 12'd0;
            v_count    <= 12'd0;
            frame_div  <= 6'd0;
            marker_x   <= 11'd0;
            marker_dir <= 1'b0;
            hs_out     <= 1'b0;
            vs_out     <= 1'b0;
            de_out     <= 1'b0;
            r_out      <= 8'd0;
            g_out      <= 8'd0;
            b_out      <= 8'd0;
        end else begin
            // Timing outputs are aligned to the RGB data generated below.
            hs_out <= (h_count < H_SYNC);
            vs_out <= (v_count < V_SYNC);
            de_out <= active_now;

            if (active_now) begin
                // 4-pixel white border proves all active-area edges are visible.
                if ((active_x < 11'd4) || (active_x >= 11'd1276) ||
                    (active_y < 10'd4) || (active_y >= 10'd716)) begin
                    r_out <= 8'hff;
                    g_out <= 8'hff;
                    b_out <= 8'hff;
                end
                // Moving 64x64 inverted square proves the stream is live, not frozen.
                else if ((active_y >= 10'd620) && (active_y < 10'd684) &&
                         (active_x >= marker_x) && (active_x < marker_x + 11'd64)) begin
                    r_out <= ~bar_r;
                    g_out <= ~bar_g;
                    b_out <= ~bar_b;
                end else begin
                    r_out <= bar_r;
                    g_out <= bar_g;
                    b_out <= bar_b;
                end
            end else begin
                r_out <= 8'h00;
                g_out <= 8'h00;
                b_out <= 8'h00;
            end

            if (h_count == H_TOTAL - 1'b1) begin
                h_count <= 12'd0;
                if (v_count == V_TOTAL - 1'b1) begin
                    v_count <= 12'd0;
                    // Move by 8 pixels every two frames (~30 updates/s).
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
                        frame_div <= frame_div + 1'b1;
                    end
                end else begin
                    v_count <= v_count + 1'b1;
                end
            end else begin
                h_count <= h_count + 1'b1;
            end
        end
    end

    wire unused_clk = clk_25m_unused;

endmodule
