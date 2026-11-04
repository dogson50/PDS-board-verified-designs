module p125_graph74_chain_app(
 output logic[2:0]sppf_mirror_we,sppf_mirror_re,output logic[2:0][10:0]sppf_mirror_wa,sppf_mirror_ra,
 output logic[2:0][127:0]sppf_mirror_wd,input logic[2:0][127:0]sppf_mirror_rd,
 output logic[2:0]sppf_history_we,sppf_history_re,output logic[2:0][9:0]sppf_history_wa,sppf_history_ra,
 output logic[2:0][127:0]sppf_history_wd,input logic[2:0][127:0]sppf_history_rd,
 output logic sppf_align_we,sppf_align_re,output logic[8:0]sppf_align_wa,sppf_align_ra,
 output logic[143:0]sppf_align_wd,input logic[143:0]sppf_align_rd,
 output logic[1:0] retire_lwe,retire_hwe,retire_re,
 output logic[1:0][1:0]retire_select,
 output logic[1:0][8:0]retire_wa,retire_ra,
 output logic[1:0][3:0][65:0]retire_wd,
 input logic[1:0][3:0][65:0]retire_lrd,retire_hrd,
 input logic clk,rst_n,enable,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,input logic[63:0]s_tag,
 input logic[1:0]w_valid,bias_valid,weights_ready,input logic[1:0][1:0]w_part_mask,input logic[1:0][13:0]w_addr,input logic[1:0][255:0]w_data,
 input logic[1:0][7:0]bias_addr,input logic[1:0][31:0]bias_data,
 output logic[1:0]m_valid,input logic[1:0]m_ready,output logic[1:0][1023:0]m_raw,
 output logic[1:0][255:0]m_quant,m_activated,output logic[1:0][31:0]m_mask,output logic[1:0][23:0]m_tag,
 output logic[3:0]mirror_valid,input logic[3:0]mirror_ready,output logic[511:0]mirror_data,output logic[63:0]mirror_index,
 output logic protocol_error,output logic[1:0]done,
 output logic[63:0]useful_products,output logic[10:0]products
,
 input logic[1:0][15:0]next_tag,
 input logic[10:0]core_products,
 input logic[63:0]core_total,core_overlap,core_wait,
 input logic core_idle,
 output logic[4:0]ddr_valid,input logic[4:0]ddr_ready,
 output logic[4:0][255:0]ddr_data,output logic[4:0][31:0]ddr_addr,
 output logic[4:0]ddr_flush,ddr_last,output logic mirror_error
,
 output logic rt_enable,
 output logic[1:0] rt_cfg_valid,
 input logic[1:0] rt_cfg_ready,
 output logic[1:0][31:0] rt_cfg_pixels,
 output logic[1:0][15:0] rt_cfg_k,
 output logic[1:0][8:0] rt_cfg_cout,
 output logic[1:0][3:0] rt_cfg_nt_log2,
 output logic[1:0][4:0] rt_cfg_shift,
 output logic[1:0] rt_retire_credit,
 output logic[1:0] rt_s_valid,
 input logic[1:0] rt_s_ready,
 output logic[1:0][511:0] rt_s_data,
 output logic[1:0][15:0] rt_s_tile,
 output logic[1:0][15:0] rt_s_group,
 output logic[1:0][6:0] rt_s_row,
 output logic[1:0][6:0] rt_s_count,
 output logic[1:0][2:0] rt_s_lanes,
 output logic[1:0] rt_w_valid,
 output logic[1:0] rt_bias_valid,
 output logic[1:0][13:0] rt_w_addr,
 output logic[1:0][255:0] rt_w_data,
 output logic[1:0][1:0] rt_w_part_mask,
 output logic[1:0][7:0] rt_bias_addr,
 output logic[1:0][31:0] rt_bias_data,
 input logic[1:0] rt_m_valid,
 output logic[1:0] rt_m_ready,
 input logic[1:0][1023:0] rt_m_raw,
 input logic[1:0][255:0] rt_m_quant,
 input logic[1:0][255:0] rt_m_activated,
 input logic[1:0][31:0] rt_m_mask,
 input logic[1:0][23:0] rt_m_tag,
 input logic rt_protocol_error,
 input logic[1:0] rt_done,
 input logic[1:0][63:0] rt_owner_products
,
 output logic[1:0] mirror_mem_we,mirror_mem_re,
 output logic[1:0][12:0]mirror_mem_wa,mirror_mem_ra,
 output logic[1:0][255:0]mirror_mem_wd,input logic[1:0][255:0]mirror_mem_rd
);

 wire pixel_fork_ready;wire[1:0]pixel_fork_valid,pixel_fork_accept;wire[320:0]pixel_fork_data;
 wire[3:0]pool_mv,pool_mr;wire[511:0]pool_md;wire[63:0]pool_mi;
 wire pixel35_ready,pixel35_valid,pixel35_accept,pixel35_error,pixel35_done;
 wire[127:0]pixel35_quant,pixel35_act;wire[63:0]pixel35_tag;wire pixel35_last;
 wire[15:0]retire35_before;wire[4:0]mirror_errors;
 assign mirror_error=(|mirror_errors)||pixel35_error;
 p125_stream_fork #(.W(321)) split31(.clk,.rst_n,.s_valid(pixel_valid),.s_ready(pixel_fork_ready),
  .s_data({(pixel_tag[55:24]==399&&pixel_tag[23:8]==7),pixel_tag,pixel_quant,pixel_act}),
  .m_valid(pixel_fork_valid),.m_ready(pixel_fork_accept),.m_data(pixel_fork_data));
 assign pixel_fork_accept[0]=sppf_ready;
 p125_feature_mirror_packets_external #(.H(20),.W(20),.G(8),.EPOCH(0),.ACT_BASE(32'h11a4a800),.QUANT_BASE(32'h17300000)) mirror31(
  .clk,.rst_n,.s_valid(pixel_fork_valid[1]),.s_ready(pixel_fork_accept[1]),
  .s_quant(pixel_fork_data[255:128]),.s_activated(pixel_fork_data[127:0]),.s_tag(pixel_fork_data[319:256]),.s_last(pixel_fork_data[320]),
  .m_valid(ddr_valid[0]),.m_ready(ddr_ready[0]),.m_data(ddr_data[0]),.m_addr(ddr_addr[0]),
  .m_flush(ddr_flush[0]),.m_last(ddr_last[0]),.protocol_error(mirror_errors[0]),.done(),
 .mirror_mem_we(mirror_mem_we[0]),
 .mirror_mem_re(mirror_mem_re[0]),
 .mirror_mem_wa(mirror_mem_wa[0]),
 .mirror_mem_ra(mirror_mem_ra[0]),
 .mirror_mem_wd(mirror_mem_wd[0]),
 .mirror_mem_rd(mirror_mem_rd[0]));
 assign mirror_valid[0]=pool_mv[0];assign pool_mr[0]=mirror_ready[0];
 assign mirror_data[127:0]=pool_md[127:0];assign mirror_index[15:0]=pool_mi[15:0];
 for(genvar b=1;b<4;b++)begin:pool_mirrors
  wire[1:0]v,r;wire[143:0]data;
  p125_stream_fork #(.W(144)) split(.clk,.rst_n,.s_valid(pool_mv[b]),.s_ready(pool_mr[b]),
   .s_data({pool_mi[b*16+:16],pool_md[b*128+:128]}),.m_valid(v),.m_ready(r),.m_data(data));
  assign mirror_valid[b]=v[0];assign r[0]=mirror_ready[b];
  assign mirror_data[b*128+:128]=data[127:0];assign mirror_index[b*16+:16]=data[143:128];
  localparam BASE=b==1?32'h11a57100:b==2?32'h11a63a00:32'h11a70300;
  p125_activation_mirror_packets #(.H(20),.W(20),.G(8),.EPOCH(0),.ACT_BASE(BASE),.EXTERNAL(1)) mirror_pool(
   .memory_we(sppf_mirror_we[b-1]),.memory_re(sppf_mirror_re[b-1]),.memory_wa(sppf_mirror_wa[b-1]),.memory_ra(sppf_mirror_ra[b-1]),
   .memory_wd(sppf_mirror_wd[b-1]),.memory_rd(sppf_mirror_rd[b-1]),
   .clk,.rst_n,.s_valid(v[1]),.s_ready(r[1]),.s_quant(128'd0),.s_activated(data[127:0]),
   .s_tag({8'd0,32'(data[143:128]/8),16'(data[143:128]%8),8'd0}),.s_last(data[143:128]==3199),
   .m_valid(ddr_valid[b]),.m_ready(ddr_ready[b]),.m_data(ddr_data[b]),.m_addr(ddr_addr[b]),
   .m_flush(ddr_flush[b]),.m_last(ddr_last[b]),.protocol_error(mirror_errors[b]),.done());
 end
 p125_retire_channels #(.PIXELS(400),.COUT(256),.EPOCH(0),.EXTERNAL_ENCODING(1)) pixels35(.s_encoding({4{2'd1}}),.retire_lwe(retire_lwe[1]),.retire_hwe(retire_hwe[1]),.retire_re(retire_re[1]),.retire_wa(retire_wa[1]),.retire_ra(retire_ra[1]),.retire_select(retire_select[1]),.retire_wd(retire_wd[1]),.retire_lrd(retire_lrd[1]),.retire_hrd(retire_hrd[1]),.clk,.rst_n,
  .s_valid(cv[1]&&m_ready[1]),.s_ready(pixel35_ready),.s_quant(quant[1]),.s_activated(act[1]),.s_mask(mask[1]),.s_tag(tag[1]),
  .m_valid(pixel35_valid),.m_ready(pixel35_accept),.m_quant(pixel35_quant),.m_activated(pixel35_act),.m_tag(pixel35_tag),.m_last(pixel35_last),
  .protocol_error(pixel35_error),.done(pixel35_done),.read_watermark(retire35_before));
 p125_feature_mirror_packets_external #(.H(20),.W(20),.G(16),.EPOCH(0),.ACT_BASE(32'h11a7cc00),.QUANT_BASE(32'h17310000)) mirror35(
  .clk,.rst_n,.s_valid(pixel35_valid),.s_ready(pixel35_accept),.s_quant(pixel35_quant),.s_activated(pixel35_act),.s_tag(pixel35_tag),.s_last(pixel35_last),
  .m_valid(ddr_valid[4]),.m_ready(ddr_ready[4]),.m_data(ddr_data[4]),.m_addr(ddr_addr[4]),
  .m_flush(ddr_flush[4]),.m_last(ddr_last[4]),.protocol_error(mirror_errors[4]),.done(),
 .mirror_mem_we(mirror_mem_we[1]),
 .mirror_mem_re(mirror_mem_re[1]),
 .mirror_mem_wa(mirror_mem_wa[1]),
 .mirror_mem_ra(mirror_mem_ra[1]),
 .mirror_mem_wd(mirror_mem_wd[1]),
 .mirror_mem_rd(mirror_mem_rd[1]));
 wire we=1'b0;
 wire input_error=s_valid&&s_ready&&(s_tag[63:56]!=0||s_tag[55:24]>=400||s_tag[23:8]>=16||s_tag[7:0]!=0);
 logic input_error_sticky;always_ff@(posedge clk)if(!rst_n)input_error_sticky<=0;else if(input_error)input_error_sticky<=1;
 wire[1:0]cv,cr,ce;wire[1:0][1023:0]raw;wire[1:0][255:0]quant,act;wire[1:0][31:0]mask;wire[1:0][23:0]tag;
 wire pixel_valid,pixel_ready,pixel_error,pixel_done;wire[127:0]pixel_quant,pixel_act;wire[63:0]pixel_tag;wire[15:0]retire_before;
 p125_retire_channels #(.EXTERNAL_ENCODING(1)) pixels31(.s_encoding({4{2'd1}}),.retire_lwe(retire_lwe[0]),.retire_hwe(retire_hwe[0]),.retire_re(retire_re[0]),.retire_wa(retire_wa[0]),.retire_ra(retire_ra[0]),.retire_select(retire_select[0]),.retire_wd(retire_wd[0]),.retire_lrd(retire_lrd[0]),.retire_hrd(retire_hrd[0]),.clk,.rst_n,.s_valid(cv[0]&&m_ready[0]),.s_ready(pixel_ready),.s_quant(quant[0]),.s_activated(act[0]),.s_mask(mask[0]),.s_tag(tag[0]),
  .m_valid(pixel_valid),.m_ready(pixel_fork_ready),.m_quant(pixel_quant),.m_activated(pixel_act),.m_tag(pixel_tag),.m_last(),.protocol_error(pixel_error),.done(pixel_done),.read_watermark(retire_before));
 // The independent RAW32 observation sink accepts the same post transaction.
 assign cr[0]=pixel_ready&&m_ready[0];assign m_valid[0]=cv[0]&&pixel_ready;
 assign cr[1]=m_ready[1]&&pixel35_ready;assign m_valid[1]=cv[1]&&pixel35_ready;assign m_raw=raw;assign m_quant=quant;assign m_activated=act;assign m_mask=mask;assign m_tag=tag;
 wire sppf_valid,sppf_ready,sppf_consumer_ready,sppf_error;wire[127:0]sppf_data;wire[15:0]sppf_index;wire[1:0]sppf_branch;wire[7:0]sppf_epoch;
 wire[31:0]sppf_inputs,sppf_outputs;
 p125_sppf_stream #(.EXTERNAL_POOL(1)) sppf(
  .history_we(sppf_history_we),.history_re(sppf_history_re),.history_wa(sppf_history_wa),.history_ra(sppf_history_ra),
  .history_wd(sppf_history_wd),.history_rd(sppf_history_rd),
  .align_we(sppf_align_we),.align_re(sppf_align_re),.align_wa(sppf_align_wa),.align_ra(sppf_align_ra),.align_wd(sppf_align_wd),.align_rd(sppf_align_rd),.clk,.rst_n,.epoch(8'd0),.s_valid(pixel_fork_valid[0]),.s_ready(sppf_ready),.s_data(pixel_fork_data[127:0]),
  .m_valid(sppf_valid),.m_ready(sppf_consumer_ready),.m_data(sppf_data),.m_index(sppf_index),.m_branch(sppf_branch),.m_epoch(sppf_epoch),
  .mirror_valid(pool_mv),.mirror_ready(pool_mr),.mirror_data(pool_md),.mirror_index(pool_mi),.protocol_error(sppf_error),.input_words(sppf_inputs),.output_words(sppf_outputs));

 logic configured;
 always_ff@(posedge clk)if(!rst_n)configured<=0;else if(enable&&(&rt_cfg_ready))configured<=1;
 wire[1:0]input_ready;wire[1:0][511:0]input_data;
 wire[1:0][15:0]input_tile,input_group;wire[1:0][6:0]input_row,input_count;
 assign s_ready=input_ready[0];assign sppf_consumer_ready=input_ready[1];
 assign input_data[0]={384'd0,s_data};assign input_data[1]={384'd0,sppf_data};
 assign input_tile[0]=16'(s_tag[55:24]>>5);assign input_row[0]=7'(s_tag[55:24]&31);assign input_group[0]=s_tag[23:8];
 assign input_tile[1]=sppf_index>>8;assign input_row[1]=7'((sppf_index>>3)&31);assign input_group[1]={11'd0,sppf_branch,sppf_index[2:0]};
 for(genvar f=0;f<2;f++)assign input_count[f]=400-input_tile[f]*32>=32?7'd32:7'(400-input_tile[f]*32);
 wire pool_error;wire[1:0][63:0]owner_products;
 assign ce={2{pool_error}};
 assign rt_enable=enable;
 assign rt_cfg_valid={2{enable&&!configured}};
 assign rt_cfg_pixels={32'd400,32'd400};
 assign rt_cfg_k={16'd512,16'd256};
 assign rt_cfg_cout={9'd256,9'd128};
 assign rt_cfg_nt_log2={4'd3,4'd2};
 assign rt_cfg_shift={5'd7,5'd6};
 assign rt_retire_credit=weights_ready & {(next_tag[1]/8<retire35_before+2),(next_tag[0]/4<retire_before+2)};
 assign rt_s_valid={sppf_valid,s_valid};
 assign input_ready=rt_s_ready;
 assign rt_s_data=input_data;
 assign rt_s_tile=input_tile;
 assign rt_s_group=input_group;
 assign rt_s_row=input_row;
 assign rt_s_count=input_count;
 assign rt_s_lanes={3'd1,3'd1};
 assign rt_w_valid=w_valid;
 assign rt_bias_valid=bias_valid;
 assign rt_w_addr=w_addr;
 assign rt_w_data=w_data;
 assign rt_w_part_mask=w_part_mask;
 assign rt_bias_addr=bias_addr;
 assign rt_bias_data=bias_data;
 assign cv=rt_m_valid;
 assign rt_m_ready=cr;
 assign raw=rt_m_raw;
 assign quant=rt_m_quant;
 assign act=rt_m_activated;
 assign mask=rt_m_mask;
 assign tag=rt_m_tag;
 assign pool_error=rt_protocol_error;
 assign done=rt_done;
 assign owner_products=rt_owner_products;

 wire shared_error=1'b0;wire compute_idle;wire[63:0]overlap,capture_wait,op31_feed,op35_feed,op31_feed_op35_retire,op35_feed_op31_retire;
 assign protocol_error=mirror_error||input_error_sticky||we||(|ce)||pixel_error||sppf_error||shared_error;
 assign products=core_products;assign useful_products=core_total;
 assign overlap=core_overlap;assign capture_wait=core_wait;assign compute_idle=core_idle;
 assign op31_feed=0;assign op35_feed=0;assign op31_feed_op35_retire=0;assign op35_feed_op31_retire=0;
endmodule
