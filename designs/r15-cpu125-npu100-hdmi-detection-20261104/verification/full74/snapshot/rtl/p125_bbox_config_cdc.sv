// Exact specialization used by the overlay; independent CDC synthesis gate.
module p125_bbox_config_cdc (
    input wire cfg_clk,cfg_rst_n,wr_valid_i,
    output wire wr_ready_o,
    input wire [73:0] wr_payload_i,
    input wire pix_clk,pix_rst_n,
    output wire rd_valid_o,
    input wire rd_ready_i,
    output wire [73:0] rd_payload_o,
    output wire rd_empty_o
);
    axi_cdc_channel #(.WIDTH(74),.FIFO_ADDR_WIDTH(3)) config_cdc (
        .wr_clk_i(cfg_clk),.wr_rst_n_i(cfg_rst_n),.wr_valid_i(wr_valid_i),
        .wr_ready_o(wr_ready_o),.wr_payload_i(wr_payload_i),
        .rd_clk_i(pix_clk),.rd_rst_n_i(pix_rst_n),.rd_valid_o(rd_valid_o),
        .rd_ready_i(rd_ready_i),.rd_payload_o(rd_payload_o),.rd_empty_o(rd_empty_o)
    );
endmodule
