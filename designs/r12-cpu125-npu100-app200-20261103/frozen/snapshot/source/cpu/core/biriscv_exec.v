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

module biriscv_exec #(parameter SUPPORT_BRANCH_RESOLVE_E1=0,parameter SUPPORT_PREDECODE_ALU=0)
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           opcode_valid_i
    ,input  [ 31:0]  opcode_opcode_i
    ,input  [  8:0]  opcode_alu_ctrl_i
    ,input  [ 31:0]  opcode_pc_i
    ,input           opcode_invalid_i
    ,input  [  4:0]  opcode_rd_idx_i
    ,input  [  4:0]  opcode_ra_idx_i
    ,input  [  4:0]  opcode_rb_idx_i
    ,input  [ 31:0]  opcode_ra_operand_i
    ,input  [ 31:0]  opcode_rb_operand_i
    ,input           hold_i

    // Outputs
    ,output          branch_request_o
    ,output          branch_is_taken_o
    ,output          branch_is_not_taken_o
    ,output [ 31:0]  branch_source_o
    ,output          branch_is_call_o
    ,output          branch_is_ret_o
    ,output          branch_is_jmp_o
    ,output [ 31:0]  branch_pc_o
    ,output          branch_d_request_o
    ,output          branch_d_taken_raw_o
    ,output [ 31:0]  branch_jalr_target_o
    ,output [ 31:0]  branch_d_pc_o
    ,output [  1:0]  branch_d_priv_o
    ,output [ 31:0]  writeback_value_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "biriscv_defs.v"
// Declaration before first use for ModelSim SystemVerilog elaboration.
reg [31:0] branch_opcode_e1_q,branch_pc_e1_q,branch_ra_e1_q,branch_rb_e1_q;

//-------------------------------------------------------------
// Opcode decode
//-------------------------------------------------------------
reg [31:0]  imm20_r;
reg [31:0]  imm12_r;
reg [31:0]  bimm_r;
reg [31:0]  jimm20_r;
reg [4:0]   shamt_r;

always @ *
begin
    imm20_r     = {opcode_opcode_i[31:12], 12'b0};
    imm12_r     = {{20{opcode_opcode_i[31]}}, opcode_opcode_i[31:20]};
    bimm_r      = {{19{opcode_opcode_i[31]}}, opcode_opcode_i[31], opcode_opcode_i[7], opcode_opcode_i[30:25], opcode_opcode_i[11:8], 1'b0};
    jimm20_r    = {{12{opcode_opcode_i[31]}}, opcode_opcode_i[19:12], opcode_opcode_i[20], opcode_opcode_i[30:25], opcode_opcode_i[24:21], 1'b0};
    shamt_r     = opcode_opcode_i[24:20];
end

//-------------------------------------------------------------
// Execute - ALU operations
//-------------------------------------------------------------
reg [3:0]  alu_func_r;
reg [31:0] alu_input_a_r;
reg [31:0] alu_input_b_r;

always @ *
begin
    alu_func_r     = `ALU_NONE;
    alu_input_a_r  = 32'b0;
    alu_input_b_r  = 32'b0;

    if ((opcode_opcode_i & `INST_ADD_MASK) == `INST_ADD) // add
    begin
        alu_func_r     = `ALU_ADD;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_AND_MASK) == `INST_AND) // and
    begin
        alu_func_r     = `ALU_AND;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_OR_MASK) == `INST_OR) // or
    begin
        alu_func_r     = `ALU_OR;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_SLL_MASK) == `INST_SLL) // sll
    begin
        alu_func_r     = `ALU_SHIFTL;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_SRA_MASK) == `INST_SRA) // sra
    begin
        alu_func_r     = `ALU_SHIFTR_ARITH;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_SRL_MASK) == `INST_SRL) // srl
    begin
        alu_func_r     = `ALU_SHIFTR;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_SUB_MASK) == `INST_SUB) // sub
    begin
        alu_func_r     = `ALU_SUB;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_XOR_MASK) == `INST_XOR) // xor
    begin
        alu_func_r     = `ALU_XOR;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_SLT_MASK) == `INST_SLT) // slt
    begin
        alu_func_r     = `ALU_LESS_THAN_SIGNED;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_SLTU_MASK) == `INST_SLTU) // sltu
    begin
        alu_func_r     = `ALU_LESS_THAN;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = opcode_rb_operand_i;
    end
    else if ((opcode_opcode_i & `INST_ADDI_MASK) == `INST_ADDI) // addi
    begin
        alu_func_r     = `ALU_ADD;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = imm12_r;
    end
    else if ((opcode_opcode_i & `INST_ANDI_MASK) == `INST_ANDI) // andi
    begin
        alu_func_r     = `ALU_AND;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = imm12_r;
    end
    else if ((opcode_opcode_i & `INST_SLTI_MASK) == `INST_SLTI) // slti
    begin
        alu_func_r     = `ALU_LESS_THAN_SIGNED;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = imm12_r;
    end
    else if ((opcode_opcode_i & `INST_SLTIU_MASK) == `INST_SLTIU) // sltiu
    begin
        alu_func_r     = `ALU_LESS_THAN;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = imm12_r;
    end
    else if ((opcode_opcode_i & `INST_ORI_MASK) == `INST_ORI) // ori
    begin
        alu_func_r     = `ALU_OR;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = imm12_r;
    end
    else if ((opcode_opcode_i & `INST_XORI_MASK) == `INST_XORI) // xori
    begin
        alu_func_r     = `ALU_XOR;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = imm12_r;
    end
    else if ((opcode_opcode_i & `INST_SLLI_MASK) == `INST_SLLI) // slli
    begin
        alu_func_r     = `ALU_SHIFTL;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = {27'b0, shamt_r};
    end
    else if ((opcode_opcode_i & `INST_SRLI_MASK) == `INST_SRLI) // srli
    begin
        alu_func_r     = `ALU_SHIFTR;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = {27'b0, shamt_r};
    end
    else if ((opcode_opcode_i & `INST_SRAI_MASK) == `INST_SRAI) // srai
    begin
        alu_func_r     = `ALU_SHIFTR_ARITH;
        alu_input_a_r  = opcode_ra_operand_i;
        alu_input_b_r  = {27'b0, shamt_r};
    end
    else if ((opcode_opcode_i & `INST_LUI_MASK) == `INST_LUI) // lui
    begin
        alu_input_a_r  = imm20_r;
    end
    else if ((opcode_opcode_i & `INST_AUIPC_MASK) == `INST_AUIPC) // auipc
    begin
        alu_func_r     = `ALU_ADD;
        alu_input_a_r  = opcode_pc_i;
        alu_input_b_r  = imm20_r;
    end     
    else if (((opcode_opcode_i & `INST_JAL_MASK) == `INST_JAL) || ((opcode_opcode_i & `INST_JALR_MASK) == `INST_JALR)) // jal, jalr
    begin
        alu_func_r     = `ALU_ADD;
        alu_input_a_r  = opcode_pc_i;
        alu_input_b_r  = 32'd4;
    end
end


//-------------------------------------------------------------
// ALU
//-------------------------------------------------------------
// BEGIN_CM4_FIFO_ALU_PREDECODE_CONSUMER
wire [3:0] decoded_alu_function_w=SUPPORT_PREDECODE_ALU ? opcode_alu_ctrl_i[3:0] : alu_func_r;
reg [31:0] decoded_alu_a_r,decoded_alu_b_r;
always @* begin
 decoded_alu_a_r=alu_input_a_r;decoded_alu_b_r=alu_input_b_r;
 if(SUPPORT_PREDECODE_ALU)begin
  decoded_alu_a_r=0;decoded_alu_b_r=0;
  case(opcode_alu_ctrl_i[5:4])
   2'd1:decoded_alu_a_r=opcode_ra_operand_i;
   2'd2:decoded_alu_a_r=imm20_r;
   2'd3:decoded_alu_a_r=opcode_pc_i;
   default: ;
  endcase
  case(opcode_alu_ctrl_i[8:6])
   3'd1:decoded_alu_b_r=opcode_rb_operand_i;
   3'd2:decoded_alu_b_r=imm12_r;
   3'd3:decoded_alu_b_r={27'b0,shamt_r};
   3'd4:decoded_alu_b_r=32'd4;
   3'd5:decoded_alu_b_r=imm20_r;
   default: ;
  endcase
 end
end
// END_CM4_FIFO_ALU_PREDECODE_CONSUMER
wire [31:0]  alu_p_w;
biriscv_alu
u_alu
(
    .alu_op_i(decoded_alu_function_w),
    .alu_a_i(decoded_alu_a_r),
    .alu_b_i(decoded_alu_b_r),
    .alu_p_o(alu_p_w)
);

//-------------------------------------------------------------
// Flop ALU output
//-------------------------------------------------------------
reg [31:0] result_q;
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    result_q  <= 32'b0;
else if (~hold_i)
    result_q <= alu_p_w;

assign writeback_value_o  = result_q;

//-----------------------------------------------------------------
// less_than_signed: Less than operator (signed)
// Inputs: x = left operand, y = right operand
// Return: (int)x < (int)y
//-----------------------------------------------------------------
function [0:0] less_than_signed;
    input  [31:0] x;
    input  [31:0] y;
    reg [31:0] v;
begin
    v = (x - y);
    if (x[31] != y[31])
        less_than_signed = x[31];
    else
        less_than_signed = v[31];
end
endfunction

//-----------------------------------------------------------------
// greater_than_signed: Greater than operator (signed)
// Inputs: x = left operand, y = right operand
// Return: (int)x > (int)y
//-----------------------------------------------------------------
function [0:0] greater_than_signed;
    input  [31:0] x;
    input  [31:0] y;
    reg [31:0] v;
begin
    v = (y - x);
    if (x[31] != y[31])
        greater_than_signed = y[31];
    else
        greater_than_signed = v[31];
end
endfunction

// Register target alternatives at the existing E1 edge. Target arithmetic
// no longer follows branch_opcode_e1_q into prediction-match / FIFO enables.
reg [31:0] entry_branch_target_q,entry_jump_target_q,entry_jalr_target_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin entry_branch_target_q<=0;entry_jump_target_q<=0;entry_jalr_target_q<=0;end
else if(!hold_i)begin
 entry_branch_target_q<=opcode_pc_i+{{19{opcode_opcode_i[31]}},opcode_opcode_i[31],opcode_opcode_i[7],opcode_opcode_i[30:25],opcode_opcode_i[11:8],1'b0};
 entry_jump_target_q<=opcode_pc_i+{{12{opcode_opcode_i[31]}},opcode_opcode_i[19:12],opcode_opcode_i[20],opcode_opcode_i[30:25],opcode_opcode_i[24:21],1'b0};
 entry_jalr_target_q<=opcode_ra_operand_i+{{20{opcode_opcode_i[31]}},opcode_opcode_i[31:20]};
end
// S231_SCREEN_BRANCH_PREDECODE: original E1 edge/hold/reset.
reg [7:0] branch_kind_e1_q;
wire [7:0] branch_kind_issue_w;
assign branch_kind_issue_w[0]=((opcode_opcode_i & `INST_JAL_MASK)==`INST_JAL);
assign branch_kind_issue_w[1]=((opcode_opcode_i & `INST_JALR_MASK)==`INST_JALR);
assign branch_kind_issue_w[2]=((opcode_opcode_i & `INST_BEQ_MASK)==`INST_BEQ);
assign branch_kind_issue_w[3]=((opcode_opcode_i & `INST_BNE_MASK)==`INST_BNE);
assign branch_kind_issue_w[4]=((opcode_opcode_i & `INST_BLT_MASK)==`INST_BLT);
assign branch_kind_issue_w[5]=((opcode_opcode_i & `INST_BGE_MASK)==`INST_BGE);
assign branch_kind_issue_w[6]=((opcode_opcode_i & `INST_BLTU_MASK)==`INST_BLTU);
assign branch_kind_issue_w[7]=((opcode_opcode_i & `INST_BGEU_MASK)==`INST_BGEU);
always @(posedge clk_i or posedge rst_i)
if(rst_i)branch_kind_e1_q<=0;
else if(!hold_i)branch_kind_e1_q<=branch_kind_issue_w;
// Compare four bytes before the EXISTING E1 edge; resolve lexicographically after it.
reg [3:0] branch_byte_lt_q,branch_byte_eq_q;
wire [3:0] branch_byte_lt_w,branch_byte_eq_w;
genvar bc;
generate for(bc=0;bc<4;bc=bc+1)begin: g_branch_byte
 assign branch_byte_lt_w[bc]=opcode_ra_operand_i[bc*8+:8]<opcode_rb_operand_i[bc*8+:8];
 assign branch_byte_eq_w[bc]=opcode_ra_operand_i[bc*8+:8]==opcode_rb_operand_i[bc*8+:8];
end endgenerate
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin branch_byte_lt_q<=0;branch_byte_eq_q<=4'b1111;end
else if(!hold_i)begin branch_byte_lt_q<=branch_byte_lt_w;branch_byte_eq_q<=branch_byte_eq_w;end
wire branch_eq_fast_w=&branch_byte_eq_q;
wire branch_ltu_fast_w=branch_byte_lt_q[3] | (branch_byte_eq_q[3]&branch_byte_lt_q[2]) |
 (branch_byte_eq_q[3]&branch_byte_eq_q[2]&branch_byte_lt_q[1]) |
 (branch_byte_eq_q[3]&branch_byte_eq_q[2]&branch_byte_eq_q[1]&branch_byte_lt_q[0]);
wire branch_lt_fast_w=(branch_ra_e1_q[31]^branch_rb_e1_q[31]) ? branch_ra_e1_q[31] : branch_ltu_fast_w;
// Full direction calculation before the existing E1 edge; same hold/reset.
wire branch_eq_issue_w=&branch_byte_eq_w;
wire branch_ltu_issue_w=branch_byte_lt_w[3] | (branch_byte_eq_w[3]&branch_byte_lt_w[2]) |
 (branch_byte_eq_w[3]&branch_byte_eq_w[2]&branch_byte_lt_w[1]) |
 (branch_byte_eq_w[3]&branch_byte_eq_w[2]&branch_byte_eq_w[1]&branch_byte_lt_w[0]);
wire branch_lt_issue_w=(opcode_ra_operand_i[31]^opcode_rb_operand_i[31]) ? opcode_ra_operand_i[31] : branch_ltu_issue_w;
reg branch_direction_issue_r,branch_direction_e1_q;
always @* begin
 branch_direction_issue_r=0;
 if(branch_kind_issue_w[0])branch_direction_issue_r=1;
 else if(branch_kind_issue_w[1])branch_direction_issue_r=1;
 else if(branch_kind_issue_w[2])branch_direction_issue_r=branch_eq_issue_w;
 else if(branch_kind_issue_w[3])branch_direction_issue_r=!branch_eq_issue_w;
 else if(branch_kind_issue_w[4])branch_direction_issue_r=branch_lt_issue_w;
 else if(branch_kind_issue_w[5])branch_direction_issue_r=!branch_lt_issue_w;
 else if(branch_kind_issue_w[6])branch_direction_issue_r=branch_ltu_issue_w;
 else if(branch_kind_issue_w[7])branch_direction_issue_r=!branch_ltu_issue_w;
end
always @(posedge clk_i or posedge rst_i)
if(rst_i)branch_direction_e1_q<=0;
else if(!hold_i)branch_direction_e1_q<=branch_direction_issue_r;

// Fold branch membership, validity and direction across the original
// E1 edge. All inputs and hold/reset match the existing branch payload.
wire branch_event_issue_w=opcode_valid_i && (|branch_kind_issue_w);
reg branch_event_e1_q,branch_taken_event_e1_q,branch_ntaken_event_e1_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin branch_event_e1_q<=0;branch_taken_event_e1_q<=0;branch_ntaken_event_e1_q<=0;end
else if(!hold_i)begin
 branch_event_e1_q<=branch_event_issue_w;
 branch_taken_event_e1_q<=branch_event_issue_w && branch_direction_issue_r;
 branch_ntaken_event_e1_q<=branch_event_issue_w && !branch_direction_issue_r;
end

// E1 branch payload shares the existing ALU/E1 acceptance boundary.
// Arithmetic ALU behavior and result latency are unchanged.
reg branch_valid_e1_q;

reg [4:0] branch_rd_e1_q,branch_rai_e1_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 branch_valid_e1_q<=0;branch_opcode_e1_q<=0;branch_pc_e1_q<=0;
 branch_ra_e1_q<=0;branch_rb_e1_q<=0;branch_rd_e1_q<=0;branch_rai_e1_q<=0;
end else if(!hold_i)begin
 branch_valid_e1_q<=opcode_valid_i;
 branch_opcode_e1_q<=opcode_opcode_i;branch_pc_e1_q<=opcode_pc_i;
 branch_ra_e1_q<=opcode_ra_operand_i;branch_rb_e1_q<=opcode_rb_operand_i;
 branch_rd_e1_q<=opcode_rd_idx_i;branch_rai_e1_q<=opcode_ra_idx_i;
end
wire [31:0] branch_opcode_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_opcode_e1_q : opcode_opcode_i;
wire [31:0] branch_pc_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_pc_e1_q : opcode_pc_i;
wire [31:0] branch_ra_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_ra_e1_q : opcode_ra_operand_i;
wire [31:0] branch_rb_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_rb_e1_q : opcode_rb_operand_i;
wire [4:0] branch_rd_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_rd_e1_q : opcode_rd_idx_i;
wire [4:0] branch_rai_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_rai_e1_q : opcode_ra_idx_i;
wire branch_valid_w=SUPPORT_BRANCH_RESOLVE_E1 ? branch_valid_e1_q : opcode_valid_i;
wire [31:0] branch_imm12_w={{20{branch_opcode_w[31]}},branch_opcode_w[31:20]};
wire [31:0] branch_bimm_w={{19{branch_opcode_w[31]}},branch_opcode_w[31],branch_opcode_w[7],branch_opcode_w[30:25],branch_opcode_w[11:8],1'b0};
wire [31:0] branch_jimm_w={{12{branch_opcode_w[31]}},branch_opcode_w[19:12],branch_opcode_w[20],branch_opcode_w[30:25],branch_opcode_w[24:21],1'b0};

//-------------------------------------------------------------
// Execute - Branch operations
//-------------------------------------------------------------
reg        branch_r;
reg        branch_taken_r;
reg [31:0] branch_target_r;
reg        branch_call_r;
reg        branch_ret_r;
reg        branch_jmp_r;

always @ *
begin
    branch_r        = 1'b0;
    branch_taken_r  = 1'b0;
    branch_call_r   = 1'b0;
    branch_ret_r    = 1'b0;
    branch_jmp_r    = 1'b0;

    // Default branch_r target is relative to current PC
    branch_target_r = (SUPPORT_BRANCH_RESOLVE_E1 ? entry_branch_target_q : (branch_pc_w + branch_bimm_w));

    if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[0] : ((branch_opcode_w & `INST_JAL_MASK) == `INST_JAL)) // jal
    begin
        branch_r        = 1'b1;
        branch_taken_r  = 1'b1;
        branch_target_r = (SUPPORT_BRANCH_RESOLVE_E1 ? entry_jump_target_q : (branch_pc_w + branch_jimm_w));
        branch_call_r   = (branch_rd_w == 5'd1); // RA
        branch_jmp_r    = 1'b1;
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[1] : ((branch_opcode_w & `INST_JALR_MASK) == `INST_JALR)) // jalr
    begin
        branch_r            = 1'b1;
        branch_taken_r      = 1'b1;
        branch_target_r     = (SUPPORT_BRANCH_RESOLVE_E1 ? entry_jalr_target_q : (branch_ra_w + branch_imm12_w));
        branch_target_r[0]  = 1'b0;
        branch_ret_r        = (branch_rai_w == 5'd1 && branch_imm12_w[11:0] == 12'b0); // RA
        branch_call_r       = ~branch_ret_r && (branch_rd_w == 5'd1); // RA
        branch_jmp_r        = ~(branch_call_r | branch_ret_r);
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[2] : ((branch_opcode_w & `INST_BEQ_MASK) == `INST_BEQ)) // beq
    begin
        branch_r      = 1'b1;
        branch_taken_r= SUPPORT_BRANCH_RESOLVE_E1 ? branch_eq_fast_w : ((branch_ra_w == branch_rb_w));
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[3] : ((branch_opcode_w & `INST_BNE_MASK) == `INST_BNE)) // bne
    begin
        branch_r      = 1'b1;    
        branch_taken_r= SUPPORT_BRANCH_RESOLVE_E1 ? !branch_eq_fast_w : ((branch_ra_w != branch_rb_w));
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[4] : ((branch_opcode_w & `INST_BLT_MASK) == `INST_BLT)) // blt
    begin
        branch_r      = 1'b1;
        branch_taken_r= SUPPORT_BRANCH_RESOLVE_E1 ? branch_lt_fast_w : (less_than_signed(branch_ra_w, branch_rb_w));
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[5] : ((branch_opcode_w & `INST_BGE_MASK) == `INST_BGE)) // bge
    begin
        branch_r      = 1'b1;    
        branch_taken_r= SUPPORT_BRANCH_RESOLVE_E1 ? !branch_lt_fast_w : (greater_than_signed(branch_ra_w,branch_rb_w) | (branch_ra_w == branch_rb_w));
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[6] : ((branch_opcode_w & `INST_BLTU_MASK) == `INST_BLTU)) // bltu
    begin
        branch_r      = 1'b1;    
        branch_taken_r= SUPPORT_BRANCH_RESOLVE_E1 ? branch_ltu_fast_w : ((branch_ra_w < branch_rb_w));
    end
    else if (SUPPORT_BRANCH_RESOLVE_E1 ? branch_kind_e1_q[7] : ((branch_opcode_w & `INST_BGEU_MASK) == `INST_BGEU)) // bgeu
    begin
        branch_r      = 1'b1;
        branch_taken_r= SUPPORT_BRANCH_RESOLVE_E1 ? !branch_ltu_fast_w : ((branch_ra_w >= branch_rb_w));
    end
    if(SUPPORT_BRANCH_RESOLVE_E1)branch_taken_r=branch_direction_e1_q;
end

reg        branch_taken_q;
reg        branch_ntaken_q;
reg [31:0] pc_x_q;
// Capture both target alternatives at the original branch-info edge. The
// direction then selects registered data, rather than feeding PC arithmetic.
reg [31:0] pc_seq_q;
reg training_target_select_q;

reg [31:0] pc_m_q;
reg        branch_call_q;
reg        branch_ret_q;
reg        branch_jmp_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    branch_taken_q   <= 1'b0;
    branch_ntaken_q  <= 1'b0;
    pc_x_q           <= 32'b0;
    pc_seq_q         <= 32'b0;
    training_target_select_q <= 1'b0;
    pc_m_q           <= 32'b0;
    branch_call_q    <= 1'b0;
    branch_ret_q     <= 1'b0;
    branch_jmp_q     <= 1'b0;
end
else if (opcode_valid_i)
begin
    branch_taken_q   <= branch_r && opcode_valid_i & branch_taken_r;
    branch_ntaken_q  <= branch_r && opcode_valid_i & ~branch_taken_r;
    pc_x_q           <= branch_target_r;
    pc_seq_q         <= opcode_pc_i + 32'd4;
    training_target_select_q <= branch_taken_r;
    branch_call_q    <= branch_r && opcode_valid_i && branch_call_r;
    branch_ret_q     <= branch_r && opcode_valid_i && branch_ret_r;
    branch_jmp_q     <= branch_r && opcode_valid_i && branch_jmp_r;
    pc_m_q           <= opcode_pc_i;
end

assign branch_request_o = SUPPORT_BRANCH_RESOLVE_E1 ? branch_event_e1_q : (branch_taken_q | branch_ntaken_q);
assign branch_is_taken_o = SUPPORT_BRANCH_RESOLVE_E1 ? branch_taken_event_e1_q : branch_taken_q;
assign branch_is_not_taken_o = SUPPORT_BRANCH_RESOLVE_E1 ? branch_ntaken_event_e1_q : branch_ntaken_q;
assign branch_source_o = SUPPORT_BRANCH_RESOLVE_E1 ? branch_pc_w : pc_m_q;
assign branch_pc_o = SUPPORT_BRANCH_RESOLVE_E1 ? (branch_taken_r ? branch_target_r : branch_pc_w+32'd4) : (training_target_select_q ? pc_x_q : pc_seq_q);
assign branch_is_call_o = SUPPORT_BRANCH_RESOLVE_E1 ? (branch_event_e1_q && branch_call_r) : branch_call_q;
assign branch_is_ret_o = SUPPORT_BRANCH_RESOLVE_E1 ? (branch_event_e1_q && branch_ret_r) : branch_ret_q;
assign branch_is_jmp_o = SUPPORT_BRANCH_RESOLVE_E1 ? (branch_event_e1_q && branch_jmp_r) : branch_jmp_q;

// Advisory direction only; architectural redirect remains valid-qualified.
assign branch_d_taken_raw_o = branch_taken_r;
assign branch_d_request_o = SUPPORT_BRANCH_RESOLVE_E1 ? branch_taken_event_e1_q : (branch_r && branch_valid_w && branch_taken_r);
// JALR prediction comparison consumes its already registered target.
// The normal redirect still uses branch_target_r. Bit zero remains cleared.
wire [31:0] jalr_compare_legacy_w=branch_ra_w+branch_imm12_w;
assign branch_jalr_target_o=SUPPORT_BRANCH_RESOLVE_E1 ?
 {entry_jalr_target_q[31:1],1'b0} : {jalr_compare_legacy_w[31:1],1'b0};
assign branch_d_pc_o      = branch_target_r;
assign branch_d_priv_o    = 2'b0; // don't care



endmodule
