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

// CSR 执行单元：解码 CSR/系统指令，在 E1 产生读结果、待提交写值和异常编码。
// 真正的 CSR 更新由写回阶段提交到 u_csrfile，避免被冲刷的指令提前改变机器状态。
// 本模块还把复位入口、trap/xRET 和 FENCE 引起的重定向汇总为 CSR 分支请求。
// 当前 cpu_subsystem 使用核心默认的机器模式配置；SUPPORT_SUPER 分支是可选实现。
module riscv_csr
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
    // MISA 中的 M 扩展声明与核心乘除法配置一致；并非在这里执行乘除法。
    // SUPPORT_SUPER 选择特权访问检查及监督者 CSR；当前应用封装未启用它。
     parameter SUPPORT_MULDIV   = 1
    ,parameter SUPPORT_SUPER    = 1
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
    // Inputs
    // opcode_* 来自发射阶段；csr_writeback_* 来自有序提交阶段。
    // intr_i/timer_intr_i 是机器中断源，reset_vector_i 是复位释放后的首条指令地址。
    // rst_i 为高有效异步复位，外部封装负责同步释放。
     input           clk_i
    ,input           rst_i
    ,input           intr_i
    ,input           timer_intr_i
    ,input           opcode_valid_i
    ,input  [ 31:0]  opcode_opcode_i
    ,input  [ 31:0]  opcode_pc_i
    ,input           opcode_invalid_i
    ,input  [  4:0]  opcode_rd_idx_i
    ,input  [  4:0]  opcode_ra_idx_i
    ,input  [  4:0]  opcode_rb_idx_i
    ,input  [ 31:0]  opcode_ra_operand_i
    ,input  [ 31:0]  opcode_rb_operand_i
    ,input           csr_writeback_write_i
    ,input  [ 11:0]  csr_writeback_waddr_i
    ,input  [ 31:0]  csr_writeback_wdata_i
    ,input  [  5:0]  csr_writeback_exception_i
    ,input  [ 31:0]  csr_writeback_exception_pc_i
    ,input  [ 31:0]  csr_writeback_exception_addr_i
    ,input           instruction_retired_i
    ,input  [ 31:0]  cpu_id_i
    ,input  [ 31:0]  reset_vector_i
    ,input           interrupt_inhibit_i

    // Outputs
    // csr_result_e1_* 向流水线返回结果/异常；branch_csr_* 要求取指重新定位。
    // ifence_o 用于指令侧失效；mmu_* 仅为可选地址转换提供控制信息。
    ,output [ 31:0]  csr_result_e1_value_o
    ,output          csr_result_e1_write_o
    ,output          csr_write_e1_o
    ,output [ 31:0]  csr_result_e1_wdata_o
    ,output [  5:0]  csr_result_e1_exception_o
    ,output          csr_result_e1_exception_nonzero_o
    ,output          branch_csr_request_o
    ,output [ 31:0]  branch_csr_pc_o
    ,output [  1:0]  branch_csr_priv_o
    ,output          take_interrupt_o
    ,output          ifence_o
    ,output [  1:0]  mmu_priv_d_o
    ,output          mmu_sum_o
    ,output          mmu_mxr_o
    ,output          mmu_flush_o
    ,output [ 31:0]  mmu_satp_o
);



//-----------------------------------------------------------------
// Includes
//-----------------------------------------------------------------
`include "riscv_defs.v"

//-----------------------------------------------------------------
// Registers / Wires
//-----------------------------------------------------------------
wire ecall_w             = opcode_valid_i && ((opcode_opcode_i & `INST_ECALL_MASK)      == `INST_ECALL);
wire ebreak_w            = opcode_valid_i && ((opcode_opcode_i & `INST_EBREAK_MASK)     == `INST_EBREAK);
wire eret_w              = opcode_valid_i && ((opcode_opcode_i & `INST_ERET_MASK)       == `INST_ERET);
wire [1:0] eret_priv_w   = opcode_opcode_i[29:28];
// The CSR instruction masks are 32'h707f: only funct3 and the base opcode
// participate in classification.  Decode those fields directly so CSR
// address bits [31:20] do not fan out through six full-width comparators.
wire csr_opcode_w        = (opcode_opcode_i[6:0] == 7'b1110011);
wire [2:0] csr_funct3_w  = opcode_opcode_i[14:12];
wire csrrw_w             = opcode_valid_i && csr_opcode_w && (csr_funct3_w == 3'b001);
wire csrrs_w             = opcode_valid_i && csr_opcode_w && (csr_funct3_w == 3'b010);
wire csrrc_w             = opcode_valid_i && csr_opcode_w && (csr_funct3_w == 3'b011);
wire csrrwi_w            = opcode_valid_i && csr_opcode_w && (csr_funct3_w == 3'b101);
wire csrrsi_w            = opcode_valid_i && csr_opcode_w && (csr_funct3_w == 3'b110);
wire csrrci_w            = opcode_valid_i && csr_opcode_w && (csr_funct3_w == 3'b111);
wire wfi_w               = opcode_valid_i && ((opcode_opcode_i & `INST_WFI_MASK)        == `INST_WFI);
wire fence_w             = opcode_valid_i && ((opcode_opcode_i & `INST_FENCE_MASK)      == `INST_FENCE);
wire sfence_w            = opcode_valid_i && ((opcode_opcode_i & `INST_SFENCE_MASK)     == `INST_SFENCE);
wire ifence_w            = opcode_valid_i && ((opcode_opcode_i & `INST_IFENCE_MASK)     == `INST_IFENCE);

// These private predicates select only the pending CSR write data.
// They exclude late opcode_valid: the existing procedural capture condition
// still admits data only for valid1 and clears the complete record otherwise.
// All original gated classification/fault/read/flush side effects stay intact.
wire csr_data_csrrw_w = csr_opcode_w && (csr_funct3_w == 3'b001);
wire csr_data_csrrs_w = csr_opcode_w && (csr_funct3_w == 3'b010);
wire csr_data_csrrc_w = csr_opcode_w && (csr_funct3_w == 3'b011);
wire csr_data_csrrwi_w = csr_opcode_w && (csr_funct3_w == 3'b101);
wire csr_data_csrrsi_w = csr_opcode_w && (csr_funct3_w == 3'b110);
wire csr_data_csrrci_w = csr_opcode_w && (csr_funct3_w == 3'b111);
wire csr_data_set_w /* synthesis syn_keep=1 */ =
    csr_data_csrrw_w | csr_data_csrrs_w | csr_data_csrrwi_w | csr_data_csrrsi_w;
wire csr_data_clr_w /* synthesis syn_keep=1 */ =
    csr_data_csrrw_w | csr_data_csrrc_w | csr_data_csrrwi_w | csr_data_csrrci_w;
wire csr_data_imm_w /* synthesis syn_keep=1 */ =
    csr_data_csrrwi_w | csr_data_csrrsi_w | csr_data_csrrci_w;
wire [31:0] csr_data_operand_w = csr_data_imm_w ?
    {27'b0, opcode_ra_idx_i} : opcode_ra_operand_i;

//-----------------------------------------------------------------
// CSR handling
//-----------------------------------------------------------------
// CSR 地址的 [9:8] 表示所需最低特权级，[11:10]=11 表示只读。
// CSRRS/CSRRC 的 rs1=x0 只读不写；CSRRW 即使 rs1=x0 也必须写入零。
// 立即数形式取 rs1 字段本身的 5 位 zimm，寄存器形式取其操作数。
wire [1:0]  current_priv_w;
reg [1:0]   csr_priv_r;
reg         csr_readonly_r;
reg         csr_write_r;
reg         set_r;
reg         clr_r;
reg         csr_fault_r;

reg [31:0]  data_r;

always @ *
begin
    set_r           = csrrw_w | csrrs_w | csrrwi_w | csrrsi_w;
    clr_r           = csrrw_w | csrrc_w | csrrwi_w | csrrci_w;

    csr_priv_r      = opcode_opcode_i[29:28];
    csr_readonly_r  = (opcode_opcode_i[31:30] == 2'd3);
    csr_write_r     = (opcode_ra_idx_i != 5'b0) | csrrw_w | csrrwi_w;

    data_r          = (csrrwi_w | 
                       csrrsi_w | 
                       csrrci_w) ?
                            {27'b0, opcode_ra_idx_i} : opcode_ra_operand_i;

    // Detect access fault on CSR access
    csr_fault_r     = SUPPORT_SUPER ? (opcode_valid_i && (set_r | clr_r) && ((csr_write_r && csr_readonly_r) || (current_priv_w < csr_priv_r))) : 1'b0;
end

// SATP 的写操作需使旧地址转换失效并冲刷流水线；单纯读取不触发刷新。
wire satp_update_w = (opcode_valid_i && (set_r || clr_r) && csr_write_r && (opcode_opcode_i[31:20] == `CSR_SATP));

//-----------------------------------------------------------------
// CSR register file
//-----------------------------------------------------------------
wire timer_irq_w = timer_intr_i;

wire [31:0] misa_w = SUPPORT_MULDIV ? (`MISA_RV32 | `MISA_RVI | `MISA_RVM): (`MISA_RV32 | `MISA_RVI);

wire [31:0] csr_rdata_w;

wire        csr_branch_w;
wire [31:0] csr_target_w;

wire [31:0] interrupt_w;
wire [31:0] status_reg_w;
wire [31:0] satp_reg_w;

// 寄存器文件保存机器状态和 trap 上下文。读地址使用当前发射的 CSR 指令，
// 写地址只有写回有效时才传入，其他周期使用地址零作为不写的占位值。
// 内部 mtimecmp 为本核的非标准单次比较机制，外部 timer_intr_i 仍可独立使用。
riscv_csr_regfile
#( .SUPPORT_MTIMECMP(1)
  ,.SUPPORT_SUPER(SUPPORT_SUPER) )
u_csrfile
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)

    ,.ext_intr_i(intr_i)
    ,.timer_intr_i(timer_irq_w)
    ,.cpu_id_i(cpu_id_i)
    ,.misa_i(misa_w)

    // Issue
    ,.csr_ren_i(opcode_valid_i)
    ,.csr_raddr_i(opcode_opcode_i[31:20])
    ,.csr_rdata_o(csr_rdata_w)

    // Exception (WB)
    ,.exception_i(csr_writeback_exception_i)
    ,.exception_pc_i(csr_writeback_exception_pc_i)
    ,.exception_addr_i(csr_writeback_exception_addr_i)
    ,.instruction_retired_i(instruction_retired_i)

    // CSR register writes (WB)
    ,.csr_waddr_i(csr_writeback_write_i ? csr_writeback_waddr_i : 12'b0)
    ,.csr_wdata_i(csr_writeback_wdata_i)

    // CSR branches
    ,.csr_branch_o(csr_branch_w)
    ,.csr_target_o(csr_target_w)

    // Various CSR registers
    ,.priv_o(current_priv_w)
    ,.status_o(status_reg_w)
    ,.satp_o(satp_reg_w)

    // Masked interrupt output
    ,.interrupt_o(interrupt_w)
);

//-----------------------------------------------------------------
// CSR Read Result (E1) / Early exceptions
//-----------------------------------------------------------------
// E1 锁存“旧 CSR 值”和“修改后的写值”：前者写入通用寄存器 rd，后者稍后提交 CSR。
// 非法指令时结果总线携带原始指令编码，供后续 trap 写入 xtval；不作为正常运算结果。
// ECALL/xRET/FENCE 通过内部异常编码让流水线统一完成提交和重定向。
reg                     rd_valid_e1_q;
reg                     csr_write_e1_q;
reg [ 31:0]             rd_result_e1_q;
reg [ 31:0]             csr_wdata_e1_q /* synthesis syn_useenables = 0 */;
reg [`EXCEPTION_W-1:0]  exception_e1_q;

// Inappropriate xRET for the current exec priv level
wire                    eret_fault_w = eret_w && (current_priv_w < eret_priv_w);

// Private E1 candidates exclude late opcode_valid; capture still qualifies
// the complete record at the original edge. No side-effect controls change.
wire candidate_eret_fault_w = ((opcode_opcode_i & `INST_ERET_MASK) == `INST_ERET) &&
                              (current_priv_w < eret_priv_w);
wire candidate_write_w = (opcode_ra_idx_i != 5'b0) || csr_data_csrrw_w || csr_data_csrrwi_w;
wire candidate_fault_w = SUPPORT_SUPER ? ((csr_data_set_w || csr_data_clr_w) &&
    ((candidate_write_w && csr_readonly_r) || (current_priv_w < csr_priv_r))) : 1'b0;
wire candidate_fence_w = (((csr_data_set_w || csr_data_clr_w) && candidate_write_w &&
    (opcode_opcode_i[31:20] == `CSR_SATP)) ||
    ((opcode_opcode_i & `INST_IFENCE_MASK) == `INST_IFENCE) ||
    ((opcode_opcode_i & `INST_SFENCE_MASK) == `INST_SFENCE));
(* syn_keep=1 *) reg [`EXCEPTION_W-1:0] exception_candidate_r;
always @* begin
    exception_candidate_r = `EXCEPTION_W'b0;
    if ((opcode_opcode_i & `INST_ECALL_MASK) == `INST_ECALL)
        exception_candidate_r = `EXCEPTION_ECALL + {4'b0,current_priv_w};
    else if (candidate_eret_fault_w)
        exception_candidate_r = `EXCEPTION_ILLEGAL_INSTRUCTION;
    else if ((opcode_opcode_i & `INST_ERET_MASK) == `INST_ERET)
        exception_candidate_r = `EXCEPTION_ERET_U + {4'b0,eret_priv_w};
    else if ((opcode_opcode_i & `INST_EBREAK_MASK) == `INST_EBREAK)
        exception_candidate_r = `EXCEPTION_BREAKPOINT;
    else if (opcode_invalid_i || candidate_fault_w)
        exception_candidate_r = `EXCEPTION_ILLEGAL_INSTRUCTION;
    else if (candidate_fence_w)
        exception_candidate_r = `EXCEPTION_FENCE;
end
(* syn_keep=1 *) reg [31:0] csr_data_candidate_r;
always @* begin
    csr_data_candidate_r = 32'b0;
    if (csr_data_set_w && csr_data_clr_w) csr_data_candidate_r = csr_data_operand_w;
    else if (csr_data_set_w) csr_data_candidate_r = csr_rdata_w | csr_data_operand_w;
    else if (csr_data_clr_w) csr_data_candidate_r = csr_rdata_w & ~csr_data_operand_w;
end

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    rd_valid_e1_q   <= 1'b0;
    csr_write_e1_q  <= 1'b0;
    rd_result_e1_q  <= 32'b0;
    csr_wdata_e1_q  <= 32'b0;
    exception_e1_q  <= `EXCEPTION_W'b0;
end
else if (opcode_valid_i)
begin
    rd_valid_e1_q   <= (set_r || clr_r) && ~csr_fault_r;
    csr_write_e1_q  <= (set_r || clr_r) && csr_write_r && ~csr_fault_r;

    // Invalid instruction / CSR access fault?
    // Record opcode for writing to csr_xtval later.
    if (opcode_invalid_i || csr_fault_r || eret_fault_w)
        rd_result_e1_q  <= opcode_opcode_i;
    else    
        rd_result_e1_q  <= csr_rdata_w;

    exception_e1_q <= exception_candidate_r;
    if (csr_data_set_w || csr_data_clr_w)
        csr_wdata_e1_q <= csr_data_candidate_r;

end
else
begin
    rd_valid_e1_q   <= 1'b0;
    csr_write_e1_q  <= 1'b0;
    rd_result_e1_q  <= 32'b0;
    csr_wdata_e1_q  <= 32'b0;
    exception_e1_q  <= `EXCEPTION_W'b0;
end

// Same CSR E1 edge and reset/valid priority as the complete exception word.
// Dedicated scalar endpoint for commit blocking; no cycle or fault change.
(* syn_preserve=1, syn_keep=1 *) reg exception_nonzero_e1_q;
always @(posedge clk_i or posedge rst_i)
if (rst_i) exception_nonzero_e1_q <= 1'b0;
else if (opcode_valid_i)
begin
    exception_nonzero_e1_q <= |exception_candidate_r;

end
else exception_nonzero_e1_q <= 1'b0;
assign csr_result_e1_exception_nonzero_o = exception_nonzero_e1_q;

assign csr_result_e1_value_o     = rd_result_e1_q;
assign csr_result_e1_write_o     = rd_valid_e1_q;
assign csr_write_e1_o            = csr_write_e1_q;
assign csr_result_e1_wdata_o     = csr_wdata_e1_q;
assign csr_result_e1_exception_o = exception_e1_q;

//-----------------------------------------------------------------
// Interrupt launch enable
//-----------------------------------------------------------------
// irq_pending 经 mie 和 mstatus 全局使能屏蔽后才可被接受。
// interrupt_inhibit_i 由流水线产生，在不能安全形成精确中断的周期延迟中断发射；
// take_interrupt_o 只是向流水线提出接收请求，trap 状态仍由写回提交更新。
reg take_interrupt_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    take_interrupt_q    <= 1'b0;
else
    take_interrupt_q    <= (|interrupt_w) & ~interrupt_inhibit_i;

assign take_interrupt_o = take_interrupt_q;

//-----------------------------------------------------------------
// TLB flush
//-----------------------------------------------------------------
// SATP 写或 SFENCE 产生一拍 TLB 刷新。当前 MMU 关闭时此信号不改变直通访存。
reg tlb_flush_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    tlb_flush_q <= 1'b0;
else
    tlb_flush_q <= satp_update_w || sfence_w;

//-----------------------------------------------------------------
// ifence
//-----------------------------------------------------------------
// FENCE.I 向取指路径发出一拍失效请求，使后续取指重新观察指令存储内容。
// 普通数据 FENCE 与 FENCE.I 不同，这里仅对 ifence_w 产生指令侧请求。
reg ifence_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
    ifence_q    <= 1'b0;
else
    ifence_q    <= ifence_w;

assign ifence_o = ifence_q;

//-----------------------------------------------------------------
// Execute - Branch operations
//-----------------------------------------------------------------
// 复位时只记录 reset_q，不立即向取指发送请求；释放复位后的首个时钟沿
// 采样 reset_vector_i，并优先产生一次启动重定向。因此启动地址应在该沿前稳定。
// 之后的 trap/xRET/FENCE 目标由 CSR 寄存器文件给出，再寄存一拍输出。
reg        branch_q;
reg [31:0] branch_target_q;
reg        reset_q;

always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    branch_target_q <= 32'b0;
    branch_q        <= 1'b0;
    reset_q         <= 1'b1;
end
else if (reset_q)
begin
    branch_target_q <= reset_vector_i;
    branch_q        <= 1'b1;
    reset_q         <= 1'b0;
end
else
begin
    branch_q        <= csr_branch_w;
    branch_target_q <= csr_target_w;
end

assign branch_csr_request_o = branch_q;
assign branch_csr_pc_o      = branch_target_q;
assign branch_csr_priv_o    = satp_reg_w[`SATP_MODE_R] ? current_priv_w : `PRIV_MACHINE;

//-----------------------------------------------------------------
// MMU
//-----------------------------------------------------------------
// 数据访存可在 MPRV 置位时采用 MPP 指定的有效特权级；SUM/MXR 控制可选 MMU 权限。
// 指令分支输出在 SATP bare 模式下采用机器特权以绕过地址转换。
// 当前 SUPPORT_SUPER=0 时 SATP 固定零，核心使用物理地址，不能据此声称支持虚拟内存。
assign mmu_priv_d_o     = status_reg_w[`SR_MPRV_R] ? status_reg_w[`SR_MPP_R] : current_priv_w;
assign mmu_satp_o       = satp_reg_w;
assign mmu_flush_o      = tlb_flush_q;
assign mmu_sum_o        = status_reg_w[`SR_SUM_R];
assign mmu_mxr_o        = status_reg_w[`SR_MXR_R];

endmodule
