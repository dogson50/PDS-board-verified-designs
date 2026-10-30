module c10_compute_compare(
 input wire clock,reset,
 input wire [1:0]cv,iv,oready,
 input wire [15:0]tag,k,
 input wire [1:0]mode,
 input wire [6:0]m,n,
 input wire [511:0]a0,b0,a1,b1,
 output wire [1:0]cr,ir,ov,idle,
 output wire [1023:0]data0,data1,
 output wire [31:0]mask0,mask1,
 output wire [15:0]tag0,tag1,
 output wire [4:0]index0,index1,
 output wire [1:0]mode0,mode1,
 output wire [63:0]total0,total1
);
`define PORTS(I) .clock(clock),.reset(reset),.io_cmdValid(cv[I]),.io_cmdReady(cr[I]), \
 .io_cmdLegal(),.io_cmdTag(tag),.io_cmdMode(mode),.io_cmdM(m),.io_cmdN(n),.io_cmdK(k), \
 .io_cmdAccumulate(1'b0),.io_cmdDefer(1'b0),.io_inValid(iv[I]),.io_inReady(ir[I]), \
 .io_a(a``I),.io_b(b``I),.io_outValid(ov[I]),.io_outReady(oready[I]), \
 .io_outData(data``I),.io_outMask(mask``I),.io_outTag(tag``I), \
 .io_outIndex(index``I),.io_outMode(mode``I),.io_totalProducts(total``I), \
 .io_products(),.io_overlapCycles(),.io_captureWait(),.io_idle(idle[I])
 P125AdaptiveComputeRef reference_design(`PORTS(0));
 c10_k_replay_compute candidate(`PORTS(1));
`undef PORTS
endmodule
