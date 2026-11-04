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
// ICache 单路 Tag RAM：256 个组，每项 20 位，字段为 valid[19] + 地址 tag[18:0]。
// addr_i 是地址 [12:5] 的组号；两路独立实例以同一个组号并行查找。
module icache_tag_ram #(parameter integer CAPTURE_HIT=0)
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input  [  7:0]  addr_i
    ,input  [ 19:0]  data_i
    ,input           wr_i
    ,input [18:0] compare_tag_i
    ,output hit_o

    // Outputs
    ,output [ 19:0]  data_o
);




//-----------------------------------------------------------------
// Single Port RAM 0KB
// Mode: Read First
//-----------------------------------------------------------------
// rst_i 为接口保留信号，不直接清 RAM；复位后 icache 的 FLUSH 状态逐组写零。
reg [19:0]   ram [255:0] /*verilator public*/ /* synthesis syn_ramstyle="lut_ram" */;
reg [19:0]   ram_read_q;
reg hit_q;

// Synchronous write
// 非阻塞写入与同步读出实现 Read First：写同一组时，输出仍是该沿之前的 Tag。
// 上层在末拍回填时提交新 Tag，再通过 RELOOKUP 重新读取，不能当拍使用新 Tag。
always @ (posedge clk_i)
begin
    if (wr_i)
        ram[addr_i] <= data_i;
    ram_read_q <= ram[addr_i];
    // Read-first: sample pre-write contents just like ram_read_q.
    if(CAPTURE_HIT)hit_q <= ram[addr_i][19] ? (ram[addr_i][18:0]==compare_tag_i) : 1'b0;
end

// data_o 只代表上一时钟沿所采样组号的内容；命中比较需与已寄存的取指地址对齐。
assign data_o = ram_read_q;
assign hit_o=CAPTURE_HIT ? hit_q : 1'b0;



endmodule
