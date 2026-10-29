`timescale 1ns/1ps
module tb_c10_frame_rearm;
 reg ui_clk=0,npu_clk=0,sys_rst_n=0;
 always #4 ui_clk=~ui_clk;
 always #10 npu_clk=~npu_clk;
 reg request=0,consumed=0,dma_idle=0,mmio_idle=0,irq_clear=0,quiet=0;
 wire block_new,quiesce,ui_rst_n,npu_rst_n,done,error;
 wire[31:0]generation;
 integer checks=0,completions=0,npu_reset_edges=0,ui_resets=0;
 reg prev_ui=0,allow_reset=0,was_done=0;
 c10_frame_rearm #(.TIMEOUT_UI(96)) dut(
  .ui_clk,.npu_clk,.sys_rst_n,.request_i(request),.results_consumed_i(consumed),
  .dma_idle_i(dma_idle),.mmio_idle_i(mmio_idle),.irq_cleared_i(irq_clear),
  .npu_quiescent_i(quiet),.block_new_o(block_new),.quiesce_npu_o(quiesce),
  .endpoint_ui_rst_n(ui_rst_n),.endpoint_npu_rst_n(npu_rst_n),
  .done_o(done),.error_o(error),.generation_o(generation));
 always@(posedge ui_clk)begin
  if(sys_rst_n)begin
   checks++;
   if(!ui_rst_n&&!allow_reset)$fatal(1,"reset before Fence/MMIO/result/IRQ drain");
   if(prev_ui&&!ui_rst_n)ui_resets++;
   if(done)begin
    if(was_done||!ui_rst_n||!npu_rst_n||block_new||error)$fatal(1,"invalid rearm completion");
    completions++;
   end
   was_done=done;prev_ui=ui_rst_n;
  end else begin prev_ui=0;was_done=0;end
 end
 always@(posedge npu_clk)if(sys_rst_n&&!npu_rst_n)npu_reset_edges++;
 task automatic clocks(input integer n);
  repeat(n)@(negedge ui_clk);
 endtask
 task automatic pulse;
  request=1;clocks(1);request=0;
 endtask
 task automatic reboot;
  begin
   sys_rst_n=0;request=0;consumed=0;dma_idle=0;mmio_idle=0;irq_clear=0;quiet=0;allow_reset=0;
   clocks(4);sys_rst_n=1;clocks(12);
  end
 endtask
 initial begin
  reboot();
  // Each independent drain condition is required, even with all others true.
  for(integer frame=0;frame<3;frame++)begin
   consumed=1;dma_idle=0;mmio_idle=0;irq_clear=0;quiet=0;
   pulse();clocks(8);
   if(!block_new||!quiesce||!ui_rst_n)$fatal(1,"quiesce admission failure");
   quiet=1;clocks(8);
   dma_idle=1;clocks(8); // AW/W/B and AR/R now completely drained.
   if(!ui_rst_n)$fatal(1,"forgot outstanding MMIO");
   mmio_idle=1;clocks(8);
   if(!ui_rst_n)$fatal(1,"forgot IRQ clear");
   allow_reset=1;irq_clear=1;
   wait(done);clocks(2);
   if(generation!=frame+1)$fatal(1,"frame generation mismatch");
   quiet=0;clocks(12);allow_reset=0;
  end
  if(completions!=3||ui_resets!=3||npu_reset_edges<15)$fatal(1,"reset handshake coverage");
  // No fabricated reset or completion when an outstanding DMA never responds.
  reboot();consumed=1;mmio_idle=1;irq_clear=1;quiet=1;pulse();clocks(120);
  if(!error||done||generation!=0||!ui_rst_n||!npu_rst_n||!block_new)
   $fatal(1,"DMA timeout recovery safety");
  // Unconsumed result ownership cannot be silently discarded.
  reboot();pulse();clocks(8);
  if(!error||generation!=0||!ui_rst_n)$fatal(1,"unconsumed frame accepted");
  // A stopped NPU clock cannot be acknowledged merely by a UI timeout.
  reboot();consumed=1;dma_idle=1;mmio_idle=1;irq_clear=1;pulse();clocks(120);
  if(!error||generation!=0||!ui_rst_n)$fatal(1,"quiescence timeout bypassed");
  begin integer f;
   f=$fopen("qualification.done","w");$fwrite(f,"C10_REARM_PASS");$fclose(f);
  end
  $display("C10_REARM_PASS frames=3 checks=%0d missing_dma_mmio_irq_npu_blocked=1 unconsumed_rejected=1",checks);
  $finish;
 end
 initial begin #100000;$fatal(1,"rearm watchdog");end
endmodule
