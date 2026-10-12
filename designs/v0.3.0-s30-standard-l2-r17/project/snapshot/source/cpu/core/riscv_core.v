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

// CPU 核心层：把取指、译码、发射、整数执行、访存及 CSR/异常控制连接起来。
// 本层输出的是核心内部存储请求接口；I/D Cache、AXI 总线和实际存储器由上层提供。
// 数据结果由各执行单元返回 issue/pipe_ctrl，统一按流水顺序完成寄存器写回。
module riscv_core
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
// 功能参数控制 M 扩展、可选特权/MMU、自定义 DOT4 和寄存器文件实现。
// *_BYPASS 控制结果可供后续指令使用的阶段，必须与 issue 的相关性检查配套。
// 分支预测及预测重定向默认关闭；MEM_CACHE_ADDR_* 定义可缓存数据地址的闭区间。
#(
     parameter SUPPORT_MULDIV   = 1
    ,parameter SUPPORT_SUPER    = 0
    ,parameter SUPPORT_MMU      = 0
    ,parameter SUPPORT_LOAD_BYPASS = 1
    ,parameter SUPPORT_MUL_BYPASS = 1
    ,parameter SUPPORT_MUL_E1_BYPASS = 0
    ,parameter REGISTER_MEM_COMPLETE = 0
    ,parameter MEM_WB_ALIGN = 0
    ,parameter ENABLE_CUSTOM_DOT4 = 0
    ,parameter USE_PARTIAL_MULTIPLIER = 0
    ,parameter MUL_REDUCE_AT_WB = 0
    ,parameter SUPPORT_REGFILE_XILINX = 0
    ,parameter SUPPORT_REGFILE_DISTRIBUTED = 0
    ,parameter EXTRA_DECODE_STAGE = 0
    // P7A isolated prototype: shallow D and a real operand/control RX stage.
    // Default enabled in this candidate so the unchanged SoC instance uses it.
    ,parameter EXTRA_OPERAND_STAGE = 1
    ,parameter ENABLE_BRANCH_PREDICTOR = 0
    ,parameter ENABLE_BRANCH_PREDICTOR_REDIRECT = 0
    // Registered branch recovery removes the combinational decode/issue/ALU
    // to fetch redirect path. It costs one recovery cycle and is intended for
    // high-frequency FPGA builds; the legacy zero-cycle path remains default.
    ,parameter REGISTERED_BRANCH_REDIRECT = 0
    // Optional divider completion register. The divider already registers
    // its result; this second boundary removes completion-to-issue control
    // fanout at the cost of one DIV/REM cycle.
    ,parameter REGISTER_DIV_COMPLETE = 0
    ,parameter MEM_CACHE_ADDR_MIN = 32'h80000000
    ,parameter MEM_CACHE_ADDR_MAX = 32'h8fffffff
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // 输入接口分组：clk/rst 为时钟与高有效复位；mem_d_* 为数据返回通路，
    // mem_i_* 为取指返回通路；intr/timer_intr 为外部/定时器中断。
    // accept 表示请求被接收，数据 ack 或取指 valid 表示相应操作/响应完成，二者不可混同。
    // reset_vector 由 CSR 复位启动路径使用，cpu_id 用于核心身份 CSR。
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input  [ 31:0]  mem_d_data_rd_i
    ,input           mem_d_accept_i
    ,input           mem_d_ack_i
    ,input           mem_d_error_i
    ,input  [ 10:0]  mem_d_resp_tag_i
    ,input           mem_i_accept_i
    ,input           mem_i_valid_i
    ,input           mem_i_error_i
    ,input  [ 31:0]  mem_i_inst_i
    ,input           intr_i
    ,input           timer_intr_i
    ,input  [ 31:0]  reset_vector_i
    ,input  [ 31:0]  cpu_id_i

    // 输出接口分组：数据端口使用字节写使能与 11 位请求标签，响应标签沿返回路径匹配请求。
    // cacheable 与 invalidate/writeback/flush 是核心到存储层的属性/维护控制。
    // 指令端口独立给出 PC、读请求和维护信号，本层不负责 AXI 的五通道握手。
    // Outputs
    ,output [ 31:0]  mem_d_addr_o
    ,output [ 31:0]  mem_d_data_wr_o
    ,output          mem_d_rd_o
    ,output [  3:0]  mem_d_wr_o
    ,output          mem_d_cacheable_o
    ,output [ 10:0]  mem_d_req_tag_o
    ,output          mem_d_invalidate_o
    ,output          mem_d_writeback_o
    ,output          mem_d_flush_o
    ,output          mem_i_rd_o
    ,output          mem_i_flush_o
    ,output          mem_i_invalidate_o
    ,output [ 31:0]  mem_i_pc_o
);

// 内部连线按功能连接而非按声明顺序分组阅读：fetch_dec_* 为 fetch 到 decode，
// fetch_instr_* 为 decode 到 issue，opcode_* 及专用 lsu/mul/csr_opcode_* 为发射通路，
// writeback_* 为执行结果；branch_exec_* 与 branch_csr_* 最终汇合成取指重定向。
wire           mmu_lsu_writeback_w;
wire  [  1:0]  fetch_in_priv_w;
wire  [  4:0]  mul_opcode_rd_idx_w;
wire           mmu_flush_w;
wire  [ 31:0]  lsu_opcode_pc_w;
wire           fetch_accept_w;
wire  [  4:0]  csr_opcode_rd_idx_w;
wire  [ 31:0]  branch_exec_source_w;
wire  [ 31:0]  branch_d_exec_source_w;
wire  [ 31:0]  csr_opcode_rb_operand_w;
wire  [ 31:0]  writeback_div_value_w;
wire           csr_opcode_valid_w;
wire           branch_csr_request_w;
wire  [ 31:0]  mmu_ifetch_inst_w;
wire  [ 31:0]  opcode_pc_w;
wire  [  4:0]  opcode_rb_idx_w;
wire           mmu_lsu_error_w;
wire           mul_opcode_valid_w;
wire           mmu_mxr_w;
wire  [  1:0]  branch_d_exec_priv_w;
wire           mmu_ifetch_valid_w;
wire           csr_opcode_invalid_w;
wire  [  5:0]  csr_writeback_exception_w;
wire           instruction_retired_w;
wire           fetch_instr_mul_w;
wire           branch_exec_is_ret_w;
wire  [ 31:0]  csr_writeback_exception_addr_w;
wire  [  3:0]  mmu_lsu_wr_w;
wire           fetch_in_fault_w;
wire           branch_request_w;
wire  [ 31:0]  csr_opcode_pc_w;
wire           writeback_mem_valid_w;
wire  [  5:0]  csr_result_e1_exception_w;
wire csr_result_e1_exception_nonzero_w;
wire  [ 31:0]  branch_csr_pc_w;
wire  [ 31:0]  mmu_lsu_data_wr_w;
wire           fetch_fault_page_w;
wire  [ 10:0]  mmu_lsu_resp_tag_w;
wire  [ 10:0]  mmu_lsu_req_tag_w;
wire  [ 31:0]  opcode_ra_operand_w;
wire           squash_decode_w;
wire           predictor_recover_w;
wire           predictor_suppress_w;
wire           fetch_dec_fault_page_w;
wire  [ 31:0]  mul_opcode_opcode_w;
wire           exec_hold_w;
wire           fetch_instr_invalid_w;
wire  [ 31:0]  branch_pc_w;
wire  [  4:0]  mul_opcode_ra_idx_w;
wire  [  4:0]  csr_opcode_rb_idx_w;
wire memory_kill_w, memory_completion_wait_w, memory_commit_block_w, writeback_mem_killed_w;
wire           lsu_stall_w;
wire           branch_exec_is_not_taken_w;
wire  [ 31:0]  branch_exec_pc_w;
wire  [ 31:0]  branch_exec_target_w;
wire  [ 31:0]  branch_exec_sequential_w;
wire           branch_exec_select_w;
wire  [ 31:0]  opcode_opcode_w;
wire  [ 31:0]  mul_opcode_pc_w;
wire           branch_d_exec_request_w;
wire  [ 31:0]  mul_opcode_ra_operand_w;
wire           branch_exec_is_taken_w;
wire           fetch_dec_fault_fetch_w;
wire           fetch_dec_valid_w;
wire           fetch_fault_fetch_w;
wire           lsu_opcode_invalid_w;
wire  [ 31:0]  mmu_lsu_addr_w;
wire           mul_hold_w;
wire           mmu_ifetch_accept_w;
wire           mmu_lsu_ack_w;
wire  [ 31:0]  fetch_pc_w;
wire           mmu_ifetch_invalidate_w;
wire  [ 31:0]  mul_opcode_rb_operand_w;
wire  [  1:0]  branch_csr_priv_w;
wire           branch_exec_request_w;
wire  [ 31:0]  lsu_opcode_ra_operand_w;
wire           div_opcode_valid_w;
wire  [  1:0]  branch_priv_w;
wire           mmu_lsu_rd_w;
wire  [ 31:0]  fetch_dec_pc_w;
wire           interrupt_inhibit_w;
wire           mmu_ifetch_error_w;
wire  [  5:0]  writeback_mem_exception_w;
wire           fetch_instr_lsu_w;
wire  [  1:0]  mmu_priv_d_w;
wire  [  4:0]  opcode_ra_idx_w;
wire  [ 31:0]  csr_opcode_ra_operand_w;
wire  [ 31:0]  writeback_mem_value_w;
wire           writeback_div_valid_w;
wire  [ 31:0]  divider_value_w;
wire           divider_valid_w;
wire  [  4:0]  mul_opcode_rb_idx_w;
wire           opcode_invalid_w;
wire           fetch_instr_branch_w;
wire  [ 31:0]  mmu_ifetch_pc_w;
wire           mmu_ifetch_rd_w;
wire           mmu_ifetch_flush_w;
wire  [  4:0]  lsu_opcode_rd_idx_w;
wire  [ 31:0]  lsu_opcode_opcode_w;
wire           mmu_load_fault_w;
wire  [ 31:0]  mmu_satp_w;
wire  [ 31:0]  csr_result_e1_wdata_w;
wire  [ 31:0]  opcode_rb_operand_w;
wire           mmu_lsu_invalidate_w;
wire           fetch_dec_accept_w;
wire  [  4:0]  csr_opcode_ra_idx_w;
wire           ifence_w;
wire           fetch_instr_exec_w;
wire  [  4:0]  opcode_rd_idx_w;
wire  [ 31:0]  csr_writeback_wdata_w;
wire           csr_writeback_write_w;
wire           take_interrupt_w;
wire  [ 31:0]  csr_result_e1_value_w;
wire  [ 31:0]  branch_d_exec_pc_w;

// The registered mode deliberately removes the combinational branch_d path
// from the timing-critical redirect.  branch_exec_* is produced by the
// execute-stage registers and is therefore a clean register-to-register
// recovery event.
wire          branch_redirect_request_w =
              (REGISTERED_BRANCH_REDIRECT != 0) ? branch_exec_request_w :
                                                    branch_d_exec_request_w;
wire [31:0]   branch_redirect_pc_w =
              (REGISTERED_BRANCH_REDIRECT != 0) ? branch_exec_pc_w :
                                                    branch_d_exec_pc_w;
wire [1:0]    branch_redirect_priv_w =
              (REGISTERED_BRANCH_REDIRECT != 0) ? 2'b0 : branch_d_exec_priv_w;
// The delayed redirect is a fetch-only event.  The issue/pipe-control
// metadata must remain aligned with the instruction currently being issued;
// feeding branch_exec_* into that path would associate the previous
// instruction's target with the current instruction and can deadlock loops.
wire          branch_issue_request_w = branch_d_exec_request_w;
wire [31:0]   branch_issue_pc_w      = branch_d_exec_pc_w;
wire [1:0]    branch_issue_priv_w    = branch_d_exec_priv_w;
wire          branch_fetch_request_w =
              (REGISTERED_BRANCH_REDIRECT != 0) ?
              (branch_csr_request_w |
               (branch_exec_request_w && branch_exec_is_taken_w)) : branch_request_w;
wire [31:0]   branch_fetch_pc_w =
              (REGISTERED_BRANCH_REDIRECT != 0) ?
              (branch_csr_request_w ? branch_csr_pc_w : branch_exec_pc_w) : branch_pc_w;
wire [1:0]    branch_fetch_priv_w =
              (REGISTERED_BRANCH_REDIRECT != 0) ?
              (branch_csr_request_w ? branch_csr_priv_w : 2'b0) : branch_priv_w;
wire           fetch_valid_w;
wire  [ 11:0]  csr_writeback_waddr_w;
wire           branch_exec_is_jmp_w;
wire           mmu_lsu_cacheable_w;
wire           fetch_instr_csr_w;
wire           lsu_opcode_valid_w;
wire  [ 31:0]  fetch_dec_instr_w;
wire           csr_result_e1_write_w;
wire           csr_write_e1_w;
wire  [ 31:0]  csr_opcode_opcode_w;
wire           fetch_instr_div_w;
wire  [ 31:0]  fetch_instr_w;
wire           fetch_ra_nonzero_w;
wire           fetch_rb_nonzero_w;
wire [2:0] fetch_store_width_w;
wire [2:0] fetch_usage_w;
wire [3:0] fetch_alu_func_w;
wire [2:0] fetch_alu_src_a_w;
wire [4:0] fetch_alu_src_b_w;
wire [3:0] opcode_alu_func_w;
wire [2:0] opcode_alu_src_a_w;
wire [4:0] opcode_alu_src_b_w;
wire [2:0] lsu_store_width_w;
wire           mul_opcode_invalid_w;
wire           fetch_instr_rd_valid_w;
wire  [ 31:0]  mmu_lsu_data_rd_w;
wire           exec_opcode_valid_w;
wire  [ 31:0]  writeback_mul_value_w;
wire  [ 31:0]  writeback_mul_e1_value_w;
wire           mmu_lsu_flush_w;
wire  [  4:0]  lsu_opcode_rb_idx_w;
wire           mmu_lsu_accept_w;
wire  [ 31:0]  lsu_opcode_rb_operand_w;
wire           mmu_sum_w;
wire  [ 31:0]  writeback_exec_value_w;
wire  [  4:0]  lsu_opcode_ra_idx_w;
wire  [ 31:0]  csr_writeback_exception_pc_w;
wire           mmu_store_fault_w;
wire           branch_exec_is_call_w;


// 整数执行单元产生 ALU 写回值、组合 taken 重定向以及寄存后的分支解析信息。
// hold 与流水 stall 同源，保证执行结果不会在等待访存/除法时越过所属指令。
riscv_exec
#(
     .REGISTERED_BRANCH_REDIRECT(REGISTERED_BRANCH_REDIRECT)
    ,.USE_PREDECODE_ALU(EXTRA_DECODE_STAGE)
)
u_exec
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.opcode_valid_i(exec_opcode_valid_w)
    ,.opcode_opcode_i(opcode_opcode_w)
    ,.opcode_pc_i(opcode_pc_w)
    ,.opcode_invalid_i(opcode_invalid_w)
    ,.opcode_rd_idx_i(opcode_rd_idx_w)
    ,.opcode_ra_idx_i(opcode_ra_idx_w)
    ,.opcode_rb_idx_i(opcode_rb_idx_w)
    ,.opcode_ra_operand_i(opcode_ra_operand_w)
    ,.opcode_rb_operand_i(opcode_rb_operand_w)
    ,.hold_i(exec_hold_w)
    ,.alu_func_i(opcode_alu_func_w)
    ,.alu_src_a_i(opcode_alu_src_a_w)
    ,.alu_src_b_i(opcode_alu_src_b_w)

    // Outputs
    ,.branch_request_o(branch_exec_request_w)
    ,.branch_is_taken_o(branch_exec_is_taken_w)
    ,.branch_is_not_taken_o(branch_exec_is_not_taken_w)
    ,.branch_source_o(branch_exec_source_w)
    ,.branch_is_call_o(branch_exec_is_call_w)
    ,.branch_is_ret_o(branch_exec_is_ret_w)
    ,.branch_is_jmp_o(branch_exec_is_jmp_w)
    ,.branch_pc_o(branch_exec_pc_w)
    ,.branch_pc_target_o(branch_exec_target_w)
    ,.branch_pc_sequential_o(branch_exec_sequential_w)
    ,.branch_pc_select_o(branch_exec_select_w)
    ,.branch_d_request_o(branch_d_exec_request_w)
    ,.branch_d_source_o(branch_d_exec_source_w)
    ,.branch_d_pc_o(branch_d_exec_pc_w)
    ,.branch_d_priv_o(branch_d_exec_priv_w)
    ,.writeback_value_o(writeback_exec_value_w)
);


// 译码层把取指指令分类并保留取指错误；可选额外译码寄存级用于缩短组合路径。
// squash_decode 清除重定向后的年轻指令，accept 从 issue 向 fetch 反向传递背压。
riscv_decode
#(
     .ENABLE_CUSTOM_DOT4(ENABLE_CUSTOM_DOT4)
    ,.EXTRA_DECODE_STAGE(EXTRA_DECODE_STAGE)
    ,.SHALLOW_DECODE(0)
    ,.SUPPORT_MULDIV(SUPPORT_MULDIV)
)
u_decode
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.fetch_in_valid_i(fetch_dec_valid_w)
    ,.fetch_in_instr_i(fetch_dec_instr_w)
    ,.fetch_in_pc_i(fetch_dec_pc_w)
    ,.fetch_in_fault_fetch_i(fetch_dec_fault_fetch_w)
    ,.fetch_in_fault_page_i(fetch_dec_fault_page_w)
    ,.fetch_out_accept_i(fetch_accept_w)
    ,.squash_decode_i(squash_decode_w)

    // Outputs
    ,.fetch_in_accept_o(fetch_dec_accept_w)
    ,.fetch_out_valid_o(fetch_valid_w)
    ,.fetch_out_instr_o(fetch_instr_w)
    ,.fetch_out_pc_o(fetch_pc_w)
    ,.fetch_out_fault_fetch_o(fetch_fault_fetch_w)
    ,.fetch_out_fault_page_o(fetch_fault_page_w)
    ,.fetch_out_instr_exec_o(fetch_instr_exec_w)
    ,.fetch_out_instr_lsu_o(fetch_instr_lsu_w)
    ,.fetch_out_instr_branch_o(fetch_instr_branch_w)
    ,.fetch_out_instr_mul_o(fetch_instr_mul_w)
    ,.fetch_out_instr_div_o(fetch_instr_div_w)
    ,.fetch_out_instr_csr_o(fetch_instr_csr_w)
    ,.fetch_out_instr_rd_valid_o(fetch_instr_rd_valid_w)
    ,.fetch_out_instr_invalid_o(fetch_instr_invalid_w)
    ,.fetch_out_alu_func_o(fetch_alu_func_w)
    ,.fetch_out_alu_src_a_o(fetch_alu_src_a_w)
    ,.fetch_out_alu_src_b_o(fetch_alu_src_b_w)
    ,.fetch_out_ra_nonzero_o(fetch_ra_nonzero_w)
    ,.fetch_out_rb_nonzero_o(fetch_rb_nonzero_w)
    ,.fetch_out_usage_o(fetch_usage_w)
    ,.fetch_out_store_width_o(fetch_store_width_w)
);


// 地址转换/直通层位于核心请求与外部存储接口之间，同时处理取指和数据访问。
// SUPPORT_MMU=0 时使用模块的直通配置；Cache 与 AXI 本身仍位于本模块之外。
riscv_mmu
#(
     .MEM_CACHE_ADDR_MAX(MEM_CACHE_ADDR_MAX)
    ,.SUPPORT_MMU(SUPPORT_MMU)
    ,.MEM_CACHE_ADDR_MIN(MEM_CACHE_ADDR_MIN)
)
u_mmu
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.priv_d_i(mmu_priv_d_w)
    ,.sum_i(mmu_sum_w)
    ,.mxr_i(mmu_mxr_w)
    ,.flush_i(mmu_flush_w)
    ,.satp_i(mmu_satp_w)
    ,.fetch_in_rd_i(mmu_ifetch_rd_w)
    ,.fetch_in_flush_i(mmu_ifetch_flush_w)
    ,.fetch_in_invalidate_i(mmu_ifetch_invalidate_w)
    ,.fetch_in_pc_i(mmu_ifetch_pc_w)
    ,.fetch_in_priv_i(fetch_in_priv_w)
    ,.fetch_out_accept_i(mem_i_accept_i)
    ,.fetch_out_valid_i(mem_i_valid_i)
    ,.fetch_out_error_i(mem_i_error_i)
    ,.fetch_out_inst_i(mem_i_inst_i)
    ,.lsu_in_addr_i(mmu_lsu_addr_w)
    ,.lsu_in_data_wr_i(mmu_lsu_data_wr_w)
    ,.lsu_in_rd_i(mmu_lsu_rd_w)
    ,.lsu_in_wr_i(mmu_lsu_wr_w)
    ,.lsu_in_cacheable_i(mmu_lsu_cacheable_w)
    ,.lsu_in_req_tag_i(mmu_lsu_req_tag_w)
    ,.lsu_in_invalidate_i(mmu_lsu_invalidate_w)
    ,.lsu_in_writeback_i(mmu_lsu_writeback_w)
    ,.lsu_in_flush_i(mmu_lsu_flush_w)
    ,.lsu_out_data_rd_i(mem_d_data_rd_i)
    ,.lsu_out_accept_i(mem_d_accept_i)
    ,.lsu_out_ack_i(mem_d_ack_i)
    ,.lsu_out_error_i(mem_d_error_i)
    ,.lsu_out_resp_tag_i(mem_d_resp_tag_i)

    // Outputs
    ,.fetch_in_accept_o(mmu_ifetch_accept_w)
    ,.fetch_in_valid_o(mmu_ifetch_valid_w)
    ,.fetch_in_error_o(mmu_ifetch_error_w)
    ,.fetch_in_inst_o(mmu_ifetch_inst_w)
    ,.fetch_out_rd_o(mem_i_rd_o)
    ,.fetch_out_flush_o(mem_i_flush_o)
    ,.fetch_out_invalidate_o(mem_i_invalidate_o)
    ,.fetch_out_pc_o(mem_i_pc_o)
    ,.fetch_in_fault_o(fetch_in_fault_w)
    ,.lsu_in_data_rd_o(mmu_lsu_data_rd_w)
    ,.lsu_in_accept_o(mmu_lsu_accept_w)
    ,.lsu_in_ack_o(mmu_lsu_ack_w)
    ,.lsu_in_error_o(mmu_lsu_error_w)
    ,.lsu_in_resp_tag_o(mmu_lsu_resp_tag_w)
    ,.lsu_out_addr_o(mem_d_addr_o)
    ,.lsu_out_data_wr_o(mem_d_data_wr_o)
    ,.lsu_out_rd_o(mem_d_rd_o)
    ,.lsu_out_wr_o(mem_d_wr_o)
    ,.lsu_out_cacheable_o(mem_d_cacheable_o)
    ,.lsu_out_req_tag_o(mem_d_req_tag_o)
    ,.lsu_out_invalidate_o(mem_d_invalidate_o)
    ,.lsu_out_writeback_o(mem_d_writeback_o)
    ,.lsu_out_flush_o(mem_d_flush_o)
    ,.lsu_in_load_fault_o(mmu_load_fault_w)
    ,.lsu_in_store_fault_o(mmu_store_fault_w)
);


// P7R0 response boundary: retain the entire ordered MMU response together.
// Requests/acceptance keep their original interface. LSU remains outstanding
// until this registered ACK, so a raw ACK cannot release a younger offer.
// Do not clear on branch kill: accepted killed owners must drain through the
// existing sticky-kill metadata. Only coordinated CPU reset clears this stage.
reg response_ack_q, response_error_q;
reg [31:0] response_data_q;
reg [10:0] response_tag_q;
reg response_load_fault_q, response_store_fault_q;
always @(posedge clk_i or posedge rst_i)
if (rst_i) begin
    response_ack_q <= 1'b0;
    response_error_q <= 1'b0;
    response_data_q <= 32'b0;
    response_tag_q <= 11'b0;
    response_load_fault_q <= 1'b0;
    response_store_fault_q <= 1'b0;
end else begin
    response_ack_q <= mmu_lsu_ack_w;
    response_error_q <= mmu_lsu_error_w;
    response_data_q <= mmu_lsu_data_rd_w;
    response_tag_q <= mmu_lsu_resp_tag_w;
    response_load_fault_q <= mmu_load_fault_w;
    response_store_fault_q <= mmu_store_fault_w;
end

// LSU 解码 load/store，形成有效地址、字节使能、缓存维护请求并提取/扩展读数据。
// 请求接收和响应完成分离；stall 阻止发射覆盖尚未接收的访存操作。
riscv_lsu
#(
     .MEM_WB_ALIGN(MEM_WB_ALIGN)
    ,.USE_PREDECODE_STORE_WIDTH(EXTRA_DECODE_STAGE)
    ,.MEM_CACHE_ADDR_MAX(MEM_CACHE_ADDR_MAX)
    ,.MEM_CACHE_ADDR_MIN(MEM_CACHE_ADDR_MIN)
)
u_lsu
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.opcode_valid_i(lsu_opcode_valid_w)
    ,.opcode_opcode_i(lsu_opcode_opcode_w)
    ,.opcode_store_width_i(lsu_store_width_w)
    ,.opcode_pc_i(lsu_opcode_pc_w)
    ,.opcode_invalid_i(lsu_opcode_invalid_w)
    ,.opcode_rd_idx_i(lsu_opcode_rd_idx_w)
    ,.opcode_ra_idx_i(lsu_opcode_ra_idx_w)
    ,.opcode_rb_idx_i(lsu_opcode_rb_idx_w)
    ,.opcode_ra_operand_i(lsu_opcode_ra_operand_w)
    ,.opcode_rb_operand_i(lsu_opcode_rb_operand_w)
    ,.mem_data_rd_i(response_data_q)
    ,.mem_accept_i(mmu_lsu_accept_w)
    ,.mem_ack_i(response_ack_q)
    ,.mem_error_i(response_error_q)
    ,.mem_resp_tag_i(response_tag_q)
    ,.mem_load_fault_i(response_load_fault_q)
    ,.mem_store_fault_i(response_store_fault_q)
    ,.mem_kill_i(memory_kill_w)
    ,.mem_completion_wait_i(memory_completion_wait_w)
    ,.mem_commit_block_i(memory_commit_block_w)

    // Outputs
    ,.mem_addr_o(mmu_lsu_addr_w)
    ,.mem_data_wr_o(mmu_lsu_data_wr_w)
    ,.mem_rd_o(mmu_lsu_rd_w)
    ,.mem_wr_o(mmu_lsu_wr_w)
    ,.mem_cacheable_o(mmu_lsu_cacheable_w)
    ,.mem_req_tag_o(mmu_lsu_req_tag_w)
    ,.mem_invalidate_o(mmu_lsu_invalidate_w)
    ,.mem_writeback_o(mmu_lsu_writeback_w)
    ,.mem_flush_o(mmu_lsu_flush_w)
    ,.writeback_killed_o(writeback_mem_killed_w)
    ,.writeback_valid_o(writeback_mem_valid_w)
    ,.writeback_value_o(writeback_mem_value_w)
    ,.writeback_exception_o(writeback_mem_exception_w)
    ,.stall_o(lsu_stall_w)
);


// CSR 单元负责启动地址、特权状态、中断/异常入口及返回；异常信息来自统一提交通路。
// CSR 重定向优先于普通分支，ifence 送往取指缓存，MMU 控制送往地址转换层。
riscv_csr
#(
     .SUPPORT_SUPER(SUPPORT_SUPER)
    ,.SUPPORT_MULDIV(SUPPORT_MULDIV)
)
u_csr
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.intr_i(intr_i)
    ,.timer_intr_i(timer_intr_i)
    ,.opcode_valid_i(csr_opcode_valid_w)
    ,.opcode_opcode_i(csr_opcode_opcode_w)
    ,.opcode_pc_i(csr_opcode_pc_w)
    ,.opcode_invalid_i(csr_opcode_invalid_w)
    ,.opcode_rd_idx_i(csr_opcode_rd_idx_w)
    ,.opcode_ra_idx_i(csr_opcode_ra_idx_w)
    ,.opcode_rb_idx_i(csr_opcode_rb_idx_w)
    ,.opcode_ra_operand_i(csr_opcode_ra_operand_w)
    ,.opcode_rb_operand_i(csr_opcode_rb_operand_w)
    ,.csr_writeback_write_i(csr_writeback_write_w)
    ,.csr_writeback_waddr_i(csr_writeback_waddr_w)
    ,.csr_writeback_wdata_i(csr_writeback_wdata_w)
    ,.csr_writeback_exception_i(csr_writeback_exception_w)
    ,.csr_writeback_exception_pc_i(csr_writeback_exception_pc_w)
    ,.csr_writeback_exception_addr_i(csr_writeback_exception_addr_w)
    ,.cpu_id_i(cpu_id_i)
    ,.reset_vector_i(reset_vector_i)
    ,.interrupt_inhibit_i(interrupt_inhibit_w)
    ,.instruction_retired_i(instruction_retired_w)

    // Outputs
    ,.csr_result_e1_value_o(csr_result_e1_value_w)
    ,.csr_result_e1_write_o(csr_result_e1_write_w)
    ,.csr_write_e1_o(csr_write_e1_w)
    ,.csr_result_e1_wdata_o(csr_result_e1_wdata_w)
    ,.csr_result_e1_exception_o(csr_result_e1_exception_w)
    ,.csr_result_e1_exception_nonzero_o(csr_result_e1_exception_nonzero_w)
    ,.branch_csr_request_o(branch_csr_request_w)
    ,.branch_csr_pc_o(branch_csr_pc_w)
    ,.branch_csr_priv_o(branch_csr_priv_w)
    ,.take_interrupt_o(take_interrupt_w)
    ,.ifence_o(ifence_w)
    ,.mmu_priv_d_o(mmu_priv_d_w)
    ,.mmu_sum_o(mmu_sum_w)
    ,.mmu_mxr_o(mmu_mxr_w)
    ,.mmu_flush_o(mmu_flush_w)
    ,.mmu_satp_o(mmu_satp_w)
);


// 乘法单元独立接收发射操作数；普通结果返回 E2，E1 结果供可选提前旁路使用。
// 自定义 DOT4 由同一单元实现，必须同时在译码与本单元开启 ENABLE_CUSTOM_DOT4。
riscv_multiplier
#(
     .ENABLE_CUSTOM_DOT4(ENABLE_CUSTOM_DOT4)
    ,.USE_PARTIAL_MULTIPLIER(USE_PARTIAL_MULTIPLIER)
    ,.MUL_REDUCE_AT_WB(MUL_REDUCE_AT_WB)
)
u_mul
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.opcode_valid_i(mul_opcode_valid_w)
    ,.opcode_opcode_i(mul_opcode_opcode_w)
    ,.opcode_pc_i(mul_opcode_pc_w)
    ,.opcode_invalid_i(mul_opcode_invalid_w)
    ,.opcode_rd_idx_i(mul_opcode_rd_idx_w)
    ,.opcode_ra_idx_i(mul_opcode_ra_idx_w)
    ,.opcode_rb_idx_i(mul_opcode_rb_idx_w)
    ,.opcode_ra_operand_i(mul_opcode_ra_operand_w)
    ,.opcode_rb_operand_i(mul_opcode_rb_operand_w)
    ,.hold_i(mul_hold_w)

    // Outputs
    ,.writeback_value_o(writeback_mul_value_w)
    ,.writeback_e1_value_o(writeback_mul_e1_value_w)
);


// 除法是多周期执行：issue 记录待完成状态，divider 的 valid 返回后才解除相应阻塞。
// 结果不直接写寄存器文件，而是通过 pipe_ctrl 的统一完成通路。
riscv_divider
u_div
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.opcode_valid_i(div_opcode_valid_w)
    ,.opcode_opcode_i(opcode_opcode_w)
    ,.opcode_pc_i(opcode_pc_w)
    ,.opcode_invalid_i(opcode_invalid_w)
    ,.opcode_rd_idx_i(opcode_rd_idx_w)
    ,.opcode_ra_idx_i(opcode_ra_idx_w)
    ,.opcode_rb_idx_i(opcode_rb_idx_w)
    ,.opcode_ra_operand_i(opcode_ra_operand_w)
    ,.opcode_rb_operand_i(opcode_rb_operand_w)

    // Outputs
    ,.writeback_valid_o(divider_valid_w)
    ,.writeback_value_o(divider_value_w)
);

// Divider completion is already a registered pulse.  A second optional
// boundary keeps its valid/control fanout local to issue and removes the
// divider-to-execute timing path in high-frequency experiments.
generate
if (REGISTER_DIV_COMPLETE != 0)
begin : gen_registered_div_complete
    reg        divider_valid_q;
    reg [31:0] divider_value_q;

    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
    begin
        divider_valid_q <= 1'b0;
        divider_value_q <= 32'b0;
    end
    else
    begin
        divider_valid_q <= divider_valid_w;
        if (divider_valid_w)
            divider_value_q <= divider_value_w;
    end

    assign writeback_div_valid_w = divider_valid_q;
    assign writeback_div_value_w = divider_value_q;
end
else
begin : gen_direct_div_complete
    assign writeback_div_valid_w = divider_valid_w;
    assign writeback_div_value_w = divider_value_w;
end
endgenerate


// 发射层读取寄存器、选择 E1/E2/WB 旁路、检查相关性并广播本条指令给执行单元。
// 本实现只有一个取指候选及一个发射槽；SUPPORT_DUAL_ISSUE 参数名不代表已有双发射。
// 内部 pipe_ctrl 跟踪 E1/E2/WB，统一处理 stall、异常清空和提交。
riscv_issue
#(
     .SUPPORT_REGFILE_XILINX(SUPPORT_REGFILE_XILINX)
    ,.SUPPORT_REGFILE_DISTRIBUTED(SUPPORT_REGFILE_DISTRIBUTED)
    ,.SUPPORT_LOAD_BYPASS(SUPPORT_LOAD_BYPASS)
    ,.SUPPORT_MULDIV(SUPPORT_MULDIV)
    ,.SUPPORT_MUL_BYPASS(((MUL_REDUCE_AT_WB != 0) && (USE_PARTIAL_MULTIPLIER != 0)) ? 0 : SUPPORT_MUL_BYPASS)
    ,.SUPPORT_MUL_E1_BYPASS(((MUL_REDUCE_AT_WB != 0) && (USE_PARTIAL_MULTIPLIER != 0)) ? 0 : SUPPORT_MUL_E1_BYPASS)
    ,.REGISTER_MEM_COMPLETE(REGISTER_MEM_COMPLETE)
    ,.MEM_WB_ALIGN(MEM_WB_ALIGN)
    ,.SUPPORT_DUAL_ISSUE(1)
    ,.USE_DECODED_NONZERO(EXTRA_DECODE_STAGE)
    ,.EXTRA_OPERAND_STAGE(EXTRA_OPERAND_STAGE)
)
u_issue
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.fetch_valid_i(fetch_valid_w)
    ,.fetch_instr_i(fetch_instr_w)
    ,.fetch_alu_func_i(fetch_alu_func_w)
    ,.fetch_alu_src_a_i(fetch_alu_src_a_w)
    ,.fetch_alu_src_b_i(fetch_alu_src_b_w)
    ,.fetch_usage_i(fetch_usage_w)
    ,.fetch_store_width_i(fetch_store_width_w)
    ,.squash_decode_i(squash_decode_w)
    ,.fetch_ra_nonzero_i(fetch_ra_nonzero_w)
    ,.fetch_rb_nonzero_i(fetch_rb_nonzero_w)
    ,.fetch_pc_i(fetch_pc_w)
    ,.fetch_fault_fetch_i(fetch_fault_fetch_w)
    ,.fetch_fault_page_i(fetch_fault_page_w)
    ,.fetch_instr_exec_i(fetch_instr_exec_w)
    ,.fetch_instr_lsu_i(fetch_instr_lsu_w)
    ,.fetch_instr_branch_i(fetch_instr_branch_w)
    ,.fetch_instr_mul_i(fetch_instr_mul_w)
    ,.fetch_instr_div_i(fetch_instr_div_w)
    ,.fetch_instr_csr_i(fetch_instr_csr_w)
    ,.fetch_instr_rd_valid_i(fetch_instr_rd_valid_w)
    ,.fetch_instr_invalid_i(fetch_instr_invalid_w)
    ,.branch_exec_request_i(branch_exec_request_w)
    ,.branch_exec_is_taken_i(branch_exec_is_taken_w)
    ,.branch_exec_is_not_taken_i(branch_exec_is_not_taken_w)
    ,.branch_exec_source_i(branch_exec_source_w)
    ,.branch_exec_is_call_i(branch_exec_is_call_w)
    ,.branch_exec_is_ret_i(branch_exec_is_ret_w)
    ,.branch_exec_is_jmp_i(branch_exec_is_jmp_w)
    ,.branch_exec_pc_i(branch_exec_pc_w)
     ,.branch_d_exec_request_i(branch_issue_request_w)
     ,.branch_d_exec_pc_i(branch_issue_pc_w)
     ,.branch_d_exec_priv_i(branch_issue_priv_w)
    ,.branch_csr_request_i(branch_csr_request_w)
    ,.branch_csr_pc_i(branch_csr_pc_w)
    ,.branch_csr_priv_i(branch_csr_priv_w)
    ,.writeback_exec_value_i(writeback_exec_value_w)
    ,.writeback_mem_killed_i(writeback_mem_killed_w)
    ,.writeback_mem_valid_i(writeback_mem_valid_w)
    ,.writeback_mem_value_i(writeback_mem_value_w)
    ,.writeback_mem_exception_i(writeback_mem_exception_w)
    ,.writeback_mul_value_i(writeback_mul_value_w)
    ,.writeback_mul_e1_value_i(writeback_mul_e1_value_w)
    ,.writeback_div_valid_i(writeback_div_valid_w)
    ,.writeback_div_value_i(writeback_div_value_w)
    ,.csr_result_e1_value_i(csr_result_e1_value_w)
    ,.csr_result_e1_write_i(csr_result_e1_write_w)
    ,.csr_write_e1_i(csr_write_e1_w)
    ,.csr_result_e1_wdata_i(csr_result_e1_wdata_w)
    ,.csr_result_e1_exception_i(csr_result_e1_exception_w)
    ,.csr_result_e1_exception_nonzero_i(csr_result_e1_exception_nonzero_w)
     ,.lsu_stall_i(lsu_stall_w)
     ,.take_interrupt_i(take_interrupt_w)
     // In registered redirect mode the execute result arrives one cycle
     // after the branch was issued.  Treat that pulse as a recovery event so
     // the younger sequential fetch cannot enter issue before the redirect
     // reaches fetch; predictor recovery remains available in legacy mode.
     ,.branch_predictor_recover_i(predictor_recover_w |
                                  ((REGISTERED_BRANCH_REDIRECT != 0) ?
                                   (branch_exec_request_w && branch_exec_is_taken_w &&
                                    !predictor_suppress_w && !branch_csr_request_w) : 1'b0))

    // Outputs
    ,.fetch_accept_o(fetch_accept_w)
    ,.branch_request_o(branch_request_w)
    ,.branch_pc_o(branch_pc_w)
    ,.branch_priv_o(branch_priv_w)
    ,.exec_opcode_valid_o(exec_opcode_valid_w)
    ,.lsu_opcode_valid_o(lsu_opcode_valid_w)
    ,.csr_opcode_valid_o(csr_opcode_valid_w)
    ,.mul_opcode_valid_o(mul_opcode_valid_w)
    ,.div_opcode_valid_o(div_opcode_valid_w)
    ,.opcode_opcode_o(opcode_opcode_w)
    ,.opcode_alu_func_o(opcode_alu_func_w)
    ,.opcode_alu_src_a_o(opcode_alu_src_a_w)
    ,.opcode_alu_src_b_o(opcode_alu_src_b_w)
    ,.lsu_store_width_o(lsu_store_width_w)
    ,.opcode_pc_o(opcode_pc_w)
    ,.opcode_invalid_o(opcode_invalid_w)
    ,.opcode_rd_idx_o(opcode_rd_idx_w)
    ,.opcode_ra_idx_o(opcode_ra_idx_w)
    ,.opcode_rb_idx_o(opcode_rb_idx_w)
    ,.opcode_ra_operand_o(opcode_ra_operand_w)
    ,.opcode_rb_operand_o(opcode_rb_operand_w)
    ,.lsu_opcode_opcode_o(lsu_opcode_opcode_w)
    ,.lsu_opcode_pc_o(lsu_opcode_pc_w)
    ,.lsu_opcode_invalid_o(lsu_opcode_invalid_w)
    ,.lsu_opcode_rd_idx_o(lsu_opcode_rd_idx_w)
    ,.lsu_opcode_ra_idx_o(lsu_opcode_ra_idx_w)
    ,.lsu_opcode_rb_idx_o(lsu_opcode_rb_idx_w)
    ,.lsu_opcode_ra_operand_o(lsu_opcode_ra_operand_w)
    ,.lsu_opcode_rb_operand_o(lsu_opcode_rb_operand_w)
    ,.mul_opcode_opcode_o(mul_opcode_opcode_w)
    ,.mul_opcode_pc_o(mul_opcode_pc_w)
    ,.mul_opcode_invalid_o(mul_opcode_invalid_w)
    ,.mul_opcode_rd_idx_o(mul_opcode_rd_idx_w)
    ,.mul_opcode_ra_idx_o(mul_opcode_ra_idx_w)
    ,.mul_opcode_rb_idx_o(mul_opcode_rb_idx_w)
    ,.mul_opcode_ra_operand_o(mul_opcode_ra_operand_w)
    ,.mul_opcode_rb_operand_o(mul_opcode_rb_operand_w)
    ,.csr_opcode_opcode_o(csr_opcode_opcode_w)
    ,.csr_opcode_pc_o(csr_opcode_pc_w)
    ,.csr_opcode_invalid_o(csr_opcode_invalid_w)
    ,.csr_opcode_rd_idx_o(csr_opcode_rd_idx_w)
    ,.csr_opcode_ra_idx_o(csr_opcode_ra_idx_w)
    ,.csr_opcode_rb_idx_o(csr_opcode_rb_idx_w)
    ,.csr_opcode_ra_operand_o(csr_opcode_ra_operand_w)
    ,.csr_opcode_rb_operand_o(csr_opcode_rb_operand_w)
    ,.csr_writeback_write_o(csr_writeback_write_w)
    ,.csr_writeback_waddr_o(csr_writeback_waddr_w)
    ,.csr_writeback_wdata_o(csr_writeback_wdata_w)
    ,.csr_writeback_exception_o(csr_writeback_exception_w)
    ,.csr_writeback_exception_pc_o(csr_writeback_exception_pc_w)
    ,.csr_writeback_exception_addr_o(csr_writeback_exception_addr_w)
    ,.instruction_retired_o(instruction_retired_w)
    ,.memory_kill_o(memory_kill_w)
    ,.memory_completion_wait_o(memory_completion_wait_w)
    ,.memory_commit_block_o(memory_commit_block_w)
    ,.exec_hold_o(exec_hold_w)
    ,.mul_hold_o(mul_hold_w)
    ,.interrupt_inhibit_o(interrupt_inhibit_w)
);


// 取指层独立跟踪请求与响应，遇到下游背压使用 skid buffer 保存指令及错误信息。
// 实际分支、CSR 跳转和可选预测恢复改变下一 PC；重定向时旧路径响应被丢弃。
riscv_fetch
#(
     .SUPPORT_MMU(SUPPORT_MMU)
    ,.ENABLE_BRANCH_PREDICTOR(ENABLE_BRANCH_PREDICTOR)
    ,.ENABLE_BRANCH_PREDICTOR_REDIRECT(ENABLE_BRANCH_PREDICTOR_REDIRECT)
    ,.ENABLE_CACHED_BTB_METADATA(EXTRA_DECODE_STAGE)
    ,.PARALLEL_RESOLVE_COMPARE(REGISTERED_BRANCH_REDIRECT)
)
u_fetch
(
    // Inputs
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.fetch_accept_i(fetch_dec_accept_w)
    ,.icache_accept_i(mmu_ifetch_accept_w)
    ,.icache_valid_i(mmu_ifetch_valid_w)
    ,.icache_error_i(mmu_ifetch_error_w)
    ,.icache_inst_i(mmu_ifetch_inst_w)
    ,.icache_page_fault_i(fetch_in_fault_w)
    ,.fetch_invalidate_i(ifence_w)
    ,.branch_request_i(branch_fetch_request_w)
    ,.branch_csr_request_i(branch_csr_request_w)
    ,.predictor_flush_i(branch_csr_request_w)
    ,.branch_pc_i(branch_fetch_pc_w)
    ,.branch_priv_i(branch_fetch_priv_w)
    ,.branch_d_request_i((REGISTERED_BRANCH_REDIRECT != 0) ? 1'b0 : branch_d_exec_request_w)
    ,.branch_d_source_i((REGISTERED_BRANCH_REDIRECT != 0) ? 32'b0 : branch_d_exec_source_w)
    ,.branch_exec_request_i(branch_exec_request_w)
    ,.branch_exec_is_taken_i(branch_exec_is_taken_w)
    ,.branch_exec_source_i(branch_exec_source_w)
    ,.branch_exec_pc_i(branch_exec_pc_w)
    ,.branch_exec_target_i(branch_exec_target_w)
    ,.branch_exec_sequential_i(branch_exec_sequential_w)
    ,.branch_exec_select_i(branch_exec_select_w)

    // Outputs
    ,.fetch_valid_o(fetch_dec_valid_w)
    ,.fetch_instr_o(fetch_dec_instr_w)
    ,.fetch_pc_o(fetch_dec_pc_w)
    ,.fetch_fault_fetch_o(fetch_dec_fault_fetch_w)
    ,.fetch_fault_page_o(fetch_dec_fault_page_w)
    ,.icache_rd_o(mmu_ifetch_rd_w)
    ,.icache_flush_o(mmu_ifetch_flush_w)
    ,.icache_invalidate_o(mmu_ifetch_invalidate_w)
    ,.icache_pc_o(mmu_ifetch_pc_w)
     ,.icache_priv_o(fetch_in_priv_w)
     ,.squash_decode_o(squash_decode_w)
     ,.predictor_recover_o(predictor_recover_w)
     ,.predictor_suppress_o(predictor_suppress_w)
);



endmodule
