// Early resident two-chain fabric resource screen; full74/CPU bridge absent.
module p125_graph74_fabric(
 output wire[4:0]tr_cmd,
 input wire[4:0]tr_cmd_ready,
 output wire[4:0][31:0]tr_addr,
 output wire[4:0][15:0]tr_bytes,
 output wire[4:0][2:0]tr_blocks,
 output wire[4:0]tr_wide,
 output wire[4:0]tr_quad,
 input wire[4:0]tr_valid,
 output wire[4:0]tr_take,
 input wire[4:0][255:0]tr_data,
 input wire[4:0][31:0]tr_keep,
 input wire[4:0]tr_last,
 input wire[4:0]tr_error,

 input logic clk,
 input logic rst_n,
 input logic ui_clk,
 input logic ui_rst_n,
 input logic op0_ack,
 output logic op0_visible,
 output logic op1_visible,
 output logic protocol_error,
 output logic[63:0] useful_products,
 output logic[10:0] products,
 output logic nr_req,
 input logic nr_grant,
 output logic[31:0] nr_addr,
 output logic[15:0] nr_beats,
 input logic[255:0] nr_data,
 input logic nr_valid,
 input logic nr_done,
 input logic nr_error,
 output logic nw_req,
 input logic nw_grant,
 output logic[31:0] nw_addr,
 output logic[15:0] nw_beats,
 output logic[255:0] nw_data,
 output logic[31:0] nw_strb,
 input logic nw_take,
 input logic nw_done,
 input logic nw_error,
 input logic nw_pending_b,
 input logic submit_valid,input logic[6:0]submit_op,output logic submit_ready,
 input logic general_ack,output logic general_visible,output logic[6:0]general_op,
 output logic[63:0]general_products,op0_products,op1_products,
 output logic p31_visible,
 output logic[31:0]p31_source_bytes,
 output logic[1:0][31:0]p31_loaded_bytes,
 output logic[1:0] p31_m_valid,

 output logic[1:0][1023:0] p31_m_raw,
 output logic[1:0][255:0] p31_m_quant,
 output logic[1:0][255:0] p31_m_activated,
 output logic[1:0][31:0] p31_m_mask,
 output logic[1:0][23:0] p31_m_tag,
 output logic[3:0] p31_mirror_valid,

 output logic[511:0] p31_mirror_data,
 output logic[63:0] p31_mirror_index,
 output logic p31_protocol_error,
 output logic[1:0] p31_done,
 output logic[63:0] p31_useful_products,
 output logic[10:0] p31_products
);

 // The one array broadcasts the same raw bus to all owners. Only owner0
 // (prefix RGB) or owner2/3 (runtime) can assert valid on an edge.
 wire[1:0][1023:0]transform_bias;
 wire[1:0][4:0]transform_shift;
 wire[1:0][1:0]transform_activation;
 wire[1055:0]transform_sum;
 wire[255:0]transform_quant,transform_activated;
 wire transform_owner=|sa_outValid[3:2];
 p125_post_transform #(.LANES(32)) shared_post_arithmetic(
  .s_raw(sa_outData[0]),.s_bias(transform_bias[transform_owner]),
  .s_shift(transform_shift[transform_owner]),.s_activation(transform_activation[transform_owner]),
  .m_sum(transform_sum),.m_quant(transform_quant),.m_activated(transform_activated));
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(!$onehot0(sa_outValid)||sa_outValid[1])
   $fatal(1,"shared transform owner exclusivity violated");
  if(|sa_outValid)begin
   if(sa_outData[0]!==sa_outData[2]||sa_outData[0]!==sa_outData[3])
    $fatal(1,"shared array raw broadcast premise violated");
  end
 end
`endif

 wire prefix_runtime_phase=!op1_visible;
 logic prefix_runtime_configured;wire prefix_runtime_read;
 always_ff@(posedge clk)begin
  if(!rst_n)prefix_runtime_configured<=0;
  else if(prefix_runtime_phase&&!prefix_runtime_configured&&f_cfg_ready[1])prefix_runtime_configured<=1;
 end
 wire p_rt_enable;
 wire p_rt_retire_credit;
 wire p_rt_s_valid;
 wire p_rt_s_ready;
 wire[511:0] p_rt_s_data;
 wire[15:0] p_rt_s_tile;
 wire[15:0] p_rt_s_group;
 wire[6:0] p_rt_s_row;
 wire[6:0] p_rt_s_count;
 wire p_rt_w_valid;
 wire[7:0] p_rt_w_addr;
 wire[255:0] p_rt_w_data;
 wire[1:0] p_rt_w_part_mask;
 wire p_rt_bias_valid;
 wire[7:0] p_rt_bias_addr;
 wire[31:0] p_rt_bias_data;
 wire p_rt_m_valid;
 wire p_rt_m_ready;
 wire[1023:0] p_rt_m_raw;
 wire[255:0] p_rt_m_quant;
 wire[255:0] p_rt_m_activated;
 wire[31:0] p_rt_m_mask;
 wire[23:0] p_rt_m_tag;
 wire p_rt_done;
 wire p_rt_protocol_error;
 wire p_rt_read;
 wire p_rt_feed;
 wire[15:0] p_rt_next_tag;

 // One physical writer; phase ownership remains locked until real Fence ACK.
 wire[1:0]sw_phase=!op1_visible?2'd0:generic_desired?2'd1:2'd2;
 wire[2:0]sw_valid,sw_ready,sw_fence,sw_flush,sw_ack,sw_ack_error;
 wire[2:0][7:0]sw_epoch,sw_ack_epoch;
 wire[2:0][1:0]sw_owner;wire[2:0][31:0]sw_addr,sw_strb;
 wire[2:0][255:0]sw_data;wire[5:0][31:0]sw_total_stats;
 logic sw_active,sw_fence_queued,sw_control_error;
 logic[1:0]sw_locked_owner;logic[7:0]sw_fence_epoch;
 wire[1:0]sw_selected=sw_active?sw_locked_owner:sw_phase;
 wire sw_input_ready,sw_output_valid,sw_output_error,sw_physical_error;
 // BEGIN ARCH49_WRITER_ERROR_CDC
 // The writer's sticky flag belongs to ui_clk. Fence error/epoch continues
 // through the original ACK FIFO; this level crossing serves NPU status only.
 wire sw_physical_error_ui;
 (* PAP_ASYNC_REG=1, syn_preserve=1 *) logic sw_error_meta,sw_error_sync;
 always_ff@(posedge clk or negedge rst_n)begin
  if(!rst_n)begin sw_error_meta<=0;sw_error_sync<=0;end
  else begin sw_error_meta<=sw_physical_error_ui;sw_error_sync<=sw_error_meta;end
 end
 assign sw_physical_error=sw_error_sync;
 // END ARCH49_WRITER_ERROR_CDC
 wire[7:0]sw_output_epoch;
 for(genvar sw=0;sw<3;sw++)begin:shared_writer_returns
  assign sw_ready[sw]=sw_selected==sw&&sw_input_ready;
  assign sw_ack[sw]=sw_output_valid&&sw_locked_owner==sw;
  assign sw_ack_epoch[sw]=sw_output_epoch;
  assign sw_ack_error[sw]=sw_ack[sw]&&sw_output_error;
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   sw_active<=0;sw_fence_queued<=0;sw_control_error<=0;
   sw_locked_owner<=0;sw_fence_epoch<=0;
  end else begin
   if(sw_active&&sw_phase!=sw_locked_owner)sw_control_error<=1;
   if((sw_valid&~(3'b001<<sw_selected))!=0)sw_control_error<=1;
   if(sw_output_valid)begin
    if(!sw_active||!sw_fence_queued||sw_output_epoch!=sw_fence_epoch)
     sw_control_error<=1;
    sw_active<=0;sw_fence_queued<=0;
   end
   if(sw_valid[sw_selected]&&sw_input_ready)begin
    if(sw_fence_queued)sw_control_error<=1;
    if(!sw_active)begin sw_active<=1;sw_locked_owner<=sw_selected;end
    if(sw_fence[sw_selected])begin sw_fence_queued<=1;sw_fence_epoch<=sw_epoch[sw_selected];end
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&sw_control_error)
  $fatal(1,"shared writer phase/Fence ownership violation");
`endif

 wire[3:0]packet_we,packet_re;wire[3:0][9:0]packet_wa,packet_ra;
 wire[3:0][255:0]packet_wd,packet_rd;
 wire[4:0]retire_lwe,retire_hwe,retire_re;
 wire[4:0][1:0]retire_select;
 wire[4:0][8:0]retire_wa,retire_ra;
 wire[4:0][3:0][65:0]retire_wd,retire_lrd,retire_hrd;
 wire retire_storage_error;
 p125_retirement_storage_pool retirement_storage(.clk,.rst_n,
  .phase(op1_visible?(chain_mode?2'd2:2'd1):2'd0),
  .s_lwe(retire_lwe),.s_hwe(retire_hwe),.s_re(retire_re),
  .s_wa(retire_wa),.s_ra(retire_ra),.s_select(retire_select),.s_wd(retire_wd),
  .s_lrd(retire_lrd),.s_hrd(retire_hrd),.protocol_error(retire_storage_error));
 // A single four-bank feature store serves three mutually exclusive phases.
 wire[2:0][3:0]feature_we,feature_re;
 wire[2:0][3:0][10:0]feature_wa,feature_ra;
 wire[2:0][3:0][127:0]feature_wd,feature_rd;
 wire feature_storage_error;
 p125_feature_storage_pool feature_storage(.clk,.rst_n,
  .phase(op1_visible?(chain_mode?2'd2:2'd1):2'd0),
  .s_we(feature_we),.s_re(feature_re),.s_wa(feature_wa),.s_ra(feature_ra),
  .s_wd(feature_wd),.s_rd(feature_rd),.protocol_error(feature_storage_error));



 wire[4:0]mirror_mem_we,mirror_mem_re;
 wire[4:0][12:0]mirror_mem_wa,mirror_mem_ra;
 wire[4:0][255:0]mirror_mem_wd,mirror_mem_rd;wire mirror_storage_error;
 wire[511:0]generic_mirror_pair;
 p125_mirror_storage_pool mirror_storage(.generic_pair_rd(generic_mirror_pair),.clk,.rst_n,
  .phase(op1_visible?(chain_mode?2'd2:2'd1):2'd0),
  .s_we(mirror_mem_we),.s_re(mirror_mem_re),.s_wa(mirror_mem_wa),.s_ra(mirror_mem_ra),
  .s_wd(mirror_mem_wd),.s_rd(mirror_mem_rd),.protocol_error(mirror_storage_error));
 wire[1:0]p31_m_ready=2'b11;wire[3:0]p31_mirror_ready=4'b1111;
 logic p31_enable,chain_mode,generic_desired;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *)logic[1:0]ui_phase,npu_phase_ack;
 always_ff@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)ui_phase<=0;else ui_phase<={ui_phase[0],generic_desired};
 end
 always_ff@(posedge clk or negedge rst_n)begin
  if(!rst_n)npu_phase_ack<=0;else npu_phase_ack<={npu_phase_ack[0],ui_phase[1]};
 end
 wire generic_ui=ui_phase[1];
 logic job_start,job_copy,control_error;wire job_ready,job_busy,job_done,job_error;
 logic[6:0]job_op,next_op;logic[3:0]state;
 localparam IDLE=0,SWITCH_GEN=1,RUN_GEN=2,SWITCH_CHAIN=3,RUN_CHAIN=4,WAIT_ACK=5;
 logic[63:0]chain31_products,chain35_products;
 wire[2:0]d_kind;wire[15:0]d_h,d_w,d_sh,d_sw,d_cin,d_cout;wire[3:0]d_k;wire[1:0]d_stride;wire[4:0]d_shift;wire d_activation;
 wire[31:0]d_dst,d_weight,d_bias,d_bytes,d_a,d_b;wire[2:0]d_segs;
 wire[3:0][31:0]d_base;wire[3:0][15:0]d_off,d_count;
 p125_graph74_descriptor descriptor(.op(job_op),.kind(d_kind),.height(d_h),.width(d_w),.src_h(d_sh),.src_w(d_sw),.cin(d_cin),.cout(d_cout),
  .kernel(d_k),.stride(d_stride),.shift(d_shift),.activation(d_activation),.dst(d_dst),.weight(d_weight),.bias(d_bias),.nbytes(d_bytes),.src_a(d_a),.src_b(d_b),
  .segments(d_segs),.source_base(d_base),.source_offset(d_off),.source_count(d_count));

 logic pf_eligible;logic[6:0]pf_next_op;
 logic[31:0]pf_next_weight,pf_next_bias;
 logic[15:0]pf_next_cin,pf_next_k;
 logic[8:0]pf_next_cout;logic[3:0]pf_next_kernel;
 always_comb begin
  pf_eligible=0;pf_next_op=0;pf_next_weight=0;pf_next_bias=0;
  pf_next_cin=0;pf_next_k=0;pf_next_cout=0;pf_next_kernel=0;
  case(job_op)
   7'd2:begin pf_eligible=1;pf_next_op=7'd3;pf_next_weight=32'h040a0000;pf_next_bias=32'h06d00300;pf_next_cin=16'd16;pf_next_k=16'd144;pf_next_cout=9'd16;pf_next_kernel=4'd3;end
   7'd3:begin pf_eligible=1;pf_next_op=7'd4;pf_next_weight=32'h040c0000;pf_next_bias=32'h06d00400;pf_next_cin=16'd16;pf_next_k=16'd144;pf_next_cout=9'd16;pf_next_kernel=4'd3;end
   7'd4:begin pf_eligible=1;pf_next_op=7'd6;pf_next_weight=32'h040e0000;pf_next_bias=32'h06d00500;pf_next_cin=16'd48;pf_next_k=16'd48;pf_next_cout=9'd32;pf_next_kernel=4'd1;end
   7'd6:begin pf_eligible=1;pf_next_op=7'd7;pf_next_weight=32'h04120000;pf_next_bias=32'h06d00600;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd7:begin pf_eligible=1;pf_next_op=7'd8;pf_next_weight=32'h041a0000;pf_next_bias=32'h06d00700;pf_next_cin=16'd64;pf_next_k=16'd64;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd8:begin pf_eligible=1;pf_next_op=7'd9;pf_next_weight=32'h04220000;pf_next_bias=32'h06d00800;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd32;pf_next_kernel=4'd3;end
   7'd9:begin pf_eligible=1;pf_next_op=7'd10;pf_next_weight=32'h04260000;pf_next_bias=32'h06d00900;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd32;pf_next_kernel=4'd3;end
   7'd10:begin pf_eligible=1;pf_next_op=7'd12;pf_next_weight=32'h042a0000;pf_next_bias=32'h06d00a00;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd32;pf_next_kernel=4'd3;end
   7'd12:begin pf_eligible=1;pf_next_op=7'd13;pf_next_weight=32'h042e0000;pf_next_bias=32'h06d00b00;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd32;pf_next_kernel=4'd3;end
   7'd13:begin pf_eligible=1;pf_next_op=7'd15;pf_next_weight=32'h04320000;pf_next_bias=32'h06d00c00;pf_next_cin=16'd128;pf_next_k=16'd128;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd15:begin pf_eligible=1;pf_next_op=7'd16;pf_next_weight=32'h043a0000;pf_next_bias=32'h06d00d00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd128;pf_next_kernel=4'd3;end
   7'd16:begin pf_eligible=1;pf_next_op=7'd17;pf_next_weight=32'h044a0000;pf_next_bias=32'h06d00f00;pf_next_cin=16'd128;pf_next_k=16'd128;pf_next_cout=9'd128;pf_next_kernel=4'd1;end
   7'd17:begin pf_eligible=1;pf_next_op=7'd18;pf_next_weight=32'h045a0000;pf_next_bias=32'h06d01100;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd18:begin pf_eligible=1;pf_next_op=7'd19;pf_next_weight=32'h04620000;pf_next_bias=32'h06d01200;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd19:begin pf_eligible=1;pf_next_op=7'd21;pf_next_weight=32'h046a0000;pf_next_bias=32'h06d01300;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd21:begin pf_eligible=1;pf_next_op=7'd22;pf_next_weight=32'h04720000;pf_next_bias=32'h06d01400;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd22:begin pf_eligible=1;pf_next_op=7'd24;pf_next_weight=32'h047a0000;pf_next_bias=32'h06d01500;pf_next_cin=16'd256;pf_next_k=16'd256;pf_next_cout=9'd128;pf_next_kernel=4'd1;end
   7'd26:begin pf_eligible=1;pf_next_op=7'd27;pf_next_weight=32'h04ca0000;pf_next_bias=32'h06d01f00;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd128;pf_next_kernel=4'd3;end
   7'd27:begin pf_eligible=1;pf_next_op=7'd28;pf_next_weight=32'h04da0000;pf_next_bias=32'h06d02100;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd128;pf_next_kernel=4'd3;end
   7'd28:begin pf_eligible=1;pf_next_op=7'd30;pf_next_weight=32'h04ea0000;pf_next_bias=32'h06d02300;pf_next_cin=16'd384;pf_next_k=16'd384;pf_next_cout=9'd256;pf_next_kernel=4'd1;end
   7'd37:begin pf_eligible=1;pf_next_op=7'd38;pf_next_weight=32'h054a0000;pf_next_bias=32'h06d02f00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd38:begin pf_eligible=1;pf_next_op=7'd39;pf_next_weight=32'h05520000;pf_next_bias=32'h06d03000;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd39:begin pf_eligible=1;pf_next_op=7'd40;pf_next_weight=32'h055a0000;pf_next_bias=32'h06d03100;pf_next_cin=16'd192;pf_next_k=16'd192;pf_next_cout=9'd128;pf_next_kernel=4'd1;end
   7'd40:begin pf_eligible=1;pf_next_op=7'd42;pf_next_weight=32'h056a0000;pf_next_bias=32'h06d03300;pf_next_cin=16'd192;pf_next_k=16'd192;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd42:begin pf_eligible=1;pf_next_op=7'd43;pf_next_weight=32'h05720000;pf_next_bias=32'h06d03400;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd32;pf_next_kernel=4'd3;end
   7'd43:begin pf_eligible=1;pf_next_op=7'd44;pf_next_weight=32'h05760000;pf_next_bias=32'h06d03500;pf_next_cin=16'd32;pf_next_k=16'd288;pf_next_cout=9'd32;pf_next_kernel=4'd3;end
   7'd44:begin pf_eligible=1;pf_next_op=7'd45;pf_next_weight=32'h057a0000;pf_next_bias=32'h06d03600;pf_next_cin=16'd96;pf_next_k=16'd96;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd45:begin pf_eligible=1;pf_next_op=7'd46;pf_next_weight=32'h05820000;pf_next_bias=32'h06d03700;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd46:begin pf_eligible=1;pf_next_op=7'd47;pf_next_weight=32'h058a0000;pf_next_bias=32'h06d03800;pf_next_cin=16'd192;pf_next_k=16'd192;pf_next_cout=9'd128;pf_next_kernel=4'd1;end
   7'd47:begin pf_eligible=1;pf_next_op=7'd48;pf_next_weight=32'h059a0000;pf_next_bias=32'h06d03a00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd48:begin pf_eligible=1;pf_next_op=7'd49;pf_next_weight=32'h05a20000;pf_next_bias=32'h06d03b00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd49:begin pf_eligible=1;pf_next_op=7'd50;pf_next_weight=32'h05aa0000;pf_next_bias=32'h06d03c00;pf_next_cin=16'd192;pf_next_k=16'd192;pf_next_cout=9'd128;pf_next_kernel=4'd1;end
   7'd50:begin pf_eligible=1;pf_next_op=7'd51;pf_next_weight=32'h05ba0000;pf_next_bias=32'h06d03e00;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd128;pf_next_kernel=4'd3;end
   7'd51:begin pf_eligible=1;pf_next_op=7'd52;pf_next_weight=32'h05ca0000;pf_next_bias=32'h06d04000;pf_next_cin=16'd384;pf_next_k=16'd384;pf_next_cout=9'd256;pf_next_kernel=4'd1;end
   7'd52:begin pf_eligible=1;pf_next_op=7'd53;pf_next_weight=32'h05ea0000;pf_next_bias=32'h06d04400;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd128;pf_next_kernel=4'd3;end
   7'd53:begin pf_eligible=1;pf_next_op=7'd54;pf_next_weight=32'h05fa0000;pf_next_bias=32'h06d04600;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd128;pf_next_kernel=4'd3;end
   7'd54:begin pf_eligible=1;pf_next_op=7'd55;pf_next_weight=32'h060a0000;pf_next_bias=32'h06d04800;pf_next_cin=16'd384;pf_next_k=16'd384;pf_next_cout=9'd256;pf_next_kernel=4'd1;end
   7'd55:begin pf_eligible=1;pf_next_op=7'd56;pf_next_weight=32'h062a0000;pf_next_bias=32'h06d04c00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd56:begin pf_eligible=1;pf_next_op=7'd57;pf_next_weight=32'h06320000;pf_next_bias=32'h06d04d00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd57:begin pf_eligible=1;pf_next_op=7'd58;pf_next_weight=32'h063a0000;pf_next_bias=32'h06d04e00;pf_next_cin=16'd64;pf_next_k=16'd64;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd58:begin pf_eligible=1;pf_next_op=7'd59;pf_next_weight=32'h06420000;pf_next_bias=32'h06d04f00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd80;pf_next_kernel=4'd3;end
   7'd59:begin pf_eligible=1;pf_next_op=7'd60;pf_next_weight=32'h064c0000;pf_next_bias=32'h06d05100;pf_next_cin=16'd80;pf_next_k=16'd720;pf_next_cout=9'd80;pf_next_kernel=4'd3;end
   7'd60:begin pf_eligible=1;pf_next_op=7'd61;pf_next_weight=32'h06560000;pf_next_bias=32'h06d05300;pf_next_cin=16'd80;pf_next_k=16'd80;pf_next_cout=9'd80;pf_next_kernel=4'd1;end
   7'd61:begin pf_eligible=1;pf_next_op=7'd62;pf_next_weight=32'h06600000;pf_next_bias=32'h06d05500;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd62:begin pf_eligible=1;pf_next_op=7'd63;pf_next_weight=32'h06680000;pf_next_bias=32'h06d05600;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd63:begin pf_eligible=1;pf_next_op=7'd64;pf_next_weight=32'h06700000;pf_next_bias=32'h06d05700;pf_next_cin=16'd64;pf_next_k=16'd64;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd64:begin pf_eligible=1;pf_next_op=7'd65;pf_next_weight=32'h06780000;pf_next_bias=32'h06d05800;pf_next_cin=16'd128;pf_next_k=16'd1152;pf_next_cout=9'd80;pf_next_kernel=4'd3;end
   7'd65:begin pf_eligible=1;pf_next_op=7'd66;pf_next_weight=32'h06820000;pf_next_bias=32'h06d05a00;pf_next_cin=16'd80;pf_next_k=16'd720;pf_next_cout=9'd80;pf_next_kernel=4'd3;end
   7'd66:begin pf_eligible=1;pf_next_op=7'd67;pf_next_weight=32'h068c0000;pf_next_bias=32'h06d05c00;pf_next_cin=16'd80;pf_next_k=16'd80;pf_next_cout=9'd80;pf_next_kernel=4'd1;end
   7'd67:begin pf_eligible=1;pf_next_op=7'd68;pf_next_weight=32'h06960000;pf_next_bias=32'h06d05e00;pf_next_cin=16'd256;pf_next_k=16'd2304;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd68:begin pf_eligible=1;pf_next_op=7'd69;pf_next_weight=32'h069e0000;pf_next_bias=32'h06d05f00;pf_next_cin=16'd64;pf_next_k=16'd576;pf_next_cout=9'd64;pf_next_kernel=4'd3;end
   7'd69:begin pf_eligible=1;pf_next_op=7'd70;pf_next_weight=32'h06a60000;pf_next_bias=32'h06d06000;pf_next_cin=16'd64;pf_next_k=16'd64;pf_next_cout=9'd64;pf_next_kernel=4'd1;end
   7'd72:begin pf_eligible=1;pf_next_op=7'd73;pf_next_weight=32'h06c20000;pf_next_bias=32'h06d06500;pf_next_cin=16'd80;pf_next_k=16'd80;pf_next_cout=9'd80;pf_next_kernel=4'd1;end
   default:begin end
  endcase
 end
 logic pf_valid,pf_loading,pf_complete,pf_slot,pf_control_error;
 logic[6:0]pf_op;logic[31:0]pf_weight,pf_bias;
 logic[15:0]pf_cin,pf_k;logic[8:0]pf_cout;logic[3:0]pf_kernel;
 wire g_weights_complete,g_weight_slot,g_configured;
 wire pf_match=pf_valid&&job_op==pf_op&&d_kind==1&&
  d_weight==pf_weight&&d_bias==pf_bias&&d_cin==pf_cin&&
  d_k==pf_kernel&&16'(d_cin*(d_k==3?9:1))==pf_k&&9'(d_cout)==pf_cout;
 wire pf_launch=op1_visible&&!chain_mode&&generic_desired&&job_busy&&g_configured&&
  d_kind==1&&g_weights_complete&&pf_eligible&&!pf_valid&&!pf_loading&&(&weight_cfg_ready);
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pf_valid<=0;pf_loading<=0;pf_complete<=0;pf_slot<=0;pf_control_error<=0;
   pf_op<=0;pf_weight<=0;pf_bias<=0;pf_cin<=0;pf_k<=0;pf_cout<=0;pf_kernel<=0;
  end else begin
   if(job_start&&job_ready&&pf_valid)begin
    if(d_kind==1)begin
     if(!pf_match)pf_control_error<=1;
     else pf_valid<=0;
    end
   end
   if(pf_launch)begin
    pf_valid<=1;pf_loading<=1;pf_complete<=0;pf_slot<=!g_weight_slot;
    pf_op<=pf_next_op;pf_weight<=pf_next_weight;pf_bias<=pf_next_bias;
    pf_cin<=pf_next_cin;pf_k<=pf_next_k;pf_cout<=pf_next_cout;pf_kernel<=pf_next_kernel;
   end
   // enabled is asserted only after the real final payload and bias shift
   // have drained. The job latches completion before the next cfg clears it.
   if(pf_loading&&p31_weights_ready[0])begin pf_loading<=0;pf_complete<=1;end
   if((pf_valid||pf_loading)&&chain_mode)pf_control_error<=1;
   if(pf_launch&&(|g_w_valid))pf_control_error<=1;
  end
 end
 wire[1:0]pf_cfg_valid=chain_mode?({2{p31_enable}}&~weight_configured):{1'b0,pf_launch};
 wire[1:0][31:0]pf_cfg_weight=chain_mode?{32'h051a0000,32'h050a0000}:{32'd0,pf_next_weight};
 wire[1:0][31:0]pf_cfg_bias=chain_mode?{32'h06d02900,32'h06d02700}:{32'd0,pf_next_bias};
 wire[1:0][15:0]pf_cfg_k=chain_mode?{16'd512,16'd256}:{16'd0,pf_next_k};
 wire[1:0][15:0]pf_cfg_cin=chain_mode?{16'd512,16'd256}:{16'd0,pf_next_cin};
 wire[1:0][3:0]pf_cfg_kernel=chain_mode?{4'd1,4'd1}:{4'd0,pf_next_kernel};
 wire[1:0][8:0]pf_cfg_cout=chain_mode?{9'd256,9'd128}:{9'd0,pf_next_cout};

 // Logical writers0/1 address the two physical B/bias slots in generic
 // phase. Only one actual payload writer is permitted on a clock edge.
 wire bg_w_valid=pf_loading&&p31_w_valid[0];
 wire bg_bias_valid=pf_loading&&p31_bias_valid[0];
 wire bg_writer=bg_w_valid||bg_bias_valid;
 wire fg_writer=(|g_w_valid)||(|g_bias_valid);
 wire selected_w_slot=bg_writer?pf_slot:g_weight_slot;
 wire[1:0]gw_valid=bg_writer?{1'b0,bg_w_valid}:g_w_valid;
 wire[1:0]gb_valid=bg_writer?{1'b0,bg_bias_valid}:g_bias_valid;
 wire[13:0]gw_addr=bg_writer?p31_w_addr[0]:g_w_addr[0];
 wire[255:0]gw_data=bg_writer?p31_w_data[0]:g_w_data[0];
 wire[1:0]gw_mask=bg_writer?p31_w_part_mask[0]:g_w_part_mask[0];
 wire[7:0]gb_addr=bg_writer?p31_bias_addr[0]:g_bias_addr[0];
 wire[31:0]gb_data=bg_writer?p31_bias_data[0]:g_bias_data[0];
 wire[1:0]generic_w_valid=selected_w_slot?{gw_valid[0],1'b0}:gw_valid;
 wire[1:0]generic_bias_valid=selected_w_slot?{gb_valid[0],1'b0}:gb_valid;
 wire[1:0][13:0]generic_w_addr=selected_w_slot?{gw_addr,14'd0}:{14'd0,gw_addr};
 wire[1:0][255:0]generic_w_data=selected_w_slot?{gw_data,256'd0}:{256'd0,gw_data};
 wire[1:0][1:0]generic_w_mask=selected_w_slot?{gw_mask,2'd0}:{2'd0,gw_mask};
 wire[1:0][7:0]generic_bias_addr=selected_w_slot?{gb_addr,8'd0}:{8'd0,gb_addr};
 wire[1:0][31:0]generic_bias_data=selected_w_slot?{gb_data,32'd0}:{32'd0,gb_data};
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(!chain_mode&&!prefix_runtime_phase&&bg_writer&&fg_writer)
   $fatal(1,"prefetch collides with foreground B/bias writer");
  if(pf_control_error)$fatal(1,"prefetch identity/phase violation");
 end
`endif

 assign submit_ready=rst_n&&op1_visible&&state==IDLE&&!general_visible;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   p31_enable<=0;chain_mode<=0;generic_desired<=0;job_start<=0;job_copy<=0;control_error<=0;
   job_op<=0;next_op<=2;state<=IDLE;general_visible<=0;general_op<=0;general_products<=0;
   chain31_products<=0;chain35_products<=0;
  end else begin
   job_start<=0;
   if(submit_valid)begin
    if(!submit_ready||submit_op!=next_op)control_error<=1;
    else begin
     job_op<=submit_op;
     if(submit_op>=32&&submit_op<=34)begin
      general_op<=submit_op;general_products<=0;general_visible<=1;state<=WAIT_ACK;
     end else if(submit_op==31)begin
      chain_mode<=1;generic_desired<=0;job_copy<=0;state<=SWITCH_CHAIN;
     end else begin
      if(submit_op!=35)chain_mode<=0;
      job_copy<=submit_op==35;generic_desired<=1;state<=SWITCH_GEN;
     end
    end
   end
   if(state==SWITCH_GEN&&npu_phase_ack[1]&&job_ready)begin job_start<=1;state<=RUN_GEN;end
   if(state==SWITCH_CHAIN&&!npu_phase_ack[1]&&!pf_valid&&!pf_loading&&(&weight_cfg_ready)&&!rd_cmd&&!rd_valid)begin p31_enable<=1;state<=RUN_CHAIN;end
   if(state==RUN_CHAIN&&p31_visible)begin
    chain31_products<=f_owner_products[0];chain35_products<=f_owner_products[1];
    job_op<=31;job_copy<=1;generic_desired<=1;state<=SWITCH_GEN;
   end
   if(state==RUN_GEN&&job_done&&!job_start)begin
    general_visible<=1;general_op<=job_op;
    general_products<=job_copy?(job_op==31?chain31_products:chain35_products):(d_kind==1?f_owner_products[0]:64'd0);
    state<=WAIT_ACK;
   end
   if(general_ack)begin
    if(state!=WAIT_ACK||!general_visible)control_error<=1;
    else begin general_visible<=0;next_op<=next_op+1;state<=IDLE;end
   end
  end
 end
 logic[3:0]accepted_owner_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin accepted_owner_q<=0;op0_products<=0;op1_products<=0;end
  else begin
   accepted_owner_q<=sa_inValid&sa_inReady;
   if(accepted_owner_q[0])op0_products<=op0_products+cp;
   if(accepted_owner_q[3]&&prefix_runtime_phase)op1_products<=op1_products+cp;
  end
 end
 wire p_nr_req;
 wire p_nr_grant;
 wire[31:0] p_nr_addr;
 wire[15:0] p_nr_beats;
 wire[255:0] p_nr_data;
 wire p_nr_valid;
 wire p_nr_done;
 wire p_nr_error;
 wire p_nw_req;
 wire p_nw_grant;
 wire[31:0] p_nw_addr;
 wire[15:0] p_nw_beats;
 wire[255:0] p_nw_data;
 wire[31:0] p_nw_strb;
 wire p_nw_take;
 wire p_nw_done;
 wire p_nw_error;
 wire p_nw_pending_b;
 wire g_nr_req;
 wire g_nr_grant;
 wire[31:0] g_nr_addr;
 wire[15:0] g_nr_beats;
 wire[255:0] g_nr_data;
 wire g_nr_valid;
 wire g_nr_done;
 wire g_nr_error;
 wire g_nw_req;
 wire g_nw_grant;
 wire[31:0] g_nw_addr;
 wire[15:0] g_nw_beats;
 wire[255:0] g_nw_data;
 wire[31:0] g_nw_strb;
 wire g_nw_take;
 wire g_nw_done;
 wire g_nw_error;
 wire g_nw_pending_b;
 assign native_req[0]=generic_ui?g_nr_req:p_nr_req;
 assign native_addr[0]=generic_ui?g_nr_addr:p_nr_addr;
 assign native_beats[0]=generic_ui?g_nr_beats:p_nr_beats;
 assign g_nr_data=(generic_ui)?native_data[0]:'0;
 assign p_nr_data=(!generic_ui)?native_data[0]:'0;
 assign g_nr_grant=(generic_ui)?native_grant[0]:'0;
 assign p_nr_grant=(!generic_ui)?native_grant[0]:'0;
 assign g_nr_valid=(generic_ui)?native_valid[0]:'0;
 assign p_nr_valid=(!generic_ui)?native_valid[0]:'0;
 assign g_nr_done=(generic_ui)?native_done[0]:'0;
 assign p_nr_done=(!generic_ui)?native_done[0]:'0;
 assign g_nr_error=(generic_ui)?native_error[0]:'0;
 assign p_nr_error=(!generic_ui)?native_error[0]:'0;
 assign write_req[0]=generic_ui?g_nw_req:p_nw_req;
 assign write_addr[0]=generic_ui?g_nw_addr:p_nw_addr;
 assign write_beats[0]=generic_ui?g_nw_beats:p_nw_beats;
 assign write_data[0]=generic_ui?g_nw_data:p_nw_data;
 assign write_strb[0]=generic_ui?g_nw_strb:p_nw_strb;
 assign g_nw_grant=(generic_ui)?write_grant[0]:1'b0;
 assign p_nw_grant=(!generic_ui)?write_grant[0]:1'b0;
 assign g_nw_take=(generic_ui)?write_take[0]:1'b0;
 assign p_nw_take=(!generic_ui)?write_take[0]:1'b0;
 assign g_nw_done=(generic_ui)?write_done[0]:1'b0;
 assign p_nw_done=(!generic_ui)?write_done[0]:1'b0;
 assign g_nw_error=(generic_ui)?write_error[0]:1'b0;
 assign p_nw_error=(!generic_ui)?write_error[0]:1'b0;
 assign g_nw_pending_b=(generic_ui)?write_pending_b[0]:1'b0;
 assign p_nw_pending_b=(!generic_ui)?write_pending_b[0]:1'b0;
 assign p_rt_s_ready=f_s_ready[1];assign p_rt_m_valid=prefix_runtime_phase&&f_m_valid[1];
 assign p_rt_m_raw=f_m_raw[1];assign p_rt_m_quant=f_m_quant[1];
 assign p_rt_m_activated=f_m_activated[1];assign p_rt_m_mask=f_m_mask[1];assign p_rt_m_tag=f_m_tag[1];
 assign p_rt_done=f_done[1];assign p_rt_protocol_error=f_protocol_error;
 assign p_rt_read=prefix_runtime_phase&&prefix_runtime_read;
 assign p_rt_feed=prefix_runtime_phase&&sa_inValid[3]&&sa_inReady[3];
 assign p_rt_next_tag=sa_cmdTag[3];
`ifndef SYNTHESIS
 logic prefix_runtime_previous;
 always_ff@(posedge clk)begin
  if(!rst_n)prefix_runtime_previous<=1;
  else begin
   prefix_runtime_previous<=prefix_runtime_phase;
   if(prefix_runtime_previous&&!prefix_runtime_phase&&(!f_done[1]||runtime.feeding||runtime.rd_valid||(|f_m_valid)))
    $fatal(1,"prefix shared frontend released before its last feed/post result");
   if(prefix_runtime_phase&&(f_cfg_valid[0]||f_w_valid[0]||f_s_valid[0]))
    $fatal(1,"unexpected second runtime owner during prefix");
  end
 end
`endif

 wire[1:0][1:0]g_cfg_activation;
 wire c_enable,g_enable,f_enable;
 assign f_enable=prefix_runtime_phase?p_rt_enable:(chain_mode?c_enable:g_enable);
 wire[1:0] c_cfg_valid,g_cfg_valid,f_cfg_valid;
 assign f_cfg_valid=prefix_runtime_phase?{!prefix_runtime_configured,1'b0}:(chain_mode?c_cfg_valid:g_cfg_valid);
 wire[1:0] c_cfg_ready,g_cfg_ready,f_cfg_ready;
 assign c_cfg_ready=f_cfg_ready;
 assign g_cfg_ready=f_cfg_ready;
 wire[1:0][31:0] c_cfg_pixels,g_cfg_pixels,f_cfg_pixels;
 assign f_cfg_pixels=prefix_runtime_phase?{32'd25600,32'd0}:(chain_mode?c_cfg_pixels:g_cfg_pixels);
 wire[1:0][15:0] c_cfg_k,g_cfg_k,f_cfg_k;
 assign f_cfg_k=prefix_runtime_phase?{16'd144,16'd0}:(chain_mode?c_cfg_k:g_cfg_k);
 wire[1:0][8:0] c_cfg_cout,g_cfg_cout,f_cfg_cout;
 assign f_cfg_cout=prefix_runtime_phase?{9'd32,9'd0}:(chain_mode?c_cfg_cout:g_cfg_cout);
 wire[1:0][3:0] c_cfg_nt_log2,g_cfg_nt_log2,f_cfg_nt_log2;
 assign f_cfg_nt_log2=prefix_runtime_phase?8'd0:(chain_mode?c_cfg_nt_log2:g_cfg_nt_log2);
 wire[1:0][4:0] c_cfg_shift,g_cfg_shift,f_cfg_shift;
 assign f_cfg_shift=prefix_runtime_phase?{5'd5,5'd0}:(chain_mode?c_cfg_shift:g_cfg_shift);
 wire[1:0] c_retire_credit,g_retire_credit,f_retire_credit;
 assign f_retire_credit=prefix_runtime_phase?{p_rt_retire_credit,1'b0}:(chain_mode?c_retire_credit:g_retire_credit);
 wire[1:0] c_s_valid,g_s_valid,f_s_valid;
 assign f_s_valid=prefix_runtime_phase?{p_rt_s_valid,1'b0}:(chain_mode?c_s_valid:g_s_valid);
 wire[1:0] c_s_ready,g_s_ready,f_s_ready;
 assign c_s_ready=f_s_ready;
 assign g_s_ready=f_s_ready;
 wire[1:0][511:0] c_s_data,g_s_data,f_s_data;
 assign f_s_data=prefix_runtime_phase?{p_rt_s_data,512'd0}:(chain_mode?c_s_data:g_s_data);
 wire[1:0][15:0] c_s_tile,g_s_tile,f_s_tile;
 assign f_s_tile=prefix_runtime_phase?{p_rt_s_tile,16'd0}:(chain_mode?c_s_tile:g_s_tile);
 wire[1:0][15:0] c_s_group,g_s_group,f_s_group;
 assign f_s_group=prefix_runtime_phase?{p_rt_s_group,16'd0}:(chain_mode?c_s_group:g_s_group);
 wire[1:0][6:0] c_s_row,g_s_row,f_s_row;
 assign f_s_row=prefix_runtime_phase?{p_rt_s_row,7'd0}:(chain_mode?c_s_row:g_s_row);
 wire[1:0][6:0] c_s_count,g_s_count,f_s_count;
 assign f_s_count=prefix_runtime_phase?{p_rt_s_count,7'd0}:(chain_mode?c_s_count:g_s_count);
 wire[1:0][2:0] c_s_lanes,g_s_lanes,f_s_lanes;
 assign f_s_lanes=prefix_runtime_phase?{3'd4,3'd0}:(chain_mode?c_s_lanes:g_s_lanes);
 wire[1:0] c_w_valid,g_w_valid,f_w_valid;
 assign f_w_valid=prefix_runtime_phase?{p_rt_w_valid,1'b0}:(chain_mode?c_w_valid:generic_w_valid);
 wire[1:0] c_bias_valid,g_bias_valid,f_bias_valid;
 assign f_bias_valid=prefix_runtime_phase?{p_rt_bias_valid,1'b0}:(chain_mode?c_bias_valid:generic_bias_valid);
 wire[1:0][13:0] c_w_addr,g_w_addr,f_w_addr;
 assign f_w_addr=prefix_runtime_phase?{14'(p_rt_w_addr),14'd0}:(chain_mode?c_w_addr:generic_w_addr);
 wire[1:0][255:0] c_w_data,g_w_data,f_w_data;
 assign f_w_data=prefix_runtime_phase?{p_rt_w_data,256'd0}:(chain_mode?c_w_data:generic_w_data);
 wire[1:0][1:0] c_w_part_mask,g_w_part_mask,f_w_part_mask;
 assign f_w_part_mask=prefix_runtime_phase?{p_rt_w_part_mask,2'd0}:(chain_mode?c_w_part_mask:generic_w_mask);
 wire[1:0][7:0] c_bias_addr,g_bias_addr,f_bias_addr;
 assign f_bias_addr=prefix_runtime_phase?{p_rt_bias_addr,8'd0}:(chain_mode?c_bias_addr:generic_bias_addr);
 wire[1:0][31:0] c_bias_data,g_bias_data,f_bias_data;
 assign f_bias_data=prefix_runtime_phase?{p_rt_bias_data,32'd0}:(chain_mode?c_bias_data:generic_bias_data);
 wire[1:0] c_m_valid,g_m_valid,f_m_valid;
 assign c_m_valid=(chain_mode)?f_m_valid:'0;
 assign g_m_valid=(!chain_mode&&!prefix_runtime_phase)?f_m_valid:'0;
 wire[1:0] c_m_ready,g_m_ready,f_m_ready;
 assign f_m_ready=prefix_runtime_phase?{p_rt_m_ready,1'b0}:(chain_mode?c_m_ready:g_m_ready);
 wire[1:0][1023:0] c_m_raw,g_m_raw,f_m_raw;
 assign c_m_raw=f_m_raw;
 assign g_m_raw=f_m_raw;
 wire[1:0][255:0] c_m_quant,g_m_quant,f_m_quant;
 assign c_m_quant=f_m_quant;
 assign g_m_quant=f_m_quant;
 wire[1:0][255:0] c_m_activated,g_m_activated,f_m_activated;
 assign c_m_activated=f_m_activated;
 assign g_m_activated=f_m_activated;
 wire[1:0][31:0] c_m_mask,g_m_mask,f_m_mask;
 assign c_m_mask=f_m_mask;
 assign g_m_mask=f_m_mask;
 wire[1:0][23:0] c_m_tag,g_m_tag,f_m_tag;
 assign c_m_tag=f_m_tag;
 assign g_m_tag=f_m_tag;
 wire c_protocol_error,g_protocol_error,f_protocol_error;
 assign c_protocol_error=f_protocol_error;
 assign g_protocol_error=f_protocol_error;
 wire[1:0] c_done,g_done,f_done;
 assign c_done=f_done;
 assign g_done=f_done;
 wire[1:0][63:0] c_owner_products,g_owner_products,f_owner_products;
 assign c_owner_products=f_owner_products;
 assign g_owner_products=f_owner_products;

 p125_graph74_job job(.tr_cmd(tr_cmd[3]),.tr_cmd_ready(tr_cmd_ready[3]),.tr_addr(tr_addr[3]),.tr_bytes(tr_bytes[3]),.tr_blocks(tr_blocks[3]),.tr_wide(tr_wide[3]),.tr_quad(tr_quad[3]),.tr_valid(tr_valid[3]),.tr_take(tr_take[3]),.tr_data(tr_data[3]),.tr_keep(tr_keep[3]),.tr_last(tr_last[3]),.tr_error(tr_error[3]),
 .cfg_cached_weights(pf_match),.cfg_weight_slot(pf_slot),.prefetch_complete(pf_complete),
 .configured_o(g_configured),.weights_complete(g_weights_complete),.weight_slot(g_weight_slot),.sw_valid(sw_valid[1]),.sw_ready(sw_ready[1]),.sw_fence(sw_fence[1]),.sw_flush(sw_flush[1]),.sw_epoch(sw_epoch[1]),.sw_owner(sw_owner[1]),.sw_addr(sw_addr[1]),.sw_data(sw_data[1]),.sw_strb(sw_strb[1]),.sw_ack(sw_ack[1]),.sw_ack_epoch(sw_ack_epoch[1]),.sw_ack_error(sw_ack_error[1]),.sw_error(sw_physical_error||sw_control_error),.retire_lwe(retire_lwe[4]),.retire_hwe(retire_hwe[4]),.retire_re(retire_re[4]),.retire_wa(retire_wa[4]),.retire_ra(retire_ra[4]),.retire_select(retire_select[4]),.retire_wd(retire_wd[4]),.retire_lrd(retire_lrd[4]),.retire_hrd(retire_hrd[4]),.feature_we(feature_we[1]),.feature_re(feature_re[1]),.feature_wa(feature_wa[1]),.feature_ra(feature_ra[1]),.feature_wd(feature_wd[1]),.feature_rd(feature_rd[1]),.clk,.rst_n,.ui_clk,.ui_rst_n,.start(job_start),.ready(job_ready),.busy(job_busy),.done(job_done),
  .cfg_op(job_op),.cfg_kind(job_copy?3'd5:d_kind),.cfg_h(d_h),.cfg_w(d_w),.cfg_src_h(d_sh),.cfg_src_w(d_sw),.cfg_cin(d_cin),.cfg_cout(d_cout),
  .cfg_kernel(d_k),.cfg_stride(d_stride),.cfg_shift(d_shift),.cfg_activation(d_activation),.cfg_dst(job_copy?32'h07000000:d_dst),.cfg_weight(d_weight),.cfg_bias(d_bias),.cfg_bytes(d_bytes),
  .cfg_a(job_copy?(job_op==31?32'h07300000:32'h07310000):d_a),.cfg_b(d_b),
  .cfg_segments(d_segs),.cfg_source_base(d_base),.cfg_source_offset(d_off),.cfg_source_count(d_count),
  .next_tag(sa_cmdTag[3:2]),.protocol_error(job_error),
  .nr_req(g_nr_req),
  .nr_grant(g_nr_grant),
  .nr_addr(g_nr_addr),
  .nr_beats(g_nr_beats),
  .nr_data(g_nr_data),
  .nr_valid(g_nr_valid),
  .nr_done(g_nr_done),
  .nr_error(g_nr_error),
  .nw_req(g_nw_req),
  .nw_grant(g_nw_grant),
  .nw_addr(g_nw_addr),
  .nw_beats(g_nw_beats),
  .nw_data(g_nw_data),
  .nw_strb(g_nw_strb),
  .nw_take(g_nw_take),
  .nw_done(g_nw_done),
  .nw_error(g_nw_error),
  .nw_pending_b(g_nw_pending_b),
 .rt_enable(g_enable),
 .rt_cfg_valid(g_cfg_valid),
 .rt_cfg_ready(g_cfg_ready),
 .rt_cfg_pixels(g_cfg_pixels),
 .rt_cfg_k(g_cfg_k),
 .rt_cfg_cout(g_cfg_cout),
 .rt_cfg_nt_log2(g_cfg_nt_log2),
 .rt_cfg_shift(g_cfg_shift),.rt_cfg_activation(g_cfg_activation),
 .rt_retire_credit(g_retire_credit),
 .rt_s_valid(g_s_valid),
 .rt_s_ready(g_s_ready),
 .rt_s_data(g_s_data),
 .rt_s_tile(g_s_tile),
 .rt_s_group(g_s_group),
 .rt_s_row(g_s_row),
 .rt_s_count(g_s_count),
 .rt_s_lanes(g_s_lanes),
 .rt_w_valid(g_w_valid),
 .rt_bias_valid(g_bias_valid),
 .rt_w_addr(g_w_addr),
 .rt_w_data(g_w_data),
 .rt_w_part_mask(g_w_part_mask),
 .rt_bias_addr(g_bias_addr),
 .rt_bias_data(g_bias_data),
 .rt_m_valid(g_m_valid),
 .rt_m_ready(g_m_ready),
 .rt_m_raw(g_m_raw),
 .rt_m_quant(g_m_quant),
 .rt_m_activated(g_m_activated),
 .rt_m_mask(g_m_mask),
 .rt_m_tag(g_m_tag),
 .rt_protocol_error(g_protocol_error),
 .rt_done(g_done),
 .rt_owner_products(g_owner_products),
 .mirror_mem_we(mirror_mem_we[4]),.mirror_mem_re(mirror_mem_re[4]),.mirror_mem_wa(mirror_mem_wa[4]),.mirror_mem_ra(mirror_mem_ra[4]),.mirror_mem_wd(mirror_mem_wd[4]),.mirror_mem_rd(mirror_mem_rd[4]),.mirror_pair_rd(generic_mirror_pair));
 wire upper_phase,upper_sppf_error;
 wire[31:0]upper_we,upper_re;wire[31:0][8:0]upper_wa,upper_ra;wire[31:0][71:0]upper_wd,upper_rd;
 wire[2:0]sppf_mirror_we,sppf_mirror_re;wire[2:0][10:0]sppf_mirror_wa,sppf_mirror_ra;
 wire[2:0][127:0]sppf_mirror_wd,sppf_mirror_rd;
 wire[2:0]sppf_history_we,sppf_history_re;wire[2:0][9:0]sppf_history_wa,sppf_history_ra;
 wire[2:0][127:0]sppf_history_wd,sppf_history_rd;
 wire sppf_align_we,sppf_align_re;wire[8:0]sppf_align_wa,sppf_align_ra;wire[143:0]sppf_align_wd,sppf_align_rd;

 wire[6:0]rgb_we,rgb_re;wire[6:0][12:0]rgb_wa,rgb_ra;wire[6:0][23:0]rgb_wd,rgb_rd;
 wire prefix_rgb_idle,rgb_pair_pending;logic prefix_banks_released;
 // The actual public op1 ACK already follows both real DDR Fences. Keep
 // explicit physical quiescence and pair-drain in the registered handover.
 always_ff@(posedge clk)begin
  if(!rst_n)prefix_banks_released<=0;
  else if(op1_visible&&prefix_rgb_idle&&!rgb_pair_pending)prefix_banks_released<=1;
 end
 p125_upper_sppf_storage_pool upper_sppf_storage(.clk,.rst_n,.a_phase(upper_phase),.prefix_phase(!prefix_banks_released),
  .rgb_we,.rgb_re,.rgb_wa,.rgb_ra,.rgb_wd,.rgb_rd,.rgb_pair_pending,
  .a_we(upper_we),.a_re(upper_re),.a_wa(upper_wa),.a_ra(upper_ra),.a_wd(upper_wd),.a_rd(upper_rd),
  .mirror_we(sppf_mirror_we),.mirror_re(sppf_mirror_re),.mirror_wa(sppf_mirror_wa),.mirror_ra(sppf_mirror_ra),.mirror_wd(sppf_mirror_wd),.mirror_rd(sppf_mirror_rd),
  .history_we(sppf_history_we),.history_re(sppf_history_re),.history_wa(sppf_history_wa),.history_ra(sppf_history_ra),.history_wd(sppf_history_wd),.history_rd(sppf_history_rd),
  .align_we(sppf_align_we),.align_re(sppf_align_re),.align_wa(sppf_align_wa),.align_ra(sppf_align_ra),.align_wd(sppf_align_wd),.align_rd(sppf_align_rd),.protocol_error(upper_sppf_error));
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&upper_sppf_error)$fatal(1,"arch32 shared storage protocol");
`endif
 p125_graph74_frontend #(.MAX_GROUPS(144),.B0_WORDS(9216),.B1_WORDS(4096),.EXTERNAL_UPPER(1)) runtime(
  .upper_phase,.upper_we,.upper_re,.upper_wa,.upper_ra,.upper_wd,.upper_rd,.transform_bias(transform_bias[1]),
  .transform_shift(transform_shift[1]),.transform_activation(transform_activation[1]),
  .transform_sum,.transform_quant,.transform_activated,.generic_weight_phase(!prefix_runtime_phase&&!chain_mode),.cfg_generic_weight_slot(g_weight_slot),.packet_we(packet_we),.packet_re(packet_re),.packet_wa(packet_wa),.packet_ra(packet_ra),.packet_wd(packet_wd),.packet_rd(packet_rd),.packet_phase(queue_enabled),.observed_read(prefix_runtime_read),.clk,.rst_n,
 .enable(f_enable),
 .cfg_valid(f_cfg_valid),
 .cfg_ready(f_cfg_ready),
 .cfg_pixels(f_cfg_pixels),
 .cfg_k(f_cfg_k),
 .cfg_cout(f_cfg_cout),
 .cfg_nt_log2(f_cfg_nt_log2),
 .cfg_shift(f_cfg_shift),.cfg_activation(prefix_runtime_phase?{2'd1,2'd0}:(chain_mode?{2'd1,2'd1}:g_cfg_activation)),
 .retire_credit(f_retire_credit),
 .s_valid(f_s_valid),
 .s_ready(f_s_ready),
 .s_data(f_s_data),
 .s_tile(f_s_tile),
 .s_group(f_s_group),
 .s_row(f_s_row),
 .s_count(f_s_count),
 .s_lanes(f_s_lanes),
 .w_valid(f_w_valid),
 .bias_valid(f_bias_valid),
 .w_addr(f_w_addr),
 .w_data(f_w_data),
 .w_part_mask(f_w_part_mask),
 .bias_addr(f_bias_addr),
 .bias_data(f_bias_data),
 .m_valid(f_m_valid),
 .m_ready(f_m_ready),
 .m_raw(f_m_raw),
 .m_quant(f_m_quant),
 .m_activated(f_m_activated),
 .m_mask(f_m_mask),
 .m_tag(f_m_tag),
 .protocol_error(f_protocol_error),
 .done(f_done),
 .owner_products(f_owner_products),
  .sa_cmdValid(sa_cmdValid[3:2]),
  .sa_cmdReady(sa_cmdReady[3:2]),
  .sa_cmdLegal(sa_cmdLegal[3:2]),
  .sa_cmdTag(sa_cmdTag[3:2]),
  .sa_cmdMode(sa_cmdMode[3:2]),
  .sa_cmdM(sa_cmdM[3:2]),
  .sa_cmdN(sa_cmdN[3:2]),
  .sa_cmdK(sa_cmdK[3:2]),
  .sa_cmdAccumulate(sa_cmdAccumulate[3:2]),
  .sa_cmdDefer(sa_cmdDefer[3:2]),
  .sa_inValid(sa_inValid[3:2]),
  .sa_inReady(sa_inReady[3:2]),
  .sa_a(sa_a[3:2]),
  .sa_b(sa_b[3:2]),
  .sa_outValid(sa_outValid[3:2]),
  .sa_outReady(sa_outReady[3:2]),
  .sa_outData(sa_outData[3:2]),
  .sa_outMask(sa_outMask[3:2]),
  .sa_outTag(sa_outTag[3:2]),
  .sa_outIndex(sa_outIndex[3:2]),
  .sa_outMode(sa_outMode[3:2]),.sa_products(cp));
 wire[4:0]chain_valid,chain_ready,chain_flush,chain_last;
 wire[4:0][255:0]chain_data;wire[4:0][31:0]chain_addr;
 wire chain_mirror_error,chain_write_error,chain_ack_error,chain_ack;
 wire chain_packet_valid,chain_packet_ready,chain_packet_flush,chain_packet_fence;
 wire[255:0]chain_packet_data;wire[31:0]chain_packet_addr;wire[1:0]chain_packet_owner;
 wire[1:0]write_req,write_grant,write_take,write_done,write_error,write_pending_b;
 wire[1:0][31:0]write_addr,write_strb;wire[1:0][15:0]write_beats;wire[1:0][255:0]write_data;
 p125_native_write_mux ui_writes(.clk(ui_clk),.rst_n(ui_rst_n),
  .s_req(write_req),.s_grant(write_grant),.s_addr(write_addr),.s_beats(write_beats),.s_data(write_data),.s_strb(write_strb),
  .s_take(write_take),.s_done(write_done),.s_error(write_error),.s_pending_b(write_pending_b),
  .nw_req,.nw_grant,.nw_addr,.nw_beats,.nw_data,.nw_strb,.nw_take,.nw_done,.nw_error,.nw_pending_b);
 // The two producer groups are separated by their actual writer Fences.
 // Keep every producer's original FIFO depth; generic jobs use another writer.
 wire[3:0]prefix_queue_valid,prefix_queue_ready,prefix_queue_flush,prefix_queue_last;
 wire[3:0][255:0]prefix_queue_data;wire[3:0][31:0]prefix_queue_addr;
 wire prefix_packet_valid,prefix_packet_ready,prefix_packet_flush,prefix_packet_fence;
 wire[255:0]prefix_packet_data;wire[31:0]prefix_packet_addr;wire[1:0]prefix_packet_owner;
 wire[1:0]queue_phase=chain_mode?2'd2:(op1_visible?2'd1:2'd0);
 wire queue_enabled=queue_phase!=1;
 wire queue_rst_n=rst_n&&queue_enabled;
 wire[4:0]pool_valid=chain_mode?chain_valid:{1'b0,prefix_queue_valid};
 wire[4:0]pool_ready;
 wire[4:0][255:0]pool_data=chain_mode?chain_data:{256'd0,prefix_queue_data};
 wire[4:0][31:0]pool_addr=chain_mode?chain_addr:{32'd0,prefix_queue_addr};
 wire[4:0]pool_flush=chain_mode?chain_flush:{1'b0,prefix_queue_flush};
 wire[4:0]pool_last=chain_mode?chain_last:{1'b0,prefix_queue_last};
 wire prefix_ingress_urgent;
 wire pool_m_valid,pool_m_ready,pool_m_flush,pool_m_fence,pool_empty;
 wire[255:0]pool_m_data;wire[31:0]pool_m_addr;wire[1:0]pool_m_owner;
 assign chain_ready=chain_mode&&queue_enabled?pool_ready:5'd0;
 assign prefix_queue_ready=!chain_mode&&queue_enabled?pool_ready[3:0]:4'd0;
 assign chain_packet_valid=chain_mode&&queue_enabled&&pool_m_valid;
 assign prefix_packet_valid=!chain_mode&&queue_enabled&&pool_m_valid;
 assign chain_packet_data=pool_m_data;assign prefix_packet_data=pool_m_data;
 assign chain_packet_addr=pool_m_addr;assign prefix_packet_addr=pool_m_addr;
 assign chain_packet_flush=pool_m_flush;assign prefix_packet_flush=pool_m_flush;
 assign chain_packet_fence=pool_m_fence;assign prefix_packet_fence=pool_m_fence;
 assign chain_packet_owner=pool_m_owner;assign prefix_packet_owner=pool_m_owner;
 assign pool_m_ready=queue_enabled&&(chain_mode?chain_packet_ready:prefix_packet_ready);
 p125_phase_packet_merge #(.N(5)) packet_pool(.packet_we(packet_we),.packet_re(packet_re),.packet_wa(packet_wa),.packet_ra(packet_ra),.packet_wd(packet_wd),.packet_rd(packet_rd),.clk,.rst_n(queue_rst_n),
  .active_mask(chain_mode?5'b11111:5'b01111),.urgent_one(!chain_mode&&prefix_ingress_urgent),.storage_empty(pool_empty),
  .s_valid(queue_enabled?pool_valid:5'd0),.s_ready(pool_ready),.s_data(pool_data),.s_addr(pool_addr),.s_flush(pool_flush),.s_last(pool_last),
  .m_valid(pool_m_valid),.m_ready(pool_m_ready),.m_data(pool_m_data),.m_addr(pool_m_addr),
  .m_flush(pool_m_flush),.m_fence(pool_m_fence),.m_owner(pool_m_owner));
 logic[1:0]queue_phase_q;logic queue_pool_error;
 always_ff@(posedge clk)begin
  if(!rst_n)begin queue_phase_q<=0;queue_pool_error<=0;end
  else begin
   queue_phase_q<=queue_phase;
   if(queue_phase_q!=queue_phase&&!pool_empty)queue_pool_error<=1;
   if(queue_phase==0&&|chain_valid)queue_pool_error<=1;
   if(queue_phase==2&&|prefix_queue_valid)queue_pool_error<=1;
  end
 end
 wire[31:0]chain_packets,chain_retired,chain_fences;wire[7:0]chain_ack_epoch;
 assign sw_valid[2]=chain_packet_valid;assign chain_packet_ready=sw_ready[2];
 assign sw_fence[2]=chain_packet_fence;assign sw_flush[2]=chain_packet_flush;
 assign sw_epoch[2]=8'd31;assign sw_owner[2]=chain_packet_owner;
 assign sw_addr[2]=chain_packet_addr;assign sw_data[2]=chain_packet_data;
 assign sw_strb[2]=32'hffffffff;
 assign chain_ack=sw_ack[2];assign chain_ack_epoch=sw_ack_epoch[2];
 assign chain_ack_error=sw_ack_error[2];assign chain_write_error=sw_physical_error||sw_control_error;
 // Historical diagnostic names are aliases of the whole physical writer.
 assign chain_packets=sw_total_stats[0];assign chain_retired=sw_total_stats[2];assign chain_fences=sw_total_stats[3];
 p125_mirror_writeback chain_writer(.clk,.rst_n,.ui_clk,.ui_rst_n,
  .s_valid(sw_valid[sw_selected]),.s_ready(sw_input_ready),
  .s_fence(sw_fence[sw_selected]),.s_flush(sw_flush[sw_selected]),
  .s_epoch(sw_epoch[sw_selected]),.s_owner(sw_owner[sw_selected]),
  .s_addr(sw_addr[sw_selected]),.s_data(sw_data[sw_selected]),.s_strb(sw_strb[sw_selected]),
  .m_valid(sw_output_valid),.m_ready(1'b1),.m_epoch(sw_output_epoch),.m_error(sw_output_error),
  .nw_req(write_req[1]),.nw_grant(write_grant[1]),.nw_addr(write_addr[1]),.nw_beats(write_beats[1]),.nw_data(write_data[1]),.nw_strb(write_strb[1]),
  .nw_take(write_take[1]),.nw_done(write_done[1]),.nw_error(write_error[1]),.nw_pending_b(write_pending_b[1]),
  .protocol_error(sw_physical_error_ui),.ui_packets(sw_total_stats[0]),.ui_bursts(sw_total_stats[1]),
  .ui_retired_packets(sw_total_stats[2]),.ui_fences(sw_total_stats[3]),
  .ui_fill_drain_overlap(sw_total_stats[4]),.ui_credit_wait(sw_total_stats[5]));
 always_ff@(posedge clk)begin
  if(!rst_n)p31_visible<=0;
  else if(chain_ack&&!chain_ack_error&&chain_ack_epoch==31)p31_visible<=1;
 end
 wire prefix_error,raster_error,weight_error;
 wire p31_s_valid,p31_s_ready;wire[127:0]p31_s_data;wire[63:0]p31_s_tag;
 wire[1:0]p31_w_valid,p31_bias_valid,p31_weights_ready,loader_weights_ready;
 assign p31_weights_ready=chain_mode?(loader_weights_ready&weight_configured):loader_weights_ready;
 wire[1:0][1:0]p31_w_part_mask;wire[1:0][13:0]p31_w_addr;
 wire[1:0][255:0]p31_w_data;wire[1:0][7:0]p31_bias_addr;wire[1:0][31:0]p31_bias_data;
 wire[1:0]native_req,native_grant,native_valid,native_done,native_error;
 wire[1:0][31:0]native_addr;wire[1:0][15:0]native_beats;wire[1:0][255:0]native_data;
 assign nr_req=0;assign nr_addr=0;assign nr_beats=0;assign native_grant=0;assign native_data=0;assign native_valid=0;assign native_done=0;assign native_error=0;
 wire[1:0]read_cmd,read_cmd_ready,read_valid,read_ready,read_last,read_error;
 wire[1:0][31:0]read_addr;wire[1:0][15:0]read_bytes,read_keep;wire[1:0][127:0]read_data;
 wire rd_cmd,rd_cmd_ready,rd_valid,rd_ready,rd_last,rd_error;
 wire[31:0]rd_addr;wire[15:0]rd_bytes,rd_keep;wire[127:0]rd_data;
 p125_stream_read_mux commands(.s_blocks({3'd1,3'd1}),.rd_blocks(),.clk,.rst_n,.s_cmd(read_cmd),.s_cmd_ready(read_cmd_ready),
  .s_addr(read_addr),.s_bytes(read_bytes),.s_valid(read_valid),.s_ready(read_ready),
  .s_data(read_data),.s_keep(read_keep),.s_last(read_last),.s_error(read_error),
  .rd_cmd,.rd_cmd_ready,.rd_addr,.rd_bytes,.rd_valid,.rd_ready,.rd_data,.rd_keep,.rd_last,.rd_error);
 p125_dma_read128 chain_reader(.tr_cmd(tr_cmd[4]),.tr_cmd_ready(tr_cmd_ready[4]),.tr_addr(tr_addr[4]),.tr_bytes(tr_bytes[4]),.tr_blocks(tr_blocks[4]),.tr_wide(tr_wide[4]),.tr_quad(tr_quad[4]),.tr_valid(tr_valid[4]),.tr_take(tr_take[4]),.tr_data(tr_data[4]),.tr_keep(tr_keep[4]),.tr_last(tr_last[4]),.tr_error(tr_error[4]),.rd_blocks(3'd1),.clk,.rst_n,.ui_clk,.ui_rst_n,
  .rd_cmd,.rd_cmd_ready,.rd_addr,.rd_bytes,.rd_valid,.rd_ready,.rd_data,.rd_keep,.rd_last,.rd_error,
  .nr_req(native_req[1]),.nr_grant(native_grant[1]),.nr_addr(native_addr[1]),.nr_beats(native_beats[1]),
  .nr_data(native_data[1]),.nr_valid(native_valid[1]),.nr_done(native_done[1]),.nr_error(native_error[1]));
 logic raster_started;logic[1:0]weight_configured;wire raster_ready,raster_busy,raster_done;
 wire[1:0]weight_cfg_ready;
 always_ff@(posedge clk)begin
  if(!rst_n)begin raster_started<=0;weight_configured<=0;end
  else if(p31_enable&&chain_mode)begin
   if(raster_ready)raster_started<=1;
   for(integer f=0;f<2;f++)if(weight_cfg_ready[f])weight_configured[f]<=1;
  end
 end
 p125_raster_reader_external #(.MAX_ROW_WORDS(320)) raster(.feature_we(feature_we[2]),.feature_re(feature_re[2]),.feature_wa(feature_wa[2]),.feature_ra(feature_ra[2]),.feature_wd(feature_wd[2]),.feature_rd(feature_rd[2]),.clk,.rst_n,
  .start(p31_enable&&!raster_started),.ready(raster_ready),.busy(raster_busy),.done(raster_done),
  .cfg_h(16'd20),.cfg_w(16'd20),.cfg_groups(16'd16),.cfg_epoch(8'd0),.cfg_segments(3'd1),
  .cfg_base({96'd0,32'h01a31700}),.cfg_offset(64'd0),.cfg_count({48'd0,16'd16}),
  .m_valid(p31_s_valid),.m_ready(p31_s_ready),.m_data(p31_s_data),.m_tag(p31_s_tag),.m_last(),
  .protocol_error(raster_error),.source_bytes(p31_source_bytes),
  .rd_cmd(read_cmd[0]),.rd_cmd_ready(read_cmd_ready[0]),.rd_addr(read_addr[0]),.rd_bytes(read_bytes[0]),
  .rd_valid(read_valid[0]),.rd_ready(read_ready[0]),.rd_data(read_data[0]),.rd_keep(read_keep[0]),.rd_last(read_last[0]),.rd_error(read_error[0]));
 p125_runtime_weights weights(.rd_blocks(),.clk,.rst_n,.cfg_valid(pf_cfg_valid),.cfg_ready(weight_cfg_ready),
  .cfg_weight(pf_cfg_weight),.cfg_bias(pf_cfg_bias),
  .cfg_k(pf_cfg_k),.cfg_cin(pf_cfg_cin),.cfg_kernel(pf_cfg_kernel),.cfg_cout(pf_cfg_cout),
  .enabled(loader_weights_ready),.w_valid(p31_w_valid),.bias_valid(p31_bias_valid),
  .w_part_mask(p31_w_part_mask),.w_addr(p31_w_addr),.w_data(p31_w_data),.bias_addr(p31_bias_addr),.bias_data(p31_bias_data),
  .protocol_error(weight_error),.loaded_bytes(p31_loaded_bytes),
  .rd_cmd(read_cmd[1]),.rd_cmd_ready(read_cmd_ready[1]),.rd_addr(read_addr[1]),.rd_bytes(read_bytes[1]),
  .rd_valid(read_valid[1]),.rd_ready(read_ready[1]),.rd_data(read_data[1]),.rd_keep(read_keep[1]),.rd_last(read_last[1]),.rd_error(read_error[1]));
 assign protocol_error=upper_sppf_error||pf_control_error||retire_storage_error||feature_storage_error||queue_pool_error||mirror_storage_error||prefix_error||p31_protocol_error||core_error||raster_error||weight_error||rd_error||chain_mirror_error||chain_write_error||chain_ack_error||job_error||control_error;
 wire[3:0] sa_cmdValid;
 wire[3:0] sa_cmdReady;
 wire[3:0] sa_cmdLegal;
 wire[3:0][15:0] sa_cmdTag;
 wire[3:0][1:0] sa_cmdMode;
 wire[3:0][6:0] sa_cmdM;
 wire[3:0][6:0] sa_cmdN;
 wire[3:0][15:0] sa_cmdK;
 wire[3:0] sa_cmdAccumulate;
 wire[3:0] sa_cmdDefer;
 wire[3:0] sa_inValid;
 wire[3:0] sa_inReady;
 wire[3:0][511:0] sa_a;
 wire[3:0][511:0] sa_b;
 wire[3:0] sa_outValid;
 wire[3:0] sa_outReady;
 wire[3:0][1023:0] sa_outData;
 wire[3:0][31:0] sa_outMask;
 wire[3:0][15:0] sa_outTag;
 wire[3:0][4:0] sa_outIndex;
 wire[3:0][1:0] sa_outMode;
 wire[10:0]cp;wire[63:0]ct,co,cw;wire ci,core_error;
 p125_graph74_prefix_shared prefix01(.tr_cmd(tr_cmd[2:0]),.tr_cmd_ready(tr_cmd_ready[2:0]),.tr_addr(tr_addr[2:0]),.tr_bytes(tr_bytes[2:0]),.tr_blocks(tr_blocks[2:0]),.tr_wide(tr_wide[2:0]),.tr_quad(tr_quad[2:0]),.tr_valid(tr_valid[2:0]),.tr_take(tr_take[2:0]),.tr_data(tr_data[2:0]),.tr_keep(tr_keep[2:0]),.tr_last(tr_last[2:0]),.tr_error(tr_error[2:0]),.rgb_we,.rgb_re,.rgb_wa,.rgb_ra,.rgb_wd,.rgb_rd,.rgb_storage_idle(prefix_rgb_idle),.transform_bias(transform_bias[0]),
  .transform_shift(transform_shift[0]),.transform_activation(transform_activation[0]),
  .transform_sum,.transform_quant,.transform_activated,.sw_valid(sw_valid[0]),.sw_ready(sw_ready[0]),.sw_fence(sw_fence[0]),.sw_flush(sw_flush[0]),.sw_epoch(sw_epoch[0]),.sw_owner(sw_owner[0]),.sw_addr(sw_addr[0]),.sw_data(sw_data[0]),.sw_strb(sw_strb[0]),.sw_ack(sw_ack[0]),.sw_ack_epoch(sw_ack_epoch[0]),.sw_ack_error(sw_ack_error[0]),.sw_error(sw_physical_error||sw_control_error),.sw_total_stats(sw_total_stats),.rt_enable(p_rt_enable),.rt_retire_credit(p_rt_retire_credit),.rt_s_valid(p_rt_s_valid),.rt_s_ready(p_rt_s_ready),.rt_s_data(p_rt_s_data),.rt_s_tile(p_rt_s_tile),.rt_s_group(p_rt_s_group),.rt_s_row(p_rt_s_row),.rt_s_count(p_rt_s_count),.rt_w_valid(p_rt_w_valid),.rt_w_addr(p_rt_w_addr),.rt_w_data(p_rt_w_data),.rt_w_part_mask(p_rt_w_part_mask),.rt_bias_valid(p_rt_bias_valid),.rt_bias_addr(p_rt_bias_addr),.rt_bias_data(p_rt_bias_data),.rt_m_valid(p_rt_m_valid),.rt_m_ready(p_rt_m_ready),.rt_m_raw(p_rt_m_raw),.rt_m_quant(p_rt_m_quant),.rt_m_activated(p_rt_m_activated),.rt_m_mask(p_rt_m_mask),.rt_m_tag(p_rt_m_tag),.rt_done(p_rt_done),.rt_protocol_error(p_rt_protocol_error),.rt_read(p_rt_read),.rt_feed(p_rt_feed),.rt_next_tag(p_rt_next_tag),.retire_lwe(retire_lwe[1:0]),.retire_hwe(retire_hwe[1:0]),.retire_re(retire_re[1:0]),.retire_wa(retire_wa[1:0]),.retire_ra(retire_ra[1:0]),.retire_select(retire_select[1:0]),.retire_wd(retire_wd[1:0]),.retire_lrd(retire_lrd[1:0]),.retire_hrd(retire_hrd[1:0]),
  .feature_we(feature_we[0]),.feature_re(feature_re[0]),.feature_wa(feature_wa[0]),.feature_ra(feature_ra[0]),.feature_wd(feature_wd[0]),.feature_rd(feature_rd[0]),
  .ingress_mirror_urgent(prefix_ingress_urgent),.pooled_s_valid(prefix_queue_valid),.pooled_s_ready(prefix_queue_ready),
  .pooled_s_data(prefix_queue_data),.pooled_s_addr(prefix_queue_addr),.pooled_s_flush(prefix_queue_flush),.pooled_s_last(prefix_queue_last),
  .pooled_m_valid(prefix_packet_valid),.pooled_m_ready(prefix_packet_ready),.pooled_m_data(prefix_packet_data),.pooled_m_addr(prefix_packet_addr),
  .pooled_m_flush(prefix_packet_flush),.pooled_m_fence(prefix_packet_fence),.pooled_m_owner(prefix_packet_owner),
 .clk(clk),
 .rst_n(rst_n),
 .ui_clk(ui_clk),
 .ui_rst_n(ui_rst_n),
 .op0_ack(op0_ack),
 .op0_visible(op0_visible),
 .op1_visible(op1_visible),
 .protocol_error(prefix_error),
 .useful_products(useful_products),
 .products(products),
 .nr_req(p_nr_req),
 .nr_grant(p_nr_grant),
 .nr_addr(p_nr_addr),
 .nr_beats(p_nr_beats),
 .nr_data(p_nr_data),
 .nr_valid(p_nr_valid),
 .nr_done(p_nr_done),
 .nr_error(p_nr_error),
 .nw_req(p_nw_req),
 .nw_grant(p_nw_grant),
 .nw_addr(p_nw_addr),
 .nw_beats(p_nw_beats),
 .nw_data(p_nw_data),
 .nw_strb(p_nw_strb),
 .nw_take(p_nw_take),
 .nw_done(p_nw_done),
 .nw_error(p_nw_error),
 .nw_pending_b(p_nw_pending_b),
 .sa_cmdValid(sa_cmdValid[1:0]),
 .sa_cmdReady(sa_cmdReady[1:0]),
 .sa_cmdLegal(sa_cmdLegal[1:0]),
 .sa_cmdTag(sa_cmdTag[1:0]),
 .sa_cmdMode(sa_cmdMode[1:0]),
 .sa_cmdM(sa_cmdM[1:0]),
 .sa_cmdN(sa_cmdN[1:0]),
 .sa_cmdK(sa_cmdK[1:0]),
 .sa_cmdAccumulate(sa_cmdAccumulate[1:0]),
 .sa_cmdDefer(sa_cmdDefer[1:0]),
 .sa_inValid(sa_inValid[1:0]),
 .sa_inReady(sa_inReady[1:0]),
 .sa_a(sa_a[1:0]),
 .sa_b(sa_b[1:0]),
 .sa_outValid(sa_outValid[1:0]),
 .sa_outReady(sa_outReady[1:0]),
 .sa_outData(sa_outData[1:0]),
 .sa_outMask(sa_outMask[1:0]),
 .sa_outTag(sa_outTag[1:0]),
 .sa_outIndex(sa_outIndex[1:0]),
 .sa_outMode(sa_outMode[1:0]),
 .core_products(cp),
 .core_total(ct),
 .core_overlap(co),
 .core_wait(cw),
 .core_idle(ci),
 .mirror_mem_we(mirror_mem_we[1:0]),.mirror_mem_re(mirror_mem_re[1:0]),.mirror_mem_wa(mirror_mem_wa[1:0]),.mirror_mem_ra(mirror_mem_ra[1:0]),.mirror_mem_wd(mirror_mem_wd[1:0]),.mirror_mem_rd(mirror_mem_rd[1:0]));
 p125_graph74_chain_app chain31(.sppf_mirror_we,.sppf_mirror_re,.sppf_mirror_wa,.sppf_mirror_ra,.sppf_mirror_wd,.sppf_mirror_rd,
  .sppf_history_we,.sppf_history_re,.sppf_history_wa,.sppf_history_ra,.sppf_history_wd,.sppf_history_rd,
  .sppf_align_we,.sppf_align_re,.sppf_align_wa,.sppf_align_ra,.sppf_align_wd,.sppf_align_rd,.retire_lwe(retire_lwe[3:2]),.retire_hwe(retire_hwe[3:2]),.retire_re(retire_re[3:2]),.retire_wa(retire_wa[3:2]),.retire_ra(retire_ra[3:2]),.retire_select(retire_select[3:2]),.retire_wd(retire_wd[3:2]),.retire_lrd(retire_lrd[3:2]),.retire_hrd(retire_hrd[3:2]),
 .clk(clk),
 .rst_n(rst_n),
 .enable(p31_enable),
 .next_tag(sa_cmdTag[3:2]),
 .rt_enable(c_enable),
 .rt_cfg_valid(c_cfg_valid),
 .rt_cfg_ready(c_cfg_ready),
 .rt_cfg_pixels(c_cfg_pixels),
 .rt_cfg_k(c_cfg_k),
 .rt_cfg_cout(c_cfg_cout),
 .rt_cfg_nt_log2(c_cfg_nt_log2),
 .rt_cfg_shift(c_cfg_shift),
 .rt_retire_credit(c_retire_credit),
 .rt_s_valid(c_s_valid),
 .rt_s_ready(c_s_ready),
 .rt_s_data(c_s_data),
 .rt_s_tile(c_s_tile),
 .rt_s_group(c_s_group),
 .rt_s_row(c_s_row),
 .rt_s_count(c_s_count),
 .rt_s_lanes(c_s_lanes),
 .rt_w_valid(c_w_valid),
 .rt_bias_valid(c_bias_valid),
 .rt_w_addr(c_w_addr),
 .rt_w_data(c_w_data),
 .rt_w_part_mask(c_w_part_mask),
 .rt_bias_addr(c_bias_addr),
 .rt_bias_data(c_bias_data),
 .rt_m_valid(c_m_valid),
 .rt_m_ready(c_m_ready),
 .rt_m_raw(c_m_raw),
 .rt_m_quant(c_m_quant),
 .rt_m_activated(c_m_activated),
 .rt_m_mask(c_m_mask),
 .rt_m_tag(c_m_tag),
 .rt_protocol_error(c_protocol_error),
 .rt_done(c_done),
 .rt_owner_products(c_owner_products),
 .ddr_valid(chain_valid),.ddr_ready(chain_ready),.ddr_data(chain_data),.ddr_addr(chain_addr),
 .ddr_flush(chain_flush),.ddr_last(chain_last),.mirror_error(chain_mirror_error),
 .s_valid(p31_s_valid),
 .s_ready(p31_s_ready),
 .s_data(p31_s_data),
 .s_tag(p31_s_tag),
 .weights_ready(p31_weights_ready),.w_part_mask(p31_w_part_mask),
 .w_valid(p31_w_valid),
 .bias_valid(p31_bias_valid),
 .w_addr(p31_w_addr),
 .w_data(p31_w_data),
 .bias_addr(p31_bias_addr),
 .bias_data(p31_bias_data),
 .m_valid(p31_m_valid),
 .m_ready(p31_m_ready),
 .m_raw(p31_m_raw),
 .m_quant(p31_m_quant),
 .m_activated(p31_m_activated),
 .m_mask(p31_m_mask),
 .m_tag(p31_m_tag),
 .mirror_valid(p31_mirror_valid),
 .mirror_ready(p31_mirror_ready),
 .mirror_data(p31_mirror_data),
 .mirror_index(p31_mirror_index),
 .protocol_error(p31_protocol_error),
 .done(p31_done),
 .useful_products(p31_useful_products),
 .products(p31_products),
 .core_products(cp),
 .core_total(ct),
 .core_overlap(co),
 .core_wait(cw),
 .core_idle(ci),
 .mirror_mem_we(mirror_mem_we[3:2]),.mirror_mem_re(mirror_mem_re[3:2]),.mirror_mem_wa(mirror_mem_wa[3:2]),.mirror_mem_ra(mirror_mem_ra[3:2]),.mirror_mem_wd(mirror_mem_wd[3:2]),.mirror_mem_rd(mirror_mem_rd[3:2]));
 p125_shared_compute4 shared(.clk,.rst_n,
 .sa_cmdValid(sa_cmdValid),
 .sa_cmdReady(sa_cmdReady),
 .sa_cmdLegal(sa_cmdLegal),
 .sa_cmdTag(sa_cmdTag),
 .sa_cmdMode(sa_cmdMode),
 .sa_cmdM(sa_cmdM),
 .sa_cmdN(sa_cmdN),
 .sa_cmdK(sa_cmdK),
 .sa_cmdAccumulate(sa_cmdAccumulate),
 .sa_cmdDefer(sa_cmdDefer),
 .sa_inValid(sa_inValid),
 .sa_inReady(sa_inReady),
 .sa_a(sa_a),
 .sa_b(sa_b),
 .sa_outValid(sa_outValid),
 .sa_outReady(sa_outReady),
 .sa_outData(sa_outData),
 .sa_outMask(sa_outMask),
 .sa_outTag(sa_outTag),
 .sa_outIndex(sa_outIndex),
 .sa_outMode(sa_outMode),
 .products(cp),.useful_products(ct),.overlap_cycles(co),.capture_wait(cw),.idle(ci),.protocol_error(core_error),
 .op0_feed(),.op1_feed(),.op0_feed_op1_retire(),.op1_feed_op0_retire());
endmodule

// Exactly1920 logical128-bit words per bank; no extra RAM read latency.
module p125_feature_storage_pool(
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[2:0][3:0]s_we,s_re,
 input logic[2:0][3:0][10:0]s_wa,s_ra,
 input logic[2:0][3:0][127:0]s_wd,output logic[2:0][3:0][127:0]s_rd,
 output logic protocol_error
);
 wire[1:0]owner=phase;
 wire[3:0]we=s_we[owner],re=s_re[owner];
 wire[3:0][10:0]wa=s_wa[owner],ra=s_ra[owner];
 wire[3:0][127:0]wd=s_wd[owner];logic[3:0][127:0]q;
 for(genvar b=0;b<4;b++)begin:bank
  (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:1919];
  always_ff@(posedge clk)begin
   if(we[b])mem[wa[b]]<=wd[b];
   if(re[b])q[b]<=mem[ra[b]];
  end
 end
 for(genvar c=0;c<3;c++)assign s_rd[c]=q;
 // Independent sticky checks remove the owner/address mux from each comparator.
 // An inactive request already violates ownership, so checking its address as
 // well cannot introduce a new externally visible error.
 (* syn_preserve=1 *)logic[2:0]client_error;
 (* syn_preserve=1 *)logic phase_error;
 assign protocol_error=phase_error||(|client_error);
 always_ff@(posedge clk)begin
  if(!rst_n)phase_error<=0;
  else if(phase>2)phase_error<=1;
 end
 for(genvar c=0;c<3;c++)begin:client_checks
  wire[3:0]bad_address,collision;
  for(genvar b=0;b<4;b++)begin:bank_checks
   assign bad_address[b]=(s_we[c][b]&&s_wa[c][b]>=1920)||
                         (s_re[c][b]&&s_ra[c][b]>=1920);
   assign collision[b]=s_we[c][b]&&s_re[c][b]&&s_wa[c][b]==s_ra[c][b];
  end
  always_ff@(posedge clk)begin
   if(!rst_n)client_error[c]<=0;
   else if((phase!=2'(c)&&(|s_we[c]|| |s_re[c]))||(|bad_address)||(|collision))
    client_error[c]<=1;
  end
 end
endmodule

// No arbitration between concurrent retirements. Regions retain their own
// physical1R1W ports and all old valid/mask/credit state stays in controllers.
module p125_retirement_storage_pool(
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[4:0][1:0]s_select,
 input logic[4:0]s_lwe,s_hwe,s_re,input logic[4:0][8:0]s_wa,s_ra,
 input logic[4:0][3:0][65:0]s_wd,output logic[4:0][3:0][65:0]s_lrd,s_hrd,
 output logic protocol_error
);
 logic[1:0][1:0]rsel,selected_mesh_q;
 logic[1:0][7:0][32:0]bank_rd;
 logic[1:0]lwe,hwe,re;logic[1:0][8:0]wa,ra;
 logic[1:0][3:0][65:0]wd,lrd,hrd;logic generic_read_region;
 always_comb begin
  lwe=0;hwe=0;re=0;wa=0;ra=0;wd=0;rsel=0;
  for(integer b=0;b<2;b++)begin
   if(phase==1)begin
    lwe[b]=s_lwe[4]&&((s_wa[4]>=128)==(b==1));
    hwe[b]=s_hwe[4]&&((s_wa[4]>=128)==(b==1));
    re[b]=s_re[4]&&((s_ra[4]>=128)==(b==1));rsel[b]=s_select[4];
    wa[b]=9'(s_wa[4]-(b==1?128:0));ra[b]=9'(s_ra[4]-(b==1?128:0));wd[b]=s_wd[4];
   end else begin
    lwe[b]=phase==2?s_lwe[b+2]:s_lwe[b];hwe[b]=phase==2?s_hwe[b+2]:s_hwe[b];
    re[b]=phase==2?s_re[b+2]:s_re[b];rsel[b]=phase==2?s_select[b+2]:s_select[b];
    wa[b]=phase==2?s_wa[b+2]:s_wa[b];ra[b]=phase==2?s_ra[b+2]:s_ra[b];
    wd[b]=phase==2?s_wd[b+2]:s_wd[b];
   end
  end
 end
 assign s_lrd[0]=lrd[0];assign s_hrd[0]=hrd[0];
 assign s_lrd[2]=lrd[0];assign s_hrd[2]=hrd[0];
 assign s_lrd[1]=lrd[1];assign s_hrd[1]=hrd[1];
 assign s_lrd[3]=lrd[1];assign s_hrd[3]=hrd[1];
 assign s_lrd[4]=lrd[generic_read_region];assign s_hrd[4]=hrd[generic_read_region];
 for(genvar b=0;b<2;b++)begin:regions
  localparam WORDS=b==0?128:256,AW=$clog2(WORDS);
  // The sole consumer needs one mesh's low/high132-bit word per edge.
  // XOR half placement gives four distinct read banks and eight write banks.
  always_ff@(posedge clk)if(re[b])selected_mesh_q[b]<=rsel[b];
  for(genvar k=0;k<8;k++)begin:paired_bank
   localparam logic[1:0]MESH=2'(k/2);
   wire write_enable=lwe[b]||hwe[b];
   wire[1:0]write_mesh=MESH^{1'b0,hwe[b]};
   wire[AW:0]write_address={wa[b][AW-1:0],hwe[b]};
   wire[32:0]write_data=wd[b][write_mesh][(k%2)*33+:33];
   wire read_enable=re[b]&&(MESH==rsel[b]||MESH==(rsel[b]^2'd1));
   wire[AW:0]read_address={ra[b][AW-1:0],MESH!=rsel[b]};
   (* syn_ramstyle="block_ram" *)logic[32:0]payload[0:2*WORDS-1];
   always_ff@(posedge clk)begin
    if(write_enable)payload[write_address]<=write_data;
    if(read_enable)bank_rd[b][k]<=payload[read_address];
   end
  end
  for(genvar t=0;t<4;t++)begin:selected_broadcast
   assign lrd[b][t]={bank_rd[b][{selected_mesh_q[b],1'b1}],bank_rd[b][{selected_mesh_q[b],1'b0}]};
   assign hrd[b][t]={bank_rd[b][{(selected_mesh_q[b]^2'd1),1'b1}],bank_rd[b][{(selected_mesh_q[b]^2'd1),1'b0}]};
  end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin protocol_error<=0;generic_read_region<=0;end
  else begin
   if(s_re[4])generic_read_region<=s_ra[4]>=128;
   if(phase>2)protocol_error<=1;
   if(phase==0&&(|(s_lwe[4:2]|s_hwe[4:2]|s_re[4:2])))protocol_error<=1;
   if(phase==1&&(|(s_lwe[3:0]|s_hwe[3:0]|s_re[3:0])))protocol_error<=1;
   if(phase==2&&(|(s_lwe[1:0]|s_hwe[1:0]|s_re[1:0])||s_lwe[4]||s_hwe[4]||s_re[4]))protocol_error<=1;
   for(integer b=0;b<2;b++)begin
    if((lwe[b]||hwe[b])&&wa[b]>=(b==0?128:256))protocol_error<=1;
    if(re[b]&&ra[b]>=(b==0?128:256))protocol_error<=1;
    if(lwe[b]&&hwe[b])protocol_error<=1;
    if((lwe[b]||hwe[b])&&re[b]&&wa[b]==ra[b])protocol_error<=1;
   end
   if((s_lwe[4]||s_hwe[4])&&s_wa[4]>=256)protocol_error<=1;
   if(s_re[4]&&s_ra[4]>=256)protocol_error<=1;
  end
 end
endmodule
