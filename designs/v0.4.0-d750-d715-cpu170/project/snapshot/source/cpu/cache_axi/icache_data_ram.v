//-----------------------------------------------------------------
//                         biRISC-V CPU
//                            V0.6.0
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

module icache_data_ram #(parameter SUPPORT_REFILL_PREDECODE=0)
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input  [  9:0]  addr_i
    ,input  [ 63:0]  data_i
    ,input           wr_i

    // Outputs
    ,output [33:0] metadata_o
    ,output [ 63:0]  data_o
);




//-----------------------------------------------------------------
// Single Port RAM 8KB
// Mode: Read First
//-----------------------------------------------------------------
reg [63:0]   ram [1023:0] /*verilator public*/;
reg [63:0]   ram_read_q;

// Synchronous write
always @ (posedge clk_i)
begin
    if (wr_i)
        ram[addr_i] <= data_i;
    ram_read_q <= ram[addr_i];
end

// The rd/rs1/rs2 fields feed register-file lookup and forwarding-tag
// comparisons in the same cycle. Store these bits in explicit LUTRAM,
// with exactly the instruction RAM's address, write, and read-first edge.
// This is a bit-slice implementation of the same 64-bit instruction word;
// tag lookup, refill, invalidation, and hit/response cycles are unchanged.
reg [29:0] index_ram [1023:0] /* synthesis syn_ramstyle="lut_ram" */;
reg [29:0] index_read_q;
always @(posedge clk_i)begin
 if(wr_i)index_ram[addr_i]<={data_i[56:47],data_i[43:39],data_i[24:15],data_i[11:7]};
 index_read_q<=index_ram[addr_i];
end
reg [63:0] instruction_fast_indices_r;
always @* begin
 instruction_fast_indices_r=ram_read_q;
 instruction_fast_indices_r[56:47]=index_read_q[29:20];
 instruction_fast_indices_r[43:39]=index_read_q[19:15];
 instruction_fast_indices_r[24:15]=index_read_q[14:5];
 instruction_fast_indices_r[11:7]=index_read_q[4:0];
end
assign data_o = instruction_fast_indices_r;



// Sidecar RAM uses identical address/write/read-first semantics as instruction RAM.
generate if(SUPPORT_REFILL_PREDECODE)begin:g_metadata
 wire [33:0] decoded_w;
 biriscv_refill_predecode u_predecode(.opcode_i(data_i),.metadata_o(decoded_w));
 reg [33:0] metadata_ram[1023:0];
 reg [33:0] metadata_read_q;
 always @(posedge clk_i)begin
   if(wr_i)metadata_ram[addr_i]<=decoded_w;
   metadata_read_q<=metadata_ram[addr_i];
 end
 assign metadata_o=metadata_read_q;
end else begin:g_no_metadata
 assign metadata_o=34'b0;
end endgenerate
endmodule
