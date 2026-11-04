// Four independent synchronous 1R1W feature banks. The bank function maps
// four consecutive output positions to distinct banks for either stride.
// A fixed 4x4 selector connects the registered bank responses to A-load lanes.
// This does not replicate a RAM or invent multiple reads on a single port.
module p125_window_gather4 #(
 parameter H=40,W=40,CIN=64,KERNEL=3,STRIDE=1,M=32,RING=8,
 localparam G=(CIN+15)/16,OH=(H+STRIDE-1)/STRIDE,OW=(W+STRIDE-1)/STRIDE,
 localparam PIXELS=OH*OW,BLOCKS=(W+4*STRIDE-1)/(4*STRIDE),
 localparam DEPTH=RING*BLOCKS*STRIDE*G,AW=$clog2(DEPTH)
)(
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,input logic[63:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[511:0]m_data,
 output logic[15:0]m_tile,m_kindex,m_lanemask,output logic[3:0]m_rowmask,
 output logic[6:0]m_row,m_count,output logic m_last,
 output logic protocol_error,output logic done,
 output logic[15:0]produced_rows,released_rows,
 output logic[31:0]row_wait,credit_wait,output_words
);
 localparam PAD=KERNEL/2;
 logic[15:0]load_y,load_x,load_g,free_before;
 logic[31:0]tile_pixel;logic[15:0]tile_id;
 logic[15:0]tile_y,tile_x;
 always_ff@(posedge clk)begin
  if(!rst_n)begin tile_y<=0;tile_x<=0;end
  else if(issue&&end_tile)begin
   if(tile_x+cur_m>=OW)begin tile_x<=tile_x+cur_m-OW;tile_y<=tile_y+1;end
   else tile_x<=tile_x+cur_m;
  end
 end
 logic[6:0]r;logic[3:0]ky,kx;logic[15:0]cg;
 logic exhausted;
 wire[6:0]cur_m=(PIXELS-tile_pixel>=M)?7'(M):7'(PIXELS-tile_pixel);
 integer iy[0:3],ix[0:3],ymax,next_min;
 logic[1:0]rb[0:3],rb_q[0:3];logic[AW-1:0]ra[0:3];logic[3:0]pad,pad_q;
 generate if(OW%M==0)begin:row_aligned_coordinates
 always_comb begin
  ymax=int'(tile_y)*STRIDE+PAD;if(ymax>=H)ymax=H-1;
  next_min=(int'(tile_y)+(int'(tile_x)+int'(cur_m)>=OW?1:0))*STRIDE-PAD;
  if(next_min<0)next_min=0;if(next_min>H)next_min=H;
  for(integer l=0;l<4;l++)begin
   iy[l]=int'(tile_y)*STRIDE+int'(ky)-PAD;
   ix[l]=(int'(tile_x)+int'(r)+l)*STRIDE+int'(kx)-PAD;
   pad[l]=r+l>=cur_m||iy[l]<0||iy[l]>=H||ix[l]<0||ix[l]>=W;
   rb[l]=pad[l]?2'(l):2'(($unsigned(iy[l])/STRIDE)*OW+($unsigned(ix[l])/STRIDE));
   ra[l]=pad[l]?0:AW'(($unsigned(iy[l])%RING)*BLOCKS*STRIDE*G+
        ($unsigned(ix[l])/(4*STRIDE))*STRIDE*G+($unsigned(ix[l])%STRIDE)*G+cg);
  end
 end
 end else begin:general_coordinates
 always_comb begin
   ymax=int'((tile_pixel+cur_m-1)/OW)*STRIDE+PAD;if(ymax>=H)ymax=H-1;
  next_min=int'((tile_pixel+cur_m)/OW)*STRIDE-PAD;if(next_min<0)next_min=0;if(next_min>H)next_min=H;
  for(integer l=0;l<4;l++)begin
   iy[l]=int'((tile_pixel+r+l)/OW)*STRIDE+int'(ky)-PAD;
   ix[l]=int'((tile_pixel+r+l)%OW)*STRIDE+int'(kx)-PAD;
   pad[l]=r+l>=cur_m||iy[l]<0||iy[l]>=H||ix[l]<0||ix[l]>=W;
   rb[l]=pad[l]?2'(l):2'((iy[l]/STRIDE)*OW+(ix[l]/STRIDE));
   ra[l]=pad[l]?0:AW'((iy[l]%RING)*BLOCKS*STRIDE*G+(ix[l]/(4*STRIDE))*STRIDE*G+(ix[l]%STRIDE)*G+cg);
  end
 end
 end endgenerate
 wire ready_rows=load_y>ymax;
 wire issue=rst_n&&!exhausted&&ready_rows&&(!m_valid||m_ready);
 wire end_tile=r+4>=cur_m&&ky==KERNEL-1&&kx==KERNEL-1&&cg==G-1;
 wire put=s_valid&&s_ready;
 assign s_ready=rst_n&&load_y<H&&load_y<free_before+RING;
 wire[1:0]wb=2'((load_y/STRIDE)*OW+load_x/STRIDE);
 wire[AW-1:0]wa=AW'((load_y%RING)*BLOCKS*STRIDE*G+(load_x/(4*STRIDE))*STRIDE*G+(load_x%STRIDE)*G+load_g);
 logic[127:0]rq[0:3];logic[AW-1:0]read_addr[0:3];logic[3:0]read_enable;
 always_comb begin
  read_enable=0;
  for(integer b=0;b<4;b++)read_addr[b]=0;
  for(integer l=0;l<4;l++)if(!pad[l])begin read_addr[rb[l]]=ra[l];read_enable[rb[l]]=1;end
 end
 for(genvar b=0;b<4;b++)begin:feature_bank
  (* ram_style="block" *)logic[127:0]mem[0:DEPTH-1];
  always_ff@(posedge clk)begin
   if(put&&wb==b)mem[wa]<=s_data;
   if(issue&&read_enable[b])rq[b]<=mem[read_addr[b]];
  end
 end
 for(genvar l=0;l<4;l++)assign m_data[l*128+:128]=pad_q[l]?128'd0:rq[rb_q[l]];
 logic release_q,last_q;logic[15:0]free_q;
 assign produced_rows=load_y;assign released_rows=free_before;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   load_y<=0;load_x<=0;load_g<=0;free_before<=0;tile_pixel<=0;tile_id<=0;
   r<=0;ky<=0;kx<=0;cg<=0;exhausted<=0;m_valid<=0;
   protocol_error<=0;done<=0;release_q<=0;last_q<=0;free_q<=0;
   row_wait<=0;credit_wait<=0;output_words<=0;pad_q<=0;
  end else begin
   if(put)begin
    if(s_tag[63:56]!=epoch||s_tag[55:24]!=load_y*W+load_x||s_tag[23:8]!=load_g)protocol_error<=1;
    if(load_g==G-1)begin load_g<=0;if(load_x==W-1)begin load_x<=0;load_y<=load_y+1;end else load_x<=load_x+1;end
    else load_g<=load_g+1;
   end
   if(!exhausted&&!ready_rows)row_wait<=row_wait+1;
   if(s_valid&&!s_ready)credit_wait<=credit_wait+1;
   if(m_valid&&m_ready)begin output_words<=output_words+1;if(release_q)free_before<=free_q;if(last_q)done<=1;end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     pad_q<=pad;for(integer l=0;l<4;l++)rb_q[l]<=rb[l];
     // This assertion is a protocol check, not a multiplexed-port fallback.
     for(integer a=0;a<4;a++)for(integer b=a+1;b<4;b++)
      if(!pad[a]&&!pad[b]&&rb[a]==rb[b])protocol_error<=1;
     m_tile<=tile_id;m_row<=r;m_count<=cur_m;m_rowmask<=4'hf>>(r+4<=cur_m?0:r+4-cur_m);
     m_kindex<=16'((ky*KERNEL+kx)*CIN+cg*16);
     m_lanemask<=16'hffff>>(CIN-cg*16>=16?0:16-(CIN-cg*16));
     m_last<=end_tile;release_q<=end_tile;free_q<=16'(tile_pixel+cur_m==PIXELS?H:next_min);
     last_q<=end_tile&&tile_pixel+cur_m==PIXELS;
     if(cg==G-1)begin
      cg<=0;
      if(kx==KERNEL-1)begin
       kx<=0;
       if(ky==KERNEL-1)begin ky<=0;if(r+4>=cur_m)begin r<=0;tile_pixel<=tile_pixel+cur_m;tile_id<=tile_id+1;if(tile_pixel+cur_m==PIXELS)exhausted<=1;end else r<=r+4;end
       else ky<=ky+1;
      end else kx<=kx+1;
     end else cg<=cg+1;
    end
   end
  end
 end
endmodule

// Four independent synchronous 1R1W feature banks. The bank function maps
// four consecutive output positions to distinct banks for either stride.
// A fixed 4x4 selector connects the registered bank responses to A-load lanes.
// This does not replicate a RAM or invent multiple reads on a single port.
module p125_window_gather4_external #(
 parameter H=40,W=40,CIN=64,KERNEL=3,STRIDE=1,M=32,RING=8,
 localparam G=(CIN+15)/16,OH=(H+STRIDE-1)/STRIDE,OW=(W+STRIDE-1)/STRIDE,
 localparam PIXELS=OH*OW,BLOCKS=(W+4*STRIDE-1)/(4*STRIDE),
 localparam DEPTH=RING*BLOCKS*STRIDE*G,AW=$clog2(DEPTH)
)(
 output logic[3:0]feature_we,feature_re,
 output logic[3:0][10:0]feature_wa,feature_ra,
 output logic[3:0][127:0]feature_wd,input logic[3:0][127:0]feature_rd,
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,input logic[63:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[511:0]m_data,
 output logic[15:0]m_tile,m_kindex,m_lanemask,output logic[3:0]m_rowmask,
 output logic[6:0]m_row,m_count,output logic m_last,
 output logic protocol_error,output logic done,
 output logic[15:0]produced_rows,released_rows,
 output logic[31:0]row_wait,credit_wait,output_words
);
 localparam PAD=KERNEL/2;
 localparam LYW=(H>0&&H<65535)?$clog2(H+1):16;
 localparam LXW=(W>1&&W<65536)?$clog2(W):16;
 localparam LGW=(G>1&&G<65536)?$clog2(G):16;
 logic[LYW-1:0]load_y;logic[LXW-1:0]load_x;logic[LGW-1:0]load_g;
 logic[15:0]free_before;
 localparam TPW=(PIXELS>0&&PIXELS<2147483647)?$clog2(PIXELS+1):32;
 localparam TILES=(M>0)?(PIXELS+M-1)/M:65535;
 localparam TIW=(TILES>1&&TILES<65535)?$clog2(TILES+1):16;
 logic[TPW-1:0]tile_pixel;logic[TIW-1:0]tile_id;
 localparam TYW=(OW>0&&M>0&&OW%M==0&&OH>0&&OH<65535)?$clog2(OH+1):16;
 localparam TXW=(OW>1&&M>0&&OW%M==0&&OW<65535)?$clog2(OW+1):16;
 logic[TYW-1:0]tile_y;logic[TXW-1:0]tile_x;
 always_ff@(posedge clk)begin
  if(!rst_n)begin tile_y<=0;tile_x<=0;end
  else if(issue&&end_tile)begin
   if(tile_x+cur_m>=OW)begin tile_x<=tile_x+cur_m-OW;tile_y<=tile_y+1;end
   else tile_x<=tile_x+cur_m;
  end
 end
 logic[6:0]r;logic[3:0]ky,kx;logic[15:0]cg;
 logic exhausted;
 // For an integral number of tiles, every live tile has exactly M
 // positions. Exhaustion is set on the same final tile edge; after that
 // the original remaining-pixel expression is zero. Keep the generic
 // partial-tile implementation for all other geometries.
 wire[6:0]cur_m;
 generate if(M>0&&M<128&&PIXELS%M==0)begin:complete_tiles
  assign cur_m=exhausted?7'd0:7'(M);
 end else begin:partial_tiles
  assign cur_m=(PIXELS-tile_pixel>=M)?7'(M):7'(PIXELS-tile_pixel);
 end endgenerate
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&cur_m!==((PIXELS-tile_pixel>=M)?7'(M):7'(PIXELS-tile_pixel)))
  $fatal(1,"GATHER_COUNT_ALIGNMENT_MISMATCH");
`endif
 integer iy[0:3],ix[0:3],ymax,next_min;
 logic[1:0]rb[0:3],rb_q[0:3];logic[AW-1:0]ra[0:3];logic[3:0]pad,pad_q;
 generate if(OW%M==0)begin:row_aligned_coordinates
 always_comb begin
  ymax=int'(tile_y)*STRIDE+PAD;if(ymax>=H)ymax=H-1;
  next_min=(int'(tile_y)+(int'(tile_x)+int'(cur_m)>=OW?1:0))*STRIDE-PAD;
  if(next_min<0)next_min=0;if(next_min>H)next_min=H;
  for(integer l=0;l<4;l++)begin
   iy[l]=int'(tile_y)*STRIDE+int'(ky)-PAD;
   ix[l]=(int'(tile_x)+int'(r)+l)*STRIDE+int'(kx)-PAD;
   pad[l]=r+l>=cur_m||iy[l]<0||iy[l]>=H||ix[l]<0||ix[l]>=W;
   rb[l]=pad[l]?2'(l):2'(($unsigned(iy[l])/STRIDE)*OW+($unsigned(ix[l])/STRIDE));
   ra[l]=pad[l]?0:AW'(($unsigned(iy[l])%RING)*BLOCKS*STRIDE*G+
        ($unsigned(ix[l])/(4*STRIDE))*STRIDE*G+($unsigned(ix[l])%STRIDE)*G+cg);
  end
 end
 end else begin:general_coordinates
 always_comb begin
   ymax=int'((tile_pixel+cur_m-1)/OW)*STRIDE+PAD;if(ymax>=H)ymax=H-1;
  next_min=int'((tile_pixel+cur_m)/OW)*STRIDE-PAD;if(next_min<0)next_min=0;if(next_min>H)next_min=H;
  for(integer l=0;l<4;l++)begin
   iy[l]=int'((tile_pixel+r+l)/OW)*STRIDE+int'(ky)-PAD;
   ix[l]=int'((tile_pixel+r+l)%OW)*STRIDE+int'(kx)-PAD;
   pad[l]=r+l>=cur_m||iy[l]<0||iy[l]>=H||ix[l]<0||ix[l]>=W;
   rb[l]=pad[l]?2'(l):2'((iy[l]/STRIDE)*OW+(ix[l]/STRIDE));
   ra[l]=pad[l]?0:AW'((iy[l]%RING)*BLOCKS*STRIDE*G+(ix[l]/(4*STRIDE))*STRIDE*G+(ix[l]%STRIDE)*G+cg);
  end
 end
 end endgenerate
 wire ready_rows=load_y>ymax;
 wire issue=rst_n&&!exhausted&&ready_rows&&(!m_valid||m_ready);
 wire end_tile=r+4>=cur_m&&ky==KERNEL-1&&kx==KERNEL-1&&cg==G-1;
 wire put=s_valid&&s_ready;
 assign s_ready=rst_n&&load_y<H&&load_y<free_before+RING;
 wire[1:0]wb=2'((load_y/STRIDE)*OW+load_x/STRIDE);
 wire[AW-1:0]wa=AW'((load_y%RING)*BLOCKS*STRIDE*G+(load_x/(4*STRIDE))*STRIDE*G+(load_x%STRIDE)*G+load_g);
 logic[127:0]rq[0:3];logic[AW-1:0]read_addr[0:3];logic[3:0]read_enable;
 always_comb begin
  read_enable=0;
  for(integer b=0;b<4;b++)read_addr[b]=0;
  for(integer l=0;l<4;l++)if(!pad[l])begin read_addr[rb[l]]=ra[l];read_enable[rb[l]]=1;end
 end
 for(genvar b=0;b<4;b++)begin:external_feature_bank
  assign feature_we[b]=put&&wb==b;
  assign feature_re[b]=issue&&read_enable[b];
  assign feature_wa[b]=11'(wa);assign feature_ra[b]=11'(read_addr[b]);
  assign feature_wd[b]=s_data;
  assign rq[b]=feature_rd[b];
 end
 for(genvar l=0;l<4;l++)assign m_data[l*128+:128]=pad_q[l]?128'd0:rq[rb_q[l]];
 logic release_q,last_q;logic[15:0]free_q;
 assign produced_rows=load_y;assign released_rows=free_before;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   load_y<=0;load_x<=0;load_g<=0;free_before<=0;tile_pixel<=0;tile_id<=0;
   r<=0;ky<=0;kx<=0;cg<=0;exhausted<=0;m_valid<=0;
   protocol_error<=0;done<=0;release_q<=0;last_q<=0;free_q<=0;
   row_wait<=0;credit_wait<=0;output_words<=0;pad_q<=0;
  end else begin
   if(put)begin
    if(s_tag[63:56]!=epoch||s_tag[55:24]!=load_y*W+load_x||s_tag[23:8]!=load_g)protocol_error<=1;
    if(load_g==G-1)begin load_g<=0;if(load_x==W-1)begin load_x<=0;load_y<=load_y+1;end else load_x<=load_x+1;end
    else load_g<=load_g+1;
   end
   if(!exhausted&&!ready_rows)row_wait<=row_wait+1;
   if(s_valid&&!s_ready)credit_wait<=credit_wait+1;
   if(m_valid&&m_ready)begin output_words<=output_words+1;if(release_q)free_before<=free_q;if(last_q)done<=1;end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     pad_q<=pad;for(integer l=0;l<4;l++)rb_q[l]<=rb[l];
     // This assertion is a protocol check, not a multiplexed-port fallback.
     for(integer a=0;a<4;a++)for(integer b=a+1;b<4;b++)
      if(!pad[a]&&!pad[b]&&rb[a]==rb[b])protocol_error<=1;
     m_tile<=tile_id;m_row<=r;m_count<=cur_m;m_rowmask<=4'hf>>(r+4<=cur_m?0:r+4-cur_m);
     m_kindex<=16'((ky*KERNEL+kx)*CIN+cg*16);
     m_lanemask<=16'hffff>>(CIN-cg*16>=16?0:16-(CIN-cg*16));
     m_last<=end_tile;release_q<=end_tile;free_q<=16'(tile_pixel+cur_m==PIXELS?H:next_min);
     last_q<=end_tile&&tile_pixel+cur_m==PIXELS;
     if(cg==G-1)begin
      cg<=0;
      if(kx==KERNEL-1)begin
       kx<=0;
       if(ky==KERNEL-1)begin ky<=0;if(r+4>=cur_m)begin r<=0;tile_pixel<=tile_pixel+cur_m;tile_id<=tile_id+1;if(tile_pixel+cur_m==PIXELS)exhausted<=1;end else r<=r+4;end
       else ky<=ky+1;
      end else kx<=kx+1;
     end else cg<=cg+1;
    end
   end
  end
 end
endmodule
