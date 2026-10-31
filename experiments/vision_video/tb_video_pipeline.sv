`timescale 1ns/1ps
module tb_video_pipeline;
 reg uclk=0,nclk=0,pclk=0,rst_n=0,run_n=0;
 always #4 uclk=~uclk;always #10 nclk=~nclk;always #7 pclk=~pclk;
 reg raw_valid=0,raw_first=0,raw_last=0,frame_start=0;reg[31:0]raw_data=0;
 wire frame_enable,can_start,pause,quiet,abort_toggle;
 wire[2:0]ring;reg[2:0]ring_meta=1,ring_sync=1;reg[7:0]bank=0;
 wire wdone,werror,overflow;reg commit_toggle=0;
 reg start=0,release_frame=0;wire frame_valid,lease_fault,lease_busy;wire[31:0]frame_base,frame_id;
 wire[5:0]cmd,cmd_ready,wide,quad,valid,take,last,error;
 wire[5:0][31:0]addr,keep;wire[5:0][15:0]bytes;wire[5:0][2:0]blocks;wire[5:0][255:0]data;
 wire nr_req,nr_grant,nr_valid,nr_done,nr_error;wire[31:0]nr_addr;wire[15:0]nr_beats;wire[255:0]nr_data;
 wire idle_n,idle_ui;
 wire mv,mr,ml,reader_done,reader_error;wire[47:0]pair;wire[31:0]source_bytes,source_pairs,accepted_frame_id;
 wire[2:0]iv;reg[2:0]ir=0;wire[127:0]feature;wire[23:0]rgb;wire[63:0]tag;
 wire[31:0]resize_addr,tile_addr;wire ilast,ingress_done,ingress_error;
 reg[31:0]video[0:921599];reg[47:0]golden[0:230399];
 reg[31:0]rng=32'h17aa4321;
 integer frame=0,pairs=0,counts[0:2],completions=0,cycles=0,completion_file;
 reg[23:0]expected;reg[127:0]expected_feature;
 integer x,y;string dir;
 pc_w0_admission #(.PREPARSER_FENCE(1),.ENABLE_PAUSE(1)) admission(
  .clk(pclk),.rst_n,.frame_start,.frame_bad(1'b0),.fifo_overflow(overflow),
  .pixel_valid(raw_valid),.pixel_last(raw_last),.commit_toggle,.abort_done_toggle(1'b0),
  .packet0_pending(1'b0),.pause_i(pause),.quiet_o(quiet),.can_start_frame(can_start),
  .frame_enable,.abort_toggle,.write_ring(ring),.debug_word());
 always @(posedge uclk)begin
  if(!rst_n)begin ring_meta<=1;ring_sync<=1;bank<=0;commit_toggle<=0;completions<=0;end
  else begin
   ring_meta<=ring;ring_sync<=ring_meta;
   case(ring_sync)1:bank<=0;2:bank<=1;4:bank<=2;default:;endcase
   if(wdone)begin
    if(werror||memory.aw_count!=memory.b_count)$fatal(1,"actual W0 completion not clean");
    commit_toggle<=~commit_toggle;completions<=completions+1;
   end
   if(overflow)$fatal(1,"actual W0 overflow");
   if(frame_valid&&memory.awvalid&&memory.awready)$fatal(1,"camera overwrote leased video");
  end
 end
 video_dma_fixture #(.DELAY(23)) memory(.clk(uclk),.rst_n,.pclk,
  .w0valid(raw_valid&&frame_enable),.w0first(raw_first&&frame_enable),.w0last(raw_last&&frame_enable),
  .w0data(raw_data),.w0bank(bank),.w0done(wdone),.w0error(werror),.w0overflow(overflow),
  .inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),
  .nw_req_o(1'b0),.nw_addr_o(32'd0),.nw_beats_o(16'd0),.nw_data_o(256'd0),.nw_strb_o(32'd0),
  .nr_req_o(nr_req),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),.nr_grant_i(nr_grant),
  .nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));
 vision_video_lease lease(.uclk,.urst_n(rst_n),.nclk,.nrst_n(rst_n),.pclk,.prst_n(rst_n),
  .frame_done(wdone),.frame_error(werror),.frame_buf(memory.u_ddr.O_diag_w0_bufn),.pause_parser(pause),.parser_quiet(quiet),
  .start,.release_frame,.frame_valid,.frame_base,.frame_id,.fault(lease_fault),.busy(lease_busy));
 vision_video32_reader reader(.clk(nclk),.rst_n(run_n),.frame_valid,.frame_base,.frame_id,
  .tr_cmd(cmd[1]),.tr_cmd_ready(cmd_ready[1]),.tr_addr(addr[1]),.tr_bytes(bytes[1]),.tr_blocks(blocks[1]),
  .tr_wide(wide[1]),.tr_quad(quad[1]),.tr_valid(valid[1]),.tr_take(take[1]),.tr_data(data[1]),
  .tr_keep(keep[1]),.tr_last(last[1]),.tr_error(error[1]),.m_valid(mv),.m_ready(mr),.m_pair(pair),.m_last(ml),
  .done(reader_done),.protocol_error(reader_error),.source_bytes,.source_pairs,.accepted_frame_id);
 for(genvar g=0;g<6;g=g+1)if(g!=1)begin
  assign cmd[g]=0;assign addr[g]=0;assign bytes[g]=0;assign blocks[g]=1;
  assign wide[g]=0;assign quad[g]=0;assign take[g]=0;
 end
 p125_unified_tagged_read_engine #(.CAMERA_VIDEO(1)) engine(.clk(nclk),.rst_n(run_n),.ui_clk(uclk),.ui_rst_n(run_n),
  .s_cmd(cmd),.s_cmd_ready(cmd_ready),.s_addr(addr),.s_bytes(bytes),.s_blocks(blocks),.s_wide(wide),.s_quad(quad),
  .s_valid(valid),.s_ready(take),.s_data(data),.s_keep(keep),.s_last(last),.s_error(error),
  .nr_req,.nr_grant,.nr_addr,.nr_beats,.nr_data,.nr_valid,.nr_done,.nr_error,.idle_n_o(idle_n),.idle_ui_o(idle_ui));
 p125_frozen_ingress ingress(.clk(nclk),.rst_n(run_n),.epoch(8'd19),.s_valid(mv),.s_ready(mr),.s_pair(pair),.s_last(ml),
  .m_valid(iv),.m_ready(ir),.m_feature(feature),.m_rgb(rgb),.m_tag(tag),.m_resize_addr(resize_addr),.m_tile_addr(tile_addr),
  .m_last(ilast),.data_done(ingress_done),.protocol_error(ingress_error),.source_pairs(),.resize_bytes(),.tile_bytes());
 function automatic[7:0]norm(input[7:0]v);
  integer n;begin n=(v*128+127)/255;norm=8'(n>127?127:n);end
 endfunction
 always @(negedge nclk)begin
  rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};ir=rng[2:0];
 end
 always @(posedge nclk)begin
  if(!run_n)begin pairs=0;for(integer c=0;c<3;c=c+1)counts[c]=0;end
  else begin
   if(reader_error||ingress_error||lease_fault)$fatal(1,"pipeline error");
   if(mv&&mr)begin
    if(pair!==golden[pairs]||ml!=(pairs==230399))$fatal(1,"actual DDR pixel differs pair=%0d",pairs);
    pairs=pairs+1;
   end
   for(integer c=0;c<3;c=c+1)if(iv[c]&&ir[c])begin
    x=counts[c]%640;y=counts[c]/640;
    expected=y>=140&&y<500?golden[(y-140)*640+x][23:0]:24'h727272;
    expected_feature={104'd0,norm(expected[23:16]),norm(expected[15:8]),norm(expected[7:0])};
    if(tag!=={8'd19,32'(counts[c]),24'd0}||ilast!=(counts[c]==409599))$fatal(1,"preprocess tag/last");
    if(c==0&&feature!==expected_feature)$fatal(1,"independent quantized feature pixel=%0d",counts[c]);
    if(c==1&&(rgb!==expected||resize_addr!=32'h02400000+counts[c]*3))$fatal(1,"resize RGB/address");
    if(c==2&&(feature!==expected_feature||tile_addr!=32'h00400000+(((y/4)*160+x/4)*16+(y%4)*4+x%4)*16))$fatal(1,"TILE4 address/value");
    counts[c]=counts[c]+1;
   end
  end
 end
 initial begin
  if(!$value$plusargs("DATA=%s",dir))$fatal(1,"DATA required");
  repeat(20)@(negedge nclk);rst_n=1;repeat(20)@(negedge nclk);
  for(frame=0;frame<2;frame=frame+1)begin
   $readmemh({dir,frame==0?"/video0.hex":"/video1.hex"},video);
   $readmemh({dir,frame==0?"/pairs0.hex":"/pairs1.hex"},golden);
   wait(can_start);@(negedge pclk);frame_start=1;@(negedge pclk);frame_start=0;
   if(!frame_enable)$fatal(1,"real frame admission failed");
   for(integer i=0;i<921600;i=i+1)begin
    @(negedge pclk);raw_valid=1;raw_first=i==0;raw_last=i==921599;raw_data=video[i];
   end
   @(negedge pclk);raw_valid=0;raw_first=0;raw_last=0;
   wait(completions==frame+1);@(negedge nclk);start=1;run_n=1;
   wait(frame_valid);@(negedge nclk);
   if(frame_id!=frame+1||frame_base!=frame*32'h01000000)$fatal(1,"actual committed bank/ID");
   // Real production gate rejects a new packet0 while NPU owns this frame.
   @(negedge pclk);frame_start=1;@(negedge pclk);frame_start=0;
   if(frame_enable||can_start)$fatal(1,"lease did not exclude new frame");
   wait(ingress_done&&reader_done);repeat(5)@(negedge nclk);
   if(pairs!=230400||source_bytes!=1843200||accepted_frame_id!=frame+1||
      counts[0]!=409600||counts[1]!=409600||counts[2]!=409600)$fatal(1,"full-frame preprocess coverage");
   if(memory.aw_count!=(frame+1)*7200||memory.b_count!=memory.aw_count||memory.ar_count!=(frame+1)*3600)$fatal(1,"full-frame actual AXI coverage");
   release_frame=1;wait(!frame_valid);@(negedge nclk);release_frame=0;start=0;
   wait(!lease_busy&&can_start&&idle_n&&idle_ui);@(negedge nclk);run_n=0;
   $display("VIDEO_PIPELINE_FRAME_PASS frame=%0d id=%0d source_bytes=1843200 pixels=409600 AW=%0d B=%0d AR=%0d",frame,frame_id,memory.aw_count,memory.b_count,memory.ar_count);
   repeat(20)@(negedge nclk);
  end
  $display("VIDEO_PIPELINE_SUITE_PASS actual_W0_DDR_lease_reader_letterbox_quant_tile4=2_frames");
  completion_file=$fopen("qualification.done","w");$fdisplay(completion_file,"VIDEO_PIPELINE_SUITE_PASS");$fclose(completion_file);$finish;
 end
 initial begin #100000000;$fatal(1,"pipeline budget frame=%0d completion=%0d pairs=%0d",frame,completions,pairs);end
endmodule
