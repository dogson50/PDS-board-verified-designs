// Reusable raster -> frozen TILE4 activation/quant packets. Two four-row
// slots, explicit 1R1W; metadata is rearmed only after the previous final
// packet is accepted. The common writer supplies the actual DDR B Fence.
module p125_runtime_mirror #(
 parameter MAX_ROW_WORDS=640,localparam SLOT=4*MAX_ROW_WORDS,AW=$clog2(2*SLOT)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_groups,input logic[7:0]cfg_epoch,
 input logic[31:0]cfg_act_base,cfg_quant_base,input logic cfg_quant,
 input logic s_valid,output logic s_ready,input logic[127:0]s_quant,s_activated,
 input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error
);
 (* syn_ramstyle="block_ram" *)logic[255:0]mem[0:2*SLOT-1];
 logic[15:0]height,width,groups,stripes;logic[7:0]epoch;logic write_quant;
 logic[31:0]act_base,quant_base,words,group_bytes,fill_index,fill_pixel;
 logic[15:0]fill_stripe,read_stripe,fill_group,read_group,local_index;
 logic[1:0]ready_bank;logic phase,rd_valid,rd_phase,rd_end,exhausted,half;
 logic[255:0]rq;logic[127:0]partial;logic[31:0]packet_addr;
 wire put=s_valid&&s_ready;
 assign ready=!busy;
 assign s_ready=rst_n&&busy&&fill_stripe<stripes&&!ready_bank[fill_stripe[0]];
 wire issue=busy&&read_stripe<stripes&&ready_bank[read_stripe[0]]&&!exhausted&&(!rd_valid||!m_valid||m_ready);
 wire pop=rd_valid&&(!m_valid||m_ready);
 wire read_end=read_group==groups-1&&local_index==width*4-1;
 wire[31:0]raster_i=32'(local_index[3:2])*width+32'(local_index>>4)*4+32'(local_index[1:0]);
 wire[AW-1:0]wa=AW'(int'(fill_stripe[0])*SLOT+fill_index);
 wire[AW-1:0]ra=AW'(int'(read_stripe[0])*SLOT+raster_i*groups+read_group);
 wire[127:0]value=rd_phase?rq[255:128]:rq[127:0];
 always_ff@(posedge clk)begin
  if(put)mem[wa]<={s_quant,s_activated};
  if(issue)rq<=mem[ra];
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;ready_bank<=0;fill_stripe<=0;read_stripe<=0;fill_index<=0;fill_pixel<=0;
   fill_group<=0;read_group<=0;local_index<=0;phase<=0;rd_valid<=0;exhausted<=0;half<=0;m_valid<=0;
   height<=0;width<=0;groups<=0;stripes<=0;epoch<=0;write_quant<=0;act_base<=0;quant_base<=0;words<=0;group_bytes<=0;
   rd_phase<=0;rd_end<=0;partial<=0;packet_addr<=0;m_addr<=0;m_flush<=0;m_last<=0;
  end else begin
   if(start&&ready)begin
    if(cfg_h==0||cfg_h[1:0]!=0||cfg_w==0||cfg_w[1:0]!=0||cfg_groups==0||cfg_w*cfg_groups>MAX_ROW_WORDS)protocol_error<=1;
    busy<=1;done<=0;height<=cfg_h;width<=cfg_w;groups<=cfg_groups;stripes<=cfg_h>>2;epoch<=cfg_epoch;write_quant<=cfg_quant;
    act_base<=cfg_act_base;quant_base<=cfg_quant_base;words<=32'(cfg_w)*cfg_groups*4;group_bytes<=32'(cfg_h)*cfg_w*16;
    ready_bank<=0;fill_stripe<=0;read_stripe<=0;fill_index<=0;fill_pixel<=0;fill_group<=0;
    read_group<=0;local_index<=0;phase<=0;rd_valid<=0;exhausted<=0;half<=0;m_valid<=0;
   end
   if(put)begin
    if(s_tag!={epoch,fill_pixel,fill_group,8'd0}||s_last!=(fill_stripe==stripes-1&&fill_index==words-1))protocol_error<=1;
    if(issue&&wa==ra)protocol_error<=1;
    if(fill_group==groups-1)begin fill_group<=0;fill_pixel<=fill_pixel+1;end else fill_group<=fill_group+1;
    if(fill_index==words-1)begin ready_bank[fill_stripe[0]]<=1;fill_index<=0;fill_stripe<=fill_stripe+1;end else fill_index<=fill_index+1;
   end
   if(!rd_valid||!m_valid||m_ready)begin rd_valid<=issue;if(issue)begin rd_phase<=phase;rd_end<=read_end;end end
   if(issue)begin
    if(local_index==width*4-1)begin
     local_index<=0;
     if(read_group==groups-1)begin
      read_group<=0;if(phase||!write_quant)exhausted<=1;else phase<=1;
     end else read_group<=read_group+1;
    end else local_index<=local_index+1;
    packet_addr<=(phase?quant_base:act_base)+32'(read_group)*group_bytes+32'(read_stripe)*width*64+32'(local_index)*16;
   end
   if(m_valid&&m_ready)begin m_valid<=0;if(m_last)begin done<=1;busy<=0;end end
   if(pop)begin
    half<=!half;
    if(!half)partial<=value;
    else begin m_valid<=1;m_data<={value,partial};m_addr<=packet_addr-16;m_flush<=rd_end;m_last<=rd_end&&(rd_phase||!write_quant)&&read_stripe==stripes-1;end
    if(rd_end&&(rd_phase||!write_quant))begin ready_bank[read_stripe[0]]<=0;read_stripe<=read_stripe+1;read_group<=0;local_index<=0;phase<=0;exhausted<=0;end
   end
  end
 end
endmodule
