`timescale 1ns/1ps
// Focused wrapper regression: uncached I/D AR payloads must survive the
// source-side handshake until the downstream AXI endpoint accepts them.
module tb_l2_axi_unified_dline;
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
  integer m_d_aw_count = 0;
  integer m_d_w_count = 0;
  integer wb_beat_count = 0;
  integer rd_beat = 0;
  reg rd_active = 0;
  reg wr_active = 0;
  reg b_pending = 0;
  integer wait_count;
  reg [31:0] expected_wb_addr = 32'h84000000;
  reg [31:0] expected_wb_base = 32'hA1000000;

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
      m_d_aw_count <= 0;
      m_d_w_count <= 0;
      wb_beat_count <= 0;
      wr_active <= 0;
      b_pending <= 0;
      m_d_bvalid_i <= 0;
      m_d_bresp_i <= 0;
      m_d_bid_i <= 4'h6;
    end else begin
      // Read response model: hold every beat while RREADY is low.
      if (m_d_arvalid_o && m_d_arready_i) begin
        m_d_ar_count <= m_d_ar_count + 1;
        rd_active <= 1;
        rd_beat <= 0;
        m_d_rvalid_i <= 1;
        m_d_rdata_i <= (m_d_araddr_o == 32'h84010000) ? 32'hC0000000 : 32'hB0000000;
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
          m_d_rdata_i <= ((m_d_araddr_o == 32'h84010000) ? 32'hC0000000 : 32'hB0000000) + rd_beat + 1;
          m_d_rlast_i <= (rd_beat == 6);
        end
      end

      // AXI write response model.  Every AW/W handshake is accepted; B is
      // raised after the final W and held until the bridge consumes it.
      if (m_d_awvalid_o && m_d_awready_i) begin
        if (m_d_awlen_o == 8'd7) begin
          if (m_d_awaddr_o !== expected_wb_addr)
            $fatal(1, "writeback address got %h expected %h", m_d_awaddr_o, expected_wb_addr);
          wr_active <= 1;
          m_d_aw_count <= m_d_aw_count + 1;
          wb_beat_count <= 0;
        end
      end
      if (m_d_wvalid_o && m_d_wready_i) begin
        m_d_w_count <= m_d_w_count + 1;
        if (m_d_awlen_o == 8'd7) begin
          if (m_d_wdata_o !== (expected_wb_base + wb_beat_count))
            $fatal(1, "writeback data beat %0d got %h", wb_beat_count, m_d_wdata_o);
          if (m_d_wlast_o !== (wb_beat_count == 7))
            $fatal(1, "writeback WLAST beat %0d got %b", wb_beat_count, m_d_wlast_o);
          wb_beat_count <= wb_beat_count + 1;
        end
        if (m_d_wlast_o) begin
          wr_active <= 0;
          b_pending <= 1;
          m_d_bvalid_i <= 1;
          m_d_bresp_i <= 0;
          m_d_bid_i <= 4'h6;
        end
      end
      if (m_d_bvalid_i && m_d_bready_o) begin
        m_d_bvalid_i <= 0;
        b_pending <= 0;
      end
    end
  end

  task automatic d_line_write(input [31:0] a, input [31:0] base);
    integer beat;
    begin
      s_d_awaddr_i = a; s_d_awid_i = 4'h5; s_d_awlen_i = 8'd7;
      s_d_awsize_i = 3'd2; s_d_awburst_i = 2'b01; s_d_awcache_i = 4'b0011;
      s_d_awvalid_i = 1'b1;
      wait_count = 0;
      while (!s_d_awready_o) begin
        @(negedge clk); wait_count = wait_count + 1;
        if (wait_count > 5000) $fatal(1, "D line AW timeout state=%0d", dut.state_q);
      end
      @(posedge clk);
      @(negedge clk); s_d_awvalid_i = 1'b0;
      for (beat = 0; beat < 8; beat = beat + 1) begin
        s_d_wdata_i = base + beat; s_d_wstrb_i = 4'hf; s_d_wlast_i = (beat == 7); s_d_wvalid_i = 1'b1;
        wait_count = 0;
        while (!s_d_wready_o) begin
          @(negedge clk); wait_count = wait_count + 1;
          if (wait_count > 5000) $fatal(1, "D line W timeout beat=%0d state=%0d", beat, dut.state_q);
        end
        @(posedge clk);
        @(negedge clk); s_d_wvalid_i = 1'b0;
      end
      wait_count = 0;
      while (!s_d_bvalid_o) begin
        @(negedge clk); wait_count = wait_count + 1;
        if (wait_count > 10000) $fatal(1, "D line B timeout state=%0d core=%0d bridge=%0d", dut.state_q, dut.u_l2_core.state_q, dut.u_l2_bridge.state_q);
      end
      @(posedge clk); @(negedge clk);
    end
  endtask

  task automatic d_line_read(input [31:0] a, input [31:0] base);
    integer beats;
    begin
      s_d_araddr_i = a; s_d_arid_i = 4'h5; s_d_arlen_i = 8'd7;
      s_d_arsize_i = 3'd2; s_d_arburst_i = 2'b01; s_d_arcache_i = 4'b0011;
      s_d_arvalid_i = 1'b1;
      wait_count = 0;
      while (!s_d_arready_o) begin
        @(negedge clk); wait_count = wait_count + 1;
        if (wait_count > 5000) $fatal(1, "D line AR timeout state=%0d", dut.state_q);
      end
      @(posedge clk); @(negedge clk); s_d_arvalid_i = 1'b0;
      beats = 0; wait_count = 0;
      while (beats < 8) begin
        @(negedge clk);
        if (s_d_rvalid_o) begin
          if (s_d_rdata_o !== (base + beats)) $fatal(1, "D line data beat %0d got %h expected %h", beats, s_d_rdata_o, base+beats);
          if (s_d_rid_o !== 4'h5) $fatal(1, "D line RID beat %0d got %h", beats, s_d_rid_o);
          if (s_d_rlast_o !== (beats == 7)) $fatal(1, "D line RLAST beat %0d got %b", beats, s_d_rlast_o);
          beats = beats + 1;
        end
        wait_count = wait_count + 1;
        if (wait_count > 15000) $fatal(1, "D line R timeout state=%0d core=%0d bridge=%0d ar_count=%0d", dut.state_q, dut.u_l2_core.state_q, dut.u_l2_bridge.state_q, m_d_ar_count);
      end
      @(posedge clk);
    end
  endtask

  task automatic d_bypass_write(input [31:0] a, input [31:0] data);
    begin
      s_d_awaddr_i = a; s_d_awid_i = 4'h7; s_d_awlen_i = 8'd0;
      s_d_awsize_i = 3'd2; s_d_awburst_i = 2'b01; s_d_awvalid_i = 1'b1;
      wait_count = 0;
      while (!s_d_awready_o) begin @(negedge clk); wait_count = wait_count + 1; if(wait_count>5000) $fatal(1,"bypass AW timeout"); end
      @(posedge clk); @(negedge clk); s_d_awvalid_i = 1'b0;
      s_d_wdata_i = data; s_d_wstrb_i = 4'hf; s_d_wlast_i = 1'b1; s_d_wvalid_i = 1'b1;
      wait_count = 0;
      while (!s_d_wready_o) begin @(negedge clk); wait_count = wait_count + 1; if(wait_count>5000) $fatal(1,"bypass W timeout"); end
      @(posedge clk); @(negedge clk); s_d_wvalid_i = 1'b0;
      wait_count = 0;
      while (!s_d_bvalid_o) begin @(negedge clk); wait_count = wait_count + 1; if(wait_count>5000) $fatal(1,"bypass B timeout state=%0d",dut.state_q); end
      @(posedge clk); @(negedge clk);
    end
  endtask

  initial begin
    repeat (3) @(posedge clk); rst = 1'b0;
    wait_count = 0;
    while (dut.u_l2_core.busy_o) begin @(negedge clk); wait_count = wait_count + 1; if(wait_count>5000) $fatal(1,"L2 init timeout"); end
    m_d_arready_i = 1'b1; m_d_awready_i = 1'b1; m_d_wready_i = 1'b1;
    s_d_rready_i = 1'b1; s_d_bready_i = 1'b1;

    // Back-to-back uncached writes exercise collector cleanup.
    d_bypass_write(32'h04000000, 32'h11112222);
    d_bypass_write(32'h04000004, 32'h33334444);

    // Two dirty lines occupy both ways of one set; C then evicts A.
    d_line_write(32'h84000000, 32'hA1000000);
    d_line_read(32'h84000000, 32'hA1000000);
    d_line_write(32'h84008000, 32'hA2000000);
    expected_wb_addr = 32'h84000000;
    expected_wb_base = 32'hA1000000;
    d_line_read(32'h84010000, 32'hC0000000);
    if (m_d_aw_count !== 1) $fatal(1, "expected one dirty eviction AW, got %0d", m_d_aw_count);
    if (m_d_ar_count !== 1) $fatal(1, "expected one refill AR, got %0d", m_d_ar_count);
    $display("L2 unified D line write/hit/dirty eviction + consecutive bypass writes PASS");
    $finish;
  end
endmodule
