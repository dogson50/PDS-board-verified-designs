// Raw EOF precedes the shared stage's EOF by exactly one recovered-clock edge.
// Either CRC vetoes the entire packet before its CDC slot is published.
module gmii_fcs_pair_gate (
 input wire clk,rst_n,raw_good,staged_good,
 output wire packet_good
);
 reg raw_good_d;
 always @(posedge clk or negedge rst_n)
  if(!rst_n)raw_good_d<=0;
  else raw_good_d<=raw_good;
 assign packet_good=raw_good_d&&staged_good;
endmodule
