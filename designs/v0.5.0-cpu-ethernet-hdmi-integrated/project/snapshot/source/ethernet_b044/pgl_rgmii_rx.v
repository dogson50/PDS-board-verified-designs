//------------------------------------------------------------------------------
// PGL200Pro RGMII receive front-end for A047_PC_ETH_BROADCAST.
//
// This is the receive half of the vendor 1G RGMII interface example.  It
// converts the RTL8211F DDR nibble stream into one GMII byte per rising edge
// of the recovered 125 MHz clock.  The downstream packet parser deliberately
// accepts only the fixed, no-VLAN IPv4/UDP format used by pc_video_sender.py.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module pgl_rgmii_rx #(
    parameter integer USE_REGIONAL_CLK = 0,
    parameter integer USE_IO_CAPTURE_CLK = 0,
    parameter integer USE_RAW_IO_CAPTURE_CLK = 0,
    parameter integer BYPASS_INPUT_DELAY = 0,
    parameter integer USE_RX_CLOCK_DELAY = 0,
    parameter integer USE_RX_PLL = 0,
    parameter integer USE_FEEDBACK_PLL = 0,
    // Fixed settings can use PARAMETER; PORT remains available for surveys.
    parameter DELAY_STEP_SEL = "PORT",
    parameter [7:0] RX_CLOCK_DELAY_TAPS = 8'h40,
    parameter [7:0] DELAY_STEP = 8'hF7,
    // Independent control-lane override.  The default preserves the
    // historical uniform-delay implementation and makes the RGMII control
    // eye independently scannable without changing the data lanes.
    parameter [7:0] DELAY_STEP_CTRL = DELAY_STEP,
    parameter [7:0] DELAY_STEP_D0 = DELAY_STEP,
    parameter [7:0] DELAY_STEP_D1 = DELAY_STEP,
    // Optional per-lane override for controlled eye-margin experiments.
    // The default preserves the original uniform-delay implementation.
    parameter [7:0] DELAY_STEP_D2 = DELAY_STEP,
    parameter [7:0] DELAY_STEP_D3 = DELAY_STEP
)(
    input  wire       rst_n,
    input  wire       rgmii_rxc,
    input  wire       rgmii_rxctrl,
    input  wire [3:0] rgmii_rxd,
    input  wire [7:0] delay_step_ctrl_runtime,
    input  wire [7:0] delay_step_d0_runtime,
    input  wire [7:0] delay_step_d1_runtime,
    input  wire [7:0] delay_step_d2_runtime,
    input  wire [7:0] delay_step_d3_runtime,
    output wire       rx_clk,
    output wire       rx_pll_locked,
    output reg        rx_valid,
    output reg        rx_error,
    output reg [7:0]  rx_data
);

    wire       rx_ctl_ibuf;
    wire       rx_ctl_delayed;
    wire [3:0] rx_data_ibuf;
    wire [3:0] rx_data_delayed;
    wire       ctl_rise;
    wire       ctl_fall;
    wire [7:0] gmii_data;
    wire capture_clk;
    wire rx_clock_source;
    wire feedback_clk = USE_RAW_IO_CAPTURE_CLK ? rx_clk : capture_clk;
    wire [7:0] delay_step_gray = DELAY_STEP ^ {1'b0, DELAY_STEP[7:1]};
    wire [7:0] delay_step_gray_ctrl =
        delay_step_ctrl_runtime ^ {1'b0, delay_step_ctrl_runtime[7:1]};
    wire [7:0] delay_step_gray_d0 =
        delay_step_d0_runtime ^ {1'b0, delay_step_d0_runtime[7:1]};
    wire [7:0] delay_step_gray_d1 =
        delay_step_d1_runtime ^ {1'b0, delay_step_d1_runtime[7:1]};
    wire [7:0] delay_step_gray_d2 =
        delay_step_d2_runtime ^ {1'b0, delay_step_d2_runtime[7:1]};
    wire [7:0] delay_step_gray_d3 =
        delay_step_d3_runtime ^ {1'b0, delay_step_d3_runtime[7:1]};

    generate if (USE_RX_PLL && USE_FEEDBACK_PLL) begin : g_rx_feedback_pll
        // A153 raw IO capture follows PHY RXC; feedback stays on the legal
        // regional PLL fabric tree. Both clocks remain related and the
        // falling-edge handoff must be timed, never async-false-pathed.
        rx_feedback_clock u_rx_pll(.clkin1(rgmii_rxc),.clkfb(feedback_clk),
                                  .clkout0(rx_clock_source),.lock(rx_pll_locked));
    end else if (USE_RX_PLL) begin : g_rx_pll
        // A138: vendor top-level PLL chain, validated by the independent
        // A137 packet survey and600k exact packets at target bandwidth.
        // Fixed PLL phase is5/64 of the RX period, not90degrees.
        ref_clock u_rx_pll (.clkin1(rgmii_rxc),.clkout0(rx_clock_source),.lock(rx_pll_locked));
    end else if (USE_RX_CLOCK_DELAY) begin : g_rx_clock_delay
        // A134: PHY RX-ID is OFF. Insert one fixed delay in the recovered
        // clock path rather than delaying every data pin. Binary taps are
        // converted to the primitive's Gray encoding. PDS must validate this
        // input-delay-to-regional-clock route and both setup/hold corners.
        wire rxc_ibuf;
        localparam [7:0] CLOCK_GRAY = RX_CLOCK_DELAY_TAPS ^ (RX_CLOCK_DELAY_TAPS >> 1);
        GTP_INBUF #(.IOSTANDARD("LVCMOS33"), .TERM_DDR()) u_rxc_ibuf (
            .I(rgmii_rxc), .O(rxc_ibuf));
        GTP_IODELAY_E2 #(.DELAY_STEP_VALUE(CLOCK_GRAY),
            .DELAY_STEP_SEL("PARAMETER"), .TDELAY_EN("FALSE")) u_rxc_delay (
            .DI(rxc_ibuf), .DO(rx_clock_source), .DELAY_STEP(CLOCK_GRAY),
            .DELAY_SEL(1'b1), .EN_N(1'b0));
    end else begin : g_rx_clock_direct
        assign rx_clock_source = rgmii_rxc;
    end endgenerate
    generate if (!USE_RX_PLL) begin : g_no_pll_status
        assign rx_pll_locked=1'b1;
    end endgenerate

    // The board/vendor example clocks the receive IDDRs from the recovered
    // RGMII clock. Keep this topology local to the I/O bank.
    generate if (USE_REGIONAL_CLK) begin : g_regional_clk
        // A131: keep the small recovered-clock island local to the RX bank.
        // The packet CDC leaves parser/W0 on the independent reference clock.
        GTP_CLKBUFR u_rgmii_rx_clk (.CLKIN(rx_clock_source), .CLKOUT(rx_clk));
    end else begin : g_global_clk
        GTP_CLKBUFG u_rgmii_rx_clk (.CLKIN(rx_clock_source), .CLKOUT(rx_clk));
    end endgenerate

    generate if (USE_IO_CAPTURE_CLK) begin : g_io_capture_clk
        // Raw mode samples with actual PHY edges, without regenerated PLL
        // duty distortion. The regional PLL tree only clocks fabric logic.
        GTP_IOCLKBUF #(.GATE_EN("FALSE")) u_rx_ioclk (
            .CLKIN(USE_RAW_IO_CAPTURE_CLK ? rgmii_rxc : rx_clock_source),
            .CLKOUT(capture_clk), .DI(1'b1));
    end else begin : g_shared_capture_clk
        assign capture_clk = rx_clk;
    end endgenerate

    GTP_INBUF #(
        .IOSTANDARD("LVCMOS33"),
        .TERM_DDR()
    ) u_rx_ctl_ibuf (
        .O (rx_ctl_ibuf),
        .I (rgmii_rxctrl)
    );

    generate if (BYPASS_INPUT_DELAY) begin : g_ctl_direct
        assign rx_ctl_delayed = rx_ctl_ibuf;
    end else begin : g_ctl_delay
    GTP_IODELAY_E2 #(
        .DELAY_STEP_VALUE(DELAY_STEP_CTRL ^ (DELAY_STEP_CTRL >> 1)),
        .DELAY_STEP_SEL  (DELAY_STEP_SEL),
        .TDELAY_EN       ("FALSE")
    ) u_rx_ctl_delay (
        .DELAY_STEP (delay_step_gray_ctrl),
        .DO         (rx_ctl_delayed),
        .DELAY_SEL  (1'b1),
        .DI         (rx_ctl_ibuf),
        .EN_N       (1'b0)
    );
    end endgenerate

    GTP_IDDR_E1 #(
        .GRS_EN   ("TRUE"),
        .IDDR_MODE("SAME_PIPELINED"),
        .RS_TYPE  ("SYNC_RESET")
    ) u_rx_ctl_iddr (
        .Q0  (ctl_rise),
        .Q1  (ctl_fall),
        .CE  (1'b1),
        .CLK (capture_clk),
        .D   (rx_ctl_delayed),
        .RS  (1'b0)
    );

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_rx_data
            GTP_INBUF #(
                .IOSTANDARD("LVCMOS33"),
                .TERM_DDR()
            ) u_rx_data_ibuf (
                .O (rx_data_ibuf[i]),
                .I (rgmii_rxd[i])
            );

            if (BYPASS_INPUT_DELAY) begin : g_rx_data_direct
                assign rx_data_delayed[i] = rx_data_ibuf[i];
            end else if (i == 0) begin : g_rx_data_d0_delay
                GTP_IODELAY_E2 #(
                    .DELAY_STEP_VALUE(DELAY_STEP_D0 ^ (DELAY_STEP_D0 >> 1)),
                    .DELAY_STEP_SEL  (DELAY_STEP_SEL),
                    .TDELAY_EN       ("FALSE")
                ) u_rx_data_delay (
                    .DELAY_STEP (delay_step_gray_d0),
                    .DO         (rx_data_delayed[i]),
                    .DELAY_SEL  (1'b1),
                    .DI         (rx_data_ibuf[i]),
                    .EN_N       (1'b0)
                );
            end else if (i == 1) begin : g_rx_data_d1_delay
                GTP_IODELAY_E2 #(
                    .DELAY_STEP_VALUE(DELAY_STEP_D1 ^ (DELAY_STEP_D1 >> 1)),
                    .DELAY_STEP_SEL  (DELAY_STEP_SEL),
                    .TDELAY_EN       ("FALSE")
                ) u_rx_data_delay (
                    .DELAY_STEP (delay_step_gray_d1),
                    .DO         (rx_data_delayed[i]),
                    .DELAY_SEL  (1'b1),
                    .DI         (rx_data_ibuf[i]),
                    .EN_N       (1'b0)
                );
            end else if (i == 2) begin : g_rx_data_d2_delay
                GTP_IODELAY_E2 #(
                    .DELAY_STEP_VALUE(DELAY_STEP_D2 ^ (DELAY_STEP_D2 >> 1)),
                    .DELAY_STEP_SEL  (DELAY_STEP_SEL),
                    .TDELAY_EN       ("FALSE")
                ) u_rx_data_delay (
                    .DELAY_STEP (delay_step_gray_d2),
                    .DO         (rx_data_delayed[i]),
                    .DELAY_SEL  (1'b1),
                    .DI         (rx_data_ibuf[i]),
                    .EN_N       (1'b0)
                );
            end else if (i == 3) begin : g_rx_data_d3_delay
                GTP_IODELAY_E2 #(
                    .DELAY_STEP_VALUE(DELAY_STEP_D3 ^ (DELAY_STEP_D3 >> 1)),
                    .DELAY_STEP_SEL  (DELAY_STEP_SEL),
                    .TDELAY_EN       ("FALSE")
                ) u_rx_data_delay (
                    .DELAY_STEP (delay_step_gray_d3),
                    .DO         (rx_data_delayed[i]),
                    .DELAY_SEL  (1'b1),
                    .DI         (rx_data_ibuf[i]),
                    .EN_N       (1'b0)
                );
            end else begin : g_rx_data_uniform_delay
                GTP_IODELAY_E2 #(
                    .DELAY_STEP_VALUE(DELAY_STEP ^ (DELAY_STEP >> 1)),
                    .DELAY_STEP_SEL  (DELAY_STEP_SEL),
                    .TDELAY_EN       ("FALSE")
                ) u_rx_data_delay (
                    .DELAY_STEP (delay_step_gray),
                    .DO         (rx_data_delayed[i]),
                    .DELAY_SEL  (1'b1),
                    .DI         (rx_data_ibuf[i]),
                    .EN_N       (1'b0)
                );
            end

            GTP_IDDR_E1 #(
                .GRS_EN   ("TRUE"),
                .IDDR_MODE("SAME_PIPELINED"),
                .RS_TYPE  ("ASYNC_RESET")
            ) u_rx_data_iddr (
                .Q0  (gmii_data[i]),
                .Q1  (gmii_data[i+4]),
                .CE  (1'b1),
                .CLK (capture_clk),
                .D   (rx_data_delayed[i]),
                // Validity and packet state reset in fabric; raw IO captures continuously.
                .RS  (1'b0)
            );

        end
    endgenerate

    generate if (USE_IO_CAPTURE_CLK) begin : g_half_cycle_handoff
    always @(negedge rx_clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
            rx_data  <= 8'h00;
        end else begin
            rx_valid <= ctl_rise;
            rx_error <= ctl_rise & (ctl_rise ^ ctl_fall);
            rx_data  <= gmii_data;
        end
    end
    end else begin : g_shared_handoff
    always @(posedge rx_clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
            rx_data  <= 8'h00;
        end else begin
            rx_valid <= ctl_rise;
            rx_error <= ctl_rise & (ctl_rise ^ ctl_fall);
            rx_data  <= gmii_data;
        end
    end
    end endgenerate

endmodule
