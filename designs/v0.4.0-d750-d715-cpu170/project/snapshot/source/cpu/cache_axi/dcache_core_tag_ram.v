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
// DCache 单路 Tag RAM：256 x 21 位，字段为 valid[20]、dirty[19]、地址 tag[18:0]。
// addr0_i 查找当前组，addr1_i 更新维护/访存对应组；上层两路实例并行比较命中。
module dcache_core_tag_ram
#(
    parameter integer SPLIT_READ_ADDR = 0
)
(
    // Inputs
     input           clk0_i
    ,input           rst0_i
    ,input  [  7:0]  addr0_i
    ,input           clk1_i
    ,input           rst1_i
    ,input  [  7:0]  addr1_i
    ,input  [ 20:0]  data1_i
    ,input           wr1_i
    // Optional speculative read addresses. Ignored when SPLIT_READ_ADDR=0.
    ,input  [  7:0]  addr_a_i
    ,input  [  7:0]  addr_b_i
    ,input           read_sel_i

    // Outputs
    ,output [ 20:0]  data0_o
    ,output [20:0] raw_a_o
    ,output [20:0] raw_b_o
    ,output read_sel_o
);



//-----------------------------------------------------------------
// Tag RAM 0KB (256 x 21)
// Mode: Write First
//-----------------------------------------------------------------
/* verilator lint_off MULTIDRIVEN */
// 本实现只使用 clk1_i 更新 RAM 和读输出，clk0_i/rst0_i/rst1_i 为保留接口。
// 当前两时钟在 dcache_core 中接同一 clk_i；这里不是两个独立时钟域的 RAM 模型。
reg [20:0]   ram [255:0] /*verilator public*/ /* synthesis syn_ramstyle="lut_ram" */;
/* verilator lint_on MULTIDRIVEN */

generate
if (SPLIT_READ_ADDR == 0) begin : g_single_read
    reg [20:0] ram_read0_q;
    // Original write-first, one-cycle read semantics; reset pins are reserved.
    always @(posedge clk1_i) begin
        if (wr1_i)
            ram[addr1_i] = data1_i;
        ram_read0_q = ram[addr0_i];
    end
    assign data0_o = ram_read0_q;
    assign raw_a_o = ram_read0_q;
    assign raw_b_o = ram_read0_q;
    assign read_sel_o = 1'b0;
end else begin : g_split_read
    reg [20:0] ram_read_a_q;
    reg [20:0] ram_read_b_q;
    reg read_sel_q;
    // Both candidate addresses are read on the original edge, after the same
    // blocking write. Either same-address collision therefore stays write-first.
    // The late prefetch decision reaches only this one-bit selector register,
    // never a tag-memory read address. Selecting the registered read values
    // keeps the original single-cycle interface and between-edge stability.
    always @(posedge clk1_i) begin
        if (wr1_i)
            ram[addr1_i] = data1_i;
        ram_read_a_q = ram[addr_a_i];
        ram_read_b_q = ram[addr_b_i];
        read_sel_q = read_sel_i;
    end
    assign data0_o = read_sel_q ? ram_read_a_q : ram_read_b_q;
    assign raw_a_o = ram_read_a_q;
    assign raw_b_o = ram_read_b_q;
    assign read_sel_o = read_sel_q;
end
endgenerate


endmodule
