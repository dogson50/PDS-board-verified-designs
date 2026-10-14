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
// 顺序流水状态控制：保存发射后的 E1、E2、WB 指令信息，并将各执行单元结果统一提交。
// issue_stall 保持各阶段，squash 清除年轻指令；异常信息继续送往 CSR，即使取消普通写回。
// 旁路参数只改变 E2 对 issue 提供结果的时间，最终 WB 仍从对应执行单元选择完成值。
module riscv_pipe_ctrl
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_LOAD_BYPASS = 1
    ,parameter SUPPORT_MUL_BYPASS  = 1
    // Register the memory completion boundary in the application build.
    // The response data and exception are captured together with the done
    // pulse, so the cache/LSU handshake itself remains unchanged while the
    // hit signal no longer drives E2 validity and fetch control combinationally.
    ,parameter REGISTER_MEM_COMPLETE = 0
    ,parameter MEM_WB_ALIGN = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
     input           clk_i
    ,input           rst_i

    // 发射接口包括 valid/accept、指令类别、PC/操作数及前端异常。
    // valid && accept 表示入管，stall 时整条流水保持；take_interrupt 用控制事件替代普通执行。
    // Issue
    ,input           issue_valid_i
    ,input           issue_accept_i
    ,input           issue_stall_i
    ,input           issue_lsu_i
    ,input           issue_csr_i
    ,input           issue_div_i
    ,input           issue_mul_i
    ,input           issue_branch_i
    ,input           issue_rd_valid_i
    ,input  [4:0]    issue_rd_i
    ,input  [5:0]    issue_exception_i
    ,input           take_interrupt_i
    ,input           issue_branch_taken_i
    ,input [31:0]    issue_branch_target_i
    ,input [31:0]    issue_pc_i
    ,input [31:0]    issue_opcode_i
    ,input [31:0]    issue_operand_ra_i
    ,input [31:0]    issue_operand_rb_i

    // E1 输入包含已寄存的 ALU/CSR 结果，E1/E2 输出供 issue 检查相关性和结果旁路。
    // 访存 complete 与结果/异常成组使用，除法 complete 解除 E1 的多周期等待。
    // Execution stage 1: ALU result
    ,input [31:0]    alu_result_e1_i

    // Execution stage 1: CSR read result / early exceptions
    ,input [ 31:0]   csr_result_value_e1_i
    ,input           csr_result_write_e1_i
    ,input           csr_write_e1_i
    ,input [ 31:0]   csr_result_wdata_e1_i
    ,input           csr_result_exception_nonzero_e1_i
    ,input [  5:0]   csr_result_exception_e1_i

    // Execution stage 1
    ,output          load_e1_o
    ,output          store_e1_o
    ,output          mul_e1_o
    ,output          branch_e1_o
    ,output [  4:0]  rd_e1_o
    ,output [  4:0]  rd_e1_raw_o
    ,output          rd_e1_valid_o
    ,output [31:0]   pc_e1_o
    ,output [31:0]   opcode_e1_o
    ,output [31:0]   operand_ra_e1_o
    ,output [31:0]   operand_rb_e1_o

    // Execution stage 2: Other results
    ,input           mem_complete_i
    ,input           mem_killed_i
    ,input [31:0]    mem_result_e2_i
    ,input  [5:0]    mem_exception_e2_i
    ,input [31:0]    mul_result_e2_i

    // Execution stage 2
    ,output          load_e2_o
    ,output          mul_e2_o
    ,output [  4:0]  rd_e2_o
    ,output [  4:0]  rd_e2_raw_o
    ,output          rd_e2_valid_o
    ,output          rd_e2_bypass_valid_o
    ,output [31:0]   result_e2_o

    // Out of pipe: Divide Result
    ,input           div_complete_i
    ,input  [31:0]   div_result_i

    // WB 输出既用于寄存器/CSR 提交，也携带异常 PC/值；instruction_retired 单独统计正常完成。
    // 目的寄存器输出为 0 表示无写回，寄存器文件据此忽略写操作。
    // Commit
    ,output          valid_wb_o
    ,output          csr_wb_o
    ,output [  4:0]  rd_wb_o
    ,output [  4:0]  rd_wb_raw_o
    ,output          rd_wb_valid_o
    ,output          rd_wb_bypass_valid_o
    ,output [31:0]   result_wb_o
    ,output [31:0]   pc_wb_o
    ,output [31:0]   opcode_wb_o
    ,output [31:0]   operand_ra_wb_o
    ,output [31:0]   operand_rb_wb_o
    ,output [5:0]    exception_wb_o
    ,output          instruction_retired_wb_o
    ,output          pipeline_empty_o
    ,output          csr_write_wb_o
    ,output [11:0]   csr_waddr_wb_o
    ,output [31:0]   csr_wdata_wb_o

    ,output          memory_kill_o
    ,output          memory_completion_wait_o
    ,output          memory_commit_block_o
    ,output          stall_o
    ,output          squash_e1_e2_o
    ,input           squash_e1_e2_i
    ,input           squash_wb_i
);

//-------------------------------------------------------------
// Includes
//-------------------------------------------------------------
`include "riscv_defs.v"

wire squash_e1_e2_w;
wire branch_misaligned_w = (issue_branch_taken_i && issue_branch_target_i[1:0] != 2'b0);

//-------------------------------------------------------------
// E1 / Address
//------------------------------------------------------------- 
// 控制字与指令身份一起流动：类型、目的寄存器有效、中断标记及完成标记。
// rd 索引直接取各阶段保存 opcode 的 [11:7]，再受 RD_VALID 和阶段有效性限制。
`define PCINFO_W     10
`define PCINFO_ALU       0
`define PCINFO_LOAD      1
`define PCINFO_STORE     2
`define PCINFO_CSR       3
`define PCINFO_DIV       4
`define PCINFO_MUL       5
`define PCINFO_BRANCH    6
`define PCINFO_RD_VALID  7
`define PCINFO_INTR      8
`define PCINFO_COMPLETE  9

`define RD_IDX_R    11:7

reg                     valid_e1_q;
reg [`PCINFO_W-1:0]     ctrl_e1_q;
reg [31:0]              pc_e1_q;
reg [31:0]              npc_e1_q;
reg [31:0]              opcode_e1_q;
reg [31:0]              operand_ra_e1_q;
reg [31:0]              operand_rb_e1_q;
reg [`EXCEPTION_W-1:0]  exception_e1_q;

// E1 接收发射条目；stall 优先保持。无新指令或发生 squash 时形成气泡并清除控制字。
// 中断启动禁用 load/store/CSR/MULDIV/rd 等普通副作用，但保留中断控制标记和 PC。
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    valid_e1_q      <= 1'b0;
    ctrl_e1_q       <= `PCINFO_W'b0;
    pc_e1_q         <= 32'b0;
    npc_e1_q        <= 32'b0;
    opcode_e1_q     <= 32'b0;
    operand_ra_e1_q <= 32'b0;
    operand_rb_e1_q <= 32'b0;
    exception_e1_q  <= `EXCEPTION_W'b0;
end
// Stall - no change in E1 state
else if (issue_stall_i)
    ;
else if ((issue_valid_i && issue_accept_i) && ~(squash_e1_e2_o || squash_e1_e2_i))
begin
    valid_e1_q                  <= 1'b1;
    ctrl_e1_q[`PCINFO_ALU]      <= ~(issue_lsu_i | issue_csr_i | issue_div_i | issue_mul_i);
    ctrl_e1_q[`PCINFO_LOAD]     <= issue_lsu_i &  issue_rd_valid_i & ~take_interrupt_i; // TODO: Check
    ctrl_e1_q[`PCINFO_STORE]    <= issue_lsu_i & ~issue_rd_valid_i & ~take_interrupt_i;
    ctrl_e1_q[`PCINFO_CSR]      <= issue_csr_i & ~take_interrupt_i;
    ctrl_e1_q[`PCINFO_DIV]      <= issue_div_i & ~take_interrupt_i;
    ctrl_e1_q[`PCINFO_MUL]      <= issue_mul_i & ~take_interrupt_i;
    ctrl_e1_q[`PCINFO_BRANCH]   <= issue_branch_i & ~take_interrupt_i;
    ctrl_e1_q[`PCINFO_RD_VALID] <= issue_rd_valid_i & ~take_interrupt_i;
    ctrl_e1_q[`PCINFO_INTR]     <= take_interrupt_i;
    ctrl_e1_q[`PCINFO_COMPLETE] <= 1'b1;

    pc_e1_q         <= issue_pc_i;
    // 保存正确后继 PC；taken 目标非 4 字节对齐时记录取指不对齐异常。
    // 已有前端异常优先于跳转目标不对齐，防止后级覆盖原始故障。
    npc_e1_q        <= issue_branch_taken_i ? issue_branch_target_i : issue_pc_i + 32'd4;
    opcode_e1_q     <= issue_opcode_i;
    operand_ra_e1_q <= issue_operand_ra_i;
    operand_rb_e1_q <= issue_operand_rb_i;
    exception_e1_q  <= (|issue_exception_i) ? issue_exception_i : 
                       branch_misaligned_w  ? `EXCEPTION_MISALIGNED_FETCH : `EXCEPTION_W'b0;
end
// No valid instruction (or pipeline flush event)
else
begin
    valid_e1_q      <= 1'b0;
    ctrl_e1_q       <= `PCINFO_W'b0;
    pc_e1_q         <= 32'b0;
    npc_e1_q        <= 32'b0;
    opcode_e1_q     <= 32'b0;
    operand_ra_e1_q <= 32'b0;
    operand_rb_e1_q <= 32'b0;
    exception_e1_q  <= `EXCEPTION_W'b0;
end

wire   alu_e1_w        = ctrl_e1_q[`PCINFO_ALU];
assign load_e1_o       = ctrl_e1_q[`PCINFO_LOAD];
assign store_e1_o      = ctrl_e1_q[`PCINFO_STORE];
wire   csr_e1_w        = ctrl_e1_q[`PCINFO_CSR];
wire   div_e1_w        = ctrl_e1_q[`PCINFO_DIV];
assign mul_e1_o        = ctrl_e1_q[`PCINFO_MUL];
assign branch_e1_o     = ctrl_e1_q[`PCINFO_BRANCH];
assign rd_e1_raw_o     = opcode_e1_q[`RD_IDX_R];
assign rd_e1_valid_o   = ctrl_e1_q[`PCINFO_RD_VALID];
assign rd_e1_o         = {5{rd_e1_valid_o}} & rd_e1_raw_o;
assign pc_e1_o         = pc_e1_q;
assign opcode_e1_o     = opcode_e1_q;
assign operand_ra_e1_o = operand_ra_e1_q;
assign operand_rb_e1_o = operand_rb_e1_q;

//-------------------------------------------------------------
// E2 / Mem result
//------------------------------------------------------------- 
// E2 保存 E1 身份和 ALU/CSR/除法初始结果，load/store 与乘法结果在后续选择器接入。
// squash 丢弃年轻条目；正常推进时，中断标记和前端故障优先于 CSR 新异常。
reg                     valid_e2_q;
reg [`PCINFO_W-1:0]     ctrl_e2_q;
reg                     csr_wr_e2_q;
reg [31:0]              csr_wdata_e2_q;
reg [31:0]              result_e2_q;
reg [31:0]              pc_e2_q;
reg [31:0]              npc_e2_q;
reg [31:0]              opcode_e2_q;
reg [31:0]              operand_ra_e2_q;
reg [31:0]              operand_rb_e2_q;
reg [`EXCEPTION_W-1:0]  exception_e2_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    valid_e2_q      <= 1'b0;
    ctrl_e2_q       <= `PCINFO_W'b0;
    csr_wr_e2_q     <= 1'b0;
    csr_wdata_e2_q  <= 32'b0;
    pc_e2_q         <= 32'b0;
    npc_e2_q        <= 32'b0;
    opcode_e2_q     <= 32'b0;
    operand_ra_e2_q <= 32'b0;
    operand_rb_e2_q <= 32'b0;
    result_e2_q     <= 32'b0;
    exception_e2_q  <= `EXCEPTION_W'b0;
end
// Stall - no change in E2 state
else if (issue_stall_i)
    ;
// Pipeline flush
else if (squash_e1_e2_o || squash_e1_e2_i)
begin
    valid_e2_q      <= 1'b0;
    ctrl_e2_q       <= `PCINFO_W'b0;
    csr_wr_e2_q     <= 1'b0;
    csr_wdata_e2_q  <= 32'b0;
    pc_e2_q         <= 32'b0;
    npc_e2_q        <= 32'b0;
    opcode_e2_q     <= 32'b0;
    operand_ra_e2_q <= 32'b0;
    operand_rb_e2_q <= 32'b0;
    result_e2_q     <= 32'b0;
    exception_e2_q  <= `EXCEPTION_W'b0;
end
// Normal pipeline advance
else
begin
    valid_e2_q      <= valid_e1_q;
    ctrl_e2_q       <= ctrl_e1_q;
    csr_wr_e2_q     <= csr_write_e1_i;
    csr_wdata_e2_q  <= csr_result_wdata_e1_i;
    pc_e2_q         <= pc_e1_q;
    npc_e2_q        <= npc_e1_q;
    opcode_e2_q     <= opcode_e1_q;
    operand_ra_e2_q <= operand_ra_e1_q;
    operand_rb_e2_q <= operand_rb_e1_q;

    // Launch interrupt
    if (ctrl_e1_q[`PCINFO_INTR])
        exception_e2_q  <= `EXCEPTION_INTERRUPT;
    // If frontend reports bad instruction, ignore later CSR errors...
    else if (|exception_e1_q)
    begin
        valid_e2_q      <= 1'b0;
        exception_e2_q  <= exception_e1_q;
    end
    else
        exception_e2_q  <= csr_result_exception_e1_i;

    if (ctrl_e1_q[`PCINFO_DIV])
        result_e2_q <= div_result_i; 
    else if (ctrl_e1_q[`PCINFO_CSR])
        result_e2_q <= csr_result_value_e1_i;
    else
        result_e2_q <= alu_result_e1_i;
end

// E2 旁路只在本级有效且相应参数开启时使用访存/乘法结果；否则保留寄存的基础结果。
// 当长延迟结果未完成时，stall/rd 输出门控阻止 issue 使用未就绪值。
wire wb_memory_w;
wire wb_mem_fault_w;
wire wb_response_consume_w;
wire response_flush_w;
wire [5:0] exception_wb_effective_w;
wire          mem_complete_w;
wire [31:0]   mem_result_w;
wire [5:0]    mem_exception_w;
reg [31:0] result_e2_r;

wire valid_e2_w      = valid_e2_q & ~issue_stall_i;

always @ *
begin
    // Default: ALU result
    result_e2_r = result_e2_q;

    if (SUPPORT_LOAD_BYPASS && (MEM_WB_ALIGN == 0) && valid_e2_w && (ctrl_e2_q[`PCINFO_LOAD] || ctrl_e2_q[`PCINFO_STORE]))
        result_e2_r = mem_result_w;
    else if (MEM_WB_ALIGN != 0)
    begin
        // Operand-only payload. E2 availability still requires a valid producer;
        // when issue can consume it, valid_e2_w is necessarily1. During pipe
        // hold or invalid E2, the payload is unconsumed. WB capture stays guarded.
        if (SUPPORT_MUL_BYPASS && ctrl_e2_q[`PCINFO_MUL])
            result_e2_r = mul_result_e2_i;
    end
    else if (SUPPORT_MUL_BYPASS && valid_e2_w && ctrl_e2_q[`PCINFO_MUL])
        result_e2_r = mul_result_e2_i;
end

wire   load_store_e2_w = ctrl_e2_q[`PCINFO_LOAD] | ctrl_e2_q[`PCINFO_STORE];
assign load_e2_o       = ctrl_e2_q[`PCINFO_LOAD];
assign mul_e2_o        = ctrl_e2_q[`PCINFO_MUL];
assign rd_e2_raw_o     = opcode_e2_q[`RD_IDX_R];
assign rd_e2_valid_o   = valid_e2_w && ctrl_e2_q[`PCINFO_RD_VALID] && ~stall_o;
// Operand-only validity deliberately excludes stall. In riscv_issue, stall
// suppresses every issue valid/accept and holds execute/multiply/E1/E2/WB.
// This output must never replace architectural rd_e2_valid_o or hazard enables.
assign rd_e2_bypass_valid_o = valid_e2_q && ctrl_e2_q[`PCINFO_RD_VALID] &&
    !((MEM_WB_ALIGN != 0) && ctrl_e2_q[`PCINFO_LOAD]);
assign rd_e2_o         = {5{rd_e2_valid_o}} & rd_e2_raw_o;
assign result_e2_o     = result_e2_r;

// Optional registered completion boundary.  A DCache hit produces
// mem_complete_i and mem_result_e2_i combinationally in the lookup cycle.
// Capture all response fields together, then release the held E2 load/store
// on the following cycle.  This preserves response alignment and creates a
// real register-to-register timing boundary before issue/fetch control.
// WB owns memory identity; a completion from a maintenance operation must not
// enter the response FIFO because it has no load/store WB consumer.
reg wb_memory_local_q;
// Cache-maintenance CSRs use the LSU response channel even though their
// decode class is CSR rather than load/store. Treat them as a WB owner so the
// pipe cannot retire while DCache/L2 is still flushing or writing back.
wire wb_maintenance_e2_w = valid_e2_q && ctrl_e2_q[`PCINFO_CSR] &&
    ((opcode_e2_q & `INST_CSRRW_MASK) == `INST_CSRRW) &&
    ((opcode_e2_q[31:20] == `CSR_DFLUSH) ||
     (opcode_e2_q[31:20] == `CSR_DWRITEBACK) ||
     (opcode_e2_q[31:20] == `CSR_DINVALIDATE));
generate
if (MEM_WB_ALIGN != 0)
begin : gen_wb_mem_complete
    // result0/exception0 always own the oldest valid response. The second
    // entry moves to this fixed head when a full queue is consumed, avoiding
    // a read-pointer mux on the WB exception, forwarding and data paths.
    reg [31:0] result0_q, result1_q;
    reg [5:0] exception0_q, exception1_q;
    reg [1:0] count_q;
    reg [1:0] count_next_r;
    reg nonempty_q;
    wire push_w = mem_complete_i && !mem_killed_i && wb_memory_local_q;
    wire pop_w = wb_response_consume_w;
    // Retain the complete literal2bit counter transition, including count3
    // wrap and unknown-control default hold. Capture its exact nonempty
    // comparison at the same existing response-record boundary.
    always @* begin
        count_next_r = count_q;
        case ({push_w,pop_w})
        2'b10: count_next_r = count_q + 1'b1;
        2'b01: count_next_r = count_q - 1'b1;
        default: ;
        endcase
    end
    assign mem_complete_w = nonempty_q;
    assign mem_result_w = result0_q;
    assign mem_exception_w = exception0_q;
    // Data in an empty queue is not architecturally visible. Flush drops all
    // ownership, including a simultaneous response, and retains those data FFs.
    // The supported response protocol never pushes a full queue without pop.
    always @(posedge clk_i or posedge rst_i) begin
        if (rst_i) begin
            result0_q<=0;result1_q<=0;exception0_q<=0;exception1_q<=0;
            count_q<=0; nonempty_q<=0;
        end else if (response_flush_w) begin
            count_q<=0; nonempty_q<=0;
        end else begin
            if (pop_w && count_q == 2) begin
                result0_q<=result1_q;
                exception0_q<=exception1_q;
            end
            if (push_w) begin
                // Empty queue, or replacement of its sole consumed record.
                if (count_q == 0 || (count_q == 1 && pop_w)) begin
                    result0_q<=mem_result_e2_i;
                    exception0_q<=mem_exception_e2_i;
                end else begin
                    result1_q<=mem_result_e2_i;
                    exception1_q<=mem_exception_e2_i;
                end
            end
            count_q<=count_next_r;
            nonempty_q<=(count_next_r != 0);
        end
    end
end
else if (REGISTER_MEM_COMPLETE != 0)
begin : gen_registered_mem_complete
    reg          mem_complete_q;
    reg [31:0]   mem_result_q;
    reg [5:0]    mem_exception_q;

    always @(posedge clk_i or posedge rst_i)
    if (rst_i)
    begin
        mem_complete_q  <= 1'b0;
        mem_result_q    <= 32'b0;
        mem_exception_q <= 6'b0;
    end
    else if (mem_complete_i)
    begin
        mem_complete_q  <= 1'b1;
        mem_result_q    <= mem_result_e2_i;
        mem_exception_q <= mem_exception_e2_i;
    end
    else if (!issue_stall_i)
        mem_complete_q <= 1'b0;

    assign mem_complete_w  = mem_complete_q;
    assign mem_result_w    = mem_result_q;
    assign mem_exception_w = mem_exception_q;
end
else
begin : gen_direct_mem_complete
    assign mem_complete_w  = mem_complete_i;
    assign mem_result_w    = mem_result_e2_i;
    assign mem_exception_w = mem_exception_e2_i;
end
endgenerate

// Load store result not ready when reaching E2
// 除法停在 E1 等 complete；load/store 到 E2 后若尚无响应，则停止整个流水推进。
// 这是完成等待，和 LSU 的“请求尚未被存储端接受”背压属于不同控制层次。
assign stall_o = (MEM_WB_ALIGN != 0) ?
    (!(wb_mem_fault_w || squash_wb_i) && ((ctrl_e1_q[`PCINFO_DIV] && !div_complete_i) ||
                        (wb_memory_w && !mem_complete_w))) :
    ((ctrl_e1_q[`PCINFO_DIV] && ~div_complete_i) || ((ctrl_e2_q[`PCINFO_LOAD] | ctrl_e2_q[`PCINFO_STORE]) & ~mem_complete_w));

// 访存完成时优先接入 LSU 的访问异常，否则延续已有 CSR/前端异常。
// 异常一旦出现立即 squash，并保留一个寄存周期，覆盖年轻指令的清空窗口。
reg [`EXCEPTION_W-1:0] exception_e2_r;
always @ *
begin
    if ((MEM_WB_ALIGN == 0) && valid_e2_q && (ctrl_e2_q[`PCINFO_LOAD] || ctrl_e2_q[`PCINFO_STORE]) && mem_complete_w)
        exception_e2_r = mem_exception_w;
    else
        exception_e2_r = exception_e2_q;
end

assign squash_e1_e2_w = (|exception_e2_r) | wb_mem_fault_w;

reg squash_e1_e2_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    squash_e1_e2_q <= 1'b0;
else if (~issue_stall_i)
    squash_e1_e2_q <= squash_e1_e2_w;

assign squash_e1_e2_o = squash_e1_e2_w | squash_e1_e2_q;

//-------------------------------------------------------------
// Writeback / Commit
//------------------------------------------------------------- 
// WB 携带最终结果和异常；访存故障取消普通 valid，任意异常都取消 RD_VALID。
// 异常字段仍向 CSR 输出，用于生成 trap；因此不能仅凭 WB valid 判断有无异常。
reg                     valid_wb_q;
reg [`PCINFO_W-1:0]     ctrl_wb_q;
reg                     csr_wr_wb_q;
reg [31:0]              csr_wdata_wb_q;
reg [31:0]              result_wb_q;
reg [31:0]              pc_wb_q;
reg [31:0]              npc_wb_q;
reg [31:0]              opcode_wb_q;
reg [31:0]              operand_ra_wb_q;
reg [31:0]              operand_rb_wb_q;
reg [`EXCEPTION_W-1:0]  exception_wb_q;

// WB owns memory identity; the response FIFO owns registered data/exception.
// P7F2_LOCAL_WB_IDENTITY_BEGIN
reg wb_exception_nonzero_q;
always @(posedge clk_i or posedge rst_i)
if (rst_i) begin
    wb_memory_local_q <= 1'b0;
    wb_exception_nonzero_q <= 1'b0;
end
else if (issue_stall_i)
    ;
else if (squash_wb_i || wb_mem_fault_w) begin
    wb_memory_local_q <= 1'b0;
    wb_exception_nonzero_q <= 1'b0;
end
else begin
    wb_exception_nonzero_q <= |exception_e2_r;
    // Exactly the WB valid case, with load/store bits unaffected by RD mask.
    case (exception_e2_r)
    `EXCEPTION_MISALIGNED_LOAD, `EXCEPTION_FAULT_LOAD,
    `EXCEPTION_MISALIGNED_STORE, `EXCEPTION_FAULT_STORE,
    `EXCEPTION_PAGE_FAULT_LOAD, `EXCEPTION_PAGE_FAULT_STORE:
        wb_memory_local_q <= 1'b0;
    default:
        wb_memory_local_q <= valid_e2_q &&
            (ctrl_e2_q[`PCINFO_LOAD] || ctrl_e2_q[`PCINFO_STORE] ||
             wb_maintenance_e2_w);
    endcase
end
assign wb_memory_w = wb_memory_local_q;
wire [5:0] wb_response_exception_w = mem_complete_w ? mem_exception_w : 6'b0;
wire wb_exception_nonzero_w = (MEM_WB_ALIGN != 0) ?
    ((wb_memory_w ? (|wb_response_exception_w) : wb_exception_nonzero_q) &
     ~((wb_memory_w ^ wb_memory_w) & ~(|(wb_response_exception_w & exception_wb_q)))) :
    wb_exception_nonzero_q;
// The compatibility term is zero for physical binary controls. For an X/Z
// selector it preserves word-mux-then-reduction when set bits are disjoint.
// P7F2_LOCAL_WB_IDENTITY_END
assign exception_wb_effective_w = ((MEM_WB_ALIGN != 0) && wb_memory_w) ?
    (mem_complete_w ? mem_exception_w : 6'b0) : exception_wb_q;
assign wb_mem_fault_w = (MEM_WB_ALIGN != 0) && wb_memory_w && mem_complete_w && (|mem_exception_w);
assign wb_response_consume_w = (MEM_WB_ALIGN != 0) && wb_memory_w && mem_complete_w && !issue_stall_i;
assign response_flush_w = squash_wb_i || wb_mem_fault_w;
assign memory_kill_o = (MEM_WB_ALIGN != 0) && response_flush_w;
reg fault_redirect_pending_q;
always @(posedge clk_i or posedge rst_i) begin
    if (rst_i) fault_redirect_pending_q <= 1'b0;
    else if (squash_wb_i) fault_redirect_pending_q <= 1'b0;
    else if ((MEM_WB_ALIGN != 0) && wb_exception_nonzero_w)
        fault_redirect_pending_q <= 1'b1;
end
assign memory_completion_wait_o = (MEM_WB_ALIGN != 0) && wb_memory_w && !mem_complete_w;
// Known faults block every side effect; a pending completion only blocks
// younger offers, as distinguished by the LSU accepted-request ownership bit.
assign memory_commit_block_o = (MEM_WB_ALIGN != 0) &&
    (wb_mem_fault_w ||
     (|exception_e1_q) || (|exception_e2_q) || wb_exception_nonzero_w ||
     (valid_e1_q && ctrl_e1_q[`PCINFO_CSR] && csr_result_exception_nonzero_e1_i) ||
     fault_redirect_pending_q);

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    valid_wb_q      <= 1'b0;
    ctrl_wb_q       <= `PCINFO_W'b0;
    csr_wr_wb_q     <= 1'b0;
    csr_wdata_wb_q  <= 32'b0;
    pc_wb_q         <= 32'b0;
    npc_wb_q        <= 32'b0;
    opcode_wb_q     <= 32'b0;
    operand_ra_wb_q <= 32'b0;
    operand_rb_wb_q <= 32'b0;
    result_wb_q     <= 32'b0;
    exception_wb_q  <= `EXCEPTION_W'b0;
end
// Stall - no change in WB state
else if (issue_stall_i)
    ;
else if (squash_wb_i || wb_mem_fault_w)
begin
    valid_wb_q      <= 1'b0;
    ctrl_wb_q       <= `PCINFO_W'b0;
    csr_wr_wb_q     <= 1'b0;
    csr_wdata_wb_q  <= 32'b0;
    pc_wb_q         <= 32'b0;
    npc_wb_q        <= 32'b0;
    opcode_wb_q     <= 32'b0;
    operand_ra_wb_q <= 32'b0;
    operand_rb_wb_q <= 32'b0;
    result_wb_q     <= 32'b0;
    exception_wb_q  <= `EXCEPTION_W'b0;
end
else
begin
    // Squash instruction valid on memory faults
    case (exception_e2_r)
    `EXCEPTION_MISALIGNED_LOAD,
    `EXCEPTION_FAULT_LOAD,
    `EXCEPTION_MISALIGNED_STORE,
    `EXCEPTION_FAULT_STORE,
    `EXCEPTION_PAGE_FAULT_LOAD,
    `EXCEPTION_PAGE_FAULT_STORE:
        valid_wb_q      <= 1'b0;
    default:
        valid_wb_q      <= valid_e2_q;
    endcase

    csr_wr_wb_q     <= csr_wr_e2_q;  // TODO: Fault disable???
    csr_wdata_wb_q  <= csr_wdata_e2_q;

    // Exception - squash writeback
    if (|exception_e2_r)
        ctrl_wb_q       <= ctrl_e2_q & ~(1 << `PCINFO_RD_VALID);
    else
        ctrl_wb_q       <= ctrl_e2_q;

    pc_wb_q         <= pc_e2_q;
    npc_wb_q        <= npc_e2_q;
    opcode_wb_q     <= opcode_e2_q;
    operand_ra_wb_q <= operand_ra_e2_q;
    operand_rb_wb_q <= operand_rb_e2_q;
    exception_wb_q  <= exception_e2_r;

    // 最终写回始终选择已完成的 mem/mul 结果，不受提前旁路参数是否开启影响。
    if ((MEM_WB_ALIGN == 0) && valid_e2_w && (ctrl_e2_q[`PCINFO_LOAD] || ctrl_e2_q[`PCINFO_STORE]))
        result_wb_q <= mem_result_w;
    else if (valid_e2_w && ctrl_e2_q[`PCINFO_MUL])
        result_wb_q <= mul_result_e2_i;
    else
        result_wb_q <= result_e2_q;
end

// Instruction completion (for debug)
wire complete_wb_w     = ctrl_wb_q[`PCINFO_COMPLETE] & ~issue_stall_i;

// Retire only architecturally completed instructions. Exception entries and
// the interrupt launch marker are control-flow events, not retired work.
// retired 与调试 complete 分开：中断启动及普通异常不计为已退休指令。
// FENCE 和特权返回属于成功完成的控制指令，即使借用 exception 编码也计入退休。
wire instruction_retired_w = valid_wb_o &&
                             ~ctrl_wb_q[`PCINFO_INTR] &&
                             ((exception_wb_effective_w == `EXCEPTION_W'b0) ||
                              (exception_wb_effective_w == `EXCEPTION_FENCE) ||
                              ((exception_wb_effective_w >= `EXCEPTION_ERET_U) &&
                               (exception_wb_effective_w <= `EXCEPTION_ERET_M)));

// stall 时屏蔽提交有效位和 rd，防止保持在 WB 的同一条指令被重复写回/计数。
// pipeline_empty 供 CSR 串行化判断；CSR 地址来自保存指令的 [31:20]。
assign valid_wb_o      = valid_wb_q & ~issue_stall_i & ~wb_mem_fault_w;
assign csr_wb_o        = ctrl_wb_q[`PCINFO_CSR] & ~issue_stall_i & ~wb_mem_fault_w; // TODO: Fault disable???
assign rd_wb_raw_o     = opcode_wb_q[`RD_IDX_R];
assign rd_wb_valid_o   = valid_wb_o && ctrl_wb_q[`PCINFO_RD_VALID] && ~stall_o;
// WB can also retain its producer while stalled; only operand selection uses
// this raw valid. Commit and register-file writes still use rd_wb_valid_o.
// Operand selection may observe the retained WB producer during a wait or
// squash. These cycles cannot admit a younger instruction: WB wait holds the
// pipe, WB fault squashes issue, and CSR redirect suppresses opcode_valid.
// Architectural rd_wb_valid_o, exception and retirement guards are unchanged.
assign rd_wb_bypass_valid_o = (MEM_WB_ALIGN != 0) ?
    (valid_wb_q && ctrl_wb_q[`PCINFO_RD_VALID]) :
    (valid_wb_q && ctrl_wb_q[`PCINFO_RD_VALID] && !wb_mem_fault_w &&
     ((MEM_WB_ALIGN == 0) || !wb_memory_w || mem_complete_w));
assign rd_wb_o         = {5{rd_wb_valid_o}} & rd_wb_raw_o;
// Maintenance CSRs borrow the LSU completion channel only for ordering.  They
// still write the CSR read value to rd (when rd != x0), never the LSU response.
assign result_wb_o     = ((MEM_WB_ALIGN != 0) && wb_memory_w &&
                          (ctrl_wb_q[`PCINFO_LOAD] || ctrl_wb_q[`PCINFO_STORE])) ?
                         mem_result_w : result_wb_q;
assign pc_wb_o         = pc_wb_q;
assign opcode_wb_o     = opcode_wb_q;
assign operand_ra_wb_o = operand_ra_wb_q;
assign operand_rb_wb_o = operand_rb_wb_q;

assign exception_wb_o  = exception_wb_effective_w;
assign instruction_retired_wb_o = instruction_retired_w;
assign pipeline_empty_o = ~valid_e1_q && ~valid_e2_q &&
    ((MEM_WB_ALIGN != 0) ? (~valid_wb_q && ~mem_complete_w) : ~valid_wb_o);

assign csr_write_wb_o  = csr_wr_wb_q;
assign csr_waddr_wb_o  = opcode_wb_q[31:20];
assign csr_wdata_wb_o  = csr_wdata_wb_q;

`ifdef verilator
riscv_trace_sim
u_trace_d
(
     .valid_i(issue_valid_i)
    ,.pc_i(issue_pc_i)
    ,.opcode_i(issue_opcode_i)
);

riscv_trace_sim
u_trace_wb
(
     .valid_i(valid_wb_o)
    ,.pc_i(pc_wb_o)
    ,.opcode_i(opcode_wb_o)
);
`endif

endmodule
