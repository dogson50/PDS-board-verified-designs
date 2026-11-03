`timescale 1ns/1ps
// Drop-in readout replacement: DDR ready/request timing is unchanged.
module p125_hdmi_readout_bbox #(
    parameter integer MAX_BOXES=64, BORDER=2,
    parameter [23:0] BOX_RGB=24'h00ff00
)(
    input wire pix_clk, pix_rst_n, cfg_clk, cfg_rst_n,
    input wire cfg_valid_i,
    output wire cfg_ready_o,
    input wire [7:0] cfg_addr_i,
    input wire [31:0] cfg_data_i,
    output wire [31:0] cfg_rdata_o,
    output wire cfg_error_o,
    output wire s_tready,
    input wire s_tvalid,
    input wire [31:0] s_tdata,
    input wire s_tuser, s_tlast,
    output wire r0_en, vs_out, hs_out, de_out,
    output wire [7:0] r_out, g_out, b_out
);
    wire vs,hs,de;
    wire [23:0] rgb;
    hdmi_readout u_readout (
        .pix_clk(pix_clk),.rst_n(pix_rst_n),
        .s_tready(s_tready),.s_tvalid(s_tvalid),.s_tdata(s_tdata),
        .s_tuser(s_tuser),.s_tlast(s_tlast),.r0_en(r0_en),
        .vs_out(vs),.hs_out(hs),.de_out(de),
        .r_out(rgb[23:16]),.g_out(rgb[15:8]),.b_out(rgb[7:0])
    );
    p125_hdmi_bbox_overlay #(.MAX_BOXES(MAX_BOXES),.BORDER(BORDER),.BOX_RGB(BOX_RGB)) u_overlay (
        .cfg_clk(cfg_clk),.cfg_rst_n(cfg_rst_n),.cfg_valid_i(cfg_valid_i),
        .cfg_ready_o(cfg_ready_o),.cfg_addr_i(cfg_addr_i),.cfg_data_i(cfg_data_i),
        .cfg_rdata_o(cfg_rdata_o),.cfg_error_o(cfg_error_o),
        .pix_clk(pix_clk),.pix_rst_n(pix_rst_n),
        .vs_i(vs),.hs_i(hs),.de_i(de),.rgb_i(rgb),
        .vs_o(vs_out),.hs_o(hs_out),.de_o(de_out),.rgb_o({r_out,g_out,b_out})
    );
endmodule
