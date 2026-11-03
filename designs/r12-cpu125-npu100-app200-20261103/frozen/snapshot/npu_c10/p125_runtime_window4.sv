// Reusable four-bank spatial intake for CPU37. Four consecutive output
// positions map to distinct physical 1R1W banks. Coordinates advance by
// counters; no runtime divide is placed in the BRAM read-enable path.
module p125_runtime_window4 #(
 parameter MAX_ROW_WORDS=640,RING=8,
 localparam DEPTH=RING*MAX_ROW_WORDS/4,AW=$clog2(DEPTH)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_cin,input logic[3:0]cfg_kernel,
 input logic[1:0]cfg_stride,input logic[7:0]cfg_epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,input logic[63:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[511:0]m_data,
 output logic[15:0]m_tile,m_group,output logic[6:0]m_row,m_count,
 output logic protocol_error,output logic[31:0]output_words
);
 // Physical ring addressing uses a power-of-two mask. Legal read rows are
 // nonnegative (padding suppresses the other rows); avoid signed remainder,
 // which ADS otherwise leaves as an unsupported bmsSREM operator.
`ifndef SYNTHESIS
 initial if(RING<1||(RING&(RING-1))!=0)$fatal(1,"window ring must be a power of two");
`endif
 logic[15:0]height,width,groups,oh,ow,row_bank_words;
 logic stride2;logic[3:0]kernel;logic[7:0]epoch;
 logic[15:0]load_y,load_x,load_g,free_before,tile_id,base_y,base_x,ex_y,ex_x,cg;
 logic[31:0]pixels,tile_pixel;logic[6:0]row;
 logic[3:0]ky,kx;logic exhausted;
 wire[6:0]cur_m=pixels-tile_pixel>=32?7'd32:7'(pixels-tile_pixel);
 integer iy[0:3],ix[0:3],ymax,next_min,end_y,end_x,next_y,next_x,pad_size;
 logic[1:0]rb[0:3],rb_q[0:3];logic[AW-1:0]ra[0:3];logic[3:0]pad,pad_q;
 always_comb begin
  pad_size=int'(kernel>>1);
  end_y=int'(base_y);end_x=int'(base_x)+int'(cur_m)-1;
  next_y=int'(base_y);next_x=int'(base_x)+int'(cur_m);
  // CPU37 OW>=20 and M<=32, so at most two row crossings.
  for(integer n=0;n<2;n++)begin
   if(end_x>=int'(ow))begin end_x=end_x-int'(ow);end_y=end_y+1;end
   if(next_x>=int'(ow))begin next_x=next_x-int'(ow);next_y=next_y+1;end
  end
  ymax=(end_y<<stride2)+pad_size;if(ymax>=int'(height))ymax=int'(height)-1;
  next_min=(next_y<<stride2)-pad_size;if(next_min<0)next_min=0;if(next_min>int'(height))next_min=int'(height);
  for(integer l=0;l<4;l++)begin
   iy[l]=(int'(ex_y)<<stride2)+int'(ky)-pad_size;
   ix[l]=((int'(ex_x)+l)<<stride2)+int'(kx)-pad_size;
   pad[l]=int'(row)+l>=int'(cur_m)||iy[l]<0||iy[l]>=int'(height)||ix[l]<0||ix[l]>=int'(width);
   rb[l]=pad[l]?2'(l):2'(ix[l]>>stride2);
   ra[l]=pad[l]?0:AW'((iy[l]&(RING-1))*int'(row_bank_words)+
     (((ix[l]>>(2+int'(stride2)))<<stride2)+(stride2?(ix[l]&1):0))*int'(groups)+int'(cg));
  end
 end
 wire ready_rows=int'(load_y)>ymax;
 wire issue=busy&&!exhausted&&ready_rows&&(!m_valid||m_ready);
 wire end_tile=row+4>=cur_m&&ky==kernel-1&&kx==kernel-1&&cg==groups-1;
 wire put=s_valid&&s_ready;
 assign ready=!busy;
 assign s_ready=rst_n&&busy&&load_y<height&&load_y<free_before+RING;
 wire[1:0]wb=2'(load_x>>stride2);
 wire[AW-1:0]wa=AW'((load_y&16'(RING-1))*row_bank_words+
  (((load_x>>(2+int'(stride2)))<<stride2)+(stride2?(load_x&1):0))*groups+load_g);
 logic[127:0]rq[0:3];logic[AW-1:0]read_addr[0:3];logic[3:0]read_enable;
 always_comb begin
  read_enable=0;for(integer b=0;b<4;b++)read_addr[b]=0;
  for(integer l=0;l<4;l++)if(!pad[l])begin read_addr[rb[l]]=ra[l];read_enable[rb[l]]=1;end
 end
 for(genvar b=0;b<4;b++)begin:feature_bank
  (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:DEPTH-1];
  always_ff@(posedge clk)begin
   if(put&&wb==b)mem[wa]<=s_data;
   if(issue&&read_enable[b])rq[b]<=mem[read_addr[b]];
  end
 end
 for(genvar l=0;l<4;l++)assign m_data[l*128+:128]=pad_q[l]?128'd0:rq[rb_q[l]];
 logic release_q,last_q;logic[15:0]free_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;output_words<=0;m_valid<=0;exhausted<=0;
   height<=0;width<=0;groups<=0;oh<=0;ow<=0;row_bank_words<=0;stride2<=0;kernel<=0;epoch<=0;
   load_y<=0;load_x<=0;load_g<=0;free_before<=0;tile_id<=0;tile_pixel<=0;pixels<=0;
   base_y<=0;base_x<=0;ex_y<=0;ex_x<=0;cg<=0;row<=0;ky<=0;kx<=0;pad_q<=0;
   release_q<=0;last_q<=0;free_q<=0;m_tile<=0;m_group<=0;m_row<=0;m_count<=0;
  end else begin
   if(start&&ready)begin
    if(cfg_h<20||cfg_w<20||cfg_w[1:0]!=0||cfg_cin==0||cfg_cin[3:0]!=0||
       cfg_w*(cfg_cin>>4)>MAX_ROW_WORDS||(cfg_kernel!=1&&cfg_kernel!=3)||
       (cfg_stride!=1&&cfg_stride!=2)||(cfg_stride==2&&cfg_w[2:0]!=0))protocol_error<=1;
    busy<=1;done<=0;output_words<=0;m_valid<=0;exhausted<=0;
    height<=cfg_h;width<=cfg_w;groups<=cfg_cin>>4;stride2<=cfg_stride==2;kernel<=cfg_kernel;epoch<=cfg_epoch;
    oh<=cfg_h>>(cfg_stride==2);ow<=cfg_w>>(cfg_stride==2);
    pixels<=32'(cfg_h>>(cfg_stride==2))*32'(cfg_w>>(cfg_stride==2));
    row_bank_words<=16'((32'(cfg_w)*32'(cfg_cin>>4))>>2);
    load_y<=0;load_x<=0;load_g<=0;free_before<=0;tile_id<=0;tile_pixel<=0;
    base_y<=0;base_x<=0;ex_y<=0;ex_x<=0;cg<=0;row<=0;ky<=0;kx<=0;release_q<=0;last_q<=0;free_q<=0;
   end
   if(put)begin
    if(s_tag!={epoch,32'(load_y*width+load_x),load_g,8'd0})protocol_error<=1;
    if(load_g==groups-1)begin load_g<=0;if(load_x==width-1)begin load_x<=0;load_y<=load_y+1;end else load_x<=load_x+1;end
    else load_g<=load_g+1;
   end
   if(m_valid&&m_ready)begin
    output_words<=output_words+1;if(release_q)free_before<=free_q;
    if(last_q)begin done<=1;busy<=0;end
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     pad_q<=pad;for(integer l=0;l<4;l++)rb_q[l]<=rb[l];
     for(integer a=0;a<4;a++)for(integer b=a+1;b<4;b++)if(!pad[a]&&!pad[b]&&rb[a]==rb[b])protocol_error<=1;
     if(put&&read_enable[wb]&&wa==read_addr[wb])protocol_error<=1;
     m_tile<=tile_id;m_row<=row;m_count<=cur_m;m_group<=16'((ky*kernel+kx)*groups+cg);
     release_q<=end_tile;free_q<=16'(tile_pixel+cur_m==pixels?int'(height):next_min);
     last_q<=end_tile&&tile_pixel+cur_m==pixels;
     if(cg==groups-1)begin
      cg<=0;
      if(kx==kernel-1)begin
       kx<=0;
       if(ky==kernel-1)begin
        ky<=0;
        if(ex_x+4>=ow)begin ex_x<=0;ex_y<=ex_y+1;end else ex_x<=ex_x+4;
        if(row+4>=cur_m)begin
         row<=0;tile_pixel<=tile_pixel+cur_m;tile_id<=tile_id+1;base_y<=16'(next_y);base_x<=16'(next_x);
         if(tile_pixel+cur_m==pixels)exhausted<=1;
        end else row<=row+4;
       end else ky<=ky+1;
      end else kx<=kx+1;
     end else cg<=cg+1;
    end
   end
  end
 end
endmodule
