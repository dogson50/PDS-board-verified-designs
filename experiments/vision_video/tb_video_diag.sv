`timescale 1ns/1ps
module tb_video_diag;
 localparam integer WIDTH=1280,HEIGHT=10,PIXELS=WIDTH*HEIGHT;
 localparam integer PAYLOAD=1400,PACKETS=(PIXELS*2+PAYLOAD-1)/PAYLOAD;
 localparam integer AW_PER_FRAME=PIXELS/128;
 reg rst_n=0,rx_clk=0,pc_clk=0,ui_clk=0,pix_clk=0,npu_clk=0,rx_run=1;
 always #4.0 if(rx_run)rx_clk=~rx_clk;
 always #4.0 pc_clk=~pc_clk;
 always #4.3 ui_clk=~ui_clk;
 always #6.7 pix_clk=~pix_clk;
 always #10 npu_clk=~npu_clk;
 reg [7:0] rx_data=0;reg rx_valid=0,rx_error=0;
 wire [7:0] staged_data,mac_data,parser_data;
 wire staged_valid,staged_error,staged_good,mac_valid,mac_error,mac_good;
 wire parser_valid,parser_error;
 wire [31:0] recovered_fcs_bad,staged_fcs_bad,staged_fcs_malformed;
 wire [31:0] rx_filtered_packets,slot_storage_drops,gmii_cdc_status;
 wire [31:0] pc_fcs_good_count,pc_fcs_bad_count,pc_fcs_malformed_count;
 wire [31:0] mac_filtered_packets,mac_storage_drops,gated_fcs_bad,gated_fcs_malformed;
 wire [31:0] pc_packet_count,pc_pixel_count,pc_header_reject_count,pc_active_frame_id;
 wire [31:0] pc_gate_debug,w0_input_debug,w0_state_debug,diag_w0_addr;
 wire [7:0] diag_w0_native,diag_w0_bufn;
 wire start_pulse,done_pulse,bad_pulse,pvalid,pfirst,plast;
 wire [31:0] pdata;
 wire frame_enable,slot_ready,packet0_pending,abort_toggle,abort_ack;
 wire [2:0] ring;
 wire wvalid=pvalid&&frame_enable,wfirst=pfirst&&frame_enable,wlast=plast&&frame_enable;
 wire wdone,werror,overflow;
 wire [7:0] bank=ring[0]?0:ring[1]?1:2;
 reg commit_toggle=0;
 always @(posedge ui_clk)if(!rst_n)commit_toggle<=0;else if(wdone)commit_toggle<=~commit_toggle;
 gmii_rx_stage stage(.clk(rx_clk),.rst_n,.data_in(rx_data),.valid_in(rx_valid),.error_in(rx_error),
  .data_out(staged_data),.valid_out(staged_valid),.error_out(staged_error));
 gmii_fcs_monitor raw_fcs(.clk(rx_clk),.rst_n,.data(rx_data),.valid(rx_valid),.error(rx_error),
  .bad_count(recovered_fcs_bad),.good_count(),.malformed_count(),.packet_good());
 gmii_fcs_monitor stage_fcs(.clk(rx_clk),.rst_n,.data(staged_data),.valid(staged_valid),.error(staged_error),
  .bad_count(staged_fcs_bad),.malformed_count(staged_fcs_malformed),.good_count(),.packet_good(staged_good));
 gmii_packet_slot_cdc slots(.rst_n,.rx_clk,.mac_clk(pc_clk),.rx_data(staged_data),.rx_valid(staged_valid),
  .rx_error(staged_error),.rx_packet_good(staged_good),.mac_data,.mac_valid,.mac_error,
  .filtered_packets(rx_filtered_packets),.storage_drop_count(slot_storage_drops),.status(gmii_cdc_status));
 gmii_fcs_monitor post_fcs(.clk(pc_clk),.rst_n,.data(mac_data),.valid(mac_valid),.error(mac_error),
  .good_count(pc_fcs_good_count),.bad_count(pc_fcs_bad_count),.malformed_count(pc_fcs_malformed_count),.packet_good(mac_good));
 gmii_mac_packet_filter #(.FRAME_ADMISSION_FENCE(1)) filter(.clk(pc_clk),.rst_n,
  .data_in(mac_data),.valid_in(mac_valid),.error_in(mac_error),.packet_good(mac_good),.frame_ready(slot_ready),
  .packet0_pending,.data_out(parser_data),.valid_out(parser_valid),.error_out(parser_error),
  .filtered_packets(mac_filtered_packets),.storage_drops(mac_storage_drops),.status());
 gmii_fcs_monitor gated_fcs(.clk(pc_clk),.rst_n,.data(parser_data),.valid(parser_valid),.error(parser_error),
  .good_count(),.bad_count(gated_fcs_bad),.malformed_count(gated_fcs_malformed),.packet_good());
 pc_video_udp_rx #(.LOCAL_IP(32'ha9fe5202),.BROADCAST_IP(32'ha9feffff),
  .H_ACTIVE(WIDTH),.V_ACTIVE(HEIGHT),.MAX_PAYLOAD(PAYLOAD)) parser(.clk(pc_clk),.rst_n,
  .rx_data(parser_data),.rx_valid(parser_valid),.rx_error(parser_error),
  .w0_tuser(pfirst),.w0_tvalid(pvalid),.w0_tdata(pdata),.w0_tlast(plast),
  .frame_start_pulse(start_pulse),.frame_done_pulse(done_pulse),.frame_bad_pulse(bad_pulse),
  .ready_sticky(),.frame_count(),.packet_count(pc_packet_count),.pixel_count(pc_pixel_count),
  .error_count(),.header_reject_count(pc_header_reject_count),.active_frame_id(pc_active_frame_id),
  .raw_byte_count(),.raw_frame_count(),.sfd_count(),.raw_error_count(),.magic_count());
 pc_w0_admission #(.PREPARSER_FENCE(1),.ENABLE_PAUSE(1)) admission(.clk(pc_clk),.rst_n,
  .frame_start(start_pulse),.frame_bad(bad_pulse),.fifo_overflow(overflow),.pixel_valid(pvalid),.pixel_last(plast),
  .commit_toggle,.abort_done_toggle(abort_ack),.packet0_pending,.pause_i(1'b0),.quiet_o(),
  .can_start_frame(slot_ready),.frame_enable,.abort_toggle,.write_ring(ring),.debug_word(pc_gate_debug));
 reg inject=0,stall_writes=0,r0_request=0,r0_ready=0;
 wire r0_valid,r0_first,r0_last,r0_sequence_valid;
 wire [31:0] r0_data,r0_sequence;
 video_dma_fixture #(.DELAY(37)) memory(.clk(ui_clk),.rst_n,.pclk(pc_clk),
  .w0valid(wvalid),.w0first(wfirst),.w0last(wlast),.w0data(pdata),.w0bank(bank),
  .w0done(wdone),.w0error(werror),.w0overflow(overflow),.abort_toggle,.abort_ack,.stall_writes,
  .pixclk(pix_clk),.read_request(r0_request),.read_ready(r0_ready),.read_valid(r0_valid),
  .read_first(r0_first),.read_last(r0_last),.read_data(r0_data),.read_sequence(r0_sequence),.read_sequence_valid(r0_sequence_valid),
  .w0_input_debug,.w0_state_debug,.diag_w0_addr,.diag_w0_native,.diag_w0_bufn,
  .inject_read_error(1'b0),.inject_write_error(inject),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),
  .nw_req_o(1'b0),.nw_addr_o(32'd0),.nw_beats_o(16'd0),.nw_data_o(256'd0),.nw_strb_o(32'd0),
  .nr_req_o(1'b0),.nr_addr_o(32'd0),.nr_beats_o(16'd0));
 reg cpu_rd=0,cpu_rsp_ready=0;reg [11:0] cpu_addr=0;
 wire cpu_ready,cpu_rsp;wire [31:0] cpu_data;
 wire rd_en;wire [11:0] rd_addr;wire [31:0] rd_data;
 npu_mmio_cdc mmio(.clk(ui_clk),.rst_n,.npu_clk,.npu_rst_n(rst_n),
  .wr_valid_i(1'b0),.wr_ready_o(),.wr_addr_i(12'd0),.wr_data_i(32'd0),.wr_rsp_valid_o(),.wr_rsp_ready_i(1'b1),
  .rd_valid_i(cpu_rd),.rd_ready_o(cpu_ready),.rd_addr_i(cpu_addr),.rd_rsp_valid_o(cpu_rsp),
  .rd_rsp_ready_i(cpu_rsp_ready),.rd_data_o(cpu_data),.n_wr_en_o(),.n_wr_addr_o(),.n_wr_data_o(),
  .n_rd_en_o(rd_en),.n_rd_addr_o(rd_addr),.n_rd_data_i(rd_data));
 vision_video_diag #(.TIMEOUT_CYCLES(128)) diag(.reset_n(rst_n),.recovered_rx_clk(rx_clk),.pc_rx_clk(pc_clk),
  .core_clk(ui_clk),.pix_clk,.npu_clk,.rd_en,.rd_addr,.rd_data,
  .recovered_rx_valid(rx_valid),.recovered_rx_error(rx_error),.staged_valid,.staged_packet_good(staged_good),
  .recovered_fcs_bad,.staged_fcs_bad,.staged_fcs_malformed,.rx_filtered_packets,.slot_storage_drops,.gmii_cdc_status,
  .phy_status_ref(32'd0),.phy_delays_ref(32'd0),
  .pc_fcs_good_count,.pc_fcs_bad_count,.pc_fcs_malformed_count,.mac_filtered_packets,.mac_storage_drops,
  .gated_fcs_bad,.gated_fcs_malformed,.pc_packet_count,.pc_pixel_count,.pc_header_reject_count,.pc_active_frame_id,
  .pc_gate_debug,.w0_input_debug,.pc_frame_start_pulse(start_pulse),.pc_frame_done_pulse(done_pulse),.pc_frame_bad_pulse(bad_pulse),
  .video_w0_tvalid(wvalid),.diag_w0_full(overflow),.pc_w0_abort_toggle(abort_toggle),.pc_w0_abort_done_toggle(abort_ack),
  .diag_w0_done(wdone),.diag_w0_error(werror),.diag_w0_bufn,.w0_state_debug,.diag_w0_addr,.diag_w0_native,
  .dma_axi_awvalid(memory.awvalid),.dma_axi_awready(memory.awready),
  .dma_axi_bvalid(memory.bvalid),.dma_axi_bready(memory.bready),.dma_axi_bresp(memory.bresp),
  .r0_tvalid(r0_valid),.r0_tready(r0_ready),.r0_tuser(r0_first),.r0_en(r0_request),
  .r0_frame_sequence_valid(r0_sequence_valid),.r0_frame_sequence(r0_sequence),.tx_init_done(1'b1),.init_fail(1'b0));
 integer clean=0,bad=0,aborts=0,acks=0,overflows=0,aw=0,bt=0,be=0,nt=0,nd=0,takes=0;
 integer expected_frame=0,read_index=0;
 integer trace_file,boundary_aw=0,injected_aw=0;reg normal_phase=0;
 reg aw_stalled=0,w_stalled=0;reg[29:0]held_aw;reg[7:0]held_len;
 reg[255:0]held_data;reg[31:0]held_strb;reg held_last;
 reg lastabort=0,lastack=0,lastbusy=0;
 always @(posedge pc_clk)if(rst_n)begin
  if(admission.abort_pending&&!admission.aborted&&slot_ready)$fatal(1,"slot reused before real abort ACK");
  if(admission.abort_pending&&wvalid)$fatal(1,"pixels admitted during abort");
  if(abort_toggle!=lastabort)aborts++;lastabort=abort_toggle;
  if(overflow)overflows++;
  if(overflow || abort_toggle!=lastabort || (pvalid&&pc_pixel_count>=5700&&pc_pixel_count<=6460))
   $fdisplay(trace_file,"%0t,PC,pixel=%0d,full=%b,gate=%h,input=%h,abort=%b,ack=%b",$time,pc_pixel_count,overflow,pc_gate_debug,w0_input_debug,abort_toggle,abort_ack);
  if(memory.u_ddr.g_w0_enabled.u_W0FIFO_VIDEO.O_W0_tready!==1'b1)$fatal(1,"fixed-ready contract changed");
 end
 always @(posedge ui_clk)if(rst_n)begin
  if(wdone)begin
   if(memory.u_ddr.g_w0_enabled.u_W0FIFO_VIDEO.abort_state!=0)$fatal(1,"commit during abort");
   if(memory.bvalid||memory.btimer!=0||memory.wactive)$fatal(1,"commit before BRESP drain");
   if(werror)bad++;else clean++;
  end
  if(abort_ack!=lastack)acks++;lastack=abort_ack;
  if(aw_stalled&&(!memory.awvalid||memory.awaddr!==held_aw||memory.awlen!==held_len))$fatal(1,"AW changed under backpressure");
  if(w_stalled&&(!memory.wvalid||memory.wdata!==held_data||memory.wstrb!==held_strb||memory.wlast!==held_last))$fatal(1,"W changed under backpressure");
  aw_stalled=memory.awvalid&&!memory.awready;held_aw=memory.awaddr;held_len=memory.awlen;
  w_stalled=memory.wvalid&&!memory.wready;held_data=memory.wdata;held_strb=memory.wstrb;held_last=memory.wlast;
  if(memory.awvalid&&memory.awready&&diag_w0_native[4])begin
   if(inject&&memory.aw_count%8==2)injected_aw++;
   if(normal_phase)begin
    if(memory.awaddr!==30'((aw/AW_PER_FRAME)*'h1000000+(aw%AW_PER_FRAME)*512))$fatal(1,"noncontiguous W0 AW n=%0d addr=%h",aw,memory.awaddr);
    if(aw%AW_PER_FRAME>=40&&aw%AW_PER_FRAME<55)boundary_aw++;
   end
   $fdisplay(trace_file,"%0t,AW,index=%0d,addr=%h,len=%0d,desc=%0d,native=%0d,state=%h,flags=%h",$time,aw,memory.awaddr,memory.awlen,nd,nt,w0_state_debug,diag_w0_native);aw++;
  end
  if(memory.bvalid&&memory.bready&&diag_w0_native[4])begin
   $fdisplay(trace_file,"%0t,B,index=%0d,resp=%b,desc=%0d,state=%h",$time,bt,memory.bresp,nd,w0_state_debug);bt++;if(memory.bresp)be++;
  end
  if(diag_w0_native[0])nt++;
  if(diag_w0_native[4]&&lastbusy&&!diag_w0_native[2])nd++;
  lastbusy=diag_w0_native[2];
 end
 function automatic [15:0] pixel565(input integer f,input integer i);
  pixel565={5'(i+f*3),6'(i/1280+f*7),5'(i*7+f)};
 endfunction
 function automatic [31:0] pixel32(input integer f,input integer i);
  reg [15:0] p;begin p=pixel565(f,i);pixel32={8'd0,p[15:11],p[15:13],p[10:5],p[10:9],p[4:0],p[4:2]};end
 endfunction
 always @(posedge pix_clk)if(rst_n && r0_valid && r0_ready)begin
  if(clean==0)$fatal(1,"R0 take without clean commit");
  if(!r0_sequence_valid || r0_data!==pixel32(expected_frame,read_index))
   $fatal(1,"R0 actual pixel mismatch i=%0d actual=%h expected=%h",read_index,r0_data,pixel32(expected_frame,read_index));
  if(r0_first!=(read_index==0)||r0_last!=(read_index%1280==1279))$fatal(1,"R0 framing");
  read_index++;takes++;
 end
 task cpu_read(input [11:0] a,output [31:0] v);
  begin
   @(negedge ui_clk);cpu_addr=a;cpu_rd=1;cpu_rsp_ready=0;
   do @(posedge ui_clk);while(!cpu_ready);
   @(negedge ui_clk);cpu_rd=0;
   wait(cpu_rsp);v=cpu_data;
   if($isunknown(v))$fatal(1,"unknown diagnostic word address=%h",a);
   repeat(3)begin @(negedge ui_clk);if(!cpu_rsp||cpu_data!==v)$fatal(1,"MMIO response changed under backpressure");end
   cpu_rsp_ready=1;@(negedge ui_clk);cpu_rsp_ready=0;
  end
 endtask
 reg [31:0] rv;reg [31:0] snap[0:3][0:25];integer snapshot_file,snapshot_index=0;
 task snapshot;
  begin
   cpu_read('h800,rv);if(rv!=32'h56444731)$fatal(1,"diagnostic ID");
   do cpu_read('h804,rv);while(rv[0]);
   if(rv!=2)$fatal(1,"snapshot not valid status=%h",rv);
   cpu_read('h80c,rv);if(rv!=15)$fatal(1,"incomplete ACK mask");
   cpu_read('h808,rv);
   $fdisplay(snapshot_file,"VDG SNAP=%08h STATUS=00000002 GEN=%08h ACK=0000000f TIMEOUT=00000000",snapshot_index,rv);
   for(integer d=0;d<4;d++)for(integer i=0;i<(d==0?11:d==1?26:d==2?15:9);i++)begin
    cpu_read(12'('h900+d*256+i*4),rv);snap[d][i]=rv;
    $fdisplay(snapshot_file,"VDG ADDR=%08h DATA=%08h",'h900+d*256+i*4,rv);
   end
   $fdisplay(snapshot_file,"VDG_END");snapshot_index++;
   // Each held bank remains immutable even while local clocks keep ticking.
   cpu_read('h900,rv);if(rv!==snap[0][0])$fatal(1,"snapshot changed during reads");
   if(snap[2][3]!=clean || snap[2][4]!=bad || snap[2][5]!=acks || snap[2][6]!=nt ||
      snap[2][7]!=aw || snap[2][8]!=bt || snap[2][9]!=be || snap[2][10]!=nd ||
      snap[1][7]!=overflows || snap[1][8]!=aborts || snap[3][3]!=takes)
    $fatal(1,"counter oracle mismatch clean=%0d bad=%0d abort=%0d ack=%0d overflow=%0d W0aw=%0d B=%0d Be=%0d native=%0d desc=%0d take=%0d",clean,bad,aborts,acks,overflows,aw,bt,be,nt,nd,takes);
  end
 endtask
 task reset_case;
  begin
   @(negedge pc_clk);rst_n=0;rx_valid=0;rx_error=0;stall_writes=0;inject=0;r0_request=0;r0_ready=0;
   repeat(20)@(negedge ui_clk);
   clean=0;bad=0;aborts=0;acks=0;overflows=0;aw=0;bt=0;be=0;nt=0;nd=0;takes=0;
   lastabort=0;lastack=0;lastbusy=0;read_index=0;
   aw_stalled=0;w_stalled=0;injected_aw=0;
   rst_n=1;repeat(40)@(negedge pc_clk);
  end
 endtask
 function automatic [31:0] crc_byte(input [31:0] old,input [7:0] v);
  reg [31:0] q;begin q=old^v;for(integer j=0;j<8;j++)q=(q>>1)^(q[0]?32'hedb88320:0);crc_byte=q;end
 endfunction
 reg [7:0] packet[0:1500];
 task send_packet(input integer f,input integer p,input bit corrupt);
  reg [31:0] crc;reg [15:0] v;integer bytes,body,total,iplen,udplen;
  begin
   bytes=(p==PACKETS-1)?PIXELS*2-p*PAYLOAD:PAYLOAD;
   body=62+bytes;total=body+4;iplen=48+bytes;udplen=28+bytes;
   for(integer i=0;i<total;i++)packet[i]=0;
   for(integer i=0;i<6;i++)packet[i]=255;
   packet[6]=2;packet[12]=8;packet[14]='h45;packet[16]=8'(iplen>>8);packet[17]=8'(iplen);packet[22]=64;packet[23]=17;
   packet[30]=169;packet[31]=254;packet[32]=82;packet[33]=2;
   packet[36]='h13;packet[37]='h88;packet[38]=8'(udplen>>8);packet[39]=8'(udplen);
   packet[42]="C";packet[43]="A";packet[44]="M";packet[45]="0";
   packet[46]=8'(f>>24);packet[47]=8'(f>>16);packet[48]=8'(f>>8);packet[49]=8'(f);
   packet[50]=8'(p>>8);packet[51]=8'(p);packet[52]=8'(PACKETS>>8);packet[53]=8'(PACKETS);
   packet[54]=8'(WIDTH>>8);packet[55]=8'(WIDTH);packet[56]=8'(HEIGHT>>8);packet[57]=8'(HEIGHT);packet[58]=1;
   packet[60]=8'(bytes>>8);packet[61]=8'(bytes);
   for(integer i=0;i<bytes/2;i++)begin v=pixel565(f,p*(PAYLOAD/2)+i);packet[62+i*2]=v[15:8];packet[63+i*2]=v[7:0];end
   crc='1;for(integer i=0;i<body;i++)crc=crc_byte(crc,packet[i]);crc=~crc;
   for(integer i=0;i<4;i++)packet[body+i]=crc[8*i+:8];
   if(corrupt)packet[100]=packet[100]^1;
   for(integer i=0;i<8;i++)begin @(negedge rx_clk);rx_valid=1;rx_data=i==7?'hd5:'h55;end
   for(integer i=0;i<total;i++)begin @(negedge rx_clk);rx_data=packet[i];end
   @(negedge rx_clk);rx_valid=0;
   // Actual sender uses a20us packet period, including the wire frame.
   repeat(2500-total-8)@(negedge rx_clk);
  end
 endtask
 task send_frame(input integer f,input integer missing,input integer corrupted);
  begin for(integer p=0;p<PACKETS;p++)if(p!=missing)send_packet(f,p,p==corrupted);
   repeat(4500)@(negedge pc_clk);end
 endtask
 task read_frame(input integer f);
  begin
   expected_frame=f;read_index=0;
   @(negedge pix_clk);r0_request=1;repeat(12)@(negedge pix_clk);r0_request=0;
   while(read_index<PIXELS)begin @(negedge pix_clk);r0_ready=(read_index%11!=3)||($time%3==0);end
   @(negedge pix_clk);r0_ready=0;
  end
 endtask
 integer fd;
 initial begin
  snapshot_file=$fopen("snapshots_uart.txt","w");
  trace_file=$fopen("boundary_transactions.csv","w");
  normal_phase=1;
  reset_case();send_frame(1,-1,-1);wait(clean==1);read_frame(1);snapshot();
  if(snap[0][3]!=PIXELS*2+PACKETS*74||snap[0][4]!=PACKETS||snap[1][16]!=PACKETS||snap[1][17]!=PIXELS||
     snap[1][3]!=1||snap[1][4]!=0||snap[1][5]!=1||snap[1][6]!=PIXELS||nt!=PIXELS/8||aw!=AW_PER_FRAME||bt!=AW_PER_FRAME||be!=0||takes!=PIXELS||nd!=20||boundary_aw!=15)
   $fatal(1,"normal coverage");
  $display("VIDEO_DIAG_NORMAL_PASS pixels=12800 packets=19 payload=1400 W0_native=1600 AXI_AW_B=100 descriptors=20 R0_take=12800 boundary_AW=15");
  send_frame(8,-1,-1);wait(clean==2);read_frame(8);snapshot();
  if(aw!=200||bt!=200||nt!=3200||takes!=25600||boundary_aw!=30||snap[2][13]!==32'h01000000||snap[3][7]!==32'd2)
   $fatal(1,"second bank or snapshot continuity");
  $display("VIDEO_DIAG_SECOND_FRAME_PASS bank=1 W0_address=01000000 sequence=2 total_R0_take=25600");
  normal_phase=0;
  reset_case();send_frame(2,3,-1);snapshot();
  if(clean||bad||aborts!=1||acks!=1||snap[1][4]==0||snap[0][10]!=0||snap[0][8]!=0)$fatal(1,"loss diagnosis");
  $display("VIDEO_DIAG_LOSS_PASS abort=%0d ack=%0d clean=%0d raw_FCS_bad=%0d",aborts,acks,clean,snap[0][8]);
  send_frame(3,-1,-1);wait(clean==1);read_frame(3);snapshot();
  if(aborts!=1||acks!=1||takes!=PIXELS)$fatal(1,"abort recovery");
  $display("VIDEO_DIAG_ABORT_RECOVERY_PASS clean=1 R0_take=12800");
  reset_case();send_frame(4,-1,3);snapshot();
  if(clean||aborts!=1||acks!=1||snap[0][8]!=1||snap[1][22]!=1||snap[1][4]==0)$fatal(1,"FCS diagnosis raw=%0d filtered=%0d",snap[0][8],snap[1][22]);
  $display("VIDEO_DIAG_FCS_PASS raw_bad=1 slot_filtered=1 parser_gap=1 abort_ack=1 clean=0");
  reset_case();stall_writes=1;
  fork
   send_frame(5,-1,-1);
   begin wait(overflows>0);repeat(20)@(negedge ui_clk);stall_writes=0;end
  join
  wait(acks==1);snapshot();
  if(clean||overflows==0||aborts!=1||acks!=1)$fatal(1,"overflow diagnosis");
  $display("VIDEO_DIAG_OVERFLOW_PASS overflow_cycles=%0d abort=1 ack=1 clean=0",overflows);
  send_frame(6,-1,-1);wait(clean==1);read_frame(6);snapshot();
  $display("VIDEO_DIAG_OVERFLOW_RECOVERY_PASS clean=1 R0_take=12800");
  reset_case();inject=1;send_frame(7,-1,-1);wait(bad==1);
  @(negedge pix_clk);r0_request=1;repeat(12)@(negedge pix_clk);r0_request=0;
  repeat(200)@(negedge pix_clk);snapshot();
  if(clean||bad!=1||be!=injected_aw||injected_aw==0||aw!=AW_PER_FRAME||bt!=AW_PER_FRAME||takes||snap[2][2]==0)
   $fatal(1,"BRESP diagnosis clean=%0d bad=%0d Be=%0d injectedAW=%0d take=%0d",clean,bad,be,injected_aw,takes);
  $display("VIDEO_DIAG_BRESP_PASS failed_frame=1 AXI_B_errors=%0d independently_injectedAW=%0d clean=0 R0_take=0",be,injected_aw);
  reset_case();@(negedge rx_clk);rx_run=0;cpu_read('h800,rv);
  // A read of the trigger during acquisition must not issue another request.
  cpu_read('h800,rv);cpu_read('h808,rv);
  if(rv!=0 || diag.request!==1)$fatal(1,"busy retrigger accepted");
  rx_run=1;do cpu_read('h804,rv);while(rv[0]);
  if(rv!=2)$fatal(1,"bounded late source did not complete");
  cpu_read('h808,rv);if(rv!=1)$fatal(1,"generation count after busy retrigger");
  $display("VIDEO_DIAG_BUSY_PASS rejected_retrigger=1 generation=1");
  // Missing source clock: no data is exposed; late ACK cannot become a PASS.
  reset_case();@(negedge rx_clk);rx_run=0;cpu_read('h800,rv);
  do cpu_read('h804,rv);while(rv[0]);
  if(rv!=4)$fatal(1,"missing-clock not FAIL");
  cpu_read('h80c,rv);if(rv!=14)$fatal(1,"wrong missing-clock mask %h",rv);
  cpu_read('h900,rv);if(rv!=0)$fatal(1,"partial bank leaked");
  rx_run=1;repeat(50)@(negedge ui_clk);cpu_read('h800,rv);cpu_read('h804,rv);
  if(rv!=4)$fatal(1,"late ACK accepted after timeout");
  cpu_read('h814,rv);if(rv!=1)$fatal(1,"timeout source identity lost after late ACK");
  $display("VIDEO_DIAG_TIMEOUT_PASS missing_rx_mask=1 invalid_reads_zero=1 late_ack_failstop=1");
  $display("VIDEO_DIAG_SUITE_PASS real_packet_FCS_admission_W0_AXI_DDR_R0_MMIO=1");
  $fclose(snapshot_file);
  $fclose(trace_file);
  fd=$fopen("tb_video_diag.done","w");$fdisplay(fd,"tb_video_diag_PASS");$fclose(fd);$finish;
 end
 initial begin #12000000;$fatal(1,"bounded watchdog W0=%h gate=%h clean=%0d bad=%0d abort=%0d ack=%0d",w0_state_debug,pc_gate_debug,clean,bad,aborts,acks);end
endmodule
