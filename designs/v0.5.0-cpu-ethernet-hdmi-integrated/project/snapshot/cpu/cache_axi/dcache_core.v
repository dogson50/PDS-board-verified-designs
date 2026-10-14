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
// 可缓存数据访存的核心：16 KiB 两路组相联，采用写回和读/写缺失分配。
// 核心侧 accept 接受地址/数据/维护操作，ack 返回完成；响应标签从请求缓冲原样返回。
// 外存侧 pmem 读一次请求返回多次数据 ack，写回逐拍提交后等待一次写完成 ack。
// 非缓存旁路不经过本模块，由 dcache.v 内的 dcache_if_pmem 负责。
module dcache_core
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



//-----------------------------------------------------------------
// This cache instance is 2 way set associative.
// The total size is 16KB.
// The replacement policy is a limited pseudo random scheme
// (between lines, toggling on line thrashing).
// The cache is a write back cache, with allocate on read and write.
//-----------------------------------------------------------------
// 地址拆分：tag=addr[31:13]，组号=addr[12:5]，行内字号=addr[4:2]。
// 每行 32 字节即 8 拍 32 位数据；每路 256 行、8 KiB，合计 16 KiB。
// Tag[20] 为 valid，Tag[19] 为 dirty，Tag[18:0] 保存完整地址的高 19 位。
// Number of ways
localparam DCACHE_NUM_WAYS           = 2;

// Number of cache lines
localparam DCACHE_NUM_LINES          = 256;
localparam DCACHE_LINE_ADDR_W        = 8;

// Line size (e.g. 32-bytes)
localparam DCACHE_LINE_SIZE_W        = 5;
localparam DCACHE_LINE_SIZE          = 32;
localparam DCACHE_LINE_WORDS         = 8;

// Request -> tag address mapping
localparam DCACHE_TAG_REQ_LINE_L     = 5;  // DCACHE_LINE_SIZE_W
localparam DCACHE_TAG_REQ_LINE_H     = 12; // DCACHE_LINE_ADDR_W+DCACHE_LINE_SIZE_W-1
localparam DCACHE_TAG_REQ_LINE_W     = 8;  // DCACHE_LINE_ADDR_W
`define DCACHE_TAG_REQ_RNG          DCACHE_TAG_REQ_LINE_H:DCACHE_TAG_REQ_LINE_L

// Tag fields
`define CACHE_TAG_ADDR_RNG          18:0
localparam CACHE_TAG_ADDR_BITS       = 19;
localparam CACHE_TAG_DIRTY_BIT       = CACHE_TAG_ADDR_BITS + 0;
localparam CACHE_TAG_VALID_BIT       = CACHE_TAG_ADDR_BITS + 1;
localparam CACHE_TAG_DATA_W          = CACHE_TAG_ADDR_BITS + 2;

// Tag compare bits
localparam DCACHE_TAG_CMP_ADDR_L     = DCACHE_TAG_REQ_LINE_H + 1;
localparam DCACHE_TAG_CMP_ADDR_H     = 32-1;
localparam DCACHE_TAG_CMP_ADDR_W     = DCACHE_TAG_CMP_ADDR_H - DCACHE_TAG_CMP_ADDR_L + 1;
`define   DCACHE_TAG_CMP_ADDR_RNG   31:13

// Address mapping example:
//  31          16 15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
// |--------------|  |  |  |  |  |  |  |  |  |  |  |  |  |  |  |  |
//  +--------------------+  +--------------------+   +------------+
//  |  Tag address.      |  |   Line address     |      Address 
//  |                    |  |                    |      within line
//  |                    |  |                    |
//  |                    |  |                    |- DCACHE_TAG_REQ_LINE_L
//  |                    |  |- DCACHE_TAG_REQ_LINE_H
//  |                    |- DCACHE_TAG_CMP_ADDR_L
//  |- DCACHE_TAG_CMP_ADDR_H

//-----------------------------------------------------------------
// States
//-----------------------------------------------------------------
// RESET 扫描清 Tag；LOOKUP 处理命中或启动缺失；REFILL 读入整行，READ/WRITE 重新访问。
// 替换脏行时 EVICT 输出 8 拍，EVICT_WAIT 等待写响应，然后回填新行。
// FLUSH_ADDR/FLUSH 遍历所有组并写回脏行；WRITEBACK/INVALIDATE 针对指定地址维护。
localparam STATE_W           = 4;
localparam STATE_RESET       = 4'd0;
localparam STATE_FLUSH_ADDR  = 4'd1;
localparam STATE_FLUSH       = 4'd2;
localparam STATE_LOOKUP      = 4'd3;
localparam STATE_READ        = 4'd4;
localparam STATE_WRITE       = 4'd5;
localparam STATE_REFILL      = 4'd6;
localparam STATE_EVICT       = 4'd7;
localparam STATE_EVICT_WAIT  = 4'd8;
localparam STATE_INVALIDATE  = 4'd9;
localparam STATE_WRITEBACK   = 4'd10;

// States
reg [STATE_W-1:0]           next_state_r;
reg enter_eviction_r;
reg enter_refill_r;
reg lookup_prefetch_r;
reg [STATE_W-1:0]           state_q;

// Declare cross-block signals before procedural use (ModelSim Verilog mode).
wire tag_hit_any_m_w;
wire tag0_hit_m_w;
wire tag1_hit_m_w;
wire [31:0] data0_data_out_m_w;
wire [31:0] data1_data_out_m_w;
reg [DCACHE_TAG_REQ_LINE_W-1:0] flush_addr_q;

//-----------------------------------------------------------------
// Request buffer
//-----------------------------------------------------------------
// 请求在 accept 时进入 m 阶段缓冲，与同步 RAM 的下一拍读出对齐。
// 命中时可以一边完成旧请求一边接收新请求；缺失时保留原地址/写掩码/标签直到处理完。
// 维护标志也保存在缓冲中，完成后才向核心 ack，避免维护过程提前释放。
reg [31:0] mem_addr_m_q;
reg [31:0] mem_data_m_q;
reg [3:0]  mem_wr_m_q;
reg        mem_rd_m_q;
reg [10:0] mem_tag_m_q;
reg        mem_inval_m_q;
reg        mem_writeback_m_q;
reg        mem_flush_m_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    mem_addr_m_q      <= 32'b0;
    mem_data_m_q      <= 32'b0;
    mem_wr_m_q        <= 4'b0;
    mem_rd_m_q        <= 1'b0;
    mem_tag_m_q       <= 11'b0;
    mem_inval_m_q     <= 1'b0;
    mem_writeback_m_q <= 1'b0;
    mem_flush_m_q     <= 1'b0;
end
else if (mem_accept_o)
begin
    mem_addr_m_q      <= mem_addr_i;
    mem_data_m_q      <= mem_data_wr_i;
    mem_wr_m_q        <= mem_wr_i;
    mem_rd_m_q        <= mem_rd_i;
    mem_tag_m_q       <= mem_req_tag_i;
    mem_inval_m_q     <= mem_invalidate_i;
    mem_writeback_m_q <= mem_writeback_i;
    mem_flush_m_q     <= mem_flush_i;
end
else if (mem_ack_o)
begin
    mem_addr_m_q      <= 32'b0;
    mem_data_m_q      <= 32'b0;
    mem_wr_m_q        <= 4'b0;
    mem_rd_m_q        <= 1'b0;
    mem_tag_m_q       <= 11'b0;
    mem_inval_m_q     <= 1'b0;
    mem_writeback_m_q <= 1'b0;
    mem_flush_m_q     <= 1'b0;
end

// 只在 LOOKUP 状态接收新请求；旧请求缺失时暂停，先执行完整驱逐/回填。
// 旧请求写且新请求读同一个 32 位字时也暂停一拍，避免 Data RAM Read First 返回旧字。
// 此处精确比较地址 [31:2]，并非限制整条缓存行内的所有后续读取。
reg mem_accept_r;

always @ *
begin
    mem_accept_r = 1'b0;

    if (state_q == STATE_LOOKUP)
    begin
        // Previous access missed - do not accept new requests
        if ((mem_rd_m_q || (mem_wr_m_q != 4'b0)) && !tag_hit_any_m_w)
            mem_accept_r = 1'b0;
        // Write followed by read - detect writes to the same line, or addresses which alias in tag lookups
        else if ((|mem_wr_m_q) && mem_rd_i && mem_addr_i[31:2] == mem_addr_m_q[31:2])
            mem_accept_r = 1'b0;
        else
            mem_accept_r = 1'b1;
    end
end

assign mem_accept_o = mem_accept_r;

// Tag comparison address
wire [DCACHE_TAG_CMP_ADDR_W-1:0] req_addr_tag_cmp_m_w = mem_addr_m_q[`DCACHE_TAG_CMP_ADDR_RNG];

assign mem_resp_tag_o = mem_tag_m_q;

//-----------------------------------------------------------------
// Registers / Wires
//-----------------------------------------------------------------
reg [0:0]  replace_way_q;

wire  [  3:0]  pmem_wr_w;
wire           pmem_rd_w;
wire  [  7:0]  pmem_len_w;
wire           pmem_last_w;
wire  [ 31:0]  pmem_addr_w;
wire  [ 31:0]  pmem_write_data_w;
wire           pmem_accept_w;
wire           pmem_ack_w;
wire           pmem_error_w;
wire [ 31:0]   pmem_read_data_w;

wire           evict_way_w;
wire           tag_dirty_any_m_w;
wire           tag_hit_and_dirty_m_w;

reg            flushing_q;

//-----------------------------------------------------------------
// TAG RAMS
//-----------------------------------------------------------------
// Tag 读端口预取本拍输入组号，写端口更新已锁存请求组号，支持命中路径的流水处理。
// 维护/缺失时锁定请求地址；flush 改用扫描组号；RESET 写零而不依赖 RAM 内部复位。
reg [DCACHE_TAG_REQ_LINE_W-1:0] tag_addr_x_r;
reg [DCACHE_TAG_REQ_LINE_W-1:0] tag_addr_m_r;
reg [DCACHE_TAG_REQ_LINE_W-1:0] tag_addr_b_r;
reg tag_read_sel_r;

// Tag RAM address
always @ *
begin
    // Read both possible addresses before the late state decision. The held
    // read address is deliberately NOT the write address: during RESET the
    // original read uses mem_addr_m_q while the write sweeps flush_addr_q.
    tag_addr_b_r = mem_addr_m_q[`DCACHE_TAG_REQ_RNG];
    if (flushing_q)
        tag_addr_b_r = flush_addr_q;
    // Match the original procedural if semantics, including unknown condition
    // falling through to held/flush rather than a four-state ternary merge.
    tag_read_sel_r = 1'b0;
    if (lookup_prefetch_r)
        tag_read_sel_r = 1'b1;

    // Read Port (legacy address is retained only on the ignored compatibility input)
    tag_addr_x_r = mem_addr_i[`DCACHE_TAG_REQ_RNG];

    // Lookup
    if (lookup_prefetch_r)
        tag_addr_x_r = mem_addr_i[`DCACHE_TAG_REQ_RNG];
    // Cache flush
    else if (flushing_q)
        tag_addr_x_r = flush_addr_q;
    else
        tag_addr_x_r = mem_addr_m_q[`DCACHE_TAG_REQ_RNG];        

    // Write Port
    tag_addr_m_r = flush_addr_q;

    // Cache flush
    if (flushing_q || state_q == STATE_RESET)
        tag_addr_m_r = flush_addr_q;
    // Line refill / write
    else
        tag_addr_m_r = mem_addr_m_q[`DCACHE_TAG_REQ_RNG];
end

// Tag RAM write data
// 普通写命中或回填后写设 dirty=1；整行回填设 valid=1/dirty=0。
// INVALIDATE 直接清有效位及 dirty，不写回脏数据，调用方须先确保可以丢弃该行。
// FLUSH 遇到脏行先写回，待该组两路都干净后才清两路 Tag。
reg [CACHE_TAG_DATA_W-1:0] tag_data_in_m_r;
always @ *
begin
    tag_data_in_m_r = {(CACHE_TAG_DATA_W){1'b0}};

    // Cache flush
    if (state_q == STATE_FLUSH || state_q == STATE_RESET || flushing_q)
        tag_data_in_m_r = {(CACHE_TAG_DATA_W){1'b0}};
    // Line refill
    else if (state_q == STATE_REFILL)
    begin
        tag_data_in_m_r[CACHE_TAG_VALID_BIT] = 1'b1;
        tag_data_in_m_r[CACHE_TAG_DIRTY_BIT] = 1'b0;
        tag_data_in_m_r[`CACHE_TAG_ADDR_RNG] = mem_addr_m_q[`DCACHE_TAG_CMP_ADDR_RNG];
    end
    // Invalidate - mark entry (if matching line) not valid (even if dirty...)
    else if (state_q == STATE_INVALIDATE)
    begin
        tag_data_in_m_r[CACHE_TAG_VALID_BIT] = 1'b0;
        tag_data_in_m_r[CACHE_TAG_DIRTY_BIT] = 1'b0;
        tag_data_in_m_r[`CACHE_TAG_ADDR_RNG] = mem_addr_m_q[`DCACHE_TAG_CMP_ADDR_RNG];
    end
    // Evict completion
    else if (state_q == STATE_EVICT_WAIT)
    begin
        tag_data_in_m_r[CACHE_TAG_VALID_BIT] = 1'b1;
        tag_data_in_m_r[CACHE_TAG_DIRTY_BIT] = 1'b0;
        tag_data_in_m_r[`CACHE_TAG_ADDR_RNG] = mem_addr_m_q[`DCACHE_TAG_CMP_ADDR_RNG];
    end
    // Write - mark entry as dirty
    else if (state_q == STATE_WRITE || (state_q == STATE_LOOKUP && (|mem_wr_m_q)))
    begin
        tag_data_in_m_r[CACHE_TAG_VALID_BIT] = 1'b1;
        tag_data_in_m_r[CACHE_TAG_DIRTY_BIT] = 1'b1;
        tag_data_in_m_r[`CACHE_TAG_ADDR_RNG] = mem_addr_m_q[`DCACHE_TAG_CMP_ADDR_RNG];
    end
end

// Tag RAM write enable (way 0)
reg tag0_write_m_r;
always @ *
begin
    tag0_write_m_r = 1'b0;

    // Cache flush (reset)
    if (state_q == STATE_RESET)
        tag0_write_m_r = 1'b1;
    // Cache flush
    else if (state_q == STATE_FLUSH)
        tag0_write_m_r = !tag_dirty_any_m_w;
    // Write - hit, mark as dirty
    else if (state_q == STATE_LOOKUP && (|mem_wr_m_q))
        tag0_write_m_r = tag0_hit_m_w;
    // Write - write after refill
    else if (state_q == STATE_WRITE)
        tag0_write_m_r = (replace_way_q == 0);
    // Write - mark entry as dirty
    else if (state_q == STATE_EVICT_WAIT && pmem_ack_w)
        tag0_write_m_r = (replace_way_q == 0);
    // Line refill
    else if (state_q == STATE_REFILL)
        tag0_write_m_r = pmem_ack_w && pmem_last_w && (replace_way_q == 0);
    // Invalidate - line matches address - invalidate
    else if (state_q == STATE_INVALIDATE)
        tag0_write_m_r = tag0_hit_m_w;
end

wire [CACHE_TAG_DATA_W-1:0] tag0_data_out_m_w;
wire [CACHE_TAG_DATA_W-1:0] tag0_raw_a_m_w;
wire [CACHE_TAG_DATA_W-1:0] tag0_raw_b_m_w;
wire tag0_read_sel_m_w;

dcache_core_tag_ram #(.SPLIT_READ_ADDR(1))
u_tag0
(
  .clk0_i(clk_i),
  .rst0_i(rst_i),
  .clk1_i(clk_i),
  .rst1_i(rst_i),

  // Read
  .addr0_i(tag_addr_x_r),
  .addr_a_i(mem_addr_i[`DCACHE_TAG_REQ_RNG]),
  .addr_b_i(tag_addr_b_r),
  .read_sel_i(tag_read_sel_r),
  .data0_o(tag0_data_out_m_w),
  .raw_a_o(tag0_raw_a_m_w),
  .raw_b_o(tag0_raw_b_m_w),
  .read_sel_o(tag0_read_sel_m_w),

  // Write
  .addr1_i(tag_addr_m_r),
  .data1_i(tag_data_in_m_r),
  .wr1_i(tag0_write_m_r)
);

wire                           tag0_valid_m_w     = tag0_data_out_m_w[CACHE_TAG_VALID_BIT];
wire                           tag0_dirty_m_w     = tag0_data_out_m_w[CACHE_TAG_DIRTY_BIT];
wire [CACHE_TAG_ADDR_BITS-1:0] tag0_addr_bits_m_w = tag0_data_out_m_w[`CACHE_TAG_ADDR_RNG];

// Tag hit?
// Compare registered raw reads before selecting a one-bit hit result.
wire tag0_hit_a_m_w /* synthesis syn_keep=1 */ = tag0_raw_a_m_w[CACHE_TAG_VALID_BIT] ?
    (tag0_raw_a_m_w[`CACHE_TAG_ADDR_RNG] == req_addr_tag_cmp_m_w) : 1'b0;
wire tag0_hit_b_m_w /* synthesis syn_keep=1 */ = tag0_raw_b_m_w[CACHE_TAG_VALID_BIT] ?
    (tag0_raw_b_m_w[`CACHE_TAG_ADDR_RNG] == req_addr_tag_cmp_m_w) : 1'b0;
wire tag0_dirty_a_m_w = tag0_raw_a_m_w[CACHE_TAG_VALID_BIT] && tag0_raw_a_m_w[CACHE_TAG_DIRTY_BIT];
wire tag0_dirty_b_m_w = tag0_raw_b_m_w[CACHE_TAG_VALID_BIT] && tag0_raw_b_m_w[CACHE_TAG_DIRTY_BIT];
assign tag0_hit_m_w = tag0_read_sel_m_w ? tag0_hit_a_m_w : tag0_hit_b_m_w;

// Tag RAM write enable (way 1)
reg tag1_write_m_r;
always @ *
begin
    tag1_write_m_r = 1'b0;

    // Cache flush (reset)
    if (state_q == STATE_RESET)
        tag1_write_m_r = 1'b1;
    // Cache flush
    else if (state_q == STATE_FLUSH)
        tag1_write_m_r = !tag_dirty_any_m_w;
    // Write - hit, mark as dirty
    else if (state_q == STATE_LOOKUP && (|mem_wr_m_q))
        tag1_write_m_r = tag1_hit_m_w;
    // Write - write after refill
    else if (state_q == STATE_WRITE)
        tag1_write_m_r = (replace_way_q == 1);
    // Write - mark entry as dirty
    else if (state_q == STATE_EVICT_WAIT && pmem_ack_w)
        tag1_write_m_r = (replace_way_q == 1);
    // Line refill
    else if (state_q == STATE_REFILL)
        tag1_write_m_r = pmem_ack_w && pmem_last_w && (replace_way_q == 1);
    // Invalidate - line matches address - invalidate
    else if (state_q == STATE_INVALIDATE)
        tag1_write_m_r = tag1_hit_m_w;
end

wire [CACHE_TAG_DATA_W-1:0] tag1_data_out_m_w;
wire [CACHE_TAG_DATA_W-1:0] tag1_raw_a_m_w;
wire [CACHE_TAG_DATA_W-1:0] tag1_raw_b_m_w;
wire tag1_read_sel_m_w;

dcache_core_tag_ram #(.SPLIT_READ_ADDR(1))
u_tag1
(
  .clk0_i(clk_i),
  .rst0_i(rst_i),
  .clk1_i(clk_i),
  .rst1_i(rst_i),

  // Read
  .addr0_i(tag_addr_x_r),
  .addr_a_i(mem_addr_i[`DCACHE_TAG_REQ_RNG]),
  .addr_b_i(tag_addr_b_r),
  .read_sel_i(tag_read_sel_r),
  .data0_o(tag1_data_out_m_w),
  .raw_a_o(tag1_raw_a_m_w),
  .raw_b_o(tag1_raw_b_m_w),
  .read_sel_o(tag1_read_sel_m_w),

  // Write
  .addr1_i(tag_addr_m_r),
  .data1_i(tag_data_in_m_r),
  .wr1_i(tag1_write_m_r)
);

wire                           tag1_valid_m_w     = tag1_data_out_m_w[CACHE_TAG_VALID_BIT];
wire                           tag1_dirty_m_w     = tag1_data_out_m_w[CACHE_TAG_DIRTY_BIT];
wire [CACHE_TAG_ADDR_BITS-1:0] tag1_addr_bits_m_w = tag1_data_out_m_w[`CACHE_TAG_ADDR_RNG];

// Tag hit?
// Compare registered raw reads before selecting a one-bit hit result.
wire tag1_hit_a_m_w /* synthesis syn_keep=1 */ = tag1_raw_a_m_w[CACHE_TAG_VALID_BIT] ?
    (tag1_raw_a_m_w[`CACHE_TAG_ADDR_RNG] == req_addr_tag_cmp_m_w) : 1'b0;
wire tag1_hit_b_m_w /* synthesis syn_keep=1 */ = tag1_raw_b_m_w[CACHE_TAG_VALID_BIT] ?
    (tag1_raw_b_m_w[`CACHE_TAG_ADDR_RNG] == req_addr_tag_cmp_m_w) : 1'b0;
wire tag1_dirty_a_m_w = tag1_raw_a_m_w[CACHE_TAG_VALID_BIT] && tag1_raw_a_m_w[CACHE_TAG_DIRTY_BIT];
wire tag1_dirty_b_m_w = tag1_raw_b_m_w[CACHE_TAG_VALID_BIT] && tag1_raw_b_m_w[CACHE_TAG_DIRTY_BIT];
assign tag1_hit_m_w = tag1_read_sel_m_w ? tag1_hit_a_m_w : tag1_hit_b_m_w;


// Both way selectors sample the same procedural literal on the original
// clock. After the first reset clock they are known and equal. Moving tag
// comparison across an X/Z selector is not a four-state commute guarantee.
wire tag_hit_any_a_m_w = tag0_hit_a_m_w | tag1_hit_a_m_w;
wire tag_hit_any_b_m_w = tag0_hit_b_m_w | tag1_hit_b_m_w;
wire tag_dirty_any_a_m_w = tag0_dirty_a_m_w | tag1_dirty_a_m_w;
wire tag_dirty_any_b_m_w = tag0_dirty_b_m_w | tag1_dirty_b_m_w;
wire tag_hit_and_dirty_a_m_w = (tag0_hit_a_m_w & tag0_raw_a_m_w[CACHE_TAG_DIRTY_BIT]) |
                             (tag1_hit_a_m_w & tag1_raw_a_m_w[CACHE_TAG_DIRTY_BIT]);
wire tag_hit_and_dirty_b_m_w = (tag0_hit_b_m_w & tag0_raw_b_m_w[CACHE_TAG_DIRTY_BIT]) |
                             (tag1_hit_b_m_w & tag1_raw_b_m_w[CACHE_TAG_DIRTY_BIT]);
assign tag_hit_any_m_w = tag0_read_sel_m_w ? tag_hit_any_a_m_w : tag_hit_any_b_m_w;
assign tag_dirty_any_m_w = tag0_read_sel_m_w ? tag_dirty_any_a_m_w : tag_dirty_any_b_m_w;
assign tag_hit_and_dirty_m_w = tag0_read_sel_m_w ? tag_hit_and_dirty_a_m_w : tag_hit_and_dirty_b_m_w;

// Original full selected tag values remain for eviction address/data and
// tag writes. Only boolean decisions use the speculative parallel reads.
localparam EVICT_ADDR_W = 32 - DCACHE_LINE_SIZE_W;
reg        evict_way_r;
reg [31:0] evict_data_r;
reg [EVICT_ADDR_W-1:0] evict_addr_r;
always @ *
begin
    evict_way_r  = 1'b0;
    evict_addr_r = flushing_q ? {tag0_addr_bits_m_w, flush_addr_q} :
                                {tag0_addr_bits_m_w, mem_addr_m_q[`DCACHE_TAG_REQ_RNG]};
    evict_data_r = data0_data_out_m_w;

    case (replace_way_q)
        1'd0:
        begin
            evict_way_r  = tag0_valid_m_w && tag0_dirty_m_w;
            evict_addr_r = flushing_q ? {tag0_addr_bits_m_w, flush_addr_q} :
                                        {tag0_addr_bits_m_w, mem_addr_m_q[`DCACHE_TAG_REQ_RNG]};
            evict_data_r = data0_data_out_m_w;
        end
        1'd1:
        begin
            evict_way_r  = tag1_valid_m_w && tag1_dirty_m_w;
            evict_addr_r = flushing_q ? {tag1_addr_bits_m_w, flush_addr_q} :
                                        {tag1_addr_bits_m_w, mem_addr_m_q[`DCACHE_TAG_REQ_RNG]};
            evict_data_r = data1_data_out_m_w;
        end
    endcase
end
reg evict_way_a_r;
reg evict_way_b_r;
always @ * begin
    evict_way_a_r = 1'b0;
    evict_way_b_r = 1'b0;
    // Preserve the original exact replace-way case, including its default0.
    case (replace_way_q)
    1'd0: begin evict_way_a_r = tag0_dirty_a_m_w; evict_way_b_r = tag0_dirty_b_m_w; end
    1'd1: begin evict_way_a_r = tag1_dirty_a_m_w; evict_way_b_r = tag1_dirty_b_m_w; end
    endcase
end
wire evict_way_a_w = (flushing_q || !tag_hit_any_a_m_w) && evict_way_a_r;
wire evict_way_b_w = (flushing_q || !tag_hit_any_b_m_w) && evict_way_b_r;
assign evict_way_w = tag0_read_sel_m_w ? evict_way_a_w : evict_way_b_w;
wire [EVICT_ADDR_W-1:0] evict_addr_w = evict_addr_r;
wire [31:0]             evict_data_w = evict_data_r;

// Direct one-bit decisions avoid decoding the complete next-state mux on
// tag selectors and Data RAM addresses. Keep the original procedural priority,
// including how an unknown if-condition falls through in RTL simulation.
reg enter_eviction_a_r;
reg enter_refill_a_r;
reg enter_eviction_b_r;
reg enter_refill_b_r;
// ADS UG990102 section 8.2.12 preserves these four connected one-bit nets.
// Together with the four kept per-way hit results, this prevents resource
// sharing from moving tag selection back in front of comparison/predicates.
// The 21-bit raw tags themselves remain free to optimize.
wire enter_eviction_a_w /* synthesis syn_keep=1 */ = enter_eviction_a_r;
wire enter_refill_a_w   /* synthesis syn_keep=1 */ = enter_refill_a_r;
wire enter_eviction_b_w /* synthesis syn_keep=1 */ = enter_eviction_b_r;
wire enter_refill_b_w   /* synthesis syn_keep=1 */ = enter_refill_b_r;
always @ *
begin
    // Duplicate the complete old procedural priority before late selection.
    enter_eviction_a_r = 1'b0;
    enter_refill_a_r = 1'b0;
    case (state_q)
    STATE_FLUSH:
        if (tag_dirty_any_a_m_w)
            if (evict_way_a_w)
                enter_eviction_a_r = 1'b1;
    STATE_LOOKUP:
        if ((mem_rd_m_q || (mem_wr_m_q != 4'b0)) && !tag_hit_any_a_m_w) begin
            if (evict_way_a_w)
                enter_eviction_a_r = 1'b1;
            else
                enter_refill_a_r = 1'b1;
        end
    STATE_EVICT_WAIT:
        if (pmem_ack_w && mem_writeback_m_q)
            enter_refill_a_r = 1'b0;
        else if (pmem_ack_w && flushing_q)
            enter_refill_a_r = 1'b0;
        else if (pmem_ack_w)
            enter_refill_a_r = 1'b1;
    STATE_WRITEBACK:
        if (tag_hit_and_dirty_a_m_w)
            enter_eviction_a_r = 1'b1;
    default: ;
    endcase

    enter_eviction_b_r = 1'b0;
    enter_refill_b_r = 1'b0;
    case (state_q)
    STATE_FLUSH:
        if (tag_dirty_any_b_m_w)
            if (evict_way_b_w)
                enter_eviction_b_r = 1'b1;
    STATE_LOOKUP:
        if ((mem_rd_m_q || (mem_wr_m_q != 4'b0)) && !tag_hit_any_b_m_w) begin
            if (evict_way_b_w)
                enter_eviction_b_r = 1'b1;
            else
                enter_refill_b_r = 1'b1;
        end
    STATE_EVICT_WAIT:
        if (pmem_ack_w && mem_writeback_m_q)
            enter_refill_b_r = 1'b0;
        else if (pmem_ack_w && flushing_q)
            enter_refill_b_r = 1'b0;
        else if (pmem_ack_w)
            enter_refill_b_r = 1'b1;
    STATE_WRITEBACK:
        if (tag_hit_and_dirty_b_m_w)
            enter_eviction_b_r = 1'b1;
    default: ;
    endcase

    enter_eviction_r = tag0_read_sel_m_w ? enter_eviction_a_w : enter_eviction_b_w;
    enter_refill_r = tag0_read_sel_m_w ? enter_refill_a_w : enter_refill_b_w;

    lookup_prefetch_r = 1'b0;
    if (state_q == STATE_LOOKUP)
    begin
        if ((mem_rd_m_q || (mem_wr_m_q != 4'b0)) && !tag_hit_any_m_w)
            lookup_prefetch_r = 1'b0;
        else if (mem_writeback_i && mem_accept_o)
            lookup_prefetch_r = 1'b1;
        else if (mem_flush_i && mem_accept_o)
            lookup_prefetch_r = 1'b0;
        else if (mem_invalidate_i && mem_accept_o)
            lookup_prefetch_r = 1'b0;
        else
            lookup_prefetch_r = 1'b1;
    end
end

//-----------------------------------------------------------------
// DATA RAMS
//-----------------------------------------------------------------
// Data addressing
// Data RAM 索引是 [12:2]，合并组号与行内字号；读端口供查找/驱逐，写端口供写入。
// 每路双端口 RAM 支持字节写使能，SB/SH 只更新相应字节，回填则每拍写完整 32 位字。
localparam CACHE_DATA_ADDR_W = DCACHE_LINE_ADDR_W+DCACHE_LINE_SIZE_W-2;


reg [CACHE_DATA_ADDR_W-1:0] data_addr_x_r;
reg [CACHE_DATA_ADDR_W-1:0] data_addr_m_r;
reg [CACHE_DATA_ADDR_W-1:0] data_write_addr_q;

// Data RAM refill write address
// REFILL 在收到数据 ack 时推进写索引；EVICT 在下级接受该写拍时推进读索引。
// 驱逐首字提前从同步 RAM 读出，进入 EVICT 时索引指向下一字，适配 RAM 的一拍延迟。
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    data_write_addr_q <= {(CACHE_DATA_ADDR_W){1'b0}};
else if (enter_refill_r)
    data_write_addr_q <= pmem_addr_w[CACHE_DATA_ADDR_W+2-1:2];
else if (enter_eviction_r)
    data_write_addr_q <= data_addr_m_r + 1;
else if (state_q == STATE_REFILL && pmem_ack_w)
    data_write_addr_q <= data_write_addr_q + 1;
else if (state_q == STATE_EVICT && pmem_accept_w)
    data_write_addr_q <= data_write_addr_q + 1;

// R16: resolve state-only address choices before the late eviction decision.
// Both candidates retain the original refill/evict and sweep priority.
reg [CACHE_DATA_ADDR_W-1:0] data_normal_x_r, data_normal_m_r;
reg [CACHE_DATA_ADDR_W-1:0] data_evict_x_r, data_evict_m_r;
wire [CACHE_DATA_ADDR_W-1:0] data_normal_x_w /* synthesis syn_keep=1 */ = data_normal_x_r;
wire [CACHE_DATA_ADDR_W-1:0] data_normal_m_w /* synthesis syn_keep=1 */ = data_normal_m_r;
wire [CACHE_DATA_ADDR_W-1:0] data_evict_x_w /* synthesis syn_keep=1 */ = data_evict_x_r;
wire [CACHE_DATA_ADDR_W-1:0] data_evict_m_w /* synthesis syn_keep=1 */ = data_evict_m_r;
always @ *
begin
    data_normal_x_r = mem_addr_i[CACHE_DATA_ADDR_W+2-1:2];
    data_normal_m_r = mem_addr_m_q[CACHE_DATA_ADDR_W+2-1:2];
    if (state_q == STATE_READ)
        data_normal_x_r = mem_addr_m_q[CACHE_DATA_ADDR_W+2-1:2];
    data_evict_x_r = {mem_addr_m_q[`DCACHE_TAG_REQ_RNG], {(DCACHE_LINE_SIZE_W-2){1'b0}}};
    data_evict_m_r = data_evict_x_r;
    if (state_q == STATE_REFILL || state_q == STATE_EVICT)
    begin
        data_normal_x_r = data_write_addr_q;
        data_normal_m_r = data_write_addr_q;
        data_evict_x_r = data_write_addr_q;
        data_evict_m_r = data_write_addr_q;
    end
    else if (state_q == STATE_FLUSH || state_q == STATE_RESET)
    begin
        data_normal_x_r = {flush_addr_q, {(DCACHE_LINE_SIZE_W-2){1'b0}}};
        data_normal_m_r = data_normal_x_r;
        data_evict_x_r = data_normal_x_r;
        data_evict_m_r = data_normal_x_r;
    end
end
always @ *
begin
    // Procedural if preserves the original X/Z fall-through semantics.
    data_addr_x_r = data_normal_x_w;
    data_addr_m_r = data_normal_m_w;
    if (enter_eviction_r)
    begin
        data_addr_x_r = data_evict_x_w;
        data_addr_m_r = data_evict_m_w;
    end
end


// Data RAM write enable (way 0)
reg [3:0] data0_write_m_r;
always @ *
begin
    data0_write_m_r = 4'b0;

    if (state_q == STATE_REFILL)
        data0_write_m_r = (pmem_ack_w && replace_way_q == 0) ? 4'b1111 : 4'b0000;
    else if (state_q == STATE_WRITE || state_q == STATE_LOOKUP)
        data0_write_m_r = mem_wr_m_q & {4{tag0_hit_m_w}};
end

wire [31:0] data0_data_in_m_w = (state_q == STATE_REFILL) ? pmem_read_data_w : mem_data_m_q;

dcache_core_data_ram
u_data0
(
  .clk0_i(clk_i),
  .rst0_i(rst_i),
  .clk1_i(clk_i),
  .rst1_i(rst_i),

  // Read
  .addr0_i(data_addr_x_r),
  .data0_i(32'b0),
  .wr0_i(4'b0),
  .data0_o(data0_data_out_m_w),

  // Write
  .addr1_i(data_addr_m_r),
  .data1_i(data0_data_in_m_w),
  .wr1_i(data0_write_m_r),
  .data1_o()
);


// Data RAM write enable (way 1)
reg [3:0] data1_write_m_r;
always @ *
begin
    data1_write_m_r = 4'b0;

    if (state_q == STATE_REFILL)
        data1_write_m_r = (pmem_ack_w && replace_way_q == 1) ? 4'b1111 : 4'b0000;
    else if (state_q == STATE_WRITE || state_q == STATE_LOOKUP)
        data1_write_m_r = mem_wr_m_q & {4{tag1_hit_m_w}};
end

wire [31:0] data1_data_in_m_w = (state_q == STATE_REFILL) ? pmem_read_data_w : mem_data_m_q;

dcache_core_data_ram
u_data1
(
  .clk0_i(clk_i),
  .rst0_i(rst_i),
  .clk1_i(clk_i),
  .rst1_i(rst_i),

  // Read
  .addr0_i(data_addr_x_r),
  .data0_i(32'b0),
  .wr0_i(4'b0),
  .data0_o(data1_data_out_m_w),

  // Write
  .addr1_i(data_addr_m_r),
  .data1_i(data1_data_in_m_w),
  .wr1_i(data1_write_m_r),
  .data1_o()
);


//-----------------------------------------------------------------
// Flush counter
// RESET 只清两路 Tag，不回写可能存在的旧数据；软件 flush 则先完成每组脏行写回。
// FLUSH_ADDR 留出同步 Tag/Data 读取时间，FLUSH 检查 dirty，确认干净才前进下一组。
// flush_last_q 记住最后组已经到达，防止计数器回绕后误判扫描仍未结束。
//-----------------------------------------------------------------

reg flush_last_q;
// P7C0_FLUSH_ADVANCE_BEGIN
// The counter only advances in RESET or a clean, nonfinal FLUSH iteration.
// Preserve the FSM's procedural if priority: X/Z dirty or last conditions
// fall through, so a Boolean !dirty && !last rewrite would be different.
reg flush_advance_r;
always @ *
begin
    flush_advance_r = 1'b0;
    case (state_q)
    STATE_RESET: flush_advance_r = 1'b1;
    STATE_FLUSH:
    begin
        if (tag_dirty_any_m_w)
            ;
        else if (flush_last_q)
            ;
        else
            flush_advance_r = 1'b1;
    end
    default: ;
    endcase
end
// P7C0_FLUSH_ADVANCE_END

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    flush_addr_q <= {(DCACHE_TAG_REQ_LINE_W){1'b0}};
else if (flush_advance_r)
    flush_addr_q <= flush_addr_q + 1;
else if (state_q == STATE_LOOKUP)
    flush_addr_q <= {(DCACHE_TAG_REQ_LINE_W){1'b0}};

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    flushing_q <= 1'b0;
else if (state_q == STATE_LOOKUP && next_state_r == STATE_FLUSH_ADDR)
    flushing_q <= 1'b1;
else if (state_q == STATE_FLUSH && next_state_r == STATE_LOOKUP)
    flushing_q <= 1'b0;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    flush_last_q <= 1'b0;
else if (state_q == STATE_LOOKUP)
    flush_last_q <= 1'b0;
else if (flush_addr_q == {(DCACHE_TAG_REQ_LINE_W){1'b1}})
    flush_last_q <= 1'b1;

//-----------------------------------------------------------------
// Replacement Policy
//----------------------------------------------------------------- 
// replace_way 是全局一位交替选择器，不是每组 LRU；完成缺失后的 READ/WRITE 时翻转。
// flush 会切换到脏路，单行 WRITEBACK 会选择命中路，并在相应流程结束后恢复初值。
// Using random replacement policy - this way we cycle through the ways
// when needing to replace a line.
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    replace_way_q <= 0;
else if (state_q == STATE_WRITE || state_q == STATE_READ)
    replace_way_q <= replace_way_q + 1;
else if (flushing_q && tag_dirty_any_m_w && !evict_way_w && state_q != STATE_FLUSH_ADDR)
    replace_way_q <= replace_way_q + 1;
else if (state_q == STATE_EVICT_WAIT && next_state_r == STATE_FLUSH_ADDR)
    replace_way_q <= 0;
else if (state_q == STATE_FLUSH && next_state_r == STATE_LOOKUP)
    replace_way_q <= 0;
else if (state_q == STATE_LOOKUP && next_state_r == STATE_FLUSH_ADDR)
    replace_way_q <= 0;
else if (state_q == STATE_WRITEBACK)
begin
    case (1'b1)
    tag0_hit_m_w: replace_way_q <= 0;
    tag1_hit_m_w: replace_way_q <= 1;
    endcase
end

//-----------------------------------------------------------------
// Output Result
//-----------------------------------------------------------------
// Data output mux
reg [31:0] data_r;
always @ *
begin
    data_r = data0_data_out_m_w;

    case (1'b1)
    tag0_hit_m_w: data_r = data0_data_out_m_w;
    tag1_hit_m_w: data_r = data1_data_out_m_w;
    endcase
end

assign mem_data_rd_o  = data_r;

//-----------------------------------------------------------------
// Next State Logic
// 读/写缺失先判断所选路是否脏：干净直接 REFILL，脏则 EVICT -> EVICT_WAIT -> REFILL。
// REFILL 最后数据拍到达后进入 READ 或 WRITE，使同步 RAM/Tag 对齐，再返回 LOOKUP ack。
// flush 写回完成后扫描下一组；单行 writeback 完成后直接回 LOOKUP；invalidate 不访外存。
//-----------------------------------------------------------------
always @ *
begin
    next_state_r = state_q;

    case (state_q)
    //-----------------------------------------
    // STATE_RESET
    //-----------------------------------------
    STATE_RESET :
    begin
        // Final line checked
        if (flush_last_q)
            next_state_r = STATE_LOOKUP;
    end
    //-----------------------------------------
    // STATE_FLUSH_ADDR
    //-----------------------------------------
    STATE_FLUSH_ADDR : next_state_r = STATE_FLUSH;
    //-----------------------------------------
    // STATE_FLUSH
    //-----------------------------------------
    STATE_FLUSH :
    begin
        // Dirty line detected - evict unless initial cache reset cycle
        if (tag_dirty_any_m_w)
        begin
            // Evict dirty line - else wait for dirty way to be selected
            if (evict_way_w)
                next_state_r = STATE_EVICT;
        end
        // Final line checked, nothing dirty
        else if (flush_last_q)
            next_state_r = STATE_LOOKUP;
        else
            next_state_r = STATE_FLUSH_ADDR;
    end
    //-----------------------------------------
    // STATE_LOOKUP
    //-----------------------------------------
    STATE_LOOKUP :
    begin
        // Previous access missed in the cache
        if ((mem_rd_m_q || (mem_wr_m_q != 4'b0)) && !tag_hit_any_m_w)
        begin
            // Evict dirty line first
            if (evict_way_w)
                next_state_r = STATE_EVICT;
            // Allocate line and fill
            else
                next_state_r = STATE_REFILL;
        end
        // Writeback a single line
        else if (mem_writeback_i && mem_accept_o)
            next_state_r = STATE_WRITEBACK;
        // Flush whole cache
        else if (mem_flush_i && mem_accept_o)
            next_state_r = STATE_FLUSH_ADDR;
        // Invalidate line (even if dirty)
        else if (mem_invalidate_i && mem_accept_o)
            next_state_r = STATE_INVALIDATE;
    end
    //-----------------------------------------
    // STATE_REFILL
    //-----------------------------------------
    STATE_REFILL :
    begin
        // End of refill
        if (pmem_ack_w && pmem_last_w)
        begin
            // Refill reason was write
            if (mem_wr_m_q != 4'b0)
                next_state_r = STATE_WRITE;
            // Refill reason was read
            else
                next_state_r = STATE_READ;
        end
    end
    //-----------------------------------------
    // STATE_WRITE/READ
    //-----------------------------------------
    STATE_WRITE, STATE_READ :
    begin
        next_state_r = STATE_LOOKUP;
    end
    //-----------------------------------------
    // STATE_EVICT
    //-----------------------------------------
    STATE_EVICT :
    begin
        // End of evict, wait for write completion
        if (pmem_accept_w && pmem_last_w)
            next_state_r = STATE_EVICT_WAIT;
    end
    //-----------------------------------------
    // STATE_EVICT_WAIT
    //-----------------------------------------
    STATE_EVICT_WAIT :
    begin
        // Single line writeback
        if (pmem_ack_w && mem_writeback_m_q)
            next_state_r = STATE_LOOKUP;
        // Evict due to flush
        else if (pmem_ack_w && flushing_q)
            next_state_r = STATE_FLUSH_ADDR;
        // Write ack, start re-fill now
        else if (pmem_ack_w)
            next_state_r = STATE_REFILL;
    end
    //-----------------------------------------
    // STATE_WRITEBACK: Writeback a cache line
    //-----------------------------------------
    STATE_WRITEBACK:
    begin
        // Line is dirty - write back to memory
        if (tag_hit_and_dirty_m_w)
            next_state_r = STATE_EVICT;
        // Line not dirty, carry on
        else
            next_state_r = STATE_LOOKUP;
    end
    //-----------------------------------------
    // STATE_INVALIDATE: Invalidate a cache line
    //-----------------------------------------
    STATE_INVALIDATE:
    begin
        next_state_r = STATE_LOOKUP;
    end
    default:
        ;
   endcase
end

// Update state
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    state_q   <= STATE_RESET;
else
    state_q   <= next_state_r;

// 核心完成只在 LOOKUP 发出：普通读写必须命中，维护请求须经历其状态流程并返回。
// 回填阶段逐拍的 pmem_ack 不会直接成为核心 ack，核心仍只看到一次事务完成。
reg mem_ack_r;

always @ *
begin
    mem_ack_r = 1'b0;

    if (state_q == STATE_LOOKUP)
    begin
        // Normal hit - read or write
        if ((mem_rd_m_q || (mem_wr_m_q != 4'b0)) && tag_hit_any_m_w)
            mem_ack_r = 1'b1;
        // Flush, invalidate or writeback
        else if (mem_flush_m_q || mem_inval_m_q || mem_writeback_m_q)
            mem_ack_r = 1'b1;
    end
end

assign mem_ack_o = mem_ack_r;

//-----------------------------------------------------------------
// AXI Request
//-----------------------------------------------------------------
// 行读请求遇到下级背压时保持；驱逐第一拍另外保存 len=7 的首拍标志。
// pmem_len_q 在读按响应拍数递减、在写按已接受拍数递减，用于判定该行最后一拍。
reg pmem_rd_q;
reg pmem_wr0_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pmem_rd_q   <= 1'b0;
else if (pmem_rd_w)
    pmem_rd_q   <= ~pmem_accept_w;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pmem_wr0_q   <= 1'b0;
else if (enter_eviction_r)
    pmem_wr0_q   <= 1'b1;
else if (pmem_accept_w)
    pmem_wr0_q   <= 1'b0;

reg [7:0] pmem_len_q;
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pmem_len_q   <= 8'b0;
else if (enter_eviction_r)
    pmem_len_q   <= 8'd7;
else if (pmem_rd_w && pmem_accept_w)
    pmem_len_q   <= pmem_len_w;
else if (state_q == STATE_REFILL && pmem_ack_w)
    pmem_len_q   <= pmem_len_q - 8'd1;
else if (state_q == STATE_EVICT && pmem_accept_w)
    pmem_len_q   <= pmem_len_q - 8'd1;

assign pmem_last_w = (pmem_len_q == 8'd0);

reg [31:0] pmem_addr_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pmem_addr_q   <= 32'b0;
else if (|pmem_len_w && pmem_accept_w)
    pmem_addr_q   <= pmem_addr_w + 32'd4;
else if (pmem_accept_w)
    pmem_addr_q   <= pmem_addr_q + 32'd4;

//-----------------------------------------------------------------
// Skid buffer for write data
//-----------------------------------------------------------------
// 同步 RAM 读值可能下一拍变化；下级未接受写拍时锁住掩码/数据，防止背压丢失旧字。
// 输出优先使用锁存写拍，直到 pmem_accept_w 为 1 后解除，再继续下一拍。
reg [3:0]  pmem_wr_q;
reg [31:0] pmem_write_data_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pmem_wr_q <= 4'b0;
else if ((|pmem_wr_w) && !pmem_accept_w)
    pmem_wr_q <= pmem_wr_w;
else if (pmem_accept_w)
    pmem_wr_q <= 4'b0;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    pmem_write_data_q <= 32'b0;
else if (!pmem_accept_w)
    pmem_write_data_q <= pmem_write_data_w;

//-----------------------------------------------------------------
// AXI Error Handling
//-----------------------------------------------------------------
// 外存任一回填/写回响应错误都会保持到核心 ack；跨驱逐再回填流程也不会提前丢失。
// error 与核心完成同时有效，本模块不把错误解释为重新发起 AXI 事务。
reg error_q;
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    error_q   <= 1'b0;
else if (pmem_ack_w && pmem_error_w)
    error_q   <= 1'b1;
else if (mem_ack_o)
    error_q   <= 1'b0;

assign mem_error_o = error_q;

//-----------------------------------------------------------------
// Outport
//-----------------------------------------------------------------
// 回填发一个 len=7 的读请求；驱逐首写拍 len=7，余下写拍 len=0、地址每拍加 4。
// 这个 pmem 写拍约定由 dcache_axi 重建为一个 AW 和 8 个 W，不是 8 个独立写事务。
// 行首清低 5 位，确保读/写回 burst 完整覆盖 32 字节缓存行。
wire refill_request_w   = (enter_refill_r);
wire evict_request_w    = (state_q == STATE_EVICT) && (evict_way_w || mem_writeback_m_q);

// AXI Read channel
assign pmem_rd_w         = (refill_request_w || pmem_rd_q);
assign pmem_wr_w         = (evict_request_w || (|pmem_wr_q)) ? 4'hF : 4'b0;
assign pmem_addr_w       = (|pmem_len_w) ? 
                           pmem_rd_w ? {mem_addr_m_q[31:DCACHE_LINE_SIZE_W], {(DCACHE_LINE_SIZE_W){1'b0}}} :
                           {evict_addr_w, {(DCACHE_LINE_SIZE_W){1'b0}}} :
                           pmem_addr_q;

assign pmem_len_w        = (refill_request_w || pmem_rd_q || (state_q == STATE_EVICT && pmem_wr0_q)) ? 8'd7 : 8'd0;
assign pmem_write_data_w = (|pmem_wr_q) ? pmem_write_data_q : evict_data_w;

assign outport_wr_o         = pmem_wr_w;
assign outport_rd_o         = pmem_rd_w;
assign outport_len_o        = pmem_len_w;
assign outport_addr_o       = pmem_addr_w;
assign outport_write_data_o = pmem_write_data_w;

assign pmem_accept_w        = outport_accept_i;
assign pmem_ack_w           = outport_ack_i;
assign pmem_error_w         = outport_error_i;
assign pmem_read_data_w     = outport_read_data_i;

//-------------------------------------------------------------------
// Debug
//-------------------------------------------------------------------
// 以下只用于 Verilator 的性能事件和状态观察，不参与正常综合数据路径。
// 缺失回填后的重查不计为首次命中，维护访问也从普通访存命中统计中排除。
`ifdef verilator
// Exclude the post-refill lookup from hits and exclude maintenance accesses.
reg profile_missed_q;
wire profile_lookup_w = state_q == STATE_LOOKUP && (mem_rd_m_q || (|mem_wr_m_q));
wire profile_miss_w = profile_lookup_w && !tag_hit_any_m_w && !profile_missed_q;
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    profile_missed_q <= 1'b0;
else if (profile_miss_w)
    profile_missed_q <= 1'b1;
else if (mem_ack_o)
    profile_missed_q <= 1'b0;

// Same event layout as icache; writeback includes dirty eviction and maintenance.
function [6:0] profile_cache_events; /*verilator public*/
begin
    profile_cache_events = 7'b0;
    if (!rst_i)
    begin
        profile_cache_events[0] = profile_lookup_w && !profile_missed_q;
        profile_cache_events[1] = profile_lookup_w && tag_hit_any_m_w && !profile_missed_q;
        profile_cache_events[2] = profile_miss_w;
        profile_cache_events[3] = refill_request_w;
        profile_cache_events[4] = enter_eviction_r;
        profile_cache_events[5] = (mem_rd_i || (|mem_wr_i)) && !mem_accept_o;
        profile_cache_events[6] = profile_miss_w || (profile_missed_q && !mem_ack_o);
    end
end
endfunction

/* verilator lint_off WIDTH */
reg [79:0] dbg_state;
always @ *
begin
    dbg_state = "-";

    case (state_q)
    STATE_RESET:
        dbg_state = "RESET";
    STATE_FLUSH_ADDR:
        dbg_state = "FLUSH_ADDR";
    STATE_FLUSH:
        dbg_state = "FLUSH";
    STATE_LOOKUP:
        dbg_state = "LOOKUP";
    STATE_READ:
        dbg_state = "READ";
    STATE_WRITE:
        dbg_state = "WRITE";
    STATE_REFILL:
        dbg_state = "REFILL";
    STATE_EVICT:
        dbg_state = "EVICT";
    STATE_EVICT_WAIT:
        dbg_state = "EVICT_WAIT";
    STATE_INVALIDATE:
        dbg_state = "INVAL";
    STATE_WRITEBACK:
        dbg_state = "WRITEBACK";
    default:
        ;
    endcase
end
/* verilator lint_on WIDTH */
`endif


endmodule
