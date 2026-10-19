`timescale 1ns/1ps
module tb_d2el;
wire  s_i_awvalid_i;
wire  s_i_awready_o;
wire [31:0] s_i_awaddr_i;
wire [3:0] s_i_awid_i;
wire [7:0] s_i_awlen_i;
wire [2:0] s_i_awsize_i;
wire [1:0] s_i_awburst_i;
wire  s_i_awlock_i;
wire [3:0] s_i_awcache_i;
wire [2:0] s_i_awprot_i;
wire [3:0] s_i_awqos_i;
wire [3:0] s_i_awregion_i;
wire  s_i_wvalid_i;
wire  s_i_wready_o;
wire [31:0] s_i_wdata_i;
wire [3:0] s_i_wstrb_i;
wire  s_i_wlast_i;
wire  s_i_bvalid_o;
wire  s_i_bready_i;
wire [1:0] s_i_bresp_o;
wire [3:0] s_i_bid_o;
wire  s_i_arvalid_i;
wire  s_i_arready_o;
wire [31:0] s_i_araddr_i;
wire [3:0] s_i_arid_i;
wire [7:0] s_i_arlen_i;
wire [2:0] s_i_arsize_i;
wire [1:0] s_i_arburst_i;
wire  s_i_arlock_i;
wire [3:0] s_i_arcache_i;
wire [2:0] s_i_arprot_i;
wire [3:0] s_i_arqos_i;
wire [3:0] s_i_arregion_i;
wire  s_i_rvalid_o;
wire  s_i_rready_i;
wire [31:0] s_i_rdata_o;
wire [1:0] s_i_rresp_o;
wire [3:0] s_i_rid_o;
wire  s_i_rlast_o;
wire  s_d_awvalid_i;
wire  s_d_awready_o;
wire [31:0] s_d_awaddr_i;
wire [3:0] s_d_awid_i;
wire [7:0] s_d_awlen_i;
wire [2:0] s_d_awsize_i;
wire [1:0] s_d_awburst_i;
wire  s_d_awlock_i;
wire [3:0] s_d_awcache_i;
wire [2:0] s_d_awprot_i;
wire [3:0] s_d_awqos_i;
wire [3:0] s_d_awregion_i;
wire  s_d_wvalid_i;
wire  s_d_wready_o;
wire [31:0] s_d_wdata_i;
wire [3:0] s_d_wstrb_i;
wire  s_d_wlast_i;
wire  s_d_bvalid_o;
wire  s_d_bready_i;
wire [1:0] s_d_bresp_o;
wire [3:0] s_d_bid_o;
wire  s_d_arvalid_i;
wire  s_d_arready_o;
wire [31:0] s_d_araddr_i;
wire [3:0] s_d_arid_i;
wire [7:0] s_d_arlen_i;
wire [2:0] s_d_arsize_i;
wire [1:0] s_d_arburst_i;
wire  s_d_arlock_i;
wire [3:0] s_d_arcache_i;
wire [2:0] s_d_arprot_i;
wire [3:0] s_d_arqos_i;
wire [3:0] s_d_arregion_i;
wire  s_d_rvalid_o;
wire  s_d_rready_i;
wire [31:0] s_d_rdata_o;
wire [1:0] s_d_rresp_o;
wire [3:0] s_d_rid_o;
wire  s_d_rlast_o;
wire  m_i_awvalid_o;
wire  m_i_awready_i;
wire [31:0] m_i_awaddr_o;
wire [3:0] m_i_awid_o;
wire [7:0] m_i_awlen_o;
wire [2:0] m_i_awsize_o;
wire [1:0] m_i_awburst_o;
wire  m_i_awlock_o;
wire [3:0] m_i_awcache_o;
wire [2:0] m_i_awprot_o;
wire [3:0] m_i_awqos_o;
wire [3:0] m_i_awregion_o;
wire  m_i_wvalid_o;
wire  m_i_wready_i;
wire [31:0] m_i_wdata_o;
wire [3:0] m_i_wstrb_o;
wire  m_i_wlast_o;
wire  m_i_bvalid_i;
wire  m_i_bready_o;
wire [1:0] m_i_bresp_i;
wire [3:0] m_i_bid_i;
wire  m_i_arvalid_o;
wire  m_i_arready_i;
wire [31:0] m_i_araddr_o;
wire [3:0] m_i_arid_o;
wire [7:0] m_i_arlen_o;
wire [2:0] m_i_arsize_o;
wire [1:0] m_i_arburst_o;
wire  m_i_arlock_o;
wire [3:0] m_i_arcache_o;
wire [2:0] m_i_arprot_o;
wire [3:0] m_i_arqos_o;
wire [3:0] m_i_arregion_o;
wire  m_i_rvalid_i;
wire  m_i_rready_o;
wire [31:0] m_i_rdata_i;
wire [1:0] m_i_rresp_i;
wire [3:0] m_i_rid_i;
wire  m_i_rlast_i;
wire  m_d_awvalid_o;
wire  m_d_awready_i;
wire [31:0] m_d_awaddr_o;
wire [3:0] m_d_awid_o;
wire [7:0] m_d_awlen_o;
wire [2:0] m_d_awsize_o;
wire [1:0] m_d_awburst_o;
wire  m_d_awlock_o;
wire [3:0] m_d_awcache_o;
wire [2:0] m_d_awprot_o;
wire [3:0] m_d_awqos_o;
wire [3:0] m_d_awregion_o;
wire  m_d_wvalid_o;
wire  m_d_wready_i;
wire [31:0] m_d_wdata_o;
wire [3:0] m_d_wstrb_o;
wire  m_d_wlast_o;
wire  m_d_bvalid_i;
wire  m_d_bready_o;
wire [1:0] m_d_bresp_i;
wire [3:0] m_d_bid_i;
wire  m_d_arvalid_o;
wire  m_d_arready_i;
wire [31:0] m_d_araddr_o;
wire [3:0] m_d_arid_o;
wire [7:0] m_d_arlen_o;
wire [2:0] m_d_arsize_o;
wire [1:0] m_d_arburst_o;
wire  m_d_arlock_o;
wire [3:0] m_d_arcache_o;
wire [2:0] m_d_arprot_o;
wire [3:0] m_d_arqos_o;
wire [3:0] m_d_arregion_o;
wire  m_d_rvalid_i;
wire  m_d_rready_o;
wire [31:0] m_d_rdata_i;
wire [1:0] m_d_rresp_i;
wire [3:0] m_d_rid_i;
wire  m_d_rlast_i;
wire  maint_valid_i;
wire  maint_ready_o;
wire [1:0] maint_cmd_i;
wire [31:0] maint_addr_i;
wire  maint_done_o;
wire  maint_error_o;
reg clk=0, reset=1;
always #2.5 clk=~clk;
reg [31:0] image_words [0:16383];
reg [7:0] memory [0:65535];
reg [31:0] ddr_image_words [0:16383];
reg [7:0] ddr_memory [0:16777215];
integer l1i_access_count=0,l1i_miss_count=0;
integer l1d_load_access_count=0,l1d_load_miss_count=0;
integer l2_hit_count=0,l2_miss_count=0,ddr_read_count=0,ddr_write_count=0;
integer stats_active=0;
initial begin
    if($test$plusargs("DDR_MODE")) begin
        $readmemh("ddr_firmware.memh",ddr_image_words);
        for(integer a=0;a<16384;a=a+1)
            for(integer b=0;b<4;b=b+1) ddr_memory[a*4+b]=ddr_image_words[a][8*b+:8];
    end
end
always @(posedge clk) if(!reset) begin
    if(stats_active) begin
        if(dut.core.FetchL1Plugin_logic_events_access) l1i_access_count=l1i_access_count+1;
        if(dut.core.FetchL1Plugin_logic_events_miss) l1i_miss_count=l1i_miss_count+1;
        if(dut.core.LsuL1Plugin_logic_events_loadAccess) l1d_load_access_count=l1d_load_access_count+1;
        if(dut.core.LsuL1Plugin_logic_events_loadMiss) l1d_load_miss_count=l1d_load_miss_count+1;
        if(l2.u_l2_core.hit_event_o) l2_hit_count=l2_hit_count+1;
        if(l2.u_l2_core.miss_event_o) l2_miss_count=l2_miss_count+1;
        if(m_d_arvalid_o && m_d_arready_i && m_d_araddr_o>=32'h84000000 && m_d_araddr_o<32'h85000000) ddr_read_count=ddr_read_count+1;
        if(m_d_awvalid_o && m_d_awready_i && m_d_awaddr_o>=32'h84000000 && m_d_awaddr_o<32'h85000000) ddr_write_count=ddr_write_count+1;
    end
end

integer n, j, cycle_count=0;
string uart_line="";
initial begin
    for(n=0;n<16384;n=n+1) image_words[n]=0;
    $readmemh("firmware.memh",image_words);
    for(n=0;n<16384;n=n+1)
        for(j=0;j<4;j=j+1) memory[n*4+j]=image_words[n][8*j+:8];
    repeat(30) @(negedge clk);
    reset=0;
    $display("D2EL_CONFIG period_ns=5 memory=real_L2_and_AXI32_SRAM_model native_L1=1 NPU=0");
end
always @(posedge clk) if(!reset) begin
    cycle_count<=cycle_count+1;
    if(cycle_count!=0 && cycle_count%1000000==0) $display("SIM_PROGRESS cycles=%0d",cycle_count);
    if(cycle_count==20000000) $fatal(1,"CoreMark timeout; UART=%s",uart_line);
end
function automatic [63:0] read_mem(input [31:0] addr, input integer beat_bytes);
    reg [31:0] base_addr;
    integer k;
    begin
        base_addr=addr & ~(beat_bytes-1);
        read_mem=0;
        for(k=0;k<beat_bytes;k=k+1) begin
            if(base_addr+k<65536) read_mem[k*8+:8]=memory[base_addr+k];
            else if(base_addr+k>=32'h84000000 && base_addr+k<32'h85000000) read_mem[k*8+:8]=ddr_memory[base_addr+k-32'h84000000];
            else if(base_addr+k==32'h10000004) read_mem[k*8+:8]=8'h01;
            else if(base_addr+k>=32'h10000000 && base_addr+k<32'h10000010) read_mem[k*8+:8]=0;
            else $fatal(1,"Unmapped read %08x",addr);
        end
    end
endfunction
task automatic write_mem(input [31:0] addr, input [63:0] data, input [7:0] strobe, input integer beat_bytes);
    reg [31:0] base_addr;
    reg [7:0] ch;
    integer k;
    begin
        base_addr=addr & ~(beat_bytes-1);
        for(k=0;k<beat_bytes;k=k+1) if(strobe[k]) begin
            if(base_addr+k<65536) memory[base_addr+k]=data[k*8+:8];
            else if(base_addr+k>=32'h84000000 && base_addr+k<32'h85000000) begin
                ddr_memory[base_addr+k-32'h84000000]=data[k*8+:8];
            end else if(base_addr+k==32'h10000020) begin
                if(k==0 && data[7:0]==8'd1) begin stats_active=1; l1i_access_count=0; l1i_miss_count=0; l1d_load_access_count=0; l1d_load_miss_count=0; l2_hit_count=0; l2_miss_count=0; ddr_read_count=0; ddr_write_count=0; end
                if(k==0 && data[7:0]==8'd2) begin stats_active=0; $display("CACHE_STATS l1i_access=%0d l1i_miss=%0d l1d_load_access=%0d l1d_load_miss=%0d l2_hits=%0d l2_misses=%0d ddr_reads=%0d ddr_writes=%0d",l1i_access_count,l1i_miss_count,l1d_load_access_count,l1d_load_miss_count,l2_hit_count,l2_miss_count,ddr_read_count,ddr_write_count); end
            end else if(base_addr+k>=32'h10000021 && base_addr+k<=32'h10000023) begin
                // Upper bytes of a 32-bit cache-stat control store are ignored.
            end else if(base_addr+k==32'h10000000) begin
                ch=data[k*8+:8];
                if(ch==10) begin
                    $display("UART:%s",uart_line);
                    if(uart_line=="CM_DONE") begin
                        $display("D2EL_COMPLETE source_cycles=%0d",cycle_count);
                        $finish;
                    end
                    uart_line="";
                end else if(ch!=13) uart_line={uart_line,ch};
            end else if(base_addr+k>=32'h10000001 && base_addr+k<=32'h10000003) begin
                // Upper bytes of a 32-bit UART TXDATA store are ignored.
            end else $fatal(1,"Unmapped write %08x",addr);
        end
    end
endtask

D2elCpuAxi dut(.clk(clk),.reset(reset),.rdtime('0),.timer_irq('0),.software_irq('0),.external_irq('0),.i_arvalid(s_i_arvalid_i),.i_arready(s_i_arready_o),.i_araddr(s_i_araddr_i),.i_arid(s_i_arid_i),.i_arlen(s_i_arlen_i),.i_arsize(s_i_arsize_i),.i_arburst(s_i_arburst_i),.i_arcache(s_i_arcache_i),.i_arprot(s_i_arprot_i),.i_rvalid(s_i_rvalid_o),.i_rready(s_i_rready_i),.i_rdata(s_i_rdata_o),.i_rid(s_i_rid_o),.i_rresp(s_i_rresp_o),.i_rlast(s_i_rlast_o),.i_awvalid(s_i_awvalid_i),.i_awready(s_i_awready_o),.i_awaddr(s_i_awaddr_i),.i_awid(s_i_awid_i),.i_awlen(s_i_awlen_i),.i_awsize(s_i_awsize_i),.i_awburst(s_i_awburst_i),.i_awcache(s_i_awcache_i),.i_awprot(s_i_awprot_i),.i_wvalid(s_i_wvalid_i),.i_wready(s_i_wready_o),.i_wdata(s_i_wdata_i),.i_wstrb(s_i_wstrb_i),.i_wlast(s_i_wlast_i),.i_bvalid(s_i_bvalid_o),.i_bready(s_i_bready_i),.i_bid(s_i_bid_o),.i_bresp(s_i_bresp_o),.d_arvalid(s_d_arvalid_i),.d_arready(s_d_arready_o),.d_araddr(s_d_araddr_i),.d_arid(s_d_arid_i),.d_arlen(s_d_arlen_i),.d_arsize(s_d_arsize_i),.d_arburst(s_d_arburst_i),.d_arcache(s_d_arcache_i),.d_arprot(s_d_arprot_i),.d_rvalid(s_d_rvalid_o),.d_rready(s_d_rready_i),.d_rdata(s_d_rdata_o),.d_rid(s_d_rid_o),.d_rresp(s_d_rresp_o),.d_rlast(s_d_rlast_o),.d_awvalid(s_d_awvalid_i),.d_awready(s_d_awready_o),.d_awaddr(s_d_awaddr_i),.d_awid(s_d_awid_i),.d_awlen(s_d_awlen_i),.d_awsize(s_d_awsize_i),.d_awburst(s_d_awburst_i),.d_awcache(s_d_awcache_i),.d_awprot(s_d_awprot_i),.d_wvalid(s_d_wvalid_i),.d_wready(s_d_wready_o),.d_wdata(s_d_wdata_i),.d_wstrb(s_d_wstrb_i),.d_wlast(s_d_wlast_i),.d_bvalid(s_d_bvalid_o),.d_bready(s_d_bready_i),.d_bid(s_d_bid_o),.d_bresp(s_d_bresp_o));
assign s_i_awlock_i='0;
assign s_i_awqos_i='0;
assign s_i_awregion_i='0;
assign s_i_arlock_i='0;
assign s_i_arqos_i='0;
assign s_i_arregion_i='0;
assign s_d_awlock_i='0;
assign s_d_awqos_i='0;
assign s_d_awregion_i='0;
assign s_d_arlock_i='0;
assign s_d_arqos_i='0;
assign s_d_arregion_i='0;
assign maint_valid_i='0;
assign maint_cmd_i='0;
assign maint_addr_i='0;
l2_axi_unified #(.CACHE_MIN(32'h84000000),.CACHE_MAX(32'h8fffffff)) l2(.clk_i(clk),.rst_i(reset),.s_i_awvalid_i(s_i_awvalid_i),.s_i_awready_o(s_i_awready_o),.s_i_awaddr_i(s_i_awaddr_i),.s_i_awid_i(s_i_awid_i),.s_i_awlen_i(s_i_awlen_i),.s_i_awsize_i(s_i_awsize_i),.s_i_awburst_i(s_i_awburst_i),.s_i_awlock_i(s_i_awlock_i),.s_i_awcache_i(s_i_awcache_i),.s_i_awprot_i(s_i_awprot_i),.s_i_awqos_i(s_i_awqos_i),.s_i_awregion_i(s_i_awregion_i),.s_i_wvalid_i(s_i_wvalid_i),.s_i_wready_o(s_i_wready_o),.s_i_wdata_i(s_i_wdata_i),.s_i_wstrb_i(s_i_wstrb_i),.s_i_wlast_i(s_i_wlast_i),.s_i_bvalid_o(s_i_bvalid_o),.s_i_bready_i(s_i_bready_i),.s_i_bresp_o(s_i_bresp_o),.s_i_bid_o(s_i_bid_o),.s_i_arvalid_i(s_i_arvalid_i),.s_i_arready_o(s_i_arready_o),.s_i_araddr_i(s_i_araddr_i),.s_i_arid_i(s_i_arid_i),.s_i_arlen_i(s_i_arlen_i),.s_i_arsize_i(s_i_arsize_i),.s_i_arburst_i(s_i_arburst_i),.s_i_arlock_i(s_i_arlock_i),.s_i_arcache_i(s_i_arcache_i),.s_i_arprot_i(s_i_arprot_i),.s_i_arqos_i(s_i_arqos_i),.s_i_arregion_i(s_i_arregion_i),.s_i_rvalid_o(s_i_rvalid_o),.s_i_rready_i(s_i_rready_i),.s_i_rdata_o(s_i_rdata_o),.s_i_rresp_o(s_i_rresp_o),.s_i_rid_o(s_i_rid_o),.s_i_rlast_o(s_i_rlast_o),.s_d_awvalid_i(s_d_awvalid_i),.s_d_awready_o(s_d_awready_o),.s_d_awaddr_i(s_d_awaddr_i),.s_d_awid_i(s_d_awid_i),.s_d_awlen_i(s_d_awlen_i),.s_d_awsize_i(s_d_awsize_i),.s_d_awburst_i(s_d_awburst_i),.s_d_awlock_i(s_d_awlock_i),.s_d_awcache_i(s_d_awcache_i),.s_d_awprot_i(s_d_awprot_i),.s_d_awqos_i(s_d_awqos_i),.s_d_awregion_i(s_d_awregion_i),.s_d_wvalid_i(s_d_wvalid_i),.s_d_wready_o(s_d_wready_o),.s_d_wdata_i(s_d_wdata_i),.s_d_wstrb_i(s_d_wstrb_i),.s_d_wlast_i(s_d_wlast_i),.s_d_bvalid_o(s_d_bvalid_o),.s_d_bready_i(s_d_bready_i),.s_d_bresp_o(s_d_bresp_o),.s_d_bid_o(s_d_bid_o),.s_d_arvalid_i(s_d_arvalid_i),.s_d_arready_o(s_d_arready_o),.s_d_araddr_i(s_d_araddr_i),.s_d_arid_i(s_d_arid_i),.s_d_arlen_i(s_d_arlen_i),.s_d_arsize_i(s_d_arsize_i),.s_d_arburst_i(s_d_arburst_i),.s_d_arlock_i(s_d_arlock_i),.s_d_arcache_i(s_d_arcache_i),.s_d_arprot_i(s_d_arprot_i),.s_d_arqos_i(s_d_arqos_i),.s_d_arregion_i(s_d_arregion_i),.s_d_rvalid_o(s_d_rvalid_o),.s_d_rready_i(s_d_rready_i),.s_d_rdata_o(s_d_rdata_o),.s_d_rresp_o(s_d_rresp_o),.s_d_rid_o(s_d_rid_o),.s_d_rlast_o(s_d_rlast_o),.m_i_awvalid_o(m_i_awvalid_o),.m_i_awready_i(m_i_awready_i),.m_i_awaddr_o(m_i_awaddr_o),.m_i_awid_o(m_i_awid_o),.m_i_awlen_o(m_i_awlen_o),.m_i_awsize_o(m_i_awsize_o),.m_i_awburst_o(m_i_awburst_o),.m_i_awlock_o(m_i_awlock_o),.m_i_awcache_o(m_i_awcache_o),.m_i_awprot_o(m_i_awprot_o),.m_i_awqos_o(m_i_awqos_o),.m_i_awregion_o(m_i_awregion_o),.m_i_wvalid_o(m_i_wvalid_o),.m_i_wready_i(m_i_wready_i),.m_i_wdata_o(m_i_wdata_o),.m_i_wstrb_o(m_i_wstrb_o),.m_i_wlast_o(m_i_wlast_o),.m_i_bvalid_i(m_i_bvalid_i),.m_i_bready_o(m_i_bready_o),.m_i_bresp_i(m_i_bresp_i),.m_i_bid_i(m_i_bid_i),.m_i_arvalid_o(m_i_arvalid_o),.m_i_arready_i(m_i_arready_i),.m_i_araddr_o(m_i_araddr_o),.m_i_arid_o(m_i_arid_o),.m_i_arlen_o(m_i_arlen_o),.m_i_arsize_o(m_i_arsize_o),.m_i_arburst_o(m_i_arburst_o),.m_i_arlock_o(m_i_arlock_o),.m_i_arcache_o(m_i_arcache_o),.m_i_arprot_o(m_i_arprot_o),.m_i_arqos_o(m_i_arqos_o),.m_i_arregion_o(m_i_arregion_o),.m_i_rvalid_i(m_i_rvalid_i),.m_i_rready_o(m_i_rready_o),.m_i_rdata_i(m_i_rdata_i),.m_i_rresp_i(m_i_rresp_i),.m_i_rid_i(m_i_rid_i),.m_i_rlast_i(m_i_rlast_i),.m_d_awvalid_o(m_d_awvalid_o),.m_d_awready_i(m_d_awready_i),.m_d_awaddr_o(m_d_awaddr_o),.m_d_awid_o(m_d_awid_o),.m_d_awlen_o(m_d_awlen_o),.m_d_awsize_o(m_d_awsize_o),.m_d_awburst_o(m_d_awburst_o),.m_d_awlock_o(m_d_awlock_o),.m_d_awcache_o(m_d_awcache_o),.m_d_awprot_o(m_d_awprot_o),.m_d_awqos_o(m_d_awqos_o),.m_d_awregion_o(m_d_awregion_o),.m_d_wvalid_o(m_d_wvalid_o),.m_d_wready_i(m_d_wready_i),.m_d_wdata_o(m_d_wdata_o),.m_d_wstrb_o(m_d_wstrb_o),.m_d_wlast_o(m_d_wlast_o),.m_d_bvalid_i(m_d_bvalid_i),.m_d_bready_o(m_d_bready_o),.m_d_bresp_i(m_d_bresp_i),.m_d_bid_i(m_d_bid_i),.m_d_arvalid_o(m_d_arvalid_o),.m_d_arready_i(m_d_arready_i),.m_d_araddr_o(m_d_araddr_o),.m_d_arid_o(m_d_arid_o),.m_d_arlen_o(m_d_arlen_o),.m_d_arsize_o(m_d_arsize_o),.m_d_arburst_o(m_d_arburst_o),.m_d_arlock_o(m_d_arlock_o),.m_d_arcache_o(m_d_arcache_o),.m_d_arprot_o(m_d_arprot_o),.m_d_arqos_o(m_d_arqos_o),.m_d_arregion_o(m_d_arregion_o),.m_d_rvalid_i(m_d_rvalid_i),.m_d_rready_o(m_d_rready_o),.m_d_rdata_i(m_d_rdata_i),.m_d_rresp_i(m_d_rresp_i),.m_d_rid_i(m_d_rid_i),.m_d_rlast_i(m_d_rlast_i),.maint_valid_i(maint_valid_i),.maint_ready_o(maint_ready_o),.maint_cmd_i(maint_cmd_i),.maint_addr_i(maint_addr_i),.maint_done_o(maint_done_o),.maint_error_o(maint_error_o));
d2el_axi_memory_port #(.DW(32),.IDW(4)) ram_i(.clk(clk),.reset(reset),.arvalid(m_i_arvalid_o),.arready(m_i_arready_i),.araddr(m_i_araddr_o),.arid(m_i_arid_o),.arlen(m_i_arlen_o),.arsize(m_i_arsize_o),.arburst(m_i_arburst_o),.rvalid(m_i_rvalid_i),.rready(m_i_rready_o),.rdata(m_i_rdata_i),.rid(m_i_rid_i),.rresp(m_i_rresp_i),.rlast(m_i_rlast_i),.awvalid(m_i_awvalid_o),.awready(m_i_awready_i),.awaddr(m_i_awaddr_o),.awid(m_i_awid_o),.awlen(m_i_awlen_o),.awsize(m_i_awsize_o),.awburst(m_i_awburst_o),.wvalid(m_i_wvalid_o),.wready(m_i_wready_i),.wdata(m_i_wdata_o),.wstrb(m_i_wstrb_o),.wlast(m_i_wlast_o),.bvalid(m_i_bvalid_i),.bready(m_i_bready_o),.bid(m_i_bid_i),.bresp(m_i_bresp_i));
d2el_axi_memory_port #(.DW(32),.IDW(4)) ram_d(.clk(clk),.reset(reset),.arvalid(m_d_arvalid_o),.arready(m_d_arready_i),.araddr(m_d_araddr_o),.arid(m_d_arid_o),.arlen(m_d_arlen_o),.arsize(m_d_arsize_o),.arburst(m_d_arburst_o),.rvalid(m_d_rvalid_i),.rready(m_d_rready_o),.rdata(m_d_rdata_i),.rid(m_d_rid_i),.rresp(m_d_rresp_i),.rlast(m_d_rlast_i),.awvalid(m_d_awvalid_o),.awready(m_d_awready_i),.awaddr(m_d_awaddr_o),.awid(m_d_awid_o),.awlen(m_d_awlen_o),.awsize(m_d_awsize_o),.awburst(m_d_awburst_o),.wvalid(m_d_wvalid_o),.wready(m_d_wready_i),.wdata(m_d_wdata_o),.wstrb(m_d_wstrb_o),.wlast(m_d_wlast_o),.bvalid(m_d_bvalid_i),.bready(m_d_bready_o),.bid(m_d_bid_i),.bresp(m_d_bresp_i));
endmodule
