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

module biriscv_npc
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_BRANCH_PREDICTION = 1
    ,parameter NUM_BTB_ENTRIES  = 32
    ,parameter NUM_BTB_ENTRIES_W = 5
    ,parameter NUM_BHT_ENTRIES  = 512
    ,parameter NUM_BHT_ENTRIES_W = 9
    ,parameter RAS_ENABLE       = 1
    ,parameter GSHARE_ENABLE    = 0
    ,parameter BHT_ENABLE       = 1
    ,parameter NUM_RAS_ENTRIES  = 8
    ,parameter NUM_RAS_ENTRIES_W = 3
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           invalidate_i
    ,input           branch_request_i
    ,input           branch_is_taken_i
    ,input           branch_is_not_taken_i
    ,input  [ 31:0]  branch_source_i
    ,input           branch_is_call_i
    ,input           branch_is_ret_i
    ,input           branch_is_jmp_i
    ,input  [ 31:0]  branch_pc_i
    ,input  [ 31:0]  pc_f_i
    ,input           pc_accept_i

    // Outputs
    ,output [ 31:0]  next_pc_f_o
    ,output [  1:0]  next_taken_f_o
);



localparam RAS_INVALID = 32'h00000001;

//-----------------------------------------------------------------
// Branch prediction (BTB, BHT, RAS)
//-----------------------------------------------------------------
generate
if (SUPPORT_BRANCH_PREDICTION)
begin: BRANCH_PREDICTION

wire        pred_taken_w;
wire        pred_ntaken_w;

// Info from BTB
wire        btb_valid_w;
wire        btb_upper_w;
wire [31:0] btb_next_pc_w;
wire        btb_is_call_w;
wire        btb_is_ret_w;

//-----------------------------------------------------------------
// Return Address Stack (actual)
//-----------------------------------------------------------------
reg [NUM_RAS_ENTRIES_W-1:0] ras_index_real_q;
reg [NUM_RAS_ENTRIES_W-1:0] ras_index_real_r;

always @ *
begin
    ras_index_real_r = ras_index_real_q;

    if (branch_request_i & branch_is_call_i)
        ras_index_real_r = ras_index_real_q + 1;
    else if (branch_request_i & branch_is_ret_i)
        ras_index_real_r = ras_index_real_q - 1;
end

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    ras_index_real_q <= {NUM_RAS_ENTRIES_W{1'b0}};
else
    ras_index_real_q <= ras_index_real_r;

//-----------------------------------------------------------------
// Return Address Stack (speculative)
//-----------------------------------------------------------------
reg [31:0] ras_stack_q[NUM_RAS_ENTRIES-1:0];
reg [NUM_RAS_ENTRIES_W-1:0] ras_index_q;

reg [NUM_RAS_ENTRIES_W-1:0] ras_index_r;

// BEGIN_CM4_RAS_DEFERRED_WRITE
// The physical array consumes the preceding edge's write. Its logical view
// forwards that pending write, so prediction and stack-index cycles stay.
reg ras_write_valid_q,ras_write_real_q;
wire ras_call_pred_w;
reg [NUM_RAS_ENTRIES_W-1:0] ras_write_index_q;
reg [31:0] ras_real_return_q,ras_spec_return_q;
wire [31:0] ras_pending_data_w=ras_write_real_q ? ras_real_return_q : ras_spec_return_q;
wire [31:0] ras_stack_visible_w[NUM_RAS_ENTRIES-1:0];
genvar ras_slot;
for(ras_slot=0;ras_slot<NUM_RAS_ENTRIES;ras_slot=ras_slot+1)begin : g_ras_visible
 localparam [NUM_RAS_ENTRIES_W-1:0] ENTRY=ras_slot;
 reg [31:0] visible_r;
 always @* begin
  visible_r=ras_stack_q[ras_slot];
  // Procedural equality preserves the original variable array write's
  // no-write behavior for an unknown pending index.
  if(ras_write_valid_q && ras_write_index_q==ENTRY)
   visible_r=ras_pending_data_w;
 end
 assign ras_stack_visible_w[ras_slot]=visible_r;
end
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 ras_write_valid_q<=0;ras_write_real_q<=0;ras_write_index_q<=0;
 ras_real_return_q<=RAS_INVALID;ras_spec_return_q<=RAS_INVALID;
end else begin
 // Capture both data alternatives without the late BTB/write enable.
 ras_real_return_q<=branch_source_i+32'd4;
 ras_spec_return_q<=(btb_upper_w ? (pc_f_i | 32'd4) : pc_f_i)+32'd4;
 ras_write_valid_q<=0;
 if(branch_request_i & branch_is_call_i)begin
  ras_write_valid_q<=1;ras_write_real_q<=1;ras_write_index_q<=ras_index_r;
 end else if(ras_call_pred_w & pc_accept_i)begin
  ras_write_valid_q<=1;ras_write_real_q<=0;ras_write_index_q<=ras_index_r;
 end
end
integer ras_reset_slot;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 for(ras_reset_slot=0;ras_reset_slot<NUM_RAS_ENTRIES;ras_reset_slot=ras_reset_slot+1)
  ras_stack_q[ras_reset_slot]<=RAS_INVALID;
end else if(ras_write_valid_q)
 ras_stack_q[ras_write_index_q]<=ras_pending_data_w;
wire [31:0] ras_pc_pred_w=ras_stack_visible_w[ras_index_q];
// END_CM4_RAS_DEFERRED_WRITE
assign      ras_call_pred_w = RAS_ENABLE & (btb_valid_w & btb_is_call_w) & ~ras_pc_pred_w[0];
wire        ras_ret_pred_w  = RAS_ENABLE & (btb_valid_w & btb_is_ret_w) & ~ras_pc_pred_w[0];

always @ *
begin
    ras_index_r = ras_index_q;

    // Mispredict - go from confirmed call stack index
    if (branch_request_i & branch_is_call_i)
        ras_index_r = ras_index_real_q + 1;
    else if (branch_request_i & branch_is_ret_i)
        ras_index_r = ras_index_real_q - 1;
    // Speculative call / returns
    else if (ras_call_pred_w & pc_accept_i)
        ras_index_r = ras_index_q + 1;
    else if (ras_ret_pred_w & pc_accept_i)
        ras_index_r = ras_index_q - 1;
end

integer i3;
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin

    ras_index_q <= {NUM_RAS_ENTRIES_W{1'b0}};
end
// On a call push return address onto RAS stack (current PC + 4)
else if (branch_request_i & branch_is_call_i)
begin
    ras_index_q              <= ras_index_r;
end
// On a call push return address onto RAS stack (current PC + 4)
else if (ras_call_pred_w & pc_accept_i)
begin
    ras_index_q              <= ras_index_r;
end
// Return - pop item from stack
else if ((ras_ret_pred_w & pc_accept_i) || (branch_request_i & branch_is_ret_i))
begin
    ras_index_q              <= ras_index_r;
end

//-----------------------------------------------------------------
// Global history register (actual history)
//-----------------------------------------------------------------
reg [NUM_BHT_ENTRIES_W-1:0] global_history_real_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    global_history_real_q <= {NUM_BHT_ENTRIES_W{1'b0}};
else if (branch_is_taken_i || branch_is_not_taken_i)
    global_history_real_q <= {global_history_real_q[NUM_BHT_ENTRIES_W-2:0], branch_is_taken_i};

//-----------------------------------------------------------------
// Global history register (speculative)
//-----------------------------------------------------------------
reg [NUM_BHT_ENTRIES_W-1:0] global_history_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    global_history_q <= {NUM_BHT_ENTRIES_W{1'b0}};
// Mispredict - revert to actual branch history to flush out speculative errors
else if (branch_request_i)
    global_history_q <= {global_history_real_q[NUM_BHT_ENTRIES_W-2:0], branch_is_taken_i};
// Predicted branch
else if (pred_taken_w || pred_ntaken_w)
    global_history_q <= {global_history_q[NUM_BHT_ENTRIES_W-2:0], pred_taken_w};

wire [NUM_BHT_ENTRIES_W-1:0] gshare_wr_entry_w = (branch_request_i ? global_history_real_q : global_history_q) ^ branch_source_i[2+NUM_BHT_ENTRIES_W-1:2];
wire [NUM_BHT_ENTRIES_W-1:0] gshare_rd_entry_w = global_history_q ^ {pc_f_i[3+NUM_BHT_ENTRIES_W-2:3],btb_upper_w};

//-----------------------------------------------------------------
// Branch prediction bits
//-----------------------------------------------------------------
localparam BHT_BANK_ENTRIES=NUM_BHT_ENTRIES/2;
(* syn_ramstyle = "lut_ram" *) reg [1:0] bht_even_q[BHT_BANK_ENTRIES-1:0];
(* syn_ramstyle = "lut_ram" *) reg [1:0] bht_odd_q[BHT_BANK_ENTRIES-1:0];
wire [NUM_BHT_ENTRIES_W-1:0] bht_wr_entry_w=GSHARE_ENABLE ? gshare_wr_entry_w : branch_source_i[2+NUM_BHT_ENTRIES_W-1:2];
wire [NUM_BHT_ENTRIES_W-2:0] bht_read_group_w=GSHARE_ENABLE ?
 (global_history_q[NUM_BHT_ENTRIES_W-1:1] ^ pc_f_i[3+NUM_BHT_ENTRIES_W-2:3]) : pc_f_i[3+NUM_BHT_ENTRIES_W-2:3];
wire bht_read_odd_w=GSHARE_ENABLE ? (global_history_q[0]^btb_upper_w) : btb_upper_w;
wire [1:0] bht_read_even_w=bht_even_q[bht_read_group_w];
wire [1:0] bht_read_odd_data_w=bht_odd_q[bht_read_group_w];
reg bht_init_q;
reg [NUM_BHT_ENTRIES_W-1:0] bht_init_index_q;
always @(posedge clk_i or posedge rst_i)
 if(rst_i)begin bht_init_q<=1'b1;bht_init_index_q<=0;end
 else if(bht_init_q)begin
  if(bht_init_index_q==NUM_BHT_ENTRIES-1)bht_init_q<=1'b0;
  else bht_init_index_q<=bht_init_index_q+1'b1;
 end
wire [1:0] bht_current_w=bht_wr_entry_w[0] ? bht_odd_q[bht_wr_entry_w[NUM_BHT_ENTRIES_W-1:1]] : bht_even_q[bht_wr_entry_w[NUM_BHT_ENTRIES_W-1:1]];
reg [1:0] bht_next_r;
always @* begin
 bht_next_r=bht_current_w;
 if(branch_is_taken_i && bht_current_w<2'd3)bht_next_r=bht_current_w+2'd1;
 else if(branch_is_not_taken_i && bht_current_w>2'd0)bht_next_r=bht_current_w-2'd1;
end
always @(posedge clk_i)
 if(!rst_i)begin
  if(bht_init_q)begin
   if(bht_init_index_q[0])bht_odd_q[bht_init_index_q[NUM_BHT_ENTRIES_W-1:1]]<=2'd3;
   else bht_even_q[bht_init_index_q[NUM_BHT_ENTRIES_W-1:1]]<=2'd3;
  end else if(branch_is_taken_i || branch_is_not_taken_i)begin
   if(bht_wr_entry_w[0])bht_odd_q[bht_wr_entry_w[NUM_BHT_ENTRIES_W-1:1]]<=bht_next_r;
   else bht_even_q[bht_wr_entry_w[NUM_BHT_ENTRIES_W-1:1]]<=bht_next_r;
  end
 end
// The +8 path is independent of table hits and branch direction. Preserve
// its result boundary so selection cannot feed the carry chain.
(* syn_keep=1 *) wire [31:0] npc_sequential_increment_w={pc_f_i[31:3],3'b0}+32'd8;
wire bht_predict_taken_w=BHT_ENABLE && (bht_init_q ||
 (bht_read_odd_w ? (bht_read_odd_data_w>=2'd2) : (bht_read_even_w>=2'd2)));

//-----------------------------------------------------------------
// Branch target buffer
//-----------------------------------------------------------------
// Even and odd instruction words occupy physically separate half-depth
// banks. Both use the fetch-group address, so PC bit2 is absent from RAM
// addressing. Capacity, tags, priority and training cycle stay unchanged.
localparam BTB_BANK_ENTRIES=NUM_BTB_ENTRIES/2;
(* syn_ramstyle = "lut_ram" *) reg [31-NUM_BTB_ENTRIES_W:0] btb_tag_even_q[BTB_BANK_ENTRIES-1:0];
(* syn_ramstyle = "lut_ram" *) reg [31-NUM_BTB_ENTRIES_W:0] btb_tag_odd_q[BTB_BANK_ENTRIES-1:0];
(* syn_ramstyle = "lut_ram" *) reg [31:0] btb_target_even_q[BTB_BANK_ENTRIES-1:0];
(* syn_ramstyle = "lut_ram" *) reg [31:0] btb_target_odd_q[BTB_BANK_ENTRIES-1:0];
(* syn_ramstyle = "lut_ram" *) reg [2:0] btb_kind_even_q[BTB_BANK_ENTRIES-1:0];
(* syn_ramstyle = "lut_ram" *) reg [2:0] btb_kind_odd_q[BTB_BANK_ENTRIES-1:0];
reg [BTB_BANK_ENTRIES-1:0] btb_valid_even_q,btb_valid_odd_q;
wire [NUM_BTB_ENTRIES_W-2:0] btb_read_group_w=pc_f_i[NUM_BTB_ENTRIES_W+1:3];
wire [NUM_BTB_ENTRIES_W-2:0] btb_write_group_w=branch_source_i[NUM_BTB_ENTRIES_W+1:3];
wire [31-NUM_BTB_ENTRIES_W:0] btb_query_tag_w={pc_f_i[31:NUM_BTB_ENTRIES_W+2],pc_f_i[1:0]};
wire [31-NUM_BTB_ENTRIES_W:0] btb_train_tag_w={branch_source_i[31:NUM_BTB_ENTRIES_W+2],branch_source_i[1:0]};
wire btb_hit_even_w=btb_valid_even_q[btb_read_group_w] && btb_tag_even_q[btb_read_group_w]==btb_query_tag_w;
wire btb_hit_odd_w=btb_valid_odd_q[btb_read_group_w] && btb_tag_odd_q[btb_read_group_w]==btb_query_tag_w;
wire btb_train_hit_even_w=btb_valid_even_q[btb_write_group_w] && btb_tag_even_q[btb_write_group_w]==btb_train_tag_w;
wire btb_train_hit_odd_w=btb_valid_odd_q[btb_write_group_w] && btb_tag_odd_q[btb_write_group_w]==btb_train_tag_w;
reg btb_valid_r,btb_upper_r,btb_is_call_r,btb_is_ret_r,btb_is_jmp_r;
reg [31:0] btb_next_pc_r;
always @* begin
 btb_valid_r=0;btb_upper_r=0;
 btb_is_call_r=0;btb_is_ret_r=0;btb_is_jmp_r=0;
 btb_next_pc_r=npc_sequential_increment_w;
 if(!pc_f_i[2] && btb_hit_even_w)begin
  btb_valid_r=1;btb_upper_r=0;
  {btb_is_call_r,btb_is_ret_r,btb_is_jmp_r}=btb_kind_even_q[btb_read_group_w];
  btb_next_pc_r=btb_target_even_q[btb_read_group_w];
 end else if(btb_hit_odd_w)begin
  btb_valid_r=1;btb_upper_r=1;
  {btb_is_call_r,btb_is_ret_r,btb_is_jmp_r}=btb_kind_odd_q[btb_read_group_w];
  btb_next_pc_r=btb_target_odd_q[btb_read_group_w];
 end
end
always @(posedge clk_i or posedge rst_i)
 if(rst_i)begin btb_valid_even_q<=0;btb_valid_odd_q<=0;end
 else if(invalidate_i)begin btb_valid_even_q<=0;btb_valid_odd_q<=0;end
 else if(branch_request_i)begin
  if(branch_source_i[2])btb_valid_odd_q[btb_write_group_w]<=1'b1;
  else btb_valid_even_q[btb_write_group_w]<=1'b1;
 end
always @(posedge clk_i)
 if(!rst_i && !invalidate_i && branch_request_i)begin
  if(branch_source_i[2])begin
   btb_tag_odd_q[btb_write_group_w]<=btb_train_tag_w;
   btb_kind_odd_q[btb_write_group_w]<={branch_is_call_i,branch_is_ret_i,branch_is_jmp_i};
   if(!btb_train_hit_odd_w || branch_is_taken_i)btb_target_odd_q[btb_write_group_w]<=branch_pc_i;
  end else begin
   btb_tag_even_q[btb_write_group_w]<=btb_train_tag_w;
   btb_kind_even_q[btb_write_group_w]<={branch_is_call_i,branch_is_ret_i,branch_is_jmp_i};
   if(!btb_train_hit_even_w || branch_is_taken_i)btb_target_even_q[btb_write_group_w]<=branch_pc_i;
  end
 end

//-----------------------------------------------------------------
// Outputs
//-----------------------------------------------------------------
assign btb_valid_w   = btb_valid_r;
assign btb_upper_w   = btb_upper_r;
assign btb_is_call_w = btb_is_call_r;
assign btb_is_ret_w  = btb_is_ret_r;
// The even/odd candidate data is resolved in parallel with the tag
// comparisons. A late bank hit selects one complete candidate, rather than
// selecting kind and BHT bank before deriving a PC selector.
wire npc_bht_for_even_w=BHT_ENABLE && (bht_init_q ||
 ((GSHARE_ENABLE && global_history_q[0]) ?
  (bht_read_odd_data_w>=2'd2) : (bht_read_even_w>=2'd2)));
wire npc_bht_for_odd_w=BHT_ENABLE && (bht_init_q ||
 ((GSHARE_ENABLE && global_history_q[0]) ?
  (bht_read_even_w>=2'd2) : (bht_read_odd_data_w>=2'd2)));
wire [2:0] npc_kind_even_w=btb_kind_even_q[btb_read_group_w];
wire [2:0] npc_kind_odd_w=btb_kind_odd_q[btb_read_group_w];
wire npc_ret_even_w=RAS_ENABLE && npc_kind_even_w[1] && !ras_pc_pred_w[0];
wire npc_ret_odd_w=RAS_ENABLE && npc_kind_odd_w[1] && !ras_pc_pred_w[0];
(* syn_keep=1 *) wire [31:0] npc_bank_even_pc_w=npc_ret_even_w ? ras_pc_pred_w :
 (npc_bht_for_even_w || npc_kind_even_w[0]) ? btb_target_even_q[btb_read_group_w] : npc_sequential_increment_w;
(* syn_keep=1 *) wire [31:0] npc_bank_odd_pc_w=npc_ret_odd_w ? ras_pc_pred_w :
 (npc_bht_for_odd_w || npc_kind_odd_w[0]) ? btb_target_odd_q[btb_read_group_w] : npc_sequential_increment_w;
assign next_pc_f_o=(!pc_f_i[2] && btb_hit_even_w) ? npc_bank_even_pc_w :
 btb_hit_odd_w ? npc_bank_odd_pc_w : npc_sequential_increment_w;

assign next_taken_f_o = (btb_valid_w & (ras_ret_pred_w | bht_predict_taken_w | btb_is_jmp_r)) ? 
                        pc_f_i[2] ? {btb_upper_r, 1'b0} :
                        {btb_upper_r, ~btb_upper_r} : 2'b0;

assign pred_taken_w   = btb_valid_w & (ras_ret_pred_w | bht_predict_taken_w | btb_is_jmp_r) & pc_accept_i;
assign pred_ntaken_w  = btb_valid_w & ~pred_taken_w & pc_accept_i;


end
//-----------------------------------------------------------------
// No branch prediction
//-----------------------------------------------------------------
else
begin: NO_BRANCH_PREDICTION

assign next_pc_f_o    = {pc_f_i[31:3],3'b0} + 32'd8;
assign next_taken_f_o = 2'b0;

end
endgenerate

endmodule


module biriscv_npc_lfsr
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter DEPTH            = 32
    ,parameter ADDR_W           = 5
    ,parameter INITIAL_VALUE    = 16'h0001
    ,parameter TAP_VALUE        = 16'hB400
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           hit_i
    ,input  [ADDR_W-1:0]  hit_entry_i
    ,input           alloc_i

    // Outputs
    ,output [ADDR_W-1:0]  alloc_entry_o
);

//-----------------------------------------------------------------
// Scheme: LFSR
//-----------------------------------------------------------------
reg [15:0] lfsr_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    lfsr_q <= INITIAL_VALUE;
else if (alloc_i)
begin
    if (lfsr_q[0])
        lfsr_q <= {1'b0, lfsr_q[15:1]} ^ TAP_VALUE;
    else
        lfsr_q <= {1'b0, lfsr_q[15:1]};
end

assign alloc_entry_o = lfsr_q[ADDR_W-1:0];





endmodule
