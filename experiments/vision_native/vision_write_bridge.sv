// Logical 128bit bursts to the frozen 256bit packet/Fence writer.
// Acknowledgment belongs to the final real DDR B, not the last input W.
module vision_write_bridge(
 input wire clock,reset,
 input wire wr_cmd,output wire wr_cmd_ready,input wire[31:0]wr_addr,input wire[8:0]wr_words,
 input wire wr_valid,output wire wr_ready,input wire[127:0]wr_data,input wire wr_last,
 output wire wr_rsp_valid,wr_rsp_error,input wire wr_rsp_ready,
 output wire p_valid,input wire p_ready,output wire p_fence,p_flush,
 output wire[7:0]p_epoch,output wire[1:0]p_owner,
 output wire[31:0]p_addr,output wire[255:0]p_data,output wire[31:0]p_strb,
 input wire ack_valid,ack_error,input wire[7:0]ack_epoch,output wire ack_ready,
 output reg protocol_error
);
 localparam IDLE=0,DATA=1,FENCE=2,ACK=3,BAD=4;
 reg[2:0]state;reg[31:0]address;reg[8:0]remaining;
 reg[127:0]low;reg low_valid;reg[7:0]epoch;
 wire last_word=remaining==1;
 wire emit=address[4]||last_word;
 assign wr_cmd_ready=!reset&&state==IDLE;
 assign wr_ready=!reset&&state==DATA&&(emit?p_ready:1'b1);
 assign p_valid=!reset&&(state==FENCE||(state==DATA&&emit&&wr_valid));
 assign p_fence=state==FENCE;assign p_flush=state==DATA&&last_word;
 assign p_epoch=epoch;assign p_owner=0;
 assign p_addr=32'h10000000+{address[31:5],5'd0};
 assign p_data=address[4]?{wr_data,low_valid?low:128'd0}:{128'd0,wr_data};
 assign p_strb=address[4]?{16'hffff,low_valid?16'hffff:16'd0}:32'h0000ffff;
 assign wr_rsp_valid=!reset&&(state==BAD||(state==ACK&&ack_valid));
 assign wr_rsp_error=state==BAD||protocol_error||ack_error||ack_epoch!=epoch;
 assign ack_ready=!reset&&state==ACK&&wr_rsp_ready;
 wire[32:0]command_end={1'b0,wr_addr}+(33'(wr_words)<<4);
 wire legal=wr_words!=0&&wr_words<=256&&wr_addr[3:0]==0&&wr_addr[31:28]==0&&
   command_end<=33'h010000000&&32'(wr_addr[11:0])+(32'(wr_words)<<4)<=4096;
 always@(posedge clock)begin
  if(reset)begin state<=IDLE;address<=0;remaining<=0;low<=0;low_valid<=0;epoch<=64;protocol_error<=0;end
  else case(state)
   IDLE:if(wr_cmd)begin
    if(!legal)begin protocol_error<=1;state<=BAD;end
    else begin address<=wr_addr;remaining<=wr_words;low_valid<=0;state<=DATA;end
   end
   DATA:if(wr_valid&&wr_ready)begin
    if(wr_last!=last_word)protocol_error<=1;
    if(!address[4]&&!last_word)begin low<=wr_data;low_valid<=1;end else low_valid<=0;
    address<=address+16;remaining<=remaining-1;
    if(last_word)state<=FENCE;
   end
   FENCE:if(p_ready)state<=ACK;
   ACK:if(ack_valid&&wr_rsp_ready)begin
    if(ack_epoch!=epoch||ack_error)protocol_error<=1;
    epoch<=epoch+1;state<=IDLE;
   end
   BAD:if(wr_rsp_ready)state<=IDLE;
   default:begin state<=BAD;protocol_error<=1;end
  endcase
 end
`ifndef SYNTHESIS
 always@(posedge clock)if(!reset)begin
  if(p_valid&&!p_fence&&(p_addr[4:0]!=0||p_strb==0))$fatal(1,"VISION_PACKET_ALIGNMENT");
  if(wr_cmd&&wr_cmd_ready&&low_valid)$fatal(1,"VISION_PACKET_STALE_LOW");
 end
`endif
endmodule
