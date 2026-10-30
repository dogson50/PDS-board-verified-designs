`timescale 1ns/1ps
module tb_events;
 reg clock=0,reset_n=0,completion=0,error_event=0,ack=0;
 always #10 clock=~clock;
 wire pending,error_seen;
 vision_irq_events dut(.*);
 integer donefile;
 task cycle;begin @(posedge clock);@(negedge clock);end endtask
 initial begin
  cycle();reset_n=1;cycle();if(pending||error_seen)$fatal(1,"pending reset");
  for(integer i=0;i<74;i++)begin
   completion=1;cycle();completion=0;
   repeat(4)cycle();if(!pending)$fatal(1,"lost completion");
   ack=1;cycle();ack=0;cycle();if(pending)$fatal(1,"completion ACK");
  end
  completion=1;ack=1;cycle();completion=0;ack=0;cycle();if(!pending)$fatal(1,"W1C lost concurrent completion");
  ack=1;cycle();ack=0;error_event=1;cycle();if(!pending||!error_seen)$fatal(1,"error not latched");
  ack=1;cycle();ack=0;repeat(10)cycle();if(pending||!error_seen)$fatal(1,"persistent error interrupt storm");
  error_event=0;completion=1;cycle();if(!pending)$fatal(1,"post completion lost");
  repeat(8)cycle();ack=1;cycle();ack=0;
  repeat(32)begin cycle();if(pending)$fatal(1,"held post done retriggered IRQ");end
  completion=0;cycle();completion=1;ack=1;cycle();completion=0;ack=0;
  if(!pending)$fatal(1,"new completion/W1C collision lost");
  ack=1;cycle();ack=0;cycle();if(pending)$fatal(1,"second post ACK");
  reset_n=0;error_event=0;cycle();reset_n=1;cycle();if(pending||error_seen)$fatal(1,"error reset");
  $display("CLOSURE_EVENTS_PASS completions=74 W1C_race=2 sticky_error=1 held_post=1 storm_free=1 reset=1");
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"CLOSURE_EVENTS_PASS");$fclose(donefile);$finish;
 end
 initial begin #100000;$fatal(1,"events timeout");end
endmodule
