// W0 stores little-endian B,G,R,0. Preserve the frozen adjacent RGB-pair ABI.
// Only even source rows are required by the existing 1280x720 ingress.
module vision_video32_reader #(
 parameter integer WAIT_LIMIT=1000000
)(
 input wire clk,rst_n,
 input wire frame_valid,input wire [31:0] frame_base,frame_id,
 output wire tr_cmd,input wire tr_cmd_ready,output wire [31:0] tr_addr,
 output wire [15:0] tr_bytes,output wire [2:0] tr_blocks,
 output wire tr_wide,tr_quad,input wire tr_valid,output wire tr_take,
 input wire [255:0] tr_data,input wire [31:0] tr_keep,
 input wire tr_last,tr_error,
 output wire m_valid,input wire m_ready,output wire [47:0] m_pair,
 output wire m_last,output reg done,protocol_error,
 output reg [31:0] source_bytes,source_pairs,accepted_frame_id
);
 reg acquired,in_row,held,half;
 reg [31:0] base;
 reg [8:0] row,row_beats;
 reg [127:0] pixels;
 reg [31:0] wait_cycles;
 wire base_ok=frame_base==32'h00000000||frame_base==32'h01000000||frame_base==32'h02000000;
 wire pop=m_valid&&m_ready;
 wire room=!held||(pop&&half);
 wire [63:0] pair_words=half?pixels[127:64]:pixels[63:0];
 // Packed pair byte0=R0, byte1=G0, byte2=B0, then R1/G1/B1.
 assign m_pair={pair_words[39:32],pair_words[47:40],pair_words[55:48],
                pair_words[7:0],pair_words[15:8],pair_words[23:16]};
 assign m_valid=rst_n&&held&&!done&&!protocol_error;
 assign m_last=source_pairs==230399;
 assign tr_cmd=rst_n&&acquired&&!in_row&&!done&&!protocol_error&&row<360;
 assign tr_addr=base+32'(row)*32'd10240;
 assign tr_bytes=16'd5120;
 assign tr_blocks=1;
 assign tr_wide=1;
 assign tr_quad=0;
 // After a fault drain any outstanding descriptor; never publish bad pixels.
 assign tr_take=rst_n&&in_row&&(protocol_error||room);
 always @(posedge clk) begin
  if(!rst_n)begin
   acquired<=0;in_row<=0;held<=0;half<=0;base<=0;row<=0;row_beats<=0;
   pixels<=0;done<=0;protocol_error<=0;source_bytes<=0;source_pairs<=0;
   accepted_frame_id<=0;wait_cycles<=0;
  end else begin
   if(!acquired&&frame_valid&&!protocol_error)begin
    if(!base_ok)protocol_error<=1;
    else begin acquired<=1;base<=frame_base;accepted_frame_id<=frame_id;end
   end
   if(tr_cmd&&tr_cmd_ready)begin in_row<=1;row_beats<=0;end
   if(pop)begin
    source_pairs<=source_pairs+1;
    if(half)begin held<=0;half<=0;end else half<=1;
    if(m_last)begin
     if(source_bytes!=1843200||row!=360||in_row||!half)protocol_error<=1;
     else done<=1;
    end
   end
   if(tr_valid&&tr_take)begin
    source_bytes<=source_bytes+16;row_beats<=row_beats+1;
    if(tr_error||tr_keep!=32'h0000ffff||tr_last!=(row_beats==319))begin
     protocol_error<=1;held<=0;
    end else if(!protocol_error)begin pixels<=tr_data[127:0];held<=1;half<=0;end
    if(tr_last)begin in_row<=0;row<=row+1;end
   end
   if(in_row&&tr_take&&!tr_valid&&!protocol_error)begin
    if(wait_cycles==WAIT_LIMIT-1)begin protocol_error<=1;held<=0;end
    else wait_cycles<=wait_cycles+1;
   end else wait_cycles<=0;
  end
 end
endmodule
