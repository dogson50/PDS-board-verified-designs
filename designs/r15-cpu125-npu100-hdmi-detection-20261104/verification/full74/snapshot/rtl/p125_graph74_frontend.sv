// Two bounded runtime contexts, one A-read port per physical row bank,
// one shared feed pipeline and one shared exact postprocessing path.
// Context weight stores retain explicit independent 1R1W ports. All A writes
// arbitrate at acceptance; four load lanes never imply a multiported RAM.
module p125_graph74_frontend #(
 parameter MAX_GROUPS=144,B0_WORDS=9216,B1_WORDS=9216,LUT_FILE="silu.mem",EXTERNAL_UPPER=0,UNIFIED_BIAS_PORT=0,PACKET_METADATA=0,POST_PAGE_REUSE=0,BOUND_K=0,BOUND_G=0,BOUND_B=0,
 localparam ADEPTH=512,AA=$clog2(ADEPTH),
 KB=BOUND_K?$clog2(MAX_GROUPS*16+1):16,
 GB=BOUND_G?$clog2(MAX_GROUPS+1):16,
 BB=BOUND_B?$clog2((B0_WORDS>B1_WORDS?B0_WORDS:B1_WORDS)+1):16
)(
 input wire post_page_phase,post_page_we,
 input wire[8:0]post_page_wa,post_page_ra,
 input wire[95:0]post_page_wd,output wire[95:0]post_page_rd,
 output logic upper_phase,
 output logic[31:0]upper_we,upper_re,output logic[31:0][8:0]upper_wa,upper_ra,
 output logic[31:0][71:0]upper_wd,input logic[31:0][71:0]upper_rd,
 output logic[1023:0]transform_bias,
 output logic[4:0]transform_shift,output logic[1:0]transform_activation,
 input logic[1055:0]transform_sum,
 input logic[255:0]transform_quant,transform_activated,
 output logic observed_read,
 input logic[3:0]packet_we,packet_re,
 input logic[3:0][9:0]packet_wa,packet_ra,
 input logic[3:0][255:0]packet_wd,output logic[3:0][255:0]packet_rd,
 input logic[3:0][13:0]packet_meta_wd,output logic[3:0][13:0]packet_meta_rd,
 input logic packet_phase,
 input logic generic_weight_phase,cfg_generic_weight_slot,

 input logic clk,rst_n,enable,
 input logic[1:0]cfg_valid,output logic[1:0]cfg_ready,
 input logic[1:0]cfg_prepared_mesh80,cfg_prepared_use64,
 input logic[1:0][31:0]cfg_pixels,
 input logic[1:0][15:0]cfg_k,
 input logic[1:0][8:0]cfg_cout,
 input logic[1:0][3:0]cfg_nt_log2,
 input logic[1:0][4:0]cfg_shift,
 input logic[1:0][1:0]cfg_activation,
 input logic[1:0]retire_credit,
 input logic[1:0]s_valid,output logic[1:0]s_ready,
 input logic[1:0][511:0]s_data,
 input logic[1:0][15:0]s_tile,s_group,
 input logic[1:0][6:0]s_row,s_count,
 input logic[1:0][2:0]s_lanes,
 input logic[1:0]w_valid,bias_valid,
 input logic[1:0][13:0]w_addr,input logic[1:0][255:0]w_data,
 input logic[1:0][1:0]w_part_mask,
 input logic[1:0][7:0]bias_addr,input logic[1:0][31:0]bias_data,
 output logic[1:0]m_valid,input logic[1:0]m_ready,
 output logic[1:0][1023:0]m_raw,
 output logic[1:0][255:0]m_quant,m_activated,
 output logic[1:0][31:0]m_mask,output logic[1:0][23:0]m_tag,
 output logic protocol_error,output logic[1:0]done,
 output logic[1:0][63:0]owner_products,
 output logic[1:0]sa_cmdValid,input logic[1:0]sa_cmdReady,sa_cmdLegal,
 output logic[1:0][15:0]sa_cmdTag,output logic[1:0][1:0]sa_cmdMode,
 output logic[1:0][6:0]sa_cmdM,sa_cmdN,output logic[1:0][15:0]sa_cmdK,
 output logic[1:0]sa_cmdAccumulate,sa_cmdDefer,
 output logic[1:0]sa_inValid,input logic[1:0]sa_inReady,
 output logic[1:0][511:0]sa_a,sa_b,
 input logic[1:0]sa_outValid,output logic[1:0]sa_outReady,
 input logic[1:0][1023:0]sa_outData,input logic[1:0][31:0]sa_outMask,
 input logic[1:0][15:0]sa_outTag,input logic[1:0][4:0]sa_outIndex,
 input logic[1:0][1:0]sa_outMode,input logic[10:0]sa_products
);
`ifndef SYNTHESIS
 wire resource_fault_data=$test$plusargs("FAULT_DATA");
 wire resource_fault_control=$test$plusargs("FAULT_CONTROL");
`else
 wire resource_fault_data=1'b0,resource_fault_control=1'b0;
`endif
 function automatic[4:0]output_tiles(input[8:0]channels);
  return {1'b0,channels[8:5]}+5'(|channels[4:0]);
 endfunction
 logic generic_weight_slot;
 always_ff@(posedge clk)begin
  if(!rst_n)generic_weight_slot<=0;
  else if(cfg_valid[0]&&cfg_ready[0])generic_weight_slot<=cfg_generic_weight_slot;
 end
 logic[1:0]mesh64,native144,mode80;logic[1:0]active;
 // SPFF owns the shared banks from reset, including PAD history init.
 assign upper_phase=mode80[0];
 wire[1:0]cfg_mesh80,cfg_use64,cfg_expected_mesh80,cfg_expected_use64;
 for(genvar f=0;f<2;f++)begin:mesh_shape
  assign cfg_expected_mesh80[f]=generic_weight_phase&&f==0&&cfg_cout[f]==80&&(cfg_pixels[f]==1600||cfg_pixels[f]==6400)&&
                       (cfg_k[f]==576||cfg_k[f]==720||cfg_k[f]==1152);
  assign cfg_expected_use64[f]=generic_weight_phase&&f==0&&(cfg_cout[f]==16||cfg_expected_mesh80[f]);
  assign cfg_mesh80[f]=generic_weight_phase&&f==0&&cfg_prepared_mesh80[f];
  assign cfg_use64[f]=generic_weight_phase&&f==0&&(cfg_cout[f]==16||cfg_mesh80[f]);
 end
 // Capture a canonical loop boundary on the existing configuration edge.
 logic[1:0][26:0]last_full_block;
 logic[1:0][5:0]tail_pixels;
 logic[1:0][4:0]out_row;
 logic[1:0][3:0]output_tile_count;
 logic[1:0][15:0]out_stripe;
 logic[1:0][KB-1:0]ksize;logic[1:0][GB-1:0]groups;
 logic[1:0][15:0]stripes,fill_stripe,exec_stripe;
 logic[1:0][8:0]cout;logic[1:0][3:0]ntlog,nt;
 logic[1:0][4:0]shift;logic[1:0][1:0]activation;logic[1:0][3:0]nt_count;
 logic[1:0][6:0]fill_pixel;logic[1:0][GB-1:0]fill_group;logic[1:0][BB-1:0]nbase;
 logic[1:0][1:0]ready_bank;
 logic write_prefer,write_owner;logic[1:0]can_fill;
 wire[1:0]put=s_valid&s_ready;
 logic feeding,feed_owner,rd_valid;logic[KB-1:0]read_k;
 logic[3:0]byte_q;logic[71:0]aq[0:63];
 logic[1:0][8:0]stripe_words,pack_word;logic[1:0][3:0]pack_byte;
 logic[8:0]read_word;logic[3:0]read_byte;
 wire inready=sa_inReady[feed_owner];
 wire rd=feeding&&read_k<ksize[feed_owner]&&(!rd_valid||inready);
 assign observed_read=rd;
 wire feed=rd_valid&&inready;
 wire last_feed=feed&&read_k==ksize[feed_owner]&&!rd;
 wire last_nt=({1'b0,nt[feed_owner]}+5'd1)=={1'b0,nt_count[feed_owner]};
 // Generic jobs reuse the full pool. Concurrent chain reservations are
 // context0[0,32), context1[32,96); each keeps both in-flight stripes.
 localparam A1_BASE=64;
 wire[31:0]a_read_index=(feed_owner?A1_BASE:0)+int'(exec_stripe[feed_owner][0])*int'(stripe_words[feed_owner])+int'(read_word);
 wire[AA-1:0]ra=AA'(a_read_index);
 logic pack_busy,pack_owner,pack_stripe,pack_last_group,pack_last_packet;
 logic[1:0]pack_phase,pack_final_phase;
 logic[6:0]pack_row,pack_lanes;
 logic[511:0]pack_payload;
 logic[3:0]pack_offset,pack_remaining;
 logic[8:0]pack_address;
 logic[63:0]write_row_q;
 always_ff@(posedge clk)if((|put)&&!native144[write_owner])begin
  for(integer row=0;row<64;row++)
   write_row_q[row]<=row>=fill_pixel[write_owner]&&
     (7'(row)-fill_pixel[write_owner])<s_lanes[write_owner];
 end
 wire pack_finish=pack_busy&&pack_phase==pack_final_phase;
 wire[31:0]a_write_index=32'(pack_address)+32'(pack_phase);
 wire[AA-1:0]wa=AA'(a_write_index);
 wire[4:0]take_total={1'b0,pack_byte[write_owner]}+5'd16;
 wire[1:0]take_full=take_total>=18?2'd2:2'd1;
 wire[3:0]take_remaining=4'(take_total-(take_full==2?18:9));
 wire take_last_group=({1'b0,fill_group[write_owner]}+(GB+1)'(1))=={1'b0,groups[write_owner]};
 wire take_last_packet=take_last_group&&fill_pixel[write_owner]+s_lanes[write_owner]>=fill_m[write_owner];
 logic[3:0][71:0]phase_payload;
 logic[3:0][63:0]carry_payload;
 for(genvar lane=0;lane<4;lane++)begin:direct_pack
  // Constant byte windows, including the A11 default offset>=8 arm.
  always_comb begin
   case(pack_offset)
    4'd0:begin
     carry_payload[lane]={8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8]};
      2'd1:phase_payload[lane]={8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
     endcase
    end
    4'd1:begin
     carry_payload[lane]={pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0};
      2'd1:phase_payload[lane]={8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
     endcase
    end
    4'd2:begin
     carry_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
     endcase
    end
    4'd3:begin
     carry_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0,8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8]};
     endcase
    end
    4'd4:begin
     carry_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0,8'd0,8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8]};
     endcase
    end
    4'd5:begin
     carry_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0,8'd0,8'd0,8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8]};
     endcase
    end
    4'd6:begin
     carry_payload[lane]={8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8]};
     endcase
    end
    4'd7:begin
     carry_payload[lane]={8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+8+:8],pack_payload[lane*128+0+:8],8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+80+:8],pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8]};
     endcase
    end
    default:begin
     carry_payload[lane]={8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8]};
     case(pack_phase)
      2'd0:phase_payload[lane]={pack_payload[lane*128+0+:8],8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0,8'd0};
      2'd1:phase_payload[lane]={pack_payload[lane*128+72+:8],pack_payload[lane*128+64+:8],pack_payload[lane*128+56+:8],pack_payload[lane*128+48+:8],pack_payload[lane*128+40+:8],pack_payload[lane*128+32+:8],pack_payload[lane*128+24+:8],pack_payload[lane*128+16+:8],pack_payload[lane*128+8+:8]};
      default:phase_payload[lane]={8'd0,8'd0,8'd0,pack_payload[lane*128+120+:8],pack_payload[lane*128+112+:8],pack_payload[lane*128+104+:8],pack_payload[lane*128+96+:8],pack_payload[lane*128+88+:8],pack_payload[lane*128+80+:8]};
     endcase
    end
   endcase
  end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pack_busy<=0;pack_owner<=0;pack_stripe<=0;pack_last_group<=0;pack_last_packet<=0;
   pack_phase<=0;pack_final_phase<=0;pack_row<=0;pack_lanes<=0;
   pack_offset<=0;pack_remaining<=0;pack_address<=0;
   stripe_words<=0;pack_word<=0;pack_byte<=0;read_word<=0;read_byte<=0;
  end else begin
   if(pack_busy)begin
    if(pack_finish)pack_busy<=0;
    else pack_phase<=pack_phase+1;
   end
   // Final old write and acceptance of the next transaction may coincide.
   // Data/control for the new packet are used starting at the next edge.
   if((|put)&&!native144[write_owner])begin
    pack_busy<=1;pack_phase<=0;pack_owner<=write_owner;
    pack_stripe<=fill_stripe[write_owner][0];pack_last_group<=take_last_group;
    pack_last_packet<=take_last_packet;pack_row<=fill_pixel[write_owner];
    pack_lanes<=s_lanes[write_owner];
    pack_offset<=pack_byte[write_owner];pack_remaining<=take_remaining;
    pack_address<=9'((write_owner?A1_BASE:0)+int'(fill_stripe[write_owner][0])*int'(stripe_words[write_owner])+int'(pack_word[write_owner]));
    pack_final_phase<=take_full-1+2'(take_last_group&&take_remaining!=0);
    if(take_last_group)begin pack_word[write_owner]<=0;pack_byte[write_owner]<=0;end
    else begin pack_word[write_owner]<=pack_word[write_owner]+take_full;pack_byte[write_owner]<=take_remaining;end
   end
   for(integer f=0;f<2;f++)if(cfg_valid[f]&&cfg_ready[f])begin
    stripe_words[f]<=9'((35'(cfg_k[f]+17'd8)*35'd58255)>>19);pack_word[f]<=0;pack_byte[f]<=0;
   end
   if(|(sa_cmdValid&sa_cmdReady))begin read_word<=0;read_byte<=0;end
   if(rd)begin
    if(read_byte==8)begin read_word<=read_word+1;read_byte<=0;end
    else read_byte<=read_byte+1;
   end
  end
 end
 // pack_busy qualifies all consumers; accepted packets overwrite all512bits.
 always_ff@(posedge clk)begin
  if((|put)&&!native144[write_owner])pack_payload<=s_data[write_owner];
`ifndef SYNTHESIS
  if(!rst_n&&$test$plusargs("POISON_RESET"))
   pack_payload<={64{$test$plusargs("POISON_ALT")?8'h3c:8'ha5}};
`endif
 end

`ifndef SYNTHESIS
 logic p199_payload_initialized=0;
 integer p199_pack_reads=0;
 always_ff@(posedge clk)begin
  if(!rst_n)p199_payload_initialized<=0;
  else begin
   if((|put)&&!native144[write_owner])p199_payload_initialized<=1;
   if(pack_busy)begin
    if(!p199_payload_initialized)$fatal(1,"P199_UNINITIALIZED_PACK_PAYLOAD");
    p199_pack_reads++;
   end
  end
 end
`endif
 wire[13:0]br=14'(nbase[feed_owner]+read_k);
 wire[1:0][6:0]fill_m,exec_m;logic[1:0][6:0]mesh_m;
 
 for(genvar f=0;f<2;f++)begin:contexts
  assign cfg_ready[f]=!active[f]||done[f];
  assign fill_m[f]=last_full_block[f]=={11'd0,fill_stripe[f]}?
    {1'b0,tail_pixels[f]}:mesh_m[f];
  assign exec_m[f]=last_full_block[f]=={11'd0,exec_stripe[f]}?
    {1'b0,tail_pixels[f]}:mesh_m[f];
  assign can_fill[f]=active[f]&&!done[f]&&fill_stripe[f]<stripes[f]&&!ready_bank[f][fill_stripe[f][0]];
  assign sa_cmdValid[f]=rst_n&&enable&&active[f]&&!feeding&&retire_credit[f]&&exec_stripe[f]<stripes[f]&&ready_bank[f][exec_stripe[f][0]];
  assign sa_cmdTag[f]=(exec_stripe[f]<<ntlog[f])|{12'd0,nt[f]};
  assign sa_cmdMode[f]=mesh64[f]?2'd0:2'd1;assign sa_cmdM[f]=exec_m[f];
  assign sa_cmdN[f]=mesh64[f]?7'd16:({1'b0,cout[f][8:5]}=={1'b0,nt[f]}?{2'b0,cout[f][4:0]}:7'd32);
  assign sa_cmdK[f]=ksize[f]^16'(resource_fault_control);assign sa_cmdAccumulate[f]=0;assign sa_cmdDefer[f]=0;
  assign sa_inValid[f]=feeding&&feed_owner==f&&rd_valid;
 end
 always_comb begin
  write_owner=write_prefer;
  if(!(s_valid[write_prefer]&&can_fill[write_prefer])&&s_valid[!write_prefer]&&can_fill[!write_prefer])write_owner=!write_prefer;
  s_ready=0;s_ready[write_owner]=rst_n&&can_fill[write_owner]&&(!pack_busy||pack_finish);
 end
 // One1R1W physical memory per row. Ownership/stripe partitions remain
 // disjoint until the last N feed releases that stripe.
 // Adjacent rows map one-to-one to four physical carry banks.
 // A bank contains8 rows x2 owners; both accesses belong to pack_phase0.
 wire[3:0][63:0]carry_q;
 for(genvar bank=0;bank<4;bank++)begin:carry_banks
  wire[1:0]delta=2'(bank)-pack_row[1:0];
  wire[6:0]selected_row=pack_row+7'(delta);
  wire[4:0]address={pack_owner,selected_row[5:2]};
  wire[1:0]lane=2'(selected_row-pack_row);
  wire[63:0]next_carry=carry_payload[lane];
  (* syn_ramstyle="lut_ram" *)logic[63:0]mem[0:31];
  assign carry_q[bank]=mem[address];
  always_ff@(posedge clk)
   if(pack_busy&&pack_phase==0&&selected_row<64&&selected_row<pack_row+pack_lanes)
    mem[address]<=next_carry;
 end
 // The native op3/4 phase reuses the32 existing compact A BRAMs.
 // Each18bit native word contains two pixel bytes plus their9bit padding.
 // Fourpixel x16channel writes use all32physical1W ports at one address.
 // Reads use one address perbank, returning64pixel bytes at the same edge.
 wire[8:0]native_shared_wa=9'((fill_stripe[write_owner][0]?144:0)+
                                  (int'(fill_group[write_owner])<<4)+(int'(fill_pixel[write_owner])>>2));
 logic[3:0]native_byte_q;
 always_ff@(posedge clk)if(rd&&native144[feed_owner])native_byte_q<=read_k[3:0];
 wire[1:0][4:0][15:0][17:0]native_wstage,native_rstage;
 for(genvar plane=0;plane<2;plane++)begin:native_permutation
  for(genvar x=0;x<16;x++)begin:word
   assign native_wstage[plane][0][x]={1'b0,s_data[write_owner][(2*plane+1)*128+x*8+:8],
                                            1'b0,s_data[write_owner][(2*plane)*128+x*8+:8]};
   assign native_rstage[plane][0][x]=aq[2*x+plane][17:0];
   for(genvar level=0;level<4;level++)begin:butterfly
    assign native_wstage[plane][level+1][x]=fill_pixel[write_owner][level+2]?
       native_wstage[plane][level][x^(1<<level)]:native_wstage[plane][level][x];
    assign native_rstage[plane][level+1][x]=native_byte_q[level]?
       native_rstage[plane][level][x^(1<<level)]:native_rstage[plane][level][x];
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(native_put||(rd&&native144[feed_owner]))begin
   if(pack_busy||(active[1]&&!done[1]))$fatal(1,"Native A phase has live compact owner");
  end
  if(native_put&&s_lanes[write_owner]==4&&fill_pixel[write_owner][1:0]!=0)
   $fatal(1,"Native producer violated aligned4pixel packet contract");
  if(native_put&&native_shared_wa>=288)$fatal(1,"Native A address bound");
 end
`endif
 for(genvar r=0;r<64;r++)begin:abank

  wire[1:0]write_lane=2'(r-pack_row);
  wire[6:0]row_distance=7'(r)-pack_row;
  wire write_row=pack_busy&&write_row_q[r];
  wire[71:0]selected_phase=phase_payload[write_lane];
  wire[71:0]carry_word=(pack_phase==0&&pack_offset!=0)?{8'd0,carry_q[r%4]}:72'd0;
  wire[71:0]write_data=selected_phase|carry_word;
  if(r<32)begin:original_rows
   (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:ADEPTH-1];
   wire native_read=rd&&native144[feed_owner];
   wire[3:0]native_pair=4'(r/2)^read_k[3:0];
   wire[8:0]native_shared_ra=9'((exec_stripe[feed_owner][0]?144:0)+
                                 (int'(read_k[7:4])<<4)+int'(native_pair));
   wire native_bank_we=native_put&&(s_lanes[write_owner]==4||1'(r%2)==fill_pixel[write_owner][1]);
   wire[8:0]physical_wa=native_put?native_shared_wa:wa;
   wire[8:0]physical_ra=native_read?native_shared_ra:ra;
   wire[17:0]native_wdata=native_wstage[r%2][4][r/2];
   for(genvar byte_lane=0;byte_lane<8;byte_lane++)begin:byte_enable
    if(byte_lane<2)begin:native_capable
     wire native_we=native_bank_we&&(s_lanes[write_owner]==4||1'(byte_lane)==fill_pixel[write_owner][0]);
     always_ff@(posedge clk)if(write_row||native_we)
      mem[physical_wa][byte_lane*9+:9]<=native_put?native_wdata[byte_lane*9+:9]:write_data[byte_lane*9+:9];
    end else begin:compact_only
     always_ff@(posedge clk)if(write_row)mem[physical_wa][byte_lane*9+:9]<=write_data[byte_lane*9+:9];
    end
   end
   always_ff@(posedge clk)if(rd)aq[r]<=mem[physical_ra];
`ifndef SYNTHESIS
   always_ff@(posedge clk)if(rst_n)begin
    if(native_put&&write_row)$fatal(1,"Native/compact A simultaneous write");
    if(native_bank_we&&native_read&&physical_wa==physical_ra)$fatal(1,"Native physical A read/write alias");
   end
`endif
  end else begin:bounded_compact_upper
   // Only four actual Cout80 layers use this bounded two-stripe store.
   assign upper_we[r-32]=write_row&&mode80[pack_owner];
   assign upper_re[r-32]=rd&&mode80[feed_owner];
   assign upper_wa[r-32]={1'b0,wa[7:0]};assign upper_ra[r-32]={1'b0,ra[7:0]};
   assign upper_wd[r-32]=write_data;
   if(EXTERNAL_UPPER)begin:external_rows
    assign aq[r]=upper_rd[r-32];
   end else begin:original_storage
    (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:255];
    always_ff@(posedge clk)begin
     if(upper_we[r-32])mem[wa[7:0]]<=write_data;
     if(upper_re[r-32])aq[r]<=mem[ra[7:0]];
    end
   end
  end
  wire[7:0]native_aq=native_rstage[(r/2)%2][4][r/4][(r%2)*9+:8];
  for(genvar f=0;f<2;f++)begin
   if(r<32)assign sa_a[f][r*8+:8]=native144[feed_owner]?native_aq:aq[r][byte_q*8+:8];
   else assign sa_a[f][r*8+:8]=native144[feed_owner]?native_aq:(mesh64[feed_owner]?aq[r][byte_q*8+:8]:8'd0);
  end
 end
 logic[1:0][255:0]bq;
 // One physical B pool. Two chain owners have disjoint reservations;
 // otherwise completed contexts relinquish their storage to generic B0.
 localparam B1_BASE=1024,POOL_WORDS=9216,PAGES=9;
 wire write_weight=|w_valid;wire weight_owner=w_valid[1];
 wire[13:0]weight_wa=weight_owner?14'((generic_weight_phase?4608:B1_BASE)+w_addr[1]):w_addr[0];
 wire[13:0]weight_ra=14'(br+(generic_weight_phase?(generic_weight_slot?4608:0):(feed_owner?B1_BASE:0)));
 wire[1:0]weight_mask=w_part_mask[weight_owner];
 wire[255:0]weight_data=w_data[weight_owner]^256'(resource_fault_data);
 assign post_page_rd=POST_PAGE_REUSE?weight_q[8][95:0]:96'd0;
 wire[PAGES-1:0][255:0]weight_q;logic[3:0]weight_read_page;
 always_ff@(posedge clk)if(rd)weight_read_page<=weight_ra[13:10];
 // Only pages0..3 are weight-exclusive. Pairing them changes the
 // RAM geometry, not capacity or ports. Bit10 becomes a true RAM address
 // bit, removing two external page-output choices. Packet pages5..8
 // retain four independent1R1W interfaces and their original address bits.
 for(genvar pair=0;pair<1;pair++)begin:paired_weight_pages
  wire[1:0]half_we=weight_mask&{2{write_weight&&weight_wa[13:12]==pair}};
  wire page_read=rd&&weight_ra[13:12]==pair;
  wire[11:0]wa=weight_wa[11:0],ra=weight_ra[11:0];
  wire[255:0]word_q;
  wire[269:0]padded_data={7'd0,weight_data[255:128],7'd0,weight_data[127:0]};
  wire[269:0]read_data;
  (* syn_ramstyle="block_ram" *)logic[269:0]payload[0:4095];
  logic[269:0]mq;
  for(genvar lane=0;lane<30;lane++)begin:write_lanes
   always_ff@(posedge clk)if(half_we[lane/15])payload[wa][lane*9+:9]<=padded_data[lane*9+:9];
  end
  always_ff@(posedge clk)if(page_read)mq<=payload[ra];
  assign read_data=mq;
  assign word_q={read_data[262:135],read_data[127:0]};
  for(genvar p=0;p<4;p++)assign weight_q[4*pair+p]=word_q;
 end
 // Preserve all1024 words/page and both independent128-bit strobes.
 // Pad each half to135 bits so its write boundary is a native9-bit lane.
 for(genvar p=4;p<PAGES;p++)begin:shared_weight_pages
  wire queue_write,queue_read;wire[9:0]pa,pr;wire[255:0]pd;wire[13:0]stored_meta;
  wire weight_write=write_weight&&weight_wa[13:10]==p;
  wire weight_read=rd&&weight_ra[13:10]==p;
  wire post_shared=POST_PAGE_REUSE&&p==8&&post_page_phase;
`ifndef SYNTHESIS
  always_ff@(posedge clk)if(rst_n&&post_shared&&(weight_write||weight_read||queue_write||queue_read))
   $fatal(1,"I10B_POST_PAGE_PORT_COLLISION");
`endif
  if(p>=5)begin:phase_payload
   assign queue_write=packet_phase&&packet_we[p-5];
   assign queue_read=packet_phase&&packet_re[p-5];
   assign pa=post_shared?{1'b0,post_page_wa}:(queue_write?packet_wa[p-5]:weight_wa[9:0]);
   assign pr=post_shared?{1'b0,post_page_ra}:(queue_read?packet_ra[p-5]:weight_ra[9:0]);
   wire[255:0]native_data=queue_write?packet_wd[p-5]:weight_data;
   assign pd={native_data[255:96],post_shared?post_page_wd:native_data[95:0]};
   assign packet_rd[p-5]=weight_q[p];
   wire[13:0]native_meta=PACKET_METADATA&&queue_write?packet_meta_wd[p-5]:14'd0;
   assign stored_meta=native_meta;
   assign packet_meta_rd[p-5]=PACKET_METADATA?{tq[17:11],tq[8:2]}:14'd0;
`ifndef SYNTHESIS
   always_ff@(posedge clk)if(rst_n&&packet_phase&&(weight_write||weight_read))
    $fatal(1,"weight accesses packet-reserved B page");
`endif
  end else begin:weight_only
   assign queue_write=0;assign queue_read=0;assign stored_meta=0;
   assign pa=weight_wa[9:0];assign pr=weight_ra[9:0];assign pd=weight_data;
  end
  wire[1:0]half_we=post_shared?{1'b0,post_page_we}:{queue_write||(weight_write&&weight_mask[1]),queue_write||(weight_write&&weight_mask[0])};
  wire page_read=post_shared||queue_read||weight_read;
  wire[269:0]padded_data={7'd0,pd[255:128],7'd0,pd[127:0]};
  wire[269:0]read_data;
  // Fourteen full18-bit slices and a shared18-bit two-strobe tail.
  for(genvar half_id=0;half_id<2;half_id++)begin:halves
   for(genvar lane=0;lane<7;lane++)begin:full_slices
    (* syn_ramstyle="block_ram" *)logic[17:0]mem[0:1023];
    logic[17:0]q;
    always_ff@(posedge clk)begin
     if(half_we[half_id])mem[pa]<=pd[half_id*128+lane*18+:18];
     if(page_read)q<=mem[pr];
    end
    assign read_data[half_id*135+lane*18+:18]=q;
   end
  end
  (* syn_ramstyle="block_ram" *)logic[17:0]tail[0:1023];
  logic[17:0]tq;
  always_ff@(posedge clk)begin
   if(half_we[0])tail[pa][8:0]<={stored_meta[6:0],pd[127:126]};
   if(half_we[1])tail[pa][17:9]<={stored_meta[13:7],pd[255:254]};
   if(page_read)tq<=tail[pr];
  end
  assign read_data[134:126]=tq[8:0];assign read_data[269:261]=tq[17:9];
  assign weight_q[p]={read_data[262:135],read_data[127:0]};
 end
 wire[3:0][255:0]weight_mid={weight_q[7],weight_q[6],weight_q[5],weight_q[4]};
 logic[255:0]selected_weight;
 always_comb begin
  case(weight_read_page[3:2])
   2'd0:selected_weight=weight_q[0];
   2'd1:selected_weight=weight_mid[weight_read_page[1:0]];
   2'd2:selected_weight=weight_read_page[1:0]==0?weight_q[8]:256'bx;
   default:selected_weight='x;
  endcase
 end
 assign bq[0]=selected_weight;assign bq[1]=selected_weight;
 for(genvar f=0;f<2;f++)begin:weight_outputs
  logic weight_half_q;
  always_ff@(posedge clk)if(rd)weight_half_q<=nt[feed_owner][0];
  assign sa_b[f]=mode80[feed_owner]?{384'd0,(weight_half_q?bq[f][255:128]:bq[f][127:0])}:{256'd0,bq[f]};
 end
 wire live1=active[1]&&!done[1];
 wire[31:0]words0=32'(output_tiles(cout[0]))*ksize[0];
 wire weight_collision=(w_valid==2'b11)||
  (write_weight&&weight_wa>=POOL_WORDS)||(rd&&weight_ra>=POOL_WORDS)||
  (rd&&write_weight&&weight_ra==weight_wa)||
  (live1&&words0>B1_BASE&&active[0]&&!done[0])||
  (live1&&w_valid[0]&&w_addr[0]>=B1_BASE)||
  (cfg_valid[0]&&cfg_ready[0]&&live1&&(32'(output_tiles(cfg_cout[0]))*cfg_k[0])>B1_BASE)||
  (cfg_valid[1]&&cfg_ready[1]&&active[0]&&!done[0]&&words0>B1_BASE);
 // ceil(K/9)>32 iff K>288; ceil(K/9)>224 iff K>2016.
 // Compare full16-bit K, including invalid values, before any9-bit truncation.
 wire a_collision=(rd&&a_read_index>=ADEPTH)||
  (pack_busy&&a_write_index>=ADEPTH)||(rd&&pack_busy&&ra==wa)||
  (active[1]&&!done[1]&&active[0]&&!done[0]&&stripe_words[0]>9'd32)||
  (cfg_valid[0]&&cfg_ready[0]&&active[1]&&!done[1]&&cfg_k[0]>16'd288)||
  (cfg_valid[1]&&cfg_ready[1]&&active[0]&&!done[0]&&stripe_words[0]>9'd32)||
  (cfg_valid[1]&&cfg_ready[1]&&cfg_k[1]>16'd2016);
 wire out_owner=sa_outValid[1];wire post_ready,post_valid;
 wire[15:0]out_tag=sa_outTag[out_owner];wire[4:0]out_index=sa_outIndex[out_owner];
 wire[3:0]out_nt=4'(out_tag&((16'd1<<ntlog[out_owner])-1));
 // Two owners keep independent writes; channel bit3 becomes RAM address bit0.
 wire[2:0]bias_tile=mode80[out_owner]?out_nt[3:1]:out_nt[2:0];
 wire[3:0]bias_ra={bias_tile,out_index[0]};
 wire[15:0][31:0]bias_selected;
 generate if(UNIFIED_BIAS_PORT)begin:optimized_bias
 wire write_bias=|bias_valid;
 wire bias_writer=bias_valid[1];
 wire[7:0]bias_write_address=bias_addr[bias_writer];
 wire[31:0]bias_write_data=bias_data[bias_writer];
 wire[4:0]bias_read_address={generic_weight_phase?generic_weight_slot:out_owner,bias_ra};
 for(genvar bank=0;bank<8;bank++)begin:shared_bias_bank
  wire[63:0]word_value;
  (* syn_ramstyle="lut_ram" *)logic[31:0]mem0[0:31];
  always_ff@(posedge clk)if(write_bias&&{bias_write_address[4],bias_write_address[2:0]}==4'(bank+0))
   mem0[{bias_writer,bias_write_address[7:5],bias_write_address[3]}]<=bias_write_data;
  assign word_value[0+:32]=mem0[bias_read_address];
  assign bias_selected[bank+0]=word_value[0+:32];
  (* syn_ramstyle="lut_ram" *)logic[31:0]mem1[0:31];
  always_ff@(posedge clk)if(write_bias&&{bias_write_address[4],bias_write_address[2:0]}==4'(bank+8))
   mem1[{bias_writer,bias_write_address[7:5],bias_write_address[3]}]<=bias_write_data;
  assign word_value[32+:32]=mem1[bias_read_address];
  assign bias_selected[bank+8]=word_value[32+:32];
 end
 end else begin:original_bias
 for(genvar bank=0;bank<16;bank++)begin:bias_bank16
  wire[1:0][31:0]owner_q;
  for(genvar f=0;f<2;f++)begin:owners
   (* syn_ramstyle="lut_ram" *)logic[31:0]mem[0:15];
   always_ff@(posedge clk)
    if(bias_valid[f]&&{bias_addr[f][4],bias_addr[f][2:0]}==bank)
     mem[{bias_addr[f][7:5],bias_addr[f][3]}]<=bias_data[f];
   assign owner_q[f]=mem[bias_ra];
  end
  assign bias_selected[bank]=owner_q[generic_weight_phase?generic_weight_slot:out_owner];
 end
 end endgenerate
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&UNIFIED_BIAS_PORT&&bias_valid==2'b11)
  $fatal(1,"R31_BIAS_WRITER_CONTRACT");
 always_ff@(posedge clk)if(rst_n&&(|sa_outValid)&&out_nt[3])
  $fatal(1,"area290 bias read tag exceeds eight tiles");
`endif
 logic[1023:0]bias_bus;
 for(genvar t=0;t<4;t++)for(genvar l=0;l<8;l++)
  assign bias_bus[(t*8+l)*32+:32]=bias_selected[(mesh64[out_owner]?(mode80[out_owner]&&out_nt[0]?8:0):(t%2)*8)+l];
 wire[1023:0]post_raw;wire[255:0]post_quant,post_act;wire[23:0]post_tag;
 logic[31:0]post_mask;
 assign transform_bias=bias_bus;assign transform_shift=shift[out_owner];
 assign transform_activation=activation[out_owner];
 p125_post_stream #(.LANES(32),.LUT_FILE(LUT_FILE),.EXTERNAL_TRANSFORM(1),.CAPTURE_SUM(1)) post(.clk,.rst_n,
  .external_sum(transform_sum),.external_quant(transform_quant),.external_activated(transform_activated),
  .s_valid(|sa_outValid),.s_ready(post_ready),.s_raw(sa_outData[out_owner]),.s_bias(bias_bus),
  .s_shift(shift[out_owner]),.s_activation(activation[out_owner]),.s_tag({out_owner,2'd0,out_tag,out_index}),
  .m_valid(post_valid),.m_ready(m_ready[post_tag[23]]),.m_raw(post_raw),.m_quant(post_quant),.m_activated(post_act),.m_tag(post_tag));
 for(genvar f=0;f<2;f++)begin:outputs
  assign sa_outReady[f]=post_ready;
  assign m_valid[f]=post_valid&&post_tag[23]==f;
  assign m_raw[f]=post_raw;assign m_quant[f]=post_quant;assign m_activated[f]=post_act;
  assign m_mask[f]=post_mask;assign m_tag[f]={1'b0,post_tag[22:0]};
 end

 // M64/K144 has only18 native16-byte rows per spatial bank (two stripes).
 // Upper32 row banks replace the former32x72 compact store with18x128:
 // identical logical bits. Lower32 add the same bounded native store.
 // All large-K jobs continue using the original compact BRAM A cache.
 wire native_put=(|put)&&native144[write_owner];
 wire[4:0]native_wa=5'(int'(fill_stripe[write_owner][0])*9+int'(fill_group[write_owner]));
 wire[4:0]native_ra=5'(int'(exec_stripe[feed_owner][0])*9+int'(read_k>>4));
 wire native_collision=native_put&&rd&&native144[feed_owner]&&native_wa==native_ra;
 logic[1:0]accepted_owner_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   mode80<=0;mesh64<=0;native144<=0;active<=0;done<=0;last_full_block<=0;tail_pixels<=0;ksize<=0;groups<=0;stripes<=0;cout<=0;ntlog<=0;shift<=0;activation<=0;nt_count<=0;mesh_m<='0;
   fill_stripe<=0;exec_stripe<=0;fill_pixel<=0;fill_group<=0;ready_bank<=0;nt<=0;nbase<=0;out_row<=0;output_tile_count<=0;out_stripe<=0;
   feeding<=0;feed_owner<=0;rd_valid<=0;read_k<=0;byte_q<=0;write_prefer<=0;
   protocol_error<=0;owner_products<=0;accepted_owner_q<=0;post_mask<=0;
  end else begin
   if(sa_outValid==2'b11||(sa_cmdValid&sa_cmdReady)==2'b11)protocol_error<=1;
   accepted_owner_q<=sa_inValid&sa_inReady;
   if(POST_PAGE_REUSE&&post_page_phase&&
    ((write_weight&&weight_wa[13:10]==8)||(rd&&weight_ra[13:10]==8)||
     (packet_phase&&(packet_we[3]||packet_re[3]))))protocol_error<=1;
   if(weight_collision||a_collision||native_collision)protocol_error<=1;
   if((rd&&native144[feed_owner]&&ra>=32)||(pack_busy&&native144[pack_owner]&&wa>=32)||
      (rd&&mode80[feed_owner]&&ra>=256)||
      (pack_busy&&mode80[pack_owner]&&wa>=256))protocol_error<=1;
   if(pack_finish&&pack_last_packet)ready_bank[pack_owner][pack_stripe]<=1;
   if(|sa_outValid&&post_ready)post_mask<=sa_outMask[out_owner];
   for(integer f=0;f<2;f++)begin
    if(accepted_owner_q[f])owner_products[f]<=owner_products[f]+sa_products;
    if(cfg_valid[f]&&cfg_ready[f])begin
     if((cfg_mesh80[f]!=cfg_expected_mesh80[f]))protocol_error<=1;
     if(cfg_pixels[f]==0||cfg_k[f]==0||cfg_k[f]%16!=0||cfg_k[f]>MAX_GROUPS*16||cfg_nt_log2[f]>3||
        cfg_nt_log2[f]!=(cfg_expected_mesh80[f]?3:cfg_cout[f]<=32?0:cfg_cout[f]<=64?1:cfg_cout[f]<=128?2:3)||
        cfg_cout[f]<16||cfg_cout[f]>256||cfg_cout[f][3:0]!=0||cfg_activation[f]>1||
        (32'(output_tiles(cfg_cout[f]))*cfg_k[f])>(f==0?B0_WORDS:B1_WORDS))protocol_error<=1;
     active[f]<=1;done[f]<=0;last_full_block[f]<=cfg_use64[f]?{1'b0,cfg_pixels[f][31:6]}:cfg_pixels[f][31:5];
     tail_pixels[f]<=cfg_use64[f]?cfg_pixels[f][5:0]:{1'b0,cfg_pixels[f][4:0]};ksize[f]<=cfg_k[f];groups[f]<=cfg_k[f]>>4;
     mode80[f]<=cfg_mesh80[f];mesh64[f]<=cfg_use64[f];native144[f]<=generic_weight_phase&&f==0&&cfg_cout[f]==16;mesh_m[f]<=cfg_use64[f]?7'd64:7'd32;
     if(cfg_expected_mesh80[f]&&cfg_k[f]>1152)protocol_error<=1;
     stripes[f]<=cfg_use64[f]?16'((cfg_pixels[f]+63)>>6):16'((cfg_pixels[f]+31)>>5);
     if(generic_weight_phase&&f==0&&cfg_cout[f]==16&&cfg_k[f]!=144)protocol_error<=1;cout[f]<=cfg_cout[f];ntlog[f]<=cfg_nt_log2[f];shift[f]<=cfg_shift[f];activation[f]<=cfg_activation[f];nt_count[f]<=cfg_mesh80[f]?4'd5:4'(output_tiles(cfg_cout[f]));
     fill_stripe[f]<=0;exec_stripe[f]<=0;fill_pixel[f]<=0;fill_group[f]<=0;ready_bank[f]<=0;nt[f]<=0;nbase[f]<=0;out_row[f]<=0;output_tile_count[f]<=0;out_stripe[f]<=0;owner_products[f]<=0;
    end
    if(put[f])begin
     if(s_tile[f]!=fill_stripe[f]||s_group[f]!=fill_group[f]||s_row[f]!=fill_pixel[f]||s_count[f]!=fill_m[f]||(s_lanes[f]!=1&&s_lanes[f]!=4))protocol_error<=1;

     if(native144[f]&&take_last_packet)ready_bank[f][fill_stripe[f][0]]<=1;
     write_prefer<=!write_owner;
     if(({1'b0,fill_group[f]}+(GB+1)'(1))=={1'b0,groups[f]})begin
      fill_group[f]<=0;
      if(fill_pixel[f]+s_lanes[f]>=fill_m[f])begin fill_pixel[f]<=0;fill_stripe[f]<=fill_stripe[f]+1;end
      else fill_pixel[f]<=fill_pixel[f]+s_lanes[f];
     end else fill_group[f]<=fill_group[f]+1;
    end
    if(sa_cmdValid[f]&&sa_cmdReady[f])begin
     if(!sa_cmdLegal[f])protocol_error<=1;
     feeding<=1;feed_owner<=1'(f);read_k<=0;
    end
    if(w_valid[f]&&w_addr[f]>=(f==0?B0_WORDS:(generic_weight_phase?4608:B1_WORDS)))protocol_error<=1;
    if(w_valid[f]&&rd&&weight_wa==weight_ra)protocol_error<=1;
    if(m_valid[f]&&m_ready[f])begin
     out_row[f]<=out_row[f]+1'b1;
     if(out_row[f]==5'd31)begin
      if(({1'b0,output_tile_count[f]}+5'd1)=={1'b0,nt_count[f]})begin
       output_tile_count[f]<=0;out_stripe[f]<=out_stripe[f]+1'b1;
       if(({1'b0,out_stripe[f]}+17'd1)=={1'b0,stripes[f]})done[f]<=1;
      end else output_tile_count[f]<=output_tile_count[f]+1'b1;
     end
    end
   end
   if(rd)begin read_k<=read_k+1;byte_q<=read_byte;end
   if(rd||inready)rd_valid<=rd;
   if(last_feed)begin
    feeding<=0;
    if(last_nt)begin
     ready_bank[feed_owner][exec_stripe[feed_owner][0]]<=0;
     nt[feed_owner]<=0;nbase[feed_owner]<=0;exec_stripe[feed_owner]<=exec_stripe[feed_owner]+1;
    end else begin
     nt[feed_owner]<=nt[feed_owner]+1;
     if(!mode80[feed_owner]||nt[feed_owner][0])nbase[feed_owner]<=nbase[feed_owner]+ksize[feed_owner];
    end
   end
  end
 end
endmodule
