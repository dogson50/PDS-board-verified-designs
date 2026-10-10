// Accepted-stream observer only. No R0-ready output or DDR interface.
`timescale 1ns/1ps
module ethernet_r0_return #(
    parameter integer H_ACTIVE=1280,V_ACTIVE=720,FIFO_ADDR_WIDTH=18,
    parameter integer MAX_PAYLOAD_BYTES=1400, TX_IFG_CYCLES=12
)(
    input wire pix_clk,pix_rst_n,tx_clk,tx_rst_n,phy_ready,
    input wire r0_tvalid,r0_tready,r0_tuser,r0_tlast,
    input wire [31:0] r0_tdata,r0_frame_sequence,
    input wire r0_frame_sequence_valid,
    output wire phy_txc,phy_txctrl,
    output wire [3:0] phy_txd,
    output wire [31:0] accepted_pixel_count,accepted_frame_count,selected_complete_count,
    output wire [31:0] dropped_frame_count,overflow_count,fifo_high_water,
    output wire [31:0] packet_count,frame_count,drop_count
);
    wire tv,tr,tu,tl;
    wire [31:0] td;
    r0_mirror_tap #(.H_ACTIVE(H_ACTIVE),.V_ACTIVE(V_ACTIVE),
        .FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH),.USE_FRAME_SEQUENCE(1),.USE_PHY_READY(1)) u_tap (
        .pix_clk(pix_clk),.pix_rst_n(pix_rst_n),.tx_clk(tx_clk),.tx_rst_n(tx_rst_n),.phy_ready(phy_ready),
        .r0_tvalid(r0_tvalid),.r0_tready(r0_tready),.r0_tuser(r0_tuser),
        .r0_tlast(r0_tlast),.r0_tdata(r0_tdata),
        .r0_frame_sequence(r0_frame_sequence),.r0_frame_sequence_valid(r0_frame_sequence_valid),
        .tx_tvalid(tv),.tx_tready(tr),.tx_tuser(tu),.tx_tlast(tl),.tx_tdata(td),
        .accepted_pixel_count(accepted_pixel_count),.accepted_frame_count(accepted_frame_count),
        .selected_complete_count(selected_complete_count),.dropped_frame_count(dropped_frame_count),
        .overflow_count(overflow_count),.fifo_high_water(fifo_high_water)
    );
    pgl_rgmii_r0_mirror_tx #(.MANAGE_PHY(0),.H_ACTIVE(H_ACTIVE),.V_ACTIVE(V_ACTIVE),
        .MAX_PAYLOAD_BYTES(MAX_PAYLOAD_BYTES),.FRAME_PERIOD_CYCLES(1),
        .TX_IFG_CYCLES(TX_IFG_CYCLES),
        .SRC_IP(32'hA9FE5202),.DST_IP(32'hA9FE5294)) u_tx (
        .tx_clk(tx_clk),.rst_n(tx_rst_n),.enable(phy_ready),.phy_ready_external(phy_ready),
        .s_tvalid(tv),.s_tready(tr),.s_tuser(tu),.s_tlast(tl),.s_tdata(td),
        .rgmii_txc(phy_txc),.rgmii_txctrl(phy_txctrl),.rgmii_txd(phy_txd),
        .phy_mdc(),.phy_mdio(),.r1_read_enable(),
        .packet_count(packet_count),.frame_count(frame_count),.drop_count(drop_count),
        .phy_diag_status(),.phy_id1(),.phy_id2(),.phy_bmsr(),.phy_delay_tx(),.phy_delay_rx()
    );
endmodule
