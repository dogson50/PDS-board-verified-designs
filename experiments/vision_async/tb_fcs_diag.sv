`timescale 1ns/1ps
module tb_fcs_diag;
 reg clk=0,rst_n=0,valid=0,error_in=0,flip_raw=0,flip_stage=0;
 reg [7:0] data=0;
 always #4 clk=~clk;
 wire [7:0] sd;
 wire sv,se,rg,sg,pg;
 wire [31:0] rb,sb,sm,rd;
 reg flip_stage_d=0;
 always @(posedge clk)flip_stage_d<=flip_stage;
 gmii_rx_stage stage(.clk,.rst_n,.data_in(data),.valid_in(valid),.error_in,
  .data_out(sd),.valid_out(sv),.error_out(se));
 gmii_fcs_monitor raw(.clk,.rst_n,.data(data^{7'd0,flip_raw}),.valid,.error(error_in),
  .good_count(),.bad_count(rb),.malformed_count(),.packet_good(rg));
 gmii_fcs_monitor staged(.clk,.rst_n,.data(sd^{7'd0,flip_stage_d}),.valid(sv),.error(se),
  .good_count(),.bad_count(sb),.malformed_count(sm),.packet_good(sg));
 gmii_fcs_pair_gate pair_gate(.clk,.rst_n,.raw_good(rg),.staged_good(sg),.packet_good(pg));
 reg prev=0;
 reg [31:0] rejected=0;
 always @(posedge clk)if(!rst_n)begin prev<=0;rejected<=0;end
 else begin prev<=sv;if(prev&&!sv&&!pg)rejected<=rejected+1;end
 reg read_en=0;
 reg [11:0] addr=0;
 vision_video_diag diag(.reset_n(rst_n),.recovered_rx_clk(clk),.pc_rx_clk(clk),
  .core_clk(clk),.pix_clk(clk),.npu_clk(clk),.rd_en(read_en),.rd_addr(addr),.rd_data(rd),
  .recovered_rx_valid(valid),.recovered_rx_error(error_in),.staged_valid(sv),.staged_packet_good(sg),
  .recovered_fcs_bad(rb),.staged_fcs_bad(sb),.staged_fcs_malformed(sm),
  .rx_filtered_packets(rejected),.slot_storage_drops(32'd0),.gmii_cdc_status(32'd0),
  .phy_status_ref(32'd0),.phy_delays_ref(32'd0),.pc_fcs_good_count(32'd0),
  .pc_fcs_bad_count(32'd0),.pc_fcs_malformed_count(32'd0),.mac_filtered_packets(32'd0),
  .mac_storage_drops(32'd0),.gated_fcs_bad(32'd0),.gated_fcs_malformed(32'd0),
  .pc_packet_count(32'd0),.pc_pixel_count(32'd0),.pc_header_reject_count(32'd0),
  .pc_active_frame_id(32'd0),.pc_gate_debug(32'd0),.w0_input_debug(32'd0),
  .pc_frame_start_pulse(1'b0),.pc_frame_done_pulse(1'b0),.pc_frame_bad_pulse(1'b0),
  .video_w0_tvalid(1'b0),.diag_w0_full(1'b0),.pc_w0_abort_toggle(1'b0),
  .pc_w0_abort_done_toggle(1'b0),.diag_w0_done(1'b0),.diag_w0_error(1'b0),
  .diag_w0_bufn(8'd0),.w0_state_debug(32'd0),.diag_w0_addr(32'd0),.diag_w0_native(8'd0),
  .dma_axi_awvalid(1'b0),.dma_axi_awready(1'b0),.dma_axi_bvalid(1'b0),
  .dma_axi_bready(1'b0),.dma_axi_bresp(2'd0),.r0_tvalid(1'b0),.r0_tready(1'b0),
  .r0_tuser(1'b0),.r0_en(1'b0),.r0_frame_sequence_valid(1'b0),.r0_frame_sequence(32'd0),
  .tx_init_done(1'b0),.init_fail(1'b0));
 function automatic [31:0] crc_byte(input [31:0] c,input [7:0] d);
  reg [31:0] t;
  t=c^d;
  for(integer i=0;i<8;i=i+1)t=t[0]?(t>>1)^32'hedb88320:t>>1;
  return t;
 endfunction
 task packet(input integer length,input integer mode);
  reg [31:0] crc;
  crc=32'hffffffff;
  for(integer i=0;i<length;i=i+1)crc=crc_byte(crc,8'(i*37));
  crc=~crc;
  for(integer i=0;i<length+12;i=i+1)begin
   @(negedge clk);valid=1;
   data=i<7?8'h55:i==7?8'hd5:i<length+8?8'((i-8)*37):8'(crc>>((i-length-8)*8));
   flip_raw=mode==1&&i==28;flip_stage=mode==2&&i==28;
  end
  @(negedge clk);valid=0;flip_raw=0;flip_stage=0;
  repeat(11)@(negedge clk);
 endtask
 task check_word(input [11:0] a,input [31:0] expected);
  addr=a;#1;
  if(rd!==expected)$fatal(1,"DIAG address=%03x actual=%08x expected=%08x",a,rd,expected);
 endtask
 task snap(input integer raw_bad,input integer stage_bad,input integer malformed,input integer filtered);
  @(negedge clk);addr=12'h800;read_en=1;
  @(negedge clk);read_en=0;
  repeat(16)@(negedge clk);
  check_word(12'h804,2);
  check_word(12'h918,stage_bad+malformed);
  check_word(12'h91c,raw_bad);check_word(12'h920,stage_bad);
  check_word(12'h924,malformed);check_word(12'ha58,filtered);
  $display("DIAG_CONTRACT raw_bad=%0d stage_bad=%0d malformed=%0d EOF_reject=%0d paired_reject=%0d",
   raw_bad,stage_bad,malformed,stage_bad+malformed,filtered);
 endtask
 initial begin
  repeat(8)@(negedge clk);rst_n=1;
  repeat(8)@(negedge clk);
  packet(60,0);snap(0,0,0,0);
  packet(60,1);snap(1,0,0,1);
  packet(60,2);snap(1,1,0,2);
  packet(20,0);snap(1,1,1,3);
  packet(60,0);snap(1,1,1,3);
  $display("FCS_DIAG_PASS real_monitor_snapshot_address_contract;no_board_qualification");
  $finish;
 end
 initial begin #100000;$fatal(1,"timeout");end
endmodule
