//-----------------------------------------------------------------
// Small, optional dynamic branch predictor.
//
// Track one unresolved predicted conditional branch or direct JAL at a time.
// A matched resolve confirms the prediction or redirects to the correct next
// PC. Redirect remains disabled by default.
//-----------------------------------------------------------------
// 可选小型动态分支预测器：直接映射 BTB 保存目标，2 位 BHT 记录跳转倾向。
// 最多跟踪一条待解析条件分支；ENABLE 与 ENABLE_REDIRECT 默认均为 0。
// ENABLE 开启观测/训练，ENABLE_REDIRECT 进一步允许预测实际改变取指 PC。
module riscv_branch_predictor
#(
     parameter ENABLE        = 0
    ,parameter ENTRIES       = 16
    ,parameter INDEX_BITS    = 4
    ,parameter ENABLE_REDIRECT = 0
    ,parameter BTB_TARGET_ONLY = 0
    ,parameter ENABLE_CACHED_BTB_METADATA = 0
    ,parameter PARALLEL_RESOLVE_COMPARE = 0
)
(
    // fetch_* 是前端真正接受的指令，resolve_* 是执行阶段解析结果。
    // branch_d_* 是组合 taken 跳转，用来判断是否可省略已正确预测的重复重定向。
    // predict_* 驱动下一取指 PC；recover_* 驱动失配恢复；event_* 仅用于性能观测。
     input           clk_i
    ,input           rst_i
    ,input           fetch_valid_i
    ,input           fetch_accept_i
    ,input  [31:0]   fetch_pc_i
    ,input  [31:0]   fetch_instr_i
    ,input           fetch_fault_i
    ,input           flush_i
    ,input           redirect_flush_i
    ,input  [ 1:0]   fetch_priv_i
    ,input           resolve_valid_i
    ,input           resolve_taken_i
    ,input  [31:0]   resolve_source_i
    ,input  [31:0]   resolve_pc_i
    ,input  [31:0]   resolve_target_i
    ,input  [31:0]   resolve_sequential_i
    ,input           resolve_select_i
    ,input           branch_d_valid_i
    ,input  [31:0]   branch_d_source_i
    ,input  [31:0]   branch_d_pc_i
    ,output          predict_valid_o
    ,output          predict_taken_o
    ,output          predict_taken_candidate_o
    ,output [31:0]   predict_target_o
    ,output          suppress_redirect_o
    ,output          recover_valid_o
    ,output [31:0]   recover_pc_o
    ,output [ 1:0]   recover_priv_o
    ,output          predictor_event_o
    ,output          predictor_taken_event_o
    ,output          predictor_correct_o
    ,output          predictor_mispredict_o
    ,output          predictor_recover_o
);

`include "riscv_defs.v"

// 32 位 PC 去掉字对齐的低 2 位后分为 index 与 tag；index 选择条目，tag 排除别名。
// ENTRIES/INDEX_BITS 必须保持相匹配，默认 16 项对应 4 位索引。
localparam TAG_WIDTH = 32 - INDEX_BITS - 2;

reg                    btb_valid_q  [0:ENTRIES-1];
// ADS UG990102 section8.2.18: reset-free payload storage may map to
// distributed RAM. Keep original reset-visible values through small FF
// initialized flags, not by placing a mask on all64 words before read muxing.
reg [TAG_WIDTH-1:0] btb_tag_mem [0:ENTRIES-1] /* synthesis syn_ramstyle="lut_ram" */;
reg [31:0] btb_target_mem [0:ENTRIES-1] /* synthesis syn_ramstyle="lut_ram" */;
reg btb_initialized_q [0:ENTRIES-1];
// Observable aliases retain legacy reset-zero table values for RTL oracles.
// Functional dynamic read paths below read memory first and gate one word.
wire [TAG_WIDTH-1:0] btb_tag_q [0:ENTRIES-1];
wire [31:0] btb_target_q [0:ENTRIES-1];
genvar entry;
generate for(entry=0;entry<ENTRIES;entry=entry+1)begin:gen_payload_alias
    assign btb_tag_q[entry] = btb_initialized_q[entry] ? btb_tag_mem[entry] : {TAG_WIDTH{1'b0}};
    assign btb_target_q[entry] = btb_initialized_q[entry] ? btb_target_mem[entry] : 32'b0;
end endgenerate
reg [1:0]              bht_q        [0:ENTRIES-1];
reg                    btb_conditional_q [0:ENTRIES-1];

// pending 保存已经发出预测但尚未由 execute 解析的条件分支或 JAL。
// 保存源 PC、目标、方向、类型及特权级，保证解析和恢复归属正确。
reg                    pending_q;
reg [31:0]              pending_source_q;
reg [31:0]              pending_target_q;
reg [1:0]               pending_priv_q;
reg                    pending_taken_q;
reg                    pending_conditional_q;

// The late opcode check is safe only when fetch feeds a registered decode
// stage. core/fetch explicitly enable this optimization under that guard.
wire cached_metadata_w = (BTB_TARGET_ONLY != 0) &&
                         (ENABLE_CACHED_BTB_METADATA != 0);
reg hit_event_q;
reg fetch_eligible_q;
wire stale_hit_w = cached_metadata_w && hit_event_q &&
                   !fetch_eligible_q && pending_q;


wire [INDEX_BITS-1:0] fetch_index_w = fetch_pc_i[INDEX_BITS+1:2];
// Training is qualified by resolve_match_w (full pending-source equality).
// Use its stable pending address, avoiding late execute-PC read/mux/write paths.
wire [INDEX_BITS-1:0] resolve_index_w = pending_source_q[INDEX_BITS+1:2];
wire [TAG_WIDTH-1:0] fetch_tag_w = fetch_pc_i[31:INDEX_BITS+2];
wire [TAG_WIDTH-1:0] btb_fetch_tag_w = btb_initialized_q[fetch_index_w] ?
    btb_tag_mem[fetch_index_w] : {TAG_WIDTH{1'b0}};
wire [31:0] btb_fetch_target_w = btb_initialized_q[fetch_index_w] ?
    btb_target_mem[fetch_index_w] : 32'b0;
wire [TAG_WIDTH-1:0] btb_resolve_tag_w = btb_initialized_q[resolve_index_w] ?
    btb_tag_mem[resolve_index_w] : {TAG_WIDTH{1'b0}};


wire fetch_jal_w = (fetch_instr_i & `INST_JAL_MASK) == `INST_JAL;
wire fetch_jalr_w = (fetch_instr_i & `INST_JALR_MASK) == `INST_JALR;
wire fetch_cond_w = ((fetch_instr_i & `INST_BEQ_MASK) == `INST_BEQ)   ||
                    ((fetch_instr_i & `INST_BNE_MASK) == `INST_BNE)   ||
                    ((fetch_instr_i & `INST_BLT_MASK) == `INST_BLT)   ||
                    ((fetch_instr_i & `INST_BGE_MASK) == `INST_BGE)   ||
                    ((fetch_instr_i & `INST_BLTU_MASK) == `INST_BLTU) ||
                    ((fetch_instr_i & `INST_BGEU_MASK) == `INST_BGEU);
// Conditional branches use BHT direction and BTB target (or B-immediate on a
// miss). Direct JAL uses its decoded immediate and is predicted taken.
wire fetch_eligible_w = fetch_cond_w || fetch_jal_w;
// valid implies initialized: both are set on the same taken training write;
// reset clears both, and flush/stale replay can only clear valid. Compare the
// raw tag under valid, removing the initialized-word mux from the taken path.
// Observable target/table aliases retain their reset-zero semantics.
wire btb_hit_w = btb_valid_q[fetch_index_w] &&
                  (btb_tag_mem[fetch_index_w] == fetch_tag_w);

wire fetch_predict_taken_w;
wire [31:0] fetch_predict_target_w;
generate
if (BTB_TARGET_ONLY != 0)
begin : gen_btb_target_only
    // Cold JAL and conditional branches wait for execute to resolve. Every
    // predicted taken branch must have an exact PC tag hit; no immediate
    // decode/addition drives the predicted target in this mode.
    assign fetch_predict_taken_w = btb_hit_w &&
        (cached_metadata_w ?
         (!btb_conditional_q[fetch_index_w] || bht_q[fetch_index_w][1]) :
         (fetch_jal_w || (fetch_cond_w && bht_q[fetch_index_w][1])));
    assign fetch_predict_target_w = btb_fetch_target_w;
end
else
begin : gen_legacy_static_target
wire [31:0] fetch_bimm_w = {{19{fetch_instr_i[31]}}, fetch_instr_i[31],
                             fetch_instr_i[7], fetch_instr_i[30:25],
                             fetch_instr_i[11:8], 1'b0};
wire [31:0] fetch_jimm_w = {{12{fetch_instr_i[31]}}, fetch_instr_i[19:12],
                             fetch_instr_i[20], fetch_instr_i[30:25],
                             fetch_instr_i[24:21], 1'b0};
// Calculate both immediate targets before selecting the instruction family.
// Keeping the two sums prevents resource sharing from putting the late JAL
// decode back before the carry chain. No predictor state or cycle is added.
wire [31:0] fetch_j_target_w /* synthesis syn_keep=1 */ = fetch_pc_i + fetch_jimm_w;
wire [31:0] fetch_b_target_w /* synthesis syn_keep=1 */ = fetch_pc_i + fetch_bimm_w;
wire [31:0] fetch_static_target_w = fetch_jal_w ? fetch_j_target_w : fetch_b_target_w;
    assign fetch_predict_taken_w = fetch_jal_w ||
        (fetch_cond_w && bht_q[fetch_index_w][1]);
    assign fetch_predict_target_w = fetch_jal_w ? fetch_static_target_w :
        btb_hit_w ? btb_fetch_target_w : fetch_static_target_w;
end
endgenerate
// 只有无取指错误、已被下游接受且当前没有 pending 分支时才能建立预测事件。
// 禁止多条未解析预测重叠，当前实现不包含返回地址栈或多分支推测队列。
wire fetch_admission_w = (ENABLE != 0) && fetch_valid_i && fetch_accept_i &&
                         !fetch_fault_i && !flush_i && !redirect_flush_i && !pending_q;
wire fetch_event_w = fetch_admission_w &&
                     (fetch_eligible_w || (cached_metadata_w && btb_hit_w));
wire redirect_enabled_w = (ENABLE != 0) && (ENABLE_REDIRECT != 0);

assign predict_valid_o          = fetch_event_w;
// In metadata mode the hit/taken path has no dependency on raw opcode. The
// admission+hit expression implies predict_valid_o through the hit event.
assign predict_taken_o          = redirect_enabled_w &&
    (cached_metadata_w ? fetch_admission_w : fetch_event_w) && fetch_predict_taken_w;
// Direction candidate excludes only fetch_accept. The consumer must qualify
// it with the same real slot admission; state/training/event outputs retain
// their original accepted-event gating. This avoids re-entering the late
// redirect -> Issue accept path inside the taken-data decision.
assign predict_taken_candidate_o = redirect_enabled_w &&
    (ENABLE != 0) && fetch_valid_i && !fetch_fault_i && !flush_i &&
    !redirect_flush_i && !pending_q &&
    ((cached_metadata_w || fetch_eligible_w) && fetch_predict_taken_w);
assign predict_target_o         = fetch_predict_target_w;
assign predictor_event_o        = fetch_event_w;
assign predictor_taken_event_o  =
    (cached_metadata_w ? fetch_admission_w : fetch_event_w) && fetch_predict_taken_w;

// An old ordinary/CSR redirect has priority over replay of a younger stale
// hit. Replaying the younger source in that cycle would replace its real target.
wire stale_replay_w = redirect_enabled_w && stale_hit_w && pending_taken_q &&
                      !flush_i && !redirect_flush_i;

// A direct taken redirect is redundant when the same branch was predicted
// taken and the execute target agrees with that prediction.
// 预测 taken 且源 PC/目标均与真实 taken 跳转一致时，取消重复的直接跳转。
// 方向相同但目标不同不满足抑制条件，仍保留实际执行产生的重定向。
// Full source-PC equality partition; no low-bit assumptions.
wire source_resolve_group0_w /* synthesis syn_keep=1 */ = (pending_source_q[5:0] == resolve_source_i[5:0]);
wire source_resolve_group1_w /* synthesis syn_keep=1 */ = (pending_source_q[11:6] == resolve_source_i[11:6]);
wire source_resolve_group2_w /* synthesis syn_keep=1 */ = (pending_source_q[17:12] == resolve_source_i[17:12]);
wire source_resolve_group3_w /* synthesis syn_keep=1 */ = (pending_source_q[23:18] == resolve_source_i[23:18]);
wire source_resolve_group4_w /* synthesis syn_keep=1 */ = (pending_source_q[29:24] == resolve_source_i[29:24]);
wire source_resolve_group5_w /* synthesis syn_keep=1 */ = (pending_source_q[31:30] == resolve_source_i[31:30]);
wire source_resolve_equal_w = &{source_resolve_group0_w, source_resolve_group1_w, source_resolve_group2_w, source_resolve_group3_w, source_resolve_group4_w, source_resolve_group5_w};
wire source_direct_group0_w /* synthesis syn_keep=1 */ = (pending_source_q[5:0] == branch_d_source_i[5:0]);
wire source_direct_group1_w /* synthesis syn_keep=1 */ = (pending_source_q[11:6] == branch_d_source_i[11:6]);
wire source_direct_group2_w /* synthesis syn_keep=1 */ = (pending_source_q[17:12] == branch_d_source_i[17:12]);
wire source_direct_group3_w /* synthesis syn_keep=1 */ = (pending_source_q[23:18] == branch_d_source_i[23:18]);
wire source_direct_group4_w /* synthesis syn_keep=1 */ = (pending_source_q[29:24] == branch_d_source_i[29:24]);
wire source_direct_group5_w /* synthesis syn_keep=1 */ = (pending_source_q[31:30] == branch_d_source_i[31:30]);
wire source_direct_equal_w = &{source_direct_group0_w, source_direct_group1_w, source_direct_group2_w, source_direct_group3_w, source_direct_group4_w, source_direct_group5_w};
wire branch_d_match_w = branch_d_valid_i && pending_q && pending_taken_q &&
                        source_direct_equal_w &&
                        (pending_target_q == branch_d_pc_i);

// A matching resolve supplies the actual next PC. Check both direction and
// taken target; either mismatch requires recovery and counts as a miss.
wire resolve_match_w = !flush_i && !stale_hit_w && resolve_valid_i && pending_q &&
                       source_resolve_equal_w;
wire resolve_target_equal_w;
generate
if (PARALLEL_RESOLVE_COMPARE != 0)
begin : gen_parallel_resolve_compare
    // DRAFT_HELD_PC_GROUPED_BEGIN
    // Full 32-bit ordinary equality partition; no aligned-bit assumption.
    wire target_equal_group_0_w /* synthesis syn_keep=1 */ = (pending_target_q[5:0] == resolve_target_i[5:0]);
    wire target_equal_group_1_w /* synthesis syn_keep=1 */ = (pending_target_q[11:6] == resolve_target_i[11:6]);
    wire target_equal_group_2_w /* synthesis syn_keep=1 */ = (pending_target_q[17:12] == resolve_target_i[17:12]);
    wire target_equal_group_3_w /* synthesis syn_keep=1 */ = (pending_target_q[23:18] == resolve_target_i[23:18]);
    wire target_equal_group_4_w /* synthesis syn_keep=1 */ = (pending_target_q[29:24] == resolve_target_i[29:24]);
    wire target_equal_group_5_w /* synthesis syn_keep=1 */ = (pending_target_q[31:30] == resolve_target_i[31:30]);
    wire target_grouped_equal_w = &{target_equal_group_0_w, target_equal_group_1_w, target_equal_group_2_w, target_equal_group_3_w, target_equal_group_4_w, target_equal_group_5_w};
    wire sequential_equal_group_0_w /* synthesis syn_keep=1 */ = (pending_target_q[5:0] == resolve_sequential_i[5:0]);
    wire sequential_equal_group_1_w /* synthesis syn_keep=1 */ = (pending_target_q[11:6] == resolve_sequential_i[11:6]);
    wire sequential_equal_group_2_w /* synthesis syn_keep=1 */ = (pending_target_q[17:12] == resolve_sequential_i[17:12]);
    wire sequential_equal_group_3_w /* synthesis syn_keep=1 */ = (pending_target_q[23:18] == resolve_sequential_i[23:18]);
    wire sequential_equal_group_4_w /* synthesis syn_keep=1 */ = (pending_target_q[29:24] == resolve_sequential_i[29:24]);
    wire sequential_equal_group_5_w /* synthesis syn_keep=1 */ = (pending_target_q[31:30] == resolve_sequential_i[31:30]);
    wire sequential_grouped_equal_w = &{sequential_equal_group_0_w, sequential_equal_group_1_w, sequential_equal_group_2_w, sequential_equal_group_3_w, sequential_equal_group_4_w, sequential_equal_group_5_w};
    // DRAFT_HELD_PC_GROUPED_END
    // Compare both held PCs before selecting a single equality bit.
    wire target_equal_w /* synthesis syn_keep=1 */ =
        target_grouped_equal_w;
    wire sequential_equal_w /* synthesis syn_keep=1 */ =
        sequential_grouped_equal_w;
    // Ordinary IEEE four-state expression compatibility: an X/Z selector
    // can merge two different wrong PCs into an indeterminate comparison.
    // A known common mismatching bit certifies inequality even in that case.
    // selector^selector is0 for every physical binary value, so synthesis
    // can remove this compatibility term; no simulation-only directives.
    wire common_mismatch_w = |((pending_target_q ^ resolve_target_i) &
                               (pending_target_q ^ resolve_sequential_i));
    assign resolve_target_equal_w =
        (resolve_select_i ? target_equal_w : sequential_equal_w) |
        ((resolve_select_i ^ resolve_select_i) & ~common_mismatch_w);
end
else
begin : gen_original_resolve_compare
    assign resolve_target_equal_w = (pending_target_q == resolve_pc_i);
end
endgenerate
wire resolve_target_mismatch_w = pending_taken_q && resolve_taken_i &&
                                 !resolve_target_equal_w;
wire recover_mismatch_w = redirect_enabled_w && resolve_match_w &&
                          ((pending_taken_q != resolve_taken_i) || resolve_target_mismatch_w);

assign suppress_redirect_o = redirect_enabled_w && !flush_i && !stale_hit_w &&
                             (branch_d_match_w ||
                              (resolve_match_w && pending_taken_q && resolve_taken_i &&
                               resolve_target_equal_w));

assign recover_valid_o = stale_replay_w || recover_mismatch_w;
assign recover_pc_o    = stale_replay_w ? pending_source_q : resolve_pc_i;
assign recover_priv_o  = pending_priv_q;
assign predictor_recover_o = recover_valid_o;
assign predictor_correct_o = (ENABLE != 0) && resolve_match_w &&
                             (pending_taken_q == resolve_taken_i) && !resolve_target_mismatch_w;
assign predictor_mispredict_o = stale_replay_w || ((ENABLE != 0) && resolve_match_w &&
                                ((pending_taken_q != resolve_taken_i) || resolve_target_mismatch_w));

// Only a matched pending conditional trains BHT. BTB stores taken targets;
// a not-taken fall-through is never written as a branch target.
integer i;
always @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    hit_event_q      <= 1'b0;
    fetch_eligible_q <= 1'b0;
    pending_q        <= 1'b0;
    pending_source_q <= 32'b0;
    pending_target_q <= 32'b0;
    pending_priv_q   <= `PRIV_MACHINE;
    pending_taken_q  <= 1'b0;
    pending_conditional_q <= 1'b0;
    for (i = 0; i < ENTRIES; i = i + 1)
    begin
        btb_valid_q[i]  <= 1'b0;
        btb_initialized_q[i] <= 1'b0;
        bht_q[i]        <= 2'b01;
        btb_conditional_q[i] <= 1'b0;
    end
end
else if (ENABLE != 0)
begin
    // Unconditionally clock the raw classification; only a matching single
    // hit-event pulse can act on it. It never drives the current taken path.
    fetch_eligible_q <= fetch_eligible_w;
    hit_event_q <= cached_metadata_w && fetch_event_w && btb_hit_w;

    if (resolve_match_w)
    begin
        // Legacy trains BTB only for conditional branches. Target-only mode
        // also learns direct JAL; pending entries are always eligible branches.
        if (resolve_taken_i && (pending_conditional_q || (BTB_TARGET_ONLY != 0)))
        begin
            btb_valid_q[resolve_index_w]  <= 1'b1;
            btb_initialized_q[resolve_index_w] <= 1'b1;
        end
        // Update cached type using actual fetched classification. A same-PC
        // JAL-to-conditional NT transition updates type even without a new
        // taken target, while an unrelated alias cannot rewrite another tag.
        if (cached_metadata_w &&
            (resolve_taken_i || (btb_valid_q[resolve_index_w] &&
             btb_resolve_tag_w == resolve_source_i[31:INDEX_BITS+2])))
            btb_conditional_q[resolve_index_w] <= pending_conditional_q;
        // JAL never trains direction state. Not-taken never replaces target.
        if (pending_conditional_q)
        begin
            if (resolve_taken_i && bht_q[resolve_index_w] != 2'b11)
                bht_q[resolve_index_w] <= bht_q[resolve_index_w] + 2'b01;
            else if (!resolve_taken_i && bht_q[resolve_index_w] != 2'b00)
                bht_q[resolve_index_w] <= bht_q[resolve_index_w] - 2'b01;
        end
    end

    if (cached_metadata_w && flush_i)
        for (i = 0; i < ENTRIES; i = i + 1)
            btb_valid_q[i] <= 1'b0;

    // The source is a real non-branch. A taken speculative hit must replay it
    // before it can issue; an NT hit continues normally and only drops pending.
    if (stale_hit_w)
    begin
        btb_valid_q[pending_source_q[INDEX_BITS+1:2]] <= 1'b0;
        pending_q <= 1'b0;
    end

    // Flush squashed predictions; a matching branch resolve clears itself.
    if (flush_i || (redirect_flush_i && !resolve_match_w))
        pending_q <= 1'b0;

    if (pending_q && resolve_valid_i &&
        source_resolve_equal_w)
        pending_q <= 1'b0;

    if (fetch_event_w)
        pending_q <= 1'b1;

    // Metadata mode admits nonbranches too: capture their speculative payload
    // before late eligibility, while pending0 disables every functional consumer.
    // A real event implies admission1 and captures the same record this cycle.
    // Existing pending1 records hold; legacy mode retains the original event CE.
    if (cached_metadata_w ? !pending_q : fetch_event_w)
    begin
        pending_source_q <= fetch_pc_i;
        pending_target_q <= fetch_predict_target_w;
        pending_priv_q   <= fetch_priv_i;
        pending_taken_q  <= fetch_predict_taken_w;
        pending_conditional_q <= fetch_cond_w;
    end
end

// The exact original nested payload write qualification and priority remain.
// Only the large storage loses asynchronous reset; initialized flags above
// retain known0/1 asynchronous reset semantics at every observable read.
// An asynchronous0->X/Z reset pseudo-edge with a pending commit is a stated
// RTL simulation boundary: inferred RAM cannot respond to that reset event.
always @(posedge clk_i)
if (rst_i)
begin
    // No payload write while reset is asserted.
end
else if (ENABLE != 0)
begin
    if (resolve_match_w)
    begin
        if (resolve_taken_i && (pending_conditional_q || (BTB_TARGET_ONLY != 0)))
        begin
            btb_tag_mem[resolve_index_w] <= resolve_source_i[31:INDEX_BITS+2];
            btb_target_mem[resolve_index_w] <= resolve_pc_i;
        end
    end
end

// Verilator 公共函数只导出已有统计信号，不增加硬件状态或参与预测决策。
`ifdef verilator
function [0:0] profile_predictor_event; /*verilator public*/
begin
    profile_predictor_event = predictor_event_o;
end
endfunction
function [0:0] profile_predictor_taken; /*verilator public*/
begin
    profile_predictor_taken = predictor_taken_event_o;
end
endfunction
function [0:0] profile_predictor_correct; /*verilator public*/
begin
    profile_predictor_correct = predictor_correct_o;
end
endfunction
function [0:0] profile_predictor_mispredict; /*verilator public*/
begin
    profile_predictor_mispredict = predictor_mispredict_o;
end
endfunction
function [0:0] profile_predictor_recover; /*verilator public*/
begin
    profile_predictor_recover = predictor_recover_o;
end
endfunction
`endif

endmodule
