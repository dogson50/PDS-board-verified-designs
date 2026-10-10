`timescale 1ns/1ps
// Experimental ONLY. Feedback must come from the actual RX global clock,
// after its buffer/tree, rather than from the unbuffered PLL output.
// A147: UG041001 pp38/51: IDIV=MDIV=1 gives PFD=125MHz, requiring HIGH.
// VCO=125*8*1/1=1000MHz; CLKOUT0=125MHz. Feedback-output phase remains0.
// Tests the tracking hypothesis; it does not establish an electrical cause.
// Parameter/functional-model validity is not placed-clock/PVT signoff.
module rx_feedback_clock(input clkin1,clkfb,output clkout0,lock);
    GTP_GPLL #(.CLKIN_FREQ(125.0),.LOCK_MODE(0),
        .STATIC_RATIOI(1),.STATIC_RATIOM(1),.STATIC_RATIO0(8.0),
        .STATIC_RATIOF(20.0),.STATIC_DUTY0(8),.STATIC_DUTYF(20),
        .STATIC_PHASE(0),.STATIC_PHASE0(0),.STATIC_CPHASE0(0),
        .INTERNAL_FB("DISABLE"),.EXTERNAL_FB("CLKOUT0"),.BANDWIDTH("HIGH")) pll(
        .CLKIN1(clkin1),.CLKIN2(1'b0),.CLKIN_SEL(1'b0),.CLKFB(clkfb),
        .CLKOUT0(clkout0),.LOCK(lock),
        .DPS_CLK(1'b0),.DPS_EN(1'b0),.DPS_DIR(1'b0),
        .CLKOUT0_SYN(1'b0),.CLKOUT1_SYN(1'b0),.CLKOUT2_SYN(1'b0),
        .CLKOUT3_SYN(1'b0),.CLKOUT4_SYN(1'b0),.CLKOUT5_SYN(1'b0),
        .CLKOUT6_SYN(1'b0),.CLKOUTF_SYN(1'b0),.PLL_PWD(1'b0),.RST(1'b0),
        .APB_CLK(1'b0),.APB_RST_N(1'b0),.APB_ADDR(5'd0),
        .APB_SEL(1'b0),.APB_EN(1'b0),.APB_WRITE(1'b0),.APB_WDATA(16'd0));
endmodule
