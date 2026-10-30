// Isolated lifecycle prototype. The routed endpoint does not instantiate this.
// idle_n must include every client/bridge response; idle_ui includes queues,
// native outstanding reads and the final DDR B, not merely the last W beat.
module vision_frame_rearm #(
 parameter integer TIMEOUT_CYCLES=4096,
 parameter integer RESET_CYCLES=4
)(
 input wire nclk,nrst_n,uclk,urst_n,
 input wire request,frame_done,results_acked,irq_pending,error_i,
 input wire idle_n,idle_ui,
 output wire quiesce,output wire data_nrst_n,data_urst_n,
 output reg complete,rejected,fault,
 output reg[31:0]generation
);
 localparam RUN=0,DRAIN=1,WAIT_UI=2,RESET=3,RELEASE=4,FAILED=5;
 reg[2:0]state;
 reg reset_request,n_hold,retired_seen;
 reg[31:0]timer,reset_count;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *) reg req_meta,req_sync;
 (* PAP_ASYNC_REG=1,syn_preserve=1 *) reg ack_meta,ack_sync;
 reg reset_ack;
 assign quiesce=state!=RUN;
 assign data_nrst_n=nrst_n&&!n_hold;
 assign data_urst_n=urst_n&&!reset_ack;
 always@(posedge uclk or negedge urst_n)begin
  if(!urst_n)begin req_meta<=0;req_sync<=0;reset_ack<=0;end
  else begin
   req_meta<=reset_request;req_sync<=req_meta;
   if(!req_sync)reset_ack<=0;
   else if(idle_ui)reset_ack<=1;
  end
 end
 always@(posedge nclk or negedge nrst_n)begin
  if(!nrst_n)begin ack_meta<=0;ack_sync<=0;end
  else begin ack_meta<=reset_ack;ack_sync<=ack_meta;end
 end
 always@(posedge nclk or negedge nrst_n)begin
  if(!nrst_n)begin
   state<=RUN;reset_request<=0;n_hold<=0;retired_seen<=0;timer<=0;reset_count<=0;
   complete<=0;rejected<=0;fault<=0;generation<=0;
  end else begin
   complete<=0;rejected<=0;
   if(!frame_done)retired_seen<=0;
   if(request&&state!=RUN)rejected<=1;
   if(state!=RUN&&state!=FAILED)timer<=timer+1;
   if(error_i&&state!=RUN)begin state<=FAILED;fault<=1;end
   else if(state!=RUN&&state!=FAILED&&timer>=TIMEOUT_CYCLES-1)begin
    state<=FAILED;fault<=1;
   end else case(state)
    RUN:if(request)begin
     if(!frame_done||retired_seen||!results_acked||irq_pending||error_i)rejected<=1;
     else begin state<=DRAIN;retired_seen<=1;timer<=0;end
    end
    DRAIN:if(idle_n)begin reset_request<=1;state<=WAIT_UI;end
    WAIT_UI:if(ack_sync)begin n_hold<=1;state<=RESET;reset_count<=0;end
    RESET:if(ack_sync)begin
     if(reset_count==RESET_CYCLES-1)begin reset_request<=0;state<=RELEASE;end
     else reset_count<=reset_count+1;
    end
    RELEASE:if(!ack_sync)begin
     state<=RUN;n_hold<=0;generation<=generation+1;complete<=1;
    end
    default:begin end
   endcase
  end
 end
`ifndef SYNTHESIS
 always@(posedge nclk)if(nrst_n)begin
  if(complete&&(quiesce||!data_nrst_n||ack_sync))$fatal(1,"REARM_EARLY_COMPLETE");
 end
`endif
endmodule
