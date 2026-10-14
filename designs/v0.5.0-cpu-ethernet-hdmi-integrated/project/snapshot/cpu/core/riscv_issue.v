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

// 单发射调度/操作数准备层：接收一条译码指令，检查流水占用与寄存器相关性后再发射。
// 内含 1 写 2 读寄存器文件和 E1/E2/WB 控制；执行结果通过旁路及统一写回被后续指令使用。
// SUPPORT_DUAL_ISSUE 是保留参数，本文件实际只有 Issue Slot 0，没有第二条并行发射通路。
module riscv_issue
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_MULDIV   = 1
    ,parameter SUPPORT_DUAL_ISSUE = 1
    ,parameter SUPPORT_LOAD_BYPASS = 1
    ,parameter SUPPORT_MUL_BYPASS = 1
    ,parameter SUPPORT_MUL_E1_BYPASS = 0
    ,parameter REGISTER_MEM_COMPLETE = 0
    ,parameter MEM_WB_ALIGN = 0
    ,parameter USE_DECODED_NONZERO = 0
    ,parameter EXTRA_OPERAND_STAGE = 0
    ,parameter SUPPORT_REGFILE_XILINX = 0
    ,parameter SUPPORT_REGFILE_DISTRIBUTED = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // fetch_* 为候选指令及分类/异常；branch_* 为实际跳转和 CSR 控制跳转。
    // writeback_* / csr_result_* 为不同执行阶段返回值，LSU/除法完成信息参与流水停顿。
    // branch_predictor_recover 在预测错误时禁止把同拍旧路径响应作为新发射候选。
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           fetch_valid_i
    ,input  [ 31:0]  fetch_instr_i
    ,input           fetch_ra_nonzero_i
    ,input           fetch_rb_nonzero_i
    ,input  [ 31:0]  fetch_pc_i
    ,input           fetch_fault_fetch_i
    ,input           fetch_fault_page_i
    ,input           fetch_instr_exec_i
    ,input           fetch_instr_lsu_i
    ,input           fetch_instr_branch_i
    ,input           fetch_instr_mul_i
    ,input           fetch_instr_div_i
    ,input           fetch_instr_csr_i
    ,input           fetch_instr_rd_valid_i
    ,input           fetch_instr_invalid_i
    ,input           branch_exec_request_i
    ,input           branch_exec_is_taken_i
    ,input           branch_exec_is_not_taken_i
    ,input  [ 31:0]  branch_exec_source_i
    ,input           branch_exec_is_call_i
    ,input           branch_exec_is_ret_i
    ,input           branch_exec_is_jmp_i
    ,input  [ 31:0]  branch_exec_pc_i
    ,input           branch_d_exec_request_i
    ,input  [ 31:0]  branch_d_exec_pc_i
    ,input  [  1:0]  branch_d_exec_priv_i
    ,input           branch_csr_request_i
    ,input  [ 31:0]  branch_csr_pc_i
    ,input  [  1:0]  branch_csr_priv_i
    ,input  [ 31:0]  writeback_exec_value_i
    ,input           writeback_mem_killed_i
    ,input           writeback_mem_valid_i
    ,input  [ 31:0]  writeback_mem_value_i
    ,input  [  5:0]  writeback_mem_exception_i
    ,input  [ 31:0]  writeback_mul_value_i
    ,input  [ 31:0]  writeback_mul_e1_value_i
    ,input           writeback_div_valid_i
    ,input  [ 31:0]  writeback_div_value_i
    ,input  [ 31:0]  csr_result_e1_value_i
    ,input           csr_result_e1_write_i
    ,input           csr_write_e1_i
    ,input  [ 31:0]  csr_result_e1_wdata_i
    ,input           csr_result_e1_exception_nonzero_i
    ,input  [  5:0]  csr_result_e1_exception_i
    ,input           lsu_stall_i
    ,input           take_interrupt_i
    ,input           branch_predictor_recover_i
    ,input           squash_decode_i
    ,input [3:0]     fetch_alu_func_i
    ,input [2:0]     fetch_alu_src_a_i
    ,input [4:0]     fetch_alu_src_b_i
    ,input [2:0]     fetch_usage_i
    ,input [2:0]     fetch_store_width_i

    // fetch_accept 向前端反馈是否接收；opcode_* 广播指令/索引/已旁路操作数给各单元。
    // 各 *_opcode_valid 不是类别独热选择，各执行单元还会自行解码当前 opcode。
    // CSR 写回/异常/retired 来自统一提交级，exec_hold/mul_hold 与流水 stall 保持一致。
    // Outputs
    ,output          fetch_accept_o
    ,output [3:0]    opcode_alu_func_o
    ,output [2:0]    opcode_alu_src_a_o
    ,output [4:0]    opcode_alu_src_b_o
    ,output [2:0]    lsu_store_width_o
    ,output          branch_request_o
    ,output [ 31:0]  branch_pc_o
    ,output [  1:0]  branch_priv_o
    ,output          exec_opcode_valid_o
    ,output          lsu_opcode_valid_o
    ,output          csr_opcode_valid_o
    ,output          mul_opcode_valid_o
    ,output          div_opcode_valid_o
    ,output [ 31:0]  opcode_opcode_o
    ,output [ 31:0]  opcode_pc_o
    ,output          opcode_invalid_o
    ,output [  4:0]  opcode_rd_idx_o
    ,output [  4:0]  opcode_ra_idx_o
    ,output [  4:0]  opcode_rb_idx_o
    ,output [ 31:0]  opcode_ra_operand_o
    ,output [ 31:0]  opcode_rb_operand_o
    ,output [ 31:0]  lsu_opcode_opcode_o
    ,output [ 31:0]  lsu_opcode_pc_o
    ,output          lsu_opcode_invalid_o
    ,output [  4:0]  lsu_opcode_rd_idx_o
    ,output [  4:0]  lsu_opcode_ra_idx_o
    ,output [  4:0]  lsu_opcode_rb_idx_o
    ,output [ 31:0]  lsu_opcode_ra_operand_o
    ,output [ 31:0]  lsu_opcode_rb_operand_o
    ,output [ 31:0]  mul_opcode_opcode_o
    ,output [ 31:0]  mul_opcode_pc_o
    ,output          mul_opcode_invalid_o
    ,output [  4:0]  mul_opcode_rd_idx_o
    ,output [  4:0]  mul_opcode_ra_idx_o
    ,output [  4:0]  mul_opcode_rb_idx_o
    ,output [ 31:0]  mul_opcode_ra_operand_o
    ,output [ 31:0]  mul_opcode_rb_operand_o
    ,output [ 31:0]  csr_opcode_opcode_o
    ,output [ 31:0]  csr_opcode_pc_o
    ,output          csr_opcode_invalid_o
    ,output [  4:0]  csr_opcode_rd_idx_o
    ,output [  4:0]  csr_opcode_ra_idx_o
    ,output [  4:0]  csr_opcode_rb_idx_o
    ,output [ 31:0]  csr_opcode_ra_operand_o
    ,output [ 31:0]  csr_opcode_rb_operand_o
    ,output          csr_writeback_write_o
    ,output [ 11:0]  csr_writeback_waddr_o
    ,output [ 31:0]  csr_writeback_wdata_o
    ,output [  5:0]  csr_writeback_exception_o
    ,output [ 31:0]  csr_writeback_exception_pc_o
    ,output [ 31:0]  csr_writeback_exception_addr_o
    ,output          instruction_retired_o
    ,output          memory_kill_o
    ,output          memory_completion_wait_o
    ,output          memory_commit_block_o
    ,output          exec_hold_o
    ,output          mul_hold_o
    ,output          interrupt_inhibit_o
);



`include "riscv_defs.v"

wire enable_muldiv_w     = SUPPORT_MULDIV;
wire enable_mul_bypass_w = SUPPORT_MUL_BYPASS;

wire stall_w;
wire squash_w;

//-------------------------------------------------------------
// Priv level
//-------------------------------------------------------------
// 当前执行特权级由 CSR 跳转更新，普通分支沿用该级别，复位从 Machine 模式开始。
reg [1:0] priv_x_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    priv_x_q <= `PRIV_MACHINE;
else if (branch_csr_request_i)
    priv_x_q <= branch_csr_priv_i;

//-------------------------------------------------------------
// Issue Select
//-------------------------------------------------------------
// A recovery pulse belongs to the already-resolved branch. Do not accept the
// concurrent fetch response as an issue candidate; it is the younger
// speculative instruction on the wrong path.
// squash、CSR 跳转和预测恢复均屏蔽年轻指令；恢复脉冲属于已经解析的旧分支。
// CSR 控制跳转优先选择其 PC/特权级，普通 taken 跳转使用执行单元的组合目标。
wire opcode_valid_w = fetch_valid_i & ~squash_w & ~branch_csr_request_i &
                      ~branch_predictor_recover_i;

// Branch request (CSR branch - ecall, xret, or branch instruction)
assign branch_request_o     = branch_csr_request_i | branch_d_exec_request_i;
assign branch_pc_o          = branch_csr_request_i ? branch_csr_pc_i   : branch_d_exec_pc_i;
assign branch_priv_o        = branch_csr_request_i ? branch_csr_priv_i : priv_x_q;

//-------------------------------------------------------------
// Instruction Decoder
//-------------------------------------------------------------
// 提取 rs1/rs2/rd 字段，类别来自前级 decoder；rd_valid 用于登记目的寄存器依赖。
// 指令字段直接用于组合相关性检查，未在此另建一套持久发射队列或重排序缓冲。
wire [4:0] issue_ra_idx_w   = fetch_instr_i[19:15];
wire [4:0] issue_rb_idx_w   = fetch_instr_i[24:20];
wire [4:0] issue_rd_idx_w   = fetch_instr_i[11:7];
wire       issue_sb_alloc_w = fetch_instr_rd_valid_i;
wire       issue_exec_w     = fetch_instr_exec_i;
wire       issue_lsu_w      = fetch_instr_lsu_i;
wire       issue_branch_w   = fetch_instr_branch_i;
wire       issue_mul_w      = fetch_instr_mul_i;
wire       issue_div_w      = fetch_instr_div_i;
wire       issue_csr_w      = fetch_instr_csr_i;
wire       issue_invalid_w  = fetch_instr_invalid_i;

//-------------------------------------------------------------
// Pipeline status tracking
//------------------------------------------------------------- 
wire        pipe_squash_e1_e2_w;

reg         opcode_issue_r;
reg         opcode_accept_r;
wire        pipe_stall_raw_w;

wire        pipe_load_e1_w;
wire        pipe_store_e1_w;
wire        pipe_mul_e1_w;
wire        pipe_branch_e1_w;
wire [4:0]  pipe_rd_e1_w;
wire [4:0]  pipe_rd_e1_raw_w;
wire        pipe_rd_e1_valid_w;

wire [31:0] pipe_pc_e1_w;
wire [31:0] pipe_opcode_e1_w;
wire [31:0] pipe_operand_ra_e1_w;
wire [31:0] pipe_operand_rb_e1_w;

wire        pipe_load_e2_w;
wire        pipe_mul_e2_w;
wire [4:0]  pipe_rd_e2_w;
wire [4:0]  pipe_rd_e2_raw_w;
wire        pipe_rd_e2_valid_w;
wire          pipe_rd_e2_bypass_valid_w;

wire issue_sfence_w = (fetch_instr_i & `INST_SFENCE_MASK) == `INST_SFENCE;
wire issue_csr_reg_w = issue_csr_w &&
                       ((fetch_instr_i[14:12] == 3'b001) ||
                        (fetch_instr_i[14:12] == 3'b010) ||
                        (fetch_instr_i[14:12] == 3'b011));
wire issue_uses_rs1_w = fetch_usage_i[0];
wire issue_uses_rs2_w = fetch_usage_i[1];
wire issue_uses_rd_w = fetch_usage_i[2];

wire issue_post_mem_block_w =
    (pipe_load_e1_w || pipe_store_e1_w) &&
    (issue_mul_w || issue_div_w || issue_csr_w);

// Keep scoreboard_r for diagnostics. Functional hazards use fixed 5-bit
// comparisons against E1/E2 producer rd values.
wire issue_e1_hazard_rd_w = pipe_load_e1_w ||
                            (pipe_mul_e1_w && (SUPPORT_MUL_E1_BYPASS == 0));
wire issue_e2_hazard_rd_w = (pipe_load_e2_w && ((SUPPORT_LOAD_BYPASS == 0) || (MEM_WB_ALIGN != 0))) ||
                            (pipe_mul_e2_w && (SUPPORT_MUL_BYPASS == 0));
wire issue_e1_rd_match_rs1_w = pipe_rd_e1_valid_w && (pipe_rd_e1_raw_w == issue_ra_idx_w);
wire issue_e1_rd_match_rs2_w = pipe_rd_e1_valid_w && (pipe_rd_e1_raw_w == issue_rb_idx_w);
wire issue_e1_rd_match_rd_w  = pipe_rd_e1_valid_w && (pipe_rd_e1_raw_w == issue_rd_idx_w);
wire issue_e2_rd_match_rs1_w = pipe_rd_e2_valid_w && (pipe_rd_e2_raw_w == issue_ra_idx_w);
wire issue_e2_rd_match_rs2_w = pipe_rd_e2_valid_w && (pipe_rd_e2_raw_w == issue_rb_idx_w);
wire issue_e2_rd_match_rd_w  = pipe_rd_e2_valid_w && (pipe_rd_e2_raw_w == issue_rd_idx_w);
wire issue_e1_dep_hazard_w = issue_e1_hazard_rd_w &&
    ((issue_uses_rs1_w && issue_ra_idx_w != 5'b0 && issue_e1_rd_match_rs1_w) ||
     (issue_uses_rs2_w && issue_rb_idx_w != 5'b0 && issue_e1_rd_match_rs2_w) ||
     (issue_uses_rd_w && issue_e1_rd_match_rd_w));
wire issue_e2_dep_hazard_w = issue_e2_hazard_rd_w &&
    ((issue_uses_rs1_w && issue_ra_idx_w != 5'b0 && issue_e2_rd_match_rs1_w) ||
     (issue_uses_rs2_w && issue_rb_idx_w != 5'b0 && issue_e2_rd_match_rs2_w) ||
     (issue_uses_rd_w && issue_e2_rd_match_rd_w));
wire issue_data_hazard_w = issue_e1_dep_hazard_w || issue_e2_dep_hazard_w;
wire [31:0] pipe_result_e2_w;

wire        pipe_valid_wb_w;
wire        pipe_csr_wb_w;
wire [4:0]  pipe_rd_wb_w;
wire [4:0]  pipe_rd_wb_raw_w;
wire        pipe_rd_wb_valid_w;
wire          pipe_rd_wb_bypass_valid_w;
wire [31:0] pipe_result_wb_w;
wire [31:0] pipe_pc_wb_w;
wire [31:0] pipe_opc_wb_w;
wire [31:0] pipe_ra_val_wb_w;
wire [31:0] pipe_rb_val_wb_w;
wire [`EXCEPTION_W-1:0] pipe_exception_wb_w;
wire                     pipe_instruction_retired_w;
wire                     pipe_empty_w;

wire [`EXCEPTION_W-1:0] issue_fault_w = fetch_fault_fetch_i ? `EXCEPTION_FAULT_FETCH:
                                        fetch_fault_page_i  ? `EXCEPTION_PAGE_FAULT_INST: `EXCEPTION_W'b0;

// RX references these existing serial/operand signals before their logic.
reg div_pending_q;
reg csr_pending_q;
wire [31:0] issue_ra_value_r;
wire [31:0] issue_rb_value_r;

// P7A_OPERAND_STAGE_BEGIN
// D remains in riscv_decode. R reads RF/older registered producers. RX is the
// sole X candidate; every unit launch and PipeCtrl E1 identity uses this packet.
reg rx_valid_q;
reg [31:0] rx_opcode_q, rx_pc_q;
reg [31:0] rx_ra_q, rx_rb_q;
reg [7:0] rx_class_q;
reg [5:0] rx_fault_q;
reg [3:0] rx_alu_func_q;
reg [2:0] rx_alu_src_a_q;
reg [4:0] rx_alu_src_b_q;
reg [2:0] rx_store_width_q;
reg rx_ra_late_q, rx_rb_late_q;
reg irq_inflight_q;

wire rx_kill_w = squash_w || branch_csr_request_i ||
                 branch_predictor_recover_i ||
                 ((EXTRA_OPERAND_STAGE != 0) && squash_decode_i);
wire [31:0] x_opcode_w = (EXTRA_OPERAND_STAGE != 0) ? rx_opcode_q : fetch_instr_i;
wire [31:0] x_pc_w = (EXTRA_OPERAND_STAGE != 0) ? rx_pc_q : fetch_pc_i;
wire [4:0] x_ra_idx_w = x_opcode_w[19:15];
wire [4:0] x_rb_idx_w = x_opcode_w[24:20];
wire [4:0] x_rd_idx_w = x_opcode_w[11:7];
wire [7:0] x_class_w = (EXTRA_OPERAND_STAGE != 0) ? rx_class_q :
    {issue_exec_w, issue_lsu_w, issue_branch_w, issue_mul_w,
     issue_div_w, issue_csr_w, issue_sb_alloc_w, issue_invalid_w};
wire x_exec_w = x_class_w[7];
wire x_lsu_w = x_class_w[6];
wire x_branch_w = x_class_w[5];
wire x_mul_w = x_class_w[4];
wire x_div_w = x_class_w[3];
wire x_csr_w = x_class_w[2];
wire x_rd_valid_w = x_class_w[1];
wire x_invalid_w = x_class_w[0];
wire [5:0] x_fault_w = (EXTRA_OPERAND_STAGE != 0) ? rx_fault_q : issue_fault_w;
wire x_valid_w = (EXTRA_OPERAND_STAGE != 0) ? rx_valid_q : opcode_valid_w;
wire x_take_interrupt_w = take_interrupt_i;
wire x_post_mem_block_w = (pipe_load_e1_w || pipe_store_e1_w) &&
                          (x_mul_w || x_div_w || x_csr_w);

// A current-X fast producer is not yet a data source in R. Capture only the
// comparison, then consume its registered result_q in the following X cycle.
wire r_x_writer_w = rx_valid_q && rx_class_q[1] && (rx_opcode_q[11:7] != 0);
wire r_x_fast_w = !rx_class_q[6] && !rx_class_q[4] && !rx_class_q[3] &&
                  !rx_class_q[2] && !rx_class_q[0] && (rx_fault_q == 0);
wire r_x_ra_match_w = r_x_writer_w && (rx_opcode_q[11:7] == issue_ra_idx_w);
wire r_x_rb_match_w = r_x_writer_w && (rx_opcode_q[11:7] == issue_rb_idx_w);
wire r_x_rd_match_w = r_x_writer_w && (rx_opcode_q[11:7] == issue_rd_idx_w);
wire r_x_hazard_w = !r_x_fast_w &&
    ((issue_uses_rs1_w && issue_ra_idx_w != 0 && r_x_ra_match_w) ||
     (issue_uses_rs2_w && issue_rb_idx_w != 0 && r_x_rb_match_w) ||
     (issue_uses_rd_w && r_x_rd_match_w));
wire rx_slot_ready_w = !rx_valid_q || opcode_issue_r;
wire r_fire_w = (EXTRA_OPERAND_STAGE != 0) && opcode_valid_w && !rx_kill_w &&
    rx_slot_ready_w && !lsu_stall_i && !stall_w && !div_pending_q &&
    !csr_pending_q && !irq_inflight_q &&
    !issue_post_mem_block_w && !issue_data_hazard_w && !r_x_hazard_w;
wire r_ra_late_w = issue_uses_rs1_w && issue_ra_idx_w != 0 &&
    r_x_ra_match_w && r_x_fast_w && opcode_issue_r && !x_take_interrupt_w;
wire r_rb_late_w = issue_uses_rs2_w && issue_rb_idx_w != 0 &&
    r_x_rb_match_w && r_x_fast_w && opcode_issue_r && !x_take_interrupt_w;
wire [31:0] x_ra_w = (EXTRA_OPERAND_STAGE != 0) ?
    (rx_ra_late_q ? writeback_exec_value_i : rx_ra_q) : issue_ra_value_r;
wire [31:0] x_rb_w = (EXTRA_OPERAND_STAGE != 0) ?
    (rx_rb_late_q ? writeback_exec_value_i : rx_rb_q) : issue_rb_value_r;

always @(posedge clk_i or posedge rst_i)
if (rst_i) begin
    rx_valid_q <= 0;
    rx_opcode_q <= 0; rx_pc_q <= 0;
    rx_ra_q <= 0; rx_rb_q <= 0;
    rx_class_q <= 0; rx_fault_q <= 0;
    rx_alu_func_q <= `ALU_NONE; rx_alu_src_a_q <= 0; rx_alu_src_b_q <= 0;
    rx_store_width_q <= 0;
    rx_ra_late_q <= 0; rx_rb_late_q <= 0;
end else if ((EXTRA_OPERAND_STAGE != 0) && rx_kill_w) begin
    rx_valid_q <= 0;
    rx_class_q <= 0; rx_fault_q <= 0;
    rx_ra_late_q <= 0; rx_rb_late_q <= 0;
end else if (r_fire_w) begin
    rx_valid_q <= 1;
    rx_opcode_q <= fetch_instr_i; rx_pc_q <= fetch_pc_i;
    rx_ra_q <= issue_ra_value_r; rx_rb_q <= issue_rb_value_r;
    rx_class_q <= {issue_exec_w, issue_lsu_w, issue_branch_w, issue_mul_w,
                   issue_div_w, issue_csr_w, issue_sb_alloc_w, issue_invalid_w};
    rx_fault_q <= issue_fault_w;
    rx_alu_func_q <= fetch_alu_func_i;
    rx_alu_src_a_q <= fetch_alu_src_a_i;
    rx_alu_src_b_q <= fetch_alu_src_b_i;
    rx_store_width_q <= fetch_store_width_i;
    rx_ra_late_q <= r_ra_late_w;
    rx_rb_late_q <= r_rb_late_w;
end else if ((EXTRA_OPERAND_STAGE != 0) && opcode_issue_r) begin
    rx_valid_q <= 0;
    rx_class_q <= 0; rx_fault_q <= 0;
    rx_ra_late_q <= 0; rx_rb_late_q <= 0;
end else if ((EXTRA_OPERAND_STAGE != 0) && rx_valid_q) begin
    // LSU admission stalls do not freeze E1/E2/WB. Materialize each final
    // operand before its referenced E1 producer advances; keep packet identity.
    if (rx_ra_late_q) begin rx_ra_q <= x_ra_w; rx_ra_late_q <= 0; end
    if (rx_rb_late_q) begin rx_rb_q <= x_rb_w; rx_rb_late_q <= 0; end
end

always @(posedge clk_i or posedge rst_i)
if (rst_i) irq_inflight_q <= 0;
else if (branch_csr_request_i) irq_inflight_q <= 0;
else if ((EXTRA_OPERAND_STAGE != 0) && opcode_issue_r && x_take_interrupt_w)
    irq_inflight_q <= 1;
// Keep IRQ reservation across intermediate E2 squash until CSR trap redirect.

assign opcode_alu_func_o = (EXTRA_OPERAND_STAGE != 0) ? rx_alu_func_q : fetch_alu_func_i;
assign opcode_alu_src_a_o = (EXTRA_OPERAND_STAGE != 0) ? rx_alu_src_a_q : fetch_alu_src_a_i;
assign opcode_alu_src_b_o = (EXTRA_OPERAND_STAGE != 0) ? rx_alu_src_b_q : fetch_alu_src_b_i;
assign lsu_store_width_o = (EXTRA_OPERAND_STAGE != 0) ? rx_store_width_q : fetch_store_width_i;
// P7A_OPERAND_STAGE_END

// pipe_ctrl 保存 E1/E2/WB 指令身份、结果及异常；返回 rd/result 给旁路逻辑。
// issue 侧给出整体 stall，pipe_ctrl 在除法或访存未完成时要求所有阶段保持。
// 本顶层把外部 squash_e1_e2_i / squash_wb_i 固定为 0，主要使用内部异常清空。
riscv_pipe_ctrl
#( 
     .SUPPORT_LOAD_BYPASS(SUPPORT_LOAD_BYPASS)
    ,.SUPPORT_MUL_BYPASS(SUPPORT_MUL_BYPASS)
    ,.REGISTER_MEM_COMPLETE(REGISTER_MEM_COMPLETE)
    ,.MEM_WB_ALIGN(MEM_WB_ALIGN)
)
u_pipe_ctrl
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)    

    // Issue
    ,.issue_valid_i(opcode_issue_r)
    ,.issue_accept_i(opcode_accept_r)
    ,.issue_stall_i(stall_w)
    ,.issue_lsu_i(x_lsu_w)
    ,.issue_csr_i(x_csr_w)
    ,.issue_div_i(x_div_w)
    ,.issue_mul_i(x_mul_w)
    ,.issue_branch_i(x_branch_w)
    ,.issue_rd_valid_i(x_rd_valid_w)
    ,.issue_rd_i(x_rd_idx_w)
    ,.issue_exception_i(x_fault_w)
    ,.issue_pc_i(opcode_pc_o)
    ,.issue_opcode_i(opcode_opcode_o)
    ,.issue_operand_ra_i(opcode_ra_operand_o)
    ,.issue_operand_rb_i(opcode_rb_operand_o)
    ,.issue_branch_taken_i(branch_d_exec_request_i)
    ,.issue_branch_target_i(branch_d_exec_pc_i)
    ,.take_interrupt_i(x_take_interrupt_w)

    // Execution stage 1: ALU result
    ,.alu_result_e1_i(writeback_exec_value_i)
    ,.csr_result_value_e1_i(csr_result_e1_value_i)
    ,.csr_result_write_e1_i(csr_result_e1_write_i)
    ,.csr_write_e1_i(csr_write_e1_i)
    ,.csr_result_wdata_e1_i(csr_result_e1_wdata_i)
    ,.csr_result_exception_e1_i(csr_result_e1_exception_i)
    ,.csr_result_exception_nonzero_e1_i(csr_result_e1_exception_nonzero_i)

    // Execution stage 1
    ,.load_e1_o(pipe_load_e1_w)
    ,.store_e1_o(pipe_store_e1_w)
    ,.mul_e1_o(pipe_mul_e1_w)
    ,.branch_e1_o(pipe_branch_e1_w)
    ,.rd_e1_o(pipe_rd_e1_w)
    ,.rd_e1_raw_o(pipe_rd_e1_raw_w)
    ,.rd_e1_valid_o(pipe_rd_e1_valid_w)
    ,.pc_e1_o(pipe_pc_e1_w)
    ,.opcode_e1_o(pipe_opcode_e1_w)
    ,.operand_ra_e1_o(pipe_operand_ra_e1_w)
    ,.operand_rb_e1_o(pipe_operand_rb_e1_w)

    // Execution stage 2: Other results
    ,.mem_complete_i(writeback_mem_valid_i)
    ,.mem_killed_i(writeback_mem_killed_i)
    ,.mem_result_e2_i(writeback_mem_value_i)
    ,.mem_exception_e2_i(writeback_mem_exception_i)
    ,.mul_result_e2_i(writeback_mul_value_i)

    // Execution stage 2
    ,.load_e2_o(pipe_load_e2_w)
    ,.mul_e2_o(pipe_mul_e2_w)
    ,.rd_e2_o(pipe_rd_e2_w)
    ,.rd_e2_raw_o(pipe_rd_e2_raw_w)
    ,.rd_e2_valid_o(pipe_rd_e2_valid_w)
    ,.rd_e2_bypass_valid_o(pipe_rd_e2_bypass_valid_w)
    ,.result_e2_o(pipe_result_e2_w)

    ,.memory_kill_o(memory_kill_o)
    ,.memory_completion_wait_o(memory_completion_wait_o)
    ,.memory_commit_block_o(memory_commit_block_o)
    ,.stall_o(pipe_stall_raw_w)
    ,.squash_e1_e2_o(pipe_squash_e1_e2_w)
    ,.squash_e1_e2_i((MEM_WB_ALIGN != 0) && branch_csr_request_i)
    ,.squash_wb_i((MEM_WB_ALIGN != 0) && branch_csr_request_i)

    // Out of pipe: Divide Result
    ,.div_complete_i(writeback_div_valid_i)
    ,.div_result_i(writeback_div_value_i)

    // Commit
    ,.valid_wb_o(pipe_valid_wb_w)
    ,.csr_wb_o(pipe_csr_wb_w)
    ,.rd_wb_o(pipe_rd_wb_w)
    ,.rd_wb_raw_o(pipe_rd_wb_raw_w)
    ,.rd_wb_valid_o(pipe_rd_wb_valid_w)
    ,.rd_wb_bypass_valid_o(pipe_rd_wb_bypass_valid_w)
    ,.result_wb_o(pipe_result_wb_w)
    ,.pc_wb_o(pipe_pc_wb_w)
    ,.opcode_wb_o(pipe_opc_wb_w)
    ,.operand_ra_wb_o(pipe_ra_val_wb_w)
    ,.operand_rb_wb_o(pipe_rb_val_wb_w)
    ,.exception_wb_o(pipe_exception_wb_w)
    ,.instruction_retired_wb_o(pipe_instruction_retired_w)
    ,.pipeline_empty_o(pipe_empty_w)
    ,.csr_write_wb_o(csr_writeback_write_o)
    ,.csr_waddr_wb_o(csr_writeback_waddr_o)
    ,.csr_wdata_wb_o(csr_writeback_wdata_o)   
);

assign exec_hold_o = stall_w;
assign mul_hold_o  = stall_w;

//-------------------------------------------------------------
// Pipe1 - Status tracking
//-------------------------------------------------------------
assign csr_writeback_exception_o      = pipe_exception_wb_w;
assign csr_writeback_exception_pc_o   = pipe_pc_wb_w;
assign csr_writeback_exception_addr_o = pipe_result_wb_w;
assign instruction_retired_o          = pipe_instruction_retired_w;

//-------------------------------------------------------------
// Blocking events (division, CSR unit access)
//-------------------------------------------------------------
// 多周期除法和 CSR 访问按串行事件处理：发出后设置 pending，完成/异常清空时解除。
// CSR 新指令还要求流水为空，使特权状态修改和异常入口保持顺序。

// Division operations take 2 - 34 cycles and stall
// the pipeline (complete out-of-pipe) until completed.
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    div_pending_q <= 1'b0;
else if (pipe_squash_e1_e2_w)
    div_pending_q <= 1'b0;
else if ((EXTRA_OPERAND_STAGE != 0) && branch_csr_request_i)
    div_pending_q <= 1'b0;
// A serial reservation killed while still in RX has never launched.
// Do not clear an older in-flight owner using a stale RX class alone.
else if ((EXTRA_OPERAND_STAGE != 0) && rx_kill_w && rx_valid_q && x_div_w)
    div_pending_q <= 1'b0;
else if ((EXTRA_OPERAND_STAGE != 0) ? (r_fire_w && issue_div_w) :
                                    (div_opcode_valid_o && x_div_w))
    div_pending_q <= 1'b1;
else if (writeback_div_valid_i)
    div_pending_q <= 1'b0;

// CSR operations are infrequent - avoid any complications of pipelining them.
// These only take a 2-3 cycles anyway and may result in a pipe flush (e.g. ecall, ebreak..).
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    csr_pending_q <= 1'b0;
else if (pipe_squash_e1_e2_w)
    csr_pending_q <= 1'b0;
else if ((EXTRA_OPERAND_STAGE != 0) && branch_csr_request_i)
    csr_pending_q <= 1'b0;
// A serial reservation killed while still in RX has never launched.
// Do not clear an older in-flight owner using a stale RX class alone.
else if ((EXTRA_OPERAND_STAGE != 0) && rx_kill_w && rx_valid_q && x_csr_w)
    csr_pending_q <= 1'b0;
else if ((EXTRA_OPERAND_STAGE != 0) ? (r_fire_w && issue_csr_w) :
                                    (csr_opcode_valid_o && x_csr_w))
    csr_pending_q <= 1'b1;
else if (pipe_csr_wb_w)
    csr_pending_q <= 1'b0;

assign squash_w = pipe_squash_e1_e2_w;

//-------------------------------------------------------------
// Issue / scheduling logic
//-------------------------------------------------------------
// 组合记分板每拍从 E1/E2 状态重新计算：不能旁路的 load/mul 目的寄存器标记忙。
// 调度同时检查 rs1、rs2 和 rd，覆盖读后写依赖及目的寄存器冲突。
// 允许 E1 乘法旁路时去掉对应等待，必须使用 multiplier 提供的 E1 结果。
reg [31:0] scoreboard_r;

always @ *
begin
    opcode_issue_r     = 1'b0;
    opcode_accept_r    = 1'b0;
    scoreboard_r       = 32'b0;

    // Execution units with >= 2 cycle latency
    if ((SUPPORT_LOAD_BYPASS == 0) || (MEM_WB_ALIGN != 0))
    begin
        if (pipe_load_e2_w)
            scoreboard_r[pipe_rd_e2_w] = 1'b1;
    end
    if (SUPPORT_MUL_BYPASS == 0)
    begin
        if (pipe_mul_e2_w)
            scoreboard_r[pipe_rd_e2_w] = 1'b1;
    end

    // Execution units with >= 1 cycle latency (loads / multiply)
    if (pipe_load_e1_w || (pipe_mul_e1_w && (SUPPORT_MUL_E1_BYPASS == 0)))
        scoreboard_r[pipe_rd_e1_w] = 1'b1;

    // load/store 后一拍对 mul/div/CSR 使用全忙记分板，实现额外执行单元时序限制。
    // Do not start multiply, division or CSR operation in the cycle after a load (leaving only ALU operations and branches)
    if ((pipe_load_e1_w || pipe_store_e1_w) && (issue_mul_w || issue_div_w || issue_csr_w))
        scoreboard_r = 32'hFFFFFFFF;

    // 阻塞优先级：LSU 请求等待、流水 stall、除法 pending、CSR pending/等待流水排空。
    // 上述条件均解除且候选指令无记分板冲突时，才同时置 issue 与 accept。
    // Stall - no issues...
    if (lsu_stall_i || stall_w ||
        ((EXTRA_OPERAND_STAGE == 0) && (div_pending_q || csr_pending_q)) ||
        ((EXTRA_OPERAND_STAGE != 0) && (rx_kill_w || irq_inflight_q)) ||
        (x_csr_w && ~pipe_empty_w))
        ;
    // R owns dependency admission; X consumes only the registered RX packet.
    else if (x_valid_w && !x_post_mem_block_w &&
        ((EXTRA_OPERAND_STAGE != 0) || !issue_data_hazard_w))
    begin
        opcode_issue_r  = 1'b1;
        opcode_accept_r = 1'b1;

        if (opcode_accept_r && issue_sb_alloc_w && (|issue_rd_idx_w))
            scoreboard_r[issue_rd_idx_w] = 1'b1;
    end 
end

// 接收指令后向单元广播有效位；LSU/CSR 额外屏蔽中断启动时的副作用请求。
// 中断启动时不向 fetch 返回 accept，当前指令可在异常返回后重新执行。
assign lsu_opcode_valid_o   = opcode_issue_r & ~x_take_interrupt_w;
assign exec_opcode_valid_o  = opcode_issue_r &
    ~((EXTRA_OPERAND_STAGE != 0) && x_take_interrupt_w);
assign mul_opcode_valid_o   = enable_muldiv_w & opcode_issue_r &
    ~((EXTRA_OPERAND_STAGE != 0) && x_take_interrupt_w);
assign div_opcode_valid_o   = enable_muldiv_w & opcode_issue_r &
    ~((EXTRA_OPERAND_STAGE != 0) && x_take_interrupt_w);
assign interrupt_inhibit_o  = csr_pending_q || x_csr_w ||
                             ((EXTRA_OPERAND_STAGE != 0) && irq_inflight_q);

assign fetch_accept_o = (EXTRA_OPERAND_STAGE != 0) ?
    (rx_kill_w ? 1'b0 : (!fetch_valid_i ? 1'b1 : r_fire_w)) :
    (opcode_valid_w ? (opcode_accept_r & ~take_interrupt_i) :
     (fetch_valid_i && branch_predictor_recover_i) ? 1'b0 : 1'b1);

assign stall_w              = pipe_stall_raw_w;

wire profile_r_accept_w = (EXTRA_OPERAND_STAGE != 0) ? r_fire_w : opcode_accept_r;
// Verification-only issue blocking classification. These mutually exclusive
// signals explain why an otherwise valid fetched instruction was not accepted
// in a cycle; they do not participate in the issue decision.
// 以下互斥分类和 profile 信号只解释无法接收指令的原因，不反向影响发射判断。
// 便于维护时区分存储请求等待、长延迟执行、CSR 串行化及寄存器相关性停顿。
wire issue_lsu_block_w = opcode_valid_w && !profile_r_accept_w &&
                         lsu_stall_i;
wire issue_pipe_block_w = opcode_valid_w && !profile_r_accept_w &&
                          !lsu_stall_i && stall_w;
wire issue_div_block_w = opcode_valid_w && !profile_r_accept_w &&
                         !lsu_stall_i && !stall_w && div_pending_q;
wire issue_csr_block_w = opcode_valid_w && !profile_r_accept_w &&
                         !lsu_stall_i && !stall_w && !div_pending_q &&
                         (csr_pending_q || (issue_csr_w && ~pipe_empty_w));
wire issue_scoreboard_block_w = opcode_valid_w && !profile_r_accept_w &&
                                !lsu_stall_i && !stall_w && !div_pending_q &&
                                !(csr_pending_q || (issue_csr_w && ~pipe_empty_w)) &&
                                (issue_post_mem_block_w || issue_data_hazard_w);
wire issue_unclassified_block_w = opcode_valid_w && !profile_r_accept_w &&
                                  !(issue_lsu_block_w || issue_pipe_block_w ||
                                    issue_div_block_w || issue_csr_block_w ||
                                    issue_scoreboard_block_w);

// Observability only; priority partitions scoreboard cycles without overlap.
// 1: post-memory unit restriction, 2: load RAW, 3: load WAW,
// 4: multiply dependency, 5: residual. Zero means no scoreboard block.
wire profile_load_e1_raw_w = pipe_load_e1_w &&
    ((issue_uses_rs1_w && issue_ra_idx_w != 5'b0 && issue_e1_rd_match_rs1_w) ||
     (issue_uses_rs2_w && issue_rb_idx_w != 5'b0 && issue_e1_rd_match_rs2_w));
wire profile_load_e2_raw_w = ((SUPPORT_LOAD_BYPASS == 0) || (MEM_WB_ALIGN != 0)) && pipe_load_e2_w &&
    ((issue_uses_rs1_w && issue_ra_idx_w != 5'b0 && issue_e2_rd_match_rs1_w) ||
     (issue_uses_rs2_w && issue_rb_idx_w != 5'b0 && issue_e2_rd_match_rs2_w));
wire profile_load_waw_w = issue_uses_rd_w &&
    ((pipe_load_e1_w && issue_e1_rd_match_rd_w) ||
     (((SUPPORT_LOAD_BYPASS == 0) || (MEM_WB_ALIGN != 0)) && pipe_load_e2_w && issue_e2_rd_match_rd_w));
wire [2:0] issue_scoreboard_reason_w = !issue_scoreboard_block_w ? 3'd0 :
    issue_post_mem_block_w ? 3'd1 :
    (profile_load_e1_raw_w || profile_load_e2_raw_w) ? 3'd2 :
    profile_load_waw_w ? 3'd3 :
    (((pipe_mul_e1_w && (SUPPORT_MUL_E1_BYPASS == 0) && issue_e1_dep_hazard_w) ||
      (pipe_mul_e2_w && (SUPPORT_MUL_BYPASS == 0) && issue_e2_dep_hazard_w)) ? 3'd4 : 3'd5);

//-------------------------------------------------------------
// Register File
//------------------------------------------------------------- 
wire [31:0] issue_ra_value_w;
wire [31:0] issue_rb_value_w;
wire [31:0] issue_b_ra_value_w;
wire [31:0] issue_b_rb_value_w;

// Register file: 1W2R
// 寄存器文件没有单独写使能：无有效写回时 pipe_ctrl 输出 rd=0，写 x0 被忽略。
// 同拍写回/读取以及尚未写回结果的相关性由下方旁路选择处理。
riscv_regfile
#(
     .SUPPORT_REGFILE_XILINX(SUPPORT_REGFILE_XILINX)
    ,.SUPPORT_REGFILE_DISTRIBUTED(SUPPORT_REGFILE_DISTRIBUTED)
)
u_regfile
(
    .clk_i(clk_i),
    .rst_i(rst_i),

    // Write ports
    .rd0_i(pipe_rd_wb_w),
    .rd0_value_i(pipe_result_wb_w),

    // Read ports
    .ra0_i(issue_ra_idx_w),
    .rb0_i(issue_rb_idx_w),
    .ra0_value_o(issue_ra_value_w),
    .rb0_value_o(issue_rb_value_w)
);

//-------------------------------------------------------------
// Issue Slot 0
//------------------------------------------------------------- 
assign opcode_opcode_o = x_opcode_w;
assign opcode_pc_o     = x_pc_w;
assign opcode_rd_idx_o = x_rd_idx_w;
assign opcode_ra_idx_o = x_ra_idx_w;
assign opcode_rb_idx_o = x_rb_idx_w;
assign opcode_invalid_o= 1'b0; 

// Operand validity is independent of stall. Architectural/hazard validity
// remains stall-qualified in pipe_ctrl. When stall is asserted, every unit's
// opcode_valid is zero, execute/multiply hold, and pipe state holds; no changed
// operand can be consumed until stall clears, when raw and original valid agree.
wire issue_e2_bypass_available_w = pipe_rd_e2_bypass_valid_w &&
    !(pipe_mul_e2_w && (SUPPORT_MUL_BYPASS == 0)) &&
    !(pipe_load_e2_w && ((SUPPORT_LOAD_BYPASS == 0) || (MEM_WB_ALIGN != 0)));
wire issue_e1_bypass_mul_w = pipe_mul_e1_w && (SUPPORT_MUL_E1_BYPASS != 0);
wire [31:0] issue_e1_bypass_value_w = issue_e1_bypass_mul_w ?
    writeback_mul_e1_value_i : writeback_exec_value_i;

// Decode producer matches in parallel, then make the selects disjoint.
// The newest producer retains priority E1 > E2 > WB > register file.
// Default0 ignores optional metadata inputs, including unconnected X/Z.
// In a buffered core the flags equal the actual held indices' ordinary !=0.
wire issue_ra_nonzero_w = (USE_DECODED_NONZERO != 0) ? fetch_ra_nonzero_i : (issue_ra_idx_w != 5'b0);
wire issue_rb_nonzero_w = (USE_DECODED_NONZERO != 0) ? fetch_rb_nonzero_i : (issue_rb_idx_w != 5'b0);
wire issue_ra_e1_match_w = pipe_rd_e1_valid_w && (pipe_rd_e1_raw_w == issue_ra_idx_w);
wire issue_rb_e1_match_w = pipe_rd_e1_valid_w && (pipe_rd_e1_raw_w == issue_rb_idx_w);
wire issue_ra_e2_match_w = issue_e2_bypass_available_w && (pipe_rd_e2_raw_w == issue_ra_idx_w);
wire issue_rb_e2_match_w = issue_e2_bypass_available_w && (pipe_rd_e2_raw_w == issue_rb_idx_w);
wire issue_ra_wb_match_w = pipe_rd_wb_bypass_valid_w && (pipe_rd_wb_raw_w == issue_ra_idx_w);
wire issue_rb_wb_match_w = pipe_rd_wb_bypass_valid_w && (pipe_rd_wb_raw_w == issue_rb_idx_w);
wire issue_ra_e1_sel_w = issue_ra_nonzero_w && issue_ra_e1_match_w;
wire issue_rb_e1_sel_w = issue_rb_nonzero_w && issue_rb_e1_match_w;
wire issue_ra_e2_sel_w = issue_ra_nonzero_w && !issue_ra_e1_match_w && issue_ra_e2_match_w;
wire issue_rb_e2_sel_w = issue_rb_nonzero_w && !issue_rb_e1_match_w && issue_rb_e2_match_w;
wire issue_ra_wb_sel_w = issue_ra_nonzero_w && !issue_ra_e1_match_w && !issue_ra_e2_match_w && issue_ra_wb_match_w;
wire issue_rb_wb_sel_w = issue_rb_nonzero_w && !issue_rb_e1_match_w && !issue_rb_e2_match_w && issue_rb_wb_match_w;
wire issue_ra_rf_sel_w = issue_ra_nonzero_w && !issue_ra_e1_match_w && !issue_ra_e2_match_w && !issue_ra_wb_match_w;
wire issue_rb_rf_sel_w = issue_rb_nonzero_w && !issue_rb_e1_match_w && !issue_rb_e2_match_w && !issue_rb_wb_match_w;

// Keep the six raw producer matches, not the disjoint diagnostic selects.
// Factor the original bitwise priority masks so the late E1 comparison enters
// the final data selection. The zero-register mask can share that final LUT.
// Raw matches/nonzero are normalized 0/1/X by logical/equality operators.
// Bitwise distributivity therefore preserves all original four-state outputs,
// including selected Z becoming X. A conditional operator would change this.
// Keep only the WB/RF tails. Each final bit then has six inputs:
// nonzero, E1 match/data, E2 match/data, and the kept WB/RF tail.
// No FF, cycle, expression or maximum-fanout constraint is changed.
wire [31:0] issue_ra_wb_rf_w /* synthesis syn_keep=1 */ =
    ({32{issue_ra_wb_match_w}} & pipe_result_wb_w) |
    ({32{~issue_ra_wb_match_w}} & issue_ra_value_w);
wire [31:0] issue_ra_e2_wb_rf_w =
    ({32{issue_ra_e2_match_w}} & pipe_result_e2_w) |
    ({32{~issue_ra_e2_match_w}} & issue_ra_wb_rf_w);
assign issue_ra_value_r = {32{issue_ra_nonzero_w}} &
    (({32{issue_ra_e1_match_w}} & issue_e1_bypass_value_w) |
     ({32{~issue_ra_e1_match_w}} & issue_ra_e2_wb_rf_w));
wire [31:0] issue_rb_wb_rf_w /* synthesis syn_keep=1 */ =
    ({32{issue_rb_wb_match_w}} & pipe_result_wb_w) |
    ({32{~issue_rb_wb_match_w}} & issue_rb_value_w);
wire [31:0] issue_rb_e2_wb_rf_w =
    ({32{issue_rb_e2_match_w}} & pipe_result_e2_w) |
    ({32{~issue_rb_e2_match_w}} & issue_rb_wb_rf_w);
assign issue_rb_value_r = {32{issue_rb_nonzero_w}} &
    (({32{issue_rb_e1_match_w}} & issue_e1_bypass_value_w) |
     ({32{~issue_rb_e1_match_w}} & issue_rb_e2_wb_rf_w));

assign opcode_ra_operand_o = x_ra_w;
assign opcode_rb_operand_o = x_rb_w;

//-------------------------------------------------------------
// Load store unit
//-------------------------------------------------------------
assign lsu_opcode_opcode_o      = opcode_opcode_o;
assign lsu_opcode_pc_o          = opcode_pc_o;
assign lsu_opcode_rd_idx_o      = opcode_rd_idx_o;
assign lsu_opcode_ra_idx_o      = opcode_ra_idx_o;
assign lsu_opcode_rb_idx_o      = opcode_rb_idx_o;
assign lsu_opcode_ra_operand_o  = opcode_ra_operand_o;
assign lsu_opcode_rb_operand_o  = opcode_rb_operand_o;
assign lsu_opcode_invalid_o     = 1'b0;

//-------------------------------------------------------------
// Multiply
//-------------------------------------------------------------
assign mul_opcode_opcode_o      = opcode_opcode_o;
assign mul_opcode_pc_o          = opcode_pc_o;
assign mul_opcode_rd_idx_o      = opcode_rd_idx_o;
assign mul_opcode_ra_idx_o      = opcode_ra_idx_o;
assign mul_opcode_rb_idx_o      = opcode_rb_idx_o;
assign mul_opcode_ra_operand_o  = opcode_ra_operand_o;
assign mul_opcode_rb_operand_o  = opcode_rb_operand_o;
assign mul_opcode_invalid_o     = 1'b0;

//-------------------------------------------------------------
// CSR unit
//-------------------------------------------------------------
// LSU/mul/CSR 专用操作数接口都复用本发射槽；非法指令只通过 CSR invalid 输入报告。
// CSR 结果写回以及异常报告由 pipe_ctrl 携带到提交级，避免直接修改寄存器文件。
assign csr_opcode_valid_o       = opcode_issue_r & ~x_take_interrupt_w;
assign csr_opcode_opcode_o      = opcode_opcode_o;
assign csr_opcode_pc_o          = opcode_pc_o;
assign csr_opcode_rd_idx_o      = opcode_rd_idx_o;
assign csr_opcode_ra_idx_o      = opcode_ra_idx_o;
assign csr_opcode_rb_idx_o      = opcode_rb_idx_o;
assign csr_opcode_ra_operand_o  = opcode_ra_operand_o;
assign csr_opcode_rb_operand_o  = opcode_rb_operand_o;
assign csr_opcode_invalid_o     = opcode_issue_r && x_invalid_w;


//-------------------------------------------------------------
// Checker Interface
//-------------------------------------------------------------
// 下方 Verilator 跟踪函数导出提交记录与停顿原因，不属于综合控制通路。
`ifdef verilator
riscv_trace_sim
u_pipe_dec0_verif
(
     .valid_i(pipe_valid_wb_w)
    ,.pc_i(pipe_pc_wb_w)
    ,.opcode_i(pipe_opc_wb_w)
);

wire [4:0] v_pipe_rs1_w = pipe_opc_wb_w[19:15];
wire [4:0] v_pipe_rs2_w = pipe_opc_wb_w[24:20];

function [0:0] complete_valid0; /*verilator public*/
begin
    complete_valid0 = pipe_valid_wb_w;
end
endfunction
function [31:0] complete_pc0; /*verilator public*/
begin
    complete_pc0 = pipe_pc_wb_w;
end
endfunction
function [31:0] complete_opcode0; /*verilator public*/
begin
    complete_opcode0 = pipe_opc_wb_w;
end
endfunction
function [4:0] complete_ra0; /*verilator public*/
begin
    complete_ra0 = v_pipe_rs1_w;
end
endfunction
function [4:0] complete_rb0; /*verilator public*/
begin
    complete_rb0 = v_pipe_rs2_w;
end
endfunction
function [4:0] complete_rd0; /*verilator public*/
begin
    complete_rd0 = pipe_rd_wb_w;
end
endfunction
function [31:0] complete_ra_val0; /*verilator public*/
begin
    complete_ra_val0 = pipe_ra_val_wb_w;
end
endfunction
function [31:0] complete_rb_val0; /*verilator public*/
begin
    complete_rb_val0 = pipe_rb_val_wb_w;
end
endfunction
function [31:0] complete_rd_val0; /*verilator public*/
begin
    if (|pipe_rd_wb_w)
        complete_rd_val0 = pipe_result_wb_w;
    else
        complete_rd_val0 = 32'b0;
end
endfunction
function [5:0] complete_exception; /*verilator public*/
begin
    complete_exception = pipe_exception_wb_w;
end
endfunction

// Verification-only observability for the performance baseline. These
// functions expose existing control signals to the SystemC/Verilator harness
// without adding state or changing the synthesized datapath.
function [0:0] profile_issue; /*verilator public*/
begin
    profile_issue = opcode_issue_r && opcode_accept_r;
end
endfunction
function [0:0] profile_retire; /*verilator public*/
begin
    profile_retire = pipe_instruction_retired_w;
end
endfunction
function [0:0] profile_lsu_stall; /*verilator public*/
begin
    profile_lsu_stall = lsu_stall_i;
end
endfunction
function [0:0] profile_pipe_stall; /*verilator public*/
begin
    profile_pipe_stall = stall_w;
end
endfunction
function [0:0] profile_div_hold; /*verilator public*/
begin
    profile_div_hold = div_pending_q;
end
endfunction
function [0:0] profile_csr_hold; /*verilator public*/
begin
    profile_csr_hold = csr_pending_q;
end
endfunction
function [0:0] profile_load_issue; /*verilator public*/
begin
    profile_load_issue = pipe_load_e1_w;
end
endfunction
function [0:0] profile_store_issue; /*verilator public*/
begin
    profile_store_issue = pipe_store_e1_w;
end
endfunction
function [0:0] profile_mul_issue; /*verilator public*/
begin
    profile_mul_issue = pipe_mul_e1_w;
end
endfunction
function [0:0] profile_div_issue; /*verilator public*/
begin
    profile_div_issue = opcode_issue_r && x_div_w;
end
endfunction
function [0:0] profile_csr_issue; /*verilator public*/
begin
    profile_csr_issue = opcode_issue_r && x_csr_w;
end
endfunction
function [0:0] profile_branch; /*verilator public*/
begin
    profile_branch = branch_exec_request_i;
end
endfunction
function [0:0] profile_branch_taken; /*verilator public*/
begin
    profile_branch_taken = branch_exec_is_taken_i;
end
endfunction
function [0:0] profile_redirect; /*verilator public*/
begin
    profile_redirect = branch_request_o;
end
endfunction
function [0:0] profile_interrupt; /*verilator public*/
begin
    profile_interrupt = (EXTRA_OPERAND_STAGE != 0) ?
                        (opcode_issue_r && x_take_interrupt_w) : take_interrupt_i;
end
endfunction
function [0:0] profile_issue_blocked; /*verilator public*/
begin
    profile_issue_blocked = opcode_valid_w && !opcode_accept_r &&
                           (lsu_stall_i || stall_w || div_pending_q ||
                            csr_pending_q || (issue_csr_w && ~pipe_empty_w));
end
endfunction
function [0:0] profile_issue_lsu_block; /*verilator public*/
begin
    profile_issue_lsu_block = issue_lsu_block_w;
end
endfunction
function [0:0] profile_issue_pipe_block; /*verilator public*/
begin
    profile_issue_pipe_block = issue_pipe_block_w;
end
endfunction
function [0:0] profile_issue_div_block; /*verilator public*/
begin
    profile_issue_div_block = issue_div_block_w;
end
endfunction
function [0:0] profile_issue_csr_block; /*verilator public*/
begin
    profile_issue_csr_block = issue_csr_block_w;
end
endfunction
function [0:0] profile_issue_scoreboard_block; /*verilator public*/
begin
    profile_issue_scoreboard_block = issue_scoreboard_block_w;
end
endfunction
function [2:0] profile_scoreboard_reason; /*verilator public*/
begin
    profile_scoreboard_reason = issue_scoreboard_reason_w;
end
endfunction
function [0:0] profile_issue_unclassified_block; /*verilator public*/
begin
    profile_issue_unclassified_block = issue_unclassified_block_w;
end
endfunction
`endif


endmodule
