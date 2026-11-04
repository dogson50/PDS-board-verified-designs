// Shared-array frontend generated from the retained controller.
// SPPF consumer MVP: two bounded 32-pixel stripes, 32 real 1R1W A banks.
// One synchronous 256-bit B port; each B beat supplies two output groups.
// Full 512x256 weights remain resident in 2x128-bit banks. No DDR model here.
module p125_stripe_frontend #(
 parameter PIXELS=400, CIN=512, COUT=256, SHIFT=7, EPOCH=0,
 parameter LUT_FILE="silu.mem", localparam GROUPS=CIN/16,
 localparam OT=COUT/32, STRIPES=(PIXELS+31)/32,
 localparam ADEPTH=2*GROUPS, AA=$clog2(ADEPTH),
 localparam BDEPTH=OT*CIN, BA=$clog2(BDEPTH)
)(
 input logic clk,rst_n,input logic enable,retire_credit,input logic[1:0]w_part_mask,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,
 input logic[15:0]s_index,input logic[1:0]s_branch,input logic[7:0]s_epoch,
 input logic w_valid,input logic[BA-1:0]w_addr,input logic[255:0]w_data,
 input logic bias_valid,input logic[7:0]bias_addr,input logic[31:0]bias_data,
 output logic m_valid,input logic m_ready,output logic[1023:0]m_raw,
 output logic[255:0]m_quant,m_activated,output logic[31:0]m_mask,
 output logic[23:0]m_tag,output logic protocol_error,
 output logic[63:0]useful_products,overlap_cycles,capture_wait,
 output logic[31:0]input_words,issued_reads,output_words,credit_wait,
 output logic[1:0]stripe_ready,output logic done,
 output logic sa_cmdValid,
 input logic sa_cmdReady,
 input logic sa_cmdLegal,
 output logic[15:0]sa_cmdTag,
 output logic[1:0]sa_cmdMode,
 output logic[6:0]sa_cmdM,
 output logic[6:0]sa_cmdN,
 output logic[15:0]sa_cmdK,
 output logic sa_cmdAccumulate,
 output logic sa_cmdDefer,
 output logic sa_inValid,
 input logic sa_inReady,
 output logic[511:0]sa_a,
 output logic[511:0]sa_b,
 input logic sa_outValid,
 output logic sa_outReady,
 input logic[1023:0]sa_outData,
 input logic[31:0]sa_outMask,
 input logic[15:0]sa_outTag,
 input logic[4:0]sa_outIndex,
 input logic[1:0]sa_outMode,
 input logic[10:0]sa_products,
 input logic[63:0]sa_totalProducts,
 input logic[63:0]sa_overlapCycles,
 input logic[63:0]sa_captureWait,
 input logic sa_idle
);
 logic[15:0]fill_stripe,exec_stripe;
 logic[4:0]fill_pixel;logic[$clog2(GROUPS)-1:0]fill_group;
 logic[1:0]ready_bank;
 logic[15:0]input_count;
 wire bank=exec_stripe[0];
 wire[6:0]exec_m=(PIXELS-exec_stripe*32>=32)?7'd32:7'(PIXELS-exec_stripe*32);
 wire[5:0]fill_m=(PIXELS-fill_stripe*32>=32)?6'd32:6'(PIXELS-fill_stripe*32);
 assign s_ready=rst_n&&fill_stripe<STRIPES&&!ready_bank[fill_stripe[0]];
 wire put=s_valid&&s_ready;
 wire[AA-1:0]wa=AA'(fill_stripe[0]*GROUPS+fill_group);
 localparam CMD=0,FEED=1,FINISH=2;
 logic[1:0]state;logic[$clog2(OT)-1:0]nt;
 logic[$clog2(CIN):0]read_k;logic rd_valid;
 logic[3:0]byte_q;logic[127:0]aq[0:31];logic[127:0]bq0,bq1;
 wire cmdready,cmdlegal,inready,cv,ov,oidle;
 wire[1023:0]raw;wire[31:0]mask;wire[15:0]tag;
 wire[4:0]index;wire[1:0]outmode;wire[10:0]products;
 logic[511:0]avec,bvec;
 wire rd=(state==FEED)&&(read_k<CIN)&&(!rd_valid||inready);
 wire feed=rd_valid&&inready;
 wire last_feed=feed&&(read_k==CIN)&&!rd;
 wire release_bank=last_feed&&(nt==OT-1);
 wire fill_complete=put&&(fill_group==GROUPS-1)&&(fill_pixel==fill_m-1);
 wire[AA-1:0]ra=AA'(bank*GROUPS+(read_k>>4));
 wire[BA-1:0]br=BA'(nt*CIN+read_k);
 for(genvar r=0;r<32;r++)begin:abank
  (* ram_style="block" *)logic[127:0]mem[0:ADEPTH-1];
  always_ff@(posedge clk)begin
   if(put&&fill_pixel==r)mem[wa]<=s_data;
   if(rd)aq[r]<=mem[ra];
  end
  assign avec[r*8+:8]=aq[r][byte_q*8+:8];
 end
 assign avec[511:256]=0;
 (* ram_style="block" *)logic[127:0]bm0[0:BDEPTH-1],bm1[0:BDEPTH-1];
 always_ff@(posedge clk)begin
  if(w_valid&&w_part_mask[0])bm0[w_addr]<=w_data[127:0];
  if(w_valid&&w_part_mask[1])bm1[w_addr]<=w_data[255:128];
  if(rd)begin bq0<=bm0[br];bq1<=bm1[br];end
 end
 assign bvec={256'd0,bq1,bq0};
 // Fixed physical bias banks: each bank has one output channel per N tile.
 logic[31:0]bias_q[0:31];
 for(genvar c=0;c<32;c++)begin:bbank
  (* ram_style="distributed" *)logic[31:0]mem[0:OT-1];
  always_ff@(posedge clk)if(bias_valid&&bias_addr[4:0]==c)mem[bias_addr[7:5]]<=bias_data;
  assign bias_q[c]=mem[tag[$clog2(OT)-1:0]];
 end
 logic[1023:0]bias_bus;
 for(genvar t=0;t<4;t++)for(genvar l=0;l<8;l++)
  assign bias_bus[(t*8+l)*32+:32]=index[0]?bias_q[(t%2)*16+8+l]:bias_q[(t%2)*16+l];
 wire post_ready;
 p125_post_stream #(.LANES(32),.LUT_FILE(LUT_FILE)) post(.clk,.rst_n,
  .s_valid(ov),.s_ready(post_ready),.s_raw(raw),.s_bias(bias_bus),.s_shift(5'(SHIFT)),
  .s_activation(2'd1),.s_tag({3'd0,tag,index}),.m_valid,.m_ready,.m_raw,.m_quant,.m_activated,.m_tag);
 always_ff@(posedge clk)if(rst_n&&ov&&post_ready)m_mask<=mask;
 assign cv=rst_n&&enable&&retire_credit&&(state==CMD)&&(exec_stripe<STRIPES)&&ready_bank[bank];
 assign sa_cmdValid=cv;
 assign cmdready=sa_cmdReady;
 assign cmdlegal=sa_cmdLegal;
 assign sa_cmdTag=16'(exec_stripe*OT+nt);
 assign sa_cmdMode=2'd1;
 assign sa_cmdM=exec_m;
 assign sa_cmdN=7'd32;
 assign sa_cmdK=16'(CIN);
 assign sa_cmdAccumulate=1'b0;
 assign sa_cmdDefer=1'b0;
 assign sa_inValid=rd_valid;
 assign inready=sa_inReady;
 assign sa_a=avec;
 assign sa_b=bvec;
 assign ov=sa_outValid;
 assign sa_outReady=post_ready;
 assign raw=sa_outData;
 assign mask=sa_outMask;
 assign tag=sa_outTag;
 assign index=sa_outIndex;
 assign outmode=sa_outMode;
 assign products=sa_products;
 assign useful_products=sa_totalProducts;
 assign overlap_cycles=sa_overlapCycles;
 assign capture_wait=sa_captureWait;
 assign oidle=sa_idle;
 assign stripe_ready=ready_bank;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   fill_stripe<=0;exec_stripe<=0;fill_pixel<=0;fill_group<=0;ready_bank<=0;
   input_count<=0;state<=CMD;nt<=0;read_k<=0;rd_valid<=0;protocol_error<=0;
   input_words<=0;issued_reads<=0;output_words<=0;credit_wait<=0;done<=0;
  end else begin
   if(put)begin
    if(s_index!=(input_count/GROUPS)*8+fill_group%8||s_branch!=fill_group/8||s_epoch!=EPOCH)
     protocol_error<=1;
    input_words<=input_words+1;input_count<=input_count+1;
    if(fill_group==GROUPS-1)begin
     fill_group<=0;
     if(fill_pixel==fill_m-1)begin fill_pixel<=0;fill_stripe<=fill_stripe+1;end
     else fill_pixel<=fill_pixel+1;
    end else fill_group<=fill_group+1;
   end
   if(fill_complete)ready_bank[fill_stripe[0]]<=1;
   if(release_bank)ready_bank[bank]<=0;
   if(s_valid&&!s_ready)credit_wait<=credit_wait+1;
   if(cv&&cmdready)begin state<=FEED;read_k<=0;end
   if(rd)begin read_k<=read_k+1;byte_q<=read_k[3:0];issued_reads<=issued_reads+1;end
   if(rd||inready)rd_valid<=rd;
   if(last_feed)begin
    state<=CMD;
    if(nt==OT-1)begin nt<=0;exec_stripe<=exec_stripe+1;end
    else nt<=nt+1;
   end
   if(m_valid&&m_ready)begin
    output_words<=output_words+1;
    if(m_tag[20:5]==STRIPES*OT-1&&m_tag[4:0]==31)done<=1;
   end
  end
 end
endmodule
