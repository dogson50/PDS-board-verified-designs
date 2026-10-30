`timescale 1ns/1ps
module tb_rearm;
 reg clock=0,ui_clk=0;always #10 clock=~clock;always #4 ui_clk=~ui_clk;
 reg external_n=0,request=0,frame_done=0,results_acked=0,irq_pending=0;
 reg wr_cmd=0,wr_valid=0,wr_last=0,wr_rsp_ready=0;
 reg[31:0]wr_addr=0;reg[8:0]wr_words=0;reg[127:0]wr_data=0;
 wire wr_cmd_ready,wr_ready,wr_rsp_valid,wr_rsp_error,p_valid,p_ready,p_fence,p_flush,ack_valid,ack_error,ack_ready,protocol_error;
 wire[7:0]p_epoch,ack_epoch;wire[1:0]p_owner;wire[31:0]p_addr,p_strb;wire[255:0]p_data;
 wire data_n,data_ui,quiesce,complete,rejected,fault;
 wire[31:0]generation;
 wire reset=!data_n;
 wire nw_req_o,nw_grant_i,nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i;
 wire[31:0]nw_addr_o,nw_strb_o;wire[15:0]nw_beats_o;wire[255:0]nw_data_o;
 wire writer_error;wire[31:0]packets,bursts,retired,fences,overlap,credit;
 reg hold_ui=0;
 wire idle_n=wr_cmd_ready&&!ack_valid&&!wr_cmd&&!wr_valid;
 wire idle_ui=writer.empty&&!writer.qv&&!nw_req_o&&!nw_pending_b_i&&!hold_ui;
 vision_frame_rearm #(.TIMEOUT_CYCLES(256)) lifecycle(
  .nclk(clock),.nrst_n(external_n),.uclk(ui_clk),.urst_n(external_n),
  .request(request),.frame_done(frame_done),.results_acked(results_acked),.irq_pending(irq_pending),
  .error_i(protocol_error),.idle_n(idle_n),.idle_ui(idle_ui),.quiesce(quiesce),
  .data_nrst_n(data_n),.data_urst_n(data_ui),.complete(complete),.rejected(rejected),.fault(fault),.generation(generation));
 vision_write_bridge bridge(.*);
 p125_mirror_writeback writer(.clk(clock),.rst_n(data_n),.ui_clk(ui_clk),.ui_rst_n(data_ui),
  .s_valid(p_valid),.s_ready(p_ready),.s_fence(p_fence),.s_flush(p_flush),.s_epoch(p_epoch),.s_owner(p_owner),.s_addr(p_addr),.s_data(p_data),.s_strb(p_strb),
  .m_valid(ack_valid),.m_ready(ack_ready),.m_epoch(ack_epoch),.m_error(ack_error),
  .nw_req(nw_req_o),.nw_grant(nw_grant_i),.nw_addr(nw_addr_o),.nw_beats(nw_beats_o),.nw_data(nw_data_o),.nw_strb(nw_strb_o),
  .nw_take(nw_take_i),.nw_done(nw_done_i),.nw_error(nw_error_i),.nw_pending_b(nw_pending_b_i),.protocol_error(writer_error),
  .ui_packets(packets),.ui_bursts(bursts),.ui_retired_packets(retired),.ui_fences(fences),.ui_fill_drain_overlap(overlap),.ui_credit_wait(credit));
 shared_dma_fixture #(.DELAY(53)) ram(.clk(ui_clk),.rst_n(external_n),.inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),.c1_ready(),.c1_done(),.c1_error(),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),.c2_ready(),.c2_done(),.c2_error(),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),.cr_data(),.cr_valid(),.cr_last(),
  .nw_req_o(nw_req_o),.nw_grant_i(nw_grant_i),.nw_addr_o(nw_addr_o),.nw_beats_o(nw_beats_o),.nw_data_o(nw_data_o),.nw_strb_o(nw_strb_o),
  .nw_take_i(nw_take_i),.nw_done_i(nw_done_i),.nw_error_i(nw_error_i),.nw_pending_b_i(nw_pending_b_i),
  .nr_req_o(1'b0),.nr_grant_i(),.nr_addr_o(32'd0),.nr_beats_o(16'd0),.nr_data_i(),.nr_valid_i(),.nr_done_i(),.nr_error_i());
 integer checks=0,rearms=0,donefile,n_resets=0,ui_resets=0;
 reg old_n=1,old_ui=1;
 always@(posedge clock)if(external_n)begin
  if(old_n&&!data_n)n_resets=n_resets+1;old_n=data_n;
  if(!data_n&&(ram.wactive||ram.bvalid||ram.btimer!=0||nw_pending_b_i||ram.aw_count!=ram.b_count))$fatal(1,"REARM_DROPPED_DDR_B");
  if(complete)rearms=rearms+1;
 end else old_n=1;
 always@(posedge ui_clk)if(external_n)begin
  if(old_ui&&!data_ui)ui_resets=ui_resets+1;old_ui=data_ui;
  if(!data_ui&&(ram.wactive||ram.bvalid||ram.btimer!=0||nw_pending_b_i))$fatal(1,"REARM_UI_RESET_BUSY");
 end else old_ui=1;
 task tick;begin @(posedge clock);#1;end endtask
 task initialize;begin
  @(negedge clock);external_n=0;request=0;frame_done=0;results_acked=0;irq_pending=0;hold_ui=0;
  wr_cmd=0;wr_valid=0;wr_rsp_ready=0;repeat(8)tick();
  @(negedge clock);external_n=1;repeat(8)tick();
 end endtask
 task pulse_request;begin
  @(negedge clock);request=1;tick();@(negedge clock);request=0;
 end endtask
 function automatic[127:0]pattern(input integer address,frame);
  reg[127:0]v;begin for(integer i=0;i<16;i=i+1)v[i*8+:8]=8'((address+i)*37+frame*19);pattern=v;end
 endfunction
 task send_frame(input integer frame);
  integer sent;reg[127:0]expected;begin
   @(negedge clock);frame_done=0;results_acked=0;wr_addr='h1000;wr_words=16;wr_cmd=1;
   while(!wr_cmd_ready)tick();tick();@(negedge clock);wr_cmd=0;
   for(sent=0;sent<16;sent=sent+1)begin
    wr_valid=1;wr_data=pattern('h1000+sent*16,frame);wr_last=sent==15;
    @(posedge clock);while(!wr_ready)@(posedge clock);
    @(negedge clock);
   end
   wr_valid=0;frame_done=1;results_acked=1;
   pulse_request();if(!quiesce)$fatal(1,"REARM_NOT_QUIESCED");
   // A completed logical producer still owes Fence/ACK/final B retirement.
   repeat(8)begin tick();if(!data_n||!data_ui||complete)$fatal(1,"REARM_EARLY_RESET");end
   while(!wr_rsp_valid)tick();
   if(wr_rsp_error||protocol_error||writer_error)$fatal(1,"REARM_WRITE_ERROR");
   repeat(7)begin tick();if(!wr_rsp_valid||!data_n)$fatal(1,"REARM_RESPONSE_LOST");end
   @(negedge clock);wr_rsp_ready=1;tick();@(negedge clock);wr_rsp_ready=0;
   while(!complete)begin tick();if(fault)$fatal(1,"REARM_UNEXPECTED_TIMEOUT");end
   if(generation!=frame||quiesce||!data_n||!data_ui||ram.aw_count!=ram.b_count)$fatal(1,"REARM_GENERATION_OR_RELEASE");
   repeat(12)tick();
   if(ack_valid||wr_rsp_valid||nw_req_o||protocol_error||writer_error)$fatal(1,"REARM_STALE_RESPONSE");
   for(integer word=0;word<16;word=word+1)begin
    expected=pattern('h1000+word*16,frame);
    for(integer b=0;b<16;b=b+1)begin
     if(ram.mem['h1000+word*16+b]!==expected[b*8+:8])$fatal(1,"REARM_DDR_PERSISTENCE");checks=checks+1;
    end
   end
  end
 endtask
 initial begin
  for(integer i=0;i<65536;i=i+1)ram.mem[i]=8'ha5;
  initialize();pulse_request();if(!rejected||quiesce)$fatal(1,"REARM_EARLY_COMMAND_ACCEPTED");
  frame_done=1;results_acked=1;irq_pending=1;
  pulse_request();if(!rejected||quiesce)$fatal(1,"REARM_UNACKED_IRQ_ACCEPTED");irq_pending=0;
  send_frame(1);send_frame(2);
  if(n_resets!=2||ui_resets!=2||ram.aw_count!=2||ram.b_count!=2)$fatal(1,"REARM_DUPLICATE_RESET_OR_WRITE");
  $display("CLOSURE_REARM_DATA_PASS generations=2 bytes=%0d AW=%0d B=%0d",checks,ram.aw_count,ram.b_count);
  pulse_request();if(!rejected||quiesce)$fatal(1,"REARM_DUPLICATE_FRAME_ACCEPTED");
  // Real DDR is idle, but a separate UI owner has not released its credit.
  @(negedge clock);frame_done=0;tick();@(negedge clock);frame_done=1;
  hold_ui=1;pulse_request();repeat(40)tick();
  if(!data_n||!data_ui||complete||fault)$fatal(1,"REARM_UI_DRAIN_NOT_WAITED");
  hold_ui=0;while(!complete)begin tick();if(fault)$fatal(1,"REARM_DRAIN_RELEASE_FAILED");end
  if(generation!=3)$fatal(1,"REARM_DRAIN_GENERATION");
  @(negedge clock);frame_done=0;tick();@(negedge clock);frame_done=1;
  hold_ui=1;pulse_request();while(!fault)tick();
  if(complete||!quiesce||!data_n||!data_ui||generation!=3)$fatal(1,"REARM_TIMEOUT_NOT_FAIL_CLOSED");
  repeat(20)tick();if(complete||!fault)$fatal(1,"REARM_TIMEOUT_AUTO_RESUMED");
  initialize();repeat(10)tick();if(fault||quiesce||generation!=0)$fatal(1,"REARM_EXTERNAL_RESET_RECOVERY");
  $display("CLOSURE_REARM_PASS generations=3 bytes=%0d negative_cases=4",checks);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"CLOSURE_REARM_PASS");$fclose(donefile);$finish;
 end
 initial begin #2000000;$fatal(1,"REARM_GLOBAL_TIMEOUT");end
endmodule
