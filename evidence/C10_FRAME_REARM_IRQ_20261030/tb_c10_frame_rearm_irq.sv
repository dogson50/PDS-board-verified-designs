`timescale 1ns/1ps
module tb_c10_frame_rearm_irq;
 reg ui_clk=0,npu_clk=0,sys_rst_n=0;
 always #4 ui_clk=~ui_clk;
 always #10 npu_clk=~npu_clk;
 reg request=0,consumed=0,dma_idle=0,event_i=0;
 reg[7:0]claim=0;
 reg eoi=0;
 wire block_new,quiesce,ui_rst_n,npu_rst_n,done,error,irq;
 wire[7:0]pending,active;
 wire[31:0]generation;
 reg sticky_npu_irq=0;
 reg irq_meta=0,irq_sync=0;
 integer completions=0,claims=0,rearms=0,fall_edges=0;
 reg previous_ui_reset=0;

 // Match the endpoint's sticky visible condition and its actual two-FF UI
 // IRQ synchronizer. Computation and CPU instructions are not modeled here.
 always@(posedge npu_clk)begin
  if(!npu_rst_n)sticky_npu_irq<=0;
  else if(event_i)sticky_npu_irq<=1;
 end
 always@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)begin irq_meta<=0;irq_sync<=0;end
  else begin irq_meta<=sticky_npu_irq;irq_sync<=irq_meta;end
 end
 soc_irq_controller #(.IRQ_COUNT(8),.PRIORITY_WIDTH(3)) irq_controller(
  .clk_i(ui_clk),.rst_i(!sys_rst_n),.irq_i({4'd0,irq_sync,3'd0}),.irq_o(irq),
  .irq_clear_i(claim),.pending_o(pending),.priority_i(24'd0),.irq_eoi_i(eoi),
  .active_o(active),.active_id_o(),.active_priority_o());
 c10_frame_rearm #(.TIMEOUT_UI(128)) coordinator(
  .ui_clk,.npu_clk,.sys_rst_n,.request_i(request),.results_consumed_i(consumed),
  .dma_idle_i(dma_idle),.mmio_idle_i(1'b1),
  .irq_cleared_i(!pending[3]&&!active[3]),.npu_quiescent_i(1'b1),
  .block_new_o(block_new),.quiesce_npu_o(quiesce),
  .endpoint_ui_rst_n(ui_rst_n),.endpoint_npu_rst_n(npu_rst_n),
  .done_o(done),.error_o(error),.generation_o(generation));
 always@(posedge ui_clk)if(sys_rst_n)begin
  if(claim[3])claims++;
  if(done)begin
   if(pending[3]||active[3]||irq_sync||!ui_rst_n||!npu_rst_n)
    $fatal(1,"stale IRQ after rearm");
   rearms++;
  end
  if(previous_ui_reset&&!ui_rst_n)begin
   if(!dma_idle||pending[3]||active[3]||!consumed)
    $fatal(1,"endpoint reset before DMA/result/IRQ drain");
   fall_edges++;
  end
  previous_ui_reset=ui_rst_n;
 end
 task automatic clocks(input integer n);
  repeat(n)@(negedge ui_clk);
 endtask
 task automatic complete_frame;
  @(negedge npu_clk);event_i=1;
  @(negedge npu_clk);event_i=0;
  wait(pending[3]);clocks(2);
  if(!irq||active[3])$fatal(1,"new generation lost IRQ");
  completions++;
 endtask
 task automatic claim_frame;
  claim=8'h08;clocks(1);claim=0;clocks(3);
  if(pending[3]||irq||!active[3]||!irq_sync)
   $fatal(1,"held level was not correctly claimed");
 endtask
 task automatic finish_isr;
  eoi=1;clocks(1);eoi=0;clocks(3);
  if(active[3]||pending[3]||irq)$fatal(1,"claim/EOI re-pended sticky level");
 endtask
 initial begin
  clocks(4);sys_rst_n=1;clocks(12);
  for(integer frame=0;frame<3;frame++)begin
   dma_idle=0;consumed=0;
   complete_frame();claim_frame();consumed=1;
   request=1;clocks(1);request=0;clocks(10);
   if(!block_new||!ui_rst_n||!npu_rst_n||done)
    $fatal(1,"active ISR or DMA was discarded");
   dma_idle=1;clocks(10);
   if(!ui_rst_n||done)$fatal(1,"missing EOI did not block endpoint reset");
   finish_isr();
   wait(done);clocks(12);
   if(generation!=frame+1||irq_controller.level_hold_q[3]||sticky_npu_irq)
    $fatal(1,"new generation IRQ was not re-armed");
  end
  if(rearms!=3||completions!=3||claims!=3||fall_edges!=3||error)
   $fatal(1,"incomplete rearm/IRQ coverage");
  begin integer fd;fd=$fopen("qualification.done","w");$fdisplay(fd,"C10_REARM_REAL_IRQ_PASS");$fclose(fd);end
  $display("C10_REARM_REAL_IRQ_PASS generations=3 pending_claim_eoi=3 sticky_level_rearmed=3 early_reset=0 production_endpoint_changed=0 CPU_TEST=0");
  $finish;
 end
 initial begin #20000;$fatal(1,"rearm real IRQ timeout");end
endmodule
