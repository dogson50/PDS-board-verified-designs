`timescale 1ns/1ps
module tb_async_ddr #(parameter BACKGROUND_LOAD=0);
 reg uclk=0,wclk=0,nclk=0,pclk=0,rst_n=0;
 always #4 uclk=~uclk;
 always #4 wclk=~wclk;
 always #10 nclk=~nclk;
 always #6.734 pclk=~pclk;
 reg wvalid=0,wfirst=0,wlast=0;reg [31:0] wdata=0,network=0;
 reg frame_start=0,frame_bad=0,bad_b=0,pending=0;
 wire admitted,slot,available,abort_request,abort_ack,done,error,overflow;
 wire [7:0] bank,latest_bank,completed_bank,display_bank;
 wire latest_valid,display_take,display_owned,lease_valid,owner_fault;
 wire [31:0] latest_sequence,latest_stamp,base,id,stamp,source_network,time_gray,commits,reclaimed;
 wire raw_valid,raw_first,raw_last,read_ready,read_request,seq_valid;
 wire [31:0] read_data,read_sequence;
 wire raw_de,raw_hs,raw_vs;wire [7:0] r,g,b;wire [10:0] x,y;
 reg commit_toggle=0,start=0,release_frame=0,reader_on=0;
 reg cfg_wr=0;reg [11:0]cfg_addr=0;reg [31:0]cfg_data=0;
 wire [31:0]osd_status,osd_id,osd_age,osd_generation;wire osd_error,de,hs,vs;
 wire [23:0] rgb;
 integer pattern_by_sequence[0:31];
 integer accepted=0,failed=0,aborts=0,display_frames=0,display_updates=0;
 integer scan_pixels=0,scan_pattern=0,previous_sequence=0,reader_pairs=0;
 integer ncycle=0,green_pixels=0,commits_during_pin=0,fd;
 reg scan_check=0;reg [31:0] held_id=0,held_stamp=0,held_network=0;
 reg [23:0] expected_rgb;reg expected_de,expected_hs,expected_vs;
 wire [5:0] tr_cmd,tr_cmd_ready,tr_wide,tr_quad,tr_valid,tr_take,tr_last,tr_error;
 wire [5:0][31:0]tr_addr,tr_keep;wire [5:0][15:0]tr_bytes;wire [5:0][2:0]tr_blocks;
 wire [5:0][255:0]tr_data;
 wire nr_req,nr_grant,nr_valid,nr_done,nr_error,read_idle_n,read_idle_ui;
 wire [31:0]nr_addr;wire [15:0]nr_beats;wire [255:0]nr_data;
 wire pair_valid,pair_last,reader_done,reader_error;
 wire [47:0]pair_data;wire [31:0]source_bytes,source_pairs;
 reg load_req=0;wire load_grant,load_done,load_error,load_take;
 integer load_state=0,load_next=0,load_bytes=0;
 always @(posedge uclk)if(rst_n&&BACKGROUND_LOAD)begin
  case(load_state)
   0:if(memory.cycles>=load_next)begin load_req<=1;load_state<=1;end
   1:if(load_grant)begin load_req<=0;load_state<=2;end
   2:if(load_done)begin
    if(load_error)$fatal(1,"native background write error");
    load_bytes=load_bytes+512;load_next=memory.cycles+250;load_state<=0;
   end
  endcase
 end
 // Backpressure deliberately keeps a source pinned across later W0 commits.
 wire pair_ready=ncycle%8==0;
 function automatic [31:0] pixel(input integer f,input integer p);
  pixel={8'd0,8'(f*17+p/1280),8'(p%1280),8'(f+p%251)};
 endfunction
 function automatic [23:0] packed_rgb(input [31:0] p);
  packed_rgb={p[7:0],p[15:8],p[23:16]};
 endfunction
 vision_async_banks banks(.uclk,.urst_n(rst_n),.wclk,.wrst_n(rst_n),.nclk,.nrst_n(rst_n),
  .write_accept(frame_start&&slot),.write_pending(pending),.write_network_id(network),.write_available(available),.write_bank(bank),
  .frame_done(done),.frame_error(error),.frame_bank(completed_bank),.abort_done_toggle(abort_ack),
  .display_take,.latest_valid,.latest_bank,.latest_sequence,.latest_stamp,
  .start,.release_frame,.frame_valid(lease_valid),.frame_base(base),.frame_id(id),
  .frame_stamp(stamp),.frame_network_id(source_network),.fault(owner_fault),.time_gray,
  .commits,.reclaimed,.display_owned,.display_bank);
 pc_w0_admission #(.PREPARSER_FENCE(1),.ENABLE_PAUSE(1)) admission(
  .clk(wclk),.rst_n,.frame_start,.frame_bad,.fifo_overflow(overflow),
  .pixel_valid(wvalid),.pixel_last(wlast),.commit_toggle,.abort_done_toggle(abort_ack),
  .packet0_pending(1'b0),.pause_i(!available),.quiet_o(),.can_start_frame(slot),
  .frame_enable(admitted),.abort_toggle(abort_request),.write_ring(),.debug_word());
 video_dma_fixture memory(.clk(uclk),.rst_n,.pclk(wclk),
  .w0valid(wvalid&&admitted),.w0first(wfirst&&admitted),.w0last(wlast&&admitted),.w0data(wdata),.w0bank(bank),
  .w0done(done),.w0error(error),.w0overflow(overflow),.w0completed_bank(completed_bank),
  .abort_request,.abort_ack,.owned_valid(latest_valid),.owned_bank(latest_bank),
  .owned_sequence(latest_sequence),.owned_take(display_take),
  .pixclk(pclk),.read_request,.read_ready,.read_valid(raw_valid),.read_first(raw_first),.read_last(raw_last),
  .read_data,.read_sequence,.read_sequence_valid(seq_valid),
  .inject_read_error(1'b0),.inject_write_error(bad_b),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),
  .nw_req_o(load_req),.nw_grant_i(load_grant),.nw_done_i(load_done),.nw_error_i(load_error),.nw_take_i(load_take),
  .nw_addr_o(32'h10000000),.nw_beats_o(16'd16),.nw_data_o({8{32'h01234567}}),.nw_strb_o(32'hffffffff),
  .nr_req_o(nr_req),.nr_grant_i(nr_grant),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),
  .nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
 hdmi_readout hdmi(.pix_clk(pclk),.rst_n,.s_tready(read_ready),.s_tvalid(raw_valid),
  .s_tdata(read_data),.s_tuser(raw_first),.s_tlast(raw_last),.r0_en(read_request),
  .vs_out(raw_vs),.hs_out(raw_hs),.de_out(raw_de),.r_out(r),.g_out(g),.b_out(b),.x_out(x),.y_out(y));
 vision_detection_osd #(.ASYNC_VIDEO(1),.MAX_AGE_MS(120)) osd(.nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n),
  .video_sequence_valid(seq_valid),.video_sequence(read_sequence),.time_gray,
  .cfg_wr,.cfg_addr,.cfg_data,.cfg_rd_addr(12'h700),.cfg_rd_data(osd_status),
  .frame_boundary(read_request),.pixel_x(x),.pixel_y(y),.de_i(raw_de),.hs_i(raw_hs),.vs_i(raw_vs),.rgb_i({r,g,b}),
  .de_o(de),.hs_o(hs),.vs_o(vs),.rgb_o(rgb),.displayed_frame_id(osd_id),.display_age(osd_age),
  .display_generation(osd_generation),.protocol_error(osd_error));
 p125_unified_tagged_read_engine #(.CAMERA_VIDEO(1)) reads(.clk(nclk),.rst_n(rst_n&&reader_on),
  .ui_clk(uclk),.ui_rst_n(rst_n&&reader_on),.s_cmd(tr_cmd),.s_cmd_ready(tr_cmd_ready),
  .s_addr(tr_addr),.s_bytes(tr_bytes),.s_blocks(tr_blocks),.s_wide(tr_wide),.s_quad(tr_quad),
  .s_valid(tr_valid),.s_ready(tr_take),.s_data(tr_data),.s_keep(tr_keep),.s_last(tr_last),.s_error(tr_error),
  .nr_req,.nr_grant,.nr_addr,.nr_beats,.nr_data,.nr_valid,.nr_done,.nr_error,
  .idle_n_o(read_idle_n),.idle_ui_o(read_idle_ui));
 for(genvar c=0;c<6;c=c+1)if(c!=1)begin:unused_client
  assign tr_cmd[c]=0;assign tr_addr[c]=0;assign tr_bytes[c]=0;
  assign tr_blocks[c]=1;assign tr_wide[c]=0;assign tr_quad[c]=0;assign tr_take[c]=0;
 end
 vision_video32_reader reader(.clk(nclk),.rst_n(rst_n&&reader_on),.frame_valid(lease_valid),.frame_base(base),.frame_id(id),
  .tr_cmd(tr_cmd[1]),.tr_cmd_ready(tr_cmd_ready[1]),.tr_addr(tr_addr[1]),.tr_bytes(tr_bytes[1]),
  .tr_blocks(tr_blocks[1]),.tr_wide(tr_wide[1]),.tr_quad(tr_quad[1]),
  .tr_valid(tr_valid[1]),.tr_take(tr_take[1]),.tr_data(tr_data[1]),.tr_keep(tr_keep[1]),.tr_last(tr_last[1]),.tr_error(tr_error[1]),
  .m_valid(pair_valid),.m_ready(pair_ready),.m_pair(pair_data),.m_last(pair_last),
  .done(reader_done),.protocol_error(reader_error),.source_bytes,.source_pairs,.accepted_frame_id());
 always @(posedge uclk)if(rst_n)begin
  if(done)begin
   commit_toggle<=~commit_toggle;
   if(!BACKGROUND_LOAD&&memory.aw_count!=memory.b_count)$fatal(1,"commit before final B");
   if(error)failed=failed+1;
   else begin
    pattern_by_sequence[commits+1]=network;accepted=accepted+1;
    if(lease_valid)commits_during_pin=commits_during_pin+1;
   end
  end
  if(overflow||owner_fault)$fatal(1,"overflow or owner fault");
  if(memory.awvalid&&memory.awready&&display_owned&&memory.awaddr[29:24]==display_bank)
   $fatal(1,"write overlaps display");
  if(memory.awvalid&&memory.awready&&banks.ustate==1&&memory.awaddr[29:24]==banks.offer_bank)
   $fatal(1,"write overlaps pinned source");
 end
 always @(posedge nclk)begin
  ncycle<=ncycle+1;
  if(reader_on&&pair_valid&&pair_ready)begin
   if(pair_data!=={packed_rgb(pixel(held_network,(reader_pairs/640)*2560+(reader_pairs%640)*2+1)),
                   packed_rgb(pixel(held_network,(reader_pairs/640)*2560+(reader_pairs%640)*2))})
    $fatal(1,"pinned NPU input mismatch pair=%0d source=%0d",reader_pairs,held_id);
   reader_pairs=reader_pairs+1;
  end
  if(reader_on&&(reader_error||(|tr_error)))$fatal(1,"native reader error");
 end
 always @(posedge pclk)if(rst_n)begin
  if(read_request)begin scan_pixels=0;scan_check=0;end
  if(read_ready)begin
   if(scan_pixels==0)begin
    scan_check=raw_valid&&seq_valid;
    if(scan_check)begin
     scan_pattern=pattern_by_sequence[read_sequence];
     if(read_sequence!=previous_sequence)begin display_updates=display_updates+1;previous_sequence=read_sequence;end
    end
   end
   if(scan_check)begin
    if(!raw_valid||!seq_valid||read_data!==pixel(scan_pattern,scan_pixels))
     $fatal(1,"torn/short HDMI source=%0d pixel=%0d",read_sequence,scan_pixels);
    if(raw_first!=(scan_pixels==0)||raw_last!=(scan_pixels%1280==1279))$fatal(1,"raster boundary");
   end
   scan_pixels=scan_pixels+1;
   if(scan_pixels==921600&&scan_check)display_frames=display_frames+1;
  end
  expected_rgb=raw_de?{r,g,b}:24'd0;
  if(raw_de&&osd.fresh&&osd.active_count!=0&&x>=32&&x<160&&y>=20&&y<120&&
     (x-32<2||160-x<=2||y-20<2||120-y<=2))begin expected_rgb=24'h20ff40;green_pixels=green_pixels+1;end
  expected_de=raw_de;expected_hs=raw_hs;expected_vs=raw_vs;
  #0.001;
  if(rgb!==expected_rgb||de!==expected_de||hs!==expected_hs||vs!==expected_vs||osd_error)$fatal(1,"OSD pixel/expiry mismatch");
 end
 task capture(input integer number,input bit bad,input bit partial);
  begin
   pending=1;wait(slot);@(negedge wclk);network=number;frame_start=1;bad_b=bad;
   @(negedge wclk);frame_start=0;pending=0;
   for(integer p=0;p<(partial?1280:921600);p=p+1)begin
    @(negedge wclk);wvalid=1;wfirst=p==0;wlast=!partial&&p==921599;wdata=pixel(number,p);
    @(negedge wclk);wvalid=0;wfirst=0;wlast=0;
    repeat(2)@(negedge wclk);
   end
   if(partial)begin
    frame_bad=1;@(negedge wclk);frame_bad=0;
    wait(abort_ack==abort_request);aborts=aborts+1;
   end else begin wait(done);@(negedge uclk);end
   bad_b=0;
  end
 endtask
 task cfg(input [11:0]a,input [31:0]v);
  begin @(negedge nclk);cfg_wr=1;cfg_addr=a;cfg_data=v;@(negedge nclk);cfg_wr=0;end
 endtask
 task consume;
  begin
   @(negedge nclk);start=1;reader_on=1;reader_pairs=0;wait(lease_valid);
   held_id=id;held_stamp=stamp;held_network=source_network;
   wait(reader_done&&read_idle_n&&read_idle_ui);
   if(reader_pairs!=230400||source_bytes!=1843200)$fatal(1,"incomplete source read");
   @(negedge nclk);release_frame=1;wait(!lease_valid);
   @(negedge nclk);start=0;release_frame=0;reader_on=0;
   // Synthetic result only: graph arithmetic/post remain frozen, not rerun here.
   cfg(12'h700,1);cfg(12'h704,held_id);cfg(12'h720,held_stamp);cfg(12'h708,1);
   cfg(12'h70c,0);cfg(12'h724,32'h00009c40);cfg(12'h710,16);cfg(12'h714,150);cfg(12'h718,80);cfg(12'h71c,200);
   cfg(12'h700,2);wait(!osd_status[0]);
  end
 endtask
 initial begin
  #1000;rst_n=1;
  fork
   begin
    capture(1,0,0);capture(2,0,0);capture(3,0,1);capture(4,1,0);
    capture(5,0,0);capture(6,0,0);capture(7,0,0);
   end
   begin wait(commits==1);consume();#60000000;consume();end
  join
  #150000000;
  if(BACKGROUND_LOAD&&load_bytes<32000000)$fatal(1,"background bandwidth coverage bytes=%0d",load_bytes);
  if(accepted!=5||failed!=1||aborts!=1||commits!=5||display_updates<3||
     display_frames<5||commits_during_pin==0||osd_generation!=2||green_pixels==0||osd.fresh)
   $fatal(1,"coverage accepted=%0d fail=%0d abort=%0d commits=%0d update=%0d scan=%0d pin=%0d osd=%0d green=%0d fresh=%0d",accepted,failed,aborts,commits,display_updates,display_frames,commits_during_pin,osd_generation,green_pixels,osd.fresh);
  $display("ASYNC_DDR_PASS good=5 bad_B=1 abort=1 source_reads=2 source_bytes=3686400 display_frames=%0d display_updates=%0d commits_while_pinned=%0d green_pixels=%0d expired=1 tears=0 conflicts=0 AW=%0d B=%0d AR=%0d max_grant_wait=%0d simulation_ns=%0t",
    display_frames,display_updates,commits_during_pin,green_pixels,memory.aw_count,memory.b_count,memory.ar_count,memory.max_wait,$time);
  if(BACKGROUND_LOAD)$display("ASYNC_LOAD_PASS native_write_bytes=%0d native_MBps=%f synthetic_not_Graph74=1",load_bytes,real'(load_bytes)/($realtime/1000));
  fd=$fopen("qualification.done","w");$fwrite(fd,"PASS\n");$fclose(fd);$finish;
 end
 initial begin #500000000;$fatal(1,"DDR async timeout");end
endmodule
