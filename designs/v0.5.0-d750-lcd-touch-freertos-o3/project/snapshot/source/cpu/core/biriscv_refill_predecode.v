// Instruction metadata computed only on refill; same masks as the CPU decoder.
module biriscv_refill_predecode(input [63:0] opcode_i,output [33:0] metadata_o);
genvar slot;
generate for(slot=0;slot<2;slot=slot+1)begin:g_slot
 wire [7:0] info;wire [8:0] alu;
 biriscv_decoder u_class(.valid_i(1'b1),.fetch_fault_i(1'b0),.enable_muldiv_i(1'b1),
 .opcode_i(opcode_i[slot*32+:32]),.invalid_o(info[7]),.exec_o(info[6]),.lsu_o(info[5]),
 .branch_o(info[4]),.mul_o(info[3]),.div_o(info[2]),.csr_o(info[1]),.rd_valid_o(info[0]));
 biriscv_alu_predecode u_alu(.opcode_i(opcode_i[slot*32+:32]),.control_o(alu));
 assign metadata_o[slot*17+:17]={alu,info};
end endgenerate
endmodule

// Cached invalid and CSR bits are qualified at the consumer, as in the decoder.
module biriscv_cached_decode #(parameter ENABLE=0)(
 input valid_i,input fetch_fault_i,input enable_muldiv_i,input [31:0] opcode_i,
 input [7:0] cached_i,output invalid_o,output exec_o,output lsu_o,output branch_o,
 output mul_o,output div_o,output csr_o,output rd_valid_o);
 generate if(ENABLE)begin:g_cached
 wire [7:0] info=fetch_fault_i ? 8'h82 : cached_i;
 assign invalid_o=valid_i && info[7];
 assign exec_o=info[6];assign lsu_o=info[5];assign branch_o=info[4];
 assign mul_o=info[3];assign div_o=info[2];assign rd_valid_o=info[0];
 assign csr_o=(info[1] && !info[7]) || invalid_o || fetch_fault_i;
 end else begin:g_legacy
 biriscv_decoder u_dec(.valid_i(valid_i),.fetch_fault_i(fetch_fault_i),.enable_muldiv_i(enable_muldiv_i),
 .opcode_i(opcode_i),.invalid_o(invalid_o),.exec_o(exec_o),.lsu_o(lsu_o),.branch_o(branch_o),
 .mul_o(mul_o),.div_o(div_o),.csr_o(csr_o),.rd_valid_o(rd_valid_o));
 end endgenerate
endmodule
