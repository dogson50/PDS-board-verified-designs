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

module biriscv_lsu
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter SUPPORT_CANCEL = 0
    ,parameter SUPPORT_RESOLVE_CANCEL = 0
    ,parameter MEM_CACHE_BOOT_ENABLE = 0
    ,parameter MEM_CACHE_DMA_ENABLE = 0
    ,parameter MEM_CACHE_ADDR_MIN = 0
    ,parameter MEM_CACHE_ADDR_MAX = 32'hffffffff
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
     input           clk_i
    ,input           rst_i
    ,input           opcode_valid_i
    ,input           opcode_cancel_i
    ,input           completion_hold_i
    ,input           e1_cancel_i
    ,input  [ 31:0]  opcode_opcode_i
    ,input  [ 31:0]  opcode_pc_i
    ,input           opcode_invalid_i
    ,input  [  4:0]  opcode_rd_idx_i
    ,input  [  4:0]  opcode_ra_idx_i
    ,input  [  4:0]  opcode_rb_idx_i
    ,input  [ 31:0]  opcode_ra_operand_i
    ,input  [ 31:0]  opcode_rb_operand_i
    ,input  [ 31:0]  mem_data_rd_i
    ,input           mem_accept_i
    ,input           mem_ack_i
    ,input           mem_error_i
    ,input  [ 10:0]  mem_resp_tag_i
    ,input           mem_load_fault_i
    ,input           mem_store_fault_i

    // Outputs
    ,output [ 31:0]  mem_addr_o
    ,output [ 31:0]  mem_data_wr_o
    ,output          mem_rd_o
    ,output [  3:0]  mem_wr_o
    ,output          mem_cacheable_o
    ,output [ 10:0]  mem_req_tag_o
    ,output          mem_invalidate_o
    ,output          mem_writeback_o
    ,output          mem_flush_o
    ,output          writeback_valid_o
    ,output [ 31:0]  writeback_value_o
    ,output [  5:0]  writeback_exception_o
    ,output          stall_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "biriscv_defs.v"

//-----------------------------------------------------------------
wire load_inst_w = (((opcode_opcode_i & `INST_LB_MASK) == `INST_LB)  || 
                    ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH)  || 
                    ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW)  || 
                    ((opcode_opcode_i & `INST_LBU_MASK) == `INST_LBU) || 
                    ((opcode_opcode_i & `INST_LHU_MASK) == `INST_LHU) || 
                    ((opcode_opcode_i & `INST_LWU_MASK) == `INST_LWU));

wire load_signed_inst_w = (((opcode_opcode_i & `INST_LB_MASK) == `INST_LB)  || 
                           ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH)  || 
                           ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW));

wire store_inst_w = (((opcode_opcode_i & `INST_SB_MASK) == `INST_SB)  || 
                     ((opcode_opcode_i & `INST_SH_MASK) == `INST_SH)  || 
                     ((opcode_opcode_i & `INST_SW_MASK) == `INST_SW));

wire req_lb_w = ((opcode_opcode_i & `INST_LB_MASK) == `INST_LB) || ((opcode_opcode_i & `INST_LBU_MASK) == `INST_LBU);
wire req_lh_w = ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH) || ((opcode_opcode_i & `INST_LHU_MASK) == `INST_LHU);
wire req_lw_w = ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW) || ((opcode_opcode_i & `INST_LWU_MASK) == `INST_LWU);
wire req_sb_w = ((opcode_opcode_i & `INST_LB_MASK) == `INST_SB);
wire req_sh_w = ((opcode_opcode_i & `INST_LH_MASK) == `INST_SH);
wire req_sw_w = ((opcode_opcode_i & `INST_LW_MASK) == `INST_SW);

wire req_sw_lw_w = ((opcode_opcode_i & `INST_SW_MASK) == `INST_SW) || ((opcode_opcode_i & `INST_LW_MASK) == `INST_LW) || ((opcode_opcode_i & `INST_LWU_MASK) == `INST_LWU);
wire req_sh_lh_w = ((opcode_opcode_i & `INST_SH_MASK) == `INST_SH) || ((opcode_opcode_i & `INST_LH_MASK) == `INST_LH) || ((opcode_opcode_i & `INST_LHU_MASK) == `INST_LHU);

reg [31:0]  mem_addr_r;
reg         mem_unaligned_r;
reg         mem_unaligned_raw_r;
reg [31:0]  mem_data_r;
reg         mem_rd_r;
reg [3:0]   mem_wr_r;

always @ *
begin
    mem_addr_r      = 32'b0;
    mem_data_r      = 32'b0;
    mem_unaligned_r = 1'b0;
    mem_unaligned_raw_r = 1'b0;
    mem_wr_r        = 4'b0;
    mem_rd_r        = 1'b0;

    if (((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW))
        mem_addr_r = opcode_ra_operand_i;
    else if (load_inst_w)
        mem_addr_r = opcode_ra_operand_i + {{20{opcode_opcode_i[31]}}, opcode_opcode_i[31:20]};
    else
        mem_addr_r = opcode_ra_operand_i + {{20{opcode_opcode_i[31]}}, opcode_opcode_i[31:25], opcode_opcode_i[11:7]};

    if (req_sw_lw_w)
        mem_unaligned_raw_r = (mem_addr_r[1:0] != 2'b0);
    else if (req_sh_lh_w)
        mem_unaligned_raw_r = mem_addr_r[0];

    mem_unaligned_r = opcode_valid_i && mem_unaligned_raw_r;

    mem_rd_r = (opcode_valid_i && load_inst_w && !mem_unaligned_raw_r);

    if (((opcode_opcode_i & `INST_SW_MASK) == `INST_SW) && !mem_unaligned_raw_r)
    begin
        mem_data_r  = opcode_rb_operand_i;
        mem_wr_r    = 4'hF;
    end
    else if (((opcode_opcode_i & `INST_SH_MASK) == `INST_SH) && !mem_unaligned_raw_r)
    begin
        case (mem_addr_r[1:0])
        2'h2 :
        begin
            mem_data_r  = {opcode_rb_operand_i[15:0],16'h0000};
            mem_wr_r    = 4'b1100;
        end
        default :
        begin
            mem_data_r  = {16'h0000,opcode_rb_operand_i[15:0]};
            mem_wr_r    = 4'b0011;
        end
        endcase
    end
    else if (((opcode_opcode_i & `INST_SB_MASK) == `INST_SB))
    begin
        case (mem_addr_r[1:0])
        2'h3 :
        begin
            mem_data_r  = {opcode_rb_operand_i[7:0],24'h000000};
            mem_wr_r    = 4'b1000;
        end
        2'h2 :
        begin
            mem_data_r  = {{8'h00,opcode_rb_operand_i[7:0]},16'h0000};
            mem_wr_r    = 4'b0100;
        end
        2'h1 :
        begin
            mem_data_r  = {{16'h0000,opcode_rb_operand_i[7:0]},8'h00};
            mem_wr_r    = 4'b0010;
        end
        2'h0 :
        begin
            mem_data_r  = {24'h000000,opcode_rb_operand_i[7:0]};
            mem_wr_r    = 4'b0001;
        end
        default :
        ;
        endcase
    end
    else
        mem_wr_r    = 4'b0;
    // Qualify architectural byte enables after speculative alignment/data.
    if (!opcode_valid_i)mem_wr_r=4'b0;
end

wire dcache_flush_w      = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW) && (opcode_opcode_i[31:20] == `CSR_DFLUSH);
wire dcache_writeback_w  = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW) && (opcode_opcode_i[31:20] == `CSR_DWRITEBACK);
wire dcache_invalidate_w = ((opcode_opcode_i & `INST_CSRRW_MASK) == `INST_CSRRW) && (opcode_opcode_i[31:20] == `CSR_DINVALIDATE);

//-----------------------------------------------------------------

// Two local entries absorb one cycle of backpressure without a cache-ACK
// combinational path into issue admission. External memory remains ordered.
reg [31:0] wb_result_r;
reg [1:0] request_count_q;
reg request_read_q,request_write_q;
reg [77:0] request_data_q[0:1];
reg [1:0] request_cancel_q;
reg last_enqueue_q,last_enqueue_slot_q;
reg external_pending_q,fault_block_q;
reg [1:0] credit_count_q;
reg mem_unaligned_e2_q;
reg [1:0] completion_count_q;
reg completion_read_q,completion_write_q;
reg [37:0] completion_data_q[0:1];
wire completion_valid_q = completion_count_q!=0;
wire [31:0] completion_value_q = completion_data_q[completion_read_q][37:6];
wire [5:0] completion_exception_q = completion_data_q[completion_read_q][5:0];
wire completion_consume_w = completion_valid_q && !completion_hold_i;
wire completion_arrive_w = mem_ack_i || mem_unaligned_e2_q;
wire [5:0] completion_exception_w;
wire fault_arrive_w = completion_arrive_w && (|completion_exception_w);
wire fault_consume_w = completion_consume_w && (|completion_exception_q);
wire queue_flush_w = fault_arrive_w || fault_consume_w;
wire [31:0] mem_addr_q,mem_data_wr_q;
wire mem_rd_q,mem_cacheable_q,mem_invalidate_q,mem_writeback_q,mem_flush_q;
wire [3:0] mem_wr_q;
wire mem_unaligned_q,mem_load_q,mem_xb_q,mem_xh_q,mem_ls_q;
assign {mem_addr_q,mem_data_wr_q,mem_rd_q,mem_wr_q,mem_cacheable_q,
    mem_invalidate_q,mem_writeback_q,mem_flush_q,mem_unaligned_q,
    mem_load_q,mem_xb_q,mem_xh_q,mem_ls_q} = request_data_q[request_read_q];
wire recent_cancel_w = SUPPORT_RESOLVE_CANCEL && e1_cancel_i && last_enqueue_q;
wire head_cancel_w = request_cancel_q[request_read_q] ||
    (recent_cancel_w && last_enqueue_slot_q==request_read_q);
wire request_offer_w = request_count_q!=0 && !head_cancel_w &&
    !fault_block_q && !fault_arrive_w && !fault_consume_w &&
    (credit_count_q<2 || completion_consume_w) && !mem_unaligned_e2_q &&
    (!external_pending_q || (mem_ack_i && !mem_error_i));
wire request_external_w = request_offer_w && !mem_unaligned_q;
wire request_dispatch_w = request_offer_w && (mem_unaligned_q || mem_accept_i);
wire request_pop_w = (request_count_q!=0 && head_cancel_w) || request_dispatch_w;
// LSU sees all CSR opcodes for speculative payload selection; only cache
// maintenance CSRs actually create memory transactions or consume credits.
wire memory_opcode_w = load_inst_w || store_inst_w || dcache_invalidate_w || dcache_writeback_w || dcache_flush_w;
wire request_push_w = opcode_valid_i && memory_opcode_w && !stall_o && !queue_flush_w;
wire cacheable_input_w = (mem_addr_r >= MEM_CACHE_ADDR_MIN && mem_addr_r <= MEM_CACHE_ADDR_MAX) ||
    (MEM_CACHE_BOOT_ENABLE && mem_addr_r<=32'hffff) ||
    (MEM_CACHE_DMA_ENABLE && mem_addr_r>=32'h98000000 && mem_addr_r<=32'h9bffffff) ||
    dcache_invalidate_w || dcache_writeback_w || dcache_flush_w;
assign stall_o = request_count_q==2;
assign mem_addr_o={mem_addr_q[31:2],2'b0};
assign mem_data_wr_o=mem_data_wr_q;
assign mem_rd_o=request_external_w && mem_rd_q;
assign mem_wr_o={4{request_external_w}} & mem_wr_q;
assign mem_cacheable_o=mem_cacheable_q;
assign mem_req_tag_o=11'b0;
assign mem_invalidate_o=request_external_w && mem_invalidate_q;
assign mem_writeback_o=request_external_w && mem_writeback_q;
assign mem_flush_o=request_external_w && mem_flush_q;

always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 request_count_q<=0;request_read_q<=0;request_write_q<=0;
 request_cancel_q<=0;last_enqueue_q<=0;last_enqueue_slot_q<=0;
 request_data_q[0]<=0;request_data_q[1]<=0;
end else if(queue_flush_w)begin
 request_count_q<=0;request_read_q<=0;request_write_q<=0;
 request_cancel_q<=0;last_enqueue_q<=0;
end else begin
 last_enqueue_q<=request_push_w;
 if(recent_cancel_w)request_cancel_q[last_enqueue_slot_q]<=1;
 if(request_push_w)begin
  request_data_q[request_write_q]<={mem_addr_r,mem_data_r,mem_rd_r,mem_wr_r,
    cacheable_input_w,dcache_invalidate_w,dcache_writeback_w,dcache_flush_w,
    mem_unaligned_r,load_inst_w,req_lb_w|req_sb_w,req_lh_w|req_sh_w,load_signed_inst_w};
  request_cancel_q[request_write_q]<=SUPPORT_CANCEL && opcode_cancel_i;
  last_enqueue_slot_q<=request_write_q;request_write_q<=!request_write_q;
 end
 if(request_pop_w)request_read_q<=!request_read_q;
 case({request_push_w,request_pop_w})
  2'b10:request_count_q<=request_count_q+1'b1;
  2'b01:request_count_q<=request_count_q-1'b1;
  default:;
 endcase
end
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 external_pending_q<=0;mem_unaligned_e2_q<=0;credit_count_q<=0;fault_block_q<=0;
end else begin
 mem_unaligned_e2_q<=request_dispatch_w && mem_unaligned_q;
 if(mem_ack_i)external_pending_q<=0;
 if(request_dispatch_w && !mem_unaligned_q)external_pending_q<=1;
 if(fault_consume_w)fault_block_q<=0;
 if(fault_arrive_w)fault_block_q<=1;
 case({request_dispatch_w,completion_consume_w})
  2'b10:credit_count_q<=credit_count_q+1'b1;
  2'b01:credit_count_q<=credit_count_q-1'b1;
  default:;
 endcase
end
always @(posedge clk_i or posedge rst_i)
if(rst_i)begin
 completion_count_q<=0;completion_read_q<=0;completion_write_q<=0;
 completion_data_q[0]<=0;completion_data_q[1]<=0;
end else begin
 if(completion_arrive_w)begin
  completion_data_q[completion_write_q] <= {wb_result_r, completion_exception_w};
  completion_write_q<=!completion_write_q;
 end
 if(completion_consume_w)completion_read_q<=!completion_read_q;
 case({completion_arrive_w,completion_consume_w})
  2'b10:completion_count_q<=completion_count_q+1'b1;
  2'b01:completion_count_q<=completion_count_q-1'b1;
  default:;
 endcase
end
wire resp_load_w,resp_byte_w,resp_half_w,resp_signed_w;
wire [31:0] resp_addr_w;
biriscv_lsu_fifo #(.WIDTH(36),.DEPTH(2),.ADDR_W(1)) u_lsu_request (
 .clk_i(clk_i),.rst_i(rst_i),.push_i(request_dispatch_w),
 .data_in_i({mem_addr_q,mem_ls_q,mem_xh_q,mem_xb_q,mem_load_q}),.accept_o(),
 .valid_o(),.data_out_o({resp_addr_w,resp_signed_w,resp_half_w,resp_byte_w,resp_load_w}),
 .pop_i(completion_arrive_w));
// synthesis translate_off
always @(posedge clk_i)if(!rst_i)begin
 if(completion_arrive_w && completion_count_q==2 && !completion_consume_w)$fatal(1,"COMPLETION_OVERFLOW");
 if(request_count_q>2 || completion_count_q>2 || credit_count_q>2)$fatal(1,"QUEUE_COUNT");
 if(completion_consume_w && credit_count_q==0)$fatal(1,"COMPLETION_WITHOUT_OWNER");
end
// synthesis translate_on
reg [1:0]  addr_lsb_r;
reg        load_byte_r;
reg        load_half_r;
reg        load_signed_r;


always @ *
begin
    wb_result_r   = 32'b0;

    // Tag associated with load
    addr_lsb_r    = resp_addr_w[1:0];
    load_byte_r   = resp_byte_w;
    load_half_r   = resp_half_w;
    load_signed_r = resp_signed_w;

    // Access fault - pass badaddr on writeback result bus
    if ((mem_ack_i && mem_error_i) || mem_unaligned_e2_q)
        wb_result_r = resp_addr_w;
    // Handle responses
    else if (mem_ack_i && resp_load_w)
    begin
        if (load_byte_r)
        begin
            case (addr_lsb_r[1:0])
            2'h3: wb_result_r = {24'b0, mem_data_rd_i[31:24]};
            2'h2: wb_result_r = {24'b0, mem_data_rd_i[23:16]};
            2'h1: wb_result_r = {24'b0, mem_data_rd_i[15:8]};
            2'h0: wb_result_r = {24'b0, mem_data_rd_i[7:0]};
            endcase

            if (load_signed_r && wb_result_r[7])
                wb_result_r = {24'hFFFFFF, wb_result_r[7:0]};
        end
        else if (load_half_r)
        begin
            if (addr_lsb_r[1])
                wb_result_r = {16'b0, mem_data_rd_i[31:16]};
            else
                wb_result_r = {16'b0, mem_data_rd_i[15:0]};

            if (load_signed_r && wb_result_r[15])
                wb_result_r = {16'hFFFF, wb_result_r[15:0]};
        end
        else
            wb_result_r = mem_data_rd_i;
    end
end

wire fault_load_align_w     = mem_unaligned_e2_q & resp_load_w;
wire fault_store_align_w    = mem_unaligned_e2_q & ~resp_load_w;
wire fault_load_bus_w       = mem_error_i &&  resp_load_w;
wire fault_store_bus_w      = mem_error_i && ~resp_load_w;
wire fault_load_page_w      = mem_error_i && mem_load_fault_i;
wire fault_store_page_w     = mem_error_i && mem_store_fault_i;


assign completion_exception_w        = fault_load_align_w  ? `EXCEPTION_MISALIGNED_LOAD:
                                       fault_store_align_w ? `EXCEPTION_MISALIGNED_STORE:
                                       fault_load_page_w   ? `EXCEPTION_PAGE_FAULT_LOAD:
                                       fault_store_page_w  ? `EXCEPTION_PAGE_FAULT_STORE:
                                       fault_load_bus_w    ? `EXCEPTION_FAULT_LOAD:
                                       fault_store_bus_w   ? `EXCEPTION_FAULT_STORE:
                                       `EXCEPTION_W'b0;


assign writeback_valid_o=completion_valid_q;
assign writeback_value_o=completion_value_q;
assign writeback_exception_o=completion_exception_q;
endmodule
module biriscv_lsu_fifo
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
    parameter WIDTH   = 8,
    parameter DEPTH   = 4,
    parameter ADDR_W  = 2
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

integer i;

//-----------------------------------------------------------------
// Sequential
//-----------------------------------------------------------------
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    count_q   <= {(COUNT_W) {1'b0}};
    rd_ptr_q  <= {(ADDR_W) {1'b0}};
    wr_ptr_q  <= {(ADDR_W) {1'b0}};

    for (i=0;i<DEPTH;i=i+1)
    begin
        ram_q[i] <= {(WIDTH) {1'b0}};
    end
end
else
begin
    // Push
    if (push_i & accept_o)
    begin
        ram_q[wr_ptr_q] <= data_in_i;
        wr_ptr_q        <= wr_ptr_q + 1;
    end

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
/* verilator lint_off WIDTH */
assign valid_o       = (count_q != 0);
assign accept_o      = (count_q != DEPTH);
/* verilator lint_on WIDTH */

assign data_out_o    = ram_q[rd_ptr_q];



endmodule
