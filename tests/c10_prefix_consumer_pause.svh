 // SIM_ONLY consumer latency: hold only output1 before its first packet.
 // Both sides of valid/ready are gated; all other clients remain connected.
 reg diagnostic_pause=1,diagnostic_released=0,diagnostic_stalled=0;
 reg[289:0]diagnostic_held;
 integer diagnostic_ticks=0,diagnostic_packets=0;
 wire[3:0]diagnostic_allow={~diagnostic_pause,3'b111};
 assign pooled_s_valid=mv&diagnostic_allow;
 assign mr=pooled_s_ready&diagnostic_allow;
 always@(posedge clk)begin
  if(!rst_n)begin
   diagnostic_pause<=1;diagnostic_released<=0;diagnostic_stalled<=0;
   diagnostic_ticks<=0;diagnostic_packets<=0;
  end else begin
   if(diagnostic_stalled&&(!mv[3]||
      {mlast[3],mflush[3],maddr[3],mdata[3]}!==diagnostic_held))
    $fatal(1,"local consumer: production packet changed under backpressure");
   diagnostic_stalled<=mv[3]&&!mr[3];
   diagnostic_held<={mlast[3],mflush[3],maddr[3],mdata[3]};
   if((mv[3]&&mr[3])!==(pooled_s_valid[3]&&pooled_s_ready[3]))
    $fatal(1,"local consumer: asymmetric transfer");
   if(mv[3]&&mr[3])diagnostic_packets<=diagnostic_packets+1;
   if(diagnostic_pause&&(mv[3]||diagnostic_ticks!=0))begin
    diagnostic_ticks<=diagnostic_ticks+1;
    if(output1.fill_stripe==2&&pixels1.s_valid&&pixels1.s_tag[20:5]==41)begin
     diagnostic_pause<=0;diagnostic_released<=1;
     $display("LOCAL_CONSUMER_RELEASE ticks=%0d fill=%0d retire_fill=%0d tag=%h",
      diagnostic_ticks,output1.fill_stripe,pixels1.fill_tile,pixels1.s_tag);
    end else if(diagnostic_ticks>=500000)
     $fatal(1,"local consumer budget fill=%0d ready=%b retire_fill=%0d sv=%b sr=%b tag=%h",
      output1.fill_stripe,output1.ready_bank,pixels1.fill_tile,pixels1.s_valid,pixels1.s_ready,pixels1.s_tag);
   end
  end
 end
