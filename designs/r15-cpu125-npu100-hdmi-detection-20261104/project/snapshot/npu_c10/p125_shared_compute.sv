module p125_shared_compute(
 input logic clk,rst_n,
 input logic[1:0]sa_cmdValid,
 output logic[1:0]sa_cmdReady,
 output logic[1:0]sa_cmdLegal,
 input logic[1:0][15:0]sa_cmdTag,
 input logic[1:0][1:0]sa_cmdMode,
 input logic[1:0][6:0]sa_cmdM,
 input logic[1:0][6:0]sa_cmdN,
 input logic[1:0][15:0]sa_cmdK,
 input logic[1:0]sa_cmdAccumulate,
 input logic[1:0]sa_cmdDefer,
 input logic[1:0]sa_inValid,
 output logic[1:0]sa_inReady,
 input logic[1:0][511:0]sa_a,
 input logic[1:0][511:0]sa_b,
 output logic[1:0]sa_outValid,
 input logic[1:0]sa_outReady,
 output logic[1:0][1023:0]sa_outData,
 output logic[1:0][31:0]sa_outMask,
 output logic[1:0][15:0]sa_outTag,
 output logic[1:0][4:0]sa_outIndex,
 output logic[1:0][1:0]sa_outMode,
 output logic protocol_error,output logic[63:0]useful_products,overlap_cycles,capture_wait,
 output logic[10:0]products,output logic idle,
 output logic[63:0]op0_feed,op1_feed,op0_feed_op1_retire,op1_feed_op0_retire
);
 logic pending,selected,prefer,feed_owner;
 wire cr,cl,ir,ov,orr;wire[1023:0]od;wire[31:0]om;wire[15:0]ot;wire[4:0]oi;wire[1:0]mode;
 wire command=pending&&sa_cmdValid[selected];
 for(genvar f=0;f<2;f++)begin:ownership
  assign sa_cmdReady[f]=pending&&selected==f&&cr;
  assign sa_cmdLegal[f]=pending&&selected==f&&cl;
  assign sa_inReady[f]=feed_owner==f&&ir;
  assign sa_outValid[f]=ov&&ot[15]==f;
  assign sa_outData[f]=od;assign sa_outMask[f]=om;
  assign sa_outTag[f]={1'b0,ot[14:0]};assign sa_outIndex[f]=oi;assign sa_outMode[f]=mode;
 end
 assign orr=sa_outReady[ot[15]];
 P125AdaptiveCompute compute(.clock(clk),.reset(!rst_n),
  .io_cmdValid(command),.io_cmdReady(cr),.io_cmdLegal(cl),
  .io_cmdTag({selected,sa_cmdTag[selected][14:0]}),.io_cmdMode(sa_cmdMode[selected]),
  .io_cmdM(sa_cmdM[selected]),.io_cmdN(sa_cmdN[selected]),.io_cmdK(sa_cmdK[selected]),
  .io_cmdAccumulate(sa_cmdAccumulate[selected]),.io_cmdDefer(sa_cmdDefer[selected]),
  .io_inValid(sa_inValid[feed_owner]),.io_inReady(ir),.io_a(sa_a[feed_owner]),.io_b(sa_b[feed_owner]),
  .io_outValid(ov),.io_outReady(orr),.io_outData(od),.io_outMask(om),.io_outTag(ot),.io_outIndex(oi),.io_outMode(mode),
  .io_products(products),.io_totalProducts(useful_products),.io_overlapCycles(overlap_cycles),.io_captureWait(capture_wait),.io_idle(idle));
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pending<=0;selected<=0;prefer<=0;feed_owner<=0;protocol_error<=0;
   op0_feed<=0;op1_feed<=0;op0_feed_op1_retire<=0;op1_feed_op0_retire<=0;
  end else begin
   if(!pending&&sa_cmdValid!=0)begin pending<=1;selected<=sa_cmdValid[prefer]?prefer:!prefer;end
   if(command&&cr)begin
    if(sa_cmdTag[selected][15])protocol_error<=1;
    pending<=0;feed_owner<=selected;prefer<=!selected;
   end
   if(command&&!cl)protocol_error<=1;
   if(sa_inValid[feed_owner]&&ir)begin
    if(feed_owner)begin
     op1_feed<=op1_feed+1;
     if(ov&&orr&&!ot[15])op1_feed_op0_retire<=op1_feed_op0_retire+1;
    end else begin
     op0_feed<=op0_feed+1;
     if(ov&&orr&&ot[15])op0_feed_op1_retire<=op0_feed_op1_retire+1;
    end
   end
  end
 end
endmodule
