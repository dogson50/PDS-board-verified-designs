// Two bounded runtime contexts, one A-read port per physical row bank,
// one shared feed pipeline and one shared exact postprocessing path.
// Context weight stores retain explicit independent 1R1W ports. All A writes
// arbitrate at acceptance; four load lanes never imply a multiported RAM.
module p125_graph74_frontend #(
 parameter MAX_GROUPS=144,B0_WORDS=9216,B1_WORDS=9216,LUT_FILE="silu.mem",EXTERNAL_UPPER=0,
 localparam ADEPTH=256,AA=$clog2(ADEPTH)
)(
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
 input logic packet_phase,
 input logic generic_weight_phase,cfg_generic_weight_slot,

 input logic clk,rst_n,enable,
 input logic[1:0]cfg_valid,output logic[1:0]cfg_ready,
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
 logic generic_weight_slot;
 always_ff@(posedge clk)begin
  if(!rst_n)generic_weight_slot<=0;
  else if(cfg_valid[0]&&cfg_ready[0])generic_weight_slot<=cfg_generic_weight_slot;
 end
 logic[1:0]mesh64,native144;logic[1:0]active;
 // SPFF owns the shared banks from reset, including PAD history init.
 assign upper_phase=mesh64[0]&&!native144[0];
 wire[1:0]cfg_mesh80,cfg_use64;
 for(genvar f=0;f<2;f++)begin:mesh_shape
  assign cfg_mesh80[f]=generic_weight_phase&&f==0&&cfg_cout[f]==80&&(cfg_pixels[f]==1600||cfg_pixels[f]==6400)&&
                       (cfg_k[f]==576||cfg_k[f]==720||cfg_k[f]==1152);
  assign cfg_use64[f]=generic_weight_phase&&f==0&&(cfg_cout[f]==16||cfg_mesh80[f]);
 end
 logic[1:0][31:0]pixels,out_words;
 logic[1:0][15:0]ksize,groups,stripes,fill_stripe,exec_stripe;
 logic[1:0][8:0]cout;logic[1:0][3:0]ntlog,nt;
 logic[1:0][4:0]shift;logic[1:0][1:0]activation;logic[1:0][3:0]nt_count;
 logic[1:0][6:0]fill_pixel;logic[1:0][15:0]fill_group,nbase;
 logic[1:0][1:0]ready_bank;
 logic write_prefer,write_owner;logic[1:0]can_fill;
 wire[1:0]put=s_valid&s_ready;
 logic a_pending,a_native_q;logic[8:0]a_address_q;
 logic feeding,feed_owner,rd_valid;logic[15:0]read_k;
 logic[3:0]byte_q;logic[71:0]aq[0:63];
 logic[1:0][8:0]stripe_words,pack_word;logic[1:0][3:0]pack_byte;
 logic[8:0]read_word;logic[3:0]read_byte;
 wire inready=sa_inReady[feed_owner];
 wire rd=feeding&&!a_pending&&read_k<ksize[feed_owner]&&(!rd_valid||inready);
 assign observed_read=rd;
 wire feed=rd_valid&&inready;
 wire last_feed=feed&&read_k==ksize[feed_owner]&&!rd;
 wire last_nt=nt[feed_owner]==nt_count[feed_owner]-1;
 // Generic jobs reuse the full pool. Concurrent chain reservations are
 // context0[0,32), context1[32,96); each keeps both in-flight stripes.
 localparam A1_BASE=64;
 wire[31:0]a_read_index=(feed_owner?A1_BASE:0)+int'(!generic_weight_phase&&exec_stripe[feed_owner][0])*int'(stripe_words[feed_owner])+int'(read_word);
 wire[AA-1:0]ra=AA'(a_read_index);
 logic pack_half;logic pack_busy,pack_owner,pack_stripe,pack_last_group,pack_last_packet;
 logic[1:0]pack_phase,pack_final_phase;
 logic[6:0]pack_row,pack_lanes;
 logic[511:0]pack_payload;
 logic[3:0]pack_offset,pack_remaining;
 logic[8:0]pack_address;
 wire pack_finish=pack_busy&&pack_half&&pack_phase==pack_final_phase;
 wire[31:0]a_write_index=32'(pack_address)+32'(pack_phase);
 wire[AA-1:0]wa=AA'(a_write_index);
 wire[4:0]take_total={1'b0,pack_byte[write_owner]}+5'd16;
 wire[1:0]take_full=take_total>=18?2'd2:2'd1;
 wire[3:0]take_remaining=4'(take_total-(take_full==2?18:9));
 wire take_last_group=fill_group[write_owner]==groups[write_owner]-1;
 wire take_last_packet=take_last_group&&fill_pixel[write_owner]+s_lanes[write_owner]>=fill_m[write_owner];
 wire[3:0][215:0]shifted_payload;
 for(genvar lane=0;lane<4;lane++)begin:pack_shift
  assign shifted_payload[lane]={88'd0,pack_payload[lane*128+:128]}<<(pack_offset*8);
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pack_half<=0;pack_busy<=0;pack_owner<=0;pack_stripe<=0;pack_last_group<=0;pack_last_packet<=0;
   pack_phase<=0;pack_final_phase<=0;pack_row<=0;pack_lanes<=0;pack_payload<=0;
   pack_offset<=0;pack_remaining<=0;pack_address<=0;
   stripe_words<=0;pack_word<=0;pack_byte<=0;read_word<=0;read_byte<=0;
  end else begin
   if(pack_busy)begin
    pack_half<=!pack_half;
    if(pack_half)begin
     if(pack_finish)pack_busy<=0;
     else pack_phase<=pack_phase+1;
    end
   end
   // Final old write and acceptance of the next transaction may coincide.
   // Data/control for the new packet are used starting at the next edge.
   if((|put)&&!native144[write_owner])begin
    pack_half<=0;pack_busy<=1;pack_phase<=0;pack_owner<=write_owner;
    pack_stripe<=fill_stripe[write_owner][0];pack_last_group<=take_last_group;
    pack_last_packet<=take_last_packet;pack_row<=fill_pixel[write_owner];
    pack_lanes<=s_lanes[write_owner];pack_payload<=s_data[write_owner];
    pack_offset<=pack_byte[write_owner];pack_remaining<=take_remaining;
    pack_address<=9'((write_owner?A1_BASE:0)+int'(!generic_weight_phase&&fill_stripe[write_owner][0])*int'(stripe_words[write_owner])+int'(pack_word[write_owner]));
    pack_final_phase<=take_full-1+2'(take_last_group&&take_remaining!=0);
    if(take_last_group)begin pack_word[write_owner]<=0;pack_byte[write_owner]<=0;end
    else begin pack_word[write_owner]<=pack_word[write_owner]+take_full;pack_byte[write_owner]<=take_remaining;end
   end
   for(integer f=0;f<2;f++)if(cfg_valid[f]&&cfg_ready[f])begin
    stripe_words[f]<=9'((32'(cfg_k[f])+8)/9);pack_word[f]<=0;pack_byte[f]<=0;
   end
   if(|(sa_cmdValid&sa_cmdReady))begin read_word<=0;read_byte<=0;end
   if(rd)begin
    if(read_byte==8)begin read_word<=read_word+1;read_byte<=0;end
    else read_byte<=read_byte+1;
   end
  end
 end
 wire[13:0]br=14'(nbase[feed_owner]+read_k);
 wire[1:0][6:0]fill_m,exec_m;logic[1:0][6:0]mesh_m;
 
 for(genvar f=0;f<2;f++)begin:contexts
  assign cfg_ready[f]=!active[f]||done[f];
  assign fill_m[f]=pixels[f]-fill_stripe[f]*mesh_m[f]>=mesh_m[f]?mesh_m[f]:7'(pixels[f]-fill_stripe[f]*mesh_m[f]);
  // mesh_m is reset to0 or configured to32/64. Subtraction yields a
  // partial block iff the unsigned pixel quotient equals this stripe.
  assign exec_m[f]=mesh_m[f][6]?
    ((pixels[f]>>6)==32'(exec_stripe[f])?{1'b0,pixels[f][5:0]}:7'd64):
    mesh_m[f][5]?((pixels[f]>>5)==32'(exec_stripe[f])?{2'b0,pixels[f][4:0]}:7'd32):7'd0;
  assign can_fill[f]=active[f]&&!done[f]&&fill_stripe[f]<stripes[f]&&!ready_bank[f][fill_stripe[f][0]]&&(!generic_weight_phase||fill_stripe[f]==exec_stripe[f]);
  assign sa_cmdValid[f]=rst_n&&enable&&active[f]&&!feeding&&retire_credit[f]&&exec_stripe[f]<stripes[f]&&ready_bank[f][exec_stripe[f][0]];
  assign sa_cmdTag[f]=(exec_stripe[f]<<ntlog[f])|{12'd0,nt[f]};
  assign sa_cmdMode[f]=mesh64[f]?2'd0:2'd1;assign sa_cmdM[f]=exec_m[f];
  assign sa_cmdN[f]=mesh64[f]?7'd16:(cout[f]-nt[f]*32>=32?7'd32:7'(cout[f]-nt[f]*32));
  assign sa_cmdK[f]=ksize[f];assign sa_cmdAccumulate[f]=0;assign sa_cmdDefer[f]=0;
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
  wire[215:0]shifted=shifted_payload[lane];
  (* syn_ramstyle="lut_ram" *)logic[63:0]mem[0:31];
  assign carry_q[bank]=mem[address];
  always_ff@(posedge clk)
   if(pack_busy&&pack_half&&pack_phase==0&&selected_row<64&&selected_row<pack_row+pack_lanes)
    mem[address]<=pack_offset+16>=18?shifted[207:144]:shifted[135:72];
 end
 // The native op3/4 phase reuses the32 existing compact A BRAMs.
 // Each18bit native word contains two pixel bytes plus their9bit padding.
 // Fourpixel x16channel writes use all32physical1W ports at one address.
 // Reads use one address perbank, returning64pixel bytes at the same edge.
 wire[8:0]native_shared_wa=9'((!generic_weight_phase&&fill_stripe[write_owner][0]?144:0)+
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
  if(native_put&&native_shared_wa>=(generic_weight_phase?144:288))$fatal(1,"Native A address bound");
 end
`endif
 // Two compact reads assemble both virtual row words before a feed.
 always_ff@(posedge clk)begin
  if(!rst_n)begin a_pending<=0;a_address_q<=0;a_native_q<=0;end
  else begin
   a_pending<=rd;
   if(rd)begin a_address_q<=ra;a_native_q<=native144[feed_owner];end
  end
 end
 for(genvar b=0;b<16;b++)begin:paired_a_bank
  wire[6:0]row=7'(2*b)+7'(pack_half);
  wire[1:0]lane=2'(row-pack_row);
  wire[215:0]shifted=shifted_payload[lane];
  wire[63:0]old_carry=pack_offset==0?64'd0:carry_q[row%4];
  wire[71:0]compact_data=pack_phase==0?(shifted[71:0]|{8'd0,old_carry}):
                              pack_phase==1?shifted[143:72]:shifted[215:144];
  wire compact_we=pack_busy&&row>=pack_row&&row<pack_row+pack_lanes;
  wire[8:0]write_address=native_put?native_shared_wa:{pack_half,wa[7:0]};
  wire[8:0]read_address=a_pending?{1'b1,a_address_q[7:0]}:
           native144[feed_owner]?9'((int'(read_k[7:4])<<4)+int'(4'(b)^read_k[3:0])):{1'b0,ra[7:0]};
  wire read_enable=rd||(a_pending&&!a_native_q);
  (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:511];
  logic[71:0]rq,even_q;
  wire[35:0]native_data={native_wstage[1][4][b],native_wstage[0][4][b]};
  for(genvar l=0;l<8;l++)begin:byte_enable
   wire native_we;
   if(l<4)assign native_we=native_put&&(s_lanes[write_owner]==4||1'(l/2)==fill_pixel[write_owner][1])&&
                                    (s_lanes[write_owner]==4||1'(l%2)==fill_pixel[write_owner][0]);
   else assign native_we=0;
   wire[8:0]native_byte;
   if(l<4)assign native_byte=native_data[l*9+:9];else assign native_byte=0;
   always_ff@(posedge clk)if(compact_we||native_we)
    mem[write_address][l*9+:9]<=native_put?native_byte:compact_data[l*9+:9];
  end
  always_ff@(posedge clk)begin
   if(read_enable)rq<=mem[read_address];
   if(a_pending&&!a_native_q)even_q<=rq;
  end
  assign aq[2*b]=a_native_q?{54'd0,rq[17:0]}:even_q;
  assign aq[2*b+1]=a_native_q?{54'd0,rq[35:18]}:rq;
`ifndef SYNTHESIS
  always_ff@(posedge clk)if(rst_n)begin
   if(read_enable&&(compact_we||native_put)&&read_address==write_address)
    $fatal(1,"paired A physical read/write alias bank=%0d",b);
   if(native_put&&native_shared_wa>=144)$fatal(1,"paired native address bound");
  end
`endif
 end
 for(genvar r=0;r<64;r++)begin:abank

  wire[1:0]write_lane=2'(r-pack_row);
  wire write_row=pack_busy&&!pack_half&&r>=pack_row&&r<pack_row+pack_lanes;
  wire[215:0]shifted=shifted_payload[write_lane];
  wire[63:0]old_carry=pack_offset==0?64'd0:carry_q[r%4];
  wire[71:0]write_data=pack_phase==0?(shifted[71:0]|{8'd0,old_carry}):
                             pack_phase==1?shifted[143:72]:shifted[215:144];
  if(r<32)begin:paired_rows
   // aq is driven by the sixteen physical banks below.
  end else begin:bounded_compact_upper
   // Only four actual Cout80 layers use this bounded two-stripe store.
   assign upper_we[r-32]=write_row&&mesh64[pack_owner]&&!native144[pack_owner];
   assign upper_re[r-32]=rd&&mesh64[feed_owner]&&!native144[feed_owner];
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
   if(r<32)assign sa_a[f][r*8+:8]=native144[f]?native_aq:aq[r][byte_q*8+:8];
   else assign sa_a[f][r*8+:8]=native144[f]?native_aq:(mesh64[f]?aq[r][byte_q*8+:8]:8'd0);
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
 wire[255:0]weight_data=w_data[weight_owner];
 wire[PAGES-1:0][255:0]weight_q;logic[3:0]weight_read_page;
 always_ff@(posedge clk)if(rd)weight_read_page<=weight_ra[13:10];
 // Only pages0..3 are weight-exclusive. Pairing them changes the
 // RAM geometry, not capacity or ports. Bit10 becomes a true RAM address
 // bit, removing two external page-output choices. Packet pages5..8
 // retain four independent1R1W interfaces and their original address bits.
 for(genvar pair=0;pair<2;pair++)begin:paired_weight_pages
  (* syn_ramstyle="block_ram" *)logic[127:0]lo[0:2047],hi[0:2047];
  logic[127:0]lq,hq;
  always_ff@(posedge clk)begin
   if(write_weight&&weight_wa[13:11]==pair&&weight_mask[0])lo[weight_wa[10:0]]<=weight_data[127:0];
   if(write_weight&&weight_wa[13:11]==pair&&weight_mask[1])hi[weight_wa[10:0]]<=weight_data[255:128];
   if(rd&&weight_ra[13:11]==pair)begin lq<=lo[weight_ra[10:0]];hq<=hi[weight_ra[10:0]];end
  end
  assign weight_q[2*pair]={hq,lq};
  assign weight_q[2*pair+1]={hq,lq};
 end
 for(genvar p=4;p<PAGES;p++)begin:shared_weight_pages
  (* syn_ramstyle="block_ram" *)logic[127:0]lo[0:1023],hi[0:1023];
  logic[127:0]lq,hq;
  if(p>=5)begin:phase_payload
   wire queue_write=packet_phase&&packet_we[p-5];
   wire queue_read=packet_phase&&packet_re[p-5];
   wire weight_write=write_weight&&weight_wa[13:10]==p;
   wire weight_read=rd&&weight_ra[13:10]==p;
   wire[9:0]pa=queue_write?packet_wa[p-5]:weight_wa[9:0];
   wire[9:0]pr=queue_read?packet_ra[p-5]:weight_ra[9:0];
   wire[255:0]pd=queue_write?packet_wd[p-5]:weight_data;
   wire lo_we=queue_write||(weight_write&&weight_mask[0]);
   wire hi_we=queue_write||(weight_write&&weight_mask[1]);
   always_ff@(posedge clk)begin
    if(lo_we)lo[pa]<=pd[127:0];if(hi_we)hi[pa]<=pd[255:128];
    if(queue_read||weight_read)begin lq<=lo[pr];hq<=hi[pr];end
   end
   assign packet_rd[p-5]={hq,lq};
`ifndef SYNTHESIS
   always_ff@(posedge clk)if(rst_n&&packet_phase&&(weight_write||weight_read))
    $fatal(1,"weight accesses packet-reserved B page");
`endif
  end else begin:weight_only
   always_ff@(posedge clk)begin
    if(write_weight&&weight_wa[13:10]==p&&weight_mask[0])lo[weight_wa[9:0]]<=weight_data[127:0];
    if(write_weight&&weight_wa[13:10]==p&&weight_mask[1])hi[weight_wa[9:0]]<=weight_data[255:128];
    if(rd&&weight_ra[13:10]==p)begin lq<=lo[weight_ra[9:0]];hq<=hi[weight_ra[9:0]];end
   end
  end
  assign weight_q[p]={hq,lq};
 end
 assign bq[0]=weight_q[weight_read_page];assign bq[1]=weight_q[weight_read_page];
 for(genvar f=0;f<2;f++)begin:weight_outputs
  logic weight_half_q;
  always_ff@(posedge clk)if(rd)weight_half_q<=nt[feed_owner][0];
  assign sa_b[f]=mesh64[f]&&cout[f]==80?{384'd0,(weight_half_q?bq[f][255:128]:bq[f][127:0])}:{256'd0,bq[f]};
 end
 wire live1=active[1]&&!done[1];
 wire[31:0]words0=((32'(cout[0])+31)>>5)*ksize[0];
 wire weight_collision=(w_valid==2'b11)||
  (write_weight&&weight_wa>=POOL_WORDS)||(rd&&weight_ra>=POOL_WORDS)||
  (rd&&write_weight&&weight_ra==weight_wa)||
  (live1&&words0>B1_BASE&&active[0]&&!done[0])||
  (live1&&w_valid[0]&&w_addr[0]>=B1_BASE)||
  (cfg_valid[0]&&cfg_ready[0]&&live1&&(((32'(cfg_cout[0])+31)>>5)*cfg_k[0])>B1_BASE)||
  (cfg_valid[1]&&cfg_ready[1]&&active[0]&&!done[0]&&words0>B1_BASE);
 wire a_collision=(a_pending&&pack_busy&&a_address_q==wa)||(rd&&a_read_index>=ADEPTH)||
  (pack_busy&&a_write_index>=ADEPTH)||(rd&&pack_busy&&ra==wa)||
  (active[1]&&!done[1]&&active[0]&&!done[0]&&2*int'(stripe_words[0])>A1_BASE)||
  (cfg_valid[0]&&cfg_ready[0]&&active[1]&&!done[1]&&2*(({16'd0,cfg_k[0]}+32'd8)/32'd9)>A1_BASE)||
  (cfg_valid[1]&&cfg_ready[1]&&active[0]&&!done[0]&&2*int'(stripe_words[0])>A1_BASE)||
  (cfg_valid[1]&&cfg_ready[1]&&A1_BASE+2*(({16'd0,cfg_k[1]}+32'd8)/32'd9)>ADEPTH);
 wire out_owner=sa_outValid[1];wire post_ready,post_valid;
 wire[15:0]out_tag=sa_outTag[out_owner];wire[4:0]out_index=sa_outIndex[out_owner];
 wire[3:0]out_nt=4'(out_tag&((16'd1<<ntlog[out_owner])-1));
 logic[31:0]bias_q[0:31];
 for(genvar c=0;c<32;c++)begin:bias_bank
  wire[1:0][31:0]owner_q;
  for(genvar f=0;f<2;f++)begin:owners
   // Each context keeps all eight N tiles and its original independent
   // write enable/data. Both writers may fire on the same edge.
   (* syn_ramstyle="lut_ram" *)logic[31:0]mem[0:7];
   always_ff@(posedge clk)
    if(bias_valid[f]&&bias_addr[f][4:0]==c)mem[bias_addr[f][7:5]]<=bias_data[f];
   assign owner_q[f]=mem[mesh64[out_owner]&&cout[out_owner]==80?out_nt[3:1]:out_nt[2:0]];
  end
  assign bias_q[c]=owner_q[generic_weight_phase?generic_weight_slot:out_owner];
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&(|sa_outValid)&&out_nt[3])
  $fatal(1,"area290 bias read tag exceeds eight tiles");
`endif
 logic[1023:0]bias_bus;
 for(genvar t=0;t<4;t++)for(genvar l=0;l<8;l++)
  assign bias_bus[(t*8+l)*32+:32]=out_index[0]?bias_q[(mesh64[out_owner]?(cout[out_owner]==80&&out_nt[0]?16:0):(t%2)*16)+8+l]:bias_q[(mesh64[out_owner]?(cout[out_owner]==80&&out_nt[0]?16:0):(t%2)*16)+l];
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
   mesh64<=0;native144<=0;active<=0;done<=0;pixels<=0;ksize<=0;groups<=0;stripes<=0;cout<=0;ntlog<=0;shift<=0;activation<=0;nt_count<=0;mesh_m<='0;
   fill_stripe<=0;exec_stripe<=0;fill_pixel<=0;fill_group<=0;ready_bank<=0;nt<=0;nbase<=0;out_words<=0;
   feeding<=0;feed_owner<=0;rd_valid<=0;read_k<=0;byte_q<=0;write_prefer<=0;
   protocol_error<=0;owner_products<=0;accepted_owner_q<=0;post_mask<=0;
  end else begin
   if(sa_outValid==2'b11||(sa_cmdValid&sa_cmdReady)==2'b11)protocol_error<=1;
   accepted_owner_q<=sa_inValid&sa_inReady;
   if(weight_collision||a_collision||native_collision)protocol_error<=1;
   if((rd&&native144[feed_owner]&&ra>=32)||(pack_busy&&native144[pack_owner]&&wa>=32)||
      (rd&&mesh64[feed_owner]&&!native144[feed_owner]&&ra>=256)||
      (pack_busy&&mesh64[pack_owner]&&!native144[pack_owner]&&wa>=256))protocol_error<=1;
   if(pack_finish&&pack_last_packet)ready_bank[pack_owner][pack_stripe]<=1;
   if(|sa_outValid&&post_ready)post_mask<=sa_outMask[out_owner];
   for(integer f=0;f<2;f++)begin
    if(accepted_owner_q[f])owner_products[f]<=owner_products[f]+sa_products;
    if(cfg_valid[f]&&cfg_ready[f])begin
     if(cfg_pixels[f]==0||cfg_k[f]==0||cfg_k[f]%16!=0||cfg_k[f]>MAX_GROUPS*16||cfg_nt_log2[f]>3||
        cfg_nt_log2[f]!=(cfg_mesh80[f]?3:cfg_cout[f]<=32?0:cfg_cout[f]<=64?1:cfg_cout[f]<=128?2:3)||
        cfg_cout[f]<16||cfg_cout[f]>256||cfg_cout[f][3:0]!=0||cfg_activation[f]>1||
        (((32'(cfg_cout[f])+31)>>5)*cfg_k[f])>(f==0?B0_WORDS:B1_WORDS))protocol_error<=1;
     active[f]<=1;done[f]<=0;pixels[f]<=cfg_pixels[f];ksize[f]<=cfg_k[f];groups[f]<=cfg_k[f]>>4;
     mesh64[f]<=cfg_use64[f];native144[f]<=generic_weight_phase&&f==0&&cfg_cout[f]==16;mesh_m[f]<=cfg_use64[f]?7'd64:7'd32;
     if(cfg_mesh80[f]&&cfg_k[f]>1152)protocol_error<=1;
     stripes[f]<=cfg_use64[f]?16'((cfg_pixels[f]+63)>>6):16'((cfg_pixels[f]+31)>>5);
     if(generic_weight_phase&&f==0&&cfg_cout[f]==16&&cfg_k[f]!=144)protocol_error<=1;cout[f]<=cfg_cout[f];ntlog[f]<=cfg_nt_log2[f];shift[f]<=cfg_shift[f];activation[f]<=cfg_activation[f];nt_count[f]<=cfg_mesh80[f]?4'd5:4'((cfg_cout[f]+31)>>5);
     fill_stripe[f]<=0;exec_stripe[f]<=0;fill_pixel[f]<=0;fill_group[f]<=0;ready_bank[f]<=0;nt[f]<=0;nbase[f]<=0;out_words[f]<=0;owner_products[f]<=0;
    end
    if(put[f])begin
     if(s_tile[f]!=fill_stripe[f]||s_group[f]!=fill_group[f]||s_row[f]!=fill_pixel[f]||s_count[f]!=fill_m[f]||(s_lanes[f]!=1&&s_lanes[f]!=4))protocol_error<=1;

     if(native144[f]&&take_last_packet)ready_bank[f][fill_stripe[f][0]]<=1;
     write_prefer<=!write_owner;
     if(fill_group[f]==groups[f]-1)begin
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
     out_words[f]<=out_words[f]+1;
     if(out_words[f]+1==32'(stripes[f])*32'(nt_count[f])*32)done[f]<=1;
    end
   end
   if(rd)begin read_k<=read_k+1;byte_q<=read_byte;end
   if(a_pending||inready)rd_valid<=a_pending;
   if(last_feed)begin
    feeding<=0;
    if(last_nt)begin
     ready_bank[feed_owner][exec_stripe[feed_owner][0]]<=0;
     nt[feed_owner]<=0;nbase[feed_owner]<=0;exec_stripe[feed_owner]<=exec_stripe[feed_owner]+1;
    end else begin
     nt[feed_owner]<=nt[feed_owner]+1;
     if(!mesh64[feed_owner]||cout[feed_owner]!=80||nt[feed_owner][0])nbase[feed_owner]<=nbase[feed_owner]+ksize[feed_owner];
    end
   end
  end
 end
endmodule
