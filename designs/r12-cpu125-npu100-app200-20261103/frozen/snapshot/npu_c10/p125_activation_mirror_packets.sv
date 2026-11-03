// Bounded two four-row slots. Each 1R1W storage word keeps quant+activation
// together. Read each completed stripe in TILE4 order, activation then quant,
// so every burst is contiguous. Copies do not overwrite the public quant ABI.
module p125_activation_mirror_packets #(
 parameter H=320,W=320,G=1,EPOCH=19,ACT_BASE=32'h11140000,QUANT_BASE=32'h17000000,EXTERNAL=0,
 localparam WORDS=16*G,DEPTH=2*WORDS,AW=$clog2(DEPTH),STRIPES=H*W/16
)(
 output logic memory_we,memory_re,output logic[AW-1:0]memory_wa,memory_ra,
 output logic[127:0]memory_wd,input logic[127:0]memory_rd,
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[127:0]s_quant,s_activated,input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,output logic[31:0]m_addr,
 output logic m_flush,m_last,output logic protocol_error,output logic done
);
 wire[AW-1:0]wa=AW'(fill_stripe[0]*WORDS+fill_index);
 assign memory_we=put;assign memory_re=issue;assign memory_wa=wa;assign memory_ra=ra;assign memory_wd=s_activated;
 if(EXTERNAL)begin:shared_payload
  assign rq=memory_rd;
 end else begin:standalone_payload
 // The actual SPPF mirrors need1280 words. A monolithic inference
 // chooses2048x18 slices. Split into1024+256 words with the same1R1W
 // edge semantics and complete payload capacity; no queue depth change.
 localparam SEG_WORDS=1024,NSEG=(DEPTH+SEG_WORDS-1)/SEG_WORDS;
 localparam SW=NSEG>1?$clog2(NSEG):1;
 wire[NSEG-1:0][127:0]segment_q;
 logic[SW-1:0]read_segment;
 always_ff@(posedge clk)if(issue)read_segment<=SW'(ra>>10);
 for(genvar p=0;p<NSEG;p++)begin:mirror_segment
  localparam D=(p+1)*SEG_WORDS>DEPTH?DEPTH-p*SEG_WORDS:SEG_WORDS;
  localparam LA=$clog2(D);
  (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:D-1];
  logic[127:0]q;
  always_ff@(posedge clk)begin
   if(put&&(wa>>10)==p)mem[wa[LA-1:0]]<=s_activated;
   if(issue&&(ra>>10)==p)q<=mem[ra[LA-1:0]];
  end
  assign segment_q[p]=q;
 end
 assign rq=segment_q[read_segment];
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if(put&&int'(wa)>=DEPTH)$fatal(1,"arch31 mirror write outside capacity");
  if(issue&&int'(ra)>=DEPTH)$fatal(1,"arch31 mirror read outside capacity");
  if(put&&issue&&wa==ra)$fatal(1,"arch31 mirror physical read/write alias");
 end
`endif
 end
 logic[1:0]ready_bank;logic[15:0]fill_stripe,read_stripe;
 logic[$clog2(WORDS):0]fill_index,read_index;logic phase,rd_valid,rd_phase,rd_end,rd_bank,rd_final,exhausted,half;
 logic[127:0]rq;logic[127:0]partial;logic[31:0]packet_addr;
 wire put=s_valid&&s_ready;
 assign s_ready=rst_n&&fill_stripe<STRIPES&&!ready_bank[fill_stripe[0]];
 wire early_ready=read_stripe==fill_stripe&&(raster_i*G+local_g)<fill_index;
 wire issue=rst_n&&read_stripe<STRIPES&&(ready_bank[read_stripe[0]]||early_ready)&&!exhausted&&(!rd_valid||!m_valid||m_ready);
 wire pop=rd_valid&&(!m_valid||m_ready);
 wire[31:0]local_g=32'(read_index)/16,local_i=32'(read_index)%16;
 wire[31:0]raster_i=local_i;
 wire[AW-1:0]ra=AW'(read_stripe[0]*WORDS+raster_i*G+local_g);
 wire[127:0]value=rq;
 always_ff@(posedge clk)begin
  if(!rst_n)begin ready_bank<=0;fill_stripe<=0;read_stripe<=0;fill_index<=0;read_index<=0;phase<=0;rd_valid<=0;rd_bank<=0;rd_final<=0;exhausted<=0;half<=0;m_valid<=0;protocol_error<=0;done<=0;end
  else begin
   if(put)begin
    if(s_tag!={8'(EPOCH),32'(fill_stripe*16+fill_index/G),16'(fill_index%G),8'd0}||s_last!=(fill_stripe==STRIPES-1&&fill_index==WORDS-1))protocol_error<=1;
    if(fill_index==WORDS-1)begin ready_bank[fill_stripe[0]]<=1;fill_index<=0;fill_stripe<=fill_stripe+1;end else fill_index<=fill_index+1;
   end
   if(!rd_valid||!m_valid||m_ready)begin rd_valid<=issue;if(issue)begin rd_phase<=phase;rd_end<=read_index==WORDS-1;rd_bank<=read_stripe[0];rd_final<=read_stripe==STRIPES-1;end end
   if(issue)begin
    if(read_index==WORDS-1)begin read_index<=0;read_stripe<=read_stripe+1;end
    else read_index<=read_index+1;
    packet_addr<=ACT_BASE+32'((read_stripe*WORDS*16+read_index*16));
   end
   if(m_valid&&m_ready)begin m_valid<=0;if(m_last)done<=1;end
   if(pop)begin
    half<=!half;
    if(!half)partial<=value;
    else begin m_valid<=1;m_data<={value,partial};m_addr<=packet_addr-16;m_flush<=rd_end;m_last<=rd_end&&rd_final;end
    if(rd_end)ready_bank[rd_bank]<=0;
   end
  end
 end
endmodule
