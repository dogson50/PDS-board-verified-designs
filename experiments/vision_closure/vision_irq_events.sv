module vision_irq_events(
 input wire clock,reset_n,completion,error_event,ack,
 output reg pending,output reg error_seen
);
 reg completion_seen;
 always @(posedge clock or negedge reset_n) begin
  if(!reset_n)begin pending<=0;error_seen<=0;completion_seen<=0;end
  else begin
   completion_seen<=completion;
   if(error_event)error_seen<=1;
   // Both pulsed kernel done and held post done represent one event per rise.
   // A new event wins W1C; ACK must clear an already observed held level.
   pending<=(pending&&!ack)||(completion&&!completion_seen)||(error_event&&!error_seen);
  end
 end
endmodule
