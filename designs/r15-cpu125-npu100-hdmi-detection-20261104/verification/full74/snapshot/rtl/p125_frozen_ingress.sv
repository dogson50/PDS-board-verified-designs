// Exact frozen camera ABI only: 1280x720 -> even samples 640x360,
// top/bottom 140 rows of RGB114, then round(pixel*128/255), clamp127.
// Input is a pair of adjacent RGB pixels from each selected even source row.
// The unchanged DDR reader must fetch those rows at stride 2*3840 bytes.
// Three independent consumers: feature, resize mirror, TILE4 input mirror.
module p125_frozen_ingress(
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[47:0]s_pair,input logic s_last,
 output logic[2:0]m_valid,input logic[2:0]m_ready,
 output logic[127:0]m_feature,output logic[23:0]m_rgb,
 output logic[63:0]m_tag,output logic[31:0]m_resize_addr,m_tile_addr,
 output logic m_last,output logic data_done,output logic protocol_error,
 output logic[31:0]source_pairs,resize_bytes,tile_bytes
);
 logic[2:0]pending;logic[9:0]x,y;logic exhausted;
 wire content=y>=140&&y<500;
 wire slot=(pending&~m_ready)==0;
 wire emit=rst_n&&!exhausted&&slot&&(!content||s_valid);
 wire[23:0]pixel=content?s_pair[23:0]:24'h727272;
 assign s_ready=rst_n&&!exhausted&&slot&&content;
 assign m_valid=pending;
 function automatic[7:0]norm(input[7:0]v);
  logic[15:0]n;begin n=(16'(v)*16'd128+16'd127)/16'd255;return n>127?8'd127:n[7:0];end
 endfunction
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pending<=0;x<=0;y<=0;exhausted<=0;data_done<=0;protocol_error<=0;
   source_pairs<=0;resize_bytes<=0;tile_bytes<=0;m_last<=0;
  end else begin
   if(m_valid[1]&&m_ready[1])resize_bytes<=resize_bytes+3;
   if(m_valid[2]&&m_ready[2])tile_bytes<=tile_bytes+16;
   if(pending!=0&&(pending&~m_ready)==0&&m_last)data_done<=1;
   if(s_valid&&s_ready)begin
    if(s_last!=(source_pairs==230399))protocol_error<=1;
    source_pairs<=source_pairs+1;
   end
   if(emit)begin
    pending<=3'b111;m_rgb<=pixel;
    m_feature<={104'd0,norm(pixel[23:16]),norm(pixel[15:8]),norm(pixel[7:0])};
    m_tag<={epoch,32'(y*640+x),16'd0,8'd0};
    m_resize_addr<=32'h02400000+32'((y*640+x)*3);
    m_tile_addr<=32'h00400000+32'((((y/4)*160+x/4)*16+(y%4)*4+x%4)*16);
    m_last<=y==639&&x==639;
    if(x==639)begin x<=0;y<=y+1;if(y==639)exhausted<=1;end else x<=x+1;
   end else pending<=pending&~m_ready;
  end
 end
endmodule
