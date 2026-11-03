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
`include "riscv_defs.v"

// 纯组合指令分类器：按 riscv_defs 中的 opcode/mask 识别指令，不读取寄存器或推进流水。
// 输出 exec/lsu/branch/mul/div/csr 供 issue 决定通路，rd_valid 表示此类指令具有目的寄存器。
// 多数分类输出未用 valid 门控，使用者必须同时检查所属指令的有效位。
module riscv_decoder
#(parameter ENABLE_CUSTOM_DOT4 = 0)
(
    // valid_i 限制非法指令判断；fetch_fault_i 使取指异常进入 CSR 异常处理通路。
    // enable_muldiv_i 控制 M 扩展合法性，ENABLE_CUSTOM_DOT4 还需同时开启才能识别 DOT4。
     input                        valid_i
    ,input                        fetch_fault_i
    ,input                        enable_muldiv_i
    ,input  [31:0]                opcode_i

    ,output                       invalid_o
    ,output                       exec_o
    ,output                       lsu_o
    ,output                       branch_o
    ,output                       mul_o
    ,output                       div_o
    ,output                       csr_o
    ,output                       rd_valid_o
);

// Factor the same mask comparisons into opcode families. Do not broaden
// legal encodings or qualify class outputs with valid: only invalid is gated.
// Explicit equality ORs retain the reference's four-state X/Z behavior even
// when a two-state synthesis optimizer removes a fully covered field.
wire [6:0] op = opcode_i[6:0];
wire [2:0] f3 = opcode_i[14:12];
wire [6:0] f7 = opcode_i[31:25];
wire op_imm = op == 7'h13;
wire op_reg = op == 7'h33;
wire op_load = op == 7'h03;
wire op_store = op == 7'h23;
wire op_branch = op == 7'h63;
wire op_jal = op == 7'h6f;
wire op_jalr = op == 7'h67;
wire op_lui = op == 7'h37;
wire op_auipc = op == 7'h17;
wire op_system = op == 7'h73;
wire op_fence = op == 7'h0f;
wire f7_zero = f7 == 7'h00;
wire f7_sub = f7 == 7'h20;
wire f7_muldiv = f7 == 7'h01;
wire f3_0 = f3 == 3'd0;
wire f3_1 = f3 == 3'd1;
wire f3_2 = f3 == 3'd2;
wire f3_3 = f3 == 3'd3;
wire f3_4 = f3 == 3'd4;
wire f3_5 = f3 == 3'd5;
wire f3_6 = f3 == 3'd6;
wire f3_7 = f3 == 3'd7;
wire f3_any = f3_0 | f3_1 | f3_2 | f3_3 | f3_4 | f3_5 | f3_6 | f3_7;
wire f3_mul = f3_0 | f3_1 | f3_2 | f3_3;
wire f3_div = f3_4 | f3_5 | f3_6 | f3_7;
wire imm_legal = f3_0 | f3_2 | f3_3 | f3_4 | f3_6 | f3_7 |
                 (f3_1 & f7_zero) | (f3_5 & (f7_zero | f7_sub));
wire reg_legal = (f7_zero & f3_any) | (f7_sub & (f3_0 | f3_5));
wire exec_w = op_lui | op_auipc | (op_imm & imm_legal) | (op_reg & reg_legal);
wire load_w = op_load & (f3_0 | f3_1 | f3_2 | f3_4 | f3_5 | f3_6);
wire store_w = op_store & (f3_0 | f3_1 | f3_2);
wire jalr_w = op_jalr & f3_0;
wire branch_w = op_jal | jalr_w |
                (op_branch & (f3_0 | f3_1 | f3_4 | f3_5 | f3_6 | f3_7));
wire mul_w = op_reg & f7_muldiv & f3_mul;
wire div_w = op_reg & f7_muldiv & f3_div;
wire m_any_w = op_reg & f7_muldiv & f3_any;
wire dot4_w = (ENABLE_CUSTOM_DOT4 != 0) && enable_muldiv_i &&
               (op == 7'h0b) && f7_zero && f3_0;
wire csr_reg_w = op_system & (f3_1 | f3_2 | f3_3 | f3_5 | f3_6 | f3_7);
// Keep exact legacy masks on the remaining SYSTEM fields, including ERET's
// privilege don't-cares, WFI's funct3 don't-cares, and SFENCE's rs fields.
wire system_control_w = op_system &
    (((opcode_i & (`INST_ECALL_MASK  & 32'hffffff80)) == (`INST_ECALL  & 32'hffffff80)) |
     ((opcode_i & (`INST_EBREAK_MASK & 32'hffffff80)) == (`INST_EBREAK & 32'hffffff80)) |
     ((opcode_i & (`INST_ERET_MASK   & 32'hffffff80)) == (`INST_ERET   & 32'hffffff80)) |
     ((opcode_i & (`INST_WFI_MASK    & 32'hffffff80)) == (`INST_WFI    & 32'hffffff80)) |
     ((opcode_i & (`INST_SFENCE_MASK & 32'hffffff80)) == (`INST_SFENCE & 32'hffffff80)));
wire fence_w = op_fence & (f3_0 | f3_1);
wire legal_w = exec_w | load_w | store_w | branch_w | csr_reg_w |
               system_control_w | fence_w | dot4_w |
               (enable_muldiv_i & m_any_w);
wire invalid_w = valid_i && ~legal_w;
assign invalid_o = invalid_w;
assign exec_o = exec_w;
assign lsu_o = load_w | store_w;
assign branch_o = branch_w;
assign mul_o = enable_muldiv_i && (dot4_w | mul_w);
assign div_o = enable_muldiv_i && div_w;
assign csr_o = system_control_w | csr_reg_w | fence_w | invalid_w | fetch_fault_i;
// rd_valid is a format property. In the reference, all M opcodes mark an rd
// even when the M extension is disabled; preserve that intentional distinction.
assign rd_valid_o = dot4_w | op_jal | jalr_w | exec_w | load_w | m_any_w | csr_reg_w;
endmodule
