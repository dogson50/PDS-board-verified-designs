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

// 取指前端：维护 PC/特权级，向指令存储层提交请求，并把响应交给译码层。
// 请求和响应由 accept/valid 分别确认，不能假设 Cache 每个周期都返回一条指令。
// 默认关闭分支预测；仍保留执行分支与 CSR 重定向所需的缓冲和旧响应丢弃逻辑。
module riscv_fetch
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_MMU      = 1
    ,parameter ENABLE_BRANCH_PREDICTOR = 0
    ,parameter ENABLE_BRANCH_PREDICTOR_REDIRECT = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // fetch_accept 是译码层背压；icache_accept 是请求接收，icache_valid 是响应到达。
    // branch_request/PC/priv 为实际重定向；branch_d/branch_exec 为预测器所需解析信息。
    // fetch_invalidate 来自 FENCE.I；访问错误及页错误随同指令向后传递。
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           fetch_accept_i
    ,input           icache_accept_i
    ,input           icache_valid_i
    ,input           icache_error_i
    ,input  [ 31:0]  icache_inst_i
    ,input           icache_page_fault_i
    ,input           fetch_invalidate_i
    ,input           branch_request_i
    ,input  [ 31:0]  branch_pc_i
    ,input  [  1:0]  branch_priv_i
    ,input           branch_d_request_i
    ,input  [ 31:0]  branch_d_source_i
    ,input           branch_exec_request_i
    ,input           branch_exec_is_taken_i
    ,input  [ 31:0]  branch_exec_source_i
    ,input  [ 31:0]  branch_exec_pc_i

    // Outputs
    ,output          fetch_valid_o
    ,output [ 31:0]  fetch_instr_o
    ,output [ 31:0]  fetch_pc_o
    ,output          fetch_fault_fetch_o
    ,output          fetch_fault_page_o
    ,output          icache_rd_o
    ,output          icache_flush_o
    ,output          icache_invalidate_o
    ,output [ 31:0]  icache_pc_o
    ,output [  1:0]  icache_priv_o
    ,output          squash_decode_o
    ,output          predictor_recover_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "riscv_defs.v"

//-------------------------------------------------------------
// Registers / Wires
//-------------------------------------------------------------
// 复位后先保持非活动，直到收到实际重定向（包含 CSR 发出的复位启动跳转）。
// stall 同时考虑下游不接收、已有请求未返回、以及存储层不接收新请求。
reg         active_q;

wire        icache_busy_w;
wire        stall_w       = !fetch_accept_i || icache_busy_w || !icache_accept_i;

wire        predictor_valid_w;
wire        predictor_taken_w;
wire [31:0] predictor_target_w;
wire        predictor_suppress_w;
wire        predictor_recover_w;
wire [31:0] predictor_recover_pc_w;
wire [ 1:0] predictor_recover_priv_w;
wire        predictor_event_w;
wire        predictor_taken_event_w;
wire        predictor_correct_w;
wire        predictor_mispredict_w;
wire        predictor_recover_event_w;

// 预测恢复优先选择正确 PC/特权级；目标已正确预测的 taken 分支可抑制重复跳转。
// 默认预测参数为 0 时，该选择退化为原有 branch_request 路径。
wire        branch_request_effective_w = predictor_recover_w ||
                                         (branch_request_i && !predictor_suppress_w);
wire [31:0] branch_pc_effective_w = predictor_recover_w ?
                                    predictor_recover_pc_w : branch_pc_i;
wire [1:0]  branch_priv_effective_w = predictor_recover_w ?
                                      predictor_recover_priv_w : branch_priv_i;

//-------------------------------------------------------------
// Buffered branch
//-------------------------------------------------------------
// 重定向不能因 fetch stall 而丢失：stall 时把目标存入 branch_q，
// 待前端可推进时优先发往该地址；stall 期间到来的新重定向更新缓冲目标。
reg         branch_q;
reg [31:0]  branch_pc_q;
reg [1:0]   branch_priv_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    branch_q       <= 1'b0;
    branch_pc_q    <= 32'b0;
    branch_priv_q  <= `PRIV_MACHINE;
end
else if (branch_request_effective_w)
begin
    if (stall_w)
    begin
        branch_q       <= 1'b1;
        branch_pc_q    <= branch_pc_effective_w;
        branch_priv_q  <= branch_priv_effective_w;
    end
    else
    begin
        branch_q       <= 1'b0;
        branch_pc_q    <= 32'b0;
        branch_priv_q  <= `PRIV_MACHINE;
    end
end
else if (icache_rd_o && icache_accept_i)
begin
    branch_q       <= 1'b0;
    branch_pc_q    <= 32'b0;
end

wire        branch_w      = branch_q;
wire [31:0] branch_pc_w   = branch_pc_q;
wire [1:0]  branch_priv_w = branch_priv_q;
wire        branch_direct_w = branch_request_effective_w && !stall_w;
wire        branch_pending_w = branch_w && !stall_w;
wire        branch_redirect_w = branch_direct_w || branch_pending_w;
wire [31:0] branch_redirect_pc_w = branch_direct_w ?
                                   branch_pc_effective_w : branch_pc_w;
wire [1:0]  branch_redirect_priv_w = branch_direct_w ?
                                     branch_priv_effective_w : branch_priv_w;

// 立即通知译码层丢弃年轻指令；取指地址本身可能因存储背压而稍后才完成重定向。
assign squash_decode_o    = branch_request_effective_w;

//-------------------------------------------------------------
// Active flag
//-------------------------------------------------------------
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    active_q    <= 1'b0;
else if (branch_redirect_w)
    active_q    <= 1'b1;

//-------------------------------------------------------------
// Stall flag
//-------------------------------------------------------------
reg stall_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    stall_q    <= 1'b0;
else
    stall_q    <= stall_w;

//-------------------------------------------------------------
// Request tracking
//-------------------------------------------------------------
// icache_fetch_q 表示已经接收但尚未返回的取指请求。
// 请求与响应同拍时优先保留请求状态，允许连续响应边界上的下一次取指。
reg icache_fetch_q;
reg icache_invalidate_q;

// ICACHE fetch tracking
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    icache_fetch_q <= 1'b0;
else if (icache_rd_o && icache_accept_i)
    icache_fetch_q <= 1'b1;
else if (icache_valid_i)
    icache_fetch_q <= 1'b0;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    icache_invalidate_q <= 1'b0;
else if (icache_invalidate_o && !icache_accept_i)
    icache_invalidate_q <= 1'b1;
else
    icache_invalidate_q <= 1'b0;

//-------------------------------------------------------------
// PC
//-------------------------------------------------------------
// pc_f 为下一取指地址，pc_d 在请求握手时记录地址，供后续响应携带正确 PC。
// 重定向优先于顺序 PC+4；预测跳转只有在预测事件有效且 taken 时改变顺序地址。
reg [31:0]  pc_f_q;
reg [31:0]  pc_d_q;

wire [31:0] icache_pc_w;
wire [1:0]  icache_priv_w;
wire        fetch_resp_drop_w;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pc_f_q  <= 32'b0;
// Branch request
else if (branch_redirect_w)
    pc_f_q  <= branch_redirect_pc_w;
// NPC
else if (!stall_w)
    pc_f_q  <= (predictor_valid_w && predictor_taken_w) ?
               predictor_target_w : {icache_pc_w[31:2],2'b0} + 32'd4;

reg [1:0] priv_f_q;
reg       branch_d_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    priv_f_q  <= `PRIV_MACHINE;
// Branch request
else if (branch_redirect_w)
    priv_f_q  <= branch_redirect_priv_w;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    branch_d_q  <= 1'b0;
// Branch request
else if (branch_redirect_w)
    branch_d_q  <= 1'b1;
// NPC
else if (!stall_w)
    branch_d_q  <= 1'b0;

assign icache_pc_w       = pc_f_q;
assign icache_priv_w     = priv_f_q;
// The registered branch_d_q pulse preserves the existing response discard
// window without feeding the combinational branch request back into decode.
// branch_q 覆盖等待重定向期间，branch_d_q 覆盖重定向后一个寄存周期，
// 二者屏蔽属于旧路径的响应；使用寄存标志避免组合跳转反馈到译码形成环路。
assign fetch_resp_drop_w = branch_w | branch_d_q;

// Last fetch address
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pc_d_q <= 32'b0;
else if (icache_rd_o && icache_accept_i)
    pc_d_q <= icache_pc_w;

//-------------------------------------------------------------
// Outputs
//-------------------------------------------------------------
// 读请求只在已启动、下游有空间且无等待响应时发出；PC 按 4 字节对齐。
// FENCE.I 使用 flush 输出；当前独立 invalidate 输出固定为 0。
assign icache_rd_o         = active_q & fetch_accept_i & !icache_busy_w;
assign icache_pc_o         = {icache_pc_w[31:2],2'b0};
assign icache_priv_o       = icache_priv_w;
assign icache_flush_o      = fetch_invalidate_i | icache_invalidate_q;
assign icache_invalidate_o = 1'b0;

assign icache_busy_w       =  icache_fetch_q && !icache_valid_i;

//-------------------------------------------------------------
// Response Buffer
//-------------------------------------------------------------
// 返回指令无法被译码接受时，用单项 skid buffer 保存 {页错,取指错,PC,指令}。
// 阻塞期间继续从缓冲输出同一条指令，恢复 accept 后再释放，防止响应丢失。
reg [65:0]  skid_buffer_q;
reg         skid_valid_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    skid_buffer_q  <= 66'b0;
    skid_valid_q   <= 1'b0;
end 
// Instruction output back-pressured - hold in skid buffer
else if (fetch_valid_o && !fetch_accept_i)
begin
    skid_valid_q  <= 1'b1;
    skid_buffer_q <= {fetch_fault_page_o, fetch_fault_fetch_o, fetch_pc_o, fetch_instr_o};
end
else
begin
    skid_valid_q  <= 1'b0;
    skid_buffer_q <= 66'b0;
end

// 缓冲响应优先于直接 Cache 响应；旧路径丢弃条件统一限制输出 valid。
// 错误位与指令/PC 使用同一个缓冲选择，避免异常归属到错误的指令地址。
assign fetch_valid_o       = (icache_valid_i || skid_valid_q) & !fetch_resp_drop_w;
assign fetch_pc_o          = skid_valid_q ? skid_buffer_q[63:32] : {pc_d_q[31:2],2'b0};
assign fetch_instr_o       = skid_valid_q ? skid_buffer_q[31:0]  : icache_inst_i;

// Faults
assign fetch_fault_fetch_o = skid_valid_q ? skid_buffer_q[64] : icache_error_i;
assign fetch_fault_page_o  = skid_valid_q ? skid_buffer_q[65] : icache_page_fault_i;

// Verification-only frontend events. They expose the existing request,
// response, backpressure, and redirect conditions without changing behavior.
// 以下 profile 信号仅提供仿真观测：统计请求、等待、背压、丢弃和重定向。
// 它们不参与取指控制，便于区别指令存储延迟与流水相关性导致的停顿。
wire profile_fetch_request_w = icache_rd_o && icache_accept_i;
wire profile_fetch_wait_w = icache_busy_w;
wire profile_fetch_response_w = icache_valid_i;
wire profile_fetch_response_drop_w = icache_valid_i && fetch_resp_drop_w;
wire profile_fetch_backpressure_w = fetch_valid_o && !fetch_accept_i;
wire profile_fetch_memory_block_w = icache_rd_o && !icache_accept_i;
wire profile_fetch_redirect_w = branch_redirect_w;

// The predictor observes the instruction actually accepted by decode. It is
// therefore also correct when a response spent time in the skid buffer.
// 预测器只观察真正被译码接收的指令，包括从 skid buffer 延后接收的响应。
// execute 解析结果训练预测状态；恢复脉冲同时送给 issue 阻止错误路径继续发射。
riscv_branch_predictor
#(
     .ENABLE(ENABLE_BRANCH_PREDICTOR)
    ,.ENABLE_REDIRECT(ENABLE_BRANCH_PREDICTOR_REDIRECT)
)
u_predictor
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.fetch_valid_i(fetch_valid_o)
    ,.fetch_accept_i(fetch_accept_i)
    ,.fetch_pc_i(fetch_pc_o)
    ,.fetch_instr_i(fetch_instr_o)
    ,.fetch_fault_i(fetch_fault_fetch_o | fetch_fault_page_o)
    ,.fetch_priv_i(icache_priv_w)
    ,.resolve_valid_i(branch_exec_request_i)
    ,.resolve_taken_i(branch_exec_is_taken_i)
    ,.resolve_source_i(branch_exec_source_i)
    ,.resolve_pc_i(branch_exec_pc_i)
    ,.branch_d_valid_i(branch_d_request_i)
    ,.branch_d_source_i(branch_d_source_i)
    ,.branch_d_pc_i(branch_pc_i)
    ,.predict_valid_o(predictor_valid_w)
    ,.predict_taken_o(predictor_taken_w)
    ,.predict_target_o(predictor_target_w)
    ,.suppress_redirect_o(predictor_suppress_w)
    ,.recover_valid_o(predictor_recover_w)
    ,.recover_pc_o(predictor_recover_pc_w)
    ,.recover_priv_o(predictor_recover_priv_w)
    ,.predictor_event_o(predictor_event_w)
    ,.predictor_taken_event_o(predictor_taken_event_w)
    ,.predictor_correct_o(predictor_correct_w)
    ,.predictor_mispredict_o(predictor_mispredict_w)
    ,.predictor_recover_o(predictor_recover_event_w)
);

assign predictor_recover_o = predictor_recover_w;

`ifdef verilator
function [0:0] profile_predictor_event; /*verilator public*/
begin
    profile_predictor_event = predictor_event_w;
end
endfunction
function [0:0] profile_predictor_taken; /*verilator public*/
begin
    profile_predictor_taken = predictor_taken_event_w;
end
endfunction
function [0:0] profile_predictor_correct; /*verilator public*/
begin
    profile_predictor_correct = predictor_correct_w;
end
endfunction
function [0:0] profile_predictor_mispredict; /*verilator public*/
begin
    profile_predictor_mispredict = predictor_mispredict_w;
end
endfunction
function [0:0] profile_predictor_recover; /*verilator public*/
begin
    profile_predictor_recover = predictor_recover_event_w;
end
endfunction
function [0:0] profile_fetch_request; /*verilator public*/
begin
    profile_fetch_request = profile_fetch_request_w;
end
endfunction
function [0:0] profile_fetch_wait; /*verilator public*/
begin
    profile_fetch_wait = profile_fetch_wait_w;
end
endfunction
function [0:0] profile_fetch_response; /*verilator public*/
begin
    profile_fetch_response = profile_fetch_response_w;
end
endfunction
function [0:0] profile_fetch_response_drop; /*verilator public*/
begin
    profile_fetch_response_drop = profile_fetch_response_drop_w;
end
endfunction
function [0:0] profile_fetch_backpressure; /*verilator public*/
begin
    profile_fetch_backpressure = profile_fetch_backpressure_w;
end
endfunction
function [0:0] profile_fetch_memory_block; /*verilator public*/
begin
    profile_fetch_memory_block = profile_fetch_memory_block_w;
end
endfunction
function [0:0] profile_fetch_redirect; /*verilator public*/
begin
    profile_fetch_redirect = profile_fetch_redirect_w;
end
endfunction
`endif



endmodule
