 // SIM_ONLY: retain tile41 until tile42's real producer reaches the free bank.
 // next_tag42 < read_watermark41+2 leaves the production credit path open.
 wire diagnostic_retire_pause=pixels1.read_tile==41&&!diagnostic_retire_released;
 wire diagnostic_mirror_ready;
 reg diagnostic_retire_released=0,diagnostic_pixel_stalled=0;
 reg[320:0]diagnostic_pixel_held;
 integer diagnostic_retire_ticks=0;
 assign pr[1]=diagnostic_mirror_ready&&!diagnostic_retire_pause;
 always@(posedge clk)begin
  if(!rst_n)begin
   diagnostic_retire_released<=0;diagnostic_pixel_stalled<=0;
   diagnostic_retire_ticks<=0;
  end else begin
   if(diagnostic_pixel_stalled&&(!pv[1]||
      {plast[1],ptag[1],pq[1],pa[1]}!==diagnostic_pixel_held))
    $fatal(1,"retirement consumer: pixel changed under backpressure");
   diagnostic_pixel_stalled<=pv[1]&&!pr[1];
   diagnostic_pixel_held<={plast[1],ptag[1],pq[1],pa[1]};
   if(diagnostic_retire_pause)begin
    diagnostic_retire_ticks<=diagnostic_retire_ticks+1;
    if(pixels1.s_valid&&pixels1.s_ready&&pixels1.s_tag[20:5]==42)begin
     diagnostic_retire_released<=1;
     $display("LOCAL_RETIRE_RELEASE ticks=%0d fill=%0d read=%0d tag=%h",
      diagnostic_retire_ticks,pixels1.fill_tile,pixels1.read_tile,pixels1.s_tag);
    end else if(diagnostic_retire_ticks>=10000)
     $fatal(1,"retirement consumer budget fill=%0d read=%0d ready=%b cv=%b cr=%b tag=%h",
      pixels1.fill_tile,pixels1.read_tile,pixels1.ready_bank,cv[1],cr[1],ctag[1]);
   end
  end
 end
