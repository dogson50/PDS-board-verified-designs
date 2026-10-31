`timescale 1ns/1ps
module tb_video_lease;
 reg uclk=0,nclk=0,pclk=0,urst_n=0,nrst_n=0,prst_n=0;
 always #4 uclk=~uclk;always #10 nclk=~nclk;always #7 pclk=~pclk;
 reg frame_done=0,frame_error=0;reg [7:0] frame_buf=0;
 wire pause,quiet,can_start,frame_enable,abort_toggle;
 wire [2:0] ring;
 reg start=0,release_frame=0,frame_start=0,frame_bad=0,overflow=0,pixel=0,tail=0;
 reg commit_toggle=0,abort_done_toggle=0,packet0_pending=0;
 wire fv,fault,busy;wire [31:0] base,id;
 integer completion_file,cycles=0;
 vision_video_lease #(.WAIT_LIMIT(2000)) dut(.uclk,.urst_n,.nclk,.nrst_n,.pclk,.prst_n,
  .frame_done,.frame_error,.frame_buf,.pause_parser(pause),.parser_quiet(quiet),
  .start,.release_frame,.frame_valid(fv),.frame_base(base),.frame_id(id),.fault,.busy);
 pc_w0_admission #(.PREPARSER_FENCE(1),.ENABLE_PAUSE(1)) admission(
  .clk(pclk),.rst_n(prst_n),.frame_start,.frame_bad,.fifo_overflow(overflow),.pixel_valid(pixel),.pixel_last(tail),
  .commit_toggle,.abort_done_toggle,.packet0_pending,.pause_i(pause),.quiet_o(quiet),
  .can_start_frame(can_start),.frame_enable,.abort_toggle,.write_ring(ring),.debug_word());
 always @(posedge uclk)begin cycles=cycles+1;if(cycles>20000)$fatal(1,"lease watchdog");end
 always @(posedge pclk)if(prst_n&&pause&&can_start)$fatal(1,"admission ignored pause");
 task automatic reset_all;
  begin
   urst_n=0;nrst_n=0;prst_n=0;start=0;release_frame=0;frame_done=0;frame_error=0;
   frame_start=0;frame_bad=0;overflow=0;pixel=0;tail=0;packet0_pending=0;
   commit_toggle=0;abort_done_toggle=0;
   repeat(8)@(negedge nclk);urst_n=1;nrst_n=1;prst_n=1;
   repeat(8)@(negedge nclk);
  end
 endtask
 task automatic begin_frame;
  begin
   wait(can_start);@(negedge pclk);frame_start=1;
   @(negedge pclk);frame_start=0;
   if(!frame_enable)$fatal(1,"frame was not accepted");
  end
 endtask
 task automatic end_pixels;
  begin
   @(negedge pclk);pixel=1;tail=1;
   @(negedge pclk);pixel=0;tail=0;
  end
 endtask
 task automatic commit_frame(input integer bank,input integer bad);
  begin
   @(negedge uclk);frame_buf=8'(bank);frame_error=1'(bad);frame_done=1;commit_toggle=~commit_toggle;
   @(negedge uclk);frame_done=0;frame_error=0;
  end
 endtask
 task automatic finish_lease;
  begin
   @(negedge nclk);release_frame=1;wait(!fv);
   @(negedge nclk);release_frame=0;start=0;wait(!pause);repeat(8)@(negedge nclk);
   if(fault)$fatal(1,"unexpected lease fault");
  end
 endtask
 initial begin
  reset_all();begin_frame();end_pixels();commit_frame(0,0);
  // Request while the next frame is being written: old frame must not be
  // leased until that frame's last B/real commit has completed.
  begin_frame();@(negedge nclk);start=1;wait(pause);
  repeat(16)@(negedge nclk);if(fv||quiet)$fatal(1,"partial frame granted");
  end_pixels();repeat(16)@(negedge nclk);if(fv||quiet)$fatal(1,"pixels mistaken for BRESP fence");
  commit_frame(1,0);wait(fv);@(negedge nclk);
  if(base!=32'h01000000||id!=2)$fatal(1,"lease metadata");
  repeat(24)@(negedge nclk);if(!pause||can_start||base!=32'h01000000||id!=2)$fatal(1,"ownership not held");
  finish_lease();$display("LEASE_DELAYED_B_PASS id=2");
  // An erroneous completed frame is never offered. Resume capture and use
  // the following good completion, rather than a stale cached buffer.
  begin_frame();end_pixels();commit_frame(2,1);
  @(negedge nclk);start=1;repeat(16)@(negedge nclk);if(fv)$fatal(1,"bad frame offered");
  begin_frame();end_pixels();commit_frame(0,0);wait(fv);@(negedge nclk);
  if(base!=0||id!=4)$fatal(1,"second fresh frame metadata");
  finish_lease();$display("LEASE_TWO_FRAME_AND_BRESP_REJECTION_PASS id=4");
  // Incomplete frame abort must wait for its actual drain/FIFO reset ACK.
  begin_frame();end_pixels();commit_frame(1,0);
  begin_frame();@(negedge nclk);start=1;wait(pause);
  @(negedge pclk);frame_bad=1;@(negedge pclk);frame_bad=0;
  repeat(16)@(negedge nclk);if(fv||quiet)$fatal(1,"abort ACK bypassed");
  @(negedge uclk);abort_done_toggle=~abort_done_toggle;
  wait(fv);@(negedge nclk);if(id!=5)$fatal(1,"abort changed completed data identity");
  finish_lease();$display("LEASE_ABORT_ACK_PASS");
  // NPU reset during a lease cannot silently unfreeze its source buffer.
  begin_frame();end_pixels();commit_frame(1,0);@(negedge nclk);start=1;wait(fv);
  @(negedge nclk);nrst_n=0;repeat(16)@(negedge uclk);
  if(!pause||!dut.fault_ui)$fatal(1,"NPU reset released live ownership");
  nrst_n=1;repeat(8)@(negedge nclk);if(!fault)$fatal(1,"fault not propagated");
  $display("LEASE_RESET_FAIL_CLOSED_PASS");
  reset_all();@(negedge nclk);start=1;wait(fault);
  if(fv||!pause)$fatal(1,"timeout did not fail closed");
  $display("LEASE_TIMEOUT_PASS");
  $display("VIDEO_LEASE_SUITE_PASS");
  completion_file=$fopen("qualification.done","w");$fdisplay(completion_file,"VIDEO_LEASE_SUITE_PASS");$fclose(completion_file);
  $finish;
 end
endmodule
