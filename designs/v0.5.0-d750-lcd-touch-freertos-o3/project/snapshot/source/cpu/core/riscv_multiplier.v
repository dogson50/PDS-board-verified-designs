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

// RV32 M 扩展乘法单元：实现 MUL/MULH/MULHSU/MULHU，并提供可选的自定义 DOT4。
// 采用固定流水级数；本接口没有独立 valid 输出，结果归属和写回使能由发射流水线跟踪。
// hold_i 同时冻结操作数与结果流水寄存器，避免暂停期间结果和指令控制错位。
// ENABLE_CUSTOM_DOT4 默认关闭，当前封装没有启用；它不是未来 NPU 的专用接口。
module riscv_multiplier
#(
     parameter ENABLE_CUSTOM_DOT4 = 0
    // Split the 33x33 signed operation into four 17x17 partial products.
    // The partial products stay in parallel and are summed before the
    // existing E2 result register; this keeps the architectural latency
    // unchanged while allowing the mapper to use smaller APM/DSP blocks.
    ,parameter USE_PARTIAL_MULTIPLIER = 0
    ,parameter MUL_REDUCE_AT_WB = 0
)
(
    // Inputs
    // opcode_opcode_i 选择乘法形式，ra/rb 是 32 位操作数；只在 valid 且无 hold 时接收。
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

    // Outputs
    // writeback_value_o 是固定流水延迟后的结果；writeback_e1_value_o 是早期旁路值，
    // 上层只有在配置/流水控制允许时才可用于解决相关指令的数据依赖。
    ,output [ 31:0]  writeback_value_o
    ,output [ 31:0]  writeback_e1_value_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "riscv_defs.v"

// 当前选择两级结果路径：E1 锁存操作数，E2 锁存结果；三级选项再加 E3 寄存器。
// 修改级数必须同时核对发射/旁路时序，不能仅凭模块局部参数改变核心延迟。
localparam MULT_STAGES = 2; // 2 or 3

//-------------------------------------------------------------
// Registers / Wires
//-------------------------------------------------------------
wire [31:0]  result_e2_q;
reg  [31:0]  result_e3_q;

reg [32:0]   operand_a_e1_q;
reg [32:0]   operand_b_e1_q;
reg          mulhi_sel_e1_q;
reg          valid_e1_q;

//-------------------------------------------------------------
// Multiplier
//-------------------------------------------------------------
wire [64:0]  mult_result_w;
wire [65:0]  reduction_sum_w;
wire [65:0]  reduction_carry_w;
reg  [32:0]  operand_b_r;
reg  [32:0]  operand_a_r;
reg  [31:0]  result_r;

wire dot4_inst_w = (ENABLE_CUSTOM_DOT4 != 0) &&
                  ((opcode_opcode_i & 32'hfe00707f) == 32'h0000000b);
wire mult_inst_w    = dot4_inst_w || ((opcode_opcode_i & `INST_MUL_MASK) == `INST_MUL) ||
                      ((opcode_opcode_i & `INST_MULH_MASK) == `INST_MULH)      ||
                      ((opcode_opcode_i & `INST_MULHSU_MASK) == `INST_MULHSU)  ||
                      ((opcode_opcode_i & `INST_MULHU_MASK) == `INST_MULHU);


// 用第 33 位统一表达有符号/无符号操作数：MULH 两端符号扩展，MULHSU 仅 A 符号扩展，
// MULHU 两端补零。MUL 只取低 32 位，按模 2**32 运算与有无符号解释无关。
// 扩展后的乘积保留低 64 位即可选择所需高/低 word；整数溢出不产生异常。
always @ *
begin
    if ((opcode_opcode_i & `INST_MULHSU_MASK) == `INST_MULHSU)
        operand_a_r = {opcode_ra_operand_i[31], opcode_ra_operand_i[31:0]};
    else if ((opcode_opcode_i & `INST_MULH_MASK) == `INST_MULH)
        operand_a_r = {opcode_ra_operand_i[31], opcode_ra_operand_i[31:0]};
    else // MULHU || MUL
        operand_a_r = {1'b0, opcode_ra_operand_i[31:0]};
end

always @ *
begin
    if ((opcode_opcode_i & `INST_MULHSU_MASK) == `INST_MULHSU)
        operand_b_r = {1'b0, opcode_rb_operand_i[31:0]};
    else if ((opcode_opcode_i & `INST_MULH_MASK) == `INST_MULH)
        operand_b_r = {opcode_rb_operand_i[31], opcode_rb_operand_i[31:0]};
    else // MULHU || MUL
        operand_b_r = {1'b0, opcode_rb_operand_i[31:0]};
end


// Pipeline flops for multiplier
// 暂停优先保持旧操作数；非乘法周期清零操作数，避免无效指令形成伪结果活动。
// mulhi_sel_e1_q 与操作数同行，保证 MUL/MULH 连续发射时高低半部选择不串位。
always @(posedge clk_i or posedge rst_i)
if (rst_i)
begin
    operand_a_e1_q <= 33'b0;
    operand_b_e1_q <= 33'b0;
    mulhi_sel_e1_q <= 1'b0;
    valid_e1_q <= 1'b0;
end
else if (hold_i)
    ;
else
begin
    // Capture operands without the late opcode-valid zero mux. Keep the
    // original qualification in one held E1 valid bit; mask both outputs
    // at the existing result selection boundary, before the E2 register.
    operand_a_e1_q <= operand_a_r;
    operand_b_e1_q <= operand_b_r;
    mulhi_sel_e1_q <= ~((opcode_opcode_i & `INST_MUL_MASK) == `INST_MUL);
    valid_e1_q <= opcode_valid_i && mult_inst_w;
end

generate
if (USE_PARTIAL_MULTIPLIER == 0)
begin : gen_full_multiplier
    assign reduction_sum_w = 66'b0;
    assign reduction_carry_w = 66'b0;
    // Reference implementation.  PDS normally maps this operator to a
    // cascaded group of dedicated APM/DSP arithmetic blocks.
    assign mult_result_w = {{ 32 {operand_a_e1_q[32]}}, operand_a_e1_q} *
                           {{ 32 {operand_b_e1_q[32]}}, operand_b_e1_q};
end
else
begin : gen_partial_multiplier
    // a = a_lo + 2^16*a_hi and b = b_lo + 2^16*b_hi.
    // The low halves are unsigned; the 17-bit high halves retain the sign.
    // Four parallel 17x17 products avoid the long 33x33 APM cascade.
    wire [15:0] a_lo_w;
    wire [15:0] b_lo_w;
    wire signed [16:0] a_hi_w;
    wire signed [16:0] b_hi_w;
    wire signed [16:0] a_lo_s_w;
    wire signed [16:0] b_lo_s_w;
    wire signed [33:0] pp00_w;
    wire signed [33:0] pp01_w;
    wire signed [33:0] pp10_w;
    wire signed [33:0] pp11_w;
    wire signed [65:0] pp00_ext_w;
    wire signed [65:0] pp01_ext_w;
    wire signed [65:0] pp10_ext_w;
    wire signed [65:0] pp11_ext_w;
    wire signed [65:0] product_partial_w;

    assign a_lo_w = operand_a_e1_q[15:0];
    assign b_lo_w = operand_b_e1_q[15:0];
    assign a_hi_w = $signed(operand_a_e1_q[32:16]);
    assign b_hi_w = $signed(operand_b_e1_q[32:16]);
    assign a_lo_s_w = $signed({1'b0, a_lo_w});
    assign b_lo_s_w = $signed({1'b0, b_lo_w});

    assign pp00_w = a_lo_s_w * b_lo_s_w;
    assign pp01_w = a_hi_w * b_lo_s_w;
    assign pp10_w = a_lo_s_w * b_hi_w;
    assign pp11_w = a_hi_w * b_hi_w;

    assign pp00_ext_w = {{32{pp00_w[33]}}, pp00_w};
    assign pp01_ext_w = {{32{pp01_w[33]}}, pp01_w};
    assign pp10_ext_w = {{32{pp10_w[33]}}, pp10_w};
    assign pp11_ext_w = {{32{pp11_w[33]}}, pp11_w};

    // Each low-half product is unsigned 16x16, so pp00[33:32] is zero
    // for every binary operand. Its low32 and pp11 shifted32 do not overlap.
    // Retain all 66 modulo-product bits and signed cross-product extension.
    wire [65:0] csa_row0_w = {pp11_w, pp00_w[31:0]};
    wire [65:0] csa_row1_w = { {16{pp01_w[33]}}, pp01_w, 16'b0 };
    wire [65:0] csa_row2_w = { {16{pp10_w[33]}}, pp10_w, 16'b0 };
    wire [65:0] csa_sum_w = csa_row0_w ^ csa_row1_w ^ csa_row2_w;
    wire [65:0] csa_carry_w = ((csa_row0_w & csa_row1_w) |
                              (csa_row0_w & csa_row2_w) |
                              (csa_row1_w & csa_row2_w)) << 1;

    assign reduction_sum_w = csa_sum_w;
    assign reduction_carry_w = csa_carry_w;

    // Parallel carry-select halves shorten the final carry chain. Keep only
    // the two high results so resource sharing cannot freely replace both
    // with one late-carry high adder (ADS UG990102 8.2.12 syn_keep).
    wire [32:0] product_low_sum_w = {1'b0, csa_sum_w[31:0]} +
                                   {1'b0, csa_carry_w[31:0]};
    wire [33:0] product_high_c0_w /* synthesis syn_keep=1 */ =
        csa_sum_w[65:32] + csa_carry_w[65:32];
    wire [33:0] product_high_c1_w /* synthesis syn_keep=1 */ =
        csa_sum_w[65:32] + csa_carry_w[65:32] + 34'd1;
    wire [65:0] product_carry_select_w =
        { product_low_sum_w[32] ? product_high_c1_w : product_high_c0_w,
          product_low_sum_w[31:0] };

    // The original full-width arithmetic poisons every product bit on any
    // unknown operand. CSA/concatenation alone would preserve some known low
    // bits. This ordinary full-width +0 restores the original IEEE four-state
    // arithmetic semantics, while being a binary hardware identity. There
    // are no simulation-only directives or changes to hold/latency/valid.
    assign product_partial_w = product_carry_select_w + 66'd0;
    assign mult_result_w = product_partial_w[64:0];
end
endgenerate

// Optional custom-0 DOT4 shares the existing MUL latency, hold and bypass.
// Accumulation uses a normal ADD, preserving the two-read-port register file.
// DOT4 使用 custom-0 编码，将两端各四个有符号 int8 lane 对应相乘后求和。
// 16 位积、17 位局部和、18 位总和均显式符号扩展，最终扩展到 32 位。
// 这里仅计算点积，不隐含累加寄存器；软件需要另外执行 ADD 来完成累加。
wire [31:0] dot4_result_w;
reg dot4_e1_q;
always @(posedge clk_i or posedge rst_i)
if (rst_i)
    dot4_e1_q <= 1'b0;
else if (!hold_i)
    dot4_e1_q <= opcode_valid_i && dot4_inst_w;
generate
if (ENABLE_CUSTOM_DOT4 != 0) begin: g_dot4
    wire signed [15:0] p0 = $signed(operand_a_e1_q[7:0]) * $signed(operand_b_e1_q[7:0]);
    wire signed [15:0] p1 = $signed(operand_a_e1_q[15:8]) * $signed(operand_b_e1_q[15:8]);
    wire signed [15:0] p2 = $signed(operand_a_e1_q[23:16]) * $signed(operand_b_e1_q[23:16]);
    wire signed [15:0] p3 = $signed(operand_a_e1_q[31:24]) * $signed(operand_b_e1_q[31:24]);
    wire signed [16:0] s0 = {p0[15], p0} + {p1[15], p1};
    wire signed [16:0] s1 = {p2[15], p2} + {p3[15], p3};
    wire signed [17:0] sum = {s0[16], s0} + {s1[16], s1};
    assign dot4_result_w = {{14{sum[17]}}, sum};
end else begin: g_no_dot4
    assign dot4_result_w = 32'b0;
end
endgenerate

// 结果选择与寄存器推进都使用同一 E1 控制；E1 旁路是组合输出，暂停时操作数保持。
// 当前最终写回选择 E2，E3 虽存在但只有 MULT_STAGES=3 时才成为出口。
always @ *
begin
    result_r = valid_e1_q ? (dot4_e1_q ? dot4_result_w :
               mulhi_sel_e1_q ? mult_result_w[63:32] : mult_result_w[31:0]) :
               32'b0;
end

generate
if ((MUL_REDUCE_AT_WB != 0) && (USE_PARTIAL_MULTIPLIER != 0))
begin : gen_reduce_at_wb
    // Preserve logical E2 result values; move only the physical carry boundary.
    // The existing pipe_ctrl WB register captures this sum with its E2 identity.
    // The core disables E1/E2 MUL bypass in this opt-in mode. There is no new
    // WB result register, commit cycle or output payload mux.
    reg [65:0] sum_e2_q;
    reg [65:0] carry_e2_q;
    reg valid_e2_q;
    reg mulhi_e2_q;
    reg dot4_e2_sel_q;
    reg [31:0] dot4_result_e2_q;
    wire [65:0] product_e2_w = (sum_e2_q + carry_e2_q) + 66'd0;
    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
    begin
        sum_e2_q <= 66'b0;
        carry_e2_q <= 66'b0;
        valid_e2_q <= 1'b0;
        mulhi_e2_q <= 1'b0;
        dot4_e2_sel_q <= 1'b0;
        dot4_result_e2_q <= 32'b0;
    end
    else if (~hold_i)
    begin
        sum_e2_q <= reduction_sum_w;
        carry_e2_q <= reduction_carry_w;
        valid_e2_q <= valid_e1_q;
        mulhi_e2_q <= mulhi_sel_e1_q;
        dot4_e2_sel_q <= dot4_e1_q;
        dot4_result_e2_q <= dot4_result_w;
    end
    // Ordinary arithmetic retains the original full-product X/Z poisoning.
    // Capture every selector under exactly the old E2 reset/enable predicate.
    assign result_e2_q = valid_e2_q ? (dot4_e2_sel_q ? dot4_result_e2_q :
                        mulhi_e2_q ? product_e2_w[63:32] : product_e2_w[31:0]) : 32'b0;
end
else
begin : gen_legacy_result_e2
    reg [31:0] result_q;
    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
        result_q <= 32'b0;
    else if (~hold_i)
        result_q <= result_r;
    assign result_e2_q = result_q;
end
endgenerate

always @(posedge clk_i or posedge rst_i)
if (rst_i)
    result_e3_q <= 32'b0;
else if (~hold_i)
    result_e3_q <= result_e2_q;

assign writeback_value_o  = (MULT_STAGES == 3) ? result_e3_q : result_e2_q;
assign writeback_e1_value_o = result_r;


endmodule
