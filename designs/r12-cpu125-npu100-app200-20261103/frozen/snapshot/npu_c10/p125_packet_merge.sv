// Queues isolate producers; arbitration admits only complete128-packet
// chunks or a known tail. The output Fence follows every producer's last.
module p125_packet_merge #(parameter N=4,localparam OW=$clog2(N))(
 input logic clk,rst_n,input logic[N-1:0]s_valid,output logic[N-1:0]s_ready,
 input logic[N-1:0][255:0]s_data,input logic[N-1:0][31:0]s_addr,
 input logic[N-1:0]s_flush,s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,output logic[31:0]m_addr,
 output logic m_flush,m_fence,output logic[1:0]m_owner
);
 wire[N-1:0]qv;logic[N-1:0]qr;wire[289:0]qd[0:N-1];wire[8:0]occ[0:N-1];
 logic[8:0]tails[0:N-1];logic[N-1:0]finished,available;
 logic active,fence_sent;logic[OW-1:0]owner,prefer,choice;logic found;logic[7:0]selected;logic[OW:0]candidate;
 for(genvar b=0;b<N;b++)begin:queue
  p125_stream_fifo #(.W(290),.DEPTH(256)) fifo(.clk,.rst_n,.s_valid(s_valid[b]),.s_ready(s_ready[b]),
   .s_data({s_last[b],s_flush[b],s_addr[b],s_data[b]}),.m_valid(qv[b]),.m_ready(qr[b]),.m_data(qd[b]),.occupancy(occ[b]));
  always_ff@(posedge clk)begin
   if(!rst_n)tails[b]<=0;
   else case({s_valid[b]&&s_ready[b]&&s_flush[b],qv[b]&&qr[b]&&qd[b][288]})
    2'b10:tails[b]<=tails[b]+1'b1;2'b01:tails[b]<=tails[b]-1'b1;default:;
   endcase
  end
  assign available[b]=occ[b]>=128||tails[b]!=0;
 end
 always_comb begin
  choice=prefer;found=0;candidate=0;
  for(integer j=0;j<N;j++)begin
   candidate=(OW+1)'(prefer)+(OW+1)'(j);
   if(candidate>=N)candidate=candidate-(OW+1)'(N);
   if(!found&&available[candidate[OW-1:0]])begin choice=candidate[OW-1:0];found=1;end
  end
  qr=0;if(active)qr[owner]=m_ready;
 end
 assign m_valid=active?qv[owner]:(&finished&&!fence_sent);
 assign m_data=active?qd[owner][255:0]:0;assign m_addr=active?qd[owner][287:256]:0;
 assign m_flush=active&&qd[owner][288];assign m_fence=!active;assign m_owner=2'(owner);
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;fence_sent<=0;owner<=0;prefer<=0;finished<=0;selected<=0;end
  else begin
   if(!active&&found)begin active<=1;owner<=choice;selected<=0;end
   if(m_valid&&m_ready)begin
    if(active)begin
     if(qd[owner][289])finished[owner]<=1;
     if(selected==127||m_flush)begin active<=0;prefer<=owner==N-1?0:owner+1'b1;selected<=0;end
     else selected<=selected+1'b1;
    end else fence_sent<=1;
   end
  end
 end
endmodule

// Phase-shared selected packet storage.
// Queues isolate producers; arbitration admits only complete128-packet
// chunks or a known tail. The output Fence follows every producer's last.
module p125_phase_packet_merge #(parameter N=4,TAIL_META_BITS=0,TAIL_META_LSB=0,localparam OW=$clog2(N))(
 output logic[3:0]packet_we,packet_re,
 output logic[3:0][9:0]packet_wa,packet_ra,
 output logic[3:0][255:0]packet_wd,input logic[3:0][255:0]packet_rd,
 output logic[3:0][13:0]packet_meta_wd,input logic[3:0][13:0]packet_meta_rd,

 input logic[N-1:0]active_mask,input logic urgent_one,output logic storage_empty,
 input logic clk,rst_n,input logic[N-1:0]s_valid,output logic[N-1:0]s_ready,
 input logic[N-1:0][255:0]s_data,input logic[N-1:0][31:0]s_addr,
 input logic[N-1:0]s_flush,s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,output logic[31:0]m_addr,
 output logic m_flush,m_fence,output logic[1:0]m_owner
);
 wire[N-1:0]empty_flags;assign storage_empty=(&empty_flags)&&!active;
 wire[N-1:0]qv;logic[N-1:0]qr;wire[289:0]qd[0:N-1];wire[10:0]occ[0:N-1];
 logic[N-1:0]finished,available;
 logic bonus_credit,burst_bonus,choice_bonus;
 logic active,fence_sent;logic[OW-1:0]owner,prefer,choice;logic found;logic[7:0]selected;logic[OW:0]candidate;
 for(genvar b=0;b<N;b++)begin:queue
  localparam TW=$clog2((b==1?1024:256)+2);
  logic[TW-1:0]tail_count;
  if(b==0)begin:local_payload
   p125_stream_fifo #(.W(290),.DEPTH(256),.BLOCK_RAM(1)) fifo(.clk,.rst_n,.s_valid(s_valid[b]),.s_ready(s_ready[b]),
    .s_data({s_last[b],s_flush[b],s_addr[b],s_data[b]}),.m_valid(qv[b]),.m_ready(qr[b]),.m_data(qd[b]),.occupancy(occ[b]));
  end else begin:external_payload
   // All four external B pages already contain1024 payload words. Only
   // TILE4 queue1 uses the spare capacity; no extra physical RAM/port.
   p125_stream_fifo_bpage #(.DEPTH(b==1?1024:256),.TAIL_META_BITS(TAIL_META_BITS),.TAIL_META_LSB(TAIL_META_LSB)) fifo(.clk,.rst_n,.s_valid(s_valid[b]),.s_ready(s_ready[b]),
    .s_data({s_last[b],s_flush[b],s_addr[b],s_data[b]}),.m_valid(qv[b]),.m_ready(qr[b]),.m_data(qd[b]),.occupancy(occ[b]),
    .payload_we(packet_we[b-1]),.payload_re(packet_re[b-1]),.payload_wa(packet_wa[b-1]),.payload_ra(packet_ra[b-1]),
    .payload_wd(packet_wd[b-1]),.payload_rd(packet_rd[b-1]),
    .payload_meta_wd(packet_meta_wd[b-1]),.payload_meta_rd(packet_meta_rd[b-1]));
  end
  always_ff@(posedge clk)begin
   if(!rst_n)tail_count<=0;
   else case({s_valid[b]&&s_ready[b]&&s_flush[b],qv[b]&&qr[b]&&qd[b][288]})
    2'b10:tail_count<=tail_count+1'b1;2'b01:tail_count<=tail_count-1'b1;default:;
   endcase
  end
  assign empty_flags[b]=occ[b]==0;
  assign available[b]=occ[b]>=128||tail_count!=0;
 end
 // Every source index below is an elaboration-time constant.
 wire[N-1:0][OW-1:0]choice_by_prefer;
 wire[N-1:0]found_by_prefer;
 for(genvar p=0;p<N;p++)begin:round_robin_tree
  logic[OW-1:0]picked;logic any_available;
  always_comb begin
   picked=OW'(p);any_available=0;
   for(integer j=0;j<N;j++)begin
    if(!any_available&&available[(p+j)%N])begin picked=OW'((p+j)%N);any_available=1;end
   end
  end
  assign choice_by_prefer[p]=picked;
  assign found_by_prefer[p]=any_available;
 end
 always_comb begin
  choice=prefer;found=0;candidate=0;choice_bonus=0;
  choice=choice_by_prefer[prefer];found=found_by_prefer[prefer];
  // Bonus does not advance the normal cursor. The following ordinary
  // grant must complete before another bonus is allowed.
  if(urgent_one&&bonus_credit&&available[1]&&choice!=1)begin
   choice=OW'(1);found=1;choice_bonus=1;
  end
  qr=0;if(active)qr[owner]=m_ready;
 end
 assign m_valid=active?qv[owner]:((&(finished|~active_mask))&&!fence_sent);
 assign m_data=active?qd[owner][255:0]:0;assign m_addr=active?qd[owner][287:256]:0;
 assign m_flush=active&&qd[owner][288];assign m_fence=!active;assign m_owner=2'(owner);
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;fence_sent<=0;owner<=0;prefer<=0;finished<=0;selected<=0;bonus_credit<=1;burst_bonus<=0;end
  else begin
   if(!active&&found)begin active<=1;owner<=choice;selected<=0;burst_bonus<=choice_bonus;end
   if(m_valid&&m_ready)begin
    if(active)begin
     if(qd[owner][289])finished[owner]<=1;
     if(selected==127||m_flush)begin
      active<=0;selected<=0;bonus_credit<=!burst_bonus;
      if(!burst_bonus)prefer<=owner==N-1?0:owner+1'b1;
     end
     else selected<=selected+1'b1;
    end else fence_sent<=1;
   end
  end
 end
endmodule
