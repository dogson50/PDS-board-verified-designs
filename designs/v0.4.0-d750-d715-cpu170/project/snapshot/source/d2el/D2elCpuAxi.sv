// SPDX-License-Identifier: MIT
// Generated wiring: see scripts/build_cpu_axi_wrapper.py.
module D2elCpuAxi(
input wire clk,
input wire reset,
input wire [63:0] rdtime,
input wire timer_irq,
input wire software_irq,
input wire external_irq,
output wire  i_arvalid,
input wire  i_arready,
output wire [31:0] i_araddr,
output wire [4-1:0] i_arid,
output wire [7:0] i_arlen,
output wire [2:0] i_arsize,
output wire [1:0] i_arburst,
output wire [3:0] i_arcache,
output wire [2:0] i_arprot,
input wire  i_rvalid,
output wire  i_rready,
input wire [31:0] i_rdata,
input wire [4-1:0] i_rid,
input wire [1:0] i_rresp,
input wire  i_rlast,
output wire  i_awvalid,
input wire  i_awready,
output wire [31:0] i_awaddr,
output wire [4-1:0] i_awid,
output wire [7:0] i_awlen,
output wire [2:0] i_awsize,
output wire [1:0] i_awburst,
output wire [3:0] i_awcache,
output wire [2:0] i_awprot,
output wire  i_wvalid,
input wire  i_wready,
output wire [31:0] i_wdata,
output wire [3:0] i_wstrb,
output wire  i_wlast,
input wire  i_bvalid,
output wire  i_bready,
input wire [4-1:0] i_bid,
input wire [1:0] i_bresp,
output wire  d_arvalid,
input wire  d_arready,
output wire [31:0] d_araddr,
output wire [4-1:0] d_arid,
output wire [7:0] d_arlen,
output wire [2:0] d_arsize,
output wire [1:0] d_arburst,
output wire [3:0] d_arcache,
output wire [2:0] d_arprot,
input wire  d_rvalid,
output wire  d_rready,
input wire [31:0] d_rdata,
input wire [4-1:0] d_rid,
input wire [1:0] d_rresp,
input wire  d_rlast,
output wire  d_awvalid,
input wire  d_awready,
output wire [31:0] d_awaddr,
output wire [4-1:0] d_awid,
output wire [7:0] d_awlen,
output wire [2:0] d_awsize,
output wire [1:0] d_awburst,
output wire [3:0] d_awcache,
output wire [2:0] d_awprot,
output wire  d_wvalid,
input wire  d_wready,
output wire [31:0] d_wdata,
output wire [3:0] d_wstrb,
output wire  d_wlast,
input wire  d_bvalid,
output wire  d_bready,
input wire [4-1:0] d_bid,
input wire [1:0] d_bresp
);
wire  LsuL1Axi4Plugin_logic_axi_aw_valid;
wire  LsuL1Axi4Plugin_logic_axi_aw_ready;
wire [31:0] LsuL1Axi4Plugin_logic_axi_aw_payload_addr;
wire [0:0] LsuL1Axi4Plugin_logic_axi_aw_payload_id;
wire [7:0] LsuL1Axi4Plugin_logic_axi_aw_payload_len;
wire [2:0] LsuL1Axi4Plugin_logic_axi_aw_payload_size;
wire [1:0] LsuL1Axi4Plugin_logic_axi_aw_payload_burst;
wire [3:0] LsuL1Axi4Plugin_logic_axi_aw_payload_cache;
wire [2:0] LsuL1Axi4Plugin_logic_axi_aw_payload_prot;
wire  LsuL1Axi4Plugin_logic_axi_w_valid;
wire  LsuL1Axi4Plugin_logic_axi_w_ready;
wire [63:0] LsuL1Axi4Plugin_logic_axi_w_payload_data;
wire [7:0] LsuL1Axi4Plugin_logic_axi_w_payload_strb;
wire  LsuL1Axi4Plugin_logic_axi_w_payload_last;
wire  LsuL1Axi4Plugin_logic_axi_b_valid;
wire  LsuL1Axi4Plugin_logic_axi_b_ready;
wire [0:0] LsuL1Axi4Plugin_logic_axi_b_payload_id;
wire [1:0] LsuL1Axi4Plugin_logic_axi_b_payload_resp;
wire  LsuL1Axi4Plugin_logic_axi_ar_valid;
wire  LsuL1Axi4Plugin_logic_axi_ar_ready;
wire [31:0] LsuL1Axi4Plugin_logic_axi_ar_payload_addr;
wire [0:0] LsuL1Axi4Plugin_logic_axi_ar_payload_id;
wire [7:0] LsuL1Axi4Plugin_logic_axi_ar_payload_len;
wire [2:0] LsuL1Axi4Plugin_logic_axi_ar_payload_size;
wire [1:0] LsuL1Axi4Plugin_logic_axi_ar_payload_burst;
wire [3:0] LsuL1Axi4Plugin_logic_axi_ar_payload_cache;
wire [2:0] LsuL1Axi4Plugin_logic_axi_ar_payload_prot;
wire  LsuL1Axi4Plugin_logic_axi_r_valid;
wire  LsuL1Axi4Plugin_logic_axi_r_ready;
wire [63:0] LsuL1Axi4Plugin_logic_axi_r_payload_data;
wire [0:0] LsuL1Axi4Plugin_logic_axi_r_payload_id;
wire [1:0] LsuL1Axi4Plugin_logic_axi_r_payload_resp;
wire  LsuL1Axi4Plugin_logic_axi_r_payload_last;
wire  FetchL1Axi4Plugin_logic_axi_ar_valid;
wire  FetchL1Axi4Plugin_logic_axi_ar_ready;
wire [31:0] FetchL1Axi4Plugin_logic_axi_ar_payload_addr;
wire [0:0] FetchL1Axi4Plugin_logic_axi_ar_payload_id;
wire [7:0] FetchL1Axi4Plugin_logic_axi_ar_payload_len;
wire [2:0] FetchL1Axi4Plugin_logic_axi_ar_payload_size;
wire [1:0] FetchL1Axi4Plugin_logic_axi_ar_payload_burst;
wire [3:0] FetchL1Axi4Plugin_logic_axi_ar_payload_cache;
wire [2:0] FetchL1Axi4Plugin_logic_axi_ar_payload_prot;
wire  FetchL1Axi4Plugin_logic_axi_r_valid;
wire  FetchL1Axi4Plugin_logic_axi_r_ready;
wire [63:0] FetchL1Axi4Plugin_logic_axi_r_payload_data;
wire [0:0] FetchL1Axi4Plugin_logic_axi_r_payload_id;
wire [1:0] FetchL1Axi4Plugin_logic_axi_r_payload_resp;
wire  FetchL1Axi4Plugin_logic_axi_r_payload_last;
wire  LsuCachelessAxi4Plugin_logic_axi_aw_valid;
wire  LsuCachelessAxi4Plugin_logic_axi_aw_ready;
wire [31:0] LsuCachelessAxi4Plugin_logic_axi_aw_payload_addr;
wire [2:0] LsuCachelessAxi4Plugin_logic_axi_aw_payload_size;
wire [3:0] LsuCachelessAxi4Plugin_logic_axi_aw_payload_cache;
wire [2:0] LsuCachelessAxi4Plugin_logic_axi_aw_payload_prot;
wire  LsuCachelessAxi4Plugin_logic_axi_w_valid;
wire  LsuCachelessAxi4Plugin_logic_axi_w_ready;
wire [31:0] LsuCachelessAxi4Plugin_logic_axi_w_payload_data;
wire [3:0] LsuCachelessAxi4Plugin_logic_axi_w_payload_strb;
wire  LsuCachelessAxi4Plugin_logic_axi_w_payload_last;
wire  LsuCachelessAxi4Plugin_logic_axi_b_valid;
wire  LsuCachelessAxi4Plugin_logic_axi_b_ready;
wire [1:0] LsuCachelessAxi4Plugin_logic_axi_b_payload_resp;
wire  LsuCachelessAxi4Plugin_logic_axi_ar_valid;
wire  LsuCachelessAxi4Plugin_logic_axi_ar_ready;
wire [31:0] LsuCachelessAxi4Plugin_logic_axi_ar_payload_addr;
wire [2:0] LsuCachelessAxi4Plugin_logic_axi_ar_payload_size;
wire [3:0] LsuCachelessAxi4Plugin_logic_axi_ar_payload_cache;
wire [2:0] LsuCachelessAxi4Plugin_logic_axi_ar_payload_prot;
wire  LsuCachelessAxi4Plugin_logic_axi_r_valid;
wire  LsuCachelessAxi4Plugin_logic_axi_r_ready;
wire [31:0] LsuCachelessAxi4Plugin_logic_axi_r_payload_data;
wire [1:0] LsuCachelessAxi4Plugin_logic_axi_r_payload_resp;
wire  LsuCachelessAxi4Plugin_logic_axi_r_payload_last;
VexiiRiscv core(.PrivilegedPlugin_logic_rdtime(rdtime),.PrivilegedPlugin_logic_harts_0_int_m_timer(timer_irq),.PrivilegedPlugin_logic_harts_0_int_m_software(software_irq),.PrivilegedPlugin_logic_harts_0_int_m_external(external_irq),.LsuL1Axi4Plugin_logic_axi_aw_valid(LsuL1Axi4Plugin_logic_axi_aw_valid),.LsuL1Axi4Plugin_logic_axi_aw_ready(LsuL1Axi4Plugin_logic_axi_aw_ready),.LsuL1Axi4Plugin_logic_axi_aw_payload_addr(LsuL1Axi4Plugin_logic_axi_aw_payload_addr),.LsuL1Axi4Plugin_logic_axi_aw_payload_id(LsuL1Axi4Plugin_logic_axi_aw_payload_id),.LsuL1Axi4Plugin_logic_axi_aw_payload_len(LsuL1Axi4Plugin_logic_axi_aw_payload_len),.LsuL1Axi4Plugin_logic_axi_aw_payload_size(LsuL1Axi4Plugin_logic_axi_aw_payload_size),.LsuL1Axi4Plugin_logic_axi_aw_payload_burst(LsuL1Axi4Plugin_logic_axi_aw_payload_burst),.LsuL1Axi4Plugin_logic_axi_aw_payload_cache(LsuL1Axi4Plugin_logic_axi_aw_payload_cache),.LsuL1Axi4Plugin_logic_axi_aw_payload_prot(LsuL1Axi4Plugin_logic_axi_aw_payload_prot),.LsuL1Axi4Plugin_logic_axi_w_valid(LsuL1Axi4Plugin_logic_axi_w_valid),.LsuL1Axi4Plugin_logic_axi_w_ready(LsuL1Axi4Plugin_logic_axi_w_ready),.LsuL1Axi4Plugin_logic_axi_w_payload_data(LsuL1Axi4Plugin_logic_axi_w_payload_data),.LsuL1Axi4Plugin_logic_axi_w_payload_strb(LsuL1Axi4Plugin_logic_axi_w_payload_strb),.LsuL1Axi4Plugin_logic_axi_w_payload_last(LsuL1Axi4Plugin_logic_axi_w_payload_last),.LsuL1Axi4Plugin_logic_axi_b_valid(LsuL1Axi4Plugin_logic_axi_b_valid),.LsuL1Axi4Plugin_logic_axi_b_ready(LsuL1Axi4Plugin_logic_axi_b_ready),.LsuL1Axi4Plugin_logic_axi_b_payload_id(LsuL1Axi4Plugin_logic_axi_b_payload_id),.LsuL1Axi4Plugin_logic_axi_b_payload_resp(LsuL1Axi4Plugin_logic_axi_b_payload_resp),.LsuL1Axi4Plugin_logic_axi_ar_valid(LsuL1Axi4Plugin_logic_axi_ar_valid),.LsuL1Axi4Plugin_logic_axi_ar_ready(LsuL1Axi4Plugin_logic_axi_ar_ready),.LsuL1Axi4Plugin_logic_axi_ar_payload_addr(LsuL1Axi4Plugin_logic_axi_ar_payload_addr),.LsuL1Axi4Plugin_logic_axi_ar_payload_id(LsuL1Axi4Plugin_logic_axi_ar_payload_id),.LsuL1Axi4Plugin_logic_axi_ar_payload_len(LsuL1Axi4Plugin_logic_axi_ar_payload_len),.LsuL1Axi4Plugin_logic_axi_ar_payload_size(LsuL1Axi4Plugin_logic_axi_ar_payload_size),.LsuL1Axi4Plugin_logic_axi_ar_payload_burst(LsuL1Axi4Plugin_logic_axi_ar_payload_burst),.LsuL1Axi4Plugin_logic_axi_ar_payload_cache(LsuL1Axi4Plugin_logic_axi_ar_payload_cache),.LsuL1Axi4Plugin_logic_axi_ar_payload_prot(LsuL1Axi4Plugin_logic_axi_ar_payload_prot),.LsuL1Axi4Plugin_logic_axi_r_valid(LsuL1Axi4Plugin_logic_axi_r_valid),.LsuL1Axi4Plugin_logic_axi_r_ready(LsuL1Axi4Plugin_logic_axi_r_ready),.LsuL1Axi4Plugin_logic_axi_r_payload_data(LsuL1Axi4Plugin_logic_axi_r_payload_data),.LsuL1Axi4Plugin_logic_axi_r_payload_id(LsuL1Axi4Plugin_logic_axi_r_payload_id),.LsuL1Axi4Plugin_logic_axi_r_payload_resp(LsuL1Axi4Plugin_logic_axi_r_payload_resp),.LsuL1Axi4Plugin_logic_axi_r_payload_last(LsuL1Axi4Plugin_logic_axi_r_payload_last),.FetchL1Axi4Plugin_logic_axi_ar_valid(FetchL1Axi4Plugin_logic_axi_ar_valid),.FetchL1Axi4Plugin_logic_axi_ar_ready(FetchL1Axi4Plugin_logic_axi_ar_ready),.FetchL1Axi4Plugin_logic_axi_ar_payload_addr(FetchL1Axi4Plugin_logic_axi_ar_payload_addr),.FetchL1Axi4Plugin_logic_axi_ar_payload_id(FetchL1Axi4Plugin_logic_axi_ar_payload_id),.FetchL1Axi4Plugin_logic_axi_ar_payload_len(FetchL1Axi4Plugin_logic_axi_ar_payload_len),.FetchL1Axi4Plugin_logic_axi_ar_payload_size(FetchL1Axi4Plugin_logic_axi_ar_payload_size),.FetchL1Axi4Plugin_logic_axi_ar_payload_burst(FetchL1Axi4Plugin_logic_axi_ar_payload_burst),.FetchL1Axi4Plugin_logic_axi_ar_payload_cache(FetchL1Axi4Plugin_logic_axi_ar_payload_cache),.FetchL1Axi4Plugin_logic_axi_ar_payload_prot(FetchL1Axi4Plugin_logic_axi_ar_payload_prot),.FetchL1Axi4Plugin_logic_axi_r_valid(FetchL1Axi4Plugin_logic_axi_r_valid),.FetchL1Axi4Plugin_logic_axi_r_ready(FetchL1Axi4Plugin_logic_axi_r_ready),.FetchL1Axi4Plugin_logic_axi_r_payload_data(FetchL1Axi4Plugin_logic_axi_r_payload_data),.FetchL1Axi4Plugin_logic_axi_r_payload_id(FetchL1Axi4Plugin_logic_axi_r_payload_id),.FetchL1Axi4Plugin_logic_axi_r_payload_resp(FetchL1Axi4Plugin_logic_axi_r_payload_resp),.FetchL1Axi4Plugin_logic_axi_r_payload_last(FetchL1Axi4Plugin_logic_axi_r_payload_last),.LsuCachelessAxi4Plugin_logic_axi_aw_valid(LsuCachelessAxi4Plugin_logic_axi_aw_valid),.LsuCachelessAxi4Plugin_logic_axi_aw_ready(LsuCachelessAxi4Plugin_logic_axi_aw_ready),.LsuCachelessAxi4Plugin_logic_axi_aw_payload_addr(LsuCachelessAxi4Plugin_logic_axi_aw_payload_addr),.LsuCachelessAxi4Plugin_logic_axi_aw_payload_size(LsuCachelessAxi4Plugin_logic_axi_aw_payload_size),.LsuCachelessAxi4Plugin_logic_axi_aw_payload_cache(LsuCachelessAxi4Plugin_logic_axi_aw_payload_cache),.LsuCachelessAxi4Plugin_logic_axi_aw_payload_prot(LsuCachelessAxi4Plugin_logic_axi_aw_payload_prot),.LsuCachelessAxi4Plugin_logic_axi_w_valid(LsuCachelessAxi4Plugin_logic_axi_w_valid),.LsuCachelessAxi4Plugin_logic_axi_w_ready(LsuCachelessAxi4Plugin_logic_axi_w_ready),.LsuCachelessAxi4Plugin_logic_axi_w_payload_data(LsuCachelessAxi4Plugin_logic_axi_w_payload_data),.LsuCachelessAxi4Plugin_logic_axi_w_payload_strb(LsuCachelessAxi4Plugin_logic_axi_w_payload_strb),.LsuCachelessAxi4Plugin_logic_axi_w_payload_last(LsuCachelessAxi4Plugin_logic_axi_w_payload_last),.LsuCachelessAxi4Plugin_logic_axi_b_valid(LsuCachelessAxi4Plugin_logic_axi_b_valid),.LsuCachelessAxi4Plugin_logic_axi_b_ready(LsuCachelessAxi4Plugin_logic_axi_b_ready),.LsuCachelessAxi4Plugin_logic_axi_b_payload_resp(LsuCachelessAxi4Plugin_logic_axi_b_payload_resp),.LsuCachelessAxi4Plugin_logic_axi_ar_valid(LsuCachelessAxi4Plugin_logic_axi_ar_valid),.LsuCachelessAxi4Plugin_logic_axi_ar_ready(LsuCachelessAxi4Plugin_logic_axi_ar_ready),.LsuCachelessAxi4Plugin_logic_axi_ar_payload_addr(LsuCachelessAxi4Plugin_logic_axi_ar_payload_addr),.LsuCachelessAxi4Plugin_logic_axi_ar_payload_size(LsuCachelessAxi4Plugin_logic_axi_ar_payload_size),.LsuCachelessAxi4Plugin_logic_axi_ar_payload_cache(LsuCachelessAxi4Plugin_logic_axi_ar_payload_cache),.LsuCachelessAxi4Plugin_logic_axi_ar_payload_prot(LsuCachelessAxi4Plugin_logic_axi_ar_payload_prot),.LsuCachelessAxi4Plugin_logic_axi_r_valid(LsuCachelessAxi4Plugin_logic_axi_r_valid),.LsuCachelessAxi4Plugin_logic_axi_r_ready(LsuCachelessAxi4Plugin_logic_axi_r_ready),.LsuCachelessAxi4Plugin_logic_axi_r_payload_data(LsuCachelessAxi4Plugin_logic_axi_r_payload_data),.LsuCachelessAxi4Plugin_logic_axi_r_payload_resp(LsuCachelessAxi4Plugin_logic_axi_r_payload_resp),.LsuCachelessAxi4Plugin_logic_axi_r_payload_last(LsuCachelessAxi4Plugin_logic_axi_r_payload_last),.clk(clk),.reset(reset));
wire  cache_arvalid;
wire  cache_arready;
wire [31:0] cache_araddr;
wire [3-1:0] cache_arid;
wire [7:0] cache_arlen;
wire [2:0] cache_arsize;
wire [1:0] cache_arburst;
wire [3:0] cache_arcache;
wire [2:0] cache_arprot;
wire  cache_rvalid;
wire  cache_rready;
wire [31:0] cache_rdata;
wire [3-1:0] cache_rid;
wire [1:0] cache_rresp;
wire  cache_rlast;
wire  cache_awvalid;
wire  cache_awready;
wire [31:0] cache_awaddr;
wire [3-1:0] cache_awid;
wire [7:0] cache_awlen;
wire [2:0] cache_awsize;
wire [1:0] cache_awburst;
wire [3:0] cache_awcache;
wire [2:0] cache_awprot;
wire  cache_wvalid;
wire  cache_wready;
wire [31:0] cache_wdata;
wire [3:0] cache_wstrb;
wire  cache_wlast;
wire  cache_bvalid;
wire  cache_bready;
wire [3-1:0] cache_bid;
wire [1:0] cache_bresp;
d2el_axi64_l2_bridge #(.SID_W(1),.MID_W(4)) bridge_i(.clk(clk),.reset(reset),.s_arvalid(FetchL1Axi4Plugin_logic_axi_ar_valid),.s_arready(FetchL1Axi4Plugin_logic_axi_ar_ready),.s_araddr(FetchL1Axi4Plugin_logic_axi_ar_payload_addr),.s_arid(FetchL1Axi4Plugin_logic_axi_ar_payload_id),.s_arlen(FetchL1Axi4Plugin_logic_axi_ar_payload_len),.s_arsize(FetchL1Axi4Plugin_logic_axi_ar_payload_size),.s_arburst(FetchL1Axi4Plugin_logic_axi_ar_payload_burst),.s_arcache(FetchL1Axi4Plugin_logic_axi_ar_payload_cache),.s_arprot(FetchL1Axi4Plugin_logic_axi_ar_payload_prot),.s_rvalid(FetchL1Axi4Plugin_logic_axi_r_valid),.s_rready(FetchL1Axi4Plugin_logic_axi_r_ready),.s_rdata(FetchL1Axi4Plugin_logic_axi_r_payload_data),.s_rid(FetchL1Axi4Plugin_logic_axi_r_payload_id),.s_rresp(FetchL1Axi4Plugin_logic_axi_r_payload_resp),.s_rlast(FetchL1Axi4Plugin_logic_axi_r_payload_last),.s_awvalid('0),.s_awready(),.s_awaddr('0),.s_awid('0),.s_awlen('0),.s_awsize('0),.s_awburst('0),.s_awcache('0),.s_awprot('0),.s_wvalid('0),.s_wready(),.s_wdata('0),.s_wstrb('0),.s_wlast('0),.s_bvalid(),.s_bready('0),.s_bid(),.s_bresp(),.m_arvalid(i_arvalid),.m_arready(i_arready),.m_araddr(i_araddr),.m_arid(i_arid),.m_arlen(i_arlen),.m_arsize(i_arsize),.m_arburst(i_arburst),.m_arcache(i_arcache),.m_arprot(i_arprot),.m_rvalid(i_rvalid),.m_rready(i_rready),.m_rdata(i_rdata),.m_rid(i_rid),.m_rresp(i_rresp),.m_rlast(i_rlast),.m_awvalid(i_awvalid),.m_awready(i_awready),.m_awaddr(i_awaddr),.m_awid(i_awid),.m_awlen(i_awlen),.m_awsize(i_awsize),.m_awburst(i_awburst),.m_awcache(i_awcache),.m_awprot(i_awprot),.m_wvalid(i_wvalid),.m_wready(i_wready),.m_wdata(i_wdata),.m_wstrb(i_wstrb),.m_wlast(i_wlast),.m_bvalid(i_bvalid),.m_bready(i_bready),.m_bid(i_bid),.m_bresp(i_bresp));
d2el_axi64_l2_bridge #(.SID_W(1),.MID_W(3)) bridge_d(.clk(clk),.reset(reset),.s_arvalid(LsuL1Axi4Plugin_logic_axi_ar_valid),.s_arready(LsuL1Axi4Plugin_logic_axi_ar_ready),.s_araddr(LsuL1Axi4Plugin_logic_axi_ar_payload_addr),.s_arid(LsuL1Axi4Plugin_logic_axi_ar_payload_id),.s_arlen(LsuL1Axi4Plugin_logic_axi_ar_payload_len),.s_arsize(LsuL1Axi4Plugin_logic_axi_ar_payload_size),.s_arburst(LsuL1Axi4Plugin_logic_axi_ar_payload_burst),.s_arcache(LsuL1Axi4Plugin_logic_axi_ar_payload_cache),.s_arprot(LsuL1Axi4Plugin_logic_axi_ar_payload_prot),.s_rvalid(LsuL1Axi4Plugin_logic_axi_r_valid),.s_rready(LsuL1Axi4Plugin_logic_axi_r_ready),.s_rdata(LsuL1Axi4Plugin_logic_axi_r_payload_data),.s_rid(LsuL1Axi4Plugin_logic_axi_r_payload_id),.s_rresp(LsuL1Axi4Plugin_logic_axi_r_payload_resp),.s_rlast(LsuL1Axi4Plugin_logic_axi_r_payload_last),.s_awvalid(LsuL1Axi4Plugin_logic_axi_aw_valid),.s_awready(LsuL1Axi4Plugin_logic_axi_aw_ready),.s_awaddr(LsuL1Axi4Plugin_logic_axi_aw_payload_addr),.s_awid(LsuL1Axi4Plugin_logic_axi_aw_payload_id),.s_awlen(LsuL1Axi4Plugin_logic_axi_aw_payload_len),.s_awsize(LsuL1Axi4Plugin_logic_axi_aw_payload_size),.s_awburst(LsuL1Axi4Plugin_logic_axi_aw_payload_burst),.s_awcache(LsuL1Axi4Plugin_logic_axi_aw_payload_cache),.s_awprot(LsuL1Axi4Plugin_logic_axi_aw_payload_prot),.s_wvalid(LsuL1Axi4Plugin_logic_axi_w_valid),.s_wready(LsuL1Axi4Plugin_logic_axi_w_ready),.s_wdata(LsuL1Axi4Plugin_logic_axi_w_payload_data),.s_wstrb(LsuL1Axi4Plugin_logic_axi_w_payload_strb),.s_wlast(LsuL1Axi4Plugin_logic_axi_w_payload_last),.s_bvalid(LsuL1Axi4Plugin_logic_axi_b_valid),.s_bready(LsuL1Axi4Plugin_logic_axi_b_ready),.s_bid(LsuL1Axi4Plugin_logic_axi_b_payload_id),.s_bresp(LsuL1Axi4Plugin_logic_axi_b_payload_resp),.m_arvalid(cache_arvalid),.m_arready(cache_arready),.m_araddr(cache_araddr),.m_arid(cache_arid),.m_arlen(cache_arlen),.m_arsize(cache_arsize),.m_arburst(cache_arburst),.m_arcache(cache_arcache),.m_arprot(cache_arprot),.m_rvalid(cache_rvalid),.m_rready(cache_rready),.m_rdata(cache_rdata),.m_rid(cache_rid),.m_rresp(cache_rresp),.m_rlast(cache_rlast),.m_awvalid(cache_awvalid),.m_awready(cache_awready),.m_awaddr(cache_awaddr),.m_awid(cache_awid),.m_awlen(cache_awlen),.m_awsize(cache_awsize),.m_awburst(cache_awburst),.m_awcache(cache_awcache),.m_awprot(cache_awprot),.m_wvalid(cache_wvalid),.m_wready(cache_wready),.m_wdata(cache_wdata),.m_wstrb(cache_wstrb),.m_wlast(cache_wlast),.m_bvalid(cache_bvalid),.m_bready(cache_bready),.m_bid(cache_bid),.m_bresp(cache_bresp));
D2elAxiMerge merge(.io_inputs_0_aw_valid(cache_awvalid),.io_inputs_0_aw_ready(cache_awready),.io_inputs_0_aw_payload_addr(cache_awaddr),.io_inputs_0_aw_payload_id(cache_awid),.io_inputs_0_aw_payload_len(cache_awlen),.io_inputs_0_aw_payload_size(cache_awsize),.io_inputs_0_aw_payload_burst(cache_awburst),.io_inputs_0_aw_payload_cache(cache_awcache),.io_inputs_0_aw_payload_prot(cache_awprot),.io_inputs_0_w_valid(cache_wvalid),.io_inputs_0_w_ready(cache_wready),.io_inputs_0_w_payload_data(cache_wdata),.io_inputs_0_w_payload_strb(cache_wstrb),.io_inputs_0_w_payload_last(cache_wlast),.io_inputs_0_b_valid(cache_bvalid),.io_inputs_0_b_ready(cache_bready),.io_inputs_0_b_payload_id(cache_bid),.io_inputs_0_b_payload_resp(cache_bresp),.io_inputs_0_ar_valid(cache_arvalid),.io_inputs_0_ar_ready(cache_arready),.io_inputs_0_ar_payload_addr(cache_araddr),.io_inputs_0_ar_payload_id(cache_arid),.io_inputs_0_ar_payload_len(cache_arlen),.io_inputs_0_ar_payload_size(cache_arsize),.io_inputs_0_ar_payload_burst(cache_arburst),.io_inputs_0_ar_payload_cache(cache_arcache),.io_inputs_0_ar_payload_prot(cache_arprot),.io_inputs_0_r_valid(cache_rvalid),.io_inputs_0_r_ready(cache_rready),.io_inputs_0_r_payload_data(cache_rdata),.io_inputs_0_r_payload_id(cache_rid),.io_inputs_0_r_payload_resp(cache_rresp),.io_inputs_0_r_payload_last(cache_rlast),.io_inputs_1_aw_valid(LsuCachelessAxi4Plugin_logic_axi_aw_valid),.io_inputs_1_aw_ready(LsuCachelessAxi4Plugin_logic_axi_aw_ready),.io_inputs_1_aw_payload_addr(LsuCachelessAxi4Plugin_logic_axi_aw_payload_addr),.io_inputs_1_aw_payload_id('0),.io_inputs_1_aw_payload_len('0),.io_inputs_1_aw_payload_size(LsuCachelessAxi4Plugin_logic_axi_aw_payload_size),.io_inputs_1_aw_payload_burst(2'b01),.io_inputs_1_aw_payload_cache(LsuCachelessAxi4Plugin_logic_axi_aw_payload_cache),.io_inputs_1_aw_payload_prot(LsuCachelessAxi4Plugin_logic_axi_aw_payload_prot),.io_inputs_1_w_valid(LsuCachelessAxi4Plugin_logic_axi_w_valid),.io_inputs_1_w_ready(LsuCachelessAxi4Plugin_logic_axi_w_ready),.io_inputs_1_w_payload_data(LsuCachelessAxi4Plugin_logic_axi_w_payload_data),.io_inputs_1_w_payload_strb(LsuCachelessAxi4Plugin_logic_axi_w_payload_strb),.io_inputs_1_w_payload_last(LsuCachelessAxi4Plugin_logic_axi_w_payload_last),.io_inputs_1_b_valid(LsuCachelessAxi4Plugin_logic_axi_b_valid),.io_inputs_1_b_ready(LsuCachelessAxi4Plugin_logic_axi_b_ready),.io_inputs_1_b_payload_id(),.io_inputs_1_b_payload_resp(LsuCachelessAxi4Plugin_logic_axi_b_payload_resp),.io_inputs_1_ar_valid(LsuCachelessAxi4Plugin_logic_axi_ar_valid),.io_inputs_1_ar_ready(LsuCachelessAxi4Plugin_logic_axi_ar_ready),.io_inputs_1_ar_payload_addr(LsuCachelessAxi4Plugin_logic_axi_ar_payload_addr),.io_inputs_1_ar_payload_id('0),.io_inputs_1_ar_payload_len('0),.io_inputs_1_ar_payload_size(LsuCachelessAxi4Plugin_logic_axi_ar_payload_size),.io_inputs_1_ar_payload_burst(2'b01),.io_inputs_1_ar_payload_cache(LsuCachelessAxi4Plugin_logic_axi_ar_payload_cache),.io_inputs_1_ar_payload_prot(LsuCachelessAxi4Plugin_logic_axi_ar_payload_prot),.io_inputs_1_r_valid(LsuCachelessAxi4Plugin_logic_axi_r_valid),.io_inputs_1_r_ready(LsuCachelessAxi4Plugin_logic_axi_r_ready),.io_inputs_1_r_payload_data(LsuCachelessAxi4Plugin_logic_axi_r_payload_data),.io_inputs_1_r_payload_id(),.io_inputs_1_r_payload_resp(LsuCachelessAxi4Plugin_logic_axi_r_payload_resp),.io_inputs_1_r_payload_last(LsuCachelessAxi4Plugin_logic_axi_r_payload_last),.io_output_aw_valid(d_awvalid),.io_output_aw_ready(d_awready),.io_output_aw_payload_addr(d_awaddr),.io_output_aw_payload_id(d_awid),.io_output_aw_payload_len(d_awlen),.io_output_aw_payload_size(d_awsize),.io_output_aw_payload_burst(d_awburst),.io_output_aw_payload_cache(d_awcache),.io_output_aw_payload_prot(d_awprot),.io_output_w_valid(d_wvalid),.io_output_w_ready(d_wready),.io_output_w_payload_data(d_wdata),.io_output_w_payload_strb(d_wstrb),.io_output_w_payload_last(d_wlast),.io_output_b_valid(d_bvalid),.io_output_b_ready(d_bready),.io_output_b_payload_id(d_bid),.io_output_b_payload_resp(d_bresp),.io_output_ar_valid(d_arvalid),.io_output_ar_ready(d_arready),.io_output_ar_payload_addr(d_araddr),.io_output_ar_payload_id(d_arid),.io_output_ar_payload_len(d_arlen),.io_output_ar_payload_size(d_arsize),.io_output_ar_payload_burst(d_arburst),.io_output_ar_payload_cache(d_arcache),.io_output_ar_payload_prot(d_arprot),.io_output_r_valid(d_rvalid),.io_output_r_ready(d_rready),.io_output_r_payload_data(d_rdata),.io_output_r_payload_id(d_rid),.io_output_r_payload_resp(d_rresp),.io_output_r_payload_last(d_rlast),.clk(clk),.reset(reset));
endmodule
