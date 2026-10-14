`timescale 1ns/1ps
module tb_branch_predictor_equivalence;
reg clk_i=0,rst_i=1; always #2.5 clk_i=~clk_i;
reg fetch_valid_i=0;
reg fetch_accept_i=0;
reg [31:0] fetch_pc_i=0;
reg [31:0] fetch_instr_i=0;
reg fetch_fault_i=0;
reg flush_i=0;
reg redirect_flush_i=0;
reg [1:0] fetch_priv_i=0;
reg resolve_valid_i=0;
reg resolve_taken_i=0;
reg [31:0] resolve_source_i=0;
reg [31:0] resolve_pc_i=0;
reg [31:0] resolve_target_i=0;
reg [31:0] resolve_sequential_i=0;
reg resolve_select_i=0;
reg branch_d_valid_i=0;
reg [31:0] branch_d_source_i=0;
reg [31:0] branch_d_pc_i=0;
wire dut_predict_valid_o;
wire dut_predict_taken_o;
wire dut_predict_taken_candidate_o;
wire [31:0] dut_predict_target_o;
wire dut_suppress_redirect_o;
wire dut_recover_valid_o;
wire [31:0] dut_recover_pc_o;
wire [1:0] dut_recover_priv_o;
wire dut_predictor_event_o;
wire dut_predictor_taken_event_o;
wire dut_predictor_correct_o;
wire dut_predictor_mispredict_o;
wire dut_predictor_recover_o;
riscv_branch_predictor #(.ENABLE(1),.ENTRIES(64),.INDEX_BITS(6),.ENABLE_REDIRECT(1),.BTB_TARGET_ONLY(1),.ENABLE_CACHED_BTB_METADATA(1),.PARALLEL_RESOLVE_COMPARE(1)) dut(.clk_i(clk_i),.rst_i(rst_i),.fetch_valid_i(fetch_valid_i),.fetch_accept_i(fetch_accept_i),.fetch_pc_i(fetch_pc_i),.fetch_instr_i(fetch_instr_i),.fetch_fault_i(fetch_fault_i),.flush_i(flush_i),.redirect_flush_i(redirect_flush_i),.fetch_priv_i(fetch_priv_i),.resolve_valid_i(resolve_valid_i),.resolve_taken_i(resolve_taken_i),.resolve_source_i(resolve_source_i),.resolve_pc_i(resolve_pc_i),.resolve_target_i(resolve_target_i),.resolve_sequential_i(resolve_sequential_i),.resolve_select_i(resolve_select_i),.branch_d_valid_i(branch_d_valid_i),.branch_d_source_i(branch_d_source_i),.branch_d_pc_i(branch_d_pc_i),.predict_valid_o(dut_predict_valid_o),.predict_taken_o(dut_predict_taken_o),.predict_taken_candidate_o(dut_predict_taken_candidate_o),.predict_target_o(dut_predict_target_o),.suppress_redirect_o(dut_suppress_redirect_o),.recover_valid_o(dut_recover_valid_o),.recover_pc_o(dut_recover_pc_o),.recover_priv_o(dut_recover_priv_o),.predictor_event_o(dut_predictor_event_o),.predictor_taken_event_o(dut_predictor_taken_event_o),.predictor_correct_o(dut_predictor_correct_o),.predictor_mispredict_o(dut_predictor_mispredict_o),.predictor_recover_o(dut_predictor_recover_o));
wire refdut_predict_valid_o;
wire refdut_predict_taken_o;
wire refdut_predict_taken_candidate_o;
wire [31:0] refdut_predict_target_o;
wire refdut_suppress_redirect_o;
wire refdut_recover_valid_o;
wire [31:0] refdut_recover_pc_o;
wire [1:0] refdut_recover_priv_o;
wire refdut_predictor_event_o;
wire refdut_predictor_taken_event_o;
wire refdut_predictor_correct_o;
wire refdut_predictor_mispredict_o;
wire refdut_predictor_recover_o;
riscv_branch_predictor_reference #(.ENABLE(1),.ENTRIES(64),.INDEX_BITS(6),.ENABLE_REDIRECT(1),.BTB_TARGET_ONLY(1),.ENABLE_CACHED_BTB_METADATA(1),.PARALLEL_RESOLVE_COMPARE(1)) refdut(.clk_i(clk_i),.rst_i(rst_i),.fetch_valid_i(fetch_valid_i),.fetch_accept_i(fetch_accept_i),.fetch_pc_i(fetch_pc_i),.fetch_instr_i(fetch_instr_i),.fetch_fault_i(fetch_fault_i),.flush_i(flush_i),.redirect_flush_i(redirect_flush_i),.fetch_priv_i(fetch_priv_i),.resolve_valid_i(resolve_valid_i),.resolve_taken_i(resolve_taken_i),.resolve_source_i(resolve_source_i),.resolve_pc_i(resolve_pc_i),.resolve_target_i(resolve_target_i),.resolve_sequential_i(resolve_sequential_i),.resolve_select_i(resolve_select_i),.branch_d_valid_i(branch_d_valid_i),.branch_d_source_i(branch_d_source_i),.branch_d_pc_i(branch_d_pc_i),.predict_valid_o(refdut_predict_valid_o),.predict_taken_o(refdut_predict_taken_o),.predict_taken_candidate_o(refdut_predict_taken_candidate_o),.predict_target_o(refdut_predict_target_o),.suppress_redirect_o(refdut_suppress_redirect_o),.recover_valid_o(refdut_recover_valid_o),.recover_pc_o(refdut_recover_pc_o),.recover_priv_o(refdut_recover_priv_o),.predictor_event_o(refdut_predictor_event_o),.predictor_taken_event_o(refdut_predictor_taken_event_o),.predictor_correct_o(refdut_predictor_correct_o),.predictor_mispredict_o(refdut_predictor_mispredict_o),.predictor_recover_o(refdut_predictor_recover_o));
integer matched=0,wrong=0,resets=0,nonbranches=0; reg [31:0] rng=32'h67f98abc;
function [31:0] rand32; input [31:0] v; reg [31:0] x; begin x=v^(v<<13);x=x^(x>>17);rand32=x^(x<<5);end endfunction
initial begin repeat(4)@(negedge clk_i);rst_i=0;
for(integer cycle=0;cycle<60000;cycle++)begin
@(negedge clk_i);rng=rand32(rng);
rst_i=(cycle%4096==4095);if(rst_i)resets++;
fetch_valid_i=rng[0]||rng[1];fetch_accept_i=rng[2]||rng[3];
fetch_fault_i=(rng[15:10]==0);fetch_priv_i=rng[17:16];
fetch_pc_i=rng[12]?{20'h84000,rng[11:2],2'b00}:{20'h00000,rng[11:2],2'b00};
case(rng[10:9])
  0:fetch_instr_i=32'h00000063;
  1:fetch_instr_i=32'h0040006f;
  2:fetch_instr_i=32'h00108093;
  3:fetch_instr_i=32'h00000013;
endcase
if(rng[10])nonbranches++;
flush_i=(rng[7:0]==0);redirect_flush_i=(rng[8:1]==0);
resolve_valid_i=rng[1]||rng[2];resolve_taken_i=rng[3];
resolve_source_i=rng[4]?refdut.pending_source_q:fetch_pc_i;
resolve_target_i=refdut.pending_target_q;resolve_sequential_i=refdut.pending_source_q+4;
resolve_select_i=resolve_taken_i;resolve_pc_i=resolve_taken_i?resolve_target_i:resolve_sequential_i;
branch_d_valid_i=rng[5];branch_d_source_i=resolve_source_i;branch_d_pc_i=resolve_pc_i;
if(resolve_valid_i&&refdut.pending_q)begin if(resolve_source_i==refdut.pending_source_q)matched++;else wrong++;end
#0.1;
if(dut_predict_valid_o!==refdut_predict_valid_o)$fatal(1,"predictor output predict_valid_o cycle=%0d",cycle);
if(dut_predict_taken_o!==refdut_predict_taken_o)$fatal(1,"predictor output predict_taken_o cycle=%0d",cycle);
if(dut_predict_taken_candidate_o!==refdut_predict_taken_candidate_o)$fatal(1,"predictor output predict_taken_candidate_o cycle=%0d",cycle);
if(dut_predict_target_o!==refdut_predict_target_o)$fatal(1,"predictor output predict_target_o cycle=%0d",cycle);
if(dut_suppress_redirect_o!==refdut_suppress_redirect_o)$fatal(1,"predictor output suppress_redirect_o cycle=%0d",cycle);
if(dut_recover_valid_o!==refdut_recover_valid_o)$fatal(1,"predictor output recover_valid_o cycle=%0d",cycle);
if(dut_recover_pc_o!==refdut_recover_pc_o)$fatal(1,"predictor output recover_pc_o cycle=%0d",cycle);
if(dut_recover_priv_o!==refdut_recover_priv_o)$fatal(1,"predictor output recover_priv_o cycle=%0d",cycle);
if(dut_predictor_event_o!==refdut_predictor_event_o)$fatal(1,"predictor output predictor_event_o cycle=%0d",cycle);
if(dut_predictor_taken_event_o!==refdut_predictor_taken_event_o)$fatal(1,"predictor output predictor_taken_event_o cycle=%0d",cycle);
if(dut_predictor_correct_o!==refdut_predictor_correct_o)$fatal(1,"predictor output predictor_correct_o cycle=%0d",cycle);
if(dut_predictor_mispredict_o!==refdut_predictor_mispredict_o)$fatal(1,"predictor output predictor_mispredict_o cycle=%0d",cycle);
if(dut_predictor_recover_o!==refdut_predictor_recover_o)$fatal(1,"predictor output predictor_recover_o cycle=%0d",cycle);
@(posedge clk_i);#0.1;
for(integer e=0;e<64;e++)begin
if(dut.btb_valid_q[e]!==refdut.btb_valid_q[e])$fatal(1,"predictor table btb_valid_q cycle=%0d entry=%0d",cycle,e);
if(dut.btb_valid_q[e] && !dut.btb_initialized_q[e])$fatal(1,"valid BTB entry must be initialized");
if(dut.btb_initialized_q[e]!==refdut.btb_initialized_q[e])$fatal(1,"predictor table btb_initialized_q cycle=%0d entry=%0d",cycle,e);
if(dut.btb_conditional_q[e]!==refdut.btb_conditional_q[e])$fatal(1,"predictor table btb_conditional_q cycle=%0d entry=%0d",cycle,e);
if(dut.bht_q[e]!==refdut.bht_q[e])$fatal(1,"predictor table bht_q cycle=%0d entry=%0d",cycle,e);
if(dut.btb_tag_q[e]!==refdut.btb_tag_q[e])$fatal(1,"predictor table btb_tag_q cycle=%0d entry=%0d",cycle,e);
if(dut.btb_target_q[e]!==refdut.btb_target_q[e])$fatal(1,"predictor table btb_target_q cycle=%0d entry=%0d",cycle,e);
end
end
if(matched<1000||wrong<1000)$fatal(1,"predictor insufficient resolve coverage");
$display("BRANCH_PREDICTOR_EQUIVALENCE_PASS cycles=60000 matched=%0d wrong_source=%0d resets=%0d nonbranches=%0d outputs_and_tables=checked",matched,wrong,resets,nonbranches);$finish;end
endmodule
