//-----------------------------------------------------------------
//                         biRISC-V CPU
//                            V0.8.1
//                     Ultra-Embedded.com
//                     Copyright 2019-2020
//
//                   admin@ultra-embedded.com
//
//                     License: Apache 2.0
//-----------------------------------------------------------------
// Copyright 2020 Ultra-Embedded.com
// 
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
// 
//     http://www.apache.org/licenses/LICENSE-2.0
// 
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//-----------------------------------------------------------------

module biriscv_issue
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_MULDIV   = 1
    ,parameter SUPPORT_BRANCH_RESOLVE_E1 = 0
    ,parameter SUPPORT_JALR_COMPARE_TARGET = 0
    ,parameter SUPPORT_LSU_EXCEPTION_ENCODING = 0
    ,parameter SUPPORT_DUAL_ISSUE = 1
    ,parameter SUPPORT_CAPTURED_RF = 0
    ,parameter SUPPORT_LOAD_BYPASS = 1
    ,parameter SUPPORT_MUL_BYPASS = 1
    ,parameter SUPPORT_REGFILE_XILINX = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     output [1:0]    instruction_retired_o
    ,input           clk_i
    ,input           rst_i
    ,input           fetch0_valid_i
    ,input [31:0]    fetch0_pred_next_pc_i
    ,input           fetch0_pred_taken_i
    ,input  [63:0]   head_opcode_next_i
    ,input           head_reload_i
    ,input  [ 31:0]  fetch0_instr_i
    ,input  [  8:0]  fetch0_alu_ctrl_i
    ,input  [ 31:0]  fetch0_pc_i
    ,input           fetch0_fault_fetch_i
    ,input           fetch0_fault_page_i
    ,input           fetch0_instr_exec_i
    ,input           fetch0_instr_lsu_i
    ,input           fetch0_instr_branch_i
    ,input           fetch0_instr_mul_i
    ,input           fetch0_instr_div_i
    ,input           fetch0_instr_csr_i
    ,input           fetch0_instr_rd_valid_i
    ,input           fetch0_instr_invalid_i
    ,input           fetch1_valid_i
    ,input [31:0]    fetch1_pred_next_pc_i
    ,input           fetch1_pred_taken_i
    ,input  [ 31:0]  fetch1_instr_i
    ,input  [  8:0]  fetch1_alu_ctrl_i
    ,input  [ 31:0]  fetch1_pc_i
    ,input           fetch1_fault_fetch_i
    ,input           fetch1_fault_page_i
    ,input           fetch1_instr_exec_i
    ,input           fetch1_instr_lsu_i
    ,input           fetch1_instr_branch_i
    ,input           fetch1_instr_mul_i
    ,input           fetch1_instr_div_i
    ,input           fetch1_instr_csr_i
    ,input           fetch1_instr_rd_valid_i
    ,input           fetch1_instr_invalid_i
    ,input           branch_exec0_request_i
    ,input           branch_exec0_is_taken_i
    ,input           branch_exec0_is_not_taken_i
    ,input  [ 31:0]  branch_exec0_source_i
    ,input           branch_exec0_is_call_i
    ,input           branch_exec0_is_ret_i
    ,input           branch_exec0_is_jmp_i
    ,input  [ 31:0]  branch_exec0_pc_i
    ,input           branch_d_exec0_request_i
    ,input           branch_d_exec0_taken_raw_i
    ,input  [ 31:0]  branch_jalr_exec0_target_i
    ,input  [ 31:0]  branch_d_exec0_pc_i
    ,input  [  1:0]  branch_d_exec0_priv_i
    ,input           branch_exec1_request_i
    ,input           branch_exec1_is_taken_i
    ,input           branch_exec1_is_not_taken_i
    ,input  [ 31:0]  branch_exec1_source_i
    ,input           branch_exec1_is_call_i
    ,input           branch_exec1_is_ret_i
    ,input           branch_exec1_is_jmp_i
    ,input  [ 31:0]  branch_exec1_pc_i
    ,input           branch_d_exec1_request_i
    ,input  [ 31:0]  branch_jalr_exec1_target_i
    ,input  [ 31:0]  branch_d_exec1_pc_i
    ,input  [  1:0]  branch_d_exec1_priv_i
    ,input           branch_csr_request_i
    ,input  [ 31:0]  branch_csr_pc_i
    ,input  [  1:0]  branch_csr_priv_i
    ,input  [ 31:0]  writeback_exec0_value_i
    ,input  [ 31:0]  writeback_exec1_value_i
    ,input           writeback_mem_valid_i
    ,input  [ 31:0]  writeback_mem_value_i
    ,input  [  5:0]  writeback_mem_exception_i
    ,input  [ 31:0]  writeback_mul_value_i
    ,input           writeback_div_valid_i
    ,input  [ 31:0]  writeback_div_value_i
    ,input  [ 31:0]  csr_result_e1_value_i
    ,input           csr_result_e1_write_i
    ,input  [ 31:0]  csr_result_e1_wdata_i
    ,input  [  5:0]  csr_result_e1_exception_i
    ,input           lsu_stall_i
    ,input           take_interrupt_i

    // Outputs
    ,output          fetch0_accept_o
    ,output          fetch1_accept_o
    ,output          branch_request_o
    ,output [ 31:0]  branch_pc_o
    ,output [  1:0]  branch_priv_o
    ,output          branch_info_request_o
    ,output          branch_info_is_taken_o
    ,output          branch_info_is_not_taken_o
    ,output [ 31:0]  branch_info_source_o
    ,output          branch_info_is_call_o
    ,output          branch_info_is_ret_o
    ,output          branch_info_is_jmp_o
    ,output [ 31:0]  branch_info_pc_o
    ,output          exec0_opcode_valid_o
    ,output [  8:0]  exec0_alu_ctrl_o
    ,output          exec1_opcode_valid_o
    ,output [  8:0]  exec1_alu_ctrl_o
    ,output          lsu_opcode_valid_o
    ,output          csr_opcode_valid_o
    ,output          mul_opcode_valid_o
    ,output          div_opcode_valid_o
    ,output [ 31:0]  opcode0_opcode_o
    ,output [ 31:0]  opcode0_pc_o
    ,output          opcode0_invalid_o
    ,output [  4:0]  opcode0_rd_idx_o
    ,output [  4:0]  opcode0_ra_idx_o
    ,output [  4:0]  opcode0_rb_idx_o
    ,output [ 31:0]  opcode0_ra_operand_o
    ,output [ 31:0]  opcode0_rb_operand_o
    ,output [ 31:0]  opcode1_opcode_o
    ,output [ 31:0]  opcode1_pc_o
    ,output          opcode1_invalid_o
    ,output [  4:0]  opcode1_rd_idx_o
    ,output [  4:0]  opcode1_ra_idx_o
    ,output [  4:0]  opcode1_rb_idx_o
    ,output [ 31:0]  opcode1_ra_operand_o
    ,output [ 31:0]  opcode1_rb_operand_o
    ,output [ 31:0]  lsu_opcode_opcode_o
    ,output [ 31:0]  lsu_opcode_pc_o
    ,output          lsu_opcode_invalid_o
    ,output [  4:0]  lsu_opcode_rd_idx_o
    ,output [  4:0]  lsu_opcode_ra_idx_o
    ,output [  4:0]  lsu_opcode_rb_idx_o
    ,output [ 31:0]  lsu_opcode_ra_operand_o
    ,output [ 31:0]  lsu_opcode_rb_operand_o
    ,output          lsu_opcode_cancel_o
    ,output          lsu_completion_hold_o
    ,output          lsu_e1_cancel_o
    ,output [2:0] mul_control_o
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
    ,output          exec0_hold_o
    ,output          exec1_hold_o
    ,output          mul_hold_o
    ,output          interrupt_inhibit_o
);



`include "biriscv_defs.v"
// Declaration before first use for ModelSim SystemVerilog elaboration.
reg head_reload_q;

wire enable_dual_issue_w = SUPPORT_DUAL_ISSUE;
wire enable_muldiv_w     = SUPPORT_MULDIV;
wire enable_mul_bypass_w = SUPPORT_MUL_BYPASS;

// Explicit declarations precede E1 resolver use (no behavior change).
wire pipe0_branch_e1_w;
wire pipe1_branch_e1_w;
wire payload_slot0_w;
wire spec_cond_pair_w;
wire issue_a_branch_w;
wire issue_b_branch_w;
wire issue_b_lsu_w;
reg opcode_a_issue_r;
reg opcode_a_accept_r;
reg opcode_b_issue_r;
reg opcode_b_accept_r;
wire stall_w;
wire pipe0_mem_wb_w,pipe1_mem_wb_w,pipe0_mem_e2_w,pipe1_mem_e2_w;
wire pipe0_wb_fault_w,pipe1_wb_fault_w;
wire squash_w;

//-------------------------------------------------------------
// PC
//-------------------------------------------------------------
wire        single_issue_w;
wire        dual_issue_w;
reg  [31:0] pc_x_q /* synthesis syn_maxfan = 32 */;
wire kill_secondary_e1_q;
reg legacy_kill_secondary_e1_q;
reg primary_pair_e1_q,secondary_lsu_pair_e1_q;
reg [31:0] predicted0_e1_q,predicted1_e1_q;
reg   [1:0] priv_x_q;
wire [28:0] pc_hi_inc_w=pc_x_q[31:3]+29'd1;
wire [31:0] pc_inc4_w={pc_x_q[2] ? pc_hi_inc_w : pc_x_q[31:3],~pc_x_q[2],pc_x_q[1:0]};
wire [31:0] pc_inc8_w={pc_hi_inc_w,pc_x_q[2:0]};
// Resolve the previous accepted branch from registered E1 operands. An older
// exception/CSR redirect wins; stalled E1 resolves only when it can advance.
wire branch0_e1_w=SUPPORT_BRANCH_RESOLVE_E1 && pipe0_branch_e1_w && branch_exec0_request_i;
wire branch1_e1_w=SUPPORT_BRANCH_RESOLVE_E1 && pipe1_branch_e1_w && branch_exec1_request_i;
wire [31:0] resolved_next_e1_w=branch1_e1_w ? branch_exec1_pc_i : branch_exec0_pc_i;
wire [31:0] predicted_next_e1_w=branch1_e1_w ? predicted1_e1_q : predicted0_e1_q;
// Decision is payload-local. The externally visible resolve event still
// requires advancement; admission is already blocked by stall separately.
wire [31:0] primary_prediction_w=payload_slot0_w ? fetch0_pred_next_pc_i : fetch1_pred_next_pc_i;
// BEGIN_CM4_STATIC_PREDICTION_MATCH
// Compare both static successors before the E1 edge. Direction resolves in
// E1 and selects one bit. JALR keeps its complete dynamic-PC comparison.
function [31:0] static_branch_target;
 input [31:0] opc,pc;
 reg [31:0] imm;
 begin
  if ((opc & `INST_JAL_MASK)==`INST_JAL)
   imm={{12{opc[31]}},opc[19:12],opc[20],opc[30:25],opc[24:21],1'b0};
  else
   imm={{19{opc[31]}},opc[31],opc[7],opc[30:25],opc[11:8],1'b0};
  static_branch_target=pc+imm;
 end
endfunction
reg static0_target_match_e1_q,static0_sequence_match_e1_q,static0_jalr_e1_q;
reg static1_target_match_e1_q,static1_sequence_match_e1_q,static1_jalr_e1_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 static0_target_match_e1_q<=0;static0_sequence_match_e1_q<=0;static0_jalr_e1_q<=0;
 static1_target_match_e1_q<=0;static1_sequence_match_e1_q<=0;static1_jalr_e1_q<=0;
end else if(!stall_w)begin
 static0_target_match_e1_q<=static_branch_target(opcode0_opcode_o,opcode0_pc_o)==primary_prediction_w;
 static0_sequence_match_e1_q<=opcode0_pc_o+32'd4==primary_prediction_w;
 static0_jalr_e1_q<=(opcode0_opcode_o & `INST_JALR_MASK)==`INST_JALR;
 static1_target_match_e1_q<=static_branch_target(opcode1_opcode_o,opcode1_pc_o)==fetch1_pred_next_pc_i;
 static1_sequence_match_e1_q<=opcode1_pc_o+32'd4==fetch1_pred_next_pc_i;
 static1_jalr_e1_q<=(opcode1_opcode_o & `INST_JALR_MASK)==`INST_JALR;
end
wire static0_mismatch_e1_w=static0_jalr_e1_q ? ((SUPPORT_JALR_COMPARE_TARGET ? branch_jalr_exec0_target_i : branch_d_exec0_pc_i)!=predicted0_e1_q) :
 !(branch_exec0_is_taken_i ? static0_target_match_e1_q : static0_sequence_match_e1_q);
wire static1_mismatch_e1_w=static1_jalr_e1_q ? ((SUPPORT_JALR_COMPARE_TARGET ? branch_jalr_exec1_target_i : branch_d_exec1_pc_i)!=predicted1_e1_q) :
 !(branch_exec1_is_taken_i ? static1_target_match_e1_q : static1_sequence_match_e1_q);
// END_CM4_STATIC_PREDICTION_MATCH
wire branch_mispredict_raw_e1_w=(branch0_e1_w || branch1_e1_w) &&
 (branch1_e1_w ? static1_mismatch_e1_w : static0_mismatch_e1_w);
wire branch_mispredict_e1_w=branch_mispredict_raw_e1_w && !stall_w && !squash_w && !branch_csr_request_i;

wire primary_predicted_taken_w=payload_slot0_w ? fetch0_pred_taken_i : fetch1_pred_taken_i;
// Conditional pair cancellation is needed only when the actual target skips
// the secondary. B-immediate 4 targets that secondary and must execute it.
wire [31:0] primary_pair_opcode_w=payload_slot0_w ? fetch0_instr_i : fetch1_instr_i;
wire primary_skips_secondary_w={primary_pair_opcode_w[31],primary_pair_opcode_w[7],
    primary_pair_opcode_w[30:25],primary_pair_opcode_w[11:8],1'b0} != 13'd4;

always @(posedge clk_i or posedge rst_i)
if(rst_i)begin predicted0_e1_q<=0;predicted1_e1_q<=0;primary_pair_e1_q<=0;secondary_lsu_pair_e1_q<=0;end
else if(!stall_w)begin
 predicted0_e1_q<=primary_prediction_w;predicted1_e1_q<=fetch1_pred_next_pc_i;
 primary_pair_e1_q<=primary_skips_secondary_w && spec_cond_pair_w && opcode_a_issue_r && opcode_a_accept_r && opcode_b_issue_r && opcode_b_accept_r && !take_interrupt_i;
 secondary_lsu_pair_e1_q<=primary_skips_secondary_w && spec_cond_pair_w && opcode_a_issue_r && opcode_a_accept_r && opcode_b_issue_r && opcode_b_accept_r && issue_b_lsu_w && !take_interrupt_i;
end
assign kill_secondary_e1_q=SUPPORT_BRANCH_RESOLVE_E1 ?
 (primary_pair_e1_q && branch0_e1_w && branch_d_exec0_taken_raw_i) : legacy_kill_secondary_e1_q;
assign lsu_e1_cancel_o=SUPPORT_BRANCH_RESOLVE_E1 && secondary_lsu_pair_e1_q && branch0_e1_w && branch_d_exec0_taken_raw_i;



always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pc_x_q <= 32'b0;
else if (branch_csr_request_i)
    pc_x_q <= branch_csr_pc_i;
// BEGIN_CM4_PC_STALL_BOUNDARY
// CSR redirect keeps its original priority. E1 mode cannot issue while
// stalled; factor that hold before selecting branch/issue PC payloads.
else if (SUPPORT_BRANCH_RESOLVE_E1 && stall_w)
    ;
else if (branch_mispredict_raw_e1_w && !squash_w)
    pc_x_q <= resolved_next_e1_w;
else if (!SUPPORT_BRANCH_RESOLVE_E1 && branch_d_exec1_request_i)
    pc_x_q <= branch_d_exec1_pc_i;
else if (!SUPPORT_BRANCH_RESOLVE_E1 && branch_d_exec0_request_i)
    pc_x_q <= branch_d_exec0_pc_i;
else if (SUPPORT_BRANCH_RESOLVE_E1 && dual_issue_w && issue_b_branch_w && fetch1_pred_taken_i)
    pc_x_q <= fetch1_pred_next_pc_i;
else if (SUPPORT_BRANCH_RESOLVE_E1 && (single_issue_w || dual_issue_w) && issue_a_branch_w && primary_predicted_taken_w)
    pc_x_q <= primary_prediction_w;
else if (dual_issue_w)
    pc_x_q <= pc_inc8_w;
else if (single_issue_w)
    pc_x_q <= pc_inc4_w;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    priv_x_q <= `PRIV_MACHINE;
else if (branch_csr_request_i)
    priv_x_q <= branch_csr_priv_i;

//-------------------------------------------------------------
// Issue Select
//-------------------------------------------------------------
reg mispredicted_r;
reg slot0_valid_r;
reg slot1_valid_r;

always @ *
begin
    mispredicted_r = 1'b0;
    slot0_valid_r  = 1'b0;
    slot1_valid_r  = 1'b0;

    // Flush due to CSR branch
    if (branch_csr_request_i || squash_w || branch_mispredict_raw_e1_w)
    begin
        slot0_valid_r  = 1'b0;
        slot1_valid_r  = 1'b0;
    end
    // Word 0 valid and expected PC (word 1 may also be valid)
    else if (fetch0_valid_i && {fetch0_pc_i[31:2], 2'b0} == {pc_x_q[31:2], 2'b0})
        slot0_valid_r  = 1'b1;
    // Word 1 valid and expected PC
    else if (fetch1_valid_i && {fetch1_pc_i[31:2], 2'b0} == {pc_x_q[31:2], 2'b0})
        slot1_valid_r  = 1'b1;
    // Neither word is the expected PC - must be a branch misprediction
    else if (fetch0_valid_i || fetch1_valid_i)
        mispredicted_r = 1'b1;
end

// Branch request (CSR branch - ecall, xret, or branch misprediction)
// Note: Correctly predicted branches are silent
assign branch_request_o = branch_csr_request_i | branch_mispredict_e1_w |
    (mispredicted_r && (!SUPPORT_BRANCH_RESOLVE_E1 || (!stall_w && !squash_w)));
assign branch_pc_o               = branch_csr_request_i ? branch_csr_pc_i : branch_mispredict_e1_w ? resolved_next_e1_w : pc_x_q;
assign branch_priv_o             = branch_csr_request_i ? branch_csr_priv_i : priv_x_q;

//-------------------------------------------------------------
// Instruction Decoder
//-------------------------------------------------------------
reg        opcode_a_valid_r;
reg        opcode_b_valid_r;
reg [1:0]  opcode_a_fault_r;
reg [1:0]  opcode_b_fault_r;
reg [31:0] opcode_a_r;
reg [31:0] opcode_b_r;
reg [31:0] opcode_a_pc_r;
reg [31:0] opcode_b_pc_r;

// Data-only select: a live second word has a distinct PC from word zero.
// For every accepted primary, PC equality alone therefore selects the same
// physical payload. Original slot valid/fault/accept checks remain below.
// Payload-only selection uses the expected instruction's word position.
// FIFO word0 has PC[2]=0 and word1 PC[2]=1. Original full-PC and valid
// admission checks remain authoritative; mismatched groups never issue.
// Invalid/unaccepted data may differ and must not cause side effects.
assign payload_slot0_w= !pc_x_q[2];
always @ * begin
    opcode_a_r=payload_slot0_w ? fetch0_instr_i : fetch1_instr_i;
    opcode_a_pc_r=payload_slot0_w ? fetch0_pc_i : fetch1_pc_i;
    opcode_b_r=fetch1_instr_i;
    opcode_b_pc_r=fetch1_pc_i;
end
always @ *
begin


    opcode_a_valid_r = 1'b0;
    opcode_b_valid_r = 1'b0;
    opcode_a_fault_r = 2'b0;
    opcode_b_fault_r = 2'b0;



    // Word 0 (and possibly slot 1) are valid instructions
    if (slot0_valid_r)
    begin
        opcode_a_valid_r = 1'b1;
        opcode_b_valid_r = fetch1_valid_i;


        opcode_a_fault_r = {fetch0_fault_page_i, fetch0_fault_fetch_i};


        opcode_b_fault_r = {fetch1_fault_page_i, fetch1_fault_fetch_i};
    end
    // Word 1 valid - mux to first issue slot
    // Note: Some instruction types can only issue in slot0, hence this muxing
    else if (slot1_valid_r)
    begin
        opcode_a_valid_r = 1'b1;
        opcode_b_valid_r = 1'b0;


        opcode_a_fault_r = {fetch1_fault_page_i, fetch1_fault_fetch_i};


        opcode_b_fault_r = 2'b0;
    end
end

wire [4:0] issue_a_ra_idx_w   = opcode_a_r[19:15];
wire [4:0] issue_a_rb_idx_w   = opcode_a_r[24:20];
wire [4:0] issue_a_rd_idx_w   = opcode_a_r[11:7];
wire       issue_a_sb_alloc_w = (payload_slot0_w ? fetch0_instr_rd_valid_i : fetch1_instr_rd_valid_i);
wire       issue_a_exec_w     = (payload_slot0_w ? fetch0_instr_exec_i     : fetch1_instr_exec_i);
wire       issue_a_lsu_w      = (payload_slot0_w ? fetch0_instr_lsu_i      : fetch1_instr_lsu_i);
assign issue_a_branch_w= (payload_slot0_w ? fetch0_instr_branch_i   : fetch1_instr_branch_i);
wire       issue_a_mul_w      = (payload_slot0_w ? fetch0_instr_mul_i      : fetch1_instr_mul_i);
wire       issue_a_div_w      = (payload_slot0_w ? fetch0_instr_div_i      : fetch1_instr_div_i);
wire       issue_a_csr_w      = (payload_slot0_w ? fetch0_instr_csr_i      : fetch1_instr_csr_i);
wire       issue_a_invalid_w  = (payload_slot0_w ? fetch0_instr_invalid_i  : fetch1_instr_invalid_i);


wire [4:0] issue_b_ra_idx_w   = opcode_b_r[19:15];
wire [4:0] issue_b_rb_idx_w   = opcode_b_r[24:20];
wire [4:0] issue_b_rd_idx_w   = opcode_b_r[11:7];
wire       issue_b_sb_alloc_w = fetch1_instr_rd_valid_i;
wire       issue_b_exec_w     = fetch1_instr_exec_i;
assign issue_b_lsu_w= fetch1_instr_lsu_i;
assign issue_b_branch_w= fetch1_instr_branch_i;
wire       issue_b_mul_w      = fetch1_instr_mul_i;
wire       issue_b_div_w      = fetch1_instr_div_i;
wire       issue_b_csr_w      = fetch1_instr_csr_i;
wire       issue_b_invalid_w  = fetch1_instr_invalid_i;

//-------------------------------------------------------------
// Pipe0 - Status tracking
//------------------------------------------------------------- 
wire        pipe0_squash_e1_e2_w;
wire        pipe1_squash_e1_e2_w;



wire        pipe0_stall_raw_w;

wire        pipe0_load_e1_w;
wire        pipe0_store_e1_w;
wire        pipe0_mul_e1_w;

wire [4:0]  pipe0_rd_e1_w;
wire [4:0] pipe0_rd_e1_payload_w;
wire [4:0] pipe0_rd_e1_next_payload_w;
wire [4:0] pipe0_rd_e1_next_raw_w;
wire pipe0_rd_e1_next_valid_w;

wire [31:0] pipe0_pc_e1_w;
wire [31:0] pipe0_opcode_e1_w;
wire [31:0] pipe0_operand_ra_e1_w;
wire [31:0] pipe0_operand_rb_e1_w;

wire        pipe0_load_e2_w;
wire        pipe0_mul_e2_w;
wire [4:0]  pipe0_rd_e2_w;
wire [4:0] pipe0_rd_e2_payload_w;
wire [4:0] pipe0_rd_e2_next_payload_w;
wire [4:0] pipe0_rd_e2_next_raw_w;
wire pipe0_rd_e2_next_valid_w;
wire [31:0] pipe0_result_e2_w;
wire [31:0] pipe0_result_e2_raw_w;
wire [2:0] pipe0_result_e2_kind_next_w;

wire pipe0_retired_w,pipe1_retired_w;
assign instruction_retired_o={1'b0,pipe0_retired_w}+{1'b0,pipe1_retired_w};
wire        pipe0_valid_wb_w;
wire        pipe0_csr_wb_w;
wire [4:0]  pipe0_rd_wb_w;
wire [4:0] pipe0_rd_wb_payload_w;
wire [4:0] pipe0_rd_wb_next_payload_w;
wire [4:0] pipe0_rd_wb_next_raw_w;
wire pipe0_rd_wb_next_valid_w;
wire [31:0] pipe0_result_wb_w;
wire [31:0] pipe0_result_wb_raw_w;
wire pipe0_memory_wb_next_w;
wire [31:0] pipe0_pc_wb_w;
wire [31:0] pipe0_opc_wb_w;
wire [31:0] pipe0_ra_val_wb_w;
wire [31:0] pipe0_rb_val_wb_w;
wire [`EXCEPTION_W-1:0] pipe0_exception_wb_w;

wire [`EXCEPTION_W-1:0] issue_a_fault_w = opcode_a_fault_r[0] ? `EXCEPTION_FAULT_FETCH:
                                          opcode_a_fault_r[1] ? `EXCEPTION_PAGE_FAULT_INST: `EXCEPTION_W'b0;

biriscv_pipe_ctrl
#( 
     .SUPPORT_LOAD_BYPASS(SUPPORT_LOAD_BYPASS)
    ,.SUPPORT_BRANCH_RESOLVE_E1(SUPPORT_BRANCH_RESOLVE_E1)
    ,.SUPPORT_LSU_EXCEPTION_ENCODING(SUPPORT_LSU_EXCEPTION_ENCODING)
    ,.SUPPORT_MUL_BYPASS(SUPPORT_MUL_BYPASS)
)
u_pipe0_ctrl
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)    

    // Issue
    ,.issue_valid_i(opcode_a_issue_r)
    ,.issue_accept_i(opcode_a_accept_r)
    ,.issue_stall_i(stall_w)
    ,.kill_e1_i(1'b0)
    ,.issue_lsu_i(issue_a_lsu_w)
    ,.issue_csr_i(issue_a_csr_w)
    ,.issue_div_i(issue_a_div_w)
    ,.issue_mul_i(issue_a_mul_w)
    ,.issue_branch_i(issue_a_branch_w)
    ,.issue_rd_valid_i(issue_a_sb_alloc_w)
    ,.issue_rd_i(issue_a_rd_idx_w)
    ,.issue_exception_i(issue_a_fault_w)
    ,.issue_pc_i(opcode0_pc_o)
    ,.issue_opcode_i(opcode0_opcode_o)
    ,.issue_operand_ra_i(opcode0_ra_operand_o)
    ,.issue_operand_rb_i(opcode0_rb_operand_o)
    ,.issue_branch_taken_i(branch_d_exec0_request_i)
    ,.issue_branch_target_i(branch_d_exec0_pc_i)
    ,.take_interrupt_i(take_interrupt_i)

    // Execution stage 1: ALU result
    ,.alu_result_e1_i(writeback_exec0_value_i)
    ,.csr_result_value_e1_i(csr_result_e1_value_i)
    ,.csr_result_write_e1_i(csr_result_e1_write_i)
    ,.csr_result_wdata_e1_i(csr_result_e1_wdata_i)
    ,.csr_result_exception_e1_i(csr_result_e1_exception_i)

    // Execution stage 1
    ,.load_e1_o(pipe0_load_e1_w)
    ,.store_e1_o(pipe0_store_e1_w)
    ,.mul_e1_o(pipe0_mul_e1_w)
    ,.branch_e1_o(pipe0_branch_e1_w)
    ,.rd_e1_o(pipe0_rd_e1_w)
    ,.rd_e1_payload_o(pipe0_rd_e1_payload_w)
    ,.rd_e1_next_payload_o(pipe0_rd_e1_next_payload_w)
    ,.rd_e1_next_raw_o(pipe0_rd_e1_next_raw_w)
    ,.rd_e1_next_valid_o(pipe0_rd_e1_next_valid_w)
    ,.pc_e1_o(pipe0_pc_e1_w)
    ,.opcode_e1_o(pipe0_opcode_e1_w)
    ,.operand_ra_e1_o(pipe0_operand_ra_e1_w)
    ,.operand_rb_e1_o(pipe0_operand_rb_e1_w)

    // Execution stage 2: Other results
    ,.mem_complete_i(writeback_mem_valid_i)
    ,.mem_result_e2_i(writeback_mem_value_i)
    ,.mem_exception_e2_i(writeback_mem_exception_i)
    ,.mul_result_e2_i(writeback_mul_value_i)

    // Execution stage 2
    ,.load_e2_o(pipe0_load_e2_w)
    ,.mul_e2_o(pipe0_mul_e2_w)
    ,.rd_e2_o(pipe0_rd_e2_w)
    ,.rd_e2_payload_o(pipe0_rd_e2_payload_w)
    ,.rd_e2_next_payload_o(pipe0_rd_e2_next_payload_w)
    ,.rd_e2_next_raw_o(pipe0_rd_e2_next_raw_w)
    ,.rd_e2_next_valid_o(pipe0_rd_e2_next_valid_w)
    ,.result_e2_o(pipe0_result_e2_w)
    ,.result_e2_raw_o(pipe0_result_e2_raw_w)
    ,.result_e2_kind_next_o(pipe0_result_e2_kind_next_w)

    ,.stall_o(pipe0_stall_raw_w)
    ,.memory_wb_o(pipe0_mem_wb_w)
    ,.memory_e2_o(pipe0_mem_e2_w)
    ,.wb_fault_o(pipe0_wb_fault_w)
    ,.kill_wb_i(1'b0)
    ,.squash_e1_e2_o(pipe0_squash_e1_e2_w)
    ,.squash_e1_e2_i(pipe1_squash_e1_e2_w)
    ,.squash_wb_i(1'b0)

    // Out of pipe: Divide Result
    ,.div_complete_i(writeback_div_valid_i)
    ,.div_result_i(writeback_div_value_i)

    // Commit
    ,.valid_wb_o(pipe0_valid_wb_w)
    ,.instruction_retired_o(pipe0_retired_w)
    ,.csr_wb_o(pipe0_csr_wb_w)
    ,.rd_wb_o(pipe0_rd_wb_w)
    ,.rd_wb_payload_o(pipe0_rd_wb_payload_w)
    ,.rd_wb_next_payload_o(pipe0_rd_wb_next_payload_w)
    ,.rd_wb_next_raw_o(pipe0_rd_wb_next_raw_w)
    ,.rd_wb_next_valid_o(pipe0_rd_wb_next_valid_w)
    ,.result_wb_o(pipe0_result_wb_w)
    ,.result_wb_raw_o(pipe0_result_wb_raw_w)
    ,.memory_wb_next_o(pipe0_memory_wb_next_w)
    ,.pc_wb_o(pipe0_pc_wb_w)
    ,.opcode_wb_o(pipe0_opc_wb_w)
    ,.operand_ra_wb_o(pipe0_ra_val_wb_w)
    ,.operand_rb_wb_o(pipe0_rb_val_wb_w)
    ,.exception_wb_o(pipe0_exception_wb_w)
    ,.csr_write_wb_o(csr_writeback_write_o)
    ,.csr_waddr_wb_o(csr_writeback_waddr_o)
    ,.csr_wdata_wb_o(csr_writeback_wdata_o)   
);

assign exec0_hold_o = stall_w;
assign mul_hold_o   = stall_w;

//-------------------------------------------------------------
// Pipe1 - Status tracking
//-------------------------------------------------------------


wire        pipe1_stall_raw_w;

wire        pipe1_load_e1_w;
wire        pipe1_store_e1_w;
wire        pipe1_mul_e1_w;

wire [4:0]  pipe1_rd_e1_w;
wire [4:0] pipe1_rd_e1_payload_w;
wire [4:0] pipe1_rd_e1_next_payload_w;
wire [4:0] pipe1_rd_e1_next_raw_w;
wire pipe1_rd_e1_next_valid_w;

wire [31:0] pipe1_pc_e1_w;
wire [31:0] pipe1_opcode_e1_w;
wire [31:0] pipe1_operand_ra_e1_w;
wire [31:0] pipe1_operand_rb_e1_w;

wire        pipe1_load_e2_w;
wire        pipe1_mul_e2_w;
wire [4:0]  pipe1_rd_e2_w;
wire [4:0] pipe1_rd_e2_payload_w;
wire [4:0] pipe1_rd_e2_next_payload_w;
wire [4:0] pipe1_rd_e2_next_raw_w;
wire pipe1_rd_e2_next_valid_w;
wire [31:0] pipe1_result_e2_w;
wire [31:0] pipe1_result_e2_raw_w;
wire [2:0] pipe1_result_e2_kind_next_w;

wire        pipe1_valid_wb_w;
wire [4:0]  pipe1_rd_wb_w;
wire [4:0] pipe1_rd_wb_payload_w;
wire [4:0] pipe1_rd_wb_next_payload_w;
wire [4:0] pipe1_rd_wb_next_raw_w;
wire pipe1_rd_wb_next_valid_w;
wire [31:0] pipe1_result_wb_w;
wire [31:0] pipe1_result_wb_raw_w;
wire pipe1_memory_wb_next_w;
wire [31:0] pipe1_pc_wb_w;
wire [31:0] pipe1_opc_wb_w;
wire [31:0] pipe1_ra_val_wb_w;
wire [31:0] pipe1_rb_val_wb_w;
wire [`EXCEPTION_W-1:0] pipe1_exception_wb_w;

wire [`EXCEPTION_W-1:0] issue_b_fault_w = opcode_b_fault_r[0] ? `EXCEPTION_FAULT_FETCH:
                                          opcode_b_fault_r[1] ? `EXCEPTION_PAGE_FAULT_INST: `EXCEPTION_W'b0;

biriscv_pipe_ctrl
#( 
     .SUPPORT_E1_CANCEL(1)
    ,.SUPPORT_LOAD_BYPASS(SUPPORT_LOAD_BYPASS)
    ,.SUPPORT_BRANCH_RESOLVE_E1(SUPPORT_BRANCH_RESOLVE_E1)
    ,.SUPPORT_LSU_EXCEPTION_ENCODING(SUPPORT_LSU_EXCEPTION_ENCODING)
    ,.SUPPORT_MUL_BYPASS(SUPPORT_MUL_BYPASS)
)
u_pipe1_ctrl
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)

    // Issue
    ,.issue_valid_i(opcode_b_issue_r)
    ,.issue_accept_i(opcode_b_accept_r)
    ,.issue_stall_i(stall_w)
    ,.kill_e1_i(kill_secondary_e1_q)
    ,.issue_lsu_i(issue_b_lsu_w)
    ,.issue_csr_i(1'b0)
    ,.issue_div_i(1'b0)
    ,.issue_mul_i(issue_b_mul_w)
    ,.issue_branch_i(issue_b_branch_w)
    ,.issue_rd_valid_i(issue_b_sb_alloc_w)
    ,.issue_rd_i(issue_b_rd_idx_w)
    ,.issue_exception_i(issue_b_fault_w)
    ,.issue_pc_i(opcode1_pc_o)
    ,.issue_opcode_i(opcode1_opcode_o)
    ,.issue_operand_ra_i(opcode1_ra_operand_o)
    ,.issue_operand_rb_i(opcode1_rb_operand_o)
    ,.issue_branch_taken_i(branch_d_exec1_request_i)
    ,.issue_branch_target_i(branch_d_exec1_pc_i)
    ,.take_interrupt_i(take_interrupt_i)

    // Execution stage 1: ALU, CSR result
    ,.alu_result_e1_i(writeback_exec1_value_i)
    ,.csr_result_value_e1_i(csr_result_e1_value_i)
    ,.csr_result_write_e1_i(csr_result_e1_write_i)
    ,.csr_result_wdata_e1_i(csr_result_e1_wdata_i)
    ,.csr_result_exception_e1_i(csr_result_e1_exception_i)

    // Execution stage 1
    ,.load_e1_o(pipe1_load_e1_w)
    ,.store_e1_o(pipe1_store_e1_w)
    ,.mul_e1_o(pipe1_mul_e1_w)
    ,.branch_e1_o(pipe1_branch_e1_w)
    ,.rd_e1_o(pipe1_rd_e1_w)
    ,.rd_e1_payload_o(pipe1_rd_e1_payload_w)
    ,.rd_e1_next_payload_o(pipe1_rd_e1_next_payload_w)
    ,.rd_e1_next_raw_o(pipe1_rd_e1_next_raw_w)
    ,.rd_e1_next_valid_o(pipe1_rd_e1_next_valid_w)
    ,.pc_e1_o(pipe1_pc_e1_w)
    ,.opcode_e1_o(pipe1_opcode_e1_w)
    ,.operand_ra_e1_o(pipe1_operand_ra_e1_w)
    ,.operand_rb_e1_o(pipe1_operand_rb_e1_w)

    // Execution stage 2: Other results
    ,.mem_complete_i(writeback_mem_valid_i)
    ,.mem_result_e2_i(writeback_mem_value_i)
    ,.mem_exception_e2_i(writeback_mem_exception_i)
    ,.mul_result_e2_i(writeback_mul_value_i)

    // Execution stage 2
    ,.load_e2_o(pipe1_load_e2_w)
    ,.mul_e2_o(pipe1_mul_e2_w)
    ,.rd_e2_o(pipe1_rd_e2_w)
    ,.rd_e2_payload_o(pipe1_rd_e2_payload_w)
    ,.rd_e2_next_payload_o(pipe1_rd_e2_next_payload_w)
    ,.rd_e2_next_raw_o(pipe1_rd_e2_next_raw_w)
    ,.rd_e2_next_valid_o(pipe1_rd_e2_next_valid_w)
    ,.result_e2_o(pipe1_result_e2_w)
    ,.result_e2_raw_o(pipe1_result_e2_raw_w)
    ,.result_e2_kind_next_o(pipe1_result_e2_kind_next_w)

    ,.stall_o(pipe1_stall_raw_w)
    ,.memory_wb_o(pipe1_mem_wb_w)
    ,.memory_e2_o(pipe1_mem_e2_w)
    ,.wb_fault_o(pipe1_wb_fault_w)
    ,.kill_wb_i(pipe0_wb_fault_w)
    ,.squash_e1_e2_o(pipe1_squash_e1_e2_w)
    ,.squash_e1_e2_i(pipe0_squash_e1_e2_w)
    ,.squash_wb_i(pipe0_squash_e1_e2_w)

    // Out of pipe: Divide Result
    ,.div_complete_i(writeback_div_valid_i)
    ,.div_result_i(writeback_div_value_i)

    // Commit
    ,.valid_wb_o(pipe1_valid_wb_w)
    ,.instruction_retired_o(pipe1_retired_w)
    ,.csr_wb_o()
    ,.rd_wb_o(pipe1_rd_wb_w)
    ,.rd_wb_payload_o(pipe1_rd_wb_payload_w)
    ,.rd_wb_next_payload_o(pipe1_rd_wb_next_payload_w)
    ,.rd_wb_next_raw_o(pipe1_rd_wb_next_raw_w)
    ,.rd_wb_next_valid_o(pipe1_rd_wb_next_valid_w)
    ,.result_wb_o(pipe1_result_wb_w)
    ,.result_wb_raw_o(pipe1_result_wb_raw_w)
    ,.memory_wb_next_o(pipe1_memory_wb_next_w)
    ,.pc_wb_o(pipe1_pc_wb_w)
    ,.opcode_wb_o(pipe1_opc_wb_w)
    ,.operand_ra_wb_o(pipe1_ra_val_wb_w)
    ,.operand_rb_wb_o(pipe1_rb_val_wb_w)
    ,.exception_wb_o(pipe1_exception_wb_w)
    ,.csr_write_wb_o()
    ,.csr_waddr_wb_o()
    ,.csr_wdata_wb_o()
);

assign exec1_hold_o = stall_w;

assign csr_writeback_exception_o      = pipe0_exception_wb_w | pipe1_exception_wb_w;
assign csr_writeback_exception_pc_o   = (|pipe0_exception_wb_w) ? pipe0_pc_wb_w     : pipe1_pc_wb_w;
assign csr_writeback_exception_addr_o = (|pipe0_exception_wb_w) ? pipe0_result_wb_w : pipe1_result_wb_w;

//-------------------------------------------------------------
// Branch predictor info
//-------------------------------------------------------------
// This info is used to learn future prediction, and to correct 
// BTB, BHT, GShare, RAS indexes on mispredictions.
// E1 owner is retained while stalled; advisory training must not repeat.
wire branch_train_advance_w=!stall_w && !squash_w && !branch_csr_request_i;
assign branch_info_request_o = SUPPORT_BRANCH_RESOLVE_E1 ? branch_mispredict_e1_w : mispredicted_r;
assign branch_info_is_taken_o = (!SUPPORT_BRANCH_RESOLVE_E1 || branch_train_advance_w) && ((pipe1_branch_e1_w & branch_exec1_is_taken_i)     | (pipe0_branch_e1_w & branch_exec0_is_taken_i));
assign branch_info_is_not_taken_o = (!SUPPORT_BRANCH_RESOLVE_E1 || branch_train_advance_w) && ((pipe1_branch_e1_w & branch_exec1_is_not_taken_i) | (pipe0_branch_e1_w & branch_exec0_is_not_taken_i));
assign branch_info_is_call_o = (!SUPPORT_BRANCH_RESOLVE_E1 || branch_train_advance_w) && ((pipe1_branch_e1_w & branch_exec1_is_call_i)      | (pipe0_branch_e1_w & branch_exec0_is_call_i));
assign branch_info_is_ret_o = (!SUPPORT_BRANCH_RESOLVE_E1 || branch_train_advance_w) && ((pipe1_branch_e1_w & branch_exec1_is_ret_i)       | (pipe0_branch_e1_w & branch_exec0_is_ret_i));
assign branch_info_is_jmp_o = (!SUPPORT_BRANCH_RESOLVE_E1 || branch_train_advance_w) && ((pipe1_branch_e1_w & branch_exec1_is_jmp_i)       | (pipe0_branch_e1_w & branch_exec0_is_jmp_i));
assign branch_info_source_o       = (pipe1_branch_e1_w & branch_exec1_request_i)      ? branch_exec1_source_i : branch_exec0_source_i;
assign branch_info_pc_o           = (pipe1_branch_e1_w & branch_exec1_request_i)      ? branch_exec1_pc_i     : branch_exec0_pc_i;

//-------------------------------------------------------------
// Blocking events (division, CSR unit access)
//-------------------------------------------------------------
reg div_pending_q;
reg csr_pending_q;

// Division operations take 2 - 34 cycles and stall
// the pipeline (complete out-of-pipe) until completed.
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    div_pending_q <= 1'b0;
else if (pipe0_squash_e1_e2_w || pipe1_squash_e1_e2_w)
    div_pending_q <= 1'b0;
else if (div_opcode_valid_o && issue_a_div_w)
    div_pending_q <= 1'b1;
else if (writeback_div_valid_i)
    div_pending_q <= 1'b0;

// CSR operations are infrequent - avoid any complications of pipelining them.
// These only take a 2-3 cycles anyway and may result in a pipe flush (e.g. ecall, ebreak..).
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    csr_pending_q <= 1'b0;
else if (pipe0_squash_e1_e2_w || pipe1_squash_e1_e2_w)
    csr_pending_q <= 1'b0;
else if (csr_opcode_valid_o && issue_a_csr_w)
    csr_pending_q <= 1'b1;
else if (pipe0_csr_wb_w)
    csr_pending_q <= 1'b0;

assign squash_w = pipe0_squash_e1_e2_w || pipe1_squash_e1_e2_w;

//-------------------------------------------------------------
// Issue / scheduling logic
//-------------------------------------------------------------
reg [31:0] scoreboard_r;
reg        pipe1_mux_lsu_r;
reg        pipe1_mux_mul_r;

// Check instructions can be issued in the second execution unit
wire pipe1_ok_w      = issue_b_exec_w | issue_b_branch_w | issue_b_lsu_w | issue_b_mul_w;

// RV32IM operand-use contract. Immediate fields are not register sources;
// branch/store immediate bits are not a destination. CSR immediate encodings
// use zimm rather than rs1. WAW protection remains for real destinations.
function uses_ra(input [31:0] op);
begin
    case(op[6:0])
    7'h03,7'h13,7'h23,7'h33,7'h63,7'h67:uses_ra=1'b1;
    7'h73:uses_ra=(op[14:12]!=0 && !op[14]);
    default:uses_ra=1'b0;
    endcase
end endfunction
function uses_rb(input [31:0] op);
begin uses_rb=(op[6:0]==7'h23 || op[6:0]==7'h33 || op[6:0]==7'h63);end
endfunction
function register_conflict(input [4:0] producer,ra,rb,rd,input use_ra,use_rb,use_rd);
begin
    register_conflict=(producer!=0) &&
        ((use_ra && producer==ra)||(use_rb && producer==rb)||(use_rd && producer==rd));
end endfunction
// Source-use follows the selected physical FIFO head at the existing
// capture edge. No late opcode/reload mux precedes the hazard decision.
// Payload is retained across flush, exactly as the physical head opcode;
// queue valid and the original issue/kill controls suppress invalid work.
reg [3:0] head_source_use_selected_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)head_source_use_selected_q<=4'b0;
else if(head_reload_i)
 head_source_use_selected_q<=
   {uses_rb(head_opcode_next_i[63:32]),uses_ra(head_opcode_next_i[63:32]),
    uses_rb(head_opcode_next_i[31:0]),uses_ra(head_opcode_next_i[31:0])};
wire a_ra_used_w=SUPPORT_CAPTURED_RF ? (payload_slot0_w ? head_source_use_selected_q[0] : head_source_use_selected_q[2]) : uses_ra(opcode_a_r);
wire a_rb_used_w=SUPPORT_CAPTURED_RF ? (payload_slot0_w ? head_source_use_selected_q[1] : head_source_use_selected_q[3]) : uses_rb(opcode_a_r);
wire b_ra_used_w=SUPPORT_CAPTURED_RF ? head_source_use_selected_q[2] : uses_ra(opcode_b_r);
wire b_rb_used_w=SUPPORT_CAPTURED_RF ? head_source_use_selected_q[3] : uses_rb(opcode_b_r);
wire p0_e1_pending_w=pipe0_load_e1_w || pipe0_mul_e1_w;
wire p1_e1_pending_w=pipe1_load_e1_w || pipe1_mul_e1_w;
wire p0_e2_pending_w=(!SUPPORT_LOAD_BYPASS && pipe0_load_e2_w)||(!SUPPORT_MUL_BYPASS && pipe0_mul_e2_w);
wire p1_e2_pending_w=(!SUPPORT_LOAD_BYPASS && pipe1_load_e2_w)||(!SUPPORT_MUL_BYPASS && pipe1_mul_e2_w);
// S242 E2 hazard payload boundary: issue is already blocked by stall_w.
// In every permitted issue cycle, both pipe stall_o and issue_stall_i are zero,
// so rd_e2_payload equals architectural rd_e2. Compare before late ACK/stall.
// While stalled this advisory conflict may differ; issue/accept remain zero.
wire a_hazard_w=
    (p0_e1_pending_w && register_conflict(pipe0_rd_e1_w,issue_a_ra_idx_w,issue_a_rb_idx_w,issue_a_rd_idx_w,a_ra_used_w,a_rb_used_w,issue_a_sb_alloc_w))||
    (p1_e1_pending_w && register_conflict(pipe1_rd_e1_w,issue_a_ra_idx_w,issue_a_rb_idx_w,issue_a_rd_idx_w,a_ra_used_w,a_rb_used_w,issue_a_sb_alloc_w))||
    (p0_e2_pending_w && register_conflict(pipe0_rd_e2_payload_w,issue_a_ra_idx_w,issue_a_rb_idx_w,issue_a_rd_idx_w,a_ra_used_w,a_rb_used_w,issue_a_sb_alloc_w))||
    (p1_e2_pending_w && register_conflict(pipe1_rd_e2_payload_w,issue_a_ra_idx_w,issue_a_rb_idx_w,issue_a_rd_idx_w,a_ra_used_w,a_rb_used_w,issue_a_sb_alloc_w));
wire b_hazard_w=
    (p0_e1_pending_w && register_conflict(pipe0_rd_e1_w,issue_b_ra_idx_w,issue_b_rb_idx_w,issue_b_rd_idx_w,b_ra_used_w,b_rb_used_w,issue_b_sb_alloc_w))||
    (p1_e1_pending_w && register_conflict(pipe1_rd_e1_w,issue_b_ra_idx_w,issue_b_rb_idx_w,issue_b_rd_idx_w,b_ra_used_w,b_rb_used_w,issue_b_sb_alloc_w))||
    (p0_e2_pending_w && register_conflict(pipe0_rd_e2_payload_w,issue_b_ra_idx_w,issue_b_rb_idx_w,issue_b_rd_idx_w,b_ra_used_w,b_rb_used_w,issue_b_sb_alloc_w))||
    (p1_e2_pending_w && register_conflict(pipe1_rd_e2_payload_w,issue_b_ra_idx_w,issue_b_rb_idx_w,issue_b_rd_idx_w,b_ra_used_w,b_rb_used_w,issue_b_sb_alloc_w))||
    (issue_a_sb_alloc_w && register_conflict(issue_a_rd_idx_w,issue_b_ra_idx_w,issue_b_rb_idx_w,issue_b_rd_idx_w,b_ra_used_w,b_rb_used_w,issue_b_sb_alloc_w));
wire memory_e1_w = pipe0_load_e1_w || pipe0_store_e1_w || pipe1_load_e1_w || pipe1_store_e1_w;
// MUL uses the ordinary held pipeline. Only DIV/CSR must drain older memory
// across E2/WB; preserve the original E1 restriction for all special units.
wire special_after_memory_w =
    (memory_e1_w && (issue_a_mul_w || issue_a_div_w || issue_a_csr_w)) ||
    ((pipe0_mem_e2_w || pipe1_mem_e2_w || pipe0_mem_wb_w || pipe1_mem_wb_w) && (issue_a_div_w || issue_a_csr_w));

// Is this combination of instructions possible to execute concurrently.
// This excludes result dependencies which may also block secondary execution.
// Conditional secondary ALU/LSU/MUL is admitted before direction resolves.
// A taken primary cancels that E1 instruction before E2 or an LSU request.
// Secondary branches remain excluded from this particular pair class.
assign spec_cond_pair_w= issue_a_branch_w && opcode_a_r[6:0]==7'h63 &&
                        !issue_b_branch_w && (issue_b_exec_w || issue_b_lsu_w || issue_b_mul_w);
always @(posedge clk_i or posedge rst_i)
if(rst_i)legacy_kill_secondary_e1_q<=0;
else if(!stall_w)legacy_kill_secondary_e1_q <= spec_cond_pair_w && opcode_a_issue_r && opcode_a_accept_r &&
    opcode_b_issue_r && opcode_b_accept_r && !take_interrupt_i && branch_d_exec0_taken_raw_i;
assign lsu_opcode_cancel_o = !SUPPORT_BRANCH_RESOLVE_E1 && spec_cond_pair_w && opcode_b_issue_r && opcode_b_accept_r &&
    issue_b_lsu_w && !take_interrupt_i && branch_d_exec0_taken_raw_i;
wire dual_issue_ok_w =   enable_dual_issue_w &&  // Second pipe switched on
                         pipe1_ok_w &&           // Instruction 2 is possible on second exec unit
                        (spec_cond_pair_w ||
                         ((issue_a_exec_w | issue_a_lsu_w | issue_a_mul_w) && issue_b_exec_w)   ||
                         ((issue_a_exec_w | issue_a_lsu_w | issue_a_mul_w) && issue_b_branch_w) ||
                         ((issue_a_exec_w | issue_a_mul_w) && issue_b_lsu_w)                    ||
                         ((issue_a_exec_w | issue_a_lsu_w) && issue_b_mul_w)
                         ) && ~take_interrupt_i;

always @ *
begin
    opcode_a_issue_r     = 1'b0;
    opcode_b_issue_r     = 1'b0;
    opcode_a_accept_r    = 1'b0;
    opcode_b_accept_r    = 1'b0;
    scoreboard_r         = 32'b0;
    pipe1_mux_lsu_r      = 1'b0;
    pipe1_mux_mul_r      = 1'b0;

    // Execution units with >= 2 cycle latency
    if (SUPPORT_LOAD_BYPASS == 0)
    begin
        if (pipe0_load_e2_w)
            scoreboard_r[pipe0_rd_e2_w] = 1'b1;
        if (pipe1_load_e2_w)
            scoreboard_r[pipe1_rd_e2_w] = 1'b1;
    end
    if (SUPPORT_MUL_BYPASS == 0)
    begin
        if (pipe0_mul_e2_w)
            scoreboard_r[pipe0_rd_e2_w] = 1'b1;
        if (pipe1_mul_e2_w)
            scoreboard_r[pipe1_rd_e2_w] = 1'b1;
    end

    // Execution units with >= 1 cycle latency (loads / multiply)
    if (pipe0_load_e1_w || pipe0_mul_e1_w)
        scoreboard_r[pipe0_rd_e1_w] = 1'b1;
    if (pipe1_load_e1_w || pipe1_mul_e1_w)
        scoreboard_r[pipe1_rd_e1_w] = 1'b1;

    // Do not start multiply, division or CSR operation in the cycle after a load (leaving only ALU operations and branches)
    if ((pipe0_load_e1_w || pipe0_store_e1_w || pipe1_load_e1_w || pipe1_store_e1_w ) && (issue_a_mul_w || issue_a_div_w || issue_a_csr_w))
        scoreboard_r = 32'hFFFFFFFF;

    // Stall - no issues...
    if (lsu_stall_i || stall_w || div_pending_q || csr_pending_q)
        ;
    // Primary slot (lsu, branch, alu, mul, div, csr)
    else if (opcode_a_valid_r &&
        !(a_hazard_w || special_after_memory_w))
    begin
        opcode_a_issue_r  = 1'b1;
        opcode_a_accept_r = 1'b1;

        if (opcode_a_accept_r && issue_a_sb_alloc_w && (|issue_a_rd_idx_w))
            scoreboard_r[issue_a_rd_idx_w] = 1'b1;
    end

    // Stall - no issues...
    if (lsu_stall_i || stall_w || div_pending_q || csr_pending_q)
        ;
    // Secondary Slot (lsu, branch, alu, mul)
    else if (dual_issue_ok_w && opcode_b_valid_r && opcode_a_accept_r &&
        // Legacy decode-stage branch already knows its taken direction.
        // Do not allocate a canceled E1 destination that can contaminate
        // captured forwarding metadata for the redirected target head.
        !(!SUPPORT_BRANCH_RESOLVE_E1 && spec_cond_pair_w && branch_d_exec0_taken_raw_i) &&
        !(b_hazard_w || special_after_memory_w))
    begin
        opcode_b_issue_r  = 1'b1;
        opcode_b_accept_r = 1'b1;
        pipe1_mux_lsu_r   = issue_b_lsu_w;
        pipe1_mux_mul_r   = issue_b_mul_w;

        if (opcode_b_accept_r && issue_b_sb_alloc_w && (|issue_b_rd_idx_w))
            scoreboard_r[issue_b_rd_idx_w] = 1'b1;
    end    
end

// A primary memory or SYSTEM opcode owns the LSU payload; otherwise a
// real memory operation can only originate in the secondary slot. Valid is
// restricted to actual accepted memory/SYSTEM instructions, so a speculative
// secondary memory opcode can never cause a transaction by itself.
// Capture raw memory/SYSTEM class on the same head edge as opcode/RF.
wire [1:0] head_lsu_class_q;
reg [1:0] head_lsu_incoming_q,head_lsu_held_q;
assign head_lsu_class_q=head_reload_q ? head_lsu_incoming_q : head_lsu_held_q;
function raw_lsu_class(input [31:0] opc);
begin raw_lsu_class=opc[6:0]==7'h03 || opc[6:0]==7'h23 || opc[6:0]==7'h73;end
endfunction
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin head_lsu_incoming_q<=0;head_lsu_held_q<=0;end
else begin
 head_lsu_incoming_q<={raw_lsu_class(head_opcode_next_i[63:32]),raw_lsu_class(head_opcode_next_i[31:0])};
 head_lsu_held_q<=head_lsu_class_q;
end
wire lsu_primary_class_w=SUPPORT_CAPTURED_RF ?
 (payload_slot0_w ? head_lsu_class_q[0] : head_lsu_class_q[1]) : raw_lsu_class(opcode_a_r);
wire lsu_payload_slot1_w = !lsu_primary_class_w;
assign lsu_opcode_valid_o = ((opcode_a_issue_r && lsu_primary_class_w) ||
                            (opcode_b_issue_r && issue_b_lsu_w)) & ~take_interrupt_i;
assign exec0_opcode_valid_o = opcode_a_issue_r;
assign exec0_alu_ctrl_o=payload_slot0_w ? fetch0_alu_ctrl_i : fetch1_alu_ctrl_i;
assign exec1_alu_ctrl_o=fetch1_alu_ctrl_i;
assign mul_opcode_valid_o   = enable_muldiv_w & (pipe1_mux_mul_r ? opcode_b_issue_r : opcode_a_issue_r);
assign div_opcode_valid_o   = enable_muldiv_w & (opcode_a_issue_r);
assign interrupt_inhibit_o  = csr_pending_q || (slot0_valid_r ? fetch0_instr_csr_i : fetch1_instr_csr_i);

assign exec1_opcode_valid_o = opcode_b_issue_r;

assign dual_issue_w         = opcode_b_issue_r & opcode_b_accept_r & ~take_interrupt_i;
assign single_issue_w       = (opcode_a_issue_r & opcode_a_accept_r) & ~dual_issue_w & ~take_interrupt_i;

assign fetch0_accept_o      = ((slot0_valid_r & opcode_a_accept_r) | slot1_valid_r) & ~take_interrupt_i;
assign fetch1_accept_o      = ((slot1_valid_r & opcode_a_accept_r) | (opcode_b_accept_r)) & ~take_interrupt_i;

assign stall_w              = pipe0_stall_raw_w | pipe1_stall_raw_w;
assign lsu_completion_hold_o = !((pipe0_mem_wb_w || pipe1_mem_wb_w) && !stall_w);

//-------------------------------------------------------------
// Register File
//------------------------------------------------------------- 
wire [4:0] read0_ra_idx_w=fetch0_instr_i[19:15];
wire [4:0] read0_rb_idx_w=fetch0_instr_i[24:20];
wire [31:0] issue_a_ra_value_w;
wire [31:0] issue_a_rb_value_w;
wire [31:0] issue_b_ra_value_w;
wire [31:0] issue_b_rb_value_w;
wire [31:0] head_base_ra0_w,head_base_rb0_w,head_base_ra1_w,head_base_rb1_w;
// Retain both alternatives across the original head-load edge. Late pop/
// head_reload controls one registered selector, not128 operand-data muxes.
wire [31:0] head_ra0_q,head_rb0_q,head_ra1_q,head_rb1_q;
reg [31:0] head_next_ra0_q,head_next_rb0_q,head_next_ra1_q,head_next_rb1_q;
reg [31:0] head_held_ra0_q,head_held_rb0_q,head_held_ra1_q,head_held_rb1_q;


// Current WB is written into RF at this same edge. Include it explicitly
// when capturing a new head, and keep stalled/partially consumed heads fresh.
// The architectural register file gives port0 priority on same-address WB.
function [31:0] head_refresh;
 input [4:0] idx;
 input [31:0] base;
 begin
  if(idx==0)head_refresh=0;
  else if(pipe0_rd_wb_payload_w==idx)head_refresh=pipe0_result_wb_w;
  else if(pipe1_rd_wb_payload_w==idx)head_refresh=pipe1_result_wb_w;
  else head_refresh=base;
 end
endfunction
always @(posedge clk_i or posedge rst_i)
 if(rst_i)begin
  head_reload_q<=0;
  head_next_ra0_q<=0;
  head_next_rb0_q<=0;
  head_next_ra1_q<=0;
  head_next_rb1_q<=0;
  head_held_ra0_q<=0;
  head_held_rb0_q<=0;
  head_held_ra1_q<=0;
  head_held_rb1_q<=0;
 end else begin
  head_reload_q<=head_reload_i;
  head_next_ra0_q<=head_refresh(head_opcode_next_i[19:15],head_base_ra0_w);
  head_held_ra0_q<=head_refresh(read0_ra_idx_w,head_ra0_q);
  head_next_rb0_q<=head_refresh(head_opcode_next_i[24:20],head_base_rb0_w);
  head_held_rb0_q<=head_refresh(read0_rb_idx_w,head_rb0_q);
  head_next_ra1_q<=head_refresh(head_opcode_next_i[51:47],head_base_ra1_w);
  head_held_ra1_q<=head_refresh(issue_b_ra_idx_w,head_ra1_q);
  head_next_rb1_q<=head_refresh(head_opcode_next_i[56:52],head_base_rb1_w);
  head_held_rb1_q<=head_refresh(issue_b_rb_idx_w,head_rb1_q);
 end
assign head_ra0_q=head_reload_q ? head_next_ra0_q : head_held_ra0_q;
assign head_rb0_q=head_reload_q ? head_next_rb0_q : head_held_rb0_q;
assign head_ra1_q=head_reload_q ? head_next_ra1_q : head_held_ra1_q;
assign head_rb1_q=head_reload_q ? head_next_rb1_q : head_held_rb1_q;
assign issue_a_ra_value_w=SUPPORT_CAPTURED_RF ? head_ra0_q : head_base_ra0_w;
assign issue_a_rb_value_w=SUPPORT_CAPTURED_RF ? head_rb0_q : head_base_rb0_w;
assign issue_b_ra_value_w=SUPPORT_CAPTURED_RF ? head_ra1_q : head_base_ra1_w;
assign issue_b_rb_value_w=SUPPORT_CAPTURED_RF ? head_rb1_q : head_base_rb1_w;


// Register file: 2W4R
biriscv_regfile
#(
     .SUPPORT_REGFILE_XILINX(SUPPORT_REGFILE_XILINX)
    ,.SUPPORT_DUAL_ISSUE(SUPPORT_DUAL_ISSUE)
)
u_regfile
(
    .clk_i(clk_i),
    .rst_i(rst_i),

    // Write ports
    .rd0_i(pipe0_rd_wb_w),
    .rd0_value_i(pipe0_result_wb_w),
    .rd1_i(pipe1_rd_wb_w),
    .rd1_value_i(pipe1_result_wb_w),

    // Read ports
    .ra0_i(SUPPORT_CAPTURED_RF ? head_opcode_next_i[19:15] : read0_ra_idx_w),
    .rb0_i(SUPPORT_CAPTURED_RF ? head_opcode_next_i[24:20] : read0_rb_idx_w),
    .ra0_value_o(head_base_ra0_w),
    .rb0_value_o(head_base_rb0_w),

    .ra1_i(SUPPORT_CAPTURED_RF ? head_opcode_next_i[51:47] : issue_b_ra_idx_w),
    .rb1_i(SUPPORT_CAPTURED_RF ? head_opcode_next_i[56:52] : issue_b_rb_idx_w),
    .ra1_value_o(head_base_ra1_w),
    .rb1_value_o(head_base_rb1_w)    
);

//-------------------------------------------------------------
// Issue Slot 0
//------------------------------------------------------------- 
assign opcode0_opcode_o = opcode_a_r;
assign opcode0_pc_o     = opcode_a_pc_r;
assign opcode0_rd_idx_o = issue_a_rd_idx_w;
assign opcode0_ra_idx_o = issue_a_ra_idx_w;
assign opcode0_rb_idx_o = issue_a_rb_idx_w;
assign opcode0_invalid_o= 1'b0; 

// BEGIN_CM4_REGISTERED_FORWARD_MATCH
function [5:0] forward_next_matches;
 input [4:0] idx;
 begin
  forward_next_matches={((pipe1_rd_e1_next_valid_w && (pipe1_rd_e1_next_raw_w==idx)) || (!pipe1_rd_e1_next_valid_w && idx==0)),((pipe0_rd_e1_next_valid_w && (pipe0_rd_e1_next_raw_w==idx)) || (!pipe0_rd_e1_next_valid_w && idx==0)),
   ((pipe1_rd_e2_next_valid_w && (pipe1_rd_e2_next_raw_w==idx)) || (!pipe1_rd_e2_next_valid_w && idx==0)),((pipe0_rd_e2_next_valid_w && (pipe0_rd_e2_next_raw_w==idx)) || (!pipe0_rd_e2_next_valid_w && idx==0)),
   ((pipe1_rd_wb_next_valid_w && (pipe1_rd_wb_next_raw_w==idx)) || (!pipe1_rd_wb_next_valid_w && idx==0)),((pipe0_rd_wb_next_valid_w && (pipe0_rd_wb_next_raw_w==idx)) || (!pipe0_rd_wb_next_valid_w && idx==0))};
 end
endfunction
// Resolve bypass priority and x0 before the existing forwarding edge.
// Both incoming and held heads still use the original reload selector.
function [6:0] forward_next_stage_select;
 input [4:0] idx;
 reg [5:0] hit;
 begin
  hit=forward_next_matches(idx);
  forward_next_stage_select[5]=hit[5];
  forward_next_stage_select[4]=hit[4] && !hit[5];
  forward_next_stage_select[3]=hit[3] && !(|hit[5:4]);
  forward_next_stage_select[2]=hit[2] && !(|hit[5:3]);
  forward_next_stage_select[1]=hit[1] && !(|hit[5:2]);
  forward_next_stage_select[0]=hit[0] && !(|hit[5:1]);
  forward_next_stage_select[6]=!(|hit);
  if(idx==0)forward_next_stage_select=7'b0;
 end
endfunction
// Nine final sources: WB0, WB1, rawE20, rawE21, MEM, MUL, E10, E11, RF.
// All type qualification is BEFORE the same original forwarding edge.
function [8:0] forward_next_select;
 input [4:0] idx;
 input mem0_next,mem1_next;
 reg [6:0] stage_sel;
 begin
  stage_sel=forward_next_stage_select(idx);
  forward_next_select={stage_sel[6],stage_sel[5],stage_sel[4],
   (stage_sel[2]&pipe0_result_e2_kind_next_w[2])|(stage_sel[3]&pipe1_result_e2_kind_next_w[2]),
   (stage_sel[2]&pipe0_result_e2_kind_next_w[1])|(stage_sel[3]&pipe1_result_e2_kind_next_w[1]),
   stage_sel[3]&pipe1_result_e2_kind_next_w[0],stage_sel[2]&pipe0_result_e2_kind_next_w[0],stage_sel[1:0]};
  // The oldest WB and newer E2 choices are mutually exclusive already.
  // Share the existing MEM lane; there is no extra wide source mux.
  forward_next_select[4]=forward_next_select[4] ||
      (stage_sel[0] && mem0_next) || (stage_sel[1] && mem1_next);
  forward_next_select[0]=stage_sel[0] && !mem0_next;
  forward_next_select[1]=stage_sel[1] && !mem1_next;
 end
endfunction

function [31:0] forward_selected;
 input [31:0] rf,w0,w1,e20raw,e21raw,e10,e11;
 input [8:0] select;
 input [31:0] mem_value,mul_value;
 begin
  (* parallel_case *) case(1'b1)
   select[0]:forward_selected=w0;
   select[1]:forward_selected=w1;
   select[2]:forward_selected=e20raw;
   select[3]:forward_selected=e21raw;
   select[4]:forward_selected=mem_value;
   select[5]:forward_selected=mul_value;
   select[6]:forward_selected=e10;
   select[7]:forward_selected=e11;
   select[8]:forward_selected=rf;
   default:forward_selected=32'b0;
  endcase
 end
endfunction

// Capture the selected metadata at the original edge. The physical
// RF data banks continue using the corresponding registered reload bit.
reg [8:0] forward_head_a_ra_selected_q;
wire [8:0] forward_head_a_ra_select_w=forward_head_a_ra_selected_q;
always @(posedge clk_i or posedge rst_i)
 if(rst_i)forward_head_a_ra_selected_q<=9'b0;
 else forward_head_a_ra_selected_q<=head_reload_i
       ? forward_next_select(head_opcode_next_i[19:15],pipe0_memory_wb_next_w,pipe1_memory_wb_next_w)
       : forward_next_select(read0_ra_idx_w,pipe0_memory_wb_next_w,pipe1_memory_wb_next_w);
// Capture the selected metadata at the original edge. The physical
// RF data banks continue using the corresponding registered reload bit.
reg [8:0] forward_head_a_rb_selected_q;
wire [8:0] forward_head_a_rb_select_w=forward_head_a_rb_selected_q;
always @(posedge clk_i or posedge rst_i)
 if(rst_i)forward_head_a_rb_selected_q<=9'b0;
 else forward_head_a_rb_selected_q<=head_reload_i
       ? forward_next_select(head_opcode_next_i[24:20],pipe0_memory_wb_next_w,pipe1_memory_wb_next_w)
       : forward_next_select(read0_rb_idx_w,pipe0_memory_wb_next_w,pipe1_memory_wb_next_w);
// Capture the selected metadata at the original edge. The physical
// RF data banks continue using the corresponding registered reload bit.
reg [8:0] forward_head_b_ra_selected_q;
wire [8:0] forward_head_b_ra_select_w=forward_head_b_ra_selected_q;
always @(posedge clk_i or posedge rst_i)
 if(rst_i)forward_head_b_ra_selected_q<=9'b0;
 else forward_head_b_ra_selected_q<=head_reload_i
       ? forward_next_select(head_opcode_next_i[51:47],pipe0_memory_wb_next_w,pipe1_memory_wb_next_w)
       : forward_next_select(issue_b_ra_idx_w,pipe0_memory_wb_next_w,pipe1_memory_wb_next_w);
// Capture the selected metadata at the original edge. The physical
// RF data banks continue using the corresponding registered reload bit.
reg [8:0] forward_head_b_rb_selected_q;
wire [8:0] forward_head_b_rb_select_w=forward_head_b_rb_selected_q;
always @(posedge clk_i or posedge rst_i)
 if(rst_i)forward_head_b_rb_selected_q<=9'b0;
 else forward_head_b_rb_selected_q<=head_reload_i
       ? forward_next_select(head_opcode_next_i[56:52],pipe0_memory_wb_next_w,pipe1_memory_wb_next_w)
       : forward_next_select(issue_b_rb_idx_w,pipe0_memory_wb_next_w,pipe1_memory_wb_next_w);

reg [31:0] issue_b_ra_value_r;
reg [31:0] issue_b_rb_value_r;
reg [31:0] issue_a_ra_value_r;
reg [31:0] issue_a_rb_value_r;

always @ * begin
    issue_a_ra_value_r = SUPPORT_CAPTURED_RF ? forward_selected(issue_a_ra_value_w,pipe0_result_wb_raw_w,pipe1_result_wb_raw_w,pipe0_result_e2_raw_w,pipe1_result_e2_raw_w,writeback_exec0_value_i,writeback_exec1_value_i,forward_head_a_ra_select_w,writeback_mem_value_i,writeback_mul_value_i) : forward_parallel(issue_a_ra_value_w,pipe0_result_wb_w,pipe1_result_wb_w,pipe0_result_e2_w,pipe1_result_e2_w,writeback_exec0_value_i,writeback_exec1_value_i,{(pipe1_rd_e1_payload_w == read0_ra_idx_w),(pipe0_rd_e1_w == read0_ra_idx_w),(pipe1_rd_e2_payload_w == read0_ra_idx_w),(pipe0_rd_e2_payload_w == read0_ra_idx_w),(pipe1_rd_wb_payload_w == read0_ra_idx_w),(pipe0_rd_wb_payload_w == read0_ra_idx_w)},read0_ra_idx_w==0);
    issue_a_rb_value_r = SUPPORT_CAPTURED_RF ? forward_selected(issue_a_rb_value_w,pipe0_result_wb_raw_w,pipe1_result_wb_raw_w,pipe0_result_e2_raw_w,pipe1_result_e2_raw_w,writeback_exec0_value_i,writeback_exec1_value_i,forward_head_a_rb_select_w,writeback_mem_value_i,writeback_mul_value_i) : forward_parallel(issue_a_rb_value_w,pipe0_result_wb_w,pipe1_result_wb_w,pipe0_result_e2_w,pipe1_result_e2_w,writeback_exec0_value_i,writeback_exec1_value_i,{(pipe1_rd_e1_payload_w == read0_rb_idx_w),(pipe0_rd_e1_w == read0_rb_idx_w),(pipe1_rd_e2_payload_w == read0_rb_idx_w),(pipe0_rd_e2_payload_w == read0_rb_idx_w),(pipe1_rd_wb_payload_w == read0_rb_idx_w),(pipe0_rd_wb_payload_w == read0_rb_idx_w)},read0_rb_idx_w==0);
end

assign opcode0_ra_operand_o = payload_slot0_w ? issue_a_ra_value_r : issue_b_ra_value_r;
assign opcode0_rb_operand_o = payload_slot0_w ? issue_a_rb_value_r : issue_b_rb_value_r;

//-------------------------------------------------------------
// Issue Slot 1
//------------------------------------------------------------- 
assign opcode1_opcode_o = opcode_b_r;
assign opcode1_pc_o     = opcode_b_pc_r;
assign opcode1_rd_idx_o = issue_b_rd_idx_w;
assign opcode1_ra_idx_o = issue_b_ra_idx_w;
assign opcode1_rb_idx_o = issue_b_rb_idx_w;
assign opcode1_invalid_o= 1'b0;




always @ * begin
    issue_b_ra_value_r = SUPPORT_CAPTURED_RF ? forward_selected(issue_b_ra_value_w,pipe0_result_wb_raw_w,pipe1_result_wb_raw_w,pipe0_result_e2_raw_w,pipe1_result_e2_raw_w,writeback_exec0_value_i,writeback_exec1_value_i,forward_head_b_ra_select_w,writeback_mem_value_i,writeback_mul_value_i) : forward_parallel(issue_b_ra_value_w,pipe0_result_wb_w,pipe1_result_wb_w,pipe0_result_e2_w,pipe1_result_e2_w,writeback_exec0_value_i,writeback_exec1_value_i,{(pipe1_rd_e1_payload_w == issue_b_ra_idx_w),(pipe0_rd_e1_w == issue_b_ra_idx_w),(pipe1_rd_e2_payload_w == issue_b_ra_idx_w),(pipe0_rd_e2_payload_w == issue_b_ra_idx_w),(pipe1_rd_wb_payload_w == issue_b_ra_idx_w),(pipe0_rd_wb_payload_w == issue_b_ra_idx_w)},issue_b_ra_idx_w==0);
    issue_b_rb_value_r = SUPPORT_CAPTURED_RF ? forward_selected(issue_b_rb_value_w,pipe0_result_wb_raw_w,pipe1_result_wb_raw_w,pipe0_result_e2_raw_w,pipe1_result_e2_raw_w,writeback_exec0_value_i,writeback_exec1_value_i,forward_head_b_rb_select_w,writeback_mem_value_i,writeback_mul_value_i) : forward_parallel(issue_b_rb_value_w,pipe0_result_wb_w,pipe1_result_wb_w,pipe0_result_e2_w,pipe1_result_e2_w,writeback_exec0_value_i,writeback_exec1_value_i,{(pipe1_rd_e1_payload_w == issue_b_rb_idx_w),(pipe0_rd_e1_w == issue_b_rb_idx_w),(pipe1_rd_e2_payload_w == issue_b_rb_idx_w),(pipe0_rd_e2_payload_w == issue_b_rb_idx_w),(pipe1_rd_wb_payload_w == issue_b_rb_idx_w),(pipe0_rd_wb_payload_w == issue_b_rb_idx_w)},issue_b_rb_idx_w==0);
end

assign opcode1_ra_operand_o = issue_b_ra_value_r;
assign opcode1_rb_operand_o = issue_b_rb_value_r;

//-------------------------------------------------------------
// Load store unit
//-------------------------------------------------------------
assign lsu_opcode_opcode_o      = lsu_payload_slot1_w ? opcode1_opcode_o     : opcode0_opcode_o;
assign lsu_opcode_pc_o          = lsu_payload_slot1_w ? opcode1_pc_o         : opcode0_pc_o;
assign lsu_opcode_rd_idx_o      = lsu_payload_slot1_w ? opcode1_rd_idx_o     : opcode0_rd_idx_o;
assign lsu_opcode_ra_idx_o      = lsu_payload_slot1_w ? opcode1_ra_idx_o     : opcode0_ra_idx_o;
assign lsu_opcode_rb_idx_o      = lsu_payload_slot1_w ? opcode1_rb_idx_o     : opcode0_rb_idx_o;
assign lsu_opcode_ra_operand_o  = lsu_payload_slot1_w ? opcode1_ra_operand_o : opcode0_ra_operand_o;
assign lsu_opcode_rb_operand_o  = lsu_payload_slot1_w ? opcode1_rb_operand_o : opcode0_rb_operand_o;
assign lsu_opcode_invalid_o     = 1'b0;

//-------------------------------------------------------------
// Multiply
//-------------------------------------------------------------
// Valid MUL can originate in either slot, but its data selection need not
// depend on late acceptance, interrupt or squash. A primary MUL always owns
// the multiplier; otherwise any valid MUL must come from the secondary slot.
// MUL class and signed extension belong to the captured physical head word.
function [3:0] head_mul_decode(input [31:0] op);
begin
 head_mul_decode=4'b1000;
 head_mul_decode[0]=((op & `INST_MUL_MASK)==`INST_MUL) ||
  ((op & `INST_MULH_MASK)==`INST_MULH) ||
  ((op & `INST_MULHSU_MASK)==`INST_MULHSU) ||
  ((op & `INST_MULHU_MASK)==`INST_MULHU);
 if((op & `INST_MULHSU_MASK)==`INST_MULHSU)head_mul_decode[1]=1;
 else if((op & `INST_MULH_MASK)==`INST_MULH)head_mul_decode[1]=1;
 if((op & `INST_MULHSU_MASK)==`INST_MULHSU)head_mul_decode[2]=0;
 else if((op & `INST_MULH_MASK)==`INST_MULH)head_mul_decode[2]=1;
 head_mul_decode[3]=~((op & `INST_MUL_MASK)==`INST_MUL);
end
endfunction
wire [3:0] head_mul0_q,head_mul1_q;
reg [3:0] head_mul0_incoming_q,head_mul1_incoming_q,head_mul0_held_q,head_mul1_held_q;
assign head_mul0_q=head_reload_q ? head_mul0_incoming_q : head_mul0_held_q;
assign head_mul1_q=head_reload_q ? head_mul1_incoming_q : head_mul1_held_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 head_mul0_incoming_q<=4'b1000;head_mul1_incoming_q<=4'b1000;
 head_mul0_held_q<=4'b1000;head_mul1_held_q<=4'b1000;
end else begin
 head_mul0_incoming_q<=head_mul_decode(head_opcode_next_i[31:0]);
 head_mul1_incoming_q<=head_mul_decode(head_opcode_next_i[63:32]);
 head_mul0_held_q<=head_mul0_q;head_mul1_held_q<=head_mul1_q;
end
wire [3:0] primary_mul_control_w=payload_slot0_w ? head_mul0_q : head_mul1_q;
wire mul_payload_slot1_w = SUPPORT_CAPTURED_RF ? !primary_mul_control_w[0] : !(((opcode_a_r & `INST_MUL_MASK)==`INST_MUL) ||
    ((opcode_a_r & `INST_MULH_MASK)==`INST_MULH) ||
    ((opcode_a_r & `INST_MULHSU_MASK)==`INST_MULHSU) ||
    ((opcode_a_r & `INST_MULHU_MASK)==`INST_MULHU));
wire [3:0] legacy_mul_control_w=head_mul_decode(mul_opcode_opcode_o);
assign mul_control_o=SUPPORT_CAPTURED_RF ?
 ((payload_slot0_w && head_mul0_q[0]) ? head_mul0_q[3:1] : head_mul1_q[3:1]) : legacy_mul_control_w[3:1];

assign mul_opcode_opcode_o      = mul_payload_slot1_w ? opcode1_opcode_o     : opcode0_opcode_o;
assign mul_opcode_pc_o          = mul_payload_slot1_w ? opcode1_pc_o         : opcode0_pc_o;
assign mul_opcode_rd_idx_o      = mul_payload_slot1_w ? opcode1_rd_idx_o     : opcode0_rd_idx_o;
assign mul_opcode_ra_idx_o      = mul_payload_slot1_w ? opcode1_ra_idx_o     : opcode0_ra_idx_o;
assign mul_opcode_rb_idx_o      = mul_payload_slot1_w ? opcode1_rb_idx_o     : opcode0_rb_idx_o;
assign mul_opcode_ra_operand_o  = mul_payload_slot1_w ? opcode1_ra_operand_o : opcode0_ra_operand_o;
assign mul_opcode_rb_operand_o  = mul_payload_slot1_w ? opcode1_rb_operand_o : opcode0_rb_operand_o;
assign mul_opcode_invalid_o     = 1'b0;

//-------------------------------------------------------------
// CSR unit
//-------------------------------------------------------------
assign csr_opcode_valid_o       = opcode_a_issue_r & ~take_interrupt_i;
assign csr_opcode_opcode_o      = opcode0_opcode_o;
assign csr_opcode_pc_o          = opcode0_pc_o;
assign csr_opcode_rd_idx_o      = opcode0_rd_idx_o;
assign csr_opcode_ra_idx_o      = opcode0_ra_idx_o;
assign csr_opcode_rb_idx_o      = opcode0_rb_idx_o;
assign csr_opcode_ra_operand_o  = opcode0_ra_operand_o;
assign csr_opcode_rb_operand_o  = opcode0_rb_operand_o;
assign csr_opcode_invalid_o     = opcode_a_issue_r && issue_a_invalid_w;

//-------------------------------------------------------------
// Checker Interface
//-------------------------------------------------------------
`ifdef verilator
biriscv_trace_sim
u_pipe0_dec0_verif
(
     .valid_i(pipe0_valid_wb_w)
    ,.pc_i(pipe0_pc_wb_w)
    ,.opcode_i(pipe0_opc_wb_w)
);

wire [4:0] v_pipe0_rs1_w = pipe0_opc_wb_w[19:15];
wire [4:0] v_pipe0_rs2_w = pipe0_opc_wb_w[24:20];

function [0:0] complete_valid0; /*verilator public*/
begin
    complete_valid0 = pipe0_valid_wb_w;
end
endfunction
function [31:0] complete_pc0; /*verilator public*/
begin
    complete_pc0 = pipe0_pc_wb_w;
end
endfunction
function [31:0] complete_opcode0; /*verilator public*/
begin
    complete_opcode0 = pipe0_opc_wb_w;
end
endfunction
function [4:0] complete_ra0; /*verilator public*/
begin
    complete_ra0 = v_pipe0_rs1_w;
end
endfunction
function [4:0] complete_rb0; /*verilator public*/
begin
    complete_rb0 = v_pipe0_rs2_w;
end
endfunction
function [4:0] complete_rd0; /*verilator public*/
begin
    complete_rd0 = pipe0_rd_wb_w;
end
endfunction
function [31:0] complete_ra_val0; /*verilator public*/
begin
    complete_ra_val0 = pipe0_ra_val_wb_w;
end
endfunction
function [31:0] complete_rb_val0; /*verilator public*/
begin
    complete_rb_val0 = pipe0_rb_val_wb_w;
end
endfunction
function [31:0] complete_rd_val0; /*verilator public*/
begin
    if (|pipe0_rd_wb_w)
        complete_rd_val0 = pipe0_result_wb_w;
    else
        complete_rd_val0 = 32'b0;
end
endfunction

biriscv_trace_sim
u_pipe0_dec1_verif
(
     .valid_i(pipe1_valid_wb_w)
    ,.pc_i(pipe1_pc_wb_w)
    ,.opcode_i(pipe1_opc_wb_w)
);

wire [4:0] v_pipe1_rs1_w = pipe1_opc_wb_w[19:15];
wire [4:0] v_pipe1_rs2_w = pipe1_opc_wb_w[24:20];

function [0:0] complete_valid1; /*verilator public*/
begin
    complete_valid1 = pipe1_valid_wb_w;
end
endfunction
function [31:0] complete_pc1; /*verilator public*/
begin
    complete_pc1 = pipe1_pc_wb_w;
end
endfunction
function [31:0] complete_opcode1; /*verilator public*/
begin
    complete_opcode1 = pipe1_opc_wb_w;
end
endfunction
function [4:0] complete_ra1; /*verilator public*/
begin
    complete_ra1 = v_pipe1_rs1_w;
end
endfunction
function [4:0] complete_rb1; /*verilator public*/
begin
    complete_rb1 = v_pipe1_rs2_w;
end
endfunction
function [4:0] complete_rd1; /*verilator public*/
begin
    complete_rd1 = pipe1_rd_wb_w;
end
endfunction
function [31:0] complete_ra_val1; /*verilator public*/
begin
    complete_ra_val1 = pipe1_ra_val_wb_w;
end
endfunction
function [31:0] complete_rb_val1; /*verilator public*/
begin
    complete_rb_val1 = pipe1_rb_val_wb_w;
end
endfunction
function [31:0] complete_rd_val1; /*verilator public*/
begin
    if (|pipe1_rd_wb_w)
        complete_rd_val1 = pipe1_result_wb_w;
    else
        complete_rd_val1 = 32'b0;
end
endfunction
function [5:0] complete_exception; /*verilator public*/
begin
    complete_exception = pipe0_exception_wb_w | pipe1_exception_wb_w;
end
endfunction
`endif


// BEGIN_CM4_ONEHOT_FORWARD
function [31:0] forward_parallel;
 input [31:0] rf,w0,w1,e20,e21,e10,e11;
 input [5:0] hit;
 input is_zero;
 reg [6:0] select;
 begin
  select[5]=hit[5];
  select[4]=hit[4] && !hit[5];
  select[3]=hit[3] && !(|hit[5:4]);
  select[2]=hit[2] && !(|hit[5:3]);
  select[1]=hit[1] && !(|hit[5:2]);
  select[0]=hit[0] && !(|hit[5:1]);
  select[6]=!(|hit);
  if(is_zero)forward_parallel=32'b0;
  else begin
   // Each selector is exclusive for binary architectural metadata.
   (* parallel_case *) case(1'b1)
    select[0]:forward_parallel=w0;
    select[1]:forward_parallel=w1;
    select[2]:forward_parallel=e20;
    select[3]:forward_parallel=e21;
    select[4]:forward_parallel=e10;
    select[5]:forward_parallel=e11;
    select[6]:forward_parallel=rf;
    default:forward_parallel=32'bx;
   endcase
  end
 end
endfunction
// END_CM4_ONEHOT_FORWARD

endmodule
