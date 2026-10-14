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

// 整数执行单元：选择 ALU 运算/操作数，并解析 JAL/JALR 及条件分支。
// ALU 结果寄存到 E1 返回；taken 分支同时提供组合重定向和寄存解析信息。
module riscv_exec
 #(
     // Registered branch recovery consumes a one-cycle execute event.  In
     // the legacy zero-cycle path branch_* is allowed to remain latched until
     // the next accepted opcode because branch_d_* is the actual redirect.
     parameter REGISTERED_BRANCH_REDIRECT = 0
    ,parameter USE_PREDECODE_ALU = 0
 )
(
    // opcode_* 来自 issue，ra/rb_operand 已包含寄存器旁路；hold 保持 ALU 结果寄存器。
    // branch_d_* 为当前指令的组合 taken 跳转；branch_* 为寄存后的 taken/not-taken 解析结果。
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           opcode_valid_i
    ,input  [ 31:0]  opcode_opcode_i
    ,input  [ 31:0]  opcode_pc_i
    ,input           opcode_invalid_i
    ,input  [  4:0]  opcode_rd_idx_i
    ,input  [  4:0]  opcode_ra_idx_i
    ,input  [  4:0]  opcode_rb_idx_i
    ,input  [ 31:0]  opcode_ra_operand_i
    ,input  [ 31:0]  opcode_rb_operand_i
    ,input           hold_i
    ,input [3:0]     alu_func_i
    ,input [2:0]     alu_src_a_i
    ,input [4:0]     alu_src_b_i

    // Outputs
    ,output          branch_request_o
    ,output          branch_is_taken_o
    ,output          branch_is_not_taken_o
    ,output [ 31:0]  branch_source_o
    ,output          branch_is_call_o
    ,output          branch_is_ret_o
    ,output          branch_is_jmp_o
    ,output [ 31:0]  branch_pc_o
    ,output [ 31:0]  branch_pc_target_o
    ,output [ 31:0]  branch_pc_sequential_o
    ,output          branch_pc_select_o
    ,output          branch_d_request_o
    ,output [ 31:0]  branch_d_source_o
    ,output [ 31:0]  branch_d_pc_o
    ,output [  1:0]  branch_d_priv_o
    ,output [ 31:0]  writeback_value_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "riscv_defs.v"

//-------------------------------------------------------------
// Opcode decode
//-------------------------------------------------------------
// 重组 U/I/B/J 型立即数并按符号扩展到 32 位；B/J 偏移最低位隐含为 0。
// shamt 只取 5 位，与 RV32 的 0..31 位移位范围一致。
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
// 将编码译为 ALU 操作及 A/B：普通寄存器运算选 ra/rb，立即数运算选扩展立即数。
// LUI 使用透传 A，AUIPC 计算 PC+U 立即数，JAL/JALR 的目的寄存器结果为 PC+4。
// 指令实际是否进入流水由 issue/pipe_ctrl 的有效与类型信息控制。
reg [3:0]  alu_func_r;
reg [31:0] alu_input_a_r;
reg [31:0] alu_input_b_r;

generate
if (USE_PREDECODE_ALU != 0)
begin : gen_predecoded_alu
    // Sources are mutually exclusive (or all zero for NONE/illegal).
    // A flags: RA, PC, U-immediate. B flags: RB, I-immediate, shamt,
    // U-immediate, constant4. Parallel masked terms avoid a priority mux.
    always @ *
    begin
        alu_func_r = alu_func_i;
        alu_input_a_r = ({32{alu_src_a_i[0]}} & opcode_ra_operand_i) |
                        ({32{alu_src_a_i[1]}} & opcode_pc_i) |
                        ({32{alu_src_a_i[2]}} & imm20_r);
        alu_input_b_r = ({32{alu_src_b_i[0]}} & opcode_rb_operand_i) |
                        ({32{alu_src_b_i[1]}} & imm12_r) |
                        ({32{alu_src_b_i[2]}} & {27'b0,shamt_r}) |
                        ({32{alu_src_b_i[3]}} & imm20_r) |
                        ({32{alu_src_b_i[4]}} & 32'd4);
    end
end
else
begin : gen_legacy_alu_decode
always @ *
begin
    alu_func_r     = `ALU_NONE;
    alu_input_a_r  = 32'b0;
    alu_input_b_r  = 32'b0;

    // Decode the major opcode in parallel, then only the relevant function
    // fields.  Illegal encodings (including RV32M) retain NONE and zero inputs.
    // This preserves the legacy mask decoder even when opcode_valid_i is low.
    case (opcode_opcode_i[6:0])
    7'b0110011: // OP
    begin
        case ({opcode_opcode_i[31:25], opcode_opcode_i[14:12]})
        10'b0000000_000: begin // ADD
            alu_func_r = `ALU_ADD;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_001: begin // SLL
            alu_func_r = `ALU_SHIFTL;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_010: begin // SLT
            alu_func_r = `ALU_LESS_THAN_SIGNED;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_011: begin // SLTU
            alu_func_r = `ALU_LESS_THAN;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_100: begin // XOR
            alu_func_r = `ALU_XOR;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_101: begin // SRL
            alu_func_r = `ALU_SHIFTR;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_110: begin // OR
            alu_func_r = `ALU_OR;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0000000_111: begin // AND
            alu_func_r = `ALU_AND;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0100000_000: begin // SUB
            alu_func_r = `ALU_SUB;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        10'b0100000_101: begin // SRA
            alu_func_r = `ALU_SHIFTR_ARITH;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = opcode_rb_operand_i;
        end
        default: ;
        endcase
    end
    7'b0010011: // OP-IMM
    begin
        case (opcode_opcode_i[14:12])
        3'b000: begin // ADDI
            alu_func_r = `ALU_ADD;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = imm12_r;
        end
        3'b010: begin // SLTI
            alu_func_r = `ALU_LESS_THAN_SIGNED;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = imm12_r;
        end
        3'b011: begin // SLTIU
            alu_func_r = `ALU_LESS_THAN;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = imm12_r;
        end
        3'b100: begin // XORI
            alu_func_r = `ALU_XOR;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = imm12_r;
        end
        3'b110: begin // ORI
            alu_func_r = `ALU_OR;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = imm12_r;
        end
        3'b111: begin // ANDI
            alu_func_r = `ALU_AND;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = imm12_r;
        end
        3'b001: if (opcode_opcode_i[31:25] == 7'b0000000) begin // SLLI
            alu_func_r = `ALU_SHIFTL;
            alu_input_a_r = opcode_ra_operand_i;
            alu_input_b_r = {27'b0, shamt_r};
        end
        3'b101: begin
            case (opcode_opcode_i[31:25])
            7'b0000000: begin // SRLI
                alu_func_r = `ALU_SHIFTR;
                alu_input_a_r = opcode_ra_operand_i;
                alu_input_b_r = {27'b0, shamt_r};
            end
            7'b0100000: begin // SRAI
                alu_func_r = `ALU_SHIFTR_ARITH;
                alu_input_a_r = opcode_ra_operand_i;
                alu_input_b_r = {27'b0, shamt_r};
            end
            default: ;
            endcase
        end
        default: ;
        endcase
    end
    7'b0110111: alu_input_a_r = imm20_r; // LUI: ALU_NONE forwards A
    7'b0010111: begin // AUIPC
        alu_func_r = `ALU_ADD;
        alu_input_a_r = opcode_pc_i;
        alu_input_b_r = imm20_r;
    end
    7'b1101111: begin // JAL
        alu_func_r = `ALU_ADD;
        alu_input_a_r = opcode_pc_i;
        alu_input_b_r = 32'd4;
    end
    7'b1100111: if (opcode_opcode_i[14:12] == 3'b000) begin // JALR
        alu_func_r = `ALU_ADD;
        alu_input_a_r = opcode_pc_i;
        alu_input_b_r = 32'd4;
    end
    default: ;
    endcase
end


end
endgenerate

//-------------------------------------------------------------
// ALU
//-------------------------------------------------------------
wire [31:0]  alu_p_w;
riscv_alu
u_alu
(
    .alu_op_i(alu_func_r),
    .alu_a_i(alu_input_a_r),
    .alu_b_i(alu_input_b_r),
    .alu_p_o(alu_p_w)
);

//-------------------------------------------------------------
// Flop ALU output
//-------------------------------------------------------------
// hold=1 时保留结果，使等待访存/除法的流水与 ALU 返回值保持对应；复位清零。
// 本寄存器不单独带 valid，所属指令有效性由 pipe_ctrl 的 E1 状态跟踪。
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
// 有符号比较先处理异号输入，再查看同号减法结果的符号位，避免按无符号数比较。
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

//-------------------------------------------------------------
// Execute - Branch operations
//-------------------------------------------------------------
// 分支目标默认 PC+B 立即数；JAL 改用 J 偏移，JALR 使用 ra+I 偏移并清除目标位 0。
// 条件分支只决定 taken，not-taken 的正确后继 PC 在寄存阶段选为 PC+4。
// call/ret/jmp 分类用于观测，基于 x1（ra）及 JALR 立即数字段，并非返回地址栈。
reg        branch_r;
reg        branch_taken_r;
reg [31:0] branch_target_r;
reg        branch_call_r;
reg        branch_ret_r;
reg        branch_jmp_r;
reg [31:0] branch_base_r;
reg [31:0] branch_offset_r;
reg        branch_jalr_r;

// Share the comparator results among complementary branch conditions.
// With equal signs, signed and unsigned ordering agree; with opposite signs,
// the sign of ra determines signed ordering without another subtractor.
wire branch_eq_w = (opcode_ra_operand_i == opcode_rb_operand_i);
wire branch_unsigned_lt_w = (opcode_ra_operand_i < opcode_rb_operand_i);
wire branch_signed_lt_w = (opcode_ra_operand_i[31] != opcode_rb_operand_i[31]) ?
                          opcode_ra_operand_i[31] : branch_unsigned_lt_w;

always @ *
begin
    branch_r        = 1'b0;
    branch_taken_r  = 1'b0;
    branch_call_r   = 1'b0;
    branch_ret_r    = 1'b0;
    branch_jmp_r    = 1'b0;
    branch_jalr_r   = 1'b0;

    // Non-branch and illegal encodings retain the observable legacy default
    // PC+B immediate target, independently of valid/invalid/hold flags.
    branch_base_r   = opcode_pc_i;
    branch_offset_r = bimm_r;

    case (opcode_opcode_i[6:0])
    7'b1101111: begin // JAL
        branch_r        = 1'b1;
        branch_taken_r  = 1'b1;
        branch_offset_r = jimm20_r;
        branch_call_r   = (opcode_rd_idx_i == 5'd1);
        branch_jmp_r    = 1'b1;
    end
    7'b1100111: if (opcode_opcode_i[14:12] == 3'b000) begin // JALR
        branch_r        = 1'b1;
        branch_taken_r  = 1'b1;
        branch_jalr_r   = 1'b1;
        branch_base_r   = opcode_ra_operand_i;
        branch_offset_r = imm12_r;
        branch_ret_r    = (opcode_ra_idx_i == 5'd1 && imm12_r[11:0] == 12'b0);
        branch_call_r   = ~branch_ret_r && (opcode_rd_idx_i == 5'd1);
        branch_jmp_r    = ~(branch_call_r | branch_ret_r);
    end
    7'b1100011: begin // Conditional BRANCH
        case (opcode_opcode_i[14:12])
        3'b000: begin branch_r = 1'b1; branch_taken_r =  branch_eq_w; end
        3'b001: begin branch_r = 1'b1; branch_taken_r = ~branch_eq_w; end
        3'b100: begin branch_r = 1'b1; branch_taken_r =  branch_signed_lt_w; end
        3'b101: begin branch_r = 1'b1; branch_taken_r = ~branch_signed_lt_w; end
        3'b110: begin branch_r = 1'b1; branch_taken_r =  branch_unsigned_lt_w; end
        3'b111: begin branch_r = 1'b1; branch_taken_r = ~branch_unsigned_lt_w; end
        default: ;
        endcase
    end
    default: ;
    endcase

    // Select the operands first, then share one 32-bit target adder.
    branch_target_r = branch_base_r + branch_offset_r;
    if (branch_jalr_r)
        branch_target_r[0] = 1'b0;
end

// 保存解析方向、源 PC 和正确后继 PC，供预测训练/恢复及分支事件观测。
// 此组寄存器在 opcode_valid 时更新；没有有效指令时保持，不是无条件清零的单拍脉冲。
reg        branch_taken_q;
reg        branch_ntaken_q;
wire [31:0] pc_x_q;
reg [31:0] pc_m_q;
reg        branch_call_q;
reg        branch_ret_q;
reg        branch_jmp_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    branch_taken_q   <= 1'b0;
    branch_ntaken_q  <= 1'b0;
    pc_m_q           <= 32'b0;
    branch_call_q    <= 1'b0;
    branch_ret_q     <= 1'b0;
    branch_jmp_q     <= 1'b0;
end
else if (opcode_valid_i)
begin
    branch_taken_q   <= branch_r && opcode_valid_i & branch_taken_r;
    branch_ntaken_q  <= branch_r && opcode_valid_i & ~branch_taken_r;
    branch_call_q    <= branch_r && opcode_valid_i && branch_call_r;
    branch_ret_q     <= branch_r && opcode_valid_i && branch_ret_r;
    branch_jmp_q     <= branch_r && opcode_valid_i && branch_jmp_r;
    pc_m_q           <= opcode_pc_i;
end
else if (REGISTERED_BRANCH_REDIRECT != 0)
begin
    // Do not replay an old registered branch while fetch is recovering or
    // back-pressured.  riscv_fetch captures the event in branch_q when needed.
    branch_taken_q   <= 1'b0;
    branch_ntaken_q  <= 1'b0;
    branch_call_q    <= 1'b0;
    branch_ret_q     <= 1'b0;
    branch_jmp_q     <= 1'b0;
end

// Move the address mux across the existing execute register boundary.
// Keep its selector separate from branch_taken_q: the event pulse clears on
// an idle cycle, while the last branch address must remain latched unchanged.
// This adds no recovery cycle and preserves the four-state ternary merge.
generate
if (REGISTERED_BRANCH_REDIRECT != 0)
begin : gen_registered_branch_pc
    reg [31:0] target_q;
    reg [31:0] sequential_q;
    reg        target_select_q;
    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
    begin
        target_q <= 32'b0;
        sequential_q <= 32'b0;
        target_select_q <= 1'b0;
    end
    else if (opcode_valid_i)
    begin
        target_q <= branch_target_r;
        sequential_q <= opcode_pc_i + 32'd4;
        target_select_q <= branch_taken_r;
    end
    assign pc_x_q = target_select_q ? target_q : sequential_q;
    // Expose the same held record without changing the selected PC consumer.
    assign branch_pc_target_o = target_q;
    assign branch_pc_sequential_o = sequential_q;
    assign branch_pc_select_o = target_select_q;
end
else
begin : gen_legacy_branch_pc
    reg [31:0] pc_q;
    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
        pc_q <= 32'b0;
    else if (opcode_valid_i)
        pc_q <= branch_taken_r ? branch_target_r : opcode_pc_i + 32'd4;
    assign pc_x_q = pc_q;
    assign branch_pc_target_o = pc_q;
    assign branch_pc_sequential_o = pc_q;
    assign branch_pc_select_o = 1'b0;
end
endgenerate

assign branch_request_o   = branch_taken_q | branch_ntaken_q;
assign branch_is_taken_o  = branch_taken_q;
assign branch_is_not_taken_o = branch_ntaken_q;
assign branch_source_o    = pc_m_q;
assign branch_pc_o        = pc_x_q;
assign branch_is_call_o   = branch_call_q;
assign branch_is_ret_o    = branch_ret_q;
assign branch_is_jmp_o    = branch_jmp_q;

// 组合 taken 路径可立即重定向取指；目标地址对齐异常由 pipe_ctrl 记录并交给 CSR。
// branch_d_priv 未在此决定特权级（固定 don't-care），issue 对普通分支沿用当前执行级别。
assign branch_d_request_o = (branch_r && opcode_valid_i && branch_taken_r);
assign branch_d_source_o  = opcode_pc_i;
assign branch_d_pc_o      = branch_target_r;
assign branch_d_priv_o    = 2'b0; // don't care



endmodule

// Combinational control helper is embedded here to preserve the existing
// project source-file list. The registered instance lives in riscv_decode.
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

// 整数执行单元：选择 ALU 运算/操作数，并解析 JAL/JALR 及条件分支。
// ALU 结果寄存到 E1 返回；taken 分支同时提供组合重定向和寄存解析信息。
`include "riscv_defs.v"
module riscv_alu_controls(input wire [31:0] opcode_i,
    output reg [3:0] alu_func_o, output reg [2:0] src_a_o, output reg [4:0] src_b_o);
// A[0]=RA, A[1]=PC, A[2]=UIMM.
// B[0]=RB, B[1]=IMM12, B[2]=SHAMT, B[3]=UIMM, B[4]=CONST4.
// All-zero source flags mean literal32'b0. Exact opcode/funct case behavior
// retains illegal and RV32M NONE/default0. No operand signals or state.
always @ *
begin
    alu_func_o     = `ALU_NONE;
    src_a_o  = 3'b000;
    src_b_o  = 5'b00000;

    // Decode the major opcode in parallel, then only the relevant function
    // fields.  Illegal encodings (including RV32M) retain NONE and zero inputs.
    // This preserves the legacy mask decoder even when opcode_valid_i is low.
    case (opcode_i[6:0])
    7'b0110011: // OP
    begin
        case ({opcode_i[31:25], opcode_i[14:12]})
        10'b0000000_000: begin // ADD
            alu_func_o = `ALU_ADD;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_001: begin // SLL
            alu_func_o = `ALU_SHIFTL;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_010: begin // SLT
            alu_func_o = `ALU_LESS_THAN_SIGNED;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_011: begin // SLTU
            alu_func_o = `ALU_LESS_THAN;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_100: begin // XOR
            alu_func_o = `ALU_XOR;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_101: begin // SRL
            alu_func_o = `ALU_SHIFTR;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_110: begin // OR
            alu_func_o = `ALU_OR;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0000000_111: begin // AND
            alu_func_o = `ALU_AND;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0100000_000: begin // SUB
            alu_func_o = `ALU_SUB;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        10'b0100000_101: begin // SRA
            alu_func_o = `ALU_SHIFTR_ARITH;
            src_a_o = 3'b001;
            src_b_o = 5'b00001;
        end
        default: ;
        endcase
    end
    7'b0010011: // OP-IMM
    begin
        case (opcode_i[14:12])
        3'b000: begin // ADDI
            alu_func_o = `ALU_ADD;
            src_a_o = 3'b001;
            src_b_o = 5'b00010;
        end
        3'b010: begin // SLTI
            alu_func_o = `ALU_LESS_THAN_SIGNED;
            src_a_o = 3'b001;
            src_b_o = 5'b00010;
        end
        3'b011: begin // SLTIU
            alu_func_o = `ALU_LESS_THAN;
            src_a_o = 3'b001;
            src_b_o = 5'b00010;
        end
        3'b100: begin // XORI
            alu_func_o = `ALU_XOR;
            src_a_o = 3'b001;
            src_b_o = 5'b00010;
        end
        3'b110: begin // ORI
            alu_func_o = `ALU_OR;
            src_a_o = 3'b001;
            src_b_o = 5'b00010;
        end
        3'b111: begin // ANDI
            alu_func_o = `ALU_AND;
            src_a_o = 3'b001;
            src_b_o = 5'b00010;
        end
        3'b001: if (opcode_i[31:25] == 7'b0000000) begin // SLLI
            alu_func_o = `ALU_SHIFTL;
            src_a_o = 3'b001;
            src_b_o = 5'b00100;
        end
        3'b101: begin
            case (opcode_i[31:25])
            7'b0000000: begin // SRLI
                alu_func_o = `ALU_SHIFTR;
                src_a_o = 3'b001;
                src_b_o = 5'b00100;
            end
            7'b0100000: begin // SRAI
                alu_func_o = `ALU_SHIFTR_ARITH;
                src_a_o = 3'b001;
                src_b_o = 5'b00100;
            end
            default: ;
            endcase
        end
        default: ;
        endcase
    end
    7'b0110111: src_a_o = 3'b100; // LUI: ALU_NONE forwards A
    7'b0010111: begin // AUIPC
        alu_func_o = `ALU_ADD;
        src_a_o = 3'b010;
        src_b_o = 5'b01000;
    end
    7'b1101111: begin // JAL
        alu_func_o = `ALU_ADD;
        src_a_o = 3'b010;
        src_b_o = 5'b10000;
    end
    7'b1100111: if (opcode_i[14:12] == 3'b000) begin // JALR
        alu_func_o = `ALU_ADD;
        src_a_o = 3'b010;
        src_b_o = 5'b10000;
    end
    default: ;
    endcase
end
endmodule
