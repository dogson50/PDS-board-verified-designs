// Two bounded runtime contexts, one A-read port per physical row bank,
// one shared feed pipeline and one shared exact postprocessing path.
// Context weight stores retain explicit independent 1R1W ports. All A writes
// arbitrate at acceptance; four load lanes never imply a multiported RAM.
module p125_runtime_frontend_compact #(
 parameter MAX_GROUPS=72,B0_WORDS=9216,B1_WORDS=9216,LUT_FILE="silu.mem",
 localparam ADEPTH=4*MAX_GROUPS,AA=$clog2(ADEPTH)
)(
 input logic clk,rst_n,enable,
 input logic[1:0]cfg_valid,output logic[1:0]cfg_ready,
 input logic[1:0][31:0]cfg_pixels,
 input logic[1:0][15:0]cfg_k,
 input logic[1:0][8:0]cfg_cout,
 input logic[1:0][3:0]cfg_nt_log2,
 input logic[1:0][4:0]cfg_shift,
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
 logic[1:0]active;logic[1:0][31:0]pixels,out_words;
 logic[1:0][15:0]ksize,groups,stripes,fill_stripe,exec_stripe;
 logic[1:0][8:0]cout;logic[1:0][3:0]ntlog,nt;
 logic[1:0][4:0]shift;
 logic[1:0][6:0]fill_pixel;logic[1:0][15:0]fill_group,nbase;
 logic[1:0][1:0]ready_bank;
 logic write_prefer,write_owner;logic[1:0]can_fill;
 wire[1:0]put=s_valid&s_ready;
 logic feeding,feed_owner,rd_valid;logic[15:0]read_k;
 logic[3:0]byte_q;logic[127:0]aq[0:31];
 wire inready=sa_inReady[feed_owner];
 wire rd=feeding&&read_k<ksize[feed_owner]&&(!rd_valid||inready);
 wire feed=rd_valid&&inready;
 wire last_feed=feed&&read_k==ksize[feed_owner]&&!rd;
 wire last_nt=nt[feed_owner]==(16'd1<<ntlog[feed_owner])-1;
 wire[AA-1:0]ra=AA'((2*int'(feed_owner)+int'(exec_stripe[feed_owner][0]))*MAX_GROUPS+(read_k>>4));
 wire[AA-1:0]wa=AA'((2*int'(write_owner)+int'(fill_stripe[write_owner][0]))*MAX_GROUPS+fill_group[write_owner]);
 wire[13:0]br=14'(nbase[feed_owner]+read_k);
 wire[1:0][6:0]fill_m,exec_m;
 for(genvar f=0;f<2;f++)begin:contexts
  assign cfg_ready[f]=!active[f]||done[f];
  assign fill_m[f]=pixels[f]-fill_stripe[f]*32>=32?7'd32:7'(pixels[f]-fill_stripe[f]*32);
  assign exec_m[f]=pixels[f]-exec_stripe[f]*32>=32?7'd32:7'(pixels[f]-exec_stripe[f]*32);
  assign can_fill[f]=active[f]&&!done[f]&&fill_stripe[f]<stripes[f]&&!ready_bank[f][fill_stripe[f][0]];
  assign sa_cmdValid[f]=rst_n&&enable&&active[f]&&!feeding&&retire_credit[f]&&exec_stripe[f]<stripes[f]&&ready_bank[f][exec_stripe[f][0]];
  assign sa_cmdTag[f]=(exec_stripe[f]<<ntlog[f])|{12'd0,nt[f]};
  assign sa_cmdMode[f]=2'd1;assign sa_cmdM[f]=exec_m[f];
  assign sa_cmdN[f]=cout[f]-nt[f]*32>=32?7'd32:7'(cout[f]-nt[f]*32);
  assign sa_cmdK[f]=ksize[f];assign sa_cmdAccumulate[f]=0;assign sa_cmdDefer[f]=0;
  assign sa_inValid[f]=feeding&&feed_owner==f&&rd_valid;
 end
 always_comb begin
  write_owner=write_prefer;
  if(!(s_valid[write_prefer]&&can_fill[write_prefer])&&s_valid[!write_prefer]&&can_fill[!write_prefer])write_owner=!write_prefer;
  s_ready=0;s_ready[write_owner]=rst_n&&can_fill[write_owner];
 end
 // Fixed physical address partitions keep both contexts and their two
 // in-flight stripes disjoint. A whole stripe remains until its last N feed.
 for(genvar r=0;r<32;r++)begin:abank
  wire[1:0]write_lane=2'(r)-fill_pixel[write_owner][1:0];
  (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:ADEPTH-1];
  always_ff@(posedge clk)begin
   if(put[write_owner]&&r>=fill_pixel[write_owner]&&r<fill_pixel[write_owner]+s_lanes[write_owner]&&r<fill_m[write_owner])
    mem[wa]<=s_data[write_owner][write_lane*128+:128];
   if(rd)aq[r]<=mem[ra];
  end
  for(genvar f=0;f<2;f++)assign sa_a[f][r*8+:8]=aq[r][byte_q*8+:8];
 end
 logic[1:0][255:0]bq;
 // Exact-depth pages avoid padding the9216-word B0 allocation to16K.
 // The selected segment and payload registers capture on the same edge,
 // preserving the original synchronous one-cycle B read latency.
 for(genvar f=0;f<2;f++)begin:weight_store
  localparam BW=f==0?B0_WORDS:B1_WORDS,PAGES=(BW+1023)/1024,PA=PAGES<2?1:$clog2(PAGES);
  wire[PAGES-1:0][255:0]q;logic[PA-1:0]read_page;
  always_ff@(posedge clk)if(rd&&feed_owner==f)read_page<=PA'(br>>10);
  for(genvar p=0;p<PAGES;p++)begin:pages
   localparam WORDS=BW-p*1024>=1024?1024:BW-p*1024,WA=WORDS<2?1:$clog2(WORDS);
   (* syn_ramstyle="block_ram" *)logic[127:0]lo[0:WORDS-1],hi[0:WORDS-1];
   logic[127:0]lq,hq;
   always_ff@(posedge clk)begin
    if(w_valid[f]&&(w_addr[f]>>10)==p&&w_part_mask[f][0])lo[w_addr[f][WA-1:0]]<=w_data[f][127:0];
    if(w_valid[f]&&(w_addr[f]>>10)==p&&w_part_mask[f][1])hi[w_addr[f][WA-1:0]]<=w_data[f][255:128];
    if(rd&&feed_owner==f&&(br>>10)==p)begin lq<=lo[br[WA-1:0]];hq<=hi[br[WA-1:0]];end
   end
   assign q[p]={hq,lq};
  end
  assign bq[f]=q[read_page];
  assign sa_a[f][511:256]=0;assign sa_b[f]={256'd0,bq[f]};
 end
 wire out_owner=sa_outValid[1];wire post_ready,post_valid;
 wire[15:0]out_tag=sa_outTag[out_owner];wire[4:0]out_index=sa_outIndex[out_owner];
 wire[3:0]out_nt=4'(out_tag&((16'd1<<ntlog[out_owner])-1));
 logic[31:0]bias_q[0:31];
 for(genvar c=0;c<32;c++)begin:bias_bank
  (* syn_ramstyle="lut_ram" *)logic[31:0]mem[0:15];
  always_ff@(posedge clk)for(integer f=0;f<2;f++)
   if(bias_valid[f]&&bias_addr[f][4:0]==c)mem[f*8+int'(bias_addr[f][7:5])]<=bias_data[f];
  assign bias_q[c]=mem[int'(out_owner)*8+int'(out_nt)];
 end
 logic[1023:0]bias_bus;
 for(genvar t=0;t<4;t++)for(genvar l=0;l<8;l++)
  assign bias_bus[(t*8+l)*32+:32]=out_index[0]?bias_q[(t%2)*16+8+l]:bias_q[(t%2)*16+l];
 wire[1023:0]post_raw;wire[255:0]post_quant,post_act;wire[23:0]post_tag;
 logic[31:0]post_mask;
 p125_post_stream #(.LANES(32),.LUT_FILE(LUT_FILE)) post(.clk,.rst_n,
  .s_valid(|sa_outValid),.s_ready(post_ready),.s_raw(sa_outData[out_owner]),.s_bias(bias_bus),
  .s_shift(shift[out_owner]),.s_activation(2'd1),.s_tag({out_owner,2'd0,out_tag,out_index}),
  .m_valid(post_valid),.m_ready(m_ready[post_tag[23]]),.m_raw(post_raw),.m_quant(post_quant),.m_activated(post_act),.m_tag(post_tag));
 for(genvar f=0;f<2;f++)begin:outputs
  assign sa_outReady[f]=post_ready;
  assign m_valid[f]=post_valid&&post_tag[23]==f;
  assign m_raw[f]=post_raw;assign m_quant[f]=post_quant;assign m_activated[f]=post_act;
  assign m_mask[f]=post_mask;assign m_tag[f]={1'b0,post_tag[22:0]};
 end
 logic[1:0]accepted_owner_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   active<=0;done<=0;pixels<=0;ksize<=0;groups<=0;stripes<=0;cout<=0;ntlog<=0;shift<=0;
   fill_stripe<=0;exec_stripe<=0;fill_pixel<=0;fill_group<=0;ready_bank<=0;nt<=0;nbase<=0;out_words<=0;
   feeding<=0;feed_owner<=0;rd_valid<=0;read_k<=0;byte_q<=0;write_prefer<=0;
   protocol_error<=0;owner_products<=0;accepted_owner_q<=0;post_mask<=0;
  end else begin
   if(sa_outValid==2'b11||(sa_cmdValid&sa_cmdReady)==2'b11)protocol_error<=1;
   accepted_owner_q<=sa_inValid&sa_inReady;
   if(|sa_outValid&&post_ready)post_mask<=sa_outMask[out_owner];
   for(integer f=0;f<2;f++)begin
    if(accepted_owner_q[f])owner_products[f]<=owner_products[f]+sa_products;
    if(cfg_valid[f]&&cfg_ready[f])begin
     if(cfg_pixels[f]==0||cfg_k[f]==0||cfg_k[f]%16!=0||cfg_k[f]>MAX_GROUPS*16||cfg_nt_log2[f]>3||
        ((cfg_cout[f]+31)>>5)!=(9'd1<<cfg_nt_log2[f])||((32'd1<<cfg_nt_log2[f])*cfg_k[f])>(f==0?B0_WORDS:B1_WORDS))protocol_error<=1;
     active[f]<=1;done[f]<=0;pixels[f]<=cfg_pixels[f];ksize[f]<=cfg_k[f];groups[f]<=cfg_k[f]>>4;
     stripes[f]<=16'((cfg_pixels[f]+31)>>5);cout[f]<=cfg_cout[f];ntlog[f]<=cfg_nt_log2[f];shift[f]<=cfg_shift[f];
     fill_stripe[f]<=0;exec_stripe[f]<=0;fill_pixel[f]<=0;fill_group[f]<=0;ready_bank[f]<=0;nt[f]<=0;nbase[f]<=0;out_words[f]<=0;owner_products[f]<=0;
    end
    if(put[f])begin
     if(s_tile[f]!=fill_stripe[f]||s_group[f]!=fill_group[f]||s_row[f]!=fill_pixel[f]||s_count[f]!=fill_m[f]||(s_lanes[f]!=1&&s_lanes[f]!=4))protocol_error<=1;
     if(rd&&wa==ra)protocol_error<=1;
     write_prefer<=!write_owner;
     if(fill_group[f]==groups[f]-1)begin
      fill_group[f]<=0;
      if(fill_pixel[f]+s_lanes[f]>=fill_m[f])begin fill_pixel[f]<=0;fill_stripe[f]<=fill_stripe[f]+1;ready_bank[f][fill_stripe[f][0]]<=1;end
      else fill_pixel[f]<=fill_pixel[f]+s_lanes[f];
     end else fill_group[f]<=fill_group[f]+1;
    end
    if(sa_cmdValid[f]&&sa_cmdReady[f])begin
     if(!sa_cmdLegal[f])protocol_error<=1;
     feeding<=1;feed_owner<=1'(f);read_k<=0;
    end
    if(w_valid[f]&&w_addr[f]>=(f==0?B0_WORDS:B1_WORDS))protocol_error<=1;
    if(w_valid[f]&&rd&&feed_owner==f&&w_addr[f]==br)protocol_error<=1;
    if(m_valid[f]&&m_ready[f])begin
     out_words[f]<=out_words[f]+1;
     if(out_words[f]+1==32'(stripes[f])*(32'd1<<ntlog[f])*32)done[f]<=1;
    end
   end
   if(rd)begin read_k<=read_k+1;byte_q<=read_k[3:0];end
   if(rd||inready)rd_valid<=rd;
   if(last_feed)begin
    feeding<=0;
    if(last_nt)begin
     ready_bank[feed_owner][exec_stripe[feed_owner][0]]<=0;
     nt[feed_owner]<=0;nbase[feed_owner]<=0;exec_stripe[feed_owner]<=exec_stripe[feed_owner]+1;
    end else begin nt[feed_owner]<=nt[feed_owner]+1;nbase[feed_owner]<=nbase[feed_owner]+ksize[feed_owner];end
   end
  end
 end
endmodule
