`timescale 1ns/1ps
module tb_packet;
 reg rst_n=0,rx_clk=0,mac_clk=0;
 always #3.6 rx_clk=~rx_clk;
 always #4 mac_clk=~mac_clk;
 reg[7:0]rx_data=0;
 reg rx_valid=0,rx_error=0,rx_packet_good=0;
 wire[7:0]mac_data;
 wire mac_valid,mac_error;
 wire[31:0]filtered_packets,status,storage_drop_count;
 gmii_packet_slot_cdc #(.SLOT_ADDR_WIDTH(2),.BYTE_ADDR_WIDTH(6),.INTER_PACKET_GAP(20)) dut(.*);
 reg[7:0]expected[0:4095];
 integer produced=0,consumed=0,commits=0,releases=0,full_waits=0,donefile;
 reg[2:0]last_w=0,last_r=0;
 time committed_at[0:3];
 always@(posedge rx_clk)if(dut.rx_rst_n)begin
  if(!$onehot0(dut.wptr_gray^last_w))$fatal(1,"packet write Gray transition");last_w=dut.wptr_gray;
  if(dut.publish)begin commits++;committed_at[dut.wptr_bin[1:0]]=$time;end
 end
 always@(posedge mac_clk)if(dut.mac_rst_n)begin
  if(!$onehot0(dut.rptr_gray^last_r))$fatal(1,"packet read Gray transition");
  if(dut.rptr_gray!=last_r)releases++;last_r=dut.rptr_gray;
  if(mac_valid)begin
   if(mac_error||consumed>=produced||mac_data!==expected[consumed])$fatal(1,"packet data/order mismatch byte=%0d",consumed);
   if($time-committed_at[dut.rptr_bin[1:0]]<16)$fatal(1,"slot consumed before pointer synchronization");
   consumed++;
  end
 end
 task send_packet(input integer index,input integer bytes,input bit good);
  begin
   while(dut.full)begin @(negedge rx_clk);full_waits++;end
   for(integer b=0;b<bytes;b++)begin
    @(negedge rx_clk);rx_valid=1;rx_data=8'(index*17+b);rx_error=0;rx_packet_good=0;
    if(good)begin expected[produced]=rx_data;produced++;end
   end
   @(negedge rx_clk);rx_valid=0;rx_packet_good=good;
   repeat(2)@(negedge rx_clk);rx_packet_good=0;
  end
 endtask
 initial begin
  repeat(6)@(negedge rx_clk);rst_n=1;repeat(12)@(negedge rx_clk);
  for(integer p=0;p<48;p++)send_packet(p,16+p%24,p%7!=0);
  wait(consumed==produced);repeat(100)@(negedge mac_clk);
  if(commits!=48||releases!=48||filtered_packets!=7||storage_drop_count||full_waits==0||!dut.empty)$fatal(1,"packet coverage commits=%0d releases=%0d filtered=%0d fullwait=%0d",commits,releases,filtered_packets,full_waits);
  // Reset cancels an unpublished partial packet in both domains.
  @(negedge rx_clk);rx_valid=1;rx_data=8'hc1;repeat(8)@(negedge rx_clk);
  rst_n=0;rx_valid=0;repeat(8)@(negedge rx_clk);rst_n=1;
  repeat(40)@(negedge mac_clk);if(mac_valid||!dut.empty)$fatal(1,"stale slot after reset");
  $display("CLOSURE_PACKET_PASS packets=48 bytes=%0d filtered=7 ownership=1 reset_partial=1 full_waits=%0d",consumed,full_waits);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"CLOSURE_PACKET_PASS");$fclose(donefile);$finish;
 end
 initial begin #100000;$fatal(1,"packet timeout");end
endmodule
