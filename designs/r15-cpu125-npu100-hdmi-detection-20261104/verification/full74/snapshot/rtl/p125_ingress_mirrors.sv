// Two four-row RGB24 slots per mirror. Synchronous reads reorder the input
// mirror to TILE4 and keep resize RGB in raster order. Expansion to padded
// RGB16 occurs only when emitting DDR data, not in the feature storage.
module p125_rgb_mirror_packets #(
 parameter W=640,H=640,TILED=0,BASE=32'h12400000,EXTERNAL=0,
 localparam PIX=W*4,DEPTH=2*PIX,AW=$clog2(DEPTH),BPP=TILED?16:3,
 localparam BYTES=PIX*BPP,STRIPES=H/4
)(
 output logic[1:0]memory_we,memory_re,
 output logic[1:0][12:0]memory_wa,memory_ra,
 output logic[1:0][23:0]memory_wd,input logic[1:0][23:0]memory_rd,
 output logic memory_idle,
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[23:0]s_rgb,
 input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[255:0]m_data,
 output logic[31:0]m_addr,output logic m_flush,m_last,
 output logic protocol_error,output logic[31:0]accepted_pixels,released_stripes
);
 logic[1:0]ready_bank;logic[15:0]load_stripe,exec_stripe;
 logic[$clog2(PIX):0]load_index,read_index;
 logic rd_valid,rd_last,read_exhausted;logic[23:0]pixel_q;
 logic[255:0]partial;logic[5:0]byte_count;logic[15:0]packet_index;
 assign memory_idle=load_stripe==STRIPES&&exec_stripe==STRIPES&&!m_valid&&!rd_valid;
 wire put=s_valid&&s_ready;
 assign s_ready=rst_n&&load_stripe<STRIPES&&!ready_bank[load_stripe[0]];
 wire pixel_ready=!m_valid||m_ready;
 wire issue=rst_n&&exec_stripe<STRIPES&&ready_bank[exec_stripe[0]]&&
  !read_exhausted&&(TILED?pixel_ready:(!rd_valid||pixel_ready));
 wire pop=TILED?(m_valid&&m_ready):(rd_valid&&pixel_ready);
 wire[31:0]offset=32'(read_index);
 wire[AW-1:0]ra=AW'(exec_stripe[0]*PIX+offset);
 wire[AW-1:0]wa=AW'(load_stripe[0]*PIX+load_index);
 wire[127:0]pixel=TILED?{104'd0,pixel_q}:{104'd0,pixel_q};
 wire[383:0]assembled={128'd0,partial}|(384'(pixel)<<(byte_count*8));
 wire emits=byte_count+BPP>=32;
 generate if(TILED)begin:tiled_pair
  localparam HALF=DEPTH/2,PAW=$clog2(HALF),NSEG=(HALF+1023)/1024,SELW=NSEG>1?$clog2(NSEG):1;
  wire[PAW-1:0]pwa=PAW'(load_stripe[0]*(PIX/2)+(load_index>>1));
  wire[PAW-1:0]pra=PAW'(exec_stripe[0]*(PIX/2)+(offset>>1));
  wire[1:0][23:0]pair_q;

  for(genvar b=0;b<2;b++)begin:external_ports
   assign memory_we[b]=put&&load_index[0]==b;assign memory_re[b]=issue;
   assign memory_wa[b]=13'(pwa);assign memory_ra[b]=13'(pra);assign memory_wd[b]=s_rgb;
  end
  if(EXTERNAL)begin:external_storage
   assign pair_q=memory_rd;
  end else begin:original_storage
  for(genvar b=0;b<2;b++)begin:parity
   logic[SELW-1:0]read_segment;
   wire[NSEG-1:0][23:0]q;
   always_ff@(posedge clk)if(issue)read_segment<=SELW'(pra>>10);
   assign pair_q[b]=q[read_segment];
   for(genvar p=0;p<NSEG;p++)begin:segment
    localparam WORDS=(p+1)*1024>HALF?HALF-p*1024:1024,SAW=$clog2(WORDS);
    (* syn_ramstyle="block_ram" *)logic[23:0]mem[0:WORDS-1];logic[23:0]rq;
    always_ff@(posedge clk)begin
     if(put&&load_index[0]==b&&(pwa>>10)==p)mem[pwa[SAW-1:0]]<=s_rgb;
     if(issue&&(pra>>10)==p)rq<=mem[pra[SAW-1:0]];
    end
    assign q[p]=rq;
   end
  end
  end
  // Each physical bank is1R1W. The two registered parity responses and
  // output metadata hold together whenever downstream deasserts ready.
  assign m_data={104'd0,pair_q[1],104'd0,pair_q[0]};
  always_ff@(posedge clk)begin
   if(!rst_n)begin
    ready_bank<=0;load_stripe<=0;exec_stripe<=0;load_index<=0;read_index<=0;
    read_exhausted<=0;rd_valid<=0;m_valid<=0;protocol_error<=0;accepted_pixels<=0;released_stripes<=0;
    m_addr<=0;m_flush<=0;m_last<=0;
   end else begin
    if(put)begin
     if(s_tag!={epoch,32'(load_stripe*PIX+load_index),16'd0,8'd0}||s_last!=(load_stripe==STRIPES-1&&load_index==PIX-1))protocol_error<=1;
     accepted_pixels<=accepted_pixels+1;
     if(load_index==PIX-1)begin ready_bank[load_stripe[0]]<=1;load_index<=0;load_stripe<=load_stripe+1;end
     else load_index<=load_index+1;
    end
    if(pop&&m_flush)begin
     ready_bank[exec_stripe[0]]<=0;exec_stripe<=exec_stripe+1;read_index<=0;read_exhausted<=0;released_stripes<=released_stripes+1;
    end
    if(!m_valid||m_ready)begin
     m_valid<=issue;
     if(issue)begin
      m_addr<=BASE+32'(exec_stripe)*BYTES+32'(read_index)*16;
      m_flush<=read_index==PIX-2;m_last<=read_index==PIX-2&&exec_stripe==STRIPES-1;
      if(read_index==PIX-2)read_exhausted<=1;else read_index<=read_index+2;
     end
    end
   end
  end
`ifndef SYNTHESIS
  always_ff@(posedge clk)if(rst_n)begin
   if(issue&&(read_index[0]||offset[0]||pra>=HALF))$fatal(1,"arch25 unpaired/out-of-range read");
   if(put&&pwa>=HALF)$fatal(1,"arch25 write out of parity bank");
   if(put&&issue&&pwa==pra)$fatal(1,"arch25 same-address physical read/write");
  end
`endif

 end else begin:raster_legacy
  assign memory_we={1'b0,put};assign memory_re={1'b0,issue};
  assign memory_wa={13'd0,13'(wa)};assign memory_ra={13'd0,13'(ra)};
  assign memory_wd={24'd0,s_rgb};
  if(EXTERNAL)begin:external_storage
   assign pixel_q=memory_rd[0];
  end else begin:original_storage
   (* ram_style="block" *)logic[23:0]mem[0:DEPTH-1];
   always_ff@(posedge clk)begin
    if(put)mem[wa]<=s_rgb;
    if(issue)pixel_q<=mem[ra];
   end
  end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   ready_bank<=0;load_stripe<=0;exec_stripe<=0;load_index<=0;read_index<=0;
   rd_valid<=0;rd_last<=0;read_exhausted<=0;partial<=0;byte_count<=0;packet_index<=0;
   m_valid<=0;protocol_error<=0;accepted_pixels<=0;released_stripes<=0;
  end else begin
   if(put)begin
    if(s_tag!={epoch,32'(load_stripe*PIX+load_index),16'd0,8'd0}||
       s_last!=(load_stripe==STRIPES-1&&load_index==PIX-1))protocol_error<=1;
    accepted_pixels<=accepted_pixels+1;
    if(load_index==PIX-1)begin
     ready_bank[load_stripe[0]]<=1;load_index<=0;load_stripe<=load_stripe+1;
    end else load_index<=load_index+1;
   end
   if(!rd_valid||pixel_ready)begin rd_valid<=issue;if(issue)rd_last<=read_index==PIX-1;end
   if(issue)begin
    if(read_index==PIX-1)read_exhausted<=1;
    else read_index<=read_index+1;
   end
   if(m_valid&&m_ready)m_valid<=0;
   if(pop)begin
    if(emits)begin
     m_valid<=1;m_data<=assembled[255:0];m_addr<=BASE+32'(exec_stripe)*BYTES+32'(packet_index)*32;
     m_flush<=rd_last;m_last<=rd_last&&exec_stripe==STRIPES-1;
     partial<=256'(assembled>>256);byte_count<=6'(byte_count+BPP-32);packet_index<=packet_index+1;
    end else begin partial<=assembled[255:0];byte_count<=byte_count+BPP;end
    if(rd_last)begin
     if(!emits||byte_count+BPP!=32)protocol_error<=1;
     ready_bank[exec_stripe[0]]<=0;exec_stripe<=exec_stripe+1;
     read_index<=0;read_exhausted<=0;packet_index<=0;released_stripes<=released_stripes+1;
    end
   end
  end
 end
 end endgenerate

endmodule

// Mirrors use independent row credits and packet queues. Only complete
// 128-beat groups or a completed stripe tail enter the shared writer, so a
// slow RGB packer cannot strand DDR while another full burst is available.
module p125_ingress_mirrors(
 input logic clk,rst_n,ui_clk,ui_rst_n,input logic[7:0]epoch,
 input logic[1:0]s_valid,output logic[1:0]s_ready,
 input logic[23:0]s_rgb,s_normalized,input logic[63:0]s_tag,input logic s_last,
 output logic m_valid,input logic m_ready,output logic[7:0]m_epoch,output logic m_error,
 output logic nw_req,input logic nw_grant,output logic[31:0]nw_addr,
 output logic[15:0]nw_beats,output logic[255:0]nw_data,output logic[31:0]nw_strb,
 input logic nw_take,nw_done,nw_error,nw_pending_b,
 output logic protocol_error,output logic[31:0]ui_packets,ui_bursts,ui_retired_packets,
 output logic[31:0]ui_overlap,ui_credit_wait
);
 wire[1:0]pv,pr,qv;logic[1:0]qr;wire[255:0]pd[0:1];wire[31:0]pa[0:1];
 wire[1:0]pf,pl,pe;wire[289:0]qd[0:1];wire[8:0]occupancy[0:1];
 logic[8:0]tails[0:1];logic[1:0]finished;
 for(genvar b=0;b<2;b++)begin:mirror
  p125_rgb_mirror_packets #(.TILED(b),.BASE(b==0?32'h12400000:32'h10400000)) packer(
   .clk,.rst_n,.epoch,.s_valid(s_valid[b]),.s_ready(s_ready[b]),
   .s_rgb(b==0?s_rgb:s_normalized),.s_tag,.s_last,
   .m_valid(pv[b]),.m_ready(pr[b]),.m_data(pd[b]),.m_addr(pa[b]),
   .m_flush(pf[b]),.m_last(pl[b]),.protocol_error(pe[b]),.accepted_pixels(),.released_stripes());
  p125_stream_fifo #(.W(290),.DEPTH(256)) queue(
   .clk,.rst_n,.s_valid(pv[b]),.s_ready(pr[b]),.s_data({pl[b],pf[b],pa[b],pd[b]}),
   .m_valid(qv[b]),.m_ready(qr[b]),.m_data(qd[b]),.occupancy(occupancy[b]));
  always_ff@(posedge clk)begin
   if(!rst_n)tails[b]<=0;
   else case({pv[b]&&pr[b]&&pf[b],qv[b]&&qr[b]&&qd[b][288]})
    2'b10:tails[b]<=tails[b]+1;
    2'b01:tails[b]<=tails[b]-1;
    default:;
   endcase
  end
 end
 logic active,owner,prefer,fence_sent;logic[7:0]selected;
 wire[1:0]available={(occupancy[1]>=128||tails[1]!=0),(occupancy[0]>=128||tails[0]!=0)};
 wire dv=active?qv[owner]:(&finished&&!fence_sent);
 wire dr;wire df=!active;wire dflush=active&&qd[owner][288];
 wire[31:0]da=active?qd[owner][287:256]:0;wire[255:0]dd=active?qd[owner][255:0]:0;
 always_comb begin qr=0;if(active)qr[owner]=dr;end
 wire writer_error,writer_merror;
 p125_mirror_writeback writer(.clk,.rst_n,.ui_clk,.ui_rst_n,
  .s_valid(dv),.s_ready(dr),.s_fence(df),.s_flush(dflush),.s_epoch(epoch),.s_owner({1'b0,owner}),
  .s_addr(da),.s_data(dd),.s_strb(32'hffffffff),
  .m_valid,.m_ready,.m_epoch,.m_error(writer_merror),
  .nw_req,.nw_grant,.nw_addr,.nw_beats,.nw_data,.nw_strb,.nw_take,.nw_done,.nw_error,.nw_pending_b,
  .protocol_error(writer_error),.ui_packets,.ui_bursts,.ui_retired_packets,
  .ui_fences(),.ui_fill_drain_overlap(ui_overlap),.ui_credit_wait);
 assign protocol_error=(|pe)||writer_error;
 assign m_error=writer_merror||(|pe);
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;owner<=0;prefer<=0;selected<=0;finished<=0;fence_sent<=0;end
  else begin
   if(!active&&available!=0)begin active<=1;owner<=available[prefer]?prefer:!prefer;selected<=0;end
   if(dv&&dr)begin
    if(active)begin
     if(qd[owner][289])finished[owner]<=1;
     if(selected==127||dflush)begin active<=0;prefer<=!owner;selected<=0;end
     else selected<=selected+1;
    end else fence_sent<=1;
   end
  end
 end
endmodule
