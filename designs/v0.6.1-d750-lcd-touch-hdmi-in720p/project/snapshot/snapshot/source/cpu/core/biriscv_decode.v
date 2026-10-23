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

module biriscv_decode
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_MULDIV   = 1
    ,parameter EXTRA_DECODE_STAGE = 0
    ,parameter SUPPORT_REFILL_PREDECODE=0
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           fetch_in_valid_i
    ,input [33:0] fetch_in_metadata_i
    ,input  [ 63:0]  fetch_in_instr_i
    ,input  [  1:0]  fetch_in_pred_branch_i
    ,input  [ 31:0]  fetch_in_pred_next_pc_i
    ,input           fetch_in_fault_fetch_i
    ,input           fetch_in_fault_page_i
    ,input  [ 31:0]  fetch_in_pc_i
    ,input           fetch_out0_accept_i
    ,input           fetch_out1_accept_i
    ,input           branch_request_i
    ,input  [ 31:0]  branch_pc_i
    ,input  [  1:0]  branch_priv_i

    // Outputs
    ,output [63:0]   head_opcode_next_o
    ,output          head_reload_o
    ,output          fetch_in_accept_o
    ,output          fetch_out0_valid_o
    ,output [31:0]   fetch_out0_pred_next_pc_o
    ,output          fetch_out0_pred_taken_o
    ,output [ 31:0]  fetch_out0_instr_o
    ,output [  8:0]  fetch_out0_alu_ctrl_o
    ,output [ 31:0]  fetch_out0_pc_o
    ,output          fetch_out0_fault_fetch_o
    ,output          fetch_out0_fault_page_o
    ,output          fetch_out0_instr_exec_o
    ,output          fetch_out0_instr_lsu_o
    ,output          fetch_out0_instr_branch_o
    ,output          fetch_out0_instr_mul_o
    ,output          fetch_out0_instr_div_o
    ,output          fetch_out0_instr_csr_o
    ,output          fetch_out0_instr_rd_valid_o
    ,output          fetch_out0_instr_invalid_o
    ,output          fetch_out1_valid_o
    ,output [31:0]   fetch_out1_pred_next_pc_o
    ,output          fetch_out1_pred_taken_o
    ,output [ 31:0]  fetch_out1_instr_o
    ,output [  8:0]  fetch_out1_alu_ctrl_o
    ,output [ 31:0]  fetch_out1_pc_o
    ,output          fetch_out1_fault_fetch_o
    ,output          fetch_out1_fault_page_o
    ,output          fetch_out1_instr_exec_o
    ,output          fetch_out1_instr_lsu_o
    ,output          fetch_out1_instr_branch_o
    ,output          fetch_out1_instr_mul_o
    ,output          fetch_out1_instr_div_o
    ,output          fetch_out1_instr_csr_o
    ,output          fetch_out1_instr_rd_valid_o
    ,output          fetch_out1_instr_invalid_o
);



wire        enable_muldiv_w     = SUPPORT_MULDIV;

//-----------------------------------------------------------------
// 2 cycle frontend latency
//-----------------------------------------------------------------
generate
if (EXTRA_DECODE_STAGE)
begin
    wire        fetch_in_fault_page_w;
    wire        fetch_in_fault_fetch_w;
    wire [1:0]  fetch_in_pred_branch_w;
    wire [31:0] fetch_in_pred_next_pc_w;
    wire [63:0] fetch_in_instr_raw_w;
    wire [63:0] fetch_in_instr_w;
    wire [31:0] fetch_in_pc_w;
    wire        fetch_in_valid_w;

    reg [33:0] metadata_buffer_q;
    wire [33:0] fetch_metadata_w=metadata_buffer_q;
    always @(posedge clk_i or posedge rst_i)
    if(rst_i)metadata_buffer_q<=0;
    else if(branch_request_i)metadata_buffer_q<=0;
    else if(!fetch_in_valid_w || fetch_in_accept_o)metadata_buffer_q<=fetch_in_metadata_i;
    reg [132:0] fetch_buffer_q;

    always @ (posedge clk_i or posedge rst_i)
    if (rst_i)
        fetch_buffer_q <= 133'b0;
    else if (branch_request_i)
        fetch_buffer_q <= 133'b0;
    else if (!fetch_in_valid_w || fetch_in_accept_o)
        fetch_buffer_q <= {fetch_in_pred_next_pc_i, fetch_in_fault_page_i, fetch_in_fault_fetch_i, fetch_in_pred_branch_i, fetch_in_instr_i, fetch_in_pc_i, fetch_in_valid_i};

    assign {fetch_in_pred_next_pc_w, fetch_in_fault_page_w, 
            fetch_in_fault_fetch_w, 
            fetch_in_pred_branch_w, 
            fetch_in_instr_raw_w, 
            fetch_in_pc_w, 
            fetch_in_valid_w} = fetch_buffer_q;

    assign fetch_in_instr_w = (fetch_in_fault_page_w | fetch_in_fault_fetch_w) ? 64'b0 : fetch_in_instr_raw_w;

    wire [8:0] alu0_in_w,alu1_in_w;
    wire [8:0] alu0_legacy_w;
    biriscv_alu_predecode u_alu_dec0(.opcode_i(fetch_in_instr_w[31:0]),.control_o(alu0_legacy_w));
    assign alu0_in_w=(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV) ?
        ((fetch_in_fault_page_w || fetch_in_fault_fetch_w) ? 9'b0 : fetch_metadata_w[8+:9]) : alu0_legacy_w;
    wire [8:0] alu1_legacy_w;
    biriscv_alu_predecode u_alu_dec1(.opcode_i(fetch_in_instr_w[63:32]),.control_o(alu1_legacy_w));
    assign alu1_in_w=(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV) ?
        ((fetch_in_fault_page_w || fetch_in_fault_fetch_w) ? 9'b0 : fetch_metadata_w[25+:9]) : alu1_legacy_w;
    wire [7:0] info0_in_w;
    wire [9:0] info0_out_w;
    wire [7:0] info1_in_w;
    wire [9:0] info1_out_w;


    biriscv_cached_decode #(.ENABLE(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV))
    u_dec0
    (
         .valid_i(fetch_in_valid_w)
        ,.fetch_fault_i(fetch_in_fault_fetch_w | fetch_in_fault_page_w)
        ,.enable_muldiv_i(enable_muldiv_w)
        ,.opcode_i(fetch_in_instr_w[31:0])
        ,.cached_i(fetch_metadata_w[0+:8])

        ,.invalid_o(info0_in_w[7])
        ,.exec_o(info0_in_w[6])
        ,.lsu_o(info0_in_w[5])
        ,.branch_o(info0_in_w[4])
        ,.mul_o(info0_in_w[3])
        ,.div_o(info0_in_w[2])
        ,.csr_o(info0_in_w[1])
        ,.rd_valid_o(info0_in_w[0])
    );

    biriscv_cached_decode #(.ENABLE(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV))
    u_dec1
    (
         .valid_i(fetch_in_valid_w)
        ,.fetch_fault_i(fetch_in_fault_fetch_w | fetch_in_fault_page_w)
        ,.enable_muldiv_i(enable_muldiv_w)
        ,.opcode_i(fetch_in_instr_w[63:32])
        ,.cached_i(fetch_metadata_w[17+:8])

        ,.invalid_o(info1_in_w[7])
        ,.exec_o(info1_in_w[6])
        ,.lsu_o(info1_in_w[5])
        ,.branch_o(info1_in_w[4])
        ,.mul_o(info1_in_w[3])
        ,.div_o(info1_in_w[2])
        ,.csr_o(info1_in_w[1])
        ,.rd_valid_o(info1_in_w[0])
    );

    fetch_fifo
    #( .OPC_INFO_W(19) )
    u_fifo
    (
         .clk_i(clk_i)
        ,.rst_i(rst_i)

        ,.flush_i(branch_request_i)

        // Input side
        ,.push_i(fetch_in_valid_w)
        ,.pc_in_i(fetch_in_pc_w)
        ,.pred_in_i(fetch_in_pred_branch_w)
        ,.pred_next_pc_in_i(fetch_in_pred_next_pc_w)
        ,.data_in_i(fetch_in_instr_w)
        ,.info0_in_i({alu0_in_w,info0_in_w, fetch_in_fault_page_w, fetch_in_fault_fetch_w})
        ,.info1_in_i({alu1_in_w,info1_in_w, fetch_in_fault_page_w, fetch_in_fault_fetch_w})
        ,.accept_o(fetch_in_accept_o)
        ,.head_opcode_next_o(head_opcode_next_o)
        ,.head_reload_o(head_reload_o)

        // Outputs
        ,.valid0_o(fetch_out0_valid_o)
        ,.pred_next_pc0_out_o(fetch_out0_pred_next_pc_o)
        ,.pred_taken0_out_o(fetch_out0_pred_taken_o)
        ,.pc0_out_o(fetch_out0_pc_o)
        ,.data0_out_o(fetch_out0_instr_o)
        ,.info0_out_o({fetch_out0_alu_ctrl_o,fetch_out0_instr_invalid_o, fetch_out0_instr_exec_o,
                       fetch_out0_instr_lsu_o,     fetch_out0_instr_branch_o,
                       fetch_out0_instr_mul_o,     fetch_out0_instr_div_o,
                       fetch_out0_instr_csr_o,     fetch_out0_instr_rd_valid_o,
                       fetch_out0_fault_page_o,    fetch_out0_fault_fetch_o})
        ,.pop0_i(fetch_out0_accept_i)

        ,.valid1_o(fetch_out1_valid_o)
        ,.pred_next_pc1_out_o(fetch_out1_pred_next_pc_o)
        ,.pred_taken1_out_o(fetch_out1_pred_taken_o)
        ,.pc1_out_o(fetch_out1_pc_o)
        ,.data1_out_o(fetch_out1_instr_o)
        ,.info1_out_o({fetch_out1_alu_ctrl_o,fetch_out1_instr_invalid_o, fetch_out1_instr_exec_o,
                       fetch_out1_instr_lsu_o,     fetch_out1_instr_branch_o,
                       fetch_out1_instr_mul_o,     fetch_out1_instr_div_o,
                       fetch_out1_instr_csr_o,     fetch_out1_instr_rd_valid_o,
                       fetch_out1_fault_page_o,    fetch_out1_fault_fetch_o})
        ,.pop1_i(fetch_out1_accept_i)
    );
end
//-----------------------------------------------------------------
// 1 cycle frontend latency
//-----------------------------------------------------------------
else
begin
    wire        fetch_in_fault_page_w;
    wire        fetch_in_fault_fetch_w;
    wire [1:0]  fetch_in_pred_branch_w;
    wire [31:0] fetch_in_pred_next_pc_w;
    wire [63:0] fetch_in_instr_raw_w;
    wire [63:0] fetch_in_instr_w;
    wire [31:0] fetch_in_pc_w;
    wire        fetch_in_valid_w;

    wire [33:0] fetch_metadata_w=fetch_in_metadata_i;
    // Decode the incoming fetch word before the existing FIFO edge.
    // This retains the one-cycle frontend and original FIFO ready protocol.
    assign fetch_in_fault_page_w = fetch_in_fault_page_i;
    assign fetch_in_fault_fetch_w = fetch_in_fault_fetch_i;
    assign fetch_in_pred_branch_w = fetch_in_pred_branch_i;
    assign fetch_in_pred_next_pc_w = fetch_in_pred_next_pc_i;
    assign fetch_in_instr_raw_w = fetch_in_instr_i;
    assign fetch_in_pc_w = fetch_in_pc_i;
    assign fetch_in_valid_w = fetch_in_valid_i;

    assign fetch_in_instr_w = (fetch_in_fault_page_w | fetch_in_fault_fetch_w) ? 64'b0 : fetch_in_instr_raw_w;

    wire [8:0] alu0_in_w,alu1_in_w;
    wire [8:0] alu0_legacy_w;
    biriscv_alu_predecode u_alu_dec0(.opcode_i(fetch_in_instr_w[31:0]),.control_o(alu0_legacy_w));
    assign alu0_in_w=(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV) ?
        ((fetch_in_fault_page_w || fetch_in_fault_fetch_w) ? 9'b0 : fetch_metadata_w[8+:9]) : alu0_legacy_w;
    wire [8:0] alu1_legacy_w;
    biriscv_alu_predecode u_alu_dec1(.opcode_i(fetch_in_instr_w[63:32]),.control_o(alu1_legacy_w));
    assign alu1_in_w=(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV) ?
        ((fetch_in_fault_page_w || fetch_in_fault_fetch_w) ? 9'b0 : fetch_metadata_w[25+:9]) : alu1_legacy_w;
    wire [7:0] info0_in_w;
    wire [9:0] info0_out_w;
    wire [7:0] info1_in_w;
    wire [9:0] info1_out_w;


    biriscv_cached_decode #(.ENABLE(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV))
    u_dec0
    (
         .valid_i(fetch_in_valid_w)
        ,.fetch_fault_i(fetch_in_fault_fetch_w | fetch_in_fault_page_w)
        ,.enable_muldiv_i(enable_muldiv_w)
        ,.opcode_i(fetch_in_instr_w[31:0])
        ,.cached_i(fetch_metadata_w[0+:8])

        ,.invalid_o(info0_in_w[7])
        ,.exec_o(info0_in_w[6])
        ,.lsu_o(info0_in_w[5])
        ,.branch_o(info0_in_w[4])
        ,.mul_o(info0_in_w[3])
        ,.div_o(info0_in_w[2])
        ,.csr_o(info0_in_w[1])
        ,.rd_valid_o(info0_in_w[0])
    );

    biriscv_cached_decode #(.ENABLE(SUPPORT_REFILL_PREDECODE && SUPPORT_MULDIV))
    u_dec1
    (
         .valid_i(fetch_in_valid_w)
        ,.fetch_fault_i(fetch_in_fault_fetch_w | fetch_in_fault_page_w)
        ,.enable_muldiv_i(enable_muldiv_w)
        ,.opcode_i(fetch_in_instr_w[63:32])
        ,.cached_i(fetch_metadata_w[17+:8])

        ,.invalid_o(info1_in_w[7])
        ,.exec_o(info1_in_w[6])
        ,.lsu_o(info1_in_w[5])
        ,.branch_o(info1_in_w[4])
        ,.mul_o(info1_in_w[3])
        ,.div_o(info1_in_w[2])
        ,.csr_o(info1_in_w[1])
        ,.rd_valid_o(info1_in_w[0])
    );

    fetch_fifo
    #( .OPC_INFO_W(19) )
    u_fifo
    (
         .clk_i(clk_i)
        ,.rst_i(rst_i)

        ,.flush_i(branch_request_i)

        // Input side
        ,.push_i(fetch_in_valid_w)
        ,.pc_in_i(fetch_in_pc_w)
        ,.pred_in_i(fetch_in_pred_branch_w)
        ,.pred_next_pc_in_i(fetch_in_pred_next_pc_w)
        ,.data_in_i(fetch_in_instr_w)
        ,.info0_in_i({alu0_in_w,info0_in_w, fetch_in_fault_page_w, fetch_in_fault_fetch_w})
        ,.info1_in_i({alu1_in_w,info1_in_w, fetch_in_fault_page_w, fetch_in_fault_fetch_w})
        ,.accept_o(fetch_in_accept_o)
        ,.head_opcode_next_o(head_opcode_next_o)
        ,.head_reload_o(head_reload_o)

        // Outputs
        ,.valid0_o(fetch_out0_valid_o)
        ,.pred_next_pc0_out_o(fetch_out0_pred_next_pc_o)
        ,.pred_taken0_out_o(fetch_out0_pred_taken_o)
        ,.pc0_out_o(fetch_out0_pc_o)
        ,.data0_out_o(fetch_out0_instr_o)
        ,.info0_out_o({fetch_out0_alu_ctrl_o,fetch_out0_instr_invalid_o, fetch_out0_instr_exec_o,
                       fetch_out0_instr_lsu_o,     fetch_out0_instr_branch_o,
                       fetch_out0_instr_mul_o,     fetch_out0_instr_div_o,
                       fetch_out0_instr_csr_o,     fetch_out0_instr_rd_valid_o,
                       fetch_out0_fault_page_o,    fetch_out0_fault_fetch_o})
        ,.pop0_i(fetch_out0_accept_i)

        ,.valid1_o(fetch_out1_valid_o)
        ,.pred_next_pc1_out_o(fetch_out1_pred_next_pc_o)
        ,.pred_taken1_out_o(fetch_out1_pred_taken_o)
        ,.pc1_out_o(fetch_out1_pc_o)
        ,.data1_out_o(fetch_out1_instr_o)
        ,.info1_out_o({fetch_out1_alu_ctrl_o,fetch_out1_instr_invalid_o, fetch_out1_instr_exec_o,
                       fetch_out1_instr_lsu_o,     fetch_out1_instr_branch_o,
                       fetch_out1_instr_mul_o,     fetch_out1_instr_div_o,
                       fetch_out1_instr_csr_o,     fetch_out1_instr_rd_valid_o,
                       fetch_out1_fault_page_o,    fetch_out1_fault_fetch_o})
        ,.pop1_i(fetch_out1_accept_i)
    );
end
endgenerate

endmodule

module fetch_fifo
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
    parameter WIDTH   = 64,
    parameter DEPTH   = 2,
    parameter ADDR_W  = 1,
    parameter OPC_INFO_W = 10
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
     input                  clk_i
    ,input                  rst_i

    ,input                  flush_i

    // Input side
    ,input                  push_i
    ,input  [31:0]          pc_in_i
    ,input  [1:0]           pred_in_i
    ,input  [31:0]          pred_next_pc_in_i
    ,input  [WIDTH-1:0]     data_in_i
    ,input [OPC_INFO_W-1:0] info0_in_i
    ,input [OPC_INFO_W-1:0] info1_in_i
    ,output [WIDTH-1:0]     head_opcode_next_o
    ,output                 head_reload_o
    ,output                 accept_o

    // Outputs
    ,output                 valid0_o
    ,output [31:0]          pred_next_pc0_out_o
    ,output                 pred_taken0_out_o
    ,output  [31:0]         pc0_out_o
    ,output [(WIDTH/2)-1:0] data0_out_o
    ,output[OPC_INFO_W-1:0] info0_out_o
    ,input                  pop0_i

    ,output                 valid1_o
    ,output [31:0]          pred_next_pc1_out_o
    ,output                 pred_taken1_out_o
    ,output  [31:0]         pc1_out_o
    ,output [(WIDTH/2)-1:0] data1_out_o
    ,output[OPC_INFO_W-1:0] info1_out_o
    ,input                  pop1_i
);

generate if (DEPTH == 2 && ADDR_W == 1) begin : g_head

// Two-entry ordered fetch queue. The visible entry is always register zero,
// avoiding an asynchronous rd_ptr mux ahead of register reads and issue.
wire [31:0] head_pc_q;
wire [31:0] tail_pc_q;
wire [31:0] head_pred_next_pc_q;
wire [31:0] tail_pred_next_pc_q;
wire [1:0] head_pred_q;
wire [1:0] tail_pred_q;
wire [WIDTH-1:0] head_data_q;
wire [WIDTH-1:0] tail_data_q;
wire [OPC_INFO_W-1:0] head_info0_q, head_info1_q;
reg [OPC_INFO_W-1:0] tail_info0_q, tail_info1_q;
wire head_v0_q, head_v1_q;
reg tail_v0_q, tail_v1_q;
reg [1:0] count_q;
wire push_w = push_i && accept_o;
wire pop0_w = pop0_i && valid0_o;
wire pop1_w = pop1_i && valid1_o;
wire complete_w = (pop0_w && !valid1_o) ||
                  (pop1_w && !valid0_o) || (pop0_w && pop1_w);
assign accept_o = count_q != 2;
assign valid0_o = count_q != 0 && head_v0_q;
assign valid1_o = count_q != 0 && head_v1_q;
assign pc0_out_o = {head_pc_q[31:3],3'b000};
assign pc1_out_o = {head_pc_q[31:3],3'b100};
assign pred_taken0_out_o=head_pred_q[0];
assign pred_taken1_out_o=head_pred_q[1];
assign pred_next_pc0_out_o=head_pred_q[0] ? head_pred_next_pc_q : pc0_out_o+32'd4;
assign pred_next_pc1_out_o=head_pred_q[1] ? head_pred_next_pc_q : pc1_out_o+32'd4;

assign data0_out_o = head_data_q[(WIDTH/2)-1:0];
assign data1_out_o = head_data_q[WIDTH-1:(WIDTH/2)];
assign info0_out_o = head_info0_q;
assign info1_out_o = head_info1_q;
// Expose exactly the payload loaded at the existing head edge. Push-to-head
// overrides tail promotion with the same priority as the sequential block.
wire incoming_head_w=push_w && (count_q==0 || complete_w);
assign head_reload_o=!flush_i && (incoming_head_w || (complete_w && count_q==2));
// A real head reload with count2 always promotes tail (push is full).
// Every other real reload comes from incoming push. Select speculative data
// using only registered count; late pop/admission only qualifies capture.
assign head_opcode_next_o=(count_q==2) ? tail_data_q : data_in_i;
// BEGIN_CM4_FIFO_PAYLOAD_ALTERNATIVES
// Both data alternatives are captured every edge. The original head-reload
// event selects one registered alternative; queue/control scheduling stays.
reg fifo_payload_reload_q /* synthesis syn_maxfan = 32 */;
reg [31:0] head_pc_incoming_q,head_pc_held_q;
assign head_pc_q=fifo_payload_reload_q ? head_pc_incoming_q : head_pc_held_q;
reg [31:0] head_pred_next_pc_incoming_q,head_pred_next_pc_held_q;
assign head_pred_next_pc_q=fifo_payload_reload_q ? head_pred_next_pc_incoming_q : head_pred_next_pc_held_q;
reg [1:0] head_pred_incoming_q,head_pred_held_q;
assign head_pred_q=fifo_payload_reload_q ? head_pred_incoming_q : head_pred_held_q;
reg [WIDTH-1:0] head_data_incoming_q,head_data_held_q;
assign head_data_q=fifo_payload_reload_q ? head_data_incoming_q : head_data_held_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 fifo_payload_reload_q<=0;
 head_pc_incoming_q<=0;head_pc_held_q<=0;
 head_pred_next_pc_incoming_q<=0;head_pred_next_pc_held_q<=0;
 head_pred_incoming_q<=0;head_pred_held_q<=0;
 head_data_incoming_q<=0;head_data_held_q<=0;
end else begin
 fifo_payload_reload_q<=head_reload_o;
 head_pc_incoming_q<=(count_q==2) ? tail_pc_q : pc_in_i;
 head_pc_held_q<=head_pc_q;
 head_pred_next_pc_incoming_q<=(count_q==2) ? tail_pred_next_pc_q : pred_next_pc_in_i;
 head_pred_next_pc_held_q<=head_pred_next_pc_q;
 head_pred_incoming_q<=(count_q==2) ? tail_pred_q : pred_in_i;
 head_pred_held_q<=head_pred_q;
 head_data_incoming_q<=(count_q==2) ? tail_data_q : data_in_i;
 head_data_held_q<=head_data_q;
end
// END_CM4_FIFO_PAYLOAD_ALTERNATIVES
// Head validity shares the existing payload ownership selector.
// Consume applies to the held alternative; replacement independently supplies valid bits.
reg [1:0] head_valid_incoming_q,head_valid_held_q;
assign {head_v1_q,head_v0_q}=fifo_payload_reload_q ? head_valid_incoming_q : head_valid_held_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin head_valid_incoming_q<=0;head_valid_held_q<=0;end
else begin
 head_valid_incoming_q<=(count_q==2) ? {tail_v1_q,tail_v0_q} : {~pred_in_i[0],1'b1};
 head_valid_held_q<=flush_i ? {head_v1_q,head_v0_q} :
      {head_v1_q && !pop1_w,head_v0_q && !pop0_w};
end

// Same-edge head metadata alternatives; original zero-on-flush view.
// Select metadata before the original head edge. The same reload
// event chooses incoming/tail data; flush keeps the original zero view.
reg [OPC_INFO_W-1:0] head_info0_selected_q;
assign head_info0_q=head_info0_selected_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)head_info0_selected_q<=0;
else head_info0_selected_q<=head_reload_o ?
 ((count_q==2) ? tail_info0_q : info0_in_i) :
 (flush_i ? {OPC_INFO_W{1'b0}} : head_info0_selected_q);
// Select metadata before the original head edge. The same reload
// event chooses incoming/tail data; flush keeps the original zero view.
reg [OPC_INFO_W-1:0] head_info1_selected_q;
assign head_info1_q=head_info1_selected_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)head_info1_selected_q<=0;
else head_info1_selected_q<=head_reload_o ?
 ((count_q==2) ? tail_info1_q : info1_in_i) :
 (flush_i ? {OPC_INFO_W{1'b0}} : head_info1_selected_q);

// BEGIN_CM4_FIFO_TAIL_ALTERNATIVES
// Preserve the exact procedural tail-write event, including if/else priority.
reg tail_payload_reload_r;
always @* begin
 tail_payload_reload_r=0;
 if(flush_i);
 else if(push_w)begin
  if(count_q==0 || complete_w);
  else tail_payload_reload_r=1;
 end
end
reg tail_payload_reload_q /* synthesis syn_maxfan = 32 */;
reg [31:0] tail_pc_incoming_q,tail_pc_held_q;
assign tail_pc_q=tail_payload_reload_q ? tail_pc_incoming_q : tail_pc_held_q;
reg [31:0] tail_pred_next_pc_incoming_q,tail_pred_next_pc_held_q;
assign tail_pred_next_pc_q=tail_payload_reload_q ? tail_pred_next_pc_incoming_q : tail_pred_next_pc_held_q;
reg [1:0] tail_pred_incoming_q,tail_pred_held_q;
assign tail_pred_q=tail_payload_reload_q ? tail_pred_incoming_q : tail_pred_held_q;
reg [WIDTH-1:0] tail_data_incoming_q,tail_data_held_q;
assign tail_data_q=tail_payload_reload_q ? tail_data_incoming_q : tail_data_held_q;
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 tail_payload_reload_q<=0;
 tail_pc_incoming_q<=0;tail_pc_held_q<=0;
 tail_pred_next_pc_incoming_q<=0;tail_pred_next_pc_held_q<=0;
 tail_pred_incoming_q<=0;tail_pred_held_q<=0;
 tail_data_incoming_q<=0;tail_data_held_q<=0;
end else begin
 tail_payload_reload_q<=tail_payload_reload_r;
 tail_pc_incoming_q<=pc_in_i;
 tail_pc_held_q<=tail_pc_q;
 tail_pred_next_pc_incoming_q<=pred_next_pc_in_i;
 tail_pred_next_pc_held_q<=tail_pred_next_pc_q;
 tail_pred_incoming_q<=pred_in_i;
 tail_pred_held_q<=tail_pred_q;
 tail_data_incoming_q<=data_in_i;
 tail_data_held_q<=tail_data_q;
end
// END_CM4_FIFO_TAIL_ALTERNATIVES



always @(posedge clk_i or posedge rst_i)
if (rst_i) begin
    count_q <= 0;
     
    
     
     
    tail_info0_q <= 0; tail_info1_q <= 0;
     
    tail_v0_q <= 0; tail_v1_q <= 0;
end else if (flush_i) begin
    count_q <= 0;
     
    tail_info0_q <= 0; tail_info1_q <= 0;
end else begin
    case ({push_w,complete_w})
    2'b10: count_q <= count_q + 1'b1;
    2'b01: count_q <= count_q - 1'b1;
    default: ;
    endcase

    if (complete_w && count_q == 2) begin
        
        
        
        
        
        
        
    end else begin
        if (pop0_w);
        if (pop1_w);
    end

    if (push_w) begin
        if (count_q == 0 || complete_w) begin
            
            
            
            
            
            
            
        end else begin
            
            
            
            tail_info0_q <= info0_in_i;
            tail_info1_q <= info1_in_i;
            tail_v0_q <= 1;
            tail_v1_q <= ~pred_in_i[0];
        end
    end
end

end else begin : g_ring
//-----------------------------------------------------------------
// Local Params
//-----------------------------------------------------------------
localparam COUNT_W = ADDR_W + 1;

//-----------------------------------------------------------------
// Registers
//-----------------------------------------------------------------
reg [31:0]           pc_q[DEPTH-1:0];
reg [31:0] prediction_target_q[DEPTH-1:0];
reg [1:0] prediction_mask_q[DEPTH-1:0];
reg                  valid0_q[DEPTH-1:0];
reg                  valid1_q[DEPTH-1:0];
reg [OPC_INFO_W-1:0] info0_q[DEPTH-1:0];
reg [OPC_INFO_W-1:0] info1_q[DEPTH-1:0];
reg [WIDTH-1:0]      ram_q[DEPTH-1:0];
reg [ADDR_W-1:0]     rd_ptr_q;
reg [ADDR_W-1:0]     wr_ptr_q;
reg [COUNT_W-1:0]    count_q;

//-----------------------------------------------------------------
// Sequential
//-----------------------------------------------------------------
wire push_w         = (push_i & accept_o);
wire pop1_w         = (pop0_i & valid0_o);
wire pop2_w         = (pop1_i & valid1_o);
wire pop_complete_w = ((pop1_w && ~valid1_o) || (pop2_w && ~valid0_o) || (pop1_w && pop2_w));
wire [ADDR_W-1:0] next_head_ptr_w=rd_ptr_q+1'b1;
wire [ADDR_W-1:0] load_head_ptr_w=pop_complete_w ? next_head_ptr_w : rd_ptr_q;
assign head_reload_o=!flush_i && ((pop_complete_w && count_q>1) ||
    (push_w && (count_q==0 || (pop_complete_w && count_q==1))));
// A nonempty reload advances rd_ptr; empty/last-entry replacement
// reloads incoming data. Invalid lookahead data is unobserved by RF capture.
assign head_opcode_next_o=(count_q<=1) ? data_in_i : ram_q[next_head_ptr_w];


integer i;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    count_q   <= {(COUNT_W) {1'b0}};
    rd_ptr_q  <= {(ADDR_W) {1'b0}};
    wr_ptr_q  <= {(ADDR_W) {1'b0}};

    for (i = 0; i < DEPTH; i = i + 1) 
    begin
        ram_q[i]         <= {(WIDTH) {1'b0}};
        pc_q[i]          <= 32'b0;
        prediction_target_q[i]<=0;prediction_mask_q[i]<=0;
        info0_q[i]       <= {(OPC_INFO_W) {1'b0}};
        info1_q[i]       <= {(OPC_INFO_W) {1'b0}};
        valid0_q[i]      <= 1'b0;
        valid1_q[i]      <= 1'b0;
    end
end
else if (flush_i)
begin
    count_q   <= {(COUNT_W) {1'b0}};
    rd_ptr_q  <= {(ADDR_W) {1'b0}};
    wr_ptr_q  <= {(ADDR_W) {1'b0}};

    for (i = 0; i < DEPTH; i = i + 1) 
    begin
        info0_q[i]       <= {(OPC_INFO_W) {1'b0}};
        info1_q[i]       <= {(OPC_INFO_W) {1'b0}};
        //valid0_q[i]      <= 1'b0; // TODO:...
        //valid1_q[i]      <= 1'b0; // TODO:...
    end
end
else
begin
    // Push
    if (push_w)
    begin
        ram_q[wr_ptr_q]     <= data_in_i;
        pc_q[wr_ptr_q]      <= pc_in_i;
        prediction_target_q[wr_ptr_q]<=pred_next_pc_in_i;prediction_mask_q[wr_ptr_q]<=pred_in_i;
        info0_q[wr_ptr_q]   <= info0_in_i;
        info1_q[wr_ptr_q]   <= info1_in_i;
        valid0_q[wr_ptr_q]  <= 1'b1;
        valid1_q[wr_ptr_q]  <= ~pred_in_i[0];
        wr_ptr_q            <= wr_ptr_q + 1;
    end

    if (pop1_w)
        valid0_q[rd_ptr_q] <= 1'b0;
    if (pop2_w)
        valid1_q[rd_ptr_q] <= 1'b0;

    // Both instructions completed
    if (pop_complete_w)
        rd_ptr_q  <= rd_ptr_q + 1;

    if (push_w & ~pop_complete_w)
        count_q <= count_q + 1;
    else if (~push_w & pop_complete_w)
        count_q <= count_q - 1;
end

//-------------------------------------------------------------------
// Combinatorial
//-------------------------------------------------------------------
/* verilator lint_off WIDTH */
assign valid0_o      = (count_q != 0) & valid0_q[rd_ptr_q];
assign valid1_o      = (count_q != 0) & valid1_q[rd_ptr_q];
assign accept_o      = (count_q != DEPTH);
/* verilator lint_on WIDTH */

assign pc0_out_o     = {pc_q[rd_ptr_q][31:3],3'b000};
assign pc1_out_o     = {pc_q[rd_ptr_q][31:3],3'b100};
assign pred_taken0_out_o=prediction_mask_q[rd_ptr_q][0];
assign pred_taken1_out_o=prediction_mask_q[rd_ptr_q][1];
assign pred_next_pc0_out_o=prediction_mask_q[rd_ptr_q][0] ? prediction_target_q[rd_ptr_q] : pc0_out_o+32'd4;
assign pred_next_pc1_out_o=prediction_mask_q[rd_ptr_q][1] ? prediction_target_q[rd_ptr_q] : pc1_out_o+32'd4;

assign data0_out_o   = ram_q[rd_ptr_q][(WIDTH/2)-1:0];
assign data1_out_o   = ram_q[rd_ptr_q][WIDTH-1:(WIDTH/2)];

assign info0_out_o   = info0_q[rd_ptr_q];
assign info1_out_o   = info1_q[rd_ptr_q];




end endgenerate
endmodule
