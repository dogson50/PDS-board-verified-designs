`timescale 1ns/1ps
module tb_fcs_pair_gate;
 reg clk=0,mclk=0,rst_n=0,valid=0,error_in=0,camera_mode=0;
 reg [7:0] data=0,raw_flip=0,stage_flip=0;
 reg [7:0] stage_flip_d=0;
 always #4 clk=~clk;
 always #4.3 mclk=~mclk;
 always @(posedge clk)stage_flip_d<=stage_flip;
 wire [7:0] staged_data,mac_data;
 wire staged_valid,staged_error,raw_good,staged_good,packet_good,mac_valid,mac_error;
 wire [31:0] raw_bad,staged_bad,raw_ok,staged_ok,raw_malformed,stage_malformed,filtered,drops,slot_status;
 // Inject faults into bytes seen by the real monitors, never their decisions.
 wire [7:0] raw_sample=data^raw_flip,stage_sample=staged_data^stage_flip_d;
 gmii_rx_stage stage(.clk,.rst_n,.data_in(data),.valid_in(valid),.error_in,
  .data_out(staged_data),.valid_out(staged_valid),.error_out(staged_error));
 gmii_fcs_monitor raw_crc(.clk,.rst_n,.data(raw_sample),.valid,.error(error_in),
  .good_count(raw_ok),.bad_count(raw_bad),.malformed_count(raw_malformed),.packet_good(raw_good));
 gmii_fcs_monitor staged_crc(.clk,.rst_n,.data(stage_sample),.valid(staged_valid),.error(staged_error),
  .good_count(staged_ok),.bad_count(staged_bad),.malformed_count(stage_malformed),.packet_good(staged_good));
 gmii_fcs_pair_gate gate(.clk,.rst_n,.raw_good,.staged_good,.packet_good);
 gmii_packet_slot_cdc #(.SLOT_ADDR_WIDTH(3)) slots(.rst_n,.rx_clk(clk),.mac_clk(mclk),
  .rx_data(stage_sample),.rx_valid(staged_valid),.rx_error(staged_error),.rx_packet_good(packet_good),
  .mac_data,.mac_valid,.mac_error,.filtered_packets(filtered),.status(slot_status),.storage_drop_count(drops));

 reg [7:0] expected[0:16383],packet_bytes[0:255];
 integer queued=0,received=0,packets=0,sent=0,accepted=0,expected_raw_bad=0,expected_stage_bad=0;
 integer cycle=0,raw_eof_cycle=0,eofs=0,raw_only=0,stage_only=0,both_bad=0;
 reg was_valid=0,raw_previous=0,stage_previous=0,raw_decision=0;
 always @(posedge clk)if(rst_n)begin
  cycle=cycle+1;
  if(raw_previous&&!valid)begin raw_eof_cycle=cycle;raw_decision=raw_good;end
  if(stage_previous&&!staged_valid)begin
   if(cycle!=raw_eof_cycle+1||gate.raw_good_d!==raw_decision||
      packet_good!==(raw_decision&&staged_good))$fatal(1,"raw/staged EOF misalignment cycle=%0d",cycle);
   eofs=eofs+1;
   if(!raw_decision&&staged_good)raw_only=raw_only+1;
   if(raw_decision&&!staged_good)stage_only=stage_only+1;
   if(!raw_decision&&!staged_good)both_bad=both_bad+1;
  end
  raw_previous=valid;stage_previous=staged_valid;
 end
 always @(posedge mclk)if(rst_n)begin
  if(mac_valid)begin
   if(received>=queued||mac_data!==expected[received]||mac_error)
    $fatal(1,"CDC data leaked/corrupted offset=%0d actual=%02x expected=%02x",received,mac_data,expected[received]);
   received=received+1;
  end
  if(was_valid&&!mac_valid)packets=packets+1;
  was_valid=mac_valid;
  if(drops||slot_status[31:30])$fatal(1,"CDC storage/descriptor fault %08x",slot_status);
 end

 wire pv,plast,pfirst,fs,fb,fdone,enable,can_start,abort_req,abort_ack,w0_done,w0_error,overflow;
 wire [31:0] pdata,parser_packets,parser_pixels,parser_errors,parser_frames,active_frame;
 wire [7:0] completed_bank;
 reg commit=0;
 integer commits=0,aborts=0,frame_starts=0,frame_bads=0,frame_dones=0;
 reg abort_seen=0;
 pc_video_udp_rx #(.LOCAL_IP(32'ha9fe5202),.H_ACTIVE(24),.V_ACTIVE(1),.MAX_PAYLOAD(16)) parser(
  .clk(mclk),.rst_n,.rx_data(mac_data),.rx_valid(mac_valid&&camera_mode),.rx_error(mac_error),
  .w0_tvalid(pv),.w0_tlast(plast),.w0_tuser(pfirst),.w0_tdata(pdata),
  .frame_start_pulse(fs),.frame_bad_pulse(fb),.frame_done_pulse(fdone),
  .frame_count(parser_frames),.packet_count(parser_packets),.pixel_count(parser_pixels),
  .error_count(parser_errors),.active_frame_id(active_frame));
 pc_w0_admission #(.PREPARSER_FENCE(1)) admission(.clk(mclk),.rst_n,.frame_start(fs),.frame_bad(fb),
  .fifo_overflow(overflow),.pixel_valid(pv),.pixel_last(plast),.commit_toggle(commit),
  .abort_done_toggle(abort_ack),.packet0_pending(1'b0),.pause_i(1'b0),
  .can_start_frame(can_start),.frame_enable(enable),.abort_toggle(abort_req));
 // The fixture models AXI memory; frame completion and abort ACK are real DMA RTL.
 video_dma_fixture memory(.clk,.rst_n,.pclk(mclk),
  .w0valid(pv&&enable),.w0first(pfirst&&enable),.w0last(plast&&enable),.w0data(pdata),.w0bank(8'd0),
  .w0done(w0_done),.w0error(w0_error),.w0overflow(overflow),.w0completed_bank(completed_bank),
  .abort_request(abort_req),.abort_ack,.owned_valid(1'b0),.owned_bank(8'd0),.owned_sequence(32'd0),
  .pixclk(mclk),.read_request(1'b0),.read_ready(1'b0),
  .inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),
  .nw_req_o(1'b0),.nw_addr_o(32'd0),.nw_beats_o(16'd0),.nw_data_o(256'd0),.nw_strb_o(32'd0),
  .nr_req_o(1'b0),.nr_addr_o(32'd0),.nr_beats_o(16'd0));
 function automatic [31:0] expanded_pixel(input integer frame,input integer p);
  reg [15:0] v;
  begin
   v={8'(frame*43+(p/8)*16+62+(p%8)*2),8'(frame*43+(p/8)*16+63+(p%8)*2)};
   return {8'd0,v[15:11],v[15:13],v[10:5],v[10:9],v[4:0],v[4:2]};
  end
 endfunction
 always @(posedge clk)if(rst_n)begin
  if(w0_done)begin
   if(w0_error||memory.aw_count!=memory.b_count||
      !(active_frame==10||active_frame==12||active_frame==14))$fatal(1,"partial/failed W0 committed frame=%0d",active_frame);
   for(integer p=0;p<24;p=p+1)
    if({memory.mem[p*4+3],memory.mem[p*4+2],memory.mem[p*4+1],memory.mem[p*4]}!==expanded_pixel(active_frame,p))
     $fatal(1,"committed W0 pixel mismatch frame=%0d pixel=%0d",active_frame,p);
   commits=commits+1;commit<=~commit;
  end
  if(overflow)$fatal(1,"W0 overflow");
 end
 always @(posedge mclk)if(rst_n)begin
  if(fs)frame_starts=frame_starts+1;
  if(fb)frame_bads=frame_bads+1;
  if(fdone)frame_dones=frame_dones+1;
  if(abort_ack!=abort_seen)begin abort_seen=abort_ack;aborts=aborts+1;end
 end

 function automatic [31:0] crc_byte(input [31:0] crc,input [7:0] value);
  reg [31:0] t;begin t=crc^value;
   for(integer i=0;i<8;i=i+1)t=t[0]?(t>>1)^32'hedb88320:t>>1;
   return t;
  end
 endfunction
 // Modes: raw byte divergence, staged byte divergence, corrupt wire FCS,
 // RX_ER on data/FCS/first preamble byte, RX_ER only on the valid-low EOF.
 task send_packet(input integer length,input integer mode);
  reg [31:0] c;integer n;bit good_packet;
  begin
   c=32'hffffffff;
   for(integer i=0;i<length;i=i+1)c=crc_byte(c,packet_bytes[i]);
   c=~c;
   for(integer i=0;i<4;i=i+1)packet_bytes[length+i]=8'(c>>(i*8))^(mode==3&&i==0?8'h01:8'h00);
   good_packet=mode==0||mode==7;
   if(good_packet)begin
    for(integer i=0;i<8;i=i+1)begin expected[queued]=i==7?8'hd5:8'h55;queued=queued+1;end
    for(integer i=0;i<length+4;i=i+1)begin expected[queued]=packet_bytes[i];queued=queued+1;end
    accepted=accepted+1;
   end
   expected_raw_bad=expected_raw_bad+int'(mode!=0&&mode!=2&&mode!=7);
   expected_stage_bad=expected_stage_bad+int'(mode!=0&&mode!=1&&mode!=7);
   for(n=0;n<length+12;n=n+1)begin
    @(negedge clk);valid=1;data=n<7?8'h55:n==7?8'hd5:packet_bytes[n-8];
    raw_flip=(mode==1&&n==28)?8'h01:0;stage_flip=(mode==2&&n==28)?8'h01:0;
    error_in=(mode==4&&n==28)||(mode==5&&n==length+11)||(mode==6&&n==0);
   end
   @(negedge clk);valid=0;raw_flip=0;stage_flip=0;error_in=mode==7;
   // Exactly twelve valid-low GMII cycles before the next preamble.
   repeat(11)@(negedge clk);
   error_in=0;sent=sent+1;
  end
 endtask
 task generic_packet(input integer mode);
  for(integer i=0;i<60;i=i+1)packet_bytes[i]=8'(i*37+sent);
  send_packet(60,mode);
 endtask
 task cam_packet(input integer frame,input integer index,input integer mode);
  for(integer i=0;i<78;i=i+1)packet_bytes[i]=0;
  packet_bytes[12]=8'h08;packet_bytes[14]=8'h45;packet_bytes[23]=8'h11;
  packet_bytes[30]=8'ha9;packet_bytes[31]=8'hfe;packet_bytes[32]=8'h52;packet_bytes[33]=8'h02;
  packet_bytes[36]=8'h13;packet_bytes[37]=8'h88;
  packet_bytes[42]="C";packet_bytes[43]="A";packet_bytes[44]="M";packet_bytes[45]="0";
  packet_bytes[49]=8'(frame);packet_bytes[51]=8'(index);packet_bytes[53]=3;
  packet_bytes[55]=24;packet_bytes[57]=1;packet_bytes[58]=1;packet_bytes[61]=16;
  for(integer i=62;i<78;i=i+1)packet_bytes[i]=8'(frame*43+index*16+i);
  send_packet(78,mode);
 endtask
 task drain;
  repeat(2000)@(negedge mclk);
  if(received!=queued||packets!=accepted||filtered!=sent-accepted||eofs!=sent||
     raw_bad!=expected_raw_bad||staged_bad!=expected_stage_bad||
     raw_ok+raw_bad!=sent||staged_ok+staged_bad!=sent||raw_malformed||stage_malformed||
     slot_status[15:0]!=sent||slots.wptr_bin!=slots.rptr_bin||!can_start)
   $fatal(1,"drain mismatch sent=%0d expected/received=%0d/%0d packets=%0d/%0d filtered=%0d raw_bad=%0d stage_bad=%0d can_start=%0b",
    sent,queued,received,packets,accepted,filtered,raw_bad,staged_bad,can_start);
 endtask
 task camera_check(input integer count,input integer pixels,input integer starts,input integer bads,input integer dones,input integer abort_count);
  drain;
  if(parser_packets!=count||parser_pixels!=pixels||frame_starts!=starts||
     frame_bads!=bads||frame_dones!=dones||parser_frames!=dones||commits!=dones||aborts!=abort_count)
   $fatal(1,"CAM0 counters packet=%0d pixel=%0d start=%0d bad=%0d done=%0d commit=%0d abort=%0d",
    parser_packets,parser_pixels,frame_starts,frame_bads,frame_dones,commits,aborts);
  $display("CAM0_CHECK packets=%0d pixels=%0d start=%0d bad=%0d done=%0d W0_commit=%0d abort_ack=%0d AXI_AW=%0d B=%0d",
   parser_packets,parser_pixels,frame_starts,frame_bads,frame_dones,commits,aborts,memory.aw_count,memory.b_count);
 endtask
 initial begin
  repeat(8)@(negedge clk);rst_n=1;
  // First packet immediately after both three-edge local reset synchronizers release.
  repeat(4)@(negedge clk);
  generic_packet(0);
  for(integer i=0;i<11;i=i+1)generic_packet(0);
  for(integer mode=1;mode<=7;mode=mode+1)begin
   generic_packet(mode);generic_packet(0);
  end
  for(integer i=0;i<12;i=i+1)generic_packet(0);
  drain;
  if(raw_only!=1||stage_only!=1||both_bad!=4)$fatal(1,"CRC fault injection coverage missing");
  $display("CRC_STREAM_CHECK sent=%0d accepted=%0d filtered=%0d EOF_pairs=%0d raw_only=%0d stage_only=%0d both_bad=%0d storage_drops=%0d",
   sent,accepted,filtered,eofs,raw_only,stage_only,both_bad,drops);
  camera_mode=1;
  for(integer i=0;i<3;i=i+1)cam_packet(10,i,0);
  camera_check(3,24,1,0,1,0);
  cam_packet(11,0,0);cam_packet(11,2,0);
  camera_check(5,32,2,1,1,1);
  for(integer i=0;i<3;i=i+1)cam_packet(12,i,0);
  camera_check(8,56,3,2,2,1);
  for(integer i=0;i<3;i=i+1)cam_packet(13,i,i==1?3:0);
  camera_check(10,64,4,3,2,2);
  for(integer i=0;i<3;i=i+1)cam_packet(14,i,0);
  camera_check(13,88,5,4,3,2);
  if(parser_errors!=2||filtered!=7||memory.aw_count!=memory.b_count)$fatal(1,"CAM0 error/AXI accounting");
  $display("FCS_PAIR_GATE_PASS real_crc_byte_error_injections minimum_IFG=12 EOF_delay=1 reset_first_packet=PASS slot_wrap=PASS storage_drop=0 CAM0_packet_count=13 pixel_count=88 frame_bad=4 frame_done=3 real_W0_commits=3 real_abort_ACK=2 partial_commits=0");
  $finish;
 end
 initial begin #1000000;$fatal(1,"timeout");end
endmodule
