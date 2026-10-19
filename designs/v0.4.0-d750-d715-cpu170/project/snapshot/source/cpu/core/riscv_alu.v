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
// 32 位纯组合 ALU：执行加减、逻辑、移位及比较，不包含指令译码或时钟寄存器。
// alu_op 来自 exec，输入为已选好的寄存器/立即数/PC；结果由 exec 在下一时钟沿寄存。
// Candidate C3: Single right barrel with input/output bit reversal for SLL
module riscv_alu(
    input [3:0] alu_op_i,
    input [31:0] alu_a_i,
    input [31:0] alu_b_i,
    output [31:0] alu_p_o
);

`include "riscv_defs.v"
reg [31:0] result_r;
reg [4:0] shift_amount_r;
integer shift_bit;
always @* begin
    shift_amount_r = 5'b0;
    for (shift_bit=0; shift_bit<5; shift_bit=shift_bit+1)
        if (alu_b_i[shift_bit] == 1'b1)
            shift_amount_r[shift_bit] = 1'b1;
end
// Retain the baseline's procedural sign-fill and signed-compare decisions.
reg shift_fill_r;
reg [31:0] signed_lt_r;
wire unsigned_lt_w = (alu_a_i < alu_b_i);
always @* begin
    shift_fill_r = 1'b0;
    if (alu_a_i[31] == 1'b1 && alu_op_i == `ALU_SHIFTR_ARITH)
        shift_fill_r = 1'b1;
    if (alu_a_i[31] != alu_b_i[31])
        signed_lt_r = alu_a_i[31] ? 32'h1 : 32'h0;
    else
        signed_lt_r = unsigned_lt_w ? 32'h1 : 32'h0;
end
wire [31:0] add_w = alu_a_i + alu_b_i;
wire [31:0] sub_w = alu_a_i - alu_b_i;
wire [31:0] and_w = alu_a_i & alu_b_i;
wire [31:0] or_w = alu_a_i | alu_b_i;
wire [31:0] xor_w = alu_a_i ^ alu_b_i;
wire [31:0] unsigned_lt_result_w = unsigned_lt_w ? 32'h1 : 32'h0;

// A single 33-bit right barrel serves SLL/SRL/SRA. Bit reversal changes
// direction without a second barrel. No state or pipeline changes.
reg shift_left_mode_r;
always @* begin
    shift_left_mode_r = 1'b0;
    case (alu_op_i)
    `ALU_SHIFTL: shift_left_mode_r = 1'b1;
    default: ;
    endcase
end
wire [31:0] reversed_a_w;
wire [31:0] reverse_shifted_w;
wire [31:0] barrel_result_w;
genvar shift_index;
generate for (shift_index=0; shift_index<32; shift_index=shift_index+1) begin: gen_reverse
    assign reversed_a_w[shift_index] = alu_a_i[31-shift_index];
    assign reverse_shifted_w[shift_index] = barrel_result_w[31-shift_index];
end endgenerate
wire [31:0] barrel_input_w = shift_left_mode_r ? reversed_a_w : alu_a_i;
wire signed [32:0] barrel_signed_input_w = {shift_fill_r, barrel_input_w};
assign barrel_result_w = barrel_signed_input_w >>> shift_amount_r;
wire [31:0] shift_left_w = reverse_shifted_w;
wire [31:0] shift_right_w = barrel_result_w;

always @* begin
    case (alu_op_i)
    `ALU_SHIFTL: result_r = shift_left_w;
    `ALU_SHIFTR, `ALU_SHIFTR_ARITH: result_r = shift_right_w;
    `ALU_ADD: result_r = add_w;
    `ALU_SUB: result_r = sub_w;
    `ALU_AND: result_r = and_w;
    `ALU_OR: result_r = or_w;
    `ALU_XOR: result_r = xor_w;
    `ALU_LESS_THAN: result_r = unsigned_lt_result_w;
    `ALU_LESS_THAN_SIGNED: result_r = signed_lt_r;
    default: result_r = alu_a_i;
    endcase
end

assign alu_p_o = result_r;
endmodule
