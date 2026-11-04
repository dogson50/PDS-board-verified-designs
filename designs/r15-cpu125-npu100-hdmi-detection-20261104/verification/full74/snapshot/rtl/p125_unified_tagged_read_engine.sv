// Six independent descriptors and response credits; one physical native burst.
// No client response consumption is required before another client's command.
// Native RAM capacity and response CDC depth match the frozen ARCH38 clients.
module p125_unified_tagged_read_engine #(
 parameter VIDEO_CLIENT0=0,parameter N=6,parameter [N-1:0] ARRIVAL=6'b001100,
 localparam IDW=$clog2(N),CW=IDW+68
)(
 output wire idle_n_o,idle_ui_o,
 input logic clk,rst_n,ui_clk,ui_rst_n,
 input logic[N-1:0]s_cmd,output logic[N-1:0]s_cmd_ready,
 input logic[N-1:0][31:0]s_addr,input logic[N-1:0][15:0]s_bytes,
 input logic[N-1:0][2:0]s_blocks,input logic[N-1:0]s_wide,s_quad,
 output logic[N-1:0]s_valid,input logic[N-1:0]s_ready,
 output logic[N-1:0][255:0]s_data,output logic[N-1:0][31:0]s_keep,
 output logic[N-1:0]s_last,s_error,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,
 input logic nr_valid,nr_done,nr_error
);
`ifndef SYNTHESIS
 wire resource_fault_data=$test$plusargs("FAULT_DATA");
 wire resource_fault_control=$test$plusargs("FAULT_CONTROL");
`else
 wire resource_fault_data=0,resource_fault_control=0;
`endif
 // Async assertion, one local UI release edge after the already synchronized
 // run reset. Separate preserved groups bound reset/control fanout; the native
 // command CDC cannot produce a descriptor before these groups are released.
 (* syn_preserve=1, syn_keep=1 *)logic[N:0]ui_local_n;
 for(genvar g=0;g<=N;g++)begin:ui_reset_groups
  always_ff@(posedge ui_clk or negedge ui_rst_n)
   if(!ui_rst_n)ui_local_n[g]<=0;else ui_local_n[g]<=1;
 end
 wire ui_control_n=ui_local_n[N];
 logic[N-1:0]client_active,cmd_pending,client_quad,client_wide,sticky_error;
 logic[N-1:0][7:0]epoch,active_epoch;
 logic[N-1:0][IDW+60:0]cmd_slot;
 logic[IDW-1:0]command_prefer,command_choice;
 logic command_found;integer cc;
 wire cq_space,cq_valid,cq_take;wire[CW-1:0]cq_payload;
 always_comb begin
  command_found=0;command_choice=command_prefer;cc=0;
  case(command_prefer)
   3'd0:begin if(cmd_pending[0])begin command_found=1;command_choice=3'd0;end else if(cmd_pending[1])begin command_found=1;command_choice=3'd1;end else if(cmd_pending[2])begin command_found=1;command_choice=3'd2;end else if(cmd_pending[3])begin command_found=1;command_choice=3'd3;end else if(cmd_pending[4])begin command_found=1;command_choice=3'd4;end else if(cmd_pending[5])begin command_found=1;command_choice=3'd5;end end
   3'd1:begin if(cmd_pending[1])begin command_found=1;command_choice=3'd1;end else if(cmd_pending[2])begin command_found=1;command_choice=3'd2;end else if(cmd_pending[3])begin command_found=1;command_choice=3'd3;end else if(cmd_pending[4])begin command_found=1;command_choice=3'd4;end else if(cmd_pending[5])begin command_found=1;command_choice=3'd5;end else if(cmd_pending[0])begin command_found=1;command_choice=3'd0;end end
   3'd2:begin if(cmd_pending[2])begin command_found=1;command_choice=3'd2;end else if(cmd_pending[3])begin command_found=1;command_choice=3'd3;end else if(cmd_pending[4])begin command_found=1;command_choice=3'd4;end else if(cmd_pending[5])begin command_found=1;command_choice=3'd5;end else if(cmd_pending[0])begin command_found=1;command_choice=3'd0;end else if(cmd_pending[1])begin command_found=1;command_choice=3'd1;end end
   3'd3:begin if(cmd_pending[3])begin command_found=1;command_choice=3'd3;end else if(cmd_pending[4])begin command_found=1;command_choice=3'd4;end else if(cmd_pending[5])begin command_found=1;command_choice=3'd5;end else if(cmd_pending[0])begin command_found=1;command_choice=3'd0;end else if(cmd_pending[1])begin command_found=1;command_choice=3'd1;end else if(cmd_pending[2])begin command_found=1;command_choice=3'd2;end end
   3'd4:begin if(cmd_pending[4])begin command_found=1;command_choice=3'd4;end else if(cmd_pending[5])begin command_found=1;command_choice=3'd5;end else if(cmd_pending[0])begin command_found=1;command_choice=3'd0;end else if(cmd_pending[1])begin command_found=1;command_choice=3'd1;end else if(cmd_pending[2])begin command_found=1;command_choice=3'd2;end else if(cmd_pending[3])begin command_found=1;command_choice=3'd3;end end
   3'd5:begin if(cmd_pending[5])begin command_found=1;command_choice=3'd5;end else if(cmd_pending[0])begin command_found=1;command_choice=3'd0;end else if(cmd_pending[1])begin command_found=1;command_choice=3'd1;end else if(cmd_pending[2])begin command_found=1;command_choice=3'd2;end else if(cmd_pending[3])begin command_found=1;command_choice=3'd3;end else if(cmd_pending[4])begin command_found=1;command_choice=3'd4;end end
   default:;
  endcase
 end
 wire[IDW+60:0]selected_command=cmd_slot[command_choice];
 wire[6:0]selected_chunk=chunk(selected_command[16+:32],selected_command[15:0],selected_command[49]?7'd64:7'd32);
 axi_cdc_channel #(.WIDTH(CW),.FIFO_ADDR_WIDTH(3)) command_cdc(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(command_found),.wr_ready_o(cq_space),
  .wr_payload_i({selected_chunk,selected_command}),.rd_clk_i(ui_clk),.rd_rst_n_i(ui_control_n),
  .rd_valid_o(cq_valid),.rd_ready_i(cq_take),.rd_payload_o(cq_payload),.rd_empty_o());
 wire[31:0]command_addr=cq_payload[16+:32];
 wire[15:0]command_bytes=cq_payload[15:0];
 // Original bundle positions stay fixed; seven prepared first-beat bits are appended above ID.
 wire cmd_quad=cq_payload[49],cmd_wide=cq_payload[48];
 wire[2:0]cmd_blocks=cq_payload[50+:3];
 wire[7:0]cmd_epoch=cq_payload[53+:8];
 wire[IDW-1:0]cmd_id=cq_payload[61+:IDW];

 logic[N-1:0]context_active,quad,wide,bad,fetch_finished,context_error;
 // Cached per-client terminal-beat predicate. It is updated with the same
 // state transitions that update emit_left/emit_blocks, removing the
 // emit_left<=step comparator from the global arbitration cone.
 logic[N-1:0]descriptor_last_q;
 (* syn_preserve=1 *)logic[N-1:0]available_nonzero_q;
 logic[N-1:0][7:0]context_epoch;
 logic[N-1:0][31:0]fetch_addr,block_base;
 logic[N-1:0][15:0]fetch_left,emit_left,block_bytes;
 logic[N-1:0][2:0]fetch_blocks,emit_blocks;
 (* syn_preserve=1,syn_keep=1 *)logic[N-1:0][6:0]next_beats;
 logic[N-1:0][6:0]write_ptr,read_ptr;
  logic[N-1:0][7:0]used,available;
  // Mirror used as remaining per-client native capacity.  The scheduler can
  // compare this registered free-space value directly, avoiding the
  // used+next_beats carry chain on the UI critical path.  Both counters are
  // updated from the same events and used remains available for assertions.
  (* syn_preserve=1,syn_keep=1 *)logic[N-1:0][7:0]fetch_free;
 logic[N-1:0][1:0]subword,first_subword;
 wire[N-1:0][255:0]local_data;
 wire[N-1:0]rx_space,rx_valid,rx_take;
 wire[N-1:0][297:0]rx_bus;
 assign idle_n_o=!(|client_active)&&!(|cmd_pending)&&!(|rx_valid)&&!(|s_cmd);
 assign idle_ui_o=!(|context_active)&&!native_pending&&!native_active&&!cq_valid;
 logic native_pending,native_active;
 (* syn_preserve=1 *)logic native_error;
 logic[IDW-1:0]native_owner,fetch_prefer,fetch_choice;
 logic fetch_found;integer fc;
 logic[6:0]native_length /* synthesis syn_useenables = 0 */;
 logic[6:0]native_received,native_start;
 wire receiving=native_active&&nr_valid;
 wire finishing=native_active&&nr_done;
 // Speculate both count outcomes from registered state. Native VALID
 // chooses a precomputed predicate without entering its adder/comparator.
 // Redundant cached count predicates change on the same original edges.
 // DONE/VALID only select registered predicates; no extra issue/output cycle.
 (* syn_preserve=1 *) logic received_bad_idle,received_bad_beat;
 wire[6:0] received_incremented=native_received+7'd1;
 always_ff@(posedge ui_clk or negedge ui_control_n)begin
  if(!ui_control_n)begin received_bad_idle<=0;received_bad_beat<=1;end
  else if(nr_req&&nr_grant)begin
   received_bad_idle<=native_length!=0;
   received_bad_beat<=native_length!=1;
  end else if(native_active&&nr_valid)begin
   received_bad_idle<=received_incremented!=native_length;
   received_bad_beat<=(8'(received_incremented)+8'd1)!=8'(native_length);
  end
 end
 wire native_bad=native_error||nr_error||(nr_valid?received_bad_beat:received_bad_idle);
 assign nr_req=ui_control_n&&native_pending;
 assign nr_addr={execute_addr[31:5],5'b0};
 assign nr_beats={9'd0,native_length};
 // Next cursor is the original winner's successor; mask changes on that edge.
 function automatic logic[N-1:0]owner_mask(input integer target,input integer competitor);
  integer cursor;
  begin
   owner_mask='0;
   for(integer owner=0;owner<N;owner++)begin
    cursor=(owner==N-1)?0:owner+1;
    owner_mask[owner]=(competitor<target)?(cursor<=competitor||cursor>target):
                                                   (cursor<=competitor&&cursor>target);
   end
  end
 endfunction
 // Fetch eligibility is computed once per client; a fixed rotated priority
 // encoder removes runtime integer add/wrap and dynamic indexing from the
 // owner selection path while preserving the original round-robin order.
 wire [N-1:0] fetch_eligible;
 for(genvar fi=0;fi<N;fi++)begin:fetch_eligibility
   assign fetch_eligible[fi]=context_active[fi]&&!bad[fi]&&!fetch_finished[fi]&&fetch_left[fi]!=0&&
    fetch_free[fi]>=8'(next_beats[fi]);
 end
 // Keep the binary owner for the native address/context mux, but expose the
 // scheduler decision as one-hot as well.  The one-hot form is consumed by
 // each per-client credit update so the UI timing cone does not rebuild a
 // binary equality decoder for every client.
 wire [N-1:0] fetch_parallel_grant;
 for(genvar k=0;k<N;k++)begin:fetch_pairwise_priority
  wire[N-1:0]blockers;
  for(genvar j=0;j<N;j++)begin:competitors
   if(j==k)assign blockers[j]=1'b0;
   else begin
    (* syn_preserve=1 *)logic precedes_q;
    localparam [N-1:0] OWNERS=owner_mask(k,j);
    always_ff@(posedge ui_clk or negedge ui_control_n)begin
     if(!ui_control_n)precedes_q<=(j<k);
     else if(finishing)precedes_q<=|(OWNERS&(N'(1)<<native_owner));
    end
    assign blockers[j]=fetch_eligible[j]&&precedes_q;
   end
  end
  assign fetch_parallel_grant[k]=fetch_eligible[k]&&!(|blockers);
 end
 wire[N:0]fetch_pick_onehot={|fetch_parallel_grant,fetch_parallel_grant};
 wire [N-1:0] fetch_grant=fetch_pick_onehot[N-1:0];
 assign fetch_found=fetch_pick_onehot[N];
 function automatic logic [IDW-1:0] encode_fetch(input logic [N-1:0] grant);
  begin
   case(grant)
    6'b000001: encode_fetch=3'd0;
    6'b000010: encode_fetch=3'd1;
    6'b000100: encode_fetch=3'd2;
    6'b001000: encode_fetch=3'd3;
    6'b010000: encode_fetch=3'd4;
    6'b100000: encode_fetch=3'd5;
    default: encode_fetch=3'd0;
   endcase
  end
 endfunction
 assign fetch_choice=encode_fetch(fetch_grant);
  // The scheduler already produces a one-hot grant. Select the complete
  // owner context from that grant directly so the UI critical path does not
  // pass through binary encode followed by a second dynamic array mux.
  logic[31:0]selected_fetch_addr,selected_block_base;
  logic[15:0]selected_fetch_left,selected_block_bytes;
  logic[2:0]selected_fetch_blocks;
  logic[6:0]selected_next_beats,selected_write_ptr;
  logic selected_quad;
  always_comb begin
   selected_fetch_addr='0;selected_block_base='0;
   selected_fetch_left='0;selected_block_bytes='0;
   selected_fetch_blocks='0;selected_next_beats='0;selected_write_ptr='0;
   selected_quad=1'b0;
   for(integer k=0;k<N;k++)begin
    selected_fetch_addr=selected_fetch_addr|({32{fetch_grant[k]}}&fetch_addr[k]);
    selected_block_base=selected_block_base|({32{fetch_grant[k]}}&block_base[k]);
    selected_fetch_left=selected_fetch_left|({16{fetch_grant[k]}}&fetch_left[k]);
    selected_block_bytes=selected_block_bytes|({16{fetch_grant[k]}}&block_bytes[k]);
    selected_fetch_blocks=selected_fetch_blocks|({3{fetch_grant[k]}}&fetch_blocks[k]);
    selected_next_beats=selected_next_beats|({7{fetch_grant[k]}}&next_beats[k]);
    selected_write_ptr=selected_write_ptr|({7{fetch_grant[k]}}&write_ptr[k]);
    selected_quad=selected_quad|({1{fetch_grant[k]}}&quad[k]);
   end
  end
 // Snapshot the complete owner-dependent execution context on selection.
 // Preparation runs while pending/active; true Done still controls publication
 // and descriptor retirement. No native issue or response stage is added.
 logic[31:0]execute_addr,execute_base,prepared_addr;
 logic[15:0]execute_left,execute_block_bytes,prepared_left;
 logic[2:0]execute_blocks;
 logic execute_quad,prepared_block,prepare_valid;
 wire[31:0]fetch_capacity=(32'(native_length)<<5)-32'(execute_addr[4:0]);
 wire[15:0]fetch_bytes=32'(execute_left)<fetch_capacity?execute_left:16'(fetch_capacity);
 wire calc_next_block=(32'(execute_left)<=fetch_capacity)&&execute_blocks>1;
 wire[31:0]calc_addr_base=calc_next_block?execute_base:execute_addr;
 wire[31:0]calc_addr_increment=calc_next_block?32'd4096:32'(fetch_bytes);
 wire[31:0]calc_addr=calc_addr_base+calc_addr_increment;
 wire[15:0]calc_left=calc_next_block?execute_block_bytes:execute_left-fetch_bytes;
 wire next_block=prepared_block;
 wire[31:0]updated_addr=prepared_addr;
 wire[15:0]updated_left=prepared_left;
 wire[31:0]command_physical_addr=(VIDEO_CLIENT0&&cmd_id==0)?command_addr:32'h10000000+command_addr;
 wire[31:0]math_addr=finishing?prepared_addr:command_physical_addr;
 wire[15:0]math_left=finishing?prepared_left:command_bytes;
 wire math_quad=finishing?execute_quad:cmd_quad;
 wire[IDW-1:0]math_client=finishing?native_owner:cmd_id;
 function automatic[6:0]chunk(input[31:0]a,input[15:0]n,input[6:0]cap);
  logic[11:0]low_sum;logic[7:0]total,pageleft,lim;
  begin
   // n>=2048 always reaches the maximum64-beat limit. Otherwise
   // the exact rounded sum needs only12 bits, including the two carries.
   low_sum={1'b0,n[10:0]}+12'(a[4:0])+12'd31;
   total=(|n[15:11])?8'd64:{1'b0,low_sum[11:5]};
   pageleft=8'd128-{1'b0,a[11:5]};lim={1'b0,cap};
   if(pageleft<lim)lim=pageleft;
   if(total>lim)total=lim;
   return total[6:0];
  end
 endfunction
 // S45: per-client native cap; true Done, credit and 4KiB split retained.
 wire[6:0]math_cap=math_quad?7'd64:7'd32;
 wire[6:0]math_beats=finishing?chunk(prepared_addr,prepared_left,execute_quad?7'd64:7'd32):cq_payload[IDW+61+:7];
 // For accepted shapes: address<2^28, blocks1..4. Last-block
 // end dominates first-block end, and the entire exact sum fits29 bits.
 // Existing high-address/invalid-block predicates retain all illegal errors.
 wire[2:0]command_block_offset=cmd_blocks-3'd1;
 wire[28:0]command_last_end={1'b0,command_addr[27:0]}+29'(command_bytes)+{14'd0,command_block_offset,12'd0};
 wire command_bad=command_bytes==0||command_addr[2:0]!=0||command_addr[31:28]!=0||
  cmd_blocks==0||cmd_blocks>4||command_last_end>29'h10000000||
  (cmd_blocks>1&&(!cmd_wide||command_bytes[3:0]!=0||command_bytes>4096))||
  (cmd_wide&&command_addr[3:0]!=0)||(cmd_quad&&(!cmd_wide||command_addr[4:0]!=0||!ARRIVAL[cmd_id]));
 assign cq_take=ui_control_n&&cq_valid&&cmd_id<N&&!context_active[cmd_id]&&!finishing;

  logic[IDW-1:0]emit_prefer,emit_choice;
  logic emit_found;integer ec;
  wire[N-1:0]descriptor_last,release_word,emit_eligible;
  // Keep the context-register enable cone local to each client.  The
  // selected output payload still uses emit_choice; these per-client values
  // only remove the dynamic quad/wide mux from the UI-domain state updates.
  wire[N-1:0][31:0]emit_step_client;
  wire[N-1:0][31:0]emit_keep_client;
  wire[N-1:0]emit_last_client;
  wire[N-1:0]emit_error_client;
  wire[N-1:0]emit_grant;
 for(genvar i=0;i<N;i++)begin:clients
  localparam D=ARRIVAL[i]?128:32;
  localparam AW=ARRIVAL[i]?7:5;
  localparam RB=ARRIVAL[i]?256:128,RK=RB/8;
  localparam COMPACT=1'b1,KW=$clog2(RK+1),EK=COMPACT?KW:RK;
  (* syn_ramstyle="lut_ram" *)logic[255:0]payload[0:D-1];
  wire[RB+EK+9:0]rx_payload;
   wire put=emit_grant[i];
   wire[31:0]step=quad[i]?32'd32:wide[i]?32'd16:32'd8;
   assign emit_step_client[i]=step;
  assign local_data[i]=payload[read_ptr[i][AW-1:0]]>>(subword[i]*64);
  assign descriptor_last[i]=descriptor_last_q[i];
  assign release_word[i]=!bad[i]&&(emit_left[i]<=step||3'(subword[i])+(quad[i]?3'd4:wide[i]?3'd2:3'd1)>=4);
   // A normal context is live exactly while it owns response credit; an
   // invalid context owns only the single error beat.  The final beat clears
   // bad below, so context_active need not sit on the arbitration cone.
   assign emit_eligible[i]=rx_space[i]&&!(ARRIVAL[i]&&finishing&&native_owner==i&&native_bad)&&(bad[i]||
    (available_nonzero_q[i]&&(!descriptor_last_q[i]||fetch_finished[i])));
   assign emit_last_client[i]=bad[i]||descriptor_last_q[i];
   // Thermometer mask: byte b is present iff b<left and b<step.
   // This preserves zero-length and bad-context masks without a barrel shift.
   for(genvar b=0;b<32;b++)begin:keep_bytes
    assign emit_keep_client[i][b]=!bad[i]&&(emit_left[i]>16'(b))&&
     ((b<8)||((b<16)&&wide[i])||quad[i]);
   end
   assign emit_error_client[i]=bad[i]||context_error[i];
  wire[RK-1:0]rx_keep;
  wire[EK-1:0]tx_keep;
  if(COMPACT)begin:compact_keep
  wire[KW-1:0]limit_keep=RK==16?
   ((quad[i]||wide[i])?KW'(16):KW'(8)):
   (quad[i]?KW'(32):wide[i]?KW'(16):KW'(8));
  wire[KW-1:0]keep_count=bad[i]?KW'(0):
   ((|emit_left[i][15:KW])||emit_left[i][KW-1:0]>=limit_keep?
    limit_keep:emit_left[i][KW-1:0]);
  wire[KW-1:0]rx_code=rx_payload[RB+:KW];
  assign tx_keep=keep_count;
  for(genvar b=0;b<RK;b++)begin:decode
   assign rx_keep[b]=rx_code>KW'(b);
  end
  end else begin:original_keep
   assign tx_keep=RK'(emit_keep_client[i]);
   assign rx_keep=rx_payload[RB+:RK];
  end
  wire[7:0]rx_epoch=rx_payload[RB+EK+2+:8];
  wire[RB-1:0]rx_data=rx_payload[0+:RB];
  assign rx_bus[i]=298'({rx_epoch,rx_payload[RB+EK+1],rx_payload[RB+EK],rx_keep,rx_data});
  assign s_valid[i]=client_active[i]&&rx_valid[i];
  assign s_data[i]=256'(rx_data)^256'(resource_fault_data);assign s_keep[i]=32'(rx_keep);
  assign s_last[i]=rx_payload[RB+EK];
  assign s_error[i]=sticky_error[i]||(s_valid[i]&&(rx_payload[RB+EK+1]||rx_epoch!=active_epoch[i]));
  assign rx_take[i]=client_active[i]&&s_ready[i];
  assign s_cmd_ready[i]=rst_n&&!client_active[i]&&!cmd_pending[i]&&!resource_fault_control;
  always_ff@(posedge ui_clk)if(receiving&&native_owner==i)payload[write_ptr[i][AW-1:0]]<=nr_data;
  axi_cdc_channel #(.WIDTH(RB+EK+10),.FIFO_ADDR_WIDTH(5)) response_cdc(
   .wr_clk_i(ui_clk),.wr_rst_n_i(ui_local_n[i]),.wr_valid_i(put),.wr_ready_o(rx_space[i]),
   // Payload remains local: sharing the scheduler does not require a wide
   // central data crossbar. put implies emit_choice==i on this exact edge.
   .wr_payload_i({context_epoch[i],emit_error_client[i],emit_last_client[i],tx_keep,bad[i]?{RB{1'b0}}:RB'(local_data[i])}),
   .rd_clk_i(clk),.rd_rst_n_i(rst_n),.rd_valid_o(rx_valid[i]),.rd_ready_i(rx_take[i]),.rd_payload_o(rx_payload),.rd_empty_o());
 end
 // Fixed-N rotated priority avoids the integer add/wrap/index cone in the
 // emit scheduler. The case order is exactly the original round-robin
 // order (emit_prefer, then successive clients with wrap at client 5).
  // Return a one-hot grant directly.  The old binary choice is still
  // reconstructed for the output payload path, but UI state updates consume
  // this grant without a per-client choice comparator.
  wire [N-1:0] emit_parallel_grant;
 for(genvar k=0;k<N;k++)begin:emit_pairwise_priority
  wire[N-1:0]blockers;
  for(genvar j=0;j<N;j++)begin:competitors
   if(j==k)assign blockers[j]=1'b0;
   else begin
    (* syn_preserve=1 *)logic precedes_q;
    localparam [N-1:0] OWNERS=owner_mask(k,j);
    always_ff@(posedge ui_clk or negedge ui_control_n)begin
     if(!ui_control_n)precedes_q<=(j<k);
     else if(emit_found)precedes_q<=|(emit_grant&OWNERS);
    end
    assign blockers[j]=emit_eligible[j]&&precedes_q;
   end
  end
  assign emit_parallel_grant[k]=emit_eligible[k]&&!(|blockers);
 end
 wire[N:0]emit_pick_static={|emit_parallel_grant,emit_parallel_grant};
  assign emit_found=emit_pick_static[N];
  assign emit_grant=emit_pick_static[N-1:0];
  function automatic logic [IDW-1:0] encode_emit(input logic [N-1:0] grant);
   begin
    case(grant)
     6'b000001: encode_emit=3'd0;
     6'b000010: encode_emit=3'd1;
     6'b000100: encode_emit=3'd2;
     6'b001000: encode_emit=3'd3;
     6'b010000: encode_emit=3'd4;
     6'b100000: encode_emit=3'd5;
     default: encode_emit=3'd0;
    endcase
   end
  endfunction
  assign emit_choice=encode_emit(emit_grant);
 

 always_ff@(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   client_active<=0;cmd_pending<=0;epoch<=0;
`ifndef SYNTHESIS
 if($test$plusargs("POISON_RESET"))active_epoch<=$test$plusargs("POISON_ALT")?'1:'h5a5a5a5a;
`endif
 
`ifndef SYNTHESIS
 if($test$plusargs("POISON_RESET"))client_quad<=$test$plusargs("POISON_ALT")?'1:'h5a5a5a5a;
`endif
 
`ifndef SYNTHESIS
 if($test$plusargs("POISON_RESET"))client_wide<=$test$plusargs("POISON_ALT")?'1:'h5a5a5a5a;
`endif
 sticky_error<=0;
`ifndef SYNTHESIS
 if($test$plusargs("POISON_RESET"))cmd_slot<=$test$plusargs("POISON_ALT")?'1:'h5a5a5a5a;
`endif
 command_prefer<=0;
  end else begin
   if(command_found&&cq_space)begin cmd_pending[command_choice]<=0;command_prefer<=command_choice==N-1?0:command_choice+1'b1;end
   for(integer i=0;i<N;i++)begin
    if(s_cmd[i]&&s_cmd_ready[i])begin
     client_active[i]<=1;cmd_pending[i]<=1;epoch[i]<=epoch[i]+1'b1;active_epoch[i]<=epoch[i]+1'b1;
     client_quad[i]<=s_quad[i];client_wide[i]<=s_wide[i];
     cmd_slot[i]<={IDW'(i),8'(epoch[i]+1'b1),s_blocks[i],s_quad[i],s_wide[i],s_addr[i],s_bytes[i]};
    end
    if(s_valid[i])begin
     if(s_error[i])sticky_error[i]<=1;
     if(s_ready[i]&&s_last[i])client_active[i]<=0;
    end
   end
  end
 end
 function automatic logic[15:0]emit_subtract(input logic[15:0]value,step);
  emit_subtract=value-step;
 endfunction
 // Per-client register groups retain the original edge priorities. Constant
 // client indices keep response state and credit updates local to their RAM.
 for(genvar i=0;i<N;i++)begin:context_registers
  (* syn_keep=1 *)wire[15:0]emit_decremented=emit_subtract(emit_left[i],16'(emit_step_client[i]));
  wire publish_event=ARRIVAL[i]?receiving&&native_owner==i:finishing&&native_owner==i;
  wire reserve_event=!native_active&&!native_pending&&fetch_grant[i];
  wire release_event=emit_grant[i]&&release_word[i];
  wire[7:0]publication=ARRIVAL[i]?8'd1:8'(native_length);
  wire[7:0]available_published=available[i]+publication;
  wire nonzero_after_publish=release_event?(available_published!=8'd1):(|available_published);
  wire nonzero_after_release=available[i]!=8'd1;
  wire[7:0]available_delta=publish_event?(release_event?publication-8'd1:publication):8'hff;
  wire[7:0]used_delta=reserve_event?(release_event?8'(next_beats[i])-8'd1:8'(next_beats[i])):8'hff;
  always_ff@(posedge ui_clk or negedge ui_local_n[i])begin
   if(!ui_local_n[i])begin
    context_active[i]<=0;quad[i]<=0;wide[i]<=0;bad[i]<=0;descriptor_last_q[i]<=0;fetch_finished[i]<=0;context_error[i]<=0;context_epoch[i]<=0;
    fetch_addr[i]<=0;block_base[i]<=0;fetch_left[i]<=0;emit_left[i]<=0;block_bytes[i]<=0;fetch_blocks[i]<=0;emit_blocks[i]<=0;
     next_beats[i]<=0;write_ptr[i]<=0;read_ptr[i]<=0;used[i]<=0;available[i]<=0;available_nonzero_q[i]<=0;fetch_free[i]<=ARRIVAL[i]?8'd128:8'd32;subword[i]<=0;first_subword[i]<=0;
   end else begin
    if(publish_event||release_event)begin
     available[i]<=available[i]+available_delta;
     // Cache only the predicate on the exact original publication/release edge.
     available_nonzero_q[i]<=publish_event?nonzero_after_publish:nonzero_after_release;
    end
    if(reserve_event||release_event)begin
     used[i]<=used[i]+used_delta;
     fetch_free[i]<=fetch_free[i]-used_delta;
    end
    if(cq_take&&cmd_id==i)begin
     context_active[i]<=1;quad[i]<=cmd_quad;wide[i]<=cmd_wide;bad[i]<=command_bad;
     descriptor_last_q[i]<=!command_bad&&cmd_blocks==3'd1&&command_bytes<=(cmd_quad?16'd32:cmd_wide?16'd16:16'd8);
     context_error[i]<=0;fetch_finished[i]<=0;context_epoch[i]<=cmd_epoch;
     fetch_addr[i]<=math_addr;block_base[i]<=math_addr;fetch_left[i]<=command_bytes;
     emit_left[i]<=command_bytes;block_bytes[i]<=command_bytes;fetch_blocks[i]<=cmd_blocks;emit_blocks[i]<=cmd_blocks;
     next_beats[i]<=math_beats;write_ptr[i]<=0;read_ptr[i]<=0;used[i]<=0;available[i]<=0;available_nonzero_q[i]<=0;fetch_free[i]<=ARRIVAL[i]?8'd128:8'd32;
     subword[i]<=command_addr[4:3];first_subword[i]<=command_addr[4:3];
    end
    if(receiving&&native_owner==i)write_ptr[i]<=(write_ptr[i]+1'b1)&(ARRIVAL[i]?7'h7f:7'h1f);
    if(finishing&&native_owner==i)begin
     write_ptr[i]<=(native_start+native_length)&(ARRIVAL[i]?7'h7f:7'h1f);
     if(native_bad)begin context_error[i]<=1;if(ARRIVAL[i])bad[i]<=1;end
     fetch_addr[i]<=prepared_addr;fetch_left[i]<=prepared_left;next_beats[i]<=math_beats;
     if(prepared_block)begin block_base[i]<=prepared_addr;fetch_blocks[i]<=fetch_blocks[i]-1'b1;end
     else if(prepared_left==0)fetch_finished[i]<=1;
    end
    if(emit_grant[i])begin
     if(release_word[i])read_ptr[i]<=(read_ptr[i]+1'b1)&(ARRIVAL[i]?7'h7f:7'h1f);
       if(emit_last_client[i])begin context_active[i]<=0;descriptor_last_q[i]<=0;if(bad[i])begin bad[i]<=0;used[i]<=0;available[i]<=0;available_nonzero_q[i]<=0;fetch_free[i]<=ARRIVAL[i]?8'd128:8'd32;end end
      else if(32'(emit_left[i])<=emit_step_client[i])begin
      emit_left[i]<=block_bytes[i];emit_blocks[i]<=emit_blocks[i]-1'b1;subword[i]<=first_subword[i];
      descriptor_last_q[i]<=(emit_blocks[i]==3'd2)&&(block_bytes[i]<=16'(emit_step_client[i]));
     end else begin
      emit_left[i]<=emit_decremented;
      subword[i]<=release_word[i]?0:2'(3'(subword[i])+(quad[i]?3'd4:wide[i]?3'd2:3'd1));
      descriptor_last_q[i]<=(emit_blocks[i]==3'd1)&&(emit_left[i]<=(16'(emit_step_client[i])<<1));
     end
    end
   end
  end
 end
 always_ff@(posedge ui_clk or negedge ui_control_n)begin
  if(!ui_control_n)begin
   native_pending<=0;native_active<=0;native_error<=0;native_owner<=0;native_length<=0;native_received<=0;native_start<=0;fetch_prefer<=0;emit_prefer<=0;
   execute_addr<=0;execute_base<=0;execute_left<=0;execute_block_bytes<=0;execute_blocks<=0;execute_quad<=0;
   prepared_addr<=0;prepared_left<=0;prepared_block<=0;prepare_valid<=0;
  end else begin
   if(native_pending||native_active)begin
    prepared_addr<=calc_addr;prepared_left<=calc_left;prepared_block<=calc_next_block;prepare_valid<=1;
   end
   // Idle payload is speculative; native_pending still qualifies every request.
   // Capturing while idle removes eligibility from the wide register CE cone.
   if(!native_active&&!native_pending)begin
     native_received<=0;
     execute_addr<=selected_fetch_addr;execute_base<=selected_block_base;
     execute_left<=selected_fetch_left;execute_block_bytes<=selected_block_bytes;
     execute_blocks<=selected_fetch_blocks;execute_quad<=selected_quad;
   end
   if(!native_active&&!native_pending&&fetch_found)begin
     native_pending<=1;native_owner<=fetch_choice;native_length<=selected_next_beats;native_start<=selected_write_ptr;native_error<=0;
     prepare_valid<=0;
   end
   if(nr_req&&nr_grant)begin native_pending<=0;native_active<=1;end
   if(native_active)begin
    if(nr_error)native_error<=1;
    if(nr_valid)native_received<=native_received+1'b1;
    if(nr_done)begin native_active<=0;fetch_prefer<=native_owner==N-1?0:native_owner+1'b1;end
   end
   if(emit_found)emit_prefer<=emit_choice==N-1?0:emit_choice+1'b1;
  end
 end
`ifndef SYNTHESIS
 always@(posedge ui_clk)if(ui_rst_n)begin
  for(integer i=0;i<N;i++)begin
   if(used[i]>(ARRIVAL[i]?128:32)||available[i]>used[i])$fatal(1,"ARCH43 credit id=%0d used=%0d available=%0d",i,used[i],available[i]);
   if(emit_found&&emit_choice==i&&!bad[i]&&available[i]==0)$fatal(1,"ARCH43 unpublished read");
   if(receiving&&native_owner==i&&emit_found&&emit_choice==i&&write_ptr[i]==read_ptr[i])$fatal(1,"ARCH43 RAM alias");
  end
  if(finishing&&!prepare_valid)$fatal(1,"ARCH44 unprepared Done");
  if(receiving&&native_received>=native_length)$fatal(1,"ARCH43 extra native beat");
  if(nr_req&&(nr_beats==0||nr_beats>64||nr_addr[4:0]!=0||32'(nr_addr[11:0])+32'(nr_beats)*32>4096))$fatal(1,"ARCH43 native request bounds");
 end
`endif
`ifndef SYNTHESIS
 logic[N-1:0]p217_command_initialized=0,p217_context_initialized=0;
 logic p217_execute_initialized=0;
 integer p217_command_reads=0,p217_context_reads=0,p217_execute_reads=0;
 always_ff@(posedge clk or negedge rst_n)begin
  if(!rst_n)p217_command_initialized<=0;
  else begin
   for(integer i=0;i<N;i++)if(s_cmd[i]&&s_cmd_ready[i])p217_command_initialized[i]<=1;
   if(command_found&&cq_space)begin
    if(!p217_command_initialized[command_choice])$fatal(1,"P217_COMMAND_BEFORE_WRITE");
    p217_command_reads++;
   end
   for(integer i=0;i<N;i++)if(s_valid[i]&&!p217_command_initialized[i])$fatal(1,"P217_EPOCH_BEFORE_WRITE");
  end
 end
 for(genvar i=0;i<N;i++)begin:p217_context_proof
  always_ff@(posedge ui_clk or negedge ui_local_n[i])begin
   if(!ui_local_n[i])p217_context_initialized[i]<=0;
   else begin
    if(cq_take&&cmd_id==i)p217_context_initialized[i]<=1;
    if(fetch_grant[i]||emit_grant[i])begin
     if(!p217_context_initialized[i])$fatal(1,"P217_CONTEXT_BEFORE_WRITE");
    end
   end
  end
 end
 always_ff@(posedge ui_clk or negedge ui_control_n)begin
  if(!ui_control_n)p217_execute_initialized<=0;
  else begin
   if(!native_active&&!native_pending&&fetch_found)p217_execute_initialized<=1;
   if(native_pending||native_active)begin
    if(!p217_execute_initialized)$fatal(1,"P217_EXECUTE_BEFORE_WRITE");
    p217_execute_reads++;
   end
   if(fetch_found||emit_found)p217_context_reads++;
  end
 end
`endif

endmodule

module p125_tagged_read_client #(
 parameter [31:0] DDR_LOCAL_BASE = 32'h10000000,
 parameter ARRIVAL_FRONTIER=0,
 parameter ALLOW_READ256=0,localparam RB=ALLOW_READ256?256:128,RK=RB/8
)(
 output wire tr_cmd,
 input wire tr_cmd_ready,
 output wire[31:0]tr_addr,
 output wire[15:0]tr_bytes,
 output wire[2:0]tr_blocks,
 output wire tr_wide,
 output wire tr_quad,
 input wire tr_valid,
 output wire tr_take,
 input wire[255:0]tr_data,
 input wire[31:0]tr_keep,
 input wire tr_last,
 input wire tr_error,

 input wire clk,rst_n,ui_clk,ui_rst_n,clear_error_i,
 input wire[2:0]rd_blocks_i,
 input wire rd_cmd_valid_i,output wire rd_cmd_ready_o,input wire rd_wide_i,
 input wire [31:0] rd_addr_i,input wire [15:0] rd_bytes_i,
 output wire rd_valid_o,input wire rd_ready_i,output wire [63:0] rd_data_o,
 output wire [7:0] rd_keep_o,output wire rd_last_o,rd_error_o,
 output wire rd128_valid_o,input wire rd128_ready_i,output wire[127:0]rd128_data_o,output wire[15:0]rd128_keep_o,
 input wire rd256_i,output wire rd256_valid_o,input wire rd256_ready_i,
 output wire[255:0]rd256_data_o,output wire[31:0]rd256_keep_o,
 input wire wr_compact_i,wr_wide_i,
 input wire wr_cmd_valid_i,output wire wr_cmd_ready_o,
 input wire [31:0] wr_addr_i,input wire [15:0] wr_bytes_i,
 input wire wr_valid_i,output wire wr_ready_o,input wire [127:0] wr_data_i,
 input wire [15:0] wr_keep_i,input wire wr_last_i,
 output wire wr_error_o,fenced_o,busy_o,output reg bus_error_o,
 input wire bg_start_i,input wire [31:0] bg_addr_i,bg_words_i,
 output reg bg_busy_o,output reg [31:0] rd_bytes_count_o,wr_bytes_count_o,
 output wire [31:0] pending_b_o,
 output wire nw_req_o,input wire nw_grant_i,output wire [31:0] nw_addr_o,
 output wire [15:0] nw_beats_o,output wire [255:0] nw_data_o,
 output wire [31:0] nw_strb_o,input wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i,
 output wire nr_req_o,input wire nr_grant_i,output wire [31:0] nr_addr_o,
 output wire [15:0] nr_beats_o,input wire [255:0] nr_data_i,
 input wire nr_valid_i,nr_done_i,nr_error_i
);

 reg ra,read_wide,read_quad;
 assign tr_cmd=rd_cmd_valid_i;assign rd_cmd_ready_o=tr_cmd_ready;
 assign tr_addr=rd_addr_i;assign tr_bytes=rd_bytes_i;assign tr_blocks=rd_blocks_i;
 assign tr_wide=rd_wide_i;assign tr_quad=ALLOW_READ256!=0&&rd256_i;
 assign tr_take=read_quad?rd256_ready_i:read_wide?rd128_ready_i:rd_ready_i;
 assign rd_valid_o=ra&&tr_valid&&!read_wide&&!read_quad;
 assign rd128_valid_o=ra&&tr_valid&&read_wide&&!read_quad;
 assign rd256_valid_o=ra&&tr_valid&&read_quad;
 assign rd_data_o=tr_data[63:0];assign rd_keep_o=tr_keep[7:0];
 assign rd128_data_o=tr_data[127:0];assign rd128_keep_o=tr_keep[15:0];
 assign rd256_data_o=tr_data;assign rd256_keep_o=tr_keep;
 assign rd_last_o=tr_last;assign rd_error_o=tr_error;
 always@(posedge clk or negedge rst_n)begin
  if(!rst_n)begin ra<=0;read_wide<=0;read_quad<=0;end
  else begin
   if(tr_cmd&&tr_cmd_ready)begin ra<=1;read_wide<=rd_wide_i;read_quad<=ALLOW_READ256!=0&&rd256_i;end
   if(ra&&tr_valid&&tr_take&&tr_last)ra<=0;
  end
 end
 assign wr_cmd_ready_o=0;assign wr_ready_o=0;assign wr_error_o=0;assign fenced_o=!ra;assign busy_o=ra;
 assign bus_error_o=tr_error;assign bg_busy_o=0;assign rd_bytes_count_o=0;assign wr_bytes_count_o=0;assign pending_b_o=0;
 assign nw_req_o=0;assign nw_addr_o=0;assign nw_beats_o=0;assign nw_data_o=0;assign nw_strb_o=0;
 assign nr_req_o=0;assign nr_addr_o=0;assign nr_beats_o=0;
endmodule


