//-----------------------------------------------------------------
//                         RISC-V Top
//                            V0.6
//                     Ultra-Embedded.com
//                     Copyright 2014-2019
//
//                   admin@ultra-embedded.com
//
//                       License: BSD
//-----------------------------------------------------------------
//
// Copyright (c) 2014, Ultra-Embedded.com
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

//-----------------------------------------------------------------
//                          Generated File
//-----------------------------------------------------------------
// 非缓存访存适配器：核心请求先入 FIFO，再转换为对齐的单拍 pmem 读/写。
// 可缓冲两笔核心请求，但同一时刻最多发出一笔等待完成的外存事务，保持 MMIO 顺序。
// 核心请求标签另存 FIFO，完成时原样返回；数据大小由核心的字节写掩码表达。
module dcache_if_pmem
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input  [ 31:0]  mem_addr_i
    ,input  [ 31:0]  mem_data_wr_i
    ,input           mem_rd_i
    ,input  [  3:0]  mem_wr_i
    ,input           mem_cacheable_i
    ,input  [ 10:0]  mem_req_tag_i
    ,input           mem_invalidate_i
    ,input           mem_writeback_i
    ,input           mem_flush_i
    ,input           outport_accept_i
    ,input           outport_ack_i
    ,input           outport_error_i
    ,input  [ 31:0]  outport_read_data_i

    // Outputs
    ,output [ 31:0]  mem_data_rd_o
    ,output          mem_accept_o
    ,output          mem_ack_o
    ,output          mem_error_o
    ,output [ 10:0]  mem_resp_tag_o
    ,output [  3:0]  outport_wr_o
    ,output          outport_rd_o
    ,output [  7:0]  outport_len_o
    ,output [ 31:0]  outport_addr_o
    ,output [ 31:0]  outport_write_data_o
);





//-------------------------------------------------------------
// Description:
// Bridges between dcache_if -> AXI4/AXI4-Lite.
// Allows 1 outstanding transaction, but can buffer upto 
// REQUEST_BUFFER dcache_if requests before back-pressuring.
//-------------------------------------------------------------

//-------------------------------------------------------------
// Request FIFO
//-------------------------------------------------------------
// Accepts from both FIFOs
wire          res_accept_w;
wire          req_accept_w;

// Output accept
wire          request_complete_w;

wire          req_pop_w   = request_complete_w;
wire          req_valid_w;
wire [70-1:0] req_w;

// Cache requests are dropped
// NOTE: Should not actually end up here if configured correctly.
// 非缓存路径没有缓存行可维护；维护请求标为 drop，稍后本地 ack，不发实际读写。
// 正常 LSU 会把维护请求强制路由到缓存支路，此处理主要保证旁路接口完整。
wire          drop_req_w   = mem_invalidate_i || mem_writeback_i || mem_flush_i;
wire          request_w    = drop_req_w || mem_rd_i || mem_wr_i != 4'b0;

// Push on transaction and other FIFO not full
wire          req_push_w   = request_w && res_accept_w;

// 请求 FIFO 保存 {丢弃标志, 读标志, 写掩码, 写数据, 地址}，占用与响应 FIFO 成对控制。
// 只有两边都有空间时 mem_accept_o 才为 1，避免请求已接收但没有位置保存响应标签。
dcache_if_pmem_fifo
#( 
    .WIDTH(32+32+4+1+1),
    .EARLY_WRITE_FREE_SLOT(1),
    .DEPTH(2),
    .ADDR_W(1)
)
u_req
(
    .clk_i(clk_i),
    .rst_i(rst_i),

    // Input side
    .data_in_i({drop_req_w, mem_rd_i, mem_wr_i, mem_data_wr_i, mem_addr_i}),
    .push_i(req_push_w),
    .accept_o(req_accept_w),

    // Outputs
    .valid_o(req_valid_w),
    .data_out_o(req_w),
    .pop_i(req_pop_w)
);

assign mem_accept_o = req_accept_w & res_accept_w;

//-------------------------------------------------------------
// Response Tracking FIFO
// 请求标签不发送到 AXI，而按顺序在本地排队；外存 ack 弹出对应的 FIFO 队首。
// 每个单拍事务恰好产生一次 mem_ack_o，当前标签只在该完成拍对核心有意义。
//-------------------------------------------------------------
// Push on transaction and other FIFO not full
wire res_push_w = request_w && req_accept_w;

dcache_if_pmem_fifo
#( 
    .WIDTH(11),
    .DEPTH(2),
    .ADDR_W(1)
)
u_resp
(
    .clk_i(clk_i),
    .rst_i(rst_i),

    // Input side
    .data_in_i(mem_req_tag_i),
    .push_i(res_push_w),
    .accept_o(res_accept_w),

    // Outputs
    .valid_o(), // UNUSED
    .data_out_o(mem_resp_tag_o),
    .pop_i(mem_ack_o)
);

//-------------------------------------------------------------
// Request
//-------------------------------------------------------------
// 已发出事务未完成时不再发送队首请求；完成同拍可允许下一事务开始。
// outport_accept_i 只表示请求已被下级接受，真正完成仍须等待 outport_ack_i。
reg  request_pending_q;
wire request_in_progress_w  = request_pending_q & !mem_ack_o;

wire req_is_read_w          = ((req_valid_w & !request_in_progress_w) ? req_w[68] : 1'b0);
wire req_is_write_w         = ((req_valid_w & !request_in_progress_w) ? ~req_w[68] : 1'b0);
wire req_is_drop_w          = ((req_valid_w & !request_in_progress_w) ? req_w[69] : 1'b0);

// 所有旁路事务 LEN=0，地址低两位清零；SB/SH 用 wr 掩码保留目标字节。
// 读出的完整 32 位字由核心 LSU 再截取/扩展，外存无需执行非对齐窄访问。
assign outport_wr_o         = req_is_write_w ? req_w[67:64] : 4'b0;
assign outport_rd_o         = req_is_read_w;
assign outport_len_o        = 8'd0;
assign outport_addr_o       = {req_w[31:2], 2'b0};
assign outport_write_data_o = req_w[63:32];

assign request_complete_w   = req_is_drop_w || ((outport_rd_o || outport_wr_o != 4'b0) && outport_accept_i);

// Outstanding Request Tracking
// 队首发送或本地 drop 后置 pending；完成后清除。发送与完成同拍时保留新 pending。
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    request_pending_q <= 1'b0;
else if (request_complete_w)
    request_pending_q <= 1'b1;
else if (mem_ack_o)
    request_pending_q <= 1'b0;

//-------------------------------------------------------------
// Response
//-------------------------------------------------------------
// drop 的维护请求下一拍产生本地 ack，使标签 FIFO 与普通外存事务同样前进。
// 普通错误直接透传下级，不在这里重新解释 AXI RESP 或改变返回数据。
reg dropped_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    dropped_q <= 1'b0;
else if (req_is_drop_w)
    dropped_q <= 1'b1;
else
    dropped_q <= 1'b0;

assign mem_ack_o     = dropped_q || outport_ack_i;
assign mem_data_rd_o = outport_read_data_i;
assign mem_error_o   = outport_error_i;


endmodule

// 小型同步 FIFO：写入在时钟沿完成，队首组合输出，pop 后下一队首立即可见。
// 复位只清指针/计数，不清 RAM；data_out_o 在 valid_o=0 时没有有效数据含义。
module dcache_if_pmem_fifo
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
    parameter WIDTH   = 8,
    parameter DEPTH   = 4,
    parameter ADDR_W  = 2,
    // Opt in only for the request FIFO. Requires known reset/control after reset.
    // Unoccupied slot data may change; occupied records and handshake stay exact.
    parameter EARLY_WRITE_FREE_SLOT = 0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     input               clk_i
    ,input               rst_i
    ,input  [WIDTH-1:0]  data_in_i
    ,input               push_i
    ,input               pop_i

    // Outputs
    ,output [WIDTH-1:0]  data_out_o
    ,output              accept_o
    ,output              valid_o
);

//-----------------------------------------------------------------
// Local Params
//-----------------------------------------------------------------
localparam COUNT_W = ADDR_W + 1;

//-----------------------------------------------------------------
// Registers
//-----------------------------------------------------------------
reg [WIDTH-1:0]   ram_q[DEPTH-1:0];
reg [ADDR_W-1:0]  rd_ptr_q;
reg [ADDR_W-1:0]  wr_ptr_q;
reg [COUNT_W-1:0] count_q;

//-----------------------------------------------------------------
// Sequential
// push && accept 才写入，pop && valid 才移出；同时有效 push/pop 不改变占用数。
// 满时 accept=0，即使同拍 pop 也不会额外接收一笔；上游必须遵守 accept 背压。
//-----------------------------------------------------------------
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    count_q   <= {(COUNT_W) {1'b0}};
    rd_ptr_q  <= {(ADDR_W) {1'b0}};
    wr_ptr_q  <= {(ADDR_W) {1'b0}};
end
else
begin
    // The current write slot is unoccupied whenever accept_o is true.
    // Capture payload early; only an accepted push advances ownership.
    if ((EARLY_WRITE_FREE_SLOT != 0) ? accept_o : (push_i & accept_o))
        ram_q[wr_ptr_q] <= data_in_i;
    if (push_i & accept_o)
        wr_ptr_q <= wr_ptr_q + 1;

    // Pop
    if (pop_i & valid_o)
        rd_ptr_q      <= rd_ptr_q + 1;

    // Count up
    if ((push_i & accept_o) & ~(pop_i & valid_o))
        count_q <= count_q + 1;
    // Count down
    else if (~(push_i & accept_o) & (pop_i & valid_o))
        count_q <= count_q - 1;
end

//-------------------------------------------------------------------
// Combinatorial
//-------------------------------------------------------------------
// P7F1_DEPTH_TWO_OCCUPANCY_BEGIN
// The depth-two configuration uses unconditional Boolean next-state D inputs.
// Accepted push/pop and occupied payload/pointers retain the parent contract;
// no look-ahead acceptance while full and no change to the response latency.
generate if (DEPTH == 2 && ADDR_W == 1) begin : gen_depth_two_occupancy
    reg any_q;
    reg full_q;
    always @(posedge clk_i or posedge rst_i)
    if (rst_i) begin
        any_q <= 1'b0;
        full_q <= 1'b0;
    end else begin
        any_q <= (any_q & (full_q | ~pop_i)) | (~full_q & push_i);
        full_q <= ~pop_i & (full_q | (any_q & push_i));
    end
    assign valid_o = any_q;
    assign accept_o = ~full_q;
end else begin : gen_generic_occupancy
    assign valid_o = (count_q != 0);
    assign accept_o = (count_q != DEPTH);
end endgenerate
// P7F1_DEPTH_TWO_OCCUPANCY_END

// ADDR_W/DEPTH 必须匹配指针环绕方式；本模块当前实例均为 2 深度、1 位指针。
assign data_out_o    = ram_q[rd_ptr_q];



endmodule
