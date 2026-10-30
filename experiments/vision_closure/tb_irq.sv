`timescale 1ns/1ps
module tb_irq;
 reg source_clk=0,destination_clk=0,source_rst_n=0,destination_rst_n=0;
 always #10 source_clk=~source_clk;
 always #4 destination_clk=~destination_clk;
 reg visible=0,error_event=0;
 wire irq;
 vision_irq_cdc dut(.*);
 integer assertions=0,events=0,donefile;
 reg held=0;
 always @(negedge destination_clk) if(destination_rst_n) begin
  if(irq!==dut.irq_sync)$fatal(1,"IRQ output is not registered");
  assertions++;
 end
 task reset_all;
  begin
   @(negedge source_clk);source_rst_n=0;destination_rst_n=0;visible=0;error_event=0;
   repeat(4)@(negedge source_clk);
   source_rst_n=1;repeat(3)@(negedge destination_clk);destination_rst_n=1;
   repeat(5)@(negedge source_clk);if(irq)$fatal(1,"IRQ after reset");
  end
 endtask
 task wait_level(input bit value);
  integer count;
  begin
   count=0;
   while(irq!==value)begin @(negedge destination_clk);count++;if(count>12)$fatal(1,"IRQ propagation value=%b",value);end
  end
 endtask
 initial begin
  reset_all();
  for(integer i=0;i<6;i++)begin
   @(negedge source_clk);visible=1;wait_level(1);events++;
   repeat(i+2)@(negedge source_clk);
   if(!irq)$fatal(1,"lost completion before ACK");
   @(negedge source_clk);visible=0;wait_level(0);
  end
  // A pulse sampled once in the source domain remains pending until reset.
  @(negedge source_clk);error_event=1;@(negedge source_clk);error_event=0;
  wait_level(1);repeat(20)@(negedge source_clk);if(!irq)$fatal(1,"lost error event");
  reset_all();
  // A combinational subcycle excursion must not leave the source register.
  @(negedge source_clk);#1 error_event=1;#2 error_event=0;
  repeat(8)@(negedge source_clk);if(irq)$fatal(1,"unsampled glitch escaped");
  if(events!=6||assertions<200)$fatal(1,"IRQ coverage");
  $display("CLOSURE_IRQ_PASS completions=%0d checks=%0d sticky_error=1 glitch_filtered=1 reset=1",events,assertions);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"CLOSURE_IRQ_PASS");$fclose(donefile);$finish;
 end
 initial begin #20000;$fatal(1,"IRQ timeout");end
endmodule
