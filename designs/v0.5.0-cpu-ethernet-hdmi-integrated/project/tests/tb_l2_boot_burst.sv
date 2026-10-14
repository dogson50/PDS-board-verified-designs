`timescale 1ns/1ps
// Focused wrapper regression: uncached I/D AR payloads must survive the
// source-side handshake until the downstream AXI endpoint accepts them.
module tb_l2_boot_burst;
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
  l2_axi_unified #(.CACHE_MIN(32'h84000000),.CACHE_MAX(32'h8fffffff),.CACHE_DMA_ENABLE(1),.CHECK_EXECUTE(1)) dut(.*);

  integer cycles=0,expected_beats=0,received_beats=0,aw_count=0,seed=0;
  reg sink=0; reg [31:0] expected_addr=0;reg [1:0] response=0;
  reg [37:0] stalled_payload;reg stalled=0;
  always @(negedge clk)begin
    cycles=cycles+1;
    if(cycles>100000)$fatal(1,"test timeout");
    m_d_awready_i=sink&&(cycles%11==3);
    m_d_wready_i=sink&&(cycles%5!=1)&&(cycles%5!=2);
    s_d_bready_i=(cycles%4!=0);
    s_i_rready_i=(cycles%3!=0);
  end
  always @(posedge clk)if(!rst)begin
    if(dut.l2_req_valid_w && dut.l2_req_addr_w<32'h10000)$fatal(1,"Boot allocated in L2");
    if(stalled && {m_d_wvalid_o,m_d_wlast_o,m_d_wstrb_o,m_d_wdata_o}!==stalled_payload)
      $fatal(1,"W changed under backpressure");
    stalled=m_d_wvalid_o&&!m_d_wready_i;
    stalled_payload={m_d_wvalid_o,m_d_wlast_o,m_d_wstrb_o,m_d_wdata_o};
    if(m_d_awvalid_o&&m_d_awready_i)begin
      aw_count=aw_count+1;
      if(aw_count!=1||m_d_awaddr_o!==expected_addr||m_d_awlen_o!==expected_beats-1||m_d_awid_o!==4'h9||m_d_awsize_o!==2||m_d_awburst_o!==1)
        $fatal(1,"AW payload/duplicate error");
    end
    if(m_d_wvalid_o&&m_d_wready_i)begin
      if(m_d_wdata_o!==(32'h87654321^(seed*256+received_beats))||
         m_d_wstrb_o!==(4'b0001<<(received_beats%4))||m_d_wlast_o!==(received_beats==expected_beats-1))
        $fatal(1,"W replay error beat=%0d n=%0d data=%h",received_beats,expected_beats,m_d_wdata_o);
      received_beats=received_beats+1;
    end
    if(sink&&aw_count==1&&received_beats==expected_beats)begin
      m_d_bvalid_i<=1;m_d_bid_i<=9;m_d_bresp_i<=response;
    end
    if(m_d_bvalid_i&&m_d_bready_o)m_d_bvalid_i<=0;
  end
  task automatic write_burst(input integer n,input integer mode);
    begin
      @(negedge clk);expected_beats=n;received_beats=0;aw_count=0;seed=mode;
      expected_addr=32'h6000+mode*32;response=(mode==8)?2:0;sink=1;
      fork
        begin
          repeat(mode%3)@(negedge clk);
          s_d_awaddr_i=expected_addr;s_d_awid_i=9;s_d_awlen_i=n-1;s_d_awvalid_i=1;
          do @(posedge clk);while(!s_d_awready_o);
          @(negedge clk);s_d_awvalid_i=0;
        end
        begin
          for(integer b=0;b<n;b=b+1)begin
            @(negedge clk);s_d_wvalid_i=1;s_d_wdata_i=32'h87654321^(mode*256+b);
            s_d_wstrb_i=4'b0001<<(b%4);s_d_wlast_i=(b==n-1);
            do @(posedge clk);while(!s_d_wready_o);
            @(negedge clk);s_d_wvalid_i=0;
          end
        end
      join
      while(!s_d_bvalid_o)@(negedge clk);
      if(s_d_bresp_o!==response||s_d_bid_o!==9)$fatal(1,"B response lost");
      do @(posedge clk);while(!s_d_bready_i);
      @(negedge clk);sink=0;m_d_bvalid_i=0;
      if(aw_count!=1||received_beats!=n)$fatal(1,"missing beats");
      repeat(3)@(negedge clk);
    end
  endtask
  task automatic execute_fault(input [31:0] addr);
    integer beats;
    begin
      @(negedge clk);s_i_araddr_i=addr;s_i_arid_i=3;s_i_arlen_i=7;s_i_arvalid_i=1;
      do @(posedge clk);while(!s_i_arready_o);
      @(negedge clk);s_i_arvalid_i=0;beats=0;
      while(beats<8)begin
        @(posedge clk);
        if(m_i_arvalid_o||m_d_arvalid_o)$fatal(1,"illegal fetch reached memory/MMIO");
        if(s_i_rvalid_o&&s_i_rready_i)begin
          if(s_i_rresp_o!==2||s_i_rid_o!==3||s_i_rlast_o!==(beats==7))$fatal(1,"bad execute fault response");
          beats=beats+1;
        end
      end
      repeat(3)@(negedge clk);
    end
  endtask
  initial begin
    repeat(3)@(negedge clk);rst=0;
    wait(dut.cpu_accept_idle_w);
    for(integer n=1;n<=8;n=n+1)write_burst(n,n);
    execute_fault(32'h10003000);execute_fault(32'h98001000);
    $display("BOOT_BURST_EXEC_PASS beats=1..8 AW_W_independent=1 stalls=1 byte_strobes=1 B_error=1 execute_faults=2");$finish;
  end
endmodule
