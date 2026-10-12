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
    ,parameter ENABLE_CACHED_BTB_METADATA = 0
    ,parameter PARALLEL_RESOLVE_COMPARE = 0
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
    ,input           branch_csr_request_i
    ,input           predictor_flush_i
    ,input  [ 31:0]  branch_pc_i
    ,input  [  1:0]  branch_priv_i
    ,input           branch_d_request_i
    ,input  [ 31:0]  branch_d_source_i
    ,input           branch_exec_request_i
    ,input           branch_exec_is_taken_i
    ,input  [ 31:0]  branch_exec_source_i
    ,input  [ 31:0]  branch_exec_pc_i
    ,input  [ 31:0]  branch_exec_target_i
    ,input  [ 31:0]  branch_exec_sequential_i
    ,input           branch_exec_select_i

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
    ,output          predictor_suppress_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "riscv_defs.v"

//-------------------------------------------------------------
// Mandatory registered responses; capacity two including transport owner.
// A raw response transfers a reservation into the FIFO, never bypassing it.
// An older registered admission releases a reservation for a new request.
//-------------------------------------------------------------
reg active_q;
reg branch_q;
reg [31:0] pc_f_q /* synthesis syn_useenables = 0 */;
reg [1:0] priv_f_q;
reg icache_fetch_q;
reg [31:0] pc_d_q /* synthesis syn_useenables = 0 */;
reg [1:0] owner_priv_q;
reg owner_poison_q;
reg skid_valid_q;
reg [67:0] fetch_slot0_q,fetch_slot1_q;
reg fetch_read_slot_q,fetch_write_slot_q;
// Each copy has the same reset/kill/pop update as the original read index.
// Local byte-bank selection reduces a single Q driving both 68-bit muxes.
(* syn_preserve = 1, syn_keep = 1 *) reg [8:0] fetch_read_bank_q;
wire [67:0] fetch_head_w;
wire [67:0] fetch_tail_w;
genvar fetch_bank;
generate for (fetch_bank=0; fetch_bank<9; fetch_bank=fetch_bank+1) begin : g_fetch_read_bank
    localparam integer LO = fetch_bank*8;
    localparam integer WIDTH = (LO+8<=68) ? 8 : 68-LO;
    assign fetch_head_w[LO +: WIDTH] = fetch_read_bank_q[fetch_bank] ?
        fetch_slot1_q[LO +: WIDTH] : fetch_slot0_q[LO +: WIDTH];
    assign fetch_tail_w[LO +: WIDTH] = fetch_read_bank_q[fetch_bank] ?
        fetch_slot0_q[LO +: WIDTH] : fetch_slot1_q[LO +: WIDTH];
end endgenerate
wire [65:0] skid_buffer_q=fetch_head_w[65:0];
wire [1:0] slot_priv_q=fetch_head_w[67:66];
reg second_valid_q;
wire [65:0] second_buffer_q=fetch_tail_w[65:0];
wire [1:0] second_priv_q=fetch_tail_w[67:66];

wire predictor_valid_w;
wire predictor_taken_w;
wire predictor_taken_candidate_w;
wire [31:0] predictor_target_w;
wire predictor_suppress_w;
wire predictor_recover_w;
wire [31:0] predictor_recover_pc_w;
wire [1:0] predictor_recover_priv_w;
wire predictor_event_w;
wire predictor_taken_event_w;
wire predictor_correct_w;
wire predictor_mispredict_w;
wire predictor_recover_event_w;

// Preserve the parent's real redirect arbitration and predictor policy.
wire predictor_recover_effective_w = predictor_recover_w &&
                                     !branch_csr_request_i && !predictor_flush_i;
wire branch_request_effective_w = predictor_recover_effective_w ||
    (branch_request_i && (branch_csr_request_i || !predictor_suppress_w));
wire [31:0] branch_pc_effective_w = predictor_recover_effective_w ?
    predictor_recover_pc_w : branch_pc_i;
wire [1:0] branch_priv_effective_w = predictor_recover_effective_w ?
    predictor_recover_priv_w : branch_priv_i;
wire kill_w = branch_request_effective_w || fetch_invalidate_i;
wire slot_admission_w = skid_valid_q && fetch_accept_i && !kill_w;
wire request_fire_w = icache_rd_o && icache_accept_i;
// Qualify direction exactly once with real admission. The old predictor
// taken/event outputs remain available for observation and keep their ABI.
wire taken_admission_w = slot_admission_w && predictor_taken_candidate_w;
wire younger_kill_w = kill_w || taken_admission_w;
wire fetch_resp_drop_w = owner_poison_q || younger_kill_w;
wire raw_to_queue_w = icache_valid_i && icache_fetch_q && !fetch_resp_drop_w;
wire icache_busy_w = icache_fetch_q;
wire [31:0] icache_pc_w = pc_f_q;
wire [1:0] icache_priv_w = priv_f_q;
wire branch_redirect_w = branch_request_effective_w;

assign squash_decode_o = kill_w;
// total reservations = head + tail + transport, bounded by two.
// Raw return transfers ownership and therefore does not itself free credit.
// A nonempty slot admitted this cycle does free credit, including full FIFO.
wire request_credit_w = !skid_valid_q || slot_admission_w ||
                        (!second_valid_q && !icache_fetch_q);
wire transport_ready_w = !icache_fetch_q || icache_valid_i;
assign icache_rd_o = active_q && transport_ready_w && request_credit_w &&
                     !younger_kill_w;
assign icache_pc_o = {pc_f_q[31:2], 2'b0};
assign icache_priv_o = priv_f_q;
assign icache_flush_o = fetch_invalidate_i;
assign icache_invalidate_o = 1'b0;

// Decode's squash has priority over capture. Keep valid independent of the
// older redirect combinational cone, while predictor admission excludes kill.
assign fetch_valid_o = skid_valid_q;
assign fetch_instr_o = skid_buffer_q[31:0];
assign fetch_pc_o = skid_buffer_q[63:32];
assign fetch_fault_fetch_o = skid_buffer_q[64];
assign fetch_fault_page_o = skid_buffer_q[65];

always @(posedge clk_i or posedge rst_i)
if (rst_i)
begin
    active_q <= 1'b0;
    branch_q <= 1'b0;
    pc_f_q <= 32'b0;
    priv_f_q <= `PRIV_MACHINE;
end
else if (branch_request_effective_w)
begin
    active_q <= 1'b1;
    branch_q <= 1'b1;
    pc_f_q <= branch_pc_effective_w;
    priv_f_q <= branch_priv_effective_w;
end
else if (taken_admission_w)
begin
    pc_f_q <= predictor_target_w;
    priv_f_q <= slot_priv_q;
end
else if (request_fire_w)
begin
    branch_q <= 1'b0;
    pc_f_q <= {pc_f_q[31:2],2'b0} + 32'd4;
end

// A redirect poisons an accepted request; only its actual raw return drains
// it. Same-cycle redirect/return drains old ownership without filling a slot.
always @(posedge clk_i or posedge rst_i)
if (rst_i)
begin
    icache_fetch_q <= 1'b0;
    pc_d_q <= 32'b0;
    owner_priv_q <= `PRIV_MACHINE;
    owner_poison_q <= 1'b0;
end
else if (request_fire_w)
begin
    // Return and replacement can share an edge. FIFO captures the old owner;
    // these FFs capture only the new accepted request's complete identity.
    icache_fetch_q <= 1'b1;
    pc_d_q <= icache_pc_o;
    owner_priv_q <= icache_priv_o;
    owner_poison_q <= 1'b0;
end
else if (icache_valid_i && icache_fetch_q)
begin
    icache_fetch_q <= 1'b0;
    owner_poison_q <= 1'b0;
end
else if (younger_kill_w && icache_fetch_q)
    owner_poison_q <= 1'b1;

// Two physical payload slots form a circular FIFO. Only owned raw
// responses write wide data; pop/redirect changes one-bit indices and the
// original valid/poison control. No ready/kill cone drives wide write CE.
// Logical head/tail aliases preserve the original observable queue order.
wire payload_return_w=icache_valid_i && icache_fetch_q && !owner_poison_q;
always @(posedge clk_i or posedge rst_i)
 if(rst_i) begin
  fetch_slot0_q<={`PRIV_MACHINE,66'b0};
  fetch_slot1_q<={`PRIV_MACHINE,66'b0};
  fetch_read_slot_q<=1'b0;fetch_write_slot_q<=1'b0;
 end else begin
  if(payload_return_w) begin
   if(fetch_write_slot_q)
    fetch_slot1_q<={owner_priv_q,icache_page_fault_i,icache_error_i,pc_d_q,icache_inst_i};
   else fetch_slot0_q<={owner_priv_q,icache_page_fault_i,icache_error_i,pc_d_q,icache_inst_i};
  end
  if(younger_kill_w) begin
   fetch_read_slot_q<=1'b0;fetch_write_slot_q<=1'b0;
  end else begin
   if(slot_admission_w)fetch_read_slot_q<=!fetch_read_slot_q;
   if(raw_to_queue_w)fetch_write_slot_q<=!fetch_write_slot_q;
  end
 end

// Same-edge invariant: every bank bit == fetch_read_slot_q. Reset sets all
// zero; kill sets all zero; a pop writes the same inverted OLD index to all;
// otherwise all hold. This adds physical copies, not a pipeline stage.
always @(posedge clk_i or posedge rst_i)
if (rst_i) fetch_read_bank_q <= 9'b0;
else if (younger_kill_w) fetch_read_bank_q <= 9'b0;
else if (slot_admission_w) fetch_read_bank_q <= {9{!fetch_read_slot_q}};

always @(posedge clk_i or posedge rst_i)
if (rst_i)
begin
    skid_valid_q <= 1'b0;
    second_valid_q <= 1'b0;
end
else if (younger_kill_w)
begin
    // External redirect discards all queued instructions. Taken admission
    // consumes its head and discards only younger queue/transport contents.
    skid_valid_q <= 1'b0;
    second_valid_q <= 1'b0;
end
else if (slot_admission_w)
begin
    if (second_valid_q)
    begin
        skid_valid_q <= 1'b1;
        second_valid_q <= raw_to_queue_w;
        if (raw_to_queue_w)
        begin
        end
    end
    else
    begin
        skid_valid_q <= raw_to_queue_w;
        if (raw_to_queue_w)
        begin
        end
        second_valid_q <= 1'b0;
    end
end
else if (raw_to_queue_w)
begin
    if (!skid_valid_q)
    begin
        skid_valid_q <= 1'b1;
    end
    else
    begin
        second_valid_q <= 1'b1;
    end
end

// Simulation observation only, unused by functional control.
wire profile_fetch_request_w = request_fire_w;
wire profile_fetch_wait_w = icache_fetch_q;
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
    ,.BTB_TARGET_ONLY(ENABLE_BRANCH_PREDICTOR_REDIRECT)
    ,.ENABLE_CACHED_BTB_METADATA(ENABLE_BRANCH_PREDICTOR_REDIRECT && ENABLE_CACHED_BTB_METADATA)
    ,.PARALLEL_RESOLVE_COMPARE(PARALLEL_RESOLVE_COMPARE)
    ,.ENTRIES(ENABLE_BRANCH_PREDICTOR_REDIRECT ? 64 : 16)
    ,.INDEX_BITS(ENABLE_BRANCH_PREDICTOR_REDIRECT ? 6 : 4)
)
u_predictor
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.fetch_valid_i(fetch_valid_o)
    ,.fetch_accept_i(slot_admission_w)
    ,.fetch_pc_i(fetch_pc_o)
    ,.fetch_instr_i(fetch_instr_o)
    ,.fetch_fault_i(fetch_fault_fetch_o | fetch_fault_page_o)
    ,.flush_i(predictor_flush_i)
    ,.redirect_flush_i(branch_request_i && !branch_csr_request_i)
    ,.fetch_priv_i(slot_priv_q)
    ,.resolve_valid_i(branch_exec_request_i)
    ,.resolve_taken_i(branch_exec_is_taken_i)
    ,.resolve_source_i(branch_exec_source_i)
    ,.resolve_pc_i(branch_exec_pc_i)
    ,.resolve_target_i(branch_exec_target_i)
    ,.resolve_sequential_i(branch_exec_sequential_i)
    ,.resolve_select_i(branch_exec_select_i)
    ,.branch_d_valid_i(branch_d_request_i)
    ,.branch_d_source_i(branch_d_source_i)
    ,.branch_d_pc_i(branch_pc_i)
    ,.predict_valid_o(predictor_valid_w)
    ,.predict_taken_o(predictor_taken_w)
    ,.predict_taken_candidate_o(predictor_taken_candidate_w)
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

assign predictor_recover_o = predictor_recover_effective_w;
assign predictor_suppress_o = predictor_suppress_w;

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
