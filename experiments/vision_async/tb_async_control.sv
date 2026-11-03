`timescale 1ns/1ps
module tb_async_control;
 reg uclk=0,wclk=0,nclk=0,rst_n=0;
 always #4 uclk=~uclk;
 always #5 wclk=~wclk;
 always #10 nclk=~nclk;
 reg accept=0,pending=0,done=0,error=0,abort_ack=0,take=0,start=0,release_frame=0;
 reg [7:0] completed_bank=0;
 reg [31:0] network_id=0;
 wire available,valid,fault,latest_valid,display_owned;
 wire [7:0] bank,latest_bank,display_bank;
 wire [31:0] latest_id,stamp,base,id,source_stamp,source_network,time_gray,commits,reclaimed;
 integer frames=0,held_commits=0,fd;
 vision_async_banks #(.TICKS_PER_MS(20)) dut(.uclk,.urst_n(rst_n),.wclk,.wrst_n(rst_n),
  .nclk,.nrst_n(rst_n),.write_accept(accept),.write_pending(pending),.write_network_id(network_id),
  .write_available(available),.write_bank(bank),.frame_done(done),.frame_error(error),
  .frame_bank(completed_bank),.abort_done_toggle(abort_ack),.display_take(take),
  .latest_valid,.latest_bank,.latest_sequence(latest_id),.latest_stamp(stamp),
  .start,.release_frame,.frame_valid(valid),.frame_base(base),.frame_id(id),
  .frame_stamp(source_stamp),.frame_network_id(source_network),.fault,.time_gray,
  .commits,.reclaimed,.display_owned,.display_bank);
 always @(posedge uclk)if(rst_n)begin
  if(dut.write_reserved&&((display_owned&&bank==display_bank)||
      (dut.ustate==1&&bank==dut.offer_bank)))$fatal(1,"overlapping writer/reader ownership");
  if(fault)$fatal(1,"owner table fault");
 end
 task write_frame(input bit bad);
  reg [31:0] old_id;
  begin
   pending=1;wait(available);@(negedge wclk);network_id=network_id+1;accept=1;
   @(negedge wclk);accept=0;
   pending=0;
   repeat(12)@(negedge uclk);
   old_id=latest_id;completed_bank=bank;error=bad;done=1;
   @(negedge uclk);done=0;error=0;
   if(bad&&latest_id!=old_id)$fatal(1,"bad B response published");
   if(!bad)frames=frames+1;
  end
 endtask
 task scan;
  begin @(negedge uclk);take=1;@(negedge uclk);take=0;end
 endtask
 initial begin
  #100;rst_n=1;
  write_frame(0);scan();
  @(negedge nclk);start=1;wait(valid);
  if(id!=1||base!=0||source_network!=1)$fatal(1,"source descriptor mismatch");
  repeat(8)begin write_frame(0);scan();held_commits=held_commits+1;end
  if(id!=1||base!=0)$fatal(1,"leased descriptor changed");
  // All three roles occupied: replace pending complete data, never readers.
  write_frame(0);write_frame(0);
  if(!reclaimed)$fatal(1,"latest-wins reclaim not covered");
  scan();write_frame(1);
  wait(available);@(negedge wclk);accept=1;@(negedge wclk);accept=0;
  repeat(20)@(negedge uclk);
  if(available||!dut.write_reserved)$fatal(1,"partial frame released before drain ACK");
  abort_ack=~abort_ack;repeat(8)@(negedge uclk);
  write_frame(0);scan();
  @(negedge nclk);release_frame=1;wait(!valid);
  @(negedge nclk);release_frame=0;start=0;
  repeat(12)@(negedge nclk);
  start=1;wait(valid);
  if(id!=commits||id<=1)$fatal(1,"rearm consumed stale source");
  if(commits!=frames||held_commits!=8)$fatal(1,"coverage counts");
  $display("ASYNC_CONTROL_PASS commits=%0d commits_while_pinned=%0d reclaimed=%0d bad_B=1 abort=1 rearm=1 conflicts=0",commits,held_commits,reclaimed);
  fd=$fopen("qualification.done","w");$fwrite(fd,"PASS\n");$fclose(fd);$finish;
 end
 initial begin #1000000;$fatal(1,"control timeout");end
endmodule
