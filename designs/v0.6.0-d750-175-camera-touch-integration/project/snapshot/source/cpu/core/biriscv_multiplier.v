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

module biriscv_multiplier #(parameter SUPPORT_PREDECODE_MUL=0)
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           opcode_valid_i
    ,input [2:0] opcode_mul_ctrl_i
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
    ,output [ 31:0]  writeback_value_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "biriscv_defs.v"

localparam MULT_STAGES = 2; // 2 or 3

//-------------------------------------------------------------
// Registers / Wires
//-------------------------------------------------------------
reg  [31:0]  result_e2_q;
reg  [31:0]  result_e3_q;



reg          mulhi_sel_e1_q;

//-------------------------------------------------------------
// Multiplier
//-------------------------------------------------------------
wire [64:0]  mult_result_w;
reg  [32:0]  operand_b_r;
reg  [32:0]  operand_a_r;
reg  [31:0]  result_r;

wire mult_inst_w    = ((opcode_opcode_i & `INST_MUL_MASK) == `INST_MUL)        || 
                      ((opcode_opcode_i & `INST_MULH_MASK) == `INST_MULH)      ||
                      ((opcode_opcode_i & `INST_MULHSU_MASK) == `INST_MULHSU)  ||
                      ((opcode_opcode_i & `INST_MULHU_MASK) == `INST_MULHU);


always @ *
begin
    if(SUPPORT_PREDECODE_MUL)
        operand_a_r={opcode_mul_ctrl_i[0] & opcode_ra_operand_i[31],opcode_ra_operand_i};
    else if ((opcode_opcode_i & `INST_MULHSU_MASK) == `INST_MULHSU)
        operand_a_r = {opcode_ra_operand_i[31], opcode_ra_operand_i[31:0]};
    else if ((opcode_opcode_i & `INST_MULH_MASK) == `INST_MULH)
        operand_a_r = {opcode_ra_operand_i[31], opcode_ra_operand_i[31:0]};
    else // MULHU || MUL
        operand_a_r = {1'b0, opcode_ra_operand_i[31:0]};
end

always @ *
begin
    if(SUPPORT_PREDECODE_MUL)
        operand_b_r={opcode_mul_ctrl_i[1] & opcode_rb_operand_i[31],opcode_rb_operand_i};
    else if ((opcode_opcode_i & `INST_MULHSU_MASK) == `INST_MULHSU)
        operand_b_r = {1'b0, opcode_rb_operand_i[31:0]};
    else if ((opcode_opcode_i & `INST_MULH_MASK) == `INST_MULH)
        operand_b_r = {opcode_rb_operand_i[31], opcode_rb_operand_i[31:0]};
    else // MULHU || MUL
        operand_b_r = {1'b0, opcode_rb_operand_i[31:0]};
end



// Keep the two-cycle externally visible latency. Compute four native-size
// products before E1; assemble them after E1. Signed upper halves and positive
// lower halves represent the original signed 33-bit operands exactly.
reg [31:0] partial_ll_q;
reg signed [33:0] partial_lh_q, partial_hl_q, partial_hh_q;
wire signed [16:0] low_a_w = {1'b0,operand_a_r[15:0]};
wire signed [16:0] low_b_w = {1'b0,operand_b_r[15:0]};
wire signed [16:0] high_a_w = operand_a_r[32:16];
wire signed [16:0] high_b_w = operand_b_r[32:16];
always @(posedge clk_i or posedge rst_i)
if(rst_i) begin
    partial_ll_q <= 0;
    partial_lh_q <= 0;
    partial_hl_q <= 0;
    partial_hh_q <= 0;
    mulhi_sel_e1_q <= 0;
end else if(!hold_i) begin
    partial_ll_q <= operand_a_r[15:0] * operand_b_r[15:0];
    partial_lh_q <= low_a_w * high_b_w;
    partial_hl_q <= high_a_w * low_b_w;
    partial_hh_q <= high_a_w * high_b_w;
    mulhi_sel_e1_q <= SUPPORT_PREDECODE_MUL ? opcode_mul_ctrl_i[2] : ~((opcode_opcode_i & `INST_MUL_MASK) == `INST_MUL);
end
wire [65:0] product_ll_w = {34'b0,partial_ll_q};
wire [65:0] product_lh_w = {{16{partial_lh_q[33]}},partial_lh_q,16'b0};
wire [65:0] product_hl_w = {{16{partial_hl_q[33]}},partial_hl_q,16'b0};
wire [65:0] product_hh_w = {partial_hh_q,32'b0};
wire [65:0] full_product_w = (product_ll_w + product_lh_w) + (product_hl_w + product_hh_w);
assign mult_result_w = full_product_w[64:0];

always @ *
begin
    result_r = mulhi_sel_e1_q ? mult_result_w[63:32] : mult_result_w[31:0];
end

always @(posedge clk_i or posedge rst_i)
if (rst_i)
    result_e2_q <= 32'b0;
else if (~hold_i)
    result_e2_q <= result_r;

always @(posedge clk_i or posedge rst_i)
if (rst_i)
    result_e3_q <= 32'b0;
else if (~hold_i)
    result_e3_q <= result_e2_q;

assign writeback_value_o  = (MULT_STAGES == 3) ? result_e3_q : result_e2_q;


endmodule
