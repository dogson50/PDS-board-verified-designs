module vision_irq_cdc(
 input wire source_clk, source_rst_n, destination_clk, destination_rst_n,
 input wire visible, error_event,
 output wire irq
);
 reg error_sticky, irq_source;
 always @(posedge source_clk or negedge source_rst_n) begin
  if (!source_rst_n) begin error_sticky<=0; irq_source<=0; end
  else begin
   if (error_event) error_sticky<=1;
   irq_source<=visible || error_event || error_sticky;
  end
 end
 (* PAP_ASYNC_REG=1, syn_preserve=1 *) reg irq_meta, irq_sync;
 always @(posedge destination_clk or negedge destination_rst_n) begin
  if (!destination_rst_n) begin irq_meta<=0; irq_sync<=0; end
  else begin irq_meta<=irq_source; irq_sync<=irq_meta; end
 end
 assign irq=irq_sync;
endmodule
