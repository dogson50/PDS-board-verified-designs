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

// 译码流水封装：保留指令/PC/取指异常，并调用纯组合 decoder 产生执行单元分类。
// EXTRA_DECODE_STAGE=0 为直通；为 1 时增加一个可停顿、可清空的寄存级。
module riscv_decode
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_MULDIV   = 1
    ,parameter EXTRA_DECODE_STAGE = 0
    ,parameter SHALLOW_DECODE = 0
    ,parameter ENABLE_CUSTOM_DOT4 = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // fetch_in_* 来自取指，fetch_out_accept 来自发射；accept 向前端传递背压。
    // squash_decode 表示分支/CSR 重定向，需要丢弃额外译码级中的旧路径指令。
    // 输出分类不是独立事务，其有效性始终随 fetch_out_valid 一起判断。
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           fetch_in_valid_i
    ,input  [ 31:0]  fetch_in_instr_i
    ,input  [ 31:0]  fetch_in_pc_i
    ,input           fetch_in_fault_fetch_i
    ,input           fetch_in_fault_page_i
    ,input           fetch_out_accept_i
    ,input           squash_decode_i

    // Outputs
    ,output          fetch_in_accept_o
    ,output          fetch_out_valid_o
    ,output [ 31:0]  fetch_out_instr_o
    ,output [ 31:0]  fetch_out_pc_o
    ,output          fetch_out_fault_fetch_o
    ,output          fetch_out_fault_page_o
    ,output          fetch_out_instr_exec_o
    ,output          fetch_out_instr_lsu_o
    ,output          fetch_out_instr_branch_o
    ,output          fetch_out_instr_mul_o
    ,output          fetch_out_instr_div_o
    ,output          fetch_out_instr_csr_o
    ,output          fetch_out_instr_rd_valid_o
    ,output          fetch_out_instr_invalid_o
    ,output [3:0]    fetch_out_alu_func_o
    ,output [2:0]    fetch_out_alu_src_a_o
    ,output [4:0]    fetch_out_alu_src_b_o
    ,output          fetch_out_ra_nonzero_o
    ,output          fetch_out_rb_nonzero_o
    ,output [2:0]    fetch_out_usage_o
    ,output [2:0]    fetch_out_store_width_o
);



`include "riscv_defs.v"


// Same Issue usage predicates, evaluated before the existing Decode FF.
function [2:0] instruction_usage;
    input [31:0] op;
    input [7:0] cls;
    reg sf,cr,u1,u2,ud;
    begin
        sf = (op & `INST_SFENCE_MASK) == `INST_SFENCE;
        cr = cls[1] && ((op[14:12] == 3'b001) ||
                       (op[14:12] == 3'b010) || (op[14:12] == 3'b011));
        u1 = !cls[7] && ((cls[6] && ((op & `INST_LUI_MASK) != `INST_LUI) &&
            ((op & `INST_AUIPC_MASK) != `INST_AUIPC)) || cls[5] ||
            (cls[4] && ((op & `INST_JAL_MASK) != `INST_JAL)) ||
            cls[3] || cls[2] || cr || sf);
        u2 = !cls[7] && ((cls[6] && op[6:0] == 7'b0110011) ||
            (cls[5] && !cls[0]) || (cls[4] && op[6:0] == 7'b1100011) ||
            cls[3] || cls[2] || sf);
        ud = !cls[7] && cls[0] && (|op[11:7]);
        instruction_usage = {ud,u2,u1};
    end
endfunction
wire [7:0] usage_class_w = {fetch_out_instr_invalid_o,fetch_out_instr_exec_o,
    fetch_out_instr_lsu_o,fetch_out_instr_branch_o,fetch_out_instr_mul_o,
    fetch_out_instr_div_o,fetch_out_instr_csr_o,fetch_out_instr_rd_valid_o};

wire        enable_muldiv_w     = SUPPORT_MULDIV;

//-----------------------------------------------------------------
// Extra decode stage (to improve cycle time)
//-----------------------------------------------------------------
generate
if (EXTRA_DECODE_STAGE && SHALLOW_DECODE)
begin : gen_shallow_decode
    assign fetch_out_usage_o = instruction_usage(fetch_out_instr_o, usage_class_w);
    // P7A2 D stores raw instruction plus its fault identity. Qualification
    // happens in R, after the ordinary FF. Preserve raw bits even when a fault
    // is X/Z: decoding a ternary-merged opcode is not four-state equivalent
    // to qualifying already-decoded raw controls with the same fault.
    reg [66:0] buffer_q;
    wire [31:0] raw_opcode_w;
    wire fetch_fault_w = fetch_out_fault_page_o | fetch_out_fault_fetch_o;
    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
        buffer_q <= 67'b0;
    else if (squash_decode_i)
        buffer_q <= 67'b0;
    else if (fetch_out_accept_i || !fetch_out_valid_o)
        buffer_q <= {fetch_in_valid_i, fetch_in_fault_page_i,
                     fetch_in_fault_fetch_i, fetch_in_instr_i, fetch_in_pc_i};

    assign {fetch_out_valid_o, fetch_out_fault_page_o,
            fetch_out_fault_fetch_o, raw_opcode_w, fetch_out_pc_o} = buffer_q;
    assign fetch_out_instr_o = fetch_fault_w ? 32'b0 : raw_opcode_w;
    assign fetch_in_accept_o = fetch_out_accept_i;
    assign fetch_out_ra_nonzero_o = (fetch_out_instr_o[19:15] != 5'b0);
    assign fetch_out_rb_nonzero_o = (fetch_out_instr_o[24:20] != 5'b0);
    assign fetch_out_store_width_o = {
        ((fetch_out_instr_o & `INST_SW_MASK) == `INST_SW),
        ((fetch_out_instr_o & `INST_SH_MASK) == `INST_SH),
        ((fetch_out_instr_o & `INST_SB_MASK) == `INST_SB)
    };
    wire [23:0] decode_terms_raw_w;
    wire [23:0] decode_terms_q = fetch_fault_w ? 24'b0 : decode_terms_raw_w;
    wire [7:0] class_q;
    riscv_decode_terms u_terms
    (
        .opcode_i(raw_opcode_w), .terms_o(decode_terms_raw_w)
    );
    // Reconstruct complete classes after the partial-match registers. The
    // terms are tied to the same buffered opcode, PC, valid and fault record.
    wire exec_terms_w = decode_terms_q[3] | decode_terms_q[4] |
        (decode_terms_q[5] & decode_terms_q[0]) |
        (decode_terms_q[6] & (decode_terms_q[0] | decode_terms_q[1])) |
        (decode_terms_q[7] & decode_terms_q[0]) |
        (decode_terms_q[8] & decode_terms_q[1]);
    wire load_terms_w = decode_terms_q[9];
    wire store_terms_w = decode_terms_q[10];
    wire branch_terms_w = decode_terms_q[11] | decode_terms_q[12] | decode_terms_q[13];
    wire m_any_terms_w = decode_terms_q[7] & decode_terms_q[2];
    wire mul_terms_w = decode_terms_q[14] & decode_terms_q[2];
    wire div_terms_w = decode_terms_q[15] & decode_terms_q[2];
    wire csr_reg_terms_w = decode_terms_q[16];
    wire fence_terms_w = decode_terms_q[17];
    wire dot4_terms_w = (ENABLE_CUSTOM_DOT4 != 0) && enable_muldiv_w &&
                       decode_terms_q[18] && decode_terms_q[0];
    wire system_terms_w = |decode_terms_q[23:19];
    wire legal_terms_w = exec_terms_w | load_terms_w | store_terms_w |
        branch_terms_w | csr_reg_terms_w | system_terms_w | fence_terms_w |
        dot4_terms_w | (enable_muldiv_w & m_any_terms_w);
    wire invalid_terms_w = fetch_out_valid_o && ~legal_terms_w;
    assign class_q = {
        invalid_terms_w,
        exec_terms_w,
        load_terms_w | store_terms_w,
        branch_terms_w,
        enable_muldiv_w && (dot4_terms_w | mul_terms_w),
        enable_muldiv_w && div_terms_w,
        system_terms_w | csr_reg_terms_w | fence_terms_w | invalid_terms_w |
            (fetch_out_fault_fetch_o | fetch_out_fault_page_o),
        dot4_terms_w | decode_terms_q[12] | decode_terms_q[13] |
            exec_terms_w | load_terms_w | m_any_terms_w | csr_reg_terms_w
    };

    // The post-buffer decoder sees the same held/reset/squashed record.
    // No class state can become misaligned with opcode, valid, PC or faults.
    assign {fetch_out_instr_invalid_o, fetch_out_instr_exec_o,
            fetch_out_instr_lsu_o, fetch_out_instr_branch_o,
            fetch_out_instr_mul_o, fetch_out_instr_div_o,
            fetch_out_instr_csr_o, fetch_out_instr_rd_valid_o} = class_q;

    wire [3:0] alu_func_raw_w;
    wire [2:0] alu_src_a_raw_w;
    wire [4:0] alu_src_b_raw_w;
    wire [11:0] alu_ctrl_raw_w = {alu_func_raw_w, alu_src_a_raw_w, alu_src_b_raw_w};
    riscv_alu_controls u_alu_controls
    (
        .opcode_i(raw_opcode_w), .alu_func_o(alu_func_raw_w),
        .src_a_o(alu_src_a_raw_w), .src_b_o(alu_src_b_raw_w)
    );
    assign {fetch_out_alu_func_o, fetch_out_alu_src_a_o, fetch_out_alu_src_b_o} =
        fetch_fault_w ? {`ALU_NONE,8'b0} : alu_ctrl_raw_w;
end
else if (EXTRA_DECODE_STAGE)
begin
    // 取指异常时把指令编码置 0，并保留错误标志供 CSR 路径处理，避免执行错误数据。
    // buffer 的 67 位包含 valid、两种错误、32 位指令和 32 位 PC。
    wire [31:0] fetch_in_instr_w = (fetch_in_fault_page_i | fetch_in_fault_fetch_i) ? 32'b0 : fetch_in_instr_i;
    reg [66:0]  buffer_q;
    // Exact store-width matches of the same fault-zeroed opcode record.
    // Ordinary == preserves X; capture invalid/bubble words without qualification.
    reg [2:0] store_width_q;
    wire [2:0] store_width_in_w = {
        ((fetch_in_instr_w & `INST_SW_MASK) == `INST_SW),
        ((fetch_in_instr_w & `INST_SH_MASK) == `INST_SH),
        ((fetch_in_instr_w & `INST_SB_MASK) == `INST_SB)
    };
    // The two flags describe the exact same held fault-zero opcode record.
    // Capture even invalid/empty words; validity does not qualify x0 semantics.
    reg [1:0] operand_nonzero_q;
    wire [1:0] operand_nonzero_in_w = {
        (fetch_in_instr_w[19:15] != 5'b0),
        (fetch_in_instr_w[24:20] != 5'b0)
    };
    // Classification is a pure function of the existing buffered opcode,
    // valid and fault record. Static ISA parameters commute with this buffer:
    // derive the same eight bits after the boundary, without another cycle.
    // On a known fetch fault the opcode buffer is zero, which gives exactly
    // {valid,5'b0,1'b1,1'b0}; reset/squash yields the all-zero class bundle.
    reg [2:0] usage_q;
    assign fetch_out_usage_o = usage_q;
    reg [7:0] class_q;
    wire [7:0] class_in_w;
    wire fetch_fault_w = fetch_in_fault_page_i | fetch_in_fault_fetch_i;

    // Only shallow family/field matches cross this existing register boundary.
    wire [23:0] decode_terms_raw_w;
    wire [23:0] decode_terms_in_w = fetch_fault_w ? 24'b0 : decode_terms_raw_w;
    riscv_decode_terms u_decode_terms
    (
        .opcode_i(fetch_in_instr_i),
        .terms_o(decode_terms_raw_w)
    );

    // Decode raw opcode before the existing register boundary, then qualify
    // the 12 control bits on a known fault. The opcode buffer keeps its
    // existing 32-bit zero-on-fault behavior. Invalid/bubble opcode is still
    // decoded, since exec computes its idle result independent of valid.
    wire [3:0] alu_func_raw_w;
    wire [2:0] alu_src_a_raw_w;
    wire [4:0] alu_src_b_raw_w;
    wire [11:0] alu_ctrl_raw_w = {alu_func_raw_w, alu_src_a_raw_w, alu_src_b_raw_w};
    wire [11:0] alu_ctrl_in_w = fetch_fault_w ? {`ALU_NONE,8'b0} : alu_ctrl_raw_w;
    reg [11:0] alu_ctrl_q;
    riscv_alu_controls u_alu_controls
    (
        .opcode_i(fetch_in_instr_i),
        .alu_func_o(alu_func_raw_w),
        .src_a_o(alu_src_a_raw_w),
        .src_b_o(alu_src_b_raw_w)
    );


    // P7F3: reconstruct classes from fault-qualified input terms before D.
    // The mandatory F response FF isolates this work from ICache RAM output.
    wire exec_terms_w = decode_terms_in_w[3] | decode_terms_in_w[4] |
        (decode_terms_in_w[5] & decode_terms_in_w[0]) |
        (decode_terms_in_w[6] & (decode_terms_in_w[0] | decode_terms_in_w[1])) |
        (decode_terms_in_w[7] & decode_terms_in_w[0]) |
        (decode_terms_in_w[8] & decode_terms_in_w[1]);
    wire load_terms_w = decode_terms_in_w[9];
    wire store_terms_w = decode_terms_in_w[10];
    wire branch_terms_w = decode_terms_in_w[11] | decode_terms_in_w[12] | decode_terms_in_w[13];
    wire m_any_terms_w = decode_terms_in_w[7] & decode_terms_in_w[2];
    wire mul_terms_w = decode_terms_in_w[14] & decode_terms_in_w[2];
    wire div_terms_w = decode_terms_in_w[15] & decode_terms_in_w[2];
    wire csr_reg_terms_w = decode_terms_in_w[16];
    wire fence_terms_w = decode_terms_in_w[17];
    wire dot4_terms_w = (ENABLE_CUSTOM_DOT4 != 0) && enable_muldiv_w &&
                       decode_terms_in_w[18] && decode_terms_in_w[0];
    wire system_terms_w = |decode_terms_in_w[23:19];
    wire legal_terms_w = exec_terms_w | load_terms_w | store_terms_w |
        branch_terms_w | csr_reg_terms_w | system_terms_w | fence_terms_w |
        dot4_terms_w | (enable_muldiv_w & m_any_terms_w);
    wire invalid_terms_w = fetch_in_valid_i && ~legal_terms_w;
    assign class_in_w = {
        invalid_terms_w,
        exec_terms_w,
        load_terms_w | store_terms_w,
        branch_terms_w,
        enable_muldiv_w && (dot4_terms_w | mul_terms_w),
        enable_muldiv_w && div_terms_w,
        system_terms_w | csr_reg_terms_w | fence_terms_w | invalid_terms_w |
            (fetch_in_fault_fetch_i | fetch_in_fault_page_i),
        dot4_terms_w | decode_terms_in_w[12] | decode_terms_in_w[13] |
            exec_terms_w | load_terms_w | m_any_terms_w | csr_reg_terms_w
    };

    // 更新优先级为复位、重定向清空、下游接收/当前无有效指令；背压且已有指令时保持。
    // 本实现 in_accept 直接等于 out_accept，不额外用空 buffer 生成 accept。
    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
    begin
        buffer_q <= 67'b0;
        store_width_q <= 3'b0;
        operand_nonzero_q <= 2'b0;
        class_q <= 8'b0;
        usage_q <= 3'b0;
        alu_ctrl_q <= {`ALU_NONE,8'b0};
    end
    else if (squash_decode_i)
    begin
        buffer_q <= 67'b0;
        store_width_q <= 3'b0;
        operand_nonzero_q <= 2'b0;
        class_q <= 8'b0;
        usage_q <= 3'b0;
        alu_ctrl_q <= {`ALU_NONE,8'b0};
    end
    else if (fetch_out_accept_i || !fetch_out_valid_o)
    begin
        buffer_q <= {fetch_in_valid_i, fetch_in_fault_page_i, fetch_in_fault_fetch_i, fetch_in_instr_w, fetch_in_pc_i};
        store_width_q <= store_width_in_w;
        operand_nonzero_q <= operand_nonzero_in_w;
        class_q <= class_in_w;
        usage_q <= instruction_usage(fetch_in_instr_w, class_in_w);
        alu_ctrl_q <= alu_ctrl_in_w;
    end

    assign {fetch_out_valid_o,
            fetch_out_fault_page_o,
            fetch_out_fault_fetch_o,
            fetch_out_instr_o,
            fetch_out_pc_o} = buffer_q;

    assign {fetch_out_ra_nonzero_o, fetch_out_rb_nonzero_o} = operand_nonzero_q;
    assign fetch_out_store_width_o = store_width_q;

    // The post-buffer decoder sees the same held/reset/squashed record.
    // No class state can become misaligned with opcode, valid, PC or faults.
    assign {fetch_out_instr_invalid_o, fetch_out_instr_exec_o,
            fetch_out_instr_lsu_o, fetch_out_instr_branch_o,
            fetch_out_instr_mul_o, fetch_out_instr_div_o,
            fetch_out_instr_csr_o, fetch_out_instr_rd_valid_o} = class_q;

    assign {fetch_out_alu_func_o, fetch_out_alu_src_a_o, fetch_out_alu_src_b_o} = alu_ctrl_q;

    assign fetch_in_accept_o        = fetch_out_accept_i;
end
//-----------------------------------------------------------------
// Straight through decode
//-----------------------------------------------------------------
else
begin
    assign fetch_out_usage_o = instruction_usage(fetch_out_instr_o, usage_class_w);
    // 直通配置不增加寄存状态；指令、PC、valid、异常和 accept 均在本级组合传递。
    // squash_decode 不在此分支另设寄存清空，旧路径屏蔽由 fetch/issue 完成。
    wire [31:0] fetch_in_instr_w = (fetch_in_fault_page_i | fetch_in_fault_fetch_i) ? 32'b0 : fetch_in_instr_i;

    riscv_decoder #(.ENABLE_CUSTOM_DOT4(ENABLE_CUSTOM_DOT4))
    u_dec
    (
         .valid_i(fetch_in_valid_i)
        ,.fetch_fault_i(fetch_in_fault_fetch_i | fetch_in_fault_page_i)
        ,.enable_muldiv_i(enable_muldiv_w)
        ,.opcode_i(fetch_out_instr_o)

        ,.invalid_o(fetch_out_instr_invalid_o)
        ,.exec_o(fetch_out_instr_exec_o)
        ,.lsu_o(fetch_out_instr_lsu_o)
        ,.branch_o(fetch_out_instr_branch_o)
        ,.mul_o(fetch_out_instr_mul_o)
        ,.div_o(fetch_out_instr_div_o)
        ,.csr_o(fetch_out_instr_csr_o)
        ,.rd_valid_o(fetch_out_instr_rd_valid_o)
    );

    // Outputs
    assign fetch_out_valid_o        = fetch_in_valid_i;
    assign fetch_out_pc_o           = fetch_in_pc_i;
    assign fetch_out_instr_o        = fetch_in_instr_w;
    assign fetch_out_store_width_o = {
        ((fetch_out_instr_o & `INST_SW_MASK) == `INST_SW),
        ((fetch_out_instr_o & `INST_SH_MASK) == `INST_SH),
        ((fetch_out_instr_o & `INST_SB_MASK) == `INST_SB)
    };
    assign fetch_out_ra_nonzero_o    = (fetch_out_instr_o[19:15] != 5'b0);
    assign fetch_out_rb_nonzero_o    = (fetch_out_instr_o[24:20] != 5'b0);
    assign fetch_out_fault_page_o   = fetch_in_fault_page_i;
    assign fetch_out_fault_fetch_o  = fetch_in_fault_fetch_i;

    // Straight-through exec retains the legacy combinational opcode case.
    assign fetch_out_alu_func_o  = `ALU_NONE;
    assign fetch_out_alu_src_a_o = 3'b0;
    assign fetch_out_alu_src_b_o = 5'b0;

    assign fetch_in_accept_o        = fetch_out_accept_i;
end
endgenerate


endmodule

// Shallow partial-match helper embedded in this existing source input.
module riscv_decode_terms(input [31:0] opcode_i, output [23:0] terms_o);
wire [6:0] op = opcode_i[6:0];
wire [2:0] f3 = opcode_i[14:12];
wire [6:0] f7 = opcode_i[31:25];
wire f3_0 = f3 == 3'd0;
wire f3_1 = f3 == 3'd1;
wire f3_2 = f3 == 3'd2;
wire f3_3 = f3 == 3'd3;
wire f3_4 = f3 == 3'd4;
wire f3_5 = f3 == 3'd5;
wire f3_6 = f3 == 3'd6;
wire f3_7 = f3 == 3'd7;
// Explicit equality OR retains X/Z funct3 propagation; no constant1.
wire f3_any = f3_0 | f3_1 | f3_2 | f3_3 | f3_4 | f3_5 | f3_6 | f3_7;
wire op_imm = op == 7'h13;
wire op_reg = op == 7'h33;
// Terms0..2 funct7,3 LUI/AUIPC,4..6 IMM,7..8 REG,9..10 LOAD/STORE,
// 11..13 BRANCH/JAL/JALR,14..15 MUL/DIV format,16 CSR-reg,17 FENCE,
// 18 DOT4 base,19..23 independent exact ECALL/EBREAK/ERET/WFI/SFENCE masks.
// All five legacy SYSTEM masks include opcode[6:0] in full. Distributing
// op_system through the old OR of masked residual comparisons preserves
// each equality, including known mismatch/X/Z behavior.
assign terms_o[0] = f7 == 7'h00;
assign terms_o[1] = f7 == 7'h20;
assign terms_o[2] = f7 == 7'h01;
assign terms_o[3] = (op == 7'h37) | (op == 7'h17);
assign terms_o[4] = op_imm & (f3_0 | f3_2 | f3_3 | f3_4 | f3_6 | f3_7);
assign terms_o[5] = op_imm & f3_1;
assign terms_o[6] = op_imm & f3_5;
assign terms_o[7] = op_reg & f3_any;
assign terms_o[8] = op_reg & (f3_0 | f3_5);
assign terms_o[9] = (op == 7'h03) & (f3_0 | f3_1 | f3_2 | f3_4 | f3_5 | f3_6);
assign terms_o[10] = (op == 7'h23) & (f3_0 | f3_1 | f3_2);
assign terms_o[11] = (op == 7'h63) & (f3_0 | f3_1 | f3_4 | f3_5 | f3_6 | f3_7);
assign terms_o[12] = op == 7'h6f;
assign terms_o[13] = (op == 7'h67) & f3_0;
assign terms_o[14] = op_reg & (f3_0 | f3_1 | f3_2 | f3_3);
assign terms_o[15] = op_reg & (f3_4 | f3_5 | f3_6 | f3_7);
assign terms_o[16] = (op == 7'h73) & (f3_1 | f3_2 | f3_3 | f3_5 | f3_6 | f3_7);
assign terms_o[17] = (op == 7'h0f) & (f3_0 | f3_1);
assign terms_o[18] = (op == 7'h0b) & f3_0;
assign terms_o[19] = (opcode_i & `INST_ECALL_MASK) == `INST_ECALL;
assign terms_o[20] = (opcode_i & `INST_EBREAK_MASK) == `INST_EBREAK;
assign terms_o[21] = (opcode_i & `INST_ERET_MASK) == `INST_ERET;
assign terms_o[22] = (opcode_i & `INST_WFI_MASK) == `INST_WFI;
assign terms_o[23] = (opcode_i & `INST_SFENCE_MASK) == `INST_SFENCE;
endmodule
