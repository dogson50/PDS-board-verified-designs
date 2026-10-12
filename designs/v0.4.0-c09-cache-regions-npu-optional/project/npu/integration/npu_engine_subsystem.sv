`timescale 1ns/1ps
// PF26 logic extracted without sequential or arithmetic changes.
// All ports synchronous to clk. DDR backend is external to this module.
module npu_engine_subsystem(
 input wire clk,rst_n,input wire wr_en_i,input wire[11:0]wr_addr_i,input wire[31:0]wr_data_i,input wire[3:0]wr_strb_i,
 input wire rd_en_i,input wire[11:0]rd_addr_i,output reg[31:0]rd_data_o,
 output wire irq_o,output reg[31:0]report_o,output reg[31:0]sim_fault_o,
 output reg[31:0]phase0_o,phase1_o,phase2_o,phase3_o,
 output wire dma_clear_error_o,
 output wire dma_rd_cmd_valid_o,
 input wire dma_rd_cmd_ready_i,
 output wire [31:0] dma_rd_addr_o,
 output wire [15:0] dma_rd_bytes_o,
 input wire dma_rd_valid_i,
 output wire dma_rd_ready_o,
 input wire [63:0] dma_rd_data_i,
 input wire [7:0] dma_rd_keep_i,
 input wire dma_rd_last_i,
 input wire dma_rd_error_i,
 output wire dma_wr_cmd_valid_o,
 input wire dma_wr_cmd_ready_i,
 output wire [31:0] dma_wr_addr_o,
 output wire [15:0] dma_wr_bytes_o,
 output wire dma_wr_valid_o,
 input wire dma_wr_ready_i,
 output wire [63:0] dma_wr_data_o,
 output wire [7:0] dma_wr_keep_o,
 output wire dma_wr_last_o,
 input wire dma_wr_error_i,
 input wire dma_fenced_i,
 input wire dma_busy_i,
 input wire dma_bus_error_i,
 input wire [31:0] dma_pending_b_i,
 output wire dma_bg_start_o,
 output wire [31:0] dma_bg_addr_o,
 output wire [31:0] dma_bg_words_o,
 input wire dma_bg_busy_i,
 input wire [31:0] dma_rd_bytes_count_i,
 input wire [31:0] dma_wr_bytes_count_i
);
reg[31:0]cycles,layer_start_cycle,layer_end_cycle;
reg[31:0]cfg_input,cfg_weight,cfg_bias,cfg_output,cfg_hw,cfg_channels,cfg_mode,cfg_id;
reg[31:0]cfg_quant,cfg_clamp;
reg layer_pending,job_active,done_flag;
reg[1:0]job_status;
reg[127:0]cmd_stage,cmd_desc;
reg[3:0]stage_mask;
reg cmd_pending,comp_valid;
// One software-owned raw transaction, including the unpopped completion.
reg raw_outstanding,submit_error;
reg[31:0]raw_accepted_count,raw_retired_count,raw_popped_count;
// P01: an MMIO-fed hardware command FIFO. It decouples CPU descriptor writes
// from the existing NPU command/completion queues without changing the public
// 128-bit raw descriptor format or command ordering.
localparam integer BATCH_DEPTH=64;
localparam integer BATCH_PTR_W=6;
reg[127:0]batch_mem[0:BATCH_DEPTH-1];
// The batch head is a synchronous complete record. Reading the post-pop
// address preserves one issue per cycle; a same-edge enqueue supplies the
// head when a new record is written to that address (including empty/one).
reg[127:0]batch_head_mem_r,batch_head_forward_data_r;
reg batch_head_forward_valid_r;
wire[127:0]batch_head_w=batch_head_forward_valid_r ? batch_head_forward_data_r : batch_head_mem_r;
reg[BATCH_PTR_W-1:0]batch_wr_ptr,batch_rd_ptr;
reg[BATCH_PTR_W:0]batch_count;
reg batch_active,batch_commit,batch_done,batch_error;
reg[31:0]batch_pushed_count,batch_completed_count,batch_inflight_count;
reg[127:0]batch_stage;
reg[3:0]batch_stage_mask;
// P02: repeat/macro expansion. Four ordered descriptor templates are emitted
// into the retained P01 FIFO; only the address word is incremented per repeat.
reg[127:0]macro_template[0:3];
reg[31:0]macro_stride[0:3];
reg[31:0]macro_repeat_count,macro_repeat_index;
reg[1:0]macro_slots_r,macro_slot_index;
reg[31:0]macro_offset[0:3];
reg macro_active,macro_done,macro_error;
function automatic [127:0] macro_apply_offset;
 input [127:0] d;
 input [31:0] off;
 reg [127:0] v;
 begin
  v=d;
  v[63:32]=d[63:32]+off;
  macro_apply_offset=v;
 end
endfunction
reg view_pending,view_active,view_done,view_submit_error;reg[1:0]view_status;
wire view_config_free;
reg native_pending,native_active,native_done,native_submit_error;
reg[1:0]native_status;
reg post_pending,post_active,post_done,post_submit_error;
reg[1:0]post_status;
wire raw_submit_free=!job_active&&!layer_pending&&!cmd_pending&&!raw_outstanding&&!comp_valid&&!batch_active&&!native_active&&!native_done&&!view_active&&!view_done&&!post_active&&!post_done;
wire native_config_free=raw_submit_free&&fenced&&!native_pending;
assign view_config_free=raw_submit_free&&fenced&&!view_pending&&!native_pending;
wire post_config_free=raw_submit_free&&fenced&&!post_pending;
wire post_cfg_access=post_config_free||post_done;
reg[7:0]comp_tag;reg[1:0]comp_status;
wire cmd_ready,layer_ready,layer_done,layer_busy,c_valid,c_ready;
wire batch_start_allowed=raw_submit_free&&fenced;
wire batch_issue_valid=batch_active&&(batch_count!=0);
wire batch_issue_fire=batch_issue_valid&&cmd_ready;
wire batch_completion_fire=batch_active&&c_valid&&c_ready;
wire batch_push_fire=wr_en_i&&(wr_addr_i==12'h520)&&wr_data_i[0]&&batch_active&&
                      (batch_stage_mask==4'hf)&&(batch_count<BATCH_DEPTH);
wire batch_commit_fire=wr_en_i&&(wr_addr_i==12'h524)&&wr_data_i[0]&&batch_active;
wire batch_finish_fire=batch_active&&batch_commit&&(batch_count==0)&&
                         (batch_inflight_count==0);
wire macro_emit_ready=macro_active&&(macro_repeat_index<macro_repeat_count)&&
                      (batch_count<BATCH_DEPTH);
wire[127:0]macro_emit_desc_w=macro_apply_offset(
    macro_template[macro_slot_index],macro_offset[macro_slot_index]);
wire macro_last_slot_w=(macro_slot_index==macro_slots_r);
wire macro_last_emit_w=macro_emit_ready&&macro_last_slot_w&&
                       (macro_repeat_index+1'b1>=macro_repeat_count);
wire batch_enqueue_fire=batch_push_fire||macro_emit_ready;
wire[127:0]batch_enqueue_desc_w=macro_emit_ready?macro_emit_desc_w:batch_stage;
wire[BATCH_PTR_W-1:0]batch_head_read_addr_w=batch_issue_fire ? batch_rd_ptr+1'b1 : batch_rd_ptr;
always @(posedge clk)begin
 batch_head_mem_r<=batch_mem[batch_head_read_addr_w];
 batch_head_forward_valid_r<=rst_n&&batch_enqueue_fire&&(batch_wr_ptr==batch_head_read_addr_w);
 if(batch_enqueue_fire)batch_head_forward_data_r<=batch_enqueue_desc_w;
end
wire[7:0]c_tag;wire[1:0]c_status,layer_status;
wire[31:0]issued,completed,rd_bytes,wr_bytes,pending_b;
wire fenced,dma_busy,bus_error;
reg clear_dma_error,bg_start;
reg[31:0]bg_addr,bg_words;
wire bg_busy;
// W2 is a public concurrent DDR writer. Any accepted W2 submission disables
// layer reuse for the rest of this job; its original command/data path remains.
reg weight_background_taint_r;
wire weight_bg_submit_w=wr_en_i&&wr_addr_i==12'h080&&wr_data_i[0]&&!bg_busy;
wire weight_external_kill_w=bg_busy||bg_start||weight_bg_submit_w||weight_background_taint_r;
always @(posedge clk)begin
 if(!rst_n)weight_background_taint_r<=0;
 else if(!job_active)weight_background_taint_r<=0;
 else if(weight_bg_submit_w||bg_busy||bg_start)weight_background_taint_r<=1;
end
wire rd_cmd,rd_cmd_ready,rd_valid,rd_ready,rd_last,rd_error;
wire[31:0]rd_addr;wire[15:0]rd_len;wire[63:0]rd_data;wire[7:0]rd_keep;
wire wr_cmd,wr_cmd_ready,wr_valid,wr_ready,wr_last,wr_error;
wire[31:0]wr_addr;wire[15:0]wr_len;wire[63:0]wr_data;wire[7:0]wr_keep;
wire native_ready,native_done_valid,native_busy;wire[1:0]native_done_status;
wire[31:0]native_cfg_read,native_rd_addr,native_wr_addr;wire[15:0]native_rd_len,native_wr_len;
wire native_rd_cmd,native_rd_ready,native_wr_cmd,native_wr_valid,native_wr_last;
wire[63:0]native_wr_data;wire[7:0]native_wr_keep;
wire view_ready,view_done_valid,view_busy;wire[1:0]view_done_status;
wire[31:0]view_cfg_read,view_rd_addr,view_wr_addr;wire[15:0]view_rd_len,view_wr_len;
wire view_rd_cmd,view_rd_ready,view_wr_cmd,view_wr_valid,view_wr_last;
wire[63:0]view_wr_data;wire[7:0]view_wr_keep;
wire view_request_cmd,view_request_ready,view_request_data_valid,view_request_data_ready;
wire[31:0]view_request_addr;wire[15:0]view_request_bytes;
wire[63:0]view_request_data;wire[7:0]view_request_keep;wire view_request_last,view_request_error;
npu_view_tile_reuse u_view_tile_reuse(
 .clk(clk),.rst_n(rst_n),.owner_start_i(view_pending&&view_ready),.owner_end_i(view_done_valid&&view_active&&fenced),
 .kill_i(weight_bg_submit_w||bg_start||bg_busy),
 .cmd_valid_i(view_request_cmd),.cmd_ready_o(view_request_ready),.addr_i(view_request_addr),.bytes_i(view_request_bytes),
 .cmd_valid_o(view_rd_cmd),.cmd_ready_i(shared_rd_cmd_ready&&view_active),.addr_o(view_rd_addr),.bytes_o(view_rd_len),
 .data_valid_i(shared_rd_valid&&view_active),.data_ready_o(view_rd_ready),.data_i(shared_rd_data),.keep_i(shared_rd_keep),.last_i(shared_rd_last),.error_i(shared_rd_error),
 .data_valid_o(view_request_data_valid),.data_ready_i(view_request_data_ready),.data_o(view_request_data),.keep_o(view_request_keep),.last_o(view_request_last),.error_o(view_request_error));
wire post_ready,post_done_valid,post_busy;wire[1:0]post_done_status;
wire[31:0]post_cfg_read,post_rd_addr;wire[15:0]post_rd_len;
wire post_rd_cmd,post_rd_ready,post_rd_valid,post_rd_last,post_rd_error;
wire shared_rd_cmd_ready,shared_rd_valid,shared_rd_last,shared_rd_error,shared_wr_cmd_ready,shared_wr_ready,shared_wr_error;
wire[63:0]shared_rd_data;wire[7:0]shared_rd_keep;
assign rd_cmd_ready=shared_rd_cmd_ready&&!native_active&&!view_active&&!post_active;
assign rd_valid=shared_rd_valid&&!native_active&&!view_active&&!post_active;
assign rd_data=shared_rd_data;assign rd_keep=shared_rd_keep;assign rd_last=shared_rd_last;
assign rd_error=shared_rd_error&&!native_active&&!view_active&&!post_active;
assign wr_cmd_ready=shared_wr_cmd_ready&&!native_active&&!view_active&&!post_active;
assign wr_ready=shared_wr_ready&&!native_active&&!view_active&&!post_active;assign wr_error=shared_wr_error&&!native_active&&!view_active&&!post_active;
assign irq_o=done_flag||comp_valid||native_done||view_done||post_done;
// Batch completions are consumed by hardware; legacy completions remain a
// sticky CPU-visible mailbox. Both paths still wait for the AXI fence.
assign c_ready=batch_active ? fenced : (!comp_valid&&fenced);
wire layer_done_ready=job_active&&fenced;
always@*begin
 rd_data_o=0;
 case(rd_addr_i)
  12'h000:rd_data_o=32'h4e505532;
  12'h004:rd_data_o={22'd0,bg_busy,irq_o,2'd0,cmd_pending,job_active,job_status,done_flag,layer_busy};
  12'h00c:rd_data_o=cycles;
  12'h030:rd_data_o=layer_start_cycle;
  12'h034:rd_data_o=layer_end_cycle;
  12'h040:rd_data_o=cfg_quant;
  12'h044:rd_data_o=cfg_clamp;
  12'h038:rd_data_o=rd_bytes;
  12'h03c:rd_data_o=wr_bytes;
  12'h070:rd_data_o=issued;
  12'h074:rd_data_o=completed;
  12'h078:rd_data_o=pending_b;
  12'h07c:rd_data_o={30'd0,bus_error,fenced};
  12'h080:rd_data_o={31'd0,bg_busy};
  12'h114:rd_data_o={28'd0,raw_outstanding,(stage_mask==4'hf),submit_error,raw_submit_free};
  12'h124:rd_data_o=raw_accepted_count;
  12'h128:rd_data_o=raw_retired_count;
  12'h12c:rd_data_o=raw_popped_count;
  12'h120:rd_data_o={comp_valid,21'd0,comp_tag,comp_status};
  12'h500:rd_data_o={10'd0,batch_inflight_count[5:0],1'b0,batch_count[6:0],4'd0,batch_commit,batch_error,batch_done,batch_active};
  12'h504:rd_data_o=batch_pushed_count;
  12'h508:rd_data_o=batch_completed_count;
  12'h540:rd_data_o={16'd0,macro_repeat_index[7:0],3'd0,macro_active,macro_error,macro_done,batch_done,batch_active};
  12'h544:rd_data_o=macro_repeat_count;
  12'h548:rd_data_o={30'd0,macro_slots_r};
  12'h600:rd_data_o={26'd0,post_config_free,post_submit_error,post_status,post_done,post_active};
  12'h200:rd_data_o={26'd0,native_config_free,native_submit_error,native_status,native_done,native_active};
  12'h400:rd_data_o={26'd0,view_config_free,view_submit_error,view_status,view_done,view_active};
  default:if(rd_addr_i[11:8]==4'h4)rd_data_o=view_cfg_read;else if(rd_addr_i[11:8]==4'h6)rd_data_o=post_cfg_read;else if(rd_addr_i[11:8]==4'h2||rd_addr_i[11:8]==4'h3)rd_data_o=native_cfg_read;
 endcase
end
always@(posedge clk)begin
 if(!rst_n)begin
  view_pending<=0;view_active<=0;view_done<=0;view_submit_error<=0;view_status<=0;
  native_pending<=0;native_active<=0;native_done<=0;native_submit_error<=0;native_status<=0;
  post_pending<=0;post_active<=0;post_done<=0;post_submit_error<=0;post_status<=0;
  cycles<=0;layer_start_cycle<=0;layer_end_cycle<=0;cfg_input<=0;cfg_weight<=0;cfg_bias<=0;cfg_output<=0;
  cfg_quant<=0;cfg_clamp<=32'h00007f80;
  cfg_hw<=0;cfg_channels<=0;cfg_mode<=0;cfg_id<=0;layer_pending<=0;job_active<=0;done_flag<=0;job_status<=0;
  cmd_stage<=0;cmd_desc<=0;stage_mask<=0;cmd_pending<=0;comp_valid<=0;
  raw_outstanding<=0;submit_error<=0;raw_accepted_count<=0;raw_retired_count<=0;raw_popped_count<=0;comp_tag<=0;comp_status<=0;
  batch_wr_ptr<=0;batch_rd_ptr<=0;batch_count<=0;batch_active<=0;batch_commit<=0;batch_done<=0;batch_error<=0;
  batch_pushed_count<=0;batch_completed_count<=0;batch_inflight_count<=0;batch_stage<=0;batch_stage_mask<=0;
  macro_repeat_count<=0;macro_repeat_index<=0;macro_slots_r<=0;macro_slot_index<=0;
  macro_active<=0;macro_done<=0;macro_error<=0;
  macro_template[0]<=0;macro_template[1]<=0;macro_template[2]<=0;macro_template[3]<=0;
  macro_stride[0]<=0;macro_stride[1]<=0;macro_stride[2]<=0;macro_stride[3]<=0;
  macro_offset[0]<=0;macro_offset[1]<=0;macro_offset[2]<=0;macro_offset[3]<=0;
  clear_dma_error<=0;report_o<=0;sim_fault_o<=0;phase0_o<=0;phase1_o<=0;phase2_o<=0;phase3_o<=0;
  bg_start<=0;bg_addr<=0;bg_words<=0;
 end else begin
  cycles<=cycles+1;clear_dma_error<=0;bg_start<=0;
  if(view_pending&&view_ready)view_pending<=0;
  if(view_done_valid&&view_active&&fenced)begin view_active<=0;view_done<=1;view_status<=view_done_status!=0?view_done_status:(bus_error?2'd2:2'd0);end
  if(native_pending&&native_ready)native_pending<=0;
  if(native_done_valid&&native_active&&fenced)begin
   native_active<=0;native_done<=1;native_status<=native_done_status!=0?native_done_status:(bus_error?2'd2:2'd0);
  end
  if(post_pending&&post_ready)post_pending<=0;
  if(post_done_valid&&post_active&&fenced)begin
   post_active<=0;post_done<=1;post_status<=post_done_status!=0?post_done_status:(bus_error?2'd2:2'd0);
  end
  if(layer_pending&&layer_ready)begin layer_pending<=0;layer_start_cycle<=cycles;end
  if(cmd_pending&&cmd_ready)cmd_pending<=0;
  if(layer_done&&layer_done_ready)begin
   job_active<=0;done_flag<=1;job_status<=layer_status!=0?layer_status:(bus_error?2'd2:2'd0);layer_end_cycle<=cycles;
  end
  // Hardware FIFO accounting. The NPU core may accept a descriptor and retire
  // an older descriptor on the same cycle, so all counters are elastic.
  case({batch_enqueue_fire,batch_issue_fire})
   2'b10:batch_count<=batch_count+1'b1;
   2'b01:batch_count<=batch_count-1'b1;
   default:begin end
  endcase
  case({batch_issue_fire,batch_completion_fire})
   2'b10:batch_inflight_count<=batch_inflight_count+1'b1;
   2'b01:batch_inflight_count<=batch_inflight_count-1'b1;
   default:begin end
  endcase
  if(batch_enqueue_fire)begin
   batch_mem[batch_wr_ptr]<=batch_enqueue_desc_w;
   batch_wr_ptr<=batch_wr_ptr+1'b1;
   if(batch_push_fire)batch_stage_mask<=0;
   batch_pushed_count<=batch_pushed_count+1'b1;
   raw_accepted_count<=raw_accepted_count+1'b1;
  end
  if(batch_issue_fire)batch_rd_ptr<=batch_rd_ptr+1'b1;
  if(macro_emit_ready)begin
   if(macro_last_slot_w)begin
    if(macro_last_emit_w)begin
     macro_active<=0;
     macro_done<=1;
     batch_commit<=1;
    end else begin
     macro_repeat_index<=macro_repeat_index+1'b1;
     macro_slot_index<=0;
     macro_offset[0]<=macro_offset[0]+macro_stride[0];
     macro_offset[1]<=macro_offset[1]+macro_stride[1];
     macro_offset[2]<=macro_offset[2]+macro_stride[2];
     macro_offset[3]<=macro_offset[3]+macro_stride[3];
    end
   end else macro_slot_index<=macro_slot_index+1'b1;
  end
  if(batch_completion_fire)begin
   raw_retired_count<=raw_retired_count+1'b1;
   raw_popped_count<=raw_popped_count+1'b1;
   batch_completed_count<=batch_completed_count+1'b1;
   if(c_status!=0||bus_error)batch_error<=1;
  end
  if(c_valid&&c_ready&&!batch_active)begin
   raw_retired_count<=raw_retired_count+1'b1;
   comp_valid<=1;comp_tag<=c_tag;comp_status<=c_status!=0?c_status:(bus_error?2'd2:2'd0);
  end
  if(batch_finish_fire)begin
   batch_active<=0;
   batch_done<=1;
  end
  // A read of an empty completion register must not discard a completion
  // accepted on the same edge: the CPU observed the pre-edge empty value.
  if(rd_en_i&&rd_addr_i==12'h120&&comp_valid)begin
   comp_valid<=0;raw_outstanding<=0;raw_popped_count<=raw_popped_count+1;
  end
  if(wr_en_i)begin
`ifndef SYNTHESIS
   if(wr_strb_i!=4'hf)$fatal(1,"MMIO requires full-word writes");
`endif
   case(wr_addr_i)
    12'h008:begin
     if(wr_data_i[0]&&!job_active&&!raw_outstanding&&!comp_valid&&!native_active&&!native_done&&!view_active&&!view_done&&fenced)begin done_flag<=0;job_status<=0;clear_dma_error<=1;submit_error<=0;end
     if(wr_data_i[1])begin
      if(raw_submit_free)begin job_active<=1;layer_pending<=1;done_flag<=0;job_status<=0;clear_dma_error<=1;end
      else submit_error<=1;
     end
    end
    12'h010:if(!job_active)cfg_input<=wr_data_i;
    12'h014:if(!job_active)cfg_weight<=wr_data_i;
    12'h018:if(!job_active)cfg_bias<=wr_data_i;
    12'h01c:if(!job_active)cfg_output<=wr_data_i;
    12'h020:if(!job_active)cfg_hw<=wr_data_i;
    12'h024:if(!job_active)cfg_channels<=wr_data_i;
    12'h028:if(!job_active)cfg_mode<=wr_data_i;
    12'h02c:if(!job_active)cfg_id<=wr_data_i;
    12'h040:if(!job_active)cfg_quant<=wr_data_i;
    12'h044:if(!job_active)cfg_clamp<=wr_data_i;
    12'h080:if(wr_data_i[0]&&!bg_busy)bg_start<=1;
    12'h084:if(!bg_busy)bg_addr<=wr_data_i;
    12'h088:if(!bg_busy)bg_words<=wr_data_i;
    12'h0e0:phase0_o<=wr_data_i;
    12'h0e4:phase1_o<=wr_data_i;
    12'h0e8:phase2_o<=wr_data_i;
    12'h0ec:phase3_o<=wr_data_i;
    12'h0f0:report_o<=wr_data_i;
    12'h600:begin
     if(wr_data_i[1]&&post_done)post_done<=0;
     if(wr_data_i[2])post_submit_error<=0;
     if(wr_data_i[0])begin
      if(post_config_free&&post_ready)begin
       post_pending<=1;post_active<=1;post_done<=0;post_status<=0;clear_dma_error<=1;
      end else post_submit_error<=1;
     end
    end
    // P02 macro configuration: four 128-bit templates at 0x550..0x58c,
    // four address strides at 0x590..0x59c, repeat count at 0x544 and
    // encoded slot count at 0x548. A write of bit0 to 0x540 starts it.
    12'h544:macro_repeat_count<=wr_data_i;
    12'h548:if(wr_data_i[1:0]<=3)macro_slots_r<=wr_data_i[1:0];
    12'h550:macro_template[0][31:0]<=wr_data_i;
    12'h554:macro_template[0][63:32]<=wr_data_i;
    12'h558:macro_template[0][95:64]<=wr_data_i;
    12'h55c:macro_template[0][127:96]<=wr_data_i;
    12'h560:macro_template[1][31:0]<=wr_data_i;
    12'h564:macro_template[1][63:32]<=wr_data_i;
    12'h568:macro_template[1][95:64]<=wr_data_i;
    12'h56c:macro_template[1][127:96]<=wr_data_i;
    12'h570:macro_template[2][31:0]<=wr_data_i;
    12'h574:macro_template[2][63:32]<=wr_data_i;
    12'h578:macro_template[2][95:64]<=wr_data_i;
    12'h57c:macro_template[2][127:96]<=wr_data_i;
    12'h580:macro_template[3][31:0]<=wr_data_i;
    12'h584:macro_template[3][63:32]<=wr_data_i;
    12'h588:macro_template[3][95:64]<=wr_data_i;
    12'h58c:macro_template[3][127:96]<=wr_data_i;
    12'h590:macro_stride[0]<=wr_data_i;
    12'h594:macro_stride[1]<=wr_data_i;
    12'h598:macro_stride[2]<=wr_data_i;
    12'h59c:macro_stride[3]<=wr_data_i;
    12'h540:begin
     if(wr_data_i[1])begin macro_done<=0;macro_error<=0;end
     if(wr_data_i[0])begin
      if(batch_start_allowed&&macro_repeat_count!=0)begin
       batch_wr_ptr<=0;batch_rd_ptr<=0;batch_count<=0;batch_active<=1;batch_commit<=0;batch_done<=0;batch_error<=0;
       batch_pushed_count<=0;batch_completed_count<=0;batch_inflight_count<=0;batch_stage_mask<=0;clear_dma_error<=1;
       macro_repeat_index<=0;macro_slot_index<=0;macro_offset[0]<=0;macro_offset[1]<=0;macro_offset[2]<=0;macro_offset[3]<=0;
       macro_active<=1;macro_done<=0;macro_error<=0;
      end else macro_error<=1;
     end
    end
    // 0x500 starts a new CPU-visible batch. Descriptors are staged through
    // 0x510..0x51c, pushed with 0x520, then sealed with 0x524.
    12'h500:begin
     if(wr_data_i[0])begin
      if(batch_start_allowed)begin
       batch_wr_ptr<=0;batch_rd_ptr<=0;batch_count<=0;batch_active<=1;batch_commit<=0;batch_done<=0;batch_error<=0;
       batch_pushed_count<=0;batch_completed_count<=0;batch_inflight_count<=0;batch_stage_mask<=0;clear_dma_error<=1;
      end else batch_error<=1;
     end
    end
    12'h510:begin batch_stage[31:0]<=wr_data_i;batch_stage_mask[0]<=1;end
    12'h514:begin batch_stage[63:32]<=wr_data_i;batch_stage_mask[1]<=1;end
    12'h518:begin batch_stage[95:64]<=wr_data_i;batch_stage_mask[2]<=1;end
    12'h51c:begin batch_stage[127:96]<=wr_data_i;batch_stage_mask[3]<=1;end
    12'h520:begin
     if(wr_data_i[0]&&(!batch_push_fire))batch_error<=1;
    end
    12'h524:begin
     if(wr_data_i[0])begin
      if(batch_active&&batch_stage_mask==4'h0)batch_commit<=1;
      else if(!batch_active)batch_error<=1;
     end
    end
    12'h100:begin cmd_stage[31:0]<=wr_data_i;stage_mask[0]<=1;end
    12'h104:begin cmd_stage[63:32]<=wr_data_i;stage_mask[1]<=1;end
    12'h108:begin cmd_stage[95:64]<=wr_data_i;stage_mask[2]<=1;end
    12'h10c:begin cmd_stage[127:96]<=wr_data_i;stage_mask[3]<=1;end
    12'h110:if(wr_data_i[0])begin
     if(raw_submit_free)begin
      raw_outstanding<=1;raw_accepted_count<=raw_accepted_count+1;stage_mask<=0;
      if(stage_mask==4'hf&&cmd_stage[123:116]!=8'hee)begin
       cmd_desc<=cmd_stage;cmd_pending<=1;
      end else begin
       comp_valid<=1;comp_tag<=cmd_stage[123:116];comp_status<=3;
       raw_retired_count<=raw_retired_count+1;
      end
     end else begin
      // Backpressure/rejection is out-of-band: never replace somebody else's
      // accepted completion or clear an in-flight DMA error epoch.
      submit_error<=1;
     end
    end
    12'h114:if(wr_data_i[1])submit_error<=0;
    12'h200:begin
     if(wr_data_i[1]&&native_done)native_done<=0;
     if(wr_data_i[2])native_submit_error<=0;
     if(wr_data_i[0])begin
      if(native_config_free&&native_ready)begin
       native_pending<=1;native_active<=1;native_done<=0;native_status<=0;clear_dma_error<=1;
      end else native_submit_error<=1;
     end
    end
    12'h400:begin
     if(wr_data_i[1]&&view_done)view_done<=0;
     if(wr_data_i[2])view_submit_error<=0;
     if(wr_data_i[0])begin
      if(view_config_free&&view_ready)begin view_pending<=1;view_active<=1;view_done<=0;view_status<=0;clear_dma_error<=1;end
      else view_submit_error<=1;
     end
    end
    12'h1f0:sim_fault_o<=wr_data_i;
    default:begin end
   endcase
  end
 end
end
bbl_npu_r3_integrated_top #(.LAYER_QUANT_CONFIG(1),.K_PANEL_AGGREGATE(1),.HAS_EXTERNAL_WEIGHT_KILL(1)) u_npu(
 .external_weight_kill_i(weight_external_kill_w),
 .clk(clk),
 .rst_n(rst_n),
 .cmd_valid_i(batch_issue_valid?1'b1:cmd_pending),
 .cmd_ready_o(cmd_ready),
 .cmd_desc_i(batch_issue_valid?batch_head_w:cmd_desc),
 .layer_valid_i(layer_pending),
 .layer_ready_o(layer_ready),
 .layer_id_i(cfg_id[7:0]),
 .layer_input_addr_i(cfg_input),
 .layer_weight_addr_i(cfg_weight),
 .layer_bias_addr_i(cfg_bias),
 .layer_output_addr_i(cfg_output),
 .layer_out_h_i(cfg_hw[31:16]),
 .layer_out_w_i(cfg_hw[15:0]),
 .layer_in_channels_i(cfg_channels[31:16]),
 .layer_out_channels_i(cfg_channels[15:0]),
 .layer_kernel_i(cfg_mode[3:0]),
 .layer_stride_i(cfg_mode[7:4]),
 .layer_activation_i(cfg_mode[8]),
 .layer_quant_enable_i(cfg_quant[0]),
 .layer_quant_shift_i(cfg_quant[5:1]),
 .layer_quant_zero_point_i(cfg_quant[13:6]),
 .layer_quant_clamp_min_i(cfg_clamp[7:0]),
 .layer_quant_clamp_max_i(cfg_clamp[15:8]),
 .layer_quant_relu_i(cfg_quant[14]),
 .layer_done_valid_o(layer_done),
 .layer_done_ready_i(layer_done_ready),
 .layer_done_id_o(),
 .layer_done_status_o(layer_status),
 .layer_busy_o(layer_busy),
 .layer_issued_count_o(issued),
 .layer_completed_count_o(completed),
 .pp_cfg_valid_i('0),
 .pp_cfg_ready_o(),
 .pp_cfg_tag_i('0),
 .pp_cfg_token_base_i('0),
 .pp_cfg_patch_bank_i('0),
 .pp_cfg_patch_base_row_i('0),
 .pp_cfg_channels_i('0),
 .pp_cfg_src_w_i('0),
 .pp_cfg_src_h_i('0),
 .pp_cfg_crop_x_i('0),
 .pp_cfg_crop_y_i('0),
 .pp_cfg_crop_w_i('0),
 .pp_cfg_crop_h_i('0),
 .pp_cfg_resize_w_i('0),
 .pp_cfg_resize_h_i('0),
 .pp_cfg_dst_w_i('0),
 .pp_cfg_dst_h_i('0),
 .pp_cfg_resize_pad_left_i('0),
 .pp_cfg_resize_pad_top_i('0),
 .pp_cfg_step_x_q16_i('0),
 .pp_cfg_step_y_q16_i('0),
 .pp_cfg_swap_rb_i('0),
 .pp_cfg_quant_mul_i('0),
 .pp_cfg_quant_shift_i('0),
 .pp_cfg_zero_point_i('0),
 .pp_cfg_pad_pixel_i('0),
 .pp_cfg_kernel_w_i('0),
 .pp_cfg_kernel_h_i('0),
 .pp_cfg_stride_w_i('0),
 .pp_cfg_stride_h_i('0),
 .pp_cfg_conv_pad_left_i('0),
 .pp_cfg_conv_pad_top_i('0),
 .pp_cfg_conv_out_w_i('0),
 .pp_cfg_conv_out_h_i('0),
 .pp_cfg_tile_out_w_i('0),
 .pp_cfg_tile_out_h_i('0),
 .pp_src_valid_i('0),
 .pp_src_ready_o(),
 .pp_src_pixel_i('0),
 .pp_src_last_i('0),
 .pp_publish_valid_o(),
 .pp_publish_ready_i('0),
 .pp_publish_token_o(),
 .pp_publish_tile_index_o(),
 .pp_publish_bank_o(),
 .pp_publish_base_row_o(),
 .pp_publish_rows_o(),
 .pp_publish_out_x_o(),
 .pp_publish_out_y_o(),
 .pp_publish_out_w_o(),
 .pp_publish_out_h_o(),
 .pp_publish_patch_w_o(),
 .pp_publish_patch_h_o(),
 .pp_publish_channels_o(),
 .pp_publish_last_o(),
 .pp_tile_consumed_i('0),
 .completion_valid_o(c_valid),
 .completion_ready_i(c_ready),
 .completion_tag_o(c_tag),
 .completion_status_o(c_status),
 .dma_rd_cmd_valid_o(rd_cmd),
 .dma_rd_cmd_ready_i(rd_cmd_ready),
 .dma_rd_cmd_addr_o(rd_addr),
 .dma_rd_cmd_bytes_o(rd_len),
 .dma_rd_data_valid_i(rd_valid),
 .dma_rd_data_ready_o(rd_ready),
 .dma_rd_data_i(rd_data),
 .dma_rd_keep_i(rd_keep),
 .dma_rd_last_i(rd_last),
 .dma_rd_error_i(rd_error),
 .dma_wr_cmd_valid_o(wr_cmd),
 .dma_wr_cmd_ready_i(wr_cmd_ready),
 .dma_wr_cmd_addr_o(wr_addr),
 .dma_wr_cmd_bytes_o(wr_len),
 .dma_wr_data_valid_o(wr_valid),
 .dma_wr_data_ready_i(wr_ready),
 .dma_wr_data_o(wr_data),
 .dma_wr_keep_o(wr_keep),
 .dma_wr_last_o(wr_last),
 .dma_wr_error_i(wr_error),
 .preprocess_busy_o(),
 .preprocess_bank_owned_o(),
 .preprocess_owned_bank_o(),
 .load_busy_o(),
 .compute_busy_o(),
 .im2col_busy_o(),
 .requant_busy_o(),
 .tensor_busy_o(),
 .pool_busy_o(),
 .post_busy_o(),
 .store_busy_o(),
 .compute_active_cycles_o(),
 .bank_rd_busy_o(),
 .bank_wr_busy_o()
);
// The native engine and resident S121 engine never own DMA concurrently.
// Completion ownership is retained through the adapter's AXI BRESP fence.
npu_native_tensor_engine u_native(
 .clk(clk),.rst_n(rst_n),
 .cfg_wr_i(wr_en_i&&native_config_free&&wr_addr_i!=12'h200),.cfg_addr_i(wr_addr_i),.cfg_data_i(wr_data_i),
 .cfg_rd_addr_i(rd_addr_i),.cfg_rd_data_o(native_cfg_read),
 .cmd_valid_i(native_pending),.cmd_ready_o(native_ready),.done_valid_o(native_done_valid),
 .done_ready_i(native_active&&fenced),.done_status_o(native_done_status),.busy_o(native_busy),
 .rd_cmd_valid_o(native_rd_cmd),.rd_cmd_ready_i(shared_rd_cmd_ready&&native_active),.rd_addr_o(native_rd_addr),.rd_bytes_o(native_rd_len),
 .rd_valid_i(shared_rd_valid&&native_active),.rd_ready_o(native_rd_ready),.rd_data_i(shared_rd_data),
 .rd_keep_i(shared_rd_keep),.rd_last_i(shared_rd_last),.rd_error_i(shared_rd_error),
 .wr_cmd_valid_o(native_wr_cmd),.wr_cmd_ready_i(shared_wr_cmd_ready&&native_active),.wr_addr_o(native_wr_addr),.wr_bytes_o(native_wr_len),
 .wr_valid_o(native_wr_valid),.wr_ready_i(shared_wr_ready&&native_active),.wr_data_o(native_wr_data),.wr_keep_o(native_wr_keep),.wr_last_o(native_wr_last));
npu_tensor_view_engine u_view(
 .clk(clk),.rst_n(rst_n),.cfg_wr_i(wr_en_i&&view_config_free&&wr_addr_i!=12'h400),.cfg_addr_i(wr_addr_i),.cfg_data_i(wr_data_i),
 .cfg_rd_addr_i(rd_addr_i),.cfg_rd_data_o(view_cfg_read),.cmd_valid_i(view_pending),.cmd_ready_o(view_ready),
 .done_valid_o(view_done_valid),.done_ready_i(view_active&&fenced),.done_status_o(view_done_status),.busy_o(view_busy),
 .rd_cmd_valid_o(view_request_cmd),.rd_cmd_ready_i(view_request_ready),.rd_addr_o(view_request_addr),.rd_bytes_o(view_request_bytes),
 .rd_valid_i(view_request_data_valid),.rd_ready_o(view_request_data_ready),.rd_data_i(view_request_data),.rd_keep_i(view_request_keep),.rd_last_i(view_request_last),.rd_error_i(view_request_error),
 .wr_cmd_valid_o(view_wr_cmd),.wr_cmd_ready_i(shared_wr_cmd_ready&&view_active),.wr_addr_o(view_wr_addr),.wr_bytes_o(view_wr_len),
 .wr_valid_o(view_wr_valid),.wr_ready_i(shared_wr_ready&&view_active),.wr_data_o(view_wr_data),.wr_keep_o(view_wr_keep),.wr_last_o(view_wr_last));
npu_yolo_post_candidate u_post(
 .clk(clk),.rst_n(rst_n),
 .cfg_wr_i(wr_en_i&&post_cfg_access&&wr_addr_i!=12'h600),.cfg_addr_i(wr_addr_i),.cfg_data_i(wr_data_i),
 .cfg_rd_addr_i(rd_addr_i),.cfg_rd_data_o(post_cfg_read),
 .cmd_valid_i(post_pending),.cmd_ready_o(post_ready),.done_valid_o(post_done_valid),.done_ready_i(post_active&&fenced),
 .busy_o(post_busy),
 .rd_cmd_valid_o(post_rd_cmd),.rd_cmd_ready_i(shared_rd_cmd_ready&&post_active),.rd_addr_o(post_rd_addr),.rd_bytes_o(post_rd_len),
 .rd_valid_i(shared_rd_valid&&post_active),.rd_ready_o(post_rd_ready),.rd_data_i(shared_rd_data),.rd_keep_i(shared_rd_keep),.rd_last_i(shared_rd_last),.rd_error_i(shared_rd_error));

// Original backend connections promoted to the subsystem boundary.
assign dma_clear_error_o = clear_dma_error;
assign dma_rd_cmd_valid_o = post_active?post_rd_cmd:(view_active?view_rd_cmd:(native_active?native_rd_cmd:rd_cmd));
assign shared_rd_cmd_ready = dma_rd_cmd_ready_i;
assign dma_rd_addr_o = post_active?post_rd_addr:(view_active?view_rd_addr:(native_active?native_rd_addr:rd_addr));
assign dma_rd_bytes_o = post_active?post_rd_len:(view_active?view_rd_len:(native_active?native_rd_len:rd_len));
assign shared_rd_valid = dma_rd_valid_i;
assign dma_rd_ready_o = post_active?post_rd_ready:(view_active?view_rd_ready:(native_active?native_rd_ready:rd_ready));
assign shared_rd_data = dma_rd_data_i;
assign shared_rd_keep = dma_rd_keep_i;
assign shared_rd_last = dma_rd_last_i;
assign shared_rd_error = dma_rd_error_i;
assign dma_wr_cmd_valid_o = view_active?view_wr_cmd:(native_active?native_wr_cmd:wr_cmd);
assign shared_wr_cmd_ready = dma_wr_cmd_ready_i;
assign dma_wr_addr_o = view_active?view_wr_addr:(native_active?native_wr_addr:wr_addr);
assign dma_wr_bytes_o = view_active?view_wr_len:(native_active?native_wr_len:wr_len);
assign dma_wr_valid_o = view_active?view_wr_valid:(native_active?native_wr_valid:wr_valid);
assign shared_wr_ready = dma_wr_ready_i;
assign dma_wr_data_o = view_active?view_wr_data:(native_active?native_wr_data:wr_data);
assign dma_wr_keep_o = view_active?view_wr_keep:(native_active?native_wr_keep:wr_keep);
assign dma_wr_last_o = view_active?view_wr_last:(native_active?native_wr_last:wr_last);
assign shared_wr_error = dma_wr_error_i;
assign fenced = dma_fenced_i;
assign dma_busy = dma_busy_i;
assign bus_error = dma_bus_error_i;
assign pending_b = dma_pending_b_i;
assign dma_bg_start_o = bg_start;
assign dma_bg_addr_o = bg_addr;
assign dma_bg_words_o = bg_words;
assign bg_busy = dma_bg_busy_i;
assign rd_bytes = dma_rd_bytes_count_i;
assign wr_bytes = dma_wr_bytes_count_i;
endmodule
