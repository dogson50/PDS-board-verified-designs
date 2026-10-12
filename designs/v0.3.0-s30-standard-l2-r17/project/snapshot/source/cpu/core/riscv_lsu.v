//-----------------------------------------------------------------
//                         RISC-V Core
//                            V1.0.1
//                     Ultra-Embedded.com
//                     Copyright 2014-2019
//
//                   admin@ultra-embedded.com
//
//                       License: BSD
//-----------------------------------------------------------------
//
// Copyright (c) 2014-2019, Ultra-Embedded.com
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

// Load/Store 单元：计算有效地址、生成写字节使能、等待存储响应并整理加载数据。
// CPU 内部存储端口统一传输 32 位对齐字；字节/半字访问由字节使能和读回截取完成。
// 对齐错误不发送真实存储访问，而在流水线中生成一次完成事件并提交异常。
// 本单元不实现 AXI；下游 MMU/Cache/AXI 适配器负责将内部请求转换为总线事务。
module riscv_lsu
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
    // 闭区间 [MIN, MAX] 被标记为可缓存，其他普通数据地址走非缓存通路。
    // 当前封装覆盖 cacheable DDR；MMIO 和共享 DMA 缓冲区必须位于该区间之外。
     parameter MEM_CACHE_ADDR_MIN = 32'h80000000
    ,parameter MEM_CACHE_ADDR_MAX = 32'h8fffffff
    ,parameter MEM_WB_ALIGN = 0
    ,parameter USE_PREDECODE_STORE_WIDTH = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
    // opcode_* 描述已发射的访存指令及源操作数。
    // mem_accept_i 只代表请求已接收，mem_ack_i 才代表响应完成，mem_error_i 随响应有效。
    // mem_*_fault_i 区分可选 MMU 页错误；当前 MMU 关闭时这些输入为零。
     input           clk_i
    ,input           rst_i
    ,input           opcode_valid_i
    ,input  [ 31:0]  opcode_opcode_i
    ,input  [  2:0]  opcode_store_width_i
    ,input  [ 31:0]  opcode_pc_i
    ,input           opcode_invalid_i
    ,input  [  4:0]  opcode_rd_idx_i
    ,input  [  4:0]  opcode_ra_idx_i
    ,input  [  4:0]  opcode_rb_idx_i
    ,input  [ 31:0]  opcode_ra_operand_i
    ,input  [ 31:0]  opcode_rb_operand_i
    ,input  [ 31:0]  mem_data_rd_i
    ,input           mem_accept_i
    ,input           mem_ack_i
    ,input           mem_error_i
    ,input  [ 10:0]  mem_resp_tag_i
    ,input           mem_load_fault_i
    ,input           mem_store_fault_i
    ,input           mem_kill_i
    ,input           mem_completion_wait_i
    ,input           mem_commit_block_i

    // Outputs
    // mem_wr_o 是 4 位 byte-enable；writeback_* 返回正常数据或故障地址与异常编码。
    // stall_o 要求发射级等待，不能把 mem_accept_i 当作指令已经完成。
    ,output [ 31:0]  mem_addr_o
    ,output [ 31:0]  mem_data_wr_o
    ,output          mem_rd_o
    ,output [  3:0]  mem_wr_o
    ,output          mem_cacheable_o
    ,output [ 10:0]  mem_req_tag_o
    ,output          mem_invalidate_o
    ,output          mem_writeback_o
    ,output          mem_flush_o
    ,output          writeback_killed_o
    ,output          writeback_valid_o
    ,output [ 31:0]  writeback_value_o
    ,output [  5:0]  writeback_exception_o
    ,output          stall_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "riscv_defs.v"

//-----------------------------------------------------------------
// Registers / Wires
//-----------------------------------------------------------------
reg [ 31:0]  mem_addr_q;
reg [ 31:0]  mem_data_wr_q;
reg          mem_rd_q;
reg [  3:0]  mem_wr_q;
reg          mem_cacheable_q;
reg          mem_invalidate_q;
reg          mem_writeback_q;
reg          mem_flush_q;
// Capture reductions with the unchanged request record and its exact enables.
(* syn_preserve=1, syn_keep=1 *) reg request_ordinary_local_q;
(* syn_preserve=1, syn_keep=1 *) reg request_maintenance_local_q;
reg          mem_unaligned_e1_q;
reg          mem_unaligned_e2_q;

reg          mem_load_q;
reg          mem_xb_q;
reg          mem_xh_q;
reg          mem_ls_q;

//-----------------------------------------------------------------
// Outstanding Access Tracking
//-----------------------------------------------------------------
// 跟踪 E2 尚未完成的访问：允许“旧请求完成/新请求被接收”同周期发生。
// 只有成功响应允许下一次普通读写继续；错误响应先冲掉后续操作，再由流水线接收异常。
// 下游按请求顺序返回响应，此处不是可乱序的多 ID 事务管理器。
wire request_kill_w = (MEM_WB_ALIGN != 0) && mem_kill_i;
reg pending_lsu_e2_q;
// Allow an unaccepted request owned by the waiting WB slot to reach memory.
// Once accepted, a WB wait blocks the next offer until registered completion.
wire request_commit_block_w = (MEM_WB_ALIGN != 0) &&
    (mem_commit_block_i || (mem_completion_wait_i && pending_lsu_e2_q));

wire delay_lsu_e2_w;
wire request_offer_local_w =
    ((request_ordinary_local_q & ~delay_lsu_e2_w) | request_maintenance_local_q) &
    ~request_kill_w & ~request_commit_block_w;
wire issue_lsu_e1_w = request_offer_local_w && mem_accept_i;
wire complete_ok_e2_w  = mem_ack_i & ~mem_error_i;
wire complete_err_e2_w = mem_ack_i & mem_error_i;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pending_lsu_e2_q <= 1'b0;
else if (issue_lsu_e1_w)
    pending_lsu_e2_q <= 1'b1;
else if (complete_ok_e2_w || complete_err_e2_w)
    pending_lsu_e2_q <= 1'b0;

// Delay next instruction if outstanding response is late
assign delay_lsu_e2_w = pending_lsu_e2_q && !complete_ok_e2_w;

//-----------------------------------------------------------------
// Dummy Ack (unaligned access /E2)
//-----------------------------------------------------------------
// 未对齐地址没有总线响应，因此把 E1 对齐错误延迟到 E2 当作本地“伪完成”。
// 这使正常响应与对齐异常沿同一写回路径前进，且不会真正读写错误地址。
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    mem_unaligned_e2_q <= 1'b0;
else if ((MEM_WB_ALIGN != 0) && mem_kill_i)
    mem_unaligned_e2_q <= 1'b0;
else
    mem_unaligned_e2_q <= mem_unaligned_e1_q & ~delay_lsu_e2_w & ~request_commit_block_w;

//-----------------------------------------------------------------
// Opcode decode
//-----------------------------------------------------------------

// load_signed_inst_w 只影响 LB/LH 的符号扩展，整字读取直接保留所有 32 位。
// 单字节访问允许任意低地址位；半字要求 bit0=0，整字要求 bits[1:0]=0。
wire load_inst_w = (((opcode_opcode_i & `INST_LB_MASK) == `INST_LB)  || 
                    ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH)  || 
                    ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW)  || 
                    ((opcode_opcode_i & `INST_LBU_MASK) == `INST_LBU) || 
                    ((opcode_opcode_i & `INST_LHU_MASK) == `INST_LHU) || 
                    ((opcode_opcode_i & `INST_LWU_MASK) == `INST_LWU));

wire load_signed_inst_w = (((opcode_opcode_i & `INST_LB_MASK) == `INST_LB)  || 
                           ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH)  || 
                           ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW));

wire store_inst_w = (((opcode_opcode_i & `INST_SB_MASK) == `INST_SB)  || 
                     ((opcode_opcode_i & `INST_SH_MASK) == `INST_SH)  || 
                     ((opcode_opcode_i & `INST_SW_MASK) == `INST_SW));

wire req_lb_w = ((opcode_opcode_i & `INST_LB_MASK) == `INST_LB) || ((opcode_opcode_i & `INST_LBU_MASK) == `INST_LBU);
wire req_lh_w = ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH) || ((opcode_opcode_i & `INST_LHU_MASK) == `INST_LHU);
wire req_lw_w = ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW) || ((opcode_opcode_i & `INST_LWU_MASK) == `INST_LWU);
wire req_sb_w = (USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[0] : ((opcode_opcode_i & `INST_LB_MASK) == `INST_SB);
wire req_sh_w = (USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[1] : ((opcode_opcode_i & `INST_LH_MASK) == `INST_SH);
wire req_sw_w = (USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[2] : ((opcode_opcode_i & `INST_LW_MASK) == `INST_SW);

wire req_sw_lw_w = ((USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[2] : ((opcode_opcode_i & `INST_SW_MASK) == `INST_SW)) || ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW) || ((opcode_opcode_i & `INST_LWU_MASK) == `INST_LWU);
wire req_sh_lh_w = ((USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[1] : ((opcode_opcode_i & `INST_SH_MASK) == `INST_SH)) || ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH) || ((opcode_opcode_i & `INST_LHU_MASK) == `INST_LHU);

reg [31:0]  mem_addr_r;
reg         mem_unaligned_r;
reg [31:0]  mem_data_r;
reg         mem_rd_r;
reg [3:0]   mem_wr_r;

// Select only the five I/S immediate bits that differ before one address
// adder. Address calculation is independent of issue acceptance; idle
// addresses may change, but all memory request enables remain valid-qualified.
wire [4:0]  mem_imm_lo_w = load_inst_w ? opcode_opcode_i[24:20] : opcode_opcode_i[11:7];
wire [31:0] mem_imm_selected_w = {{20{opcode_opcode_i[31]}}, opcode_opcode_i[31:25], mem_imm_lo_w};
wire [31:0] mem_addr_sum_w = opcode_ra_operand_i + mem_imm_selected_w;
wire        csr_rw_inst_w = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW);

// Load 使用 I 型立即数、Store 使用 S 型立即数计算 rs1+offset。
// Cache 维护 CSR 以 rs1 值作为维护地址。保存原始低地址位，用于读回字节选择/故障上报。
// 小端 Store 将数据移到地址指定的字节 lane，mem_wr_r 只打开对应 lane，
// 例如 SB 到 word+3 使用数据 [31:24] 与掩码 1000；未选字节不应改变。
always @ *
begin
    mem_addr_r      = csr_rw_inst_w ? opcode_ra_operand_i : mem_addr_sum_w;
    mem_data_r      = 32'b0;
    mem_unaligned_r = 1'b0;
    mem_wr_r        = 4'b0;
    mem_rd_r        = 1'b0;

    if (opcode_valid_i && req_sw_lw_w)
        mem_unaligned_r = (mem_addr_r[1:0] != 2'b0);
    else if (opcode_valid_i && req_sh_lh_w)
        mem_unaligned_r = mem_addr_r[0];

    mem_rd_r = (opcode_valid_i && load_inst_w && !mem_unaligned_r);

    if (opcode_valid_i && ((USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[2] : ((opcode_opcode_i & `INST_SW_MASK) == `INST_SW)) && !mem_unaligned_r)
    begin
        mem_data_r  = opcode_rb_operand_i;
        mem_wr_r    = 4'hF;
    end
    else if (opcode_valid_i && ((USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[1] : ((opcode_opcode_i & `INST_SH_MASK) == `INST_SH)) && !mem_unaligned_r)
    begin
        case (mem_addr_r[1:0])
        2'h2 :
        begin
            mem_data_r  = {opcode_rb_operand_i[15:0],16'h0000};
            mem_wr_r    = 4'b1100;
        end
        default :
        begin
            mem_data_r  = {16'h0000,opcode_rb_operand_i[15:0]};
            mem_wr_r    = 4'b0011;
        end
        endcase
    end
    else if (opcode_valid_i && ((USE_PREDECODE_STORE_WIDTH != 0) ? opcode_store_width_i[0] : ((opcode_opcode_i & `INST_SB_MASK) == `INST_SB)))
    begin
        case (mem_addr_r[1:0])
        2'h3 :
        begin
            mem_data_r  = {opcode_rb_operand_i[7:0],24'h000000};
            mem_wr_r    = 4'b1000;
        end
        2'h2 :
        begin
            mem_data_r  = {{8'h00,opcode_rb_operand_i[7:0]},16'h0000};
            mem_wr_r    = 4'b0100;
        end
        2'h1 :
        begin
            mem_data_r  = {{16'h0000,opcode_rb_operand_i[7:0]},8'h00};
            mem_wr_r    = 4'b0010;
        end
        2'h0 :
        begin
            mem_data_r  = {24'h000000,opcode_rb_operand_i[7:0]};
            mem_wr_r    = 4'b0001;
        end
        default :
        ;
        endcase
    end
    else
        mem_wr_r    = 4'b0;
end

// 自定义 Cache 维护命令使用 CSRRW 到 0x3a0/0x3a1/0x3a2，由 LSU 发往 DCache。
// 这些地址与标准 PMP 配置 CSR 编码重叠；当前实现不是 PMP，软件需使用本项目约定。
wire dcache_flush_w      = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW) && (opcode_opcode_i[31:20] == `CSR_DFLUSH);
wire dcache_writeback_w  = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW) && (opcode_opcode_i[31:20] == `CSR_DWRITEBACK);
wire dcache_invalidate_w = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW) && (opcode_opcode_i[31:20] == `CSR_DINVALIDATE);

//-----------------------------------------------------------------
// Sequential
//-----------------------------------------------------------------

// 普通读写的 E1 请求在下游拒绝或前次响应延迟时保持，保证地址、数据、使能不提前变化。
// 总线/对齐错误优先清除后继请求，避免 trap 之前出现错误指令之后的存储副作用。
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    mem_addr_q         <= 32'b0;
    mem_data_wr_q      <= 32'b0;
    mem_rd_q           <= 1'b0;
    mem_wr_q           <= 4'b0;
    mem_cacheable_q    <= 1'b0;
    mem_invalidate_q   <= 1'b0;
    mem_writeback_q    <= 1'b0;
    mem_flush_q        <= 1'b0;
    request_ordinary_local_q <= 1'b0;
    request_maintenance_local_q <= 1'b0;
    mem_unaligned_e1_q <= 1'b0;
    mem_load_q         <= 1'b0;
    mem_xb_q           <= 1'b0;
    mem_xh_q           <= 1'b0;
    mem_ls_q           <= 1'b0;
end
// A precise older trap cancels a held, not-yet-accepted LSU offer.
else if ((MEM_WB_ALIGN != 0) && mem_kill_i)
begin
    mem_addr_q         <= 32'b0;
    mem_data_wr_q      <= 32'b0;
    mem_rd_q           <= 1'b0;
    mem_wr_q           <= 4'b0;
    mem_cacheable_q    <= 1'b0;
    mem_invalidate_q   <= 1'b0;
    mem_writeback_q    <= 1'b0;
    mem_flush_q        <= 1'b0;
    request_ordinary_local_q <= 1'b0;
    request_maintenance_local_q <= 1'b0;
    mem_unaligned_e1_q <= 1'b0;
    mem_load_q         <= 1'b0;
    mem_xb_q           <= 1'b0;
    mem_xh_q           <= 1'b0;
    mem_ls_q           <= 1'b0;
end
// Memory access fault - squash next operation (exception coming...)
else if (complete_err_e2_w || mem_unaligned_e2_q)
begin
    mem_addr_q         <= 32'b0;
    mem_data_wr_q      <= 32'b0;
    mem_rd_q           <= 1'b0;
    mem_wr_q           <= 4'b0;
    mem_cacheable_q    <= 1'b0;
    mem_invalidate_q   <= 1'b0;
    mem_writeback_q    <= 1'b0;
    mem_flush_q        <= 1'b0;
    request_ordinary_local_q <= 1'b0;
    request_maintenance_local_q <= 1'b0;
    mem_unaligned_e1_q <= 1'b0;
    mem_load_q         <= 1'b0;
    mem_xb_q           <= 1'b0;
    mem_xh_q           <= 1'b0;
    mem_ls_q           <= 1'b0;
end
else if (((request_ordinary_local_q || mem_unaligned_e1_q) && delay_lsu_e2_w) ||
         (request_commit_block_w && (request_ordinary_local_q || mem_unaligned_e1_q || request_maintenance_local_q)))
    ;
else if (!(request_offer_local_w && !mem_accept_i))
begin
    mem_addr_q         <= 32'b0;
    mem_data_wr_q      <= opcode_rb_operand_i;
    mem_rd_q           <= mem_rd_r;
    mem_wr_q           <= mem_wr_r;
    mem_cacheable_q    <= 1'b0;
    mem_invalidate_q   <= 1'b0;
    mem_writeback_q    <= 1'b0;
    mem_flush_q        <= 1'b0;
    request_ordinary_local_q <= mem_rd_r || (|mem_wr_r);
    request_maintenance_local_q <= (opcode_valid_i & dcache_invalidate_w) ||
                                  (opcode_valid_i & dcache_writeback_w) ||
                                  (opcode_valid_i & dcache_flush_w);
    mem_unaligned_e1_q <= mem_unaligned_r;
    mem_load_q         <= opcode_valid_i && load_inst_w;
    mem_xb_q           <= req_lb_w | req_sb_w;
    mem_xh_q           <= req_lh_w | req_sh_w;
    mem_ls_q           <= load_signed_inst_w;

/* verilator lint_off UNSIGNED */
/* verilator lint_off CMPCONST */
    // 普通请求按有效地址判定可缓存性；Cache 维护命令强制标为可缓存，
    // 使其进入 DCache 控制路径，而不是被当作外部非缓存 MMIO 访问。
    mem_cacheable_q  <= (mem_addr_r >= MEM_CACHE_ADDR_MIN && mem_addr_r <= MEM_CACHE_ADDR_MAX) ||
                        (opcode_valid_i && (dcache_invalidate_w || dcache_writeback_w || dcache_flush_w));
/* verilator lint_on CMPCONST */
/* verilator lint_on UNSIGNED */

    mem_invalidate_q <= opcode_valid_i & dcache_invalidate_w;
    mem_writeback_q  <= opcode_valid_i & dcache_writeback_w;
    mem_flush_q      <= opcode_valid_i & dcache_flush_w;
    mem_addr_q       <= mem_addr_r;
end

// 下游地址强制 word 对齐，字节/半字写由 mem_wr_o 区分；读始终返回完整 word。
// 请求 tag 固定零且本模块不按 mem_resp_tag_i 重排，配对依赖有序响应及下面的元数据 FIFO。
assign mem_addr_o       = {mem_addr_q[31:2], 2'b0};
// U2_STORE_BYTE_ENCODING_BEGIN
// Same request register and control enables. The register holds the original
// RB word; the already-registered byte mask reconstructs the complete legacy
// bus word, including zero inactive lanes used by full-word MMIO adapters.
// Ordinary case passes selected X/Z payload bits without bitwise masking.
reg [31:0] store_encoded_data_r;
always @ *
begin
    case (mem_wr_q)
    4'hF,4'h3,4'h1: store_encoded_data_r[7:0] = mem_data_wr_q[7:0];
    default: store_encoded_data_r[7:0] = 8'b0;
    endcase
    case (mem_wr_q)
    4'hF,4'h3: store_encoded_data_r[15:8] = mem_data_wr_q[15:8];
    4'h2: store_encoded_data_r[15:8] = mem_data_wr_q[7:0];
    default: store_encoded_data_r[15:8] = 8'b0;
    endcase
    case (mem_wr_q)
    4'hF: store_encoded_data_r[23:16] = mem_data_wr_q[23:16];
    4'hC,4'h4: store_encoded_data_r[23:16] = mem_data_wr_q[7:0];
    default: store_encoded_data_r[23:16] = 8'b0;
    endcase
    case (mem_wr_q)
    4'hF: store_encoded_data_r[31:24] = mem_data_wr_q[31:24];
    4'hC: store_encoded_data_r[31:24] = mem_data_wr_q[15:8];
    4'h8: store_encoded_data_r[31:24] = mem_data_wr_q[7:0];
    default: store_encoded_data_r[31:24] = 8'b0;
    endcase
end
assign mem_data_wr_o = store_encoded_data_r;
// U2_STORE_BYTE_ENCODING_END
assign mem_rd_o         = mem_rd_q & ~delay_lsu_e2_w & ~request_kill_w & ~request_commit_block_w;
assign mem_wr_o         = mem_wr_q & ~{4{delay_lsu_e2_w | request_kill_w | request_commit_block_w}};
assign mem_cacheable_o  = mem_cacheable_q;
assign mem_req_tag_o    = 11'b0;
assign mem_invalidate_o = mem_invalidate_q & ~request_kill_w & ~request_commit_block_w;
assign mem_writeback_o  = mem_writeback_q & ~request_kill_w & ~request_commit_block_w;
assign mem_flush_o      = mem_flush_q & ~request_kill_w & ~request_commit_block_w;

// Stall upstream if cache is busy
assign stall_o          = (request_offer_local_w && !mem_accept_i) || delay_lsu_e2_w || mem_unaligned_e1_q ||
                          (request_commit_block_w && (request_ordinary_local_q || request_maintenance_local_q));

wire        resp_load_w;
wire [31:0] resp_addr_w;
wire        resp_byte_w;
wire        resp_half_w;
wire        resp_signed_w;

// 两项 36 位元数据队列保存原始地址、符号扩展/访问宽度和 load 标志。
// 请求被接收或本地对齐错误进入 E2 时入队，真实响应或伪完成到来时出队。
// 存储数据本身由下游处理，本队列只用于响应格式整理和异常归属。
riscv_lsu_fifo
#(
     .WIDTH(36)
    ,.DEPTH(2)
    ,.ADDR_W(1)
    ,.TRACK_KILLED(MEM_WB_ALIGN)
)
u_lsu_request
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)

    ,.kill_i(request_kill_w)
    ,.killed_o(writeback_killed_o)
    ,.push_i(issue_lsu_e1_w || (mem_unaligned_e1_q && ~delay_lsu_e2_w && ~request_kill_w && ~request_commit_block_w))
    ,.data_in_i({mem_addr_q, mem_ls_q, mem_xh_q, mem_xb_q, mem_load_q})
    ,.accept_o()

    ,.valid_o()
    ,.data_out_o({resp_addr_w, resp_signed_w, resp_half_w, resp_byte_w, resp_load_w})
    ,.pop_i(mem_ack_i || mem_unaligned_e2_q)
);

//-----------------------------------------------------------------
// Load response
//-----------------------------------------------------------------
// 小端 Load 从返回 word 中选择 byte/half，再按 LB/LH 或 LBU/LHU 扩展。
// 错误时写回值改为原始故障地址，后续异常提交用它更新 mtval。
reg [1:0]  addr_lsb_r;
reg        load_byte_r;
reg        load_half_r;
reg        load_signed_r;
reg [31:0] wb_result_r;

// F2: normalize sign extension once for each distinct source sign bit.
// A procedural if preserves the existing X/Z-as-false fill behavior while
// the payload selection below still passes selected raw Z bits unchanged.
function f2_extend_sign;
    input lane_sign;
    input lane_signed;
    begin
        f2_extend_sign = 1'b0;
        if (lane_signed && lane_sign)
            f2_extend_sign = 1'b1;
    end
endfunction

// The procedural decoder always produces a known one-hot-or-zero vector,
// including unknown controls. Only the selected payload reaches the case;
// Z payload bits retain the original behavioral RTL semantics.
reg [7:0] load_result_select_r /* synthesis syn_keep=1 */;
always @ *
begin
    addr_lsb_r    = resp_addr_w[1:0];
    load_byte_r   = resp_byte_w;
    load_half_r   = resp_half_w;
    load_signed_r = resp_signed_w;
    load_result_select_r = 8'b0;
    // MEM1 captures payload only on a known valid response. Decode its private
    // idle payload without ACK; MEM0 retains the original four-state expression.
    if ((MEM_WB_ALIGN != 0) ? (mem_error_i || mem_unaligned_e2_q) :
                            ((mem_ack_i && mem_error_i) || mem_unaligned_e2_q))
        load_result_select_r[7] = 1'b1;
    else if ((MEM_WB_ALIGN != 0) ? resp_load_w : (mem_ack_i && resp_load_w))
    begin
        if (load_byte_r)
        begin
            case (addr_lsb_r)
            2'h0: load_result_select_r[0] = 1'b1;
            2'h1: load_result_select_r[1] = 1'b1;
            2'h2: load_result_select_r[2] = 1'b1;
            2'h3: load_result_select_r[3] = 1'b1;
            endcase
        end
        else if (load_half_r)
        begin
            if (addr_lsb_r[1]) load_result_select_r[5] = 1'b1;
            else load_result_select_r[4] = 1'b1;
        end
        else load_result_select_r[6] = 1'b1;
    end
end
// F2: each output range needs a smaller set of distinct payloads.
// Onehot decode is unchanged. The sign-only byte/halfword result planes are
// reduced once rather than being repeated across every upper result bit.
wire f2_sign7_w  = f2_extend_sign(mem_data_rd_i[7],  load_signed_r);
wire f2_sign15_w = f2_extend_sign(mem_data_rd_i[15], load_signed_r);
wire f2_sign23_w = f2_extend_sign(mem_data_rd_i[23], load_signed_r);
wire f2_sign31_w = f2_extend_sign(mem_data_rd_i[31], load_signed_r);
wire f2_byte_fill_w =
    (load_result_select_r[0] & f2_sign7_w) |
    (load_result_select_r[1] & f2_sign15_w) |
    (load_result_select_r[2] & f2_sign23_w) |
    (load_result_select_r[3] & f2_sign31_w);
wire f2_wide_fill_w =
    (load_result_select_r[0] & f2_sign7_w) |
    ((load_result_select_r[1] | load_result_select_r[4]) & f2_sign15_w) |
    (load_result_select_r[2] & f2_sign23_w) |
    ((load_result_select_r[3] | load_result_select_r[5]) & f2_sign31_w);

always @ *
begin
    wb_result_r[7:0] = 8'b0;
    case (1'b1) /* synthesis parallel_case */
    load_result_select_r[7]: wb_result_r[7:0] = resp_addr_w[7:0];
    (load_result_select_r[0] | load_result_select_r[4] | load_result_select_r[6]):
        wb_result_r[7:0] = mem_data_rd_i[7:0];
    load_result_select_r[1]: wb_result_r[7:0] = mem_data_rd_i[15:8];
    (load_result_select_r[2] | load_result_select_r[5]):
        wb_result_r[7:0] = mem_data_rd_i[23:16];
    load_result_select_r[3]: wb_result_r[7:0] = mem_data_rd_i[31:24];
    default: ;
    endcase

    wb_result_r[15:8] = {8{f2_byte_fill_w}};
    case (1'b1) /* synthesis parallel_case */
    load_result_select_r[7]: wb_result_r[15:8] = resp_addr_w[15:8];
    (load_result_select_r[4] | load_result_select_r[6]):
        wb_result_r[15:8] = mem_data_rd_i[15:8];
    load_result_select_r[5]: wb_result_r[15:8] = mem_data_rd_i[31:24];
    default: ;
    endcase

    wb_result_r[31:16] = {16{f2_wide_fill_w}};
    case (1'b1) /* synthesis parallel_case */
    load_result_select_r[7]: wb_result_r[31:16] = resp_addr_w[31:16];
    load_result_select_r[6]: wb_result_r[31:16] = mem_data_rd_i[31:16];
    default: ;
    endcase
end


assign writeback_valid_o    = mem_ack_i | mem_unaligned_e2_q;
assign writeback_value_o    = wb_result_r;

wire fault_load_align_w     = mem_unaligned_e2_q & resp_load_w;
wire fault_store_align_w    = mem_unaligned_e2_q & ~resp_load_w;
wire fault_load_bus_w       = mem_error_i &&  resp_load_w;
wire fault_store_bus_w      = mem_error_i && ~resp_load_w;
wire fault_load_page_w      = mem_error_i && mem_load_fault_i;
wire fault_store_page_w     = mem_error_i && mem_store_fault_i;


// 异常优先级为对齐、页错误、总线访问错误；页错误信号解释了 mem_error_i 的具体原因。
// 这些异常必须与 writeback_valid_o 一起消费，无有效响应时错误编码不表示新事件。
assign writeback_exception_o         = fault_load_align_w  ? `EXCEPTION_MISALIGNED_LOAD:
                                       fault_store_align_w ? `EXCEPTION_MISALIGNED_STORE:
                                       fault_load_page_w   ? `EXCEPTION_PAGE_FAULT_LOAD:
                                       fault_store_page_w  ? `EXCEPTION_PAGE_FAULT_STORE:
                                       fault_load_bus_w    ? `EXCEPTION_FAULT_LOAD:
                                       fault_store_bus_w   ? `EXCEPTION_FAULT_STORE:
                                       `EXCEPTION_W'b0;

endmodule 

// LSU 专用小 FIFO：同拍支持独立入队和出队，组合读出当前队首。
// WIDTH 是元数据位宽；DEPTH/ADDR_W 必须匹配，本实例为 DEPTH=2、ADDR_W=1。
// 指针靠位宽溢出回绕，按当前写法适用于 DEPTH=2**ADDR_W 的配置。
module riscv_lsu_fifo
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
    parameter WIDTH   = 8,
    parameter DEPTH   = 4,
    parameter ADDR_W  = 2,
    parameter TRACK_KILLED = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     input               clk_i
    ,input               rst_i
    ,input  [WIDTH-1:0]  data_in_i
    ,input               push_i
    ,input               pop_i
    ,input               kill_i
    ,output              killed_o

    // Outputs
    ,output [WIDTH-1:0]  data_out_o
    ,output              accept_o
    ,output              valid_o
);

//-----------------------------------------------------------------
// Local Params
//-----------------------------------------------------------------
localparam COUNT_W = ADDR_W + 1;

//-----------------------------------------------------------------
// Registers
//-----------------------------------------------------------------
reg [WIDTH-1:0]   ram_q[DEPTH-1:0];
reg [ADDR_W-1:0]  rd_ptr_q;
reg [ADDR_W-1:0]  wr_ptr_q;
reg [COUNT_W-1:0] count_q;

integer i;

// Sticky tags follow accepted metadata entries, not instruction-issue epochs.
// Multiple squashes cannot revive old entries. A same-edge new push is killed.
generate if (TRACK_KILLED != 0) begin : g_killed
    reg [DEPTH-1:0] killed_q;
    assign killed_o = valid_o && killed_q[rd_ptr_q];
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) killed_q <= {DEPTH{1'b0}};
        else begin
            if (kill_i) killed_q <= {DEPTH{1'b1}};
            if (push_i && accept_o) killed_q[wr_ptr_q] <= kill_i;
        end
    end
end else begin : g_live
    assign killed_o = 1'b0;
end endgenerate

//-----------------------------------------------------------------
// Sequential
//-----------------------------------------------------------------
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    count_q   <= {(COUNT_W) {1'b0}};
    rd_ptr_q  <= {(ADDR_W) {1'b0}};
    wr_ptr_q  <= {(ADDR_W) {1'b0}};

    for (i=0;i<DEPTH;i=i+1)
    begin
        ram_q[i] <= {(WIDTH) {1'b0}};
    end
end
else
begin
    // Push
    if (push_i & accept_o)
    begin
        ram_q[wr_ptr_q] <= data_in_i;
        wr_ptr_q        <= wr_ptr_q + 1;
    end

    // Pop
    if (pop_i & valid_o)
        rd_ptr_q      <= rd_ptr_q + 1;

    // Count up
    // 同拍有效 push+pop 时计数不变；空/满状态分别用 valid_o/accept_o 阻止无效操作。
    // 满状态即使同拍 pop，也不会接收新 push，调用方必须遵守 accept_o。
    if ((push_i & accept_o) & ~(pop_i & valid_o))
        count_q <= count_q + 1;
    // Count down
    else if (~(push_i & accept_o) & (pop_i & valid_o))
        count_q <= count_q - 1;
end

//-------------------------------------------------------------------
// Combinatorial
//-------------------------------------------------------------------
/* verilator lint_off WIDTH */
assign valid_o       = (count_q != 0);
assign accept_o      = (count_q != DEPTH);
/* verilator lint_on WIDTH */

// 队首数据只在 valid_o=1 时有意义，复位/空队列的读值不表示可消费条目。
assign data_out_o    = ram_q[rd_ptr_q];



endmodule
