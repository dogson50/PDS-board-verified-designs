// Runtime publication of a private quant stage, including the real final
// short read. Used by CPU37 after the preceding CPU-owned public slot ACK.
module p125_linear_copy(
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[31:0]cfg_src,cfg_dst,cfg_bytes,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,output logic protocol_error,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 logic[31:0]src,dst,nbytes,offset,received;logic active,half,finished;
 logic[127:0]partial;
 assign ready=!busy;
 assign rd_cmd=busy&&!active&&!finished;
 assign rd_addr=src+offset;assign rd_bytes=16'(nbytes-offset>=4096?4096:nbytes-offset);
 assign rd_ready=busy&&(!m_valid||m_ready);
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;protocol_error<=0;src<=0;dst<=0;nbytes<=0;offset<=0;received<=0;active<=0;half<=0;finished<=0;m_valid<=0;
   partial<=0;m_addr<=0;m_flush<=0;m_last<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   if(start&&ready)begin
    if(cfg_bytes==0||cfg_bytes[4:0]!=0)protocol_error<=1;
    busy<=1;done<=0;src<=cfg_src;dst<=cfg_dst;nbytes<=cfg_bytes;offset<=0;received<=0;active<=0;half<=0;finished<=0;m_valid<=0;
   end
   if(rd_cmd&&rd_cmd_ready)active<=1;
   if(m_valid&&m_ready)begin m_valid<=0;if(m_last)begin busy<=0;done<=1;end end
   if(rd_valid&&rd_ready)begin
    if(rd_keep!=16'hffff||rd_last!=(received+16==offset+32'(rd_bytes)))protocol_error<=1;
    received<=received+16;half<=!half;
    if(!half)partial<=rd_data;
    else begin m_valid<=1;m_data<={rd_data,partial};m_addr<=dst+received-16;m_flush<=rd_last;m_last<=received+16==nbytes;end
    if(rd_last)begin active<=0;offset<=offset+32'(rd_bytes);if(received+16==nbytes)finished<=1;end
   end
  end
 end
endmodule
