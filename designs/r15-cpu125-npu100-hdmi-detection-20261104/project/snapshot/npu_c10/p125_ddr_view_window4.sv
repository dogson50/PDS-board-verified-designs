// One physical four-bank row store serves both DDR TILE4 intake and spatial
// window/raster reads. There is no separate TILE4-to-raster stripe memory.
// A whole four-row DDR block is reserved before issuing any of its bursts;
// readers see it only after every channel group has arrived. Thus one 1R1W
// port per bank suffices, with no read/write alias and no read-during-write
// primitive semantics dependency. Upsample reuses this store in raster mode.
module p125_ddr_view_window4 #(
 parameter MAX_ROW_WORDS=640,RING=12,
 localparam DEPTH=RING*MAX_ROW_WORDS/4,AW=$clog2(DEPTH)
)(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_cin,input logic[3:0]cfg_kernel,
 input logic[1:0]cfg_stride,input logic[7:0]cfg_epoch,input logic cfg_raster,
 input logic[2:0]cfg_segments,input logic[3:0][31:0]cfg_base,
 input logic[3:0][15:0]cfg_offset,cfg_count,
 output logic m_valid,input logic m_ready,output logic[511:0]m_data,
 output logic[15:0]m_tile,m_group,output logic[6:0]m_row,m_count,
 output logic[63:0]m_raster_tag,output logic m_last,
 output logic protocol_error,output logic[31:0]output_words,source_bytes,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
`ifndef SYNTHESIS
 initial if(RING!=12)$fatal(1,"DDR view ring requires three four-row slots");
`endif
 logic[15:0]height,width,groups,oh,ow,row_bank_words;
 logic stride2,raster_mode;logic[3:0]kernel;logic[7:0]epoch;
 logic[2:0]segments;logic[3:0][31:0]base;
 logic[3:0][15:0]offset,count;
 logic[31:0]group_bytes;
 logic[15:0]load_y,load_group,load_index,free_before,tile_id,base_y,base_x,ex_y,ex_x,cg;
 logic command_active;logic[1:0]load_slot;
 logic[31:0]pixels,tile_pixel;logic[6:0]row;
 logic[3:0]ky,kx;logic exhausted;
 wire[6:0]cur_m=raster_mode?7'd1:(pixels-tile_pixel>=32?7'd32:7'(pixels-tile_pixel));
 wire[6:0]step=raster_mode?7'd1:7'd4;
 integer iy[0:3],ix[0:3],read_slot[0:3],block_distance[0:3],ymax,next_min,end_y,end_x,next_y,next_x,pad_size;
 logic[1:0]rb[0:3],rb_q[0:3];logic[AW-1:0]ra[0:3];logic[3:0]pad,pad_q;
 always_comb begin
  pad_size=int'(kernel>>1);
  end_y=int'(base_y);end_x=int'(base_x)+int'(cur_m)-1;
  next_y=int'(base_y);next_x=int'(base_x)+int'(cur_m);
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
   // load_slot points to the next unpublished block. Any visible row is
   // in one of the preceding three blocks. This bounded relative mapping
   // needs one subtraction, and never synthesizes a signed %12 operator.
   block_distance[l]=int'(load_y>>2)-(iy[l]>>2);
   read_slot[l]=int'(load_slot)+3-block_distance[l];
   if(read_slot[l]>=3)read_slot[l]=read_slot[l]-3;
   ra[l]=pad[l]?0:AW'((read_slot[l]*4+(iy[l]&3))*int'(row_bank_words)+
     (((ix[l]>>(2+int'(stride2)))<<stride2)+(stride2?(ix[l]&1):0))*int'(groups)+int'(cg));
  end
 end
 logic[31:0]selected_base;logic[15:0]selected_group;
 integer cumulative;logic found;
 always_comb begin
  cumulative=0;selected_base=0;selected_group=0;found=0;
  for(integer i=0;i<4;i++)begin
   if(i<segments&&!found&&int'(load_group)<cumulative+int'(count[i]))begin
    selected_base=base[i];selected_group=16'(int'(load_group)-cumulative)+offset[i];found=1;
   end
   cumulative=cumulative+int'(count[i]);
  end
 end
 assign ready=!busy;
 // Reserve the entire TILE4 block, not just the next arriving row. The
 // load_y watermark is published only at the last group's final response.
 assign rd_cmd=busy&&load_y<height&&32'(load_y)+4<=32'(free_before)+RING&&!command_active;
 assign rd_addr=selected_base+32'(selected_group)*group_bytes+32'(load_y)*width*16;
 assign rd_bytes=16'(width<<6);
 assign rd_ready=busy&&command_active;
 wire put=rd_valid&&rd_ready;
 wire[15:0]write_y=load_y+16'(load_index[3:2]);
 wire[15:0]write_x=16'(load_index>>4)*4+16'(load_index[1:0]);
 wire[1:0]wb=2'(write_x>>stride2);
 wire[AW-1:0]wa=AW'((16'(load_slot)*4+16'(load_index[3:2]))*row_bank_words+
  (((write_x>>(2+int'(stride2)))<<stride2)+(stride2?(write_x&1):0))*groups+load_group);
 wire ready_rows=int'(load_y)>ymax;
 wire issue=busy&&!exhausted&&ready_rows&&(!m_valid||m_ready);
 wire end_tile=row+step>=cur_m&&ky==kernel-1&&kx==kernel-1&&cg==groups-1;
 logic[127:0]rq[0:3];logic[AW-1:0]read_addr[0:3];logic[3:0]read_enable;
 always_comb begin
  read_enable=0;for(integer b=0;b<4;b++)read_addr[b]=0;
  for(integer l=0;l<4;l++)if(!pad[l])begin read_addr[rb[l]]=ra[l];read_enable[rb[l]]=1;end
 end
 for(genvar b=0;b<4;b++)begin:feature_bank
  (* syn_ramstyle="block_ram" *)logic[127:0]mem[0:DEPTH-1];
  always_ff@(posedge clk)begin
   if(put&&wb==b)mem[wa]<=rd_data;
   if(issue&&read_enable[b])rq[b]<=mem[read_addr[b]];
  end
 end
 for(genvar l=0;l<4;l++)assign m_data[l*128+:128]=pad_q[l]?128'd0:rq[rb_q[l]];
 logic release_q,last_q;logic[15:0]free_q;
 assign m_last=last_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;output_words<=0;source_bytes<=0;m_valid<=0;exhausted<=0;
   height<=0;width<=0;groups<=0;oh<=0;ow<=0;row_bank_words<=0;stride2<=0;raster_mode<=0;kernel<=0;epoch<=0;
   segments<=0;base<=0;offset<=0;count<=0;group_bytes<=0;command_active<=0;load_slot<=0;
   load_y<=0;load_group<=0;load_index<=0;free_before<=0;tile_id<=0;tile_pixel<=0;pixels<=0;
   base_y<=0;base_x<=0;ex_y<=0;ex_x<=0;cg<=0;row<=0;ky<=0;kx<=0;pad_q<=0;
   release_q<=0;last_q<=0;free_q<=0;m_tile<=0;m_group<=0;m_row<=0;m_count<=0;m_raster_tag<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   if(start&&ready)begin
    if(cfg_h<20||cfg_w<20||cfg_h[1:0]!=0||cfg_w[1:0]!=0||cfg_cin==0||cfg_cin[3:0]!=0||
       cfg_w*(cfg_cin>>4)>MAX_ROW_WORDS||(cfg_kernel!=1&&cfg_kernel!=3)||
       (cfg_stride!=1&&cfg_stride!=2)||(cfg_stride==2&&cfg_w[2:0]!=0)||
       cfg_segments==0||cfg_segments>4||
       32'(cfg_count[0])+32'(cfg_count[1])+32'(cfg_count[2])+32'(cfg_count[3])!=(cfg_cin>>4)||
       (cfg_raster&&(cfg_kernel!=1||cfg_stride!=1)))protocol_error<=1;
    busy<=1;done<=0;output_words<=0;source_bytes<=0;m_valid<=0;exhausted<=0;
    height<=cfg_h;width<=cfg_w;groups<=cfg_cin>>4;stride2<=cfg_stride==2;raster_mode<=cfg_raster;kernel<=cfg_kernel;epoch<=cfg_epoch;
    segments<=cfg_segments;base<=cfg_base;offset<=cfg_offset;count<=cfg_count;
    group_bytes<=32'(cfg_h)*cfg_w*16;command_active<=0;load_slot<=0;
    oh<=cfg_h>>(cfg_stride==2);ow<=cfg_w>>(cfg_stride==2);
    pixels<=32'(cfg_h>>(cfg_stride==2))*32'(cfg_w>>(cfg_stride==2));
    row_bank_words<=16'((32'(cfg_w)*32'(cfg_cin>>4))>>2);
    load_y<=0;load_group<=0;load_index<=0;free_before<=0;tile_id<=0;tile_pixel<=0;
    base_y<=0;base_x<=0;ex_y<=0;ex_x<=0;cg<=0;row<=0;ky<=0;kx<=0;release_q<=0;last_q<=0;free_q<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin command_active<=1;load_index<=0;if(!found)protocol_error<=1;end
   if(put)begin
    if(rd_keep!=16'hffff||rd_last!=(load_index==width*4-1)||wa>=DEPTH)protocol_error<=1;
    source_bytes<=source_bytes+16;load_index<=load_index+1;
    if(rd_last)begin
     command_active<=0;
     if(load_group==groups-1)begin load_group<=0;load_y<=load_y+4;load_slot<=load_slot==2?2'd0:load_slot+1'b1;end
     else load_group<=load_group+1;
    end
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
     for(integer l=0;l<4;l++)if(!pad[l]&&(ra[l]>=DEPTH||block_distance[l]<1||block_distance[l]>3))protocol_error<=1;
     if(put&&read_enable[wb]&&wa==read_addr[wb])protocol_error<=1;
     m_tile<=tile_id;m_row<=row;m_count<=cur_m;m_group<=16'((ky*kernel+kx)*groups+cg);
     m_raster_tag<={epoch,tile_pixel,cg,8'd0};
     release_q<=end_tile;free_q<=16'(tile_pixel+cur_m==pixels?int'(height):next_min);
     last_q<=end_tile&&tile_pixel+cur_m==pixels;
     if(cg==groups-1)begin
      cg<=0;
      if(kx==kernel-1)begin
       kx<=0;
       if(ky==kernel-1)begin
        ky<=0;
        if(ex_x+step>=ow)begin ex_x<=0;ex_y<=ex_y+1;end else ex_x<=ex_x+16'(step);
        if(row+step>=cur_m)begin
         row<=0;tile_pixel<=tile_pixel+cur_m;tile_id<=tile_id+1;base_y<=16'(next_y);base_x<=16'(next_x);
         if(tile_pixel+cur_m==pixels)exhausted<=1;
        end else row<=row+step;
       end else ky<=ky+1;
      end else kx<=kx+1;
     end else cg<=cg+1;
    end
   end
  end
 end
endmodule
