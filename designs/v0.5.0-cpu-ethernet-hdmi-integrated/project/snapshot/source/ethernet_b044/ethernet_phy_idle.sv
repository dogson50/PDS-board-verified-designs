// B013: deterministic idle on the unused RGMII transmit pins.
// ref_clk is the existing 125-MHz board reference; no new PLL/DDR reader.
`timescale 1ns/1ps
module ethernet_phy_idle (
    input wire ref_clk,
    output wire phy_txc,
    output wire phy_txctrl,
    output wire [3:0] phy_txd
);
    assign phy_txctrl = 1'b0;
    assign phy_txd = 4'b0000;
    GTP_ODDR_E1 #(
        .GRS_EN("TRUE"), .ODDR_MODE("SAME_EDGE"), .RS_TYPE("ASYNC_RESET")
    ) u_txc_oddr (
        .Q(phy_txc), .D0(1'b1), .D1(1'b0),
        .CLK(ref_clk), .CE(1'b1), .RS(1'b0)
    );
endmodule
