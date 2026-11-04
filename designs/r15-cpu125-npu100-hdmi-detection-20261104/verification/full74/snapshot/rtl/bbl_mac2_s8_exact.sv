`timescale 1ns/1ps
// Preserve the parent product/sum edges. The correction is the signed number
// of signed24 wraps. Reachable K<=2304 bounds it to[-2,2]. Only sign history is needed to detect each wrap.
module bbl_mac2_s8_exact #(parameter SNAPSHOT_COMMITTED=0,RESET_PAYLOAD_HOLD=1,RESET_APM_HOLD=1)(
 input wire clk,rst_n,feed,first,
 input wire signed[7:0]a0,b0,a1,b1,
 output wire signed[31:0]s0,s1,
 output wire[31:0]canonical0,canonical1
);
 wire signed[23:0]lo0,lo1;
 bbl_mac2_s8_apm #(.RESET_PAYLOAD_HOLD(RESET_APM_HOLD)) u_low(.clk(clk),.rst_n(rst_n),.feed(feed),.first(first),
  .a0(a0),.b0(b0),.a1(a1),.b1(b1),.s0(lo0),.s1(lo1));
 reg product_valid,product_first,committed_valid,committed_first;
 reg[1:0]product_sign,committed_sign,previous_sign;
 reg[2:0]correction0,correction1;
 wire[1:0]sign_now={lo1[23],lo0[23]};
 wire[1:0]positive_overflow=~previous_sign & ~committed_sign & sign_now;
 wire[1:0]negative_overflow=previous_sign & committed_sign & ~sign_now;
 wire[1:0]wrap_event=~(previous_sign^committed_sign)&(previous_sign^sign_now);
 wire[2:0]step0={correction0[2]^(wrap_event[0]&&(correction0[0]^previous_sign[0])&&(correction0[1]^previous_sign[0])),correction0[1]^(wrap_event[0]&&(correction0[0]^previous_sign[0])),correction0[0]^wrap_event[0]};
 wire[2:0]next0=committed_valid?(committed_first?3'd0:step0):correction0;
 wire[2:0]step1={correction1[2]^(wrap_event[1]&&(correction1[0]^previous_sign[1])&&(correction1[1]^previous_sign[1])),correction1[1]^(wrap_event[1]&&(correction1[0]^previous_sign[1])),correction1[0]^wrap_event[1]};
 wire[2:0]next1=committed_valid?(committed_first?3'd0:step1):correction1;
 wire[7:0]exact_next0={{5{next0[2]}},next0},exact_next1={{5{next1[2]}},next1};
 wire[7:0]high0=exact_next0-lo0[23],high1=exact_next1-lo1[23];
 assign s0={high0,lo0};assign s1={high1,lo1};
 // Sign redundancy is expanded before the exact32 architectural output. No numeric truncation.
 // Only the explicitly selected drained snapshot port reads committed state.
 // Default canonical and live exact32 s0/s1 semantics remain unchanged.
 assign canonical0=SNAPSHOT_COMMITTED?{{5{correction0[2]}},correction0,lo0}:{exact_next0,lo0};
 assign canonical1=SNAPSHOT_COMMITTED?{{5{correction1[2]}},correction1,lo1}:{exact_next1,lo1};
 always@(posedge clk)begin
  if(!rst_n)begin product_valid<=0;committed_valid<=0;end
  else begin product_valid<=feed;committed_valid<=product_valid;end
  // Valid state aborts the old transaction; the next first product initializes data.
  if(rst_n || !RESET_PAYLOAD_HOLD)begin
   if(feed || !RESET_PAYLOAD_HOLD)begin
    product_first<=first;product_sign<={a1[7]^b1[7],a0[7]^b0[7]};
   end
   if(product_valid || !RESET_PAYLOAD_HOLD)begin
    committed_first<=product_first;committed_sign<=product_sign;
    previous_sign<=sign_now;
   end
   if(committed_valid)begin correction0<=next0;correction1<=next1;end
  end
 end
`ifndef SYNTHESIS
 reg[7:0]wrap_ref0,wrap_ref1;reg wrap_ref_valid;
 wire[7:0]wrap_ref_next0=committed_first?8'd0:wrap_ref0+positive_overflow[0]-negative_overflow[0];
 wire[7:0]wrap_ref_next1=committed_first?8'd0:wrap_ref1+positive_overflow[1]-negative_overflow[1];
 always@(posedge clk)begin
  if(!rst_n)wrap_ref_valid<=0;
  else if(committed_valid)begin
   if(committed_first||wrap_ref_valid)begin
    if(exact_next0!==wrap_ref_next0||exact_next1!==wrap_ref_next1)
     $fatal(1,"Lossless wrap encoding exceeded its proven full74 bound");
   end else $fatal(1,"Accumulator continuation before first product");
   wrap_ref0<=wrap_ref_next0;wrap_ref1<=wrap_ref_next1;wrap_ref_valid<=1;
  end
 end
`endif
endmodule
