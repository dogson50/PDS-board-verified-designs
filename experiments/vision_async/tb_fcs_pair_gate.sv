`timescale 1ns/1ps
module tb_fcs_pair_gate;
 reg clk=0,mclk=0,rst_n=0,valid=0,raw_veto=0,stage_veto=0,camera_mode=0;
 reg [7:0] data=0;
 always #4 clk=~clk;
 always #5 mclk=~mclk;
 wire [7:0] staged_data,mac_data;
 wire staged_valid,staged_error,raw_good,staged_good,packet_good,mac_valid;
 wire [31:0] raw_bad,staged_bad,filtered,drops;
 integer received=0,packets=0;
 reg was_valid=0;
 gmii_rx_stage stage(.clk,.rst_n,.data_in(data),.valid_in(valid),.error_in(1'b0),
  .data_out(staged_data),.valid_out(staged_valid),.error_out(staged_error));
 gmii_fcs_monitor raw_crc(.clk,.rst_n,.data,.valid,.error(1'b0),
  .good_count(),.bad_count(raw_bad),.malformed_count(),.packet_good(raw_good));
 gmii_fcs_monitor staged_crc(.clk,.rst_n,.data(staged_data),.valid(staged_valid),.error(staged_error),
  .good_count(),.bad_count(staged_bad),.malformed_count(),.packet_good(staged_good));
 gmii_fcs_pair_gate gate(.clk,.rst_n,.raw_good(raw_good&&!raw_veto),
  .staged_good(staged_good&&!stage_veto),.packet_good);
 gmii_packet_slot_cdc #(.SLOT_ADDR_WIDTH(2)) slots(.rst_n,.rx_clk(clk),.mac_clk(mclk),
  .rx_data(staged_data),.rx_valid(staged_valid),.rx_error(staged_error),.rx_packet_good(packet_good),
  .mac_data,.mac_valid,.mac_error(),.filtered_packets(filtered),.status(),.storage_drop_count(drops));
 always @(posedge mclk)begin
  was_valid<=mac_valid;
  if(mac_valid)begin
   if(!camera_mode&&mac_data!=(received%72<7?8'h55:received%72==7?8'hd5:expected_byte(received%72-8)))
    $fatal(1,"accepted packet byte mismatch %0d",received);
   received=received+1;
  end
  if(was_valid&&!mac_valid)packets=packets+1;
 end
 wire pv,plast,pfirst,fs,fb,enable,can_start,abort_req;
 reg commit=0,abort_ack=0;
 integer commits=0,aborts=0,delay_ack=0;
 pc_video_udp_rx #(.LOCAL_IP(32'ha9fe5202),.H_ACTIVE(6),.V_ACTIVE(2),.MAX_PAYLOAD(8)) parser(
  .clk(mclk),.rst_n,.rx_data(mac_data),.rx_valid(mac_valid),.rx_error(1'b0),
  .w0_tvalid(pv),.w0_tlast(plast),.w0_tuser(pfirst),.frame_start_pulse(fs),.frame_bad_pulse(fb));
 pc_w0_admission #(.PREPARSER_FENCE(1)) admission(.clk(mclk),.rst_n,.frame_start(fs),.frame_bad(fb),
  .fifo_overflow(1'b0),.pixel_valid(pv),.pixel_last(plast),.commit_toggle(commit),
  .abort_done_toggle(abort_ack),.packet0_pending(1'b0),.pause_i(1'b0),
  .can_start_frame(can_start),.frame_enable(enable),.abort_toggle(abort_req));
 // Existing DMA abort/drain is separately qualified; this fixture supplies its ACK.
 always @(posedge mclk)if(rst_n&&camera_mode)begin
  if(pv&&plast&&enable)begin commits<=commits+1;commit<=~commit;end
  if(abort_req!=abort_ack)begin
   if(delay_ack==8)begin abort_ack<=abort_req;aborts<=aborts+1;delay_ack<=0;end
   else delay_ack<=delay_ack+1;
  end
 end
 reg [31:0] saved_fcs;
 function automatic [31:0] crc_byte(input [31:0] crc,input [7:0] value);
  reg [31:0] t;begin t=crc^value;
   for(integer i=0;i<8;i=i+1)t=t[0]?(t>>1)^32'hedb88320:t>>1;
   return t;
  end
 endfunction
 function automatic [7:0] expected_byte(input integer index);
  if(index<60)return 8'(index*37+11);
  return 8'(saved_fcs>>((index-60)*8));
 endfunction
 task byte_out(input [7:0] value);
  @(negedge clk);valid=1;data=value;
 endtask
 reg [7:0] cam[0:69];
 task cam_packet(input integer frame,input integer index,input bit reject);
  reg [31:0] c;begin
   for(integer i=0;i<70;i=i+1)cam[i]=0;
   cam[12]=8'h08;cam[14]=8'h45;cam[23]=8'h11;
   cam[30]=8'ha9;cam[31]=8'hfe;cam[32]=8'h52;cam[33]=8'h02;
   cam[36]=8'h13;cam[37]=8'h88;
   cam[42]="C";cam[43]="A";cam[44]="M";cam[45]="0";
   cam[49]=8'(frame);cam[51]=8'(index);cam[53]=3;
   cam[55]=6;cam[57]=2;cam[58]=1;cam[61]=8;
   for(integer i=62;i<70;i=i+1)cam[i]=8'(frame*43+index*8+i);
   raw_veto=reject;c=32'hffffffff;
   repeat(7)byte_out(8'h55);byte_out(8'hd5);
   for(integer i=0;i<70;i=i+1)begin byte_out(cam[i]);c=crc_byte(c,cam[i]);end
   c=~c;for(integer i=0;i<4;i=i+1)byte_out(8'(c>>(i*8)));
   @(negedge clk);valid=0;repeat(12)@(negedge clk);raw_veto=0;
   repeat(120)@(negedge mclk);
  end
 endtask
 task packet(input bit raw_reject,input bit stage_reject,input bit corrupt);
  reg [31:0] c;begin
   raw_veto=raw_reject;stage_veto=stage_reject;c=32'hffffffff;
   repeat(7)byte_out(8'h55);byte_out(8'hd5);
   for(integer i=0;i<60;i=i+1)begin byte_out(8'(i*37+11));c=crc_byte(c,data);end
   saved_fcs=~c;
   for(integer i=0;i<4;i=i+1)byte_out(8'(saved_fcs>>(i*8))^(corrupt&&i==0?8'h01:8'h00));
   @(negedge clk);valid=0;
   repeat(12)@(negedge clk);
   raw_veto=0;stage_veto=0;
   repeat(90)@(negedge mclk);
  end
 endtask
 initial begin
  repeat(8)@(negedge clk);rst_n=1;repeat(8)@(negedge clk);
  packet(0,0,0);if(packets!=1||filtered)$fatal(1,"normal packet rejected");
  packet(1,0,0);if(packets!=1||filtered!=1)$fatal(1,"raw-only veto leaked");
  packet(0,1,0);if(packets!=1||filtered!=2)$fatal(1,"staged-only veto leaked");
  packet(1,1,0);if(packets!=1||filtered!=3)$fatal(1,"double veto leaked");
  packet(0,0,1);if(packets!=1||filtered!=4||raw_bad!=1||staged_bad!=1)$fatal(1,"corrupt FCS leaked");
  packet(0,0,0);if(packets!=2||received!=144||drops)$fatal(1,"recovery failed");
  camera_mode=1;
  for(integer i=0;i<3;i=i+1)cam_packet(10,i,0);
  if(commits!=1)$fatal(1,"first complete CAM0 frame missing");
  for(integer i=0;i<3;i=i+1)cam_packet(11,i,i==1);
  if(commits!=1||aborts!=1)$fatal(1,"raw-vetoed partial CAM0 frame committed");
  for(integer i=0;i<3;i=i+1)cam_packet(12,i,0);
  if(commits!=2||aborts!=1||filtered!=5||drops)$fatal(1,"CAM0 recovery after abort failed");
  $display("FCS_PAIR_GATE_PASS good=2 vetoed=4 raw_only=1 staged_only=1 both=1 corrupt=1 bytes=144 CAM0_commits=2 CAM0_partial_rejected=1 abort_ack=1 storage_drops=0");
  $finish;
 end
 initial begin #100000;$fatal(1,"timeout");end
endmodule
