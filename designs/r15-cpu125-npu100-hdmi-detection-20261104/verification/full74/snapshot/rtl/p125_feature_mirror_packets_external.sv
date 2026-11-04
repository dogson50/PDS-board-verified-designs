// Bounded two four-row slots. Each 1R1W storage word keeps quant+activation
// together. Read each completed stripe in TILE4 order, activation then quant,
// so every burst is contiguous. Copies do not overwrite the public quant ABI.
module p125_feature_mirror_packets_external #(
 parameter H=320,W=320,G=1,EPOCH=19,ACT_BASE=32'h11140000,QUANT_BASE=32'h17000000,
 localparam WORDS=(H*W*G)%256==0?256:16*G,PIXELS=WORDS/G,DEPTH=2*WORDS,AW=$clog2(DEPTH),STRIPES=H*W/PIXELS
)(
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[127:0]s_quant,s_activated,input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,output logic[31:0]m_addr,
 output logic m_flush,m_last,output logic protocol_error,output logic done
,
 output logic mirror_mem_we,mirror_mem_re,
 output logic[12:0]mirror_mem_wa,mirror_mem_ra,
 output logic[255:0]mirror_mem_wd,input logic[255:0]mirror_mem_rd
);

 logic[1:0]ready_bank;logic[15:0]fill_stripe,read_stripe;
 logic[$clog2(WORDS):0]fill_index,read_index;logic phase,rd_valid,rd_phase,rd_end,rd_bank,rd_final,exhausted,half;
 wire[255:0]rq=mirror_mem_rd;logic[127:0]partial;logic[31:0]packet_addr;
 wire put=s_valid&&s_ready;
 assign s_ready=rst_n&&fill_stripe<STRIPES&&!ready_bank[fill_stripe[0]];
 wire early_ready=read_stripe==fill_stripe&&(raster_i*G+local_g)<fill_index;
 wire issue=rst_n&&read_stripe<STRIPES&&(ready_bank[read_stripe[0]]||early_ready)&&!exhausted&&(!rd_valid||!m_valid||m_ready);
 wire pop=rd_valid&&(!m_valid||m_ready);
 wire[31:0]local_g=(32'(read_index)/16)%G,local_i=32'(read_index)%16;
 wire[31:0]raster_i=(32'(read_index)/(16*G))*16+local_i;
 wire[AW-1:0]ra=AW'(read_stripe[0]*WORDS+raster_i*G+local_g);
 wire[127:0]value=rd_phase?rq[255:128]:rq[127:0];
 assign mirror_mem_we=put;assign mirror_mem_re=issue;
 assign mirror_mem_wa=13'(AW'(fill_stripe[0]*WORDS+fill_index));assign mirror_mem_ra=13'(ra);
 assign mirror_mem_wd={s_quant,s_activated};
 always_ff@(posedge clk)begin


  if(!rst_n)begin ready_bank<=0;fill_stripe<=0;read_stripe<=0;fill_index<=0;read_index<=0;phase<=0;rd_valid<=0;rd_bank<=0;rd_final<=0;exhausted<=0;half<=0;m_valid<=0;protocol_error<=0;done<=0;end
  else begin
   if(put)begin
    if(s_tag!={8'(EPOCH),32'(fill_stripe*PIXELS+fill_index/G),16'(fill_index%G),8'd0}||s_last!=(fill_stripe==STRIPES-1&&fill_index==WORDS-1))protocol_error<=1;
    if(fill_index==WORDS-1)begin ready_bank[fill_stripe[0]]<=1;fill_index<=0;fill_stripe<=fill_stripe+1;end else fill_index<=fill_index+1;
   end
   if(!rd_valid||!m_valid||m_ready)begin rd_valid<=issue;if(issue)begin rd_phase<=phase;rd_end<=read_index==WORDS-1;rd_bank<=read_stripe[0];rd_final<=read_stripe==STRIPES-1;end end
   if(issue)begin
    if(read_index==WORDS-1)begin read_index<=0;if(phase)begin phase<=0;read_stripe<=read_stripe+1;end else phase<=1;end
    else read_index<=read_index+1;
    packet_addr<=(phase?QUANT_BASE:ACT_BASE)+32'((read_stripe*WORDS*16+read_index*16));
   end
   if(m_valid&&m_ready)begin m_valid<=0;if(m_last)done<=1;end
   if(pop)begin
    half<=!half;
    if(!half)partial<=value;
    else begin m_valid<=1;m_data<={value,partial};m_addr<=packet_addr-16;m_flush<=rd_end;m_last<=rd_end&&rd_phase&&rd_final;end
    if(rd_end&&rd_phase)ready_bank[rd_bank]<=0;
   end
  end
 end
endmodule
