`timescale 1ns/1ps
module tb_write_bridge;
 reg clock=0,ui_clk=0;always #10 clock=~clock;always #4 ui_clk=~ui_clk;
 reg reset=1,rst_n=0,wr_cmd=0,wr_valid=0,wr_last=0,wr_rsp_ready=0;
 reg[31:0]wr_addr=0;reg[8:0]wr_words=0;reg[127:0]wr_data=0;
 wire wr_cmd_ready,wr_ready,wr_rsp_valid,wr_rsp_error,p_valid,p_ready,p_fence,p_flush,ack_valid,ack_error,ack_ready,protocol_error;
 wire[7:0]p_epoch,ack_epoch;wire[1:0]p_owner;wire[31:0]p_addr,p_strb;wire[255:0]p_data;
 vision_write_bridge dut(.*);
 wire nw_req_o,nw_grant_i,nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i;
 wire[31:0]nw_addr_o,nw_strb_o;wire[15:0]nw_beats_o;wire[255:0]nw_data_o;
 wire writer_error;wire[31:0]packets,bursts,retired,fences,overlap,credit;
 p125_mirror_writeback writer(.clk(clock),.rst_n(!reset),.ui_clk(ui_clk),.ui_rst_n(rst_n),
  .s_valid(p_valid),.s_ready(p_ready),.s_fence(p_fence),.s_flush(p_flush),.s_epoch(p_epoch),.s_owner(p_owner),.s_addr(p_addr),.s_data(p_data),.s_strb(p_strb),
  .m_valid(ack_valid),.m_ready(ack_ready),.m_epoch(ack_epoch),.m_error(ack_error),
  .nw_req(nw_req_o),.nw_grant(nw_grant_i),.nw_addr(nw_addr_o),.nw_beats(nw_beats_o),.nw_data(nw_data_o),.nw_strb(nw_strb_o),
  .nw_take(nw_take_i),.nw_done(nw_done_i),.nw_error(nw_error_i),.nw_pending_b(nw_pending_b_i),.protocol_error(writer_error),
  .ui_packets(packets),.ui_bursts(bursts),.ui_retired_packets(retired),.ui_fences(fences),.ui_fill_drain_overlap(overlap),.ui_credit_wait(credit));
 reg inject_write_error=0;
 shared_dma_fixture #(.DELAY(53)) ram(.clk(ui_clk),.rst_n(rst_n),.inject_read_error(1'b0),.inject_write_error(inject_write_error),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),.c1_ready(),.c1_done(),.c1_error(),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),.c2_ready(),.c2_done(),.c2_error(),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),.cr_data(),.cr_valid(),.cr_last(),
  .nw_req_o(nw_req_o),.nw_grant_i(nw_grant_i),.nw_addr_o(nw_addr_o),.nw_beats_o(nw_beats_o),.nw_data_o(nw_data_o),.nw_strb_o(nw_strb_o),
  .nw_take_i(nw_take_i),.nw_done_i(nw_done_i),.nw_error_i(nw_error_i),.nw_pending_b_i(nw_pending_b_i),
  .nr_req_o(1'b0),.nr_grant_i(),.nr_addr_o(32'd0),.nr_beats_o(16'd0),.nr_data_i(),.nr_valid_i(),.nr_done_i(),.nr_error_i());
 integer checks=0,commands=0,donefile,tick_count=0;
 reg[127:0]held;bit stalled=0;
 always@(posedge clock)if(!reset)begin
  if(stalled&&(!wr_valid||wr_data!==held))$fatal(1,"VISION_LOGICAL_WDATA_STABILITY");
  stalled=wr_valid&&!wr_ready;held=wr_data;
  if(wr_rsp_valid&&(ram.wactive||ram.bvalid||ram.btimer!=0||nw_pending_b_i||ram.aw_count!=ram.b_count))$fatal(1,"VISION_RESPONSE_BEFORE_REAL_B");
 end else stalled=0;
 task tick;begin @(posedge clock);#1;tick_count=tick_count+1;end endtask
 task initialize;begin
  reset=1;rst_n=0;wr_cmd=0;wr_valid=0;wr_rsp_ready=0;repeat(8)tick();
  @(negedge clock);reset=0;rst_n=1;repeat(8)tick();
 end endtask
 function automatic[127:0]pattern(input integer a);
  reg[127:0]v;begin for(integer i=0;i<16;i=i+1)v[i*8+:8]=8'((a+i)*37+11);pattern=v;end
 endfunction
 task command(input integer address,count,expect_error);
  integer sent,limit;reg[127:0]v;begin
   while(!wr_cmd_ready)tick();@(negedge clock);wr_addr=address;wr_words=9'(count);wr_cmd=1;tick();@(negedge clock);wr_cmd=0;sent=0;limit=tick_count+20000;
   while(sent<count)begin
    wr_valid=tick_count%5!=0;wr_data=pattern(address+sent*16);wr_last=sent+1==count;
    // A producer keeps valid and payload stable until the accepting edge.
    while(wr_valid&&!wr_ready)begin tick();if(tick_count>limit)$fatal(1,"VISION_WRITE_TIMEOUT");@(negedge clock);end
    if(wr_valid)begin tick();sent=sent+1;end else tick();@(negedge clock);
   end
   wr_valid=0;wr_rsp_ready=0;repeat(7)tick();
   while(!wr_rsp_valid)begin tick();if(tick_count>limit)$fatal(1,"VISION_RESPONSE_TIMEOUT");end
   repeat(4)begin if(!wr_rsp_valid||wr_rsp_error!=expect_error)$fatal(1,"VISION_RESPONSE_STABILITY");tick();end
   @(negedge clock);wr_rsp_ready=1;tick();@(negedge clock);wr_rsp_ready=0;
   if(!expect_error)for(integer k=0;k<count;k=k+1)begin
    v=pattern(address+k*16);for(integer b=0;b<16;b=b+1)begin
     if(ram.mem[address+k*16+b]!==v[b*8+:8])$fatal(1,"VISION_DDR_BYTES addr=%h",address+k*16+b);checks=checks+1;
    end
   end
   commands=commands+1;
  end
 endtask
 initial begin
  for(integer i=0;i<65536;i=i+1)ram.mem[i]=8'ha5;
  initialize();command('h1010,1,0);command('h2ff0,1,0);command('h3000,256,0);command('h5000,255,0);command('h6010,255,0);
  if(ram.mem['h100f]!==8'ha5||ram.mem['h1020]!==8'ha5||ram.mem['h2fef]!==8'ha5||ram.mem['h5ff0]!==8'ha5||ram.mem['h600f]!==8'ha5||ram.mem['h7000]!==8'ha5)$fatal(1,"VISION_GUARD_OR_HALF_MASK");
  if(writer_error||protocol_error)$fatal(1,"VISION_UNEXPECTED_PROTOCOL_ERROR");
  $display("VISION_WRITE_NORMAL_PASS commands=%0d checked_bytes=%0d AW=%0d B=%0d packets=%0d fences=%0d",commands,checks,ram.aw_count,ram.b_count,packets,fences);
  initialize();inject_write_error=1;command('h8000,4,1);if(!protocol_error)$fatal(1,"VISION_BRESP_NOT_STICKY");
  $display("VISION_WRITE_BRESP_PASS");
  inject_write_error=0;initialize();command('h9010,3,0);
  if(writer_error||protocol_error)$fatal(1,"VISION_RESET_RECOVERY_ERROR");
  $display("VISION_WRITE_BRIDGE_PASS checked_bytes=%0d commands=%0d",checks,commands);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"VISION_WRITE_BRIDGE_PASS");$fclose(donefile);$finish;
 end
 initial begin #10000000;$fatal(1,"VISION_WRITE_GLOBAL_TIMEOUT");end
endmodule
