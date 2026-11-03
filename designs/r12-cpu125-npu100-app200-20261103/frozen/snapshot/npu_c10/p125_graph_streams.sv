// Tags are {epoch[7:0], raster_pixel[31:0], channel_group[15:0], owner[7:0]}.
// Every queue is finite. A mismatched join stalls and latches a fault.
module p125_residual_join #(parameter DEPTH=16)(
 input logic clk,rst_n,input logic[1:0]s_valid,output logic[1:0]s_ready,
 input logic[255:0]s_data,input logic[127:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[63:0]m_tag,output logic protocol_error
);
 wire[1:0]v,r;wire[191:0]d[0:1];
 for(genvar b=0;b<2;b++)begin:q
  wire[$clog2(DEPTH):0]occupancy;
  p125_stream_fifo #(.W(192),.DEPTH(DEPTH)) fifo(.clk,.rst_n,
   .s_valid(s_valid[b]),.s_ready(s_ready[b]),.s_data({s_tag[b*64+:64],s_data[b*128+:128]}),
   .m_valid(v[b]),.m_ready(r[b]),.m_data(d[b]),.occupancy);
 end
 wire match_tag=d[0][191:128]==d[1][191:128];
 wire take=&v&&match_tag&&!protocol_error&&(!m_valid||m_ready);
 assign r={2{take}};
 function automatic[7:0]add_sat(input signed[7:0]a,b);
  logic signed[8:0]sum;
  begin sum={a[7],a}+{b[7],b};return sum>127?8'h7f:sum< -128?8'h80:sum[7:0];end
 endfunction
 always_ff@(posedge clk)begin
  if(!rst_n)begin m_valid<=0;protocol_error<=0;end
  else begin
   if(&v&&!match_tag)protocol_error<=1;
   if(!m_valid||m_ready)begin
    m_valid<=take;
    if(take)begin
     m_tag<=d[0][191:128];
     for(integer l=0;l<16;l++)m_data[l*8+:8]<=add_sat($signed(d[0][l*8+:8]),$signed(d[1][l*8+:8]));
    end
   end
  end
 end
endmodule

// Per-pixel virtual concat. Each producer remains in its native raster order.
module p125_concat_stream #(parameter G0=8,G1=8,G2=8,G3=8,DEPTH=16,OWNER=0)(
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic[3:0]s_valid,output logic[3:0]s_ready,
 input logic[511:0]s_data,input logic[255:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[63:0]m_tag,output logic protocol_error
);
 wire[3:0]v;logic[3:0]r;wire[191:0]d[0:3];
 for(genvar b=0;b<4;b++)begin:q
  wire[$clog2(DEPTH):0]occupancy;
  p125_stream_fifo #(.W(192),.DEPTH(DEPTH)) fifo(.clk,.rst_n,
   .s_valid(s_valid[b]),.s_ready(s_ready[b]),.s_data({s_tag[b*64+:64],s_data[b*128+:128]}),
   .m_valid(v[b]),.m_ready(r[b]),.m_data(d[b]),.occupancy);
 end
 function automatic integer groups(input[1:0]b);
  case(b)0:return G0;1:return G1;2:return G2;default:return G3;endcase
 endfunction
 localparam LAST=G3?3:G2?2:G1?1:0;
 logic[1:0]branch;logic[15:0]local_group,global_group;logic[31:0]pixel;
 wire[63:0]tag=d[branch][191:128];
 wire tag_ok=tag[63:56]==epoch&&tag[55:24]==pixel&&tag[23:8]==local_group;
 wire take=v[branch]&&tag_ok&&!protocol_error&&(!m_valid||m_ready);
 always_comb begin r=0;r[branch]=take;end
 always_ff@(posedge clk)begin
  if(!rst_n)begin branch<=0;local_group<=0;global_group<=0;pixel<=0;m_valid<=0;protocol_error<=0;end
  else begin
   if(v[branch]&&!tag_ok)protocol_error<=1;
   if(!m_valid||m_ready)begin
    m_valid<=take;
    if(take)begin
     m_data<=d[branch][127:0];m_tag<={epoch,pixel,global_group,8'(OWNER)};
     if(local_group==groups(branch)-1)begin
      local_group<=0;
      if(branch==LAST)begin branch<=0;global_group<=0;pixel<=pixel+1;end
      else begin branch<=branch+1;global_group<=global_group+1;end
     end else begin local_group<=local_group+1;global_group<=global_group+1;end
    end
   end
  end
 end
endmodule

// Nearest-neighbor 2x: two synchronous line slots, horizontal pixel replay
// and a second row replay. Slot release follows the final consumer handshake.
module p125_upsample2_stream #(parameter H=20,W=20,G=16,OWNER=36,
 localparam ROW=W*G,AW=$clog2(2*ROW))(
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,input logic[63:0]s_tag,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,output logic[63:0]m_tag,
 output logic protocol_error,output logic done
);
 (* ram_style="block" *)logic[127:0]mem[0:2*ROW-1];
 logic[1:0]ready_bank;logic[15:0]load_y,load_word,oy,ox,og;
 logic exhausted,release_q,release_bank,last_q;
 wire put=s_valid&&s_ready;
 wire issue=!exhausted&&ready_bank[(oy>>1)&1]&&(!m_valid||m_ready);
 assign s_ready=rst_n&&load_y<H&&!ready_bank[load_y[0]];
 wire[AW-1:0]wa=AW'(load_y[0]*ROW+load_word);
 wire[AW-1:0]ra=AW'(((oy>>1)&1)*ROW+(ox>>1)*G+og);
 always_ff@(posedge clk)begin
  if(put)mem[wa]<=s_data;
  if(issue)m_data<=mem[ra];
  if(!rst_n)begin
   ready_bank<=0;load_y<=0;load_word<=0;oy<=0;ox<=0;og<=0;exhausted<=0;
   m_valid<=0;protocol_error<=0;done<=0;release_q<=0;last_q<=0;release_bank<=0;
  end else begin
   if(put)begin
    if(s_tag[63:56]!=epoch||s_tag[55:24]!=load_y*W+load_word/G||s_tag[23:8]!=load_word%G)protocol_error<=1;
    if(load_word==ROW-1)begin load_word<=0;load_y<=load_y+1;ready_bank[load_y[0]]<=1;end
    else load_word<=load_word+1;
   end
   if(m_valid&&m_ready)begin
    if(release_q)ready_bank[release_bank]<=0;
    if(last_q)done<=1;
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
     m_tag<={epoch,32'(oy*(2*W)+ox),16'(og),8'(OWNER)};
     release_q<=oy[0]&&ox==2*W-1&&og==G-1;release_bank<=(oy>>1)&1;
     last_q<=oy==2*H-1&&ox==2*W-1&&og==G-1;
     if(og==G-1)begin
      og<=0;
      if(ox==2*W-1)begin ox<=0;oy<=oy+1;if(oy==2*H-1)exhausted<=1;end
      else ox<=ox+1;
     end else og<=og+1;
    end
   end
  end
 end
endmodule
