// ALU decode derived from biRISC-V V0.8.1 (Apache-2.0); see BIRISCV_LICENSE.
module biriscv_alu_predecode(input [31:0] opcode_i,output [8:0] control_o);
`include "biriscv_defs.v"
reg [3:0] function_r;reg [1:0] source_a_r;reg [2:0] source_b_r;
assign control_o={source_b_r,source_a_r,function_r};
always @* begin
 function_r=`ALU_NONE;
 (* parallel_case *) case(1'b1)
  ((opcode_i & `INST_ADD_MASK) == `INST_ADD) ||
   ((opcode_i & `INST_ADDI_MASK) == `INST_ADDI) ||
   ((opcode_i & `INST_AUIPC_MASK) == `INST_AUIPC) ||
   (((opcode_i & `INST_JAL_MASK) == `INST_JAL) || ((opcode_i & `INST_JALR_MASK) == `INST_JALR)): function_r=`ALU_ADD;
  ((opcode_i & `INST_AND_MASK) == `INST_AND) ||
   ((opcode_i & `INST_ANDI_MASK) == `INST_ANDI): function_r=`ALU_AND;
  ((opcode_i & `INST_OR_MASK) == `INST_OR) ||
   ((opcode_i & `INST_ORI_MASK) == `INST_ORI): function_r=`ALU_OR;
  ((opcode_i & `INST_SLL_MASK) == `INST_SLL) ||
   ((opcode_i & `INST_SLLI_MASK) == `INST_SLLI): function_r=`ALU_SHIFTL;
  ((opcode_i & `INST_SRA_MASK) == `INST_SRA) ||
   ((opcode_i & `INST_SRAI_MASK) == `INST_SRAI): function_r=`ALU_SHIFTR_ARITH;
  ((opcode_i & `INST_SRL_MASK) == `INST_SRL) ||
   ((opcode_i & `INST_SRLI_MASK) == `INST_SRLI): function_r=`ALU_SHIFTR;
  ((opcode_i & `INST_SUB_MASK) == `INST_SUB): function_r=`ALU_SUB;
  ((opcode_i & `INST_XOR_MASK) == `INST_XOR) ||
   ((opcode_i & `INST_XORI_MASK) == `INST_XORI): function_r=`ALU_XOR;
  ((opcode_i & `INST_SLT_MASK) == `INST_SLT) ||
   ((opcode_i & `INST_SLTI_MASK) == `INST_SLTI): function_r=`ALU_LESS_THAN_SIGNED;
  ((opcode_i & `INST_SLTU_MASK) == `INST_SLTU) ||
   ((opcode_i & `INST_SLTIU_MASK) == `INST_SLTIU): function_r=`ALU_LESS_THAN;
  default: ;
 endcase
end
always @* begin
 source_a_r=2'd0;
 (* parallel_case *) case(1'b1)
  ((opcode_i & `INST_ADD_MASK) == `INST_ADD) ||
   ((opcode_i & `INST_AND_MASK) == `INST_AND) ||
   ((opcode_i & `INST_OR_MASK) == `INST_OR) ||
   ((opcode_i & `INST_SLL_MASK) == `INST_SLL) ||
   ((opcode_i & `INST_SRA_MASK) == `INST_SRA) ||
   ((opcode_i & `INST_SRL_MASK) == `INST_SRL) ||
   ((opcode_i & `INST_SUB_MASK) == `INST_SUB) ||
   ((opcode_i & `INST_XOR_MASK) == `INST_XOR) ||
   ((opcode_i & `INST_SLT_MASK) == `INST_SLT) ||
   ((opcode_i & `INST_SLTU_MASK) == `INST_SLTU) ||
   ((opcode_i & `INST_ADDI_MASK) == `INST_ADDI) ||
   ((opcode_i & `INST_ANDI_MASK) == `INST_ANDI) ||
   ((opcode_i & `INST_SLTI_MASK) == `INST_SLTI) ||
   ((opcode_i & `INST_SLTIU_MASK) == `INST_SLTIU) ||
   ((opcode_i & `INST_ORI_MASK) == `INST_ORI) ||
   ((opcode_i & `INST_XORI_MASK) == `INST_XORI) ||
   ((opcode_i & `INST_SLLI_MASK) == `INST_SLLI) ||
   ((opcode_i & `INST_SRLI_MASK) == `INST_SRLI) ||
   ((opcode_i & `INST_SRAI_MASK) == `INST_SRAI): source_a_r=2'd1;
  ((opcode_i & `INST_LUI_MASK) == `INST_LUI): source_a_r=2'd2;
  ((opcode_i & `INST_AUIPC_MASK) == `INST_AUIPC) ||
   (((opcode_i & `INST_JAL_MASK) == `INST_JAL) || ((opcode_i & `INST_JALR_MASK) == `INST_JALR)): source_a_r=2'd3;
  default: ;
 endcase
end
always @* begin
 source_b_r=3'd0;
 (* parallel_case *) case(1'b1)
  ((opcode_i & `INST_ADD_MASK) == `INST_ADD) ||
   ((opcode_i & `INST_AND_MASK) == `INST_AND) ||
   ((opcode_i & `INST_OR_MASK) == `INST_OR) ||
   ((opcode_i & `INST_SLL_MASK) == `INST_SLL) ||
   ((opcode_i & `INST_SRA_MASK) == `INST_SRA) ||
   ((opcode_i & `INST_SRL_MASK) == `INST_SRL) ||
   ((opcode_i & `INST_SUB_MASK) == `INST_SUB) ||
   ((opcode_i & `INST_XOR_MASK) == `INST_XOR) ||
   ((opcode_i & `INST_SLT_MASK) == `INST_SLT) ||
   ((opcode_i & `INST_SLTU_MASK) == `INST_SLTU): source_b_r=3'd1;
  ((opcode_i & `INST_ADDI_MASK) == `INST_ADDI) ||
   ((opcode_i & `INST_ANDI_MASK) == `INST_ANDI) ||
   ((opcode_i & `INST_SLTI_MASK) == `INST_SLTI) ||
   ((opcode_i & `INST_SLTIU_MASK) == `INST_SLTIU) ||
   ((opcode_i & `INST_ORI_MASK) == `INST_ORI) ||
   ((opcode_i & `INST_XORI_MASK) == `INST_XORI): source_b_r=3'd2;
  ((opcode_i & `INST_SLLI_MASK) == `INST_SLLI) ||
   ((opcode_i & `INST_SRLI_MASK) == `INST_SRLI) ||
   ((opcode_i & `INST_SRAI_MASK) == `INST_SRAI): source_b_r=3'd3;
  ((opcode_i & `INST_AUIPC_MASK) == `INST_AUIPC): source_b_r=3'd5;
  (((opcode_i & `INST_JAL_MASK) == `INST_JAL) || ((opcode_i & `INST_JALR_MASK) == `INST_JALR)): source_b_r=3'd4;
  default: ;
 endcase
end
endmodule
