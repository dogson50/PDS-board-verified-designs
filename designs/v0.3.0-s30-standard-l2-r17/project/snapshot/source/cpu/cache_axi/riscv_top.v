//-----------------------------------------------------------------
//                         RISC-V Top
//                            V0.6
//                     Ultra-Embedded.com
//                     Copyright 2014-2019
//
//                   admin@ultra-embedded.com
//
//                       License: BSD
//-----------------------------------------------------------------
//
// Copyright (c) 2014, Ultra-Embedded.com
// All rights reserved.
// 
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions 
// are met:
//   - Redistributions of source code must retain the above copyright
//     notice, this list of conditions and the following disclaimer.
//   - Redistributions in binary form must reproduce the above copyright
//     notice, this list of conditions and the following disclaimer 
//     in the documentation and/or other materials provided with the 
//     distribution.
//   - Neither the name of the author nor the names of its contributors 
//     may be used to endorse or promote products derived from this 
//     software without specific prior written permission.
// 
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS 
// "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT 
// LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR 
// A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR BE 
// LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR 
// CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF 
// SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR 
// BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF 
// LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF 
// THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF 
// SUCH DAMAGE.
//-----------------------------------------------------------------

//-----------------------------------------------------------------
//                          Generated File
//-----------------------------------------------------------------
// CPU 与缓存的内部集成层：riscv_core 产生取指/访存请求，I/D Cache 各自转换为 AXI。
// 本层没有总线矩阵、存储器或 DDR 控制器；axi_i 与 axi_d 是两个独立的 32 位主端口。
// rst_i 为高有效异步复位；启动地址和中断直接传到核心，不在这里生成或同步。
module riscv_top
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     // CORE_ID 送入核心的 CPU 标识；缓存范围只决定普通数据访存是否进入 DCache。
     // ICache 没有同样的地址旁路判定；维护请求的 cacheable 属性由核心 LSU 强制置位。
     parameter CORE_ID          = 0
    ,parameter MEM_CACHE_ADDR_MIN = 0
    ,parameter MEM_CACHE_ADDR_MAX = 32'hffffffff
     ,parameter ENABLE_BRANCH_PREDICTOR = 0
     ,parameter ENABLE_BRANCH_PREDICTOR_REDIRECT = 0
     ,parameter REGISTERED_BRANCH_REDIRECT = 0
     ,parameter REGISTER_DIV_COMPLETE = 0
     ,parameter SUPPORT_REGFILE_DISTRIBUTED = 0
    // Optional registered decode stage; the application enables it to
    // shorten the I-cache-to-issue timing path.
    ,parameter EXTRA_DECODE_STAGE = 0
    ,parameter SUPPORT_LOAD_BYPASS = 0
    // When disabled, the scoreboard waits for the registered E2 MUL result.
    // This removes the long combinational multiplier-to-issue path.
    ,parameter SUPPORT_MUL_BYPASS = 0
    ,parameter SUPPORT_MUL_E1_BYPASS = 0
    ,parameter REGISTER_MEM_COMPLETE = 0
    ,parameter MEM_WB_ALIGN = 0
    ,parameter DPORT_REQUEST_SKID = 0
    ,parameter ENABLE_CUSTOM_DOT4 = 0
    ,parameter USE_PARTIAL_MULTIPLIER = 0
    ,parameter MUL_REDUCE_AT_WB = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // 两组 AXI 均以 VALID && READY 完成各通道传输；LEN 表示拍数减一。
    // 上游接口只包含缓存实际使用的 AXI 字段；SIZE/PROT 等由 cpu_subsystem 补充。
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           axi_i_awready_i
    ,input           axi_i_wready_i
    ,input           axi_i_bvalid_i
    ,input  [  1:0]  axi_i_bresp_i
    ,input  [  3:0]  axi_i_bid_i
    ,input           axi_i_arready_i
    ,input           axi_i_rvalid_i
    ,input  [ 31:0]  axi_i_rdata_i
    ,input  [  1:0]  axi_i_rresp_i
    ,input  [  3:0]  axi_i_rid_i
    ,input           axi_i_rlast_i
    ,input           axi_d_awready_i
    ,input           axi_d_wready_i
    ,input           axi_d_bvalid_i
    ,input  [  1:0]  axi_d_bresp_i
    ,input  [  3:0]  axi_d_bid_i
    ,input           axi_d_arready_i
    ,input           axi_d_rvalid_i
    ,input  [ 31:0]  axi_d_rdata_i
    ,input  [  1:0]  axi_d_rresp_i
    ,input  [  3:0]  axi_d_rid_i
    ,input           axi_d_rlast_i
    ,input           intr_i
    ,input           timer_intr_i
    ,input  [ 31:0]  reset_vector_i

    // Outputs
    ,output          l2_invalidate_o
    // L1 maintenance is completed before this request is emitted.  The
    // request remains a one-cycle token; the storage wrapper may queue it
    // while the unified L2 is busy.
    ,input           l2_maint_done_i
    ,input           l2_maint_error_i
    ,output          l2_maint_req_o
    ,output [  1:0]  l2_maint_cmd_o
    ,output [ 31:0]  l2_maint_addr_o
    ,output          axi_i_awvalid_o
    ,output [ 31:0]  axi_i_awaddr_o
    ,output [  3:0]  axi_i_awid_o
    ,output [  7:0]  axi_i_awlen_o
    ,output [  1:0]  axi_i_awburst_o
    ,output          axi_i_wvalid_o
    ,output [ 31:0]  axi_i_wdata_o
    ,output [  3:0]  axi_i_wstrb_o
    ,output          axi_i_wlast_o
    ,output          axi_i_bready_o
    ,output          axi_i_arvalid_o
    ,output [ 31:0]  axi_i_araddr_o
    ,output [  3:0]  axi_i_arid_o
    ,output [  7:0]  axi_i_arlen_o
    ,output [  1:0]  axi_i_arburst_o
    ,output          axi_i_rready_o
    ,output          axi_d_awvalid_o
    ,output [ 31:0]  axi_d_awaddr_o
    ,output [  3:0]  axi_d_awid_o
    ,output [  7:0]  axi_d_awlen_o
    ,output [  1:0]  axi_d_awburst_o
    ,output          axi_d_wvalid_o
    ,output [ 31:0]  axi_d_wdata_o
    ,output [  3:0]  axi_d_wstrb_o
    ,output          axi_d_wlast_o
    ,output          axi_d_bready_o
    ,output          axi_d_arvalid_o
    ,output [ 31:0]  axi_d_araddr_o
    ,output [  3:0]  axi_d_arid_o
    ,output [  7:0]  axi_d_arlen_o
    ,output [  1:0]  axi_d_arburst_o
    ,output          axi_d_rready_o
);

// 核心侧为内部缓存接口：accept 接受请求，valid/ack 返回完成，error 上报访存异常。
// 取指接口返回一个 32 位指令；数据接口携带 4 位字节写掩码及 11 位请求/响应标签。
// flush/invalidate/writeback 由核心发起，缓存完成相应维护后恢复接受普通访问。
wire           icache_valid_w;
wire           icache_flush_w;
wire           dcache_flush_w;
wire           dcache_invalidate_w;
wire           dcache_ack_w;
wire  [ 10:0]  dcache_resp_tag_w;
wire  [ 31:0]  icache_inst_w;
wire  [ 31:0]  cpu_id_w = CORE_ID;
wire           dcache_rd_w;
wire  [ 31:0]  dcache_addr_w;
wire           dcache_accept_w;
wire           icache_invalidate_w;
wire           dcache_writeback_w;
wire  [ 10:0]  dcache_req_tag_w;
wire           dcache_cacheable_w;
wire           icache_error_w;
wire  [ 31:0]  dcache_data_rd_w;
wire           icache_accept_w;
wire  [  3:0]  dcache_wr_w;
wire  [ 31:0]  icache_pc_w;
wire           icache_rd_w;
wire           dcache_error_w;
wire  [ 31:0]  dcache_data_wr_w;

// L2 maintenance is a two-level operation.  The core's maintenance request
// must stay blocked after the L1 accepts it until L1 has acknowledged and the
// L2 has completed its own writeback/invalidate operation.
// 数据通路：LSU -> 缓存/非缓存分流 -> 共用 AXI 转换器 -> axi_d。
// 缓存访问支持整行回填/脏行写回；非缓存访问用于 MMIO 或共享 DMA 缓冲区。
// One request skid entry cuts the cache-ready return path to the LSU.
// Empty requests fall through; only a refused request is stored. Responses
// retain the original in-order path and all request sidebands move together.
wire [31:0]  dport_addr_w;
wire [31:0]  dport_data_wr_w;
wire         dport_rd_w;
wire [3:0]   dport_wr_w;
wire         dport_cacheable_w;
wire [10:0]  dport_req_tag_w;
wire         dport_invalidate_w;
wire         dport_writeback_w;
wire         dport_flush_w;
wire dport_accept_w;

reg            l2_maint_wait_q;
reg            l2_maint_l1_done_q;
reg            l2_maint_core_ack_q;
reg            l2_maint_core_error_q;
reg  [  1:0]   l2_maint_cmd_q;
reg  [ 31:0]   l2_maint_addr_q;
wire           dcache_maintenance_w = dport_flush_w || dport_writeback_w || dport_invalidate_w;
wire           l2_maint_block_w = l2_maint_wait_q || l2_maint_core_ack_q;
wire           dcache_accept_core_w = dcache_accept_w && !l2_maint_block_w;
wire           dcache_ack_core_w = (l2_maint_wait_q || l2_maint_core_ack_q) ?
                                    l2_maint_core_ack_q : dcache_ack_w;
wire           dcache_error_core_w = (l2_maint_wait_q || l2_maint_core_ack_q) ?
                                      l2_maint_core_error_q : dcache_error_w;
wire           l2_maint_l1_req_w = l2_maint_wait_q && !l2_maint_l1_done_q &&
                                    dcache_ack_w && !dcache_error_w;
assign l2_maint_req_o = l2_maint_l1_req_w;
assign l2_maint_cmd_o = l2_maint_cmd_q;
assign l2_maint_addr_o = l2_maint_addr_q;

always @(posedge clk_i or posedge rst_i) begin
    if (rst_i) begin
        l2_maint_wait_q       <= 1'b0;
        l2_maint_l1_done_q    <= 1'b0;
        l2_maint_core_ack_q   <= 1'b0;
        l2_maint_core_error_q <= 1'b0;
        l2_maint_cmd_q        <= 2'b0;
        l2_maint_addr_q       <= 32'b0;
    end else begin
        // The completion token is visible to the core for exactly one cycle.
        l2_maint_core_ack_q   <= 1'b0;
        l2_maint_core_error_q <= 1'b0;

        if (!l2_maint_wait_q && !l2_maint_core_ack_q &&
            dcache_accept_w && dcache_maintenance_w) begin
            l2_maint_wait_q    <= 1'b1;
            l2_maint_l1_done_q <= 1'b0;
            l2_maint_cmd_q     <= dport_flush_w ? 2'd1 :
                                  dport_writeback_w ? 2'd2 : 2'd3;
            l2_maint_addr_q    <= dport_addr_w;
        end

        // L1 errors terminate the operation without touching L2.  A clean L1
        // acknowledgement emits the one-cycle L2 maintenance token above.
        if (l2_maint_wait_q && dcache_ack_w) begin
            l2_maint_l1_done_q <= 1'b1;
            if (dcache_error_w) begin
                l2_maint_wait_q       <= 1'b0;
                l2_maint_core_ack_q   <= 1'b1;
                l2_maint_core_error_q <= 1'b1;
            end
        end

        // The wrapper presents done/error only after the L2 maintenance FSM
        // reaches its terminal state.  Release the original CPU request then.
        if (l2_maint_wait_q && l2_maint_done_i) begin
            l2_maint_wait_q       <= 1'b0;
            l2_maint_core_ack_q   <= 1'b1;
            l2_maint_core_error_q <= l2_maint_error_i;
        end
    end
end

assign l2_invalidate_o = dcache_accept_w && (dcache_flush_w || dcache_invalidate_w || dcache_writeback_w);
generate if (DPORT_REQUEST_SKID != 0) begin : g_dport_request_skid
    wire request_w = dcache_rd_w || (|dcache_wr_w) ||
        dcache_invalidate_w || dcache_writeback_w || dcache_flush_w;
    wire [83:0] payload_w;
    wire valid_w;
    riscv_dport_request_skid #(.WIDTH(84)) u_skid (
        .clk_i(clk_i), .rst_i(rst_i), .s_valid_i(request_w),
        .s_payload_i({dcache_addr_w, dcache_data_wr_w, dcache_rd_w, dcache_wr_w, dcache_cacheable_w, dcache_req_tag_w, dcache_invalidate_w, dcache_writeback_w, dcache_flush_w}), .s_accept_o(dcache_accept_w),
        .m_valid_o(valid_w), .m_payload_o(payload_w), .m_accept_i(dport_accept_w)
    );
    assign {dport_addr_w, dport_data_wr_w, dport_rd_w, dport_wr_w, dport_cacheable_w, dport_req_tag_w, dport_invalidate_w, dport_writeback_w, dport_flush_w} = payload_w;
end else begin : g_dport_request_direct
    assign {dport_addr_w, dport_data_wr_w, dport_rd_w, dport_wr_w, dport_cacheable_w, dport_req_tag_w, dport_invalidate_w, dport_writeback_w, dport_flush_w} = {dcache_addr_w, dcache_data_wr_w, dcache_rd_w, dcache_wr_w, dcache_cacheable_w, dcache_req_tag_w, dcache_invalidate_w, dcache_writeback_w, dcache_flush_w};
    assign dcache_accept_w = dport_accept_w;
end endgenerate

dcache
u_dcache
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.mem_addr_i(l2_maint_block_w ? 32'b0 : dport_addr_w)
    ,.mem_data_wr_i(l2_maint_block_w ? 32'b0 : dport_data_wr_w)
    ,.mem_rd_i(l2_maint_block_w ? 1'b0 : dport_rd_w)
    ,.mem_wr_i(l2_maint_block_w ? 4'b0 : dport_wr_w)
    ,.mem_cacheable_i(l2_maint_block_w ? 1'b0 : dport_cacheable_w)
    ,.mem_req_tag_i(l2_maint_block_w ? 11'b0 : dport_req_tag_w)
    ,.mem_invalidate_i(l2_maint_block_w ? 1'b0 : dport_invalidate_w)
    ,.mem_writeback_i(l2_maint_block_w ? 1'b0 : dport_writeback_w)
    ,.mem_flush_i(l2_maint_block_w ? 1'b0 : dport_flush_w)
    ,.axi_awready_i(axi_d_awready_i)
    ,.axi_wready_i(axi_d_wready_i)
    ,.axi_bvalid_i(axi_d_bvalid_i)
    ,.axi_bresp_i(axi_d_bresp_i)
    ,.axi_bid_i(axi_d_bid_i)
    ,.axi_arready_i(axi_d_arready_i)
    ,.axi_rvalid_i(axi_d_rvalid_i)
    ,.axi_rdata_i(axi_d_rdata_i)
    ,.axi_rresp_i(axi_d_rresp_i)
    ,.axi_rid_i(axi_d_rid_i)
    ,.axi_rlast_i(axi_d_rlast_i)

    // Outputs
    ,.mem_data_rd_o(dcache_data_rd_w)
    ,.mem_accept_o(dport_accept_w)
    ,.mem_ack_o(dcache_ack_w)
    ,.mem_error_o(dcache_error_w)
    ,.mem_resp_tag_o(dcache_resp_tag_w)
    ,.axi_awvalid_o(axi_d_awvalid_o)
    ,.axi_awaddr_o(axi_d_awaddr_o)
    ,.axi_awid_o(axi_d_awid_o)
    ,.axi_awlen_o(axi_d_awlen_o)
    ,.axi_awburst_o(axi_d_awburst_o)
    ,.axi_wvalid_o(axi_d_wvalid_o)
    ,.axi_wdata_o(axi_d_wdata_o)
    ,.axi_wstrb_o(axi_d_wstrb_o)
    ,.axi_wlast_o(axi_d_wlast_o)
    ,.axi_bready_o(axi_d_bready_o)
    ,.axi_arvalid_o(axi_d_arvalid_o)
    ,.axi_araddr_o(axi_d_araddr_o)
    ,.axi_arid_o(axi_d_arid_o)
    ,.axi_arlen_o(axi_d_arlen_o)
    ,.axi_arburst_o(axi_d_arburst_o)
    ,.axi_rready_o(axi_d_rready_o)
);


// CPU 保留原核心的默认 RV32IM、机器态配置；这里仅透传缓存范围和可选性能参数。
// Cache 与 CPU 同时复位；reset_vector_i 在核心的启动流程中使用，外部需提供有效存储。
riscv_core
#(
     .MEM_CACHE_ADDR_MIN(MEM_CACHE_ADDR_MIN)
    ,.MEM_CACHE_ADDR_MAX(MEM_CACHE_ADDR_MAX)
     ,.ENABLE_BRANCH_PREDICTOR(ENABLE_BRANCH_PREDICTOR)
     ,.ENABLE_BRANCH_PREDICTOR_REDIRECT(ENABLE_BRANCH_PREDICTOR_REDIRECT)
     ,.REGISTERED_BRANCH_REDIRECT(REGISTERED_BRANCH_REDIRECT)
     ,.REGISTER_DIV_COMPLETE(REGISTER_DIV_COMPLETE)
     ,.SUPPORT_REGFILE_DISTRIBUTED(SUPPORT_REGFILE_DISTRIBUTED)
    ,.EXTRA_DECODE_STAGE(EXTRA_DECODE_STAGE)
    ,.SUPPORT_LOAD_BYPASS(SUPPORT_LOAD_BYPASS)
    ,.SUPPORT_MUL_BYPASS(((MUL_REDUCE_AT_WB != 0) && (USE_PARTIAL_MULTIPLIER != 0)) ? 0 : SUPPORT_MUL_BYPASS)
    ,.SUPPORT_MUL_E1_BYPASS(((MUL_REDUCE_AT_WB != 0) && (USE_PARTIAL_MULTIPLIER != 0)) ? 0 : SUPPORT_MUL_E1_BYPASS)
    ,.REGISTER_MEM_COMPLETE(REGISTER_MEM_COMPLETE)
    ,.MEM_WB_ALIGN(MEM_WB_ALIGN)
    ,.ENABLE_CUSTOM_DOT4(ENABLE_CUSTOM_DOT4)
    ,.USE_PARTIAL_MULTIPLIER(USE_PARTIAL_MULTIPLIER)
    ,.MUL_REDUCE_AT_WB(MUL_REDUCE_AT_WB)
)
u_core
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.mem_d_data_rd_i(dcache_data_rd_w)
    ,.mem_d_accept_i(dcache_accept_core_w)
    ,.mem_d_ack_i(dcache_ack_core_w)
    ,.mem_d_error_i(dcache_error_core_w)
    ,.mem_d_resp_tag_i(dcache_resp_tag_w)
    ,.mem_i_accept_i(icache_accept_w)
    ,.mem_i_valid_i(icache_valid_w)
    ,.mem_i_error_i(icache_error_w)
    ,.mem_i_inst_i(icache_inst_w)
    ,.intr_i(intr_i)
    ,.timer_intr_i(timer_intr_i)
    ,.reset_vector_i(reset_vector_i)
    ,.cpu_id_i(cpu_id_w)

    // Outputs
    ,.mem_d_addr_o(dcache_addr_w)
    ,.mem_d_data_wr_o(dcache_data_wr_w)
    ,.mem_d_rd_o(dcache_rd_w)
    ,.mem_d_wr_o(dcache_wr_w)
    ,.mem_d_cacheable_o(dcache_cacheable_w)
    ,.mem_d_req_tag_o(dcache_req_tag_w)
    ,.mem_d_invalidate_o(dcache_invalidate_w)
    ,.mem_d_writeback_o(dcache_writeback_w)
    ,.mem_d_flush_o(dcache_flush_w)
    ,.mem_i_rd_o(icache_rd_w)
    ,.mem_i_flush_o(icache_flush_w)
    ,.mem_i_invalidate_o(icache_invalidate_w)
    ,.mem_i_pc_o(icache_pc_w)
);


// 指令通路：取指 PC -> 两路组相联 ICache -> axi_i 的 AR/R 通道。
// ICache 对所有取指做缓存查找，写通道在 icache 内固定不发起事务。
// 两个 Cache 的默认本地 AXI_ID 都是 0；外围互连需按主端口区分响应来源。
icache
u_icache
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.req_rd_i(icache_rd_w)
    ,.req_flush_i(icache_flush_w)
    ,.req_invalidate_i(icache_invalidate_w)
    ,.req_pc_i(icache_pc_w)
    ,.axi_awready_i(axi_i_awready_i)
    ,.axi_wready_i(axi_i_wready_i)
    ,.axi_bvalid_i(axi_i_bvalid_i)
    ,.axi_bresp_i(axi_i_bresp_i)
    ,.axi_bid_i(axi_i_bid_i)
    ,.axi_arready_i(axi_i_arready_i)
    ,.axi_rvalid_i(axi_i_rvalid_i)
    ,.axi_rdata_i(axi_i_rdata_i)
    ,.axi_rresp_i(axi_i_rresp_i)
    ,.axi_rid_i(axi_i_rid_i)
    ,.axi_rlast_i(axi_i_rlast_i)

    // Outputs
    ,.req_accept_o(icache_accept_w)
    ,.req_valid_o(icache_valid_w)
    ,.req_error_o(icache_error_w)
    ,.req_inst_o(icache_inst_w)
    ,.axi_awvalid_o(axi_i_awvalid_o)
    ,.axi_awaddr_o(axi_i_awaddr_o)
    ,.axi_awid_o(axi_i_awid_o)
    ,.axi_awlen_o(axi_i_awlen_o)
    ,.axi_awburst_o(axi_i_awburst_o)
    ,.axi_wvalid_o(axi_i_wvalid_o)
    ,.axi_wdata_o(axi_i_wdata_o)
    ,.axi_wstrb_o(axi_i_wstrb_o)
    ,.axi_wlast_o(axi_i_wlast_o)
    ,.axi_bready_o(axi_i_bready_o)
    ,.axi_arvalid_o(axi_i_arvalid_o)
    ,.axi_araddr_o(axi_i_araddr_o)
    ,.axi_arid_o(axi_i_arid_o)
    ,.axi_arlen_o(axi_i_arlen_o)
    ,.axi_arburst_o(axi_i_arburst_o)
    ,.axi_rready_o(axi_i_rready_o)
);



endmodule

// Same-clock fall-through request buffer. No consume-and-replace when full:
// s_accept_o depends only on stored occupancy, never on downstream accept.
module riscv_dport_request_skid #(parameter WIDTH = 84) (
    input wire clk_i, input wire rst_i,
    input wire s_valid_i, input wire [WIDTH-1:0] s_payload_i,
    output wire s_accept_o,
    output wire m_valid_o, output wire [WIDTH-1:0] m_payload_o,
    input wire m_accept_i
);
    reg full_q;
    reg [WIDTH-1:0] payload_q;
    assign s_accept_o = !full_q;
    assign m_valid_o = full_q || s_valid_i;
    assign m_payload_o = full_q ? payload_q : s_payload_i;
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            full_q <= 1'b0;
        end else if (full_q) begin
            if (m_accept_i) full_q <= 1'b0;
        end else if (s_valid_i && !m_accept_i) begin
            full_q <= 1'b1;
        end
    end
    // Capture a candidate request while empty. Downstream accept controls
    // occupancy only; extra empty-state payload writes are externally invisible.
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) payload_q <= {WIDTH{1'b0}};
        else if (!full_q && s_valid_i) payload_q <= s_payload_i;
    end
endmodule
