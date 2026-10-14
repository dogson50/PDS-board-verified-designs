`timescale 1ns/1ps
// Focused wrapper regression: uncached I/D AR payloads must survive the
// source-side handshake until the downstream AXI endpoint accepts them.
module tb_l2_axi_unified_line;
  reg clk=0,rst=1; always #5 clk=~clk;
  wire clk_i=clk, rst_i=rst;
  reg s_i_awvalid_i=0; wire s_i_awready_o; reg [31:0] s_i_awaddr_i=0; reg [3:0] s_i_awid_i=0; reg [7:0] s_i_awlen_i=0; reg [2:0] s_i_awsize_i=0; reg [1:0] s_i_awburst_i=0; reg s_i_awlock_i=0; reg [3:0] s_i_awcache_i=0; reg [2:0] s_i_awprot_i=0; reg [3:0] s_i_awqos_i=0,s_i_awregion_i=0;
  reg s_i_wvalid_i=0; wire s_i_wready_o; reg [31:0] s_i_wdata_i=0; reg [3:0] s_i_wstrb_i=0; reg s_i_wlast_i=0; wire s_i_bvalid_o; reg s_i_bready_i=1; wire [1:0] s_i_bresp_o; wire [3:0] s_i_bid_o;
  reg s_i_arvalid_i=0; wire s_i_arready_o; reg [31:0] s_i_araddr_i=0; reg [3:0] s_i_arid_i=0; reg [7:0] s_i_arlen_i=0; reg [2:0] s_i_arsize_i=2; reg [1:0] s_i_arburst_i=1; reg s_i_arlock_i=0; reg [3:0] s_i_arcache_i=0; reg [2:0] s_i_arprot_i=0; reg [3:0] s_i_arqos_i=0,s_i_arregion_i=0; wire s_i_rvalid_o; reg s_i_rready_i=1; wire [31:0] s_i_rdata_o; wire [1:0] s_i_rresp_o; wire [3:0] s_i_rid_o; wire s_i_rlast_o;
  reg s_d_awvalid_i=0; wire s_d_awready_o; reg [31:0] s_d_awaddr_i=0; reg [3:0] s_d_awid_i=0; reg [7:0] s_d_awlen_i=0; reg [2:0] s_d_awsize_i=2; reg [1:0] s_d_awburst_i=1; reg s_d_awlock_i=0; reg [3:0] s_d_awcache_i=0; reg [2:0] s_d_awprot_i=0; reg [3:0] s_d_awqos_i=0,s_d_awregion_i=0;
  reg s_d_wvalid_i=0; wire s_d_wready_o; reg [31:0] s_d_wdata_i=0; reg [3:0] s_d_wstrb_i=0; reg s_d_wlast_i=0; wire s_d_bvalid_o; reg s_d_bready_i=1; wire [1:0] s_d_bresp_o; wire [3:0] s_d_bid_o;
  reg s_d_arvalid_i=0; wire s_d_arready_o; reg [31:0] s_d_araddr_i=0; reg [3:0] s_d_arid_i=0; reg [7:0] s_d_arlen_i=0; reg [2:0] s_d_arsize_i=2; reg [1:0] s_d_arburst_i=1; reg s_d_arlock_i=0; reg [3:0] s_d_arcache_i=0; reg [2:0] s_d_arprot_i=0; reg [3:0] s_d_arqos_i=0,s_d_arregion_i=0; wire s_d_rvalid_o; reg s_d_rready_i=1; wire [31:0] s_d_rdata_o; wire [1:0] s_d_rresp_o; wire [3:0] s_d_rid_o; wire s_d_rlast_o;
  wire m_i_awvalid_o; reg m_i_awready_i=0; wire [31:0] m_i_awaddr_o; wire [3:0] m_i_awid_o; wire [7:0] m_i_awlen_o; wire [2:0] m_i_awsize_o; wire [1:0] m_i_awburst_o; wire m_i_awlock_o; wire [3:0] m_i_awcache_o; wire [2:0] m_i_awprot_o; wire [3:0] m_i_awqos_o,m_i_awregion_o; wire m_i_wvalid_o; reg m_i_wready_i=0; wire [31:0] m_i_wdata_o; wire [3:0] m_i_wstrb_o; wire m_i_wlast_o; reg m_i_bvalid_i=0; wire m_i_bready_o; reg [1:0] m_i_bresp_i=0; reg [3:0] m_i_bid_i=0; wire m_i_arvalid_o; reg m_i_arready_i=0; wire [31:0] m_i_araddr_o; wire [3:0] m_i_arid_o; wire [7:0] m_i_arlen_o; wire [2:0] m_i_arsize_o; wire [1:0] m_i_arburst_o; wire m_i_arlock_o; wire [3:0] m_i_arcache_o; wire [2:0] m_i_arprot_o; wire [3:0] m_i_arqos_o,m_i_arregion_o; reg m_i_rvalid_i=0; wire m_i_rready_o; reg [31:0] m_i_rdata_i=0; reg [1:0] m_i_rresp_i=0; reg [3:0] m_i_rid_i=0; reg m_i_rlast_i=0;
  wire m_d_awvalid_o; reg m_d_awready_i=0; wire [31:0] m_d_awaddr_o; wire [3:0] m_d_awid_o; wire [7:0] m_d_awlen_o; wire [2:0] m_d_awsize_o; wire [1:0] m_d_awburst_o; wire m_d_awlock_o; wire [3:0] m_d_awcache_o; wire [2:0] m_d_awprot_o; wire [3:0] m_d_awqos_o,m_d_awregion_o; wire m_d_wvalid_o; reg m_d_wready_i=0; wire [31:0] m_d_wdata_o; wire [3:0] m_d_wstrb_o; wire m_d_wlast_o; reg m_d_bvalid_i=0; wire m_d_bready_o; reg [1:0] m_d_bresp_i=0; reg [3:0] m_d_bid_i=0; wire m_d_arvalid_o; reg m_d_arready_i=0; wire [31:0] m_d_araddr_o; wire [3:0] m_d_arid_o; wire [7:0] m_d_arlen_o; wire [2:0] m_d_arsize_o; wire [1:0] m_d_arburst_o; wire m_d_arlock_o; wire [3:0] m_d_arcache_o; wire [2:0] m_d_arprot_o; wire [3:0] m_d_arqos_o,m_d_arregion_o; reg m_d_rvalid_i=0; wire m_d_rready_o; reg [31:0] m_d_rdata_i=0; reg [1:0] m_d_rresp_i=0; reg [3:0] m_d_rid_i=0; reg m_d_rlast_i=0;
  reg maint_valid_i=0; wire maint_ready_o; reg [1:0] maint_cmd_i=0; reg [31:0] maint_addr_i=0; wire maint_done_o; wire maint_error_o;
  l2_axi_unified dut(.*);
  integer m_d_ar_count = 0;
  integer rd_beat = 0;
  reg rd_active = 0;
  integer wait_count;
  always @(posedge clk) begin
    if (rst) begin
      m_d_rvalid_i <= 0;
      m_d_rdata_i <= 0;
      m_d_rresp_i <= 0;
      m_d_rid_i <= 4'h6;
      m_d_rlast_i <= 0;
      rd_active <= 0;
      rd_beat <= 0;
      m_d_ar_count <= 0;
    end else begin
      if (m_d_arvalid_o && m_d_arready_i) begin
        m_d_ar_count <= m_d_ar_count + 1;
        rd_active <= 1;
        rd_beat <= 0;
        m_d_rvalid_i <= 1;
        m_d_rdata_i <= 32'hA0000000;
        m_d_rresp_i <= 0;
        m_d_rid_i <= 4'h6;
        m_d_rlast_i <= 0;
      end else if (rd_active && m_d_rvalid_i && m_d_rready_o) begin
        if (rd_beat == 7) begin
          rd_active <= 0;
          m_d_rvalid_i <= 0;
          m_d_rlast_i <= 0;
        end else begin
          rd_beat <= rd_beat + 1;
          m_d_rdata_i <= 32'hA0000000 + rd_beat + 1;
          m_d_rlast_i <= (rd_beat == 6);
        end
      end
    end
  end

  task automatic i_line_read(input [31:0] a);
    integer beats;
    begin
      s_i_araddr_i = a;
      s_i_arid_i = 4'h1;
      s_i_arlen_i = 8'd7;
      s_i_arsize_i = 3'd2;
      s_i_arburst_i = 2'b01;
      s_i_arcache_i = 4'b0011;
      s_i_arvalid_i = 1'b1;
      wait_count = 0;
      while (!s_i_arready_o) begin
        @(negedge clk);
        wait_count = wait_count + 1;
        if (wait_count > 5000) $fatal(1, "I AR timeout state=%0d core=%0d bridge=%0d", dut.state_q, dut.u_l2_core.state_q, dut.u_l2_bridge.state_q);
      end
      @(posedge clk);
      @(negedge clk);
      s_i_arvalid_i = 1'b0;
      beats = 0;
      wait_count = 0;
      while (beats < 8) begin
        @(negedge clk);
        if (s_i_rvalid_o) begin
          if (s_i_rdata_o !== (32'hA0000000 + beats))
            $fatal(1, "I line data beat %0d got %h", beats, s_i_rdata_o);
          if (s_i_rid_o !== 4'h1)
            $fatal(1, "I line RID beat %0d got %h", beats, s_i_rid_o);
          if (s_i_rlast_o !== (beats == 7))
            $fatal(1, "I line RLAST beat %0d got %b", beats, s_i_rlast_o);
          beats = beats + 1;
        end
        wait_count = wait_count + 1;
        if (wait_count > 10000) $fatal(1, "I line R timeout state=%0d core=%0d bridge=%0d ar_count=%0d", dut.state_q, dut.u_l2_core.state_q, dut.u_l2_bridge.state_q, m_d_ar_count);
      end
      @(posedge clk);
    end
  endtask

  initial begin
    repeat (3) @(posedge clk);
    rst = 1'b0;
    wait_count = 0;
    while (dut.u_l2_core.busy_o) begin
      @(negedge clk);
      wait_count = wait_count + 1;
      if (wait_count > 5000) $fatal(1, "L2 init timeout state=%0d", dut.u_l2_core.state_q);
    end
    m_d_arready_i = 1'b1;
    s_i_rready_i = 1'b1;
    i_line_read(32'h84000000);
    if (m_d_ar_count !== 1) $fatal(1, "expected one memory AR after miss, got %0d", m_d_ar_count);
    i_line_read(32'h84000000);
    if (m_d_ar_count !== 1) $fatal(1, "L2 hit emitted extra memory AR, count=%0d", m_d_ar_count);
    $display("L2 unified I miss/refill/hit PASS");
    $finish;
  end
endmodule
