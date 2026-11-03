// Runtime M32/N32 result retirement. Two stripes, Cout16..256. Keep the
// original four-cluster result order and all valid-mask checks, including N16.
module p125_runtime_retire #(
 parameter MAX_NT=8,localparam DEPTH=2*MAX_NT*16,AW=$clog2(DEPTH)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[31:0]cfg_pixels,input logic[8:0]cfg_cout,input logic[7:0]cfg_epoch,
 input logic s_valid,output logic s_ready,input logic[255:0]s_quant,s_activated,
 input logic[31:0]s_mask,input logic[23:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_quant,m_activated,
 output logic[63:0]m_tag,output logic m_last,output logic protocol_error,
 output logic[15:0]read_watermark
);
 logic[31:0]pixels;logic[15:0]stripes,fill_stripe,read_stripe;
 logic[8:0]cout;logic[3:0]nt_count,nt;logic[4:0]groups,group_index;logic[7:0]epoch;
 logic[1:0]ready_bank;logic[4:0]index;logic[5:0]pixel;
 logic exhausted,release_q,last_q;logic[1:0]select_q;
 assign ready=!busy;assign read_watermark=read_stripe;
 wire put=s_valid&&s_ready;
 assign s_ready=rst_n&&busy&&fill_stripe<stripes&&!ready_bank[fill_stripe[0]];
 wire[5:0]fill_m=pixels-fill_stripe*32>=32?6'd32:6'(pixels-fill_stripe*32);
 wire[5:0]read_m=pixels-read_stripe*32>=32?6'd32:6'(pixels-read_stripe*32);
 wire issue=busy&&read_stripe<stripes&&ready_bank[read_stripe[0]]&&!exhausted&&(!m_valid||m_ready);
 wire[AW-1:0]wa=AW'((fill_stripe[0]*MAX_NT+nt)*16+index[4:1]);
 wire[AW-1:0]ra=AW'((read_stripe[0]*MAX_NT+(group_index>>1))*16+pixel%16);
 wire[127:0]lq[0:3],hq[0:3];
 for(genvar t=0;t<4;t++)begin:banks
  (* syn_ramstyle="block_ram" *)logic[127:0]lo[0:DEPTH-1],hi[0:DEPTH-1];logic[127:0]lr,hr;
  always_ff@(posedge clk)begin
   if(put&&!index[0])lo[wa]<={s_activated[t*64+:64],s_quant[t*64+:64]};
   if(put&&index[0])hi[wa]<={s_activated[t*64+:64],s_quant[t*64+:64]};
   if(issue)begin lr<=lo[ra];hr<=hi[ra];end
  end
  assign lq[t]=lr;assign hq[t]=hr;
 end
 assign m_quant={hq[select_q][63:0],lq[select_q][63:0]};
 assign m_activated={hq[select_q][127:64],lq[select_q][127:64]};assign m_last=last_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;pixels<=0;stripes<=0;cout<=0;nt_count<=0;groups<=0;epoch<=0;
   fill_stripe<=0;read_stripe<=0;ready_bank<=0;index<=0;nt<=0;pixel<=0;group_index<=0;
   exhausted<=0;m_valid<=0;select_q<=0;release_q<=0;last_q<=0;m_tag<=0;
  end else begin
   if(start&&ready)begin
    if(cfg_pixels==0||cfg_cout<16||cfg_cout>256||cfg_cout[3:0]!=0)protocol_error<=1;
    busy<=1;done<=0;pixels<=cfg_pixels;stripes<=16'((cfg_pixels+31)>>5);cout<=cfg_cout;
    nt_count<=4'((cfg_cout+31)>>5);groups<=5'(cfg_cout>>4);epoch<=cfg_epoch;
    fill_stripe<=0;read_stripe<=0;ready_bank<=0;index<=0;nt<=0;pixel<=0;group_index<=0;
    exhausted<=0;m_valid<=0;release_q<=0;last_q<=0;
   end
   if(put)begin
    if(s_tag[20:5]!=fill_stripe*nt_count+nt||s_tag[4:0]!=index)protocol_error<=1;
    for(integer t=0;t<4;t++)if(s_mask[t*8+:8]!==
     (((t/2)*16+index/2<fill_m&&(t%2)*16+(index%2)*8<int'(cout)-int'(nt)*32)?8'hff:8'd0))protocol_error<=1;
    if(issue&&wa==ra)protocol_error<=1;
    index<=index+1;
    if(index==31)begin
     if(nt==nt_count-1)begin ready_bank[fill_stripe[0]]<=1;fill_stripe<=fill_stripe+1;nt<=0;end
     else nt<=nt+1;
    end
   end
   if(m_valid&&m_ready)begin
    if(release_q)begin ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;pixel<=0;group_index<=0;exhausted<=0;end
    if(last_q)begin done<=1;busy<=0;end
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     select_q<=2'((pixel/16)*2+group_index%2);
     m_tag<={epoch,32'(read_stripe*32+pixel),16'(group_index),8'd0};
     release_q<=pixel==read_m-1&&group_index==groups-1;
     last_q<=read_stripe==stripes-1&&pixel==read_m-1&&group_index==groups-1;
     if(group_index==groups-1)begin group_index<=0;if(pixel==read_m-1)exhausted<=1;else pixel<=pixel+1;end
     else group_index<=group_index+1;
    end
   end
  end
 end
endmodule
