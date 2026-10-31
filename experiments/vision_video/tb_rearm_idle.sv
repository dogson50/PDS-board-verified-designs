`timescale 1ns/1ps
module tb_rearm_idle;
 `define RESET_EMPTY(cdc) ((cdc.count_q==0)&&!cdc.read_pending_q&&!cdc.fifo_valid&&cdc.fifo_empty&&(cdc.u_fifo.wr_bin==0)&&(cdc.u_fifo.rd_bin==0))
 reg nclk=0,uclk=0;always #10 nclk=~nclk;always #4 uclk=~uclk;
 reg ext=0,start=0,request=0,frame_done=0,started=0;
 reg[1:0]ui_go=0;
 wire life_n,life_ui,complete,rejected,fault,quiesce;
 wire[31:0]generation;
 always@(posedge nclk)if(!ext||!life_n)started<=0;else if(start)started<=1;
 always@(posedge uclk)if(!ext)ui_go<=0;else ui_go<={ui_go[0],started};
 wire run_n=ext&&started&&life_n,run_ui=ext&&ui_go[1]&&life_ui;
 reg[5:0]cmd=0,take=0;wire[5:0]cmd_ready,rv,rl,re;
 reg[5:0][31:0]addr=0;reg[5:0][15:0]bytes=0;reg[5:0][2:0]blocks=0;
 wire[5:0][255:0]rd;wire[5:0][31:0]keep;
 wire read_n,read_ui,write_n,write_ui;
 wire nr_req_o,nr_grant_i,nr_valid_i,nr_done_i,nr_error_i;
 wire[31:0]nr_addr_o;wire[15:0]nr_beats_o;wire[255:0]nr_data_i;
 p125_unified_tagged_read_engine reader(.clk(nclk),.rst_n(run_n),.ui_clk(uclk),.ui_rst_n(run_ui),
  .s_cmd(cmd),.s_cmd_ready(cmd_ready),.s_addr(addr),.s_bytes(bytes),.s_blocks(blocks),.s_wide(6'd1),.s_quad(6'd0),
  .s_valid(rv),.s_ready(take),.s_data(rd),.s_keep(keep),.s_last(rl),.s_error(re),
  .nr_req(nr_req_o),.nr_grant(nr_grant_i),.nr_addr(nr_addr_o),.nr_beats(nr_beats_o),
  .nr_data(nr_data_i),.nr_valid(nr_valid_i),.nr_done(nr_done_i),.nr_error(nr_error_i),
  .idle_n_o(read_n),.idle_ui_o(read_ui));
 reg sv=0,sf=0,flush=0,mready=0;wire sr,mv,me;
 reg[7:0]epoch=0;reg[255:0]wd=0;wire[7:0]mepoch;
 wire nw_req_o,nw_grant_i,nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i,writer_error;
 wire[31:0]nw_addr_o,nw_strb_o;wire[15:0]nw_beats_o;wire[255:0]nw_data_o;
 p125_mirror_writeback writer(.clk(nclk),.rst_n(run_n),.ui_clk(uclk),.ui_rst_n(run_ui),
  .s_valid(sv),.s_ready(sr),.s_fence(sf),.s_flush(flush),.s_epoch(epoch),.s_owner(2'd0),
  .s_addr(32'h10001000),.s_data(wd),.s_strb(32'hffffffff),
  .m_valid(mv),.m_ready(mready),.m_epoch(mepoch),.m_error(me),
  .nw_req(nw_req_o),.nw_grant(nw_grant_i),.nw_addr(nw_addr_o),.nw_beats(nw_beats_o),
  .nw_data(nw_data_o),.nw_strb(nw_strb_o),.nw_take(nw_take_i),.nw_done(nw_done_i),
  .nw_error(nw_error_i),.nw_pending_b(nw_pending_b_i),.protocol_error(writer_error),
  .ui_packets(),.ui_bursts(),.ui_retired_packets(),.ui_fences(),.ui_fill_drain_overlap(),.ui_credit_wait(),
  .idle_n_o(write_n),.idle_ui_o(write_ui));
 wire local_idle=read_n&&write_n&&!sv&&!cmd&&!(|rv)&&!mv;
 wire native_idle=read_ui&&write_ui&&!nw_pending_b_i&&!nw_req_o&&!nr_req_o;
 wire[5:0]reset_rx_empty;
 for(genvar i=0;i<6;i=i+1)begin:check_reset_rx
  assign reset_rx_empty[i]=`RESET_EMPTY(reader.clients[i].response_cdc);
 end
 wire reset_queues_empty=`RESET_EMPTY(reader.command_cdc)&&
  `RESET_EMPTY(writer.packets)&&`RESET_EMPTY(writer.acknowledgments)&&(&reset_rx_empty);
 vision_frame_rearm #(.TIMEOUT_CYCLES(512)) lifecycle(.nclk,.nrst_n(ext),.uclk,.urst_n(ext),
  .request,.frame_done,.results_acked(1'b1),.irq_pending(1'b0),.error_i(writer_error),
  .idle_n(local_idle),.idle_ui(native_idle),.quiesce,.data_nrst_n(life_n),.data_urst_n(life_ui),
  .complete,.rejected,.fault,.generation);
 shared_dma_fixture #(.DELAY(53)) ram(.clk(uclk),.rst_n(ext),.inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
  .c1_addr(32'd0),.c1_words(32'd0),.c1_start(1'b0),.c1_valid(1'b0),.c1_data(32'd0),.c1_strb(4'd0),.c1_ready(),.c1_done(),.c1_error(),
  .c2_addr(32'd0),.c2_words(32'd0),.c2_start(1'b0),.c2_valid(1'b0),.c2_data(32'd0),.c2_strb(4'd0),.c2_ready(),.c2_done(),.c2_error(),
  .cr_addr(32'd0),.cr_words(32'd0),.cr_start(1'b0),.cr_ready(1'b0),.cr_data(),.cr_valid(),.cr_last(),
  .nw_req_o,.nw_grant_i,.nw_addr_o,.nw_beats_o,.nw_data_o,.nw_strb_o,.nw_take_i,.nw_done_i,.nw_error_i,.nw_pending_b_i,
  .nr_req_o,.nr_grant_i,.nr_addr_o,.nr_beats_o,.nr_data_i,.nr_valid_i,.nr_done_i,.nr_error_i);
 integer drains=0,checked=0,donefile;
 reg old_ack=0;
 always@(posedge uclk)begin
  if(!ext)old_ack<=0;
  else begin
   if(lifecycle.req_sync&&!lifecycle.reset_ack&&native_idle)begin
    if(ram.aw_count!=ram.b_count||ram.wactive||ram.bvalid||ram.btimer!=0||ram.ractive||ram.rvalid)
     $fatal(1,"RESET_ACK_BEFORE_ACTUAL_DDR_DRAIN");
    drains=drains+1;
   end
   if(lifecycle.reset_ack&&!old_ack)begin
    if(drains!=generation+1)$fatal(1,"MISSING_PRE_RESET_DRAIN_COVERAGE");
   end
   old_ack<=lifecycle.reset_ack;
  end
 end
 task tick;begin @(posedge nclk);#1;end endtask
 task send_packet(input bit fence_i);begin
  @(negedge nclk);sv=1;sf=fence_i;flush=!fence_i;
  @(posedge nclk);while(!sr)@(posedge nclk);
  @(negedge nclk);sv=0;
 end endtask
 task frame(input integer id);begin
  @(negedge nclk);start=1;frame_done=0;epoch=8'(id);wd={8{32'h19375300+32'(id)}};
  tick();@(negedge nclk);start=0;
  repeat(8)tick();if(!run_n||!run_ui||!native_idle)$fatal(1,"START_RELEASE_IDLE");
  send_packet(0);send_packet(1);
  while(!mv)tick();if(me||mepoch!=id)$fatal(1,"WRITE_FENCE_ACK");
  // Start a real read and retain both its response and the write Fence ACK.
  @(negedge nclk);cmd[0]=1;addr[0]=32'h1000;bytes[0]=16;blocks[0]=1;
  @(posedge nclk);while(!cmd_ready[0])@(posedge nclk);
  @(negedge nclk);cmd=0;
  while(!rv[0])tick();
  if(re[0]||!rl[0]||keep[0]!=32'hffff||rd[0][127:0]!=wd[127:0])
   $fatal(1,"REAL_READBACK error=%h last=%h keep=%h data=%h expected=%h",re[0],rl[0],keep[0],rd[0][127:0],wd[127:0]);
  frame_done=1;@(negedge nclk);request=1;tick();@(negedge nclk);request=0;
  repeat(12)begin
   tick();if(!run_n||!run_ui||complete||!mv||!rv[0])$fatal(1,"RESET_DROPPED_BACKPRESSURED_RESPONSE");
  end
  @(negedge nclk);mready=1;take[0]=1;tick();@(negedge nclk);mready=0;take=0;
  while(!complete)begin tick();if(fault||rejected)$fatal(1,"REARM_FAILURE");end
  repeat(8)tick();
  // RUN is deliberately false until the next start. Raw idle is qualified by
  // these resets, so zero here is required and is not evidence of work pending.
  if(generation!=id||started||run_n||run_ui||native_idle||!life_n||!life_ui||quiesce)
   $fatal(1,"REARM_WAIT_START_CONTRACT");
  if(nr_req_o||nw_req_o||nw_pending_b_i||mv||rv||!reset_queues_empty||
     reader.native_active||reader.native_pending||reader.context_active||reader.available||reader.used||
     !writer.empty||writer.ack_put)
   $fatal(1,"RESET_STATE_QUEUES_NOT_EMPTY");
  for(integer i=0;i<32;i=i+1)begin
   if(ram.mem['h1000+i]!==wd[i*8+:8])$fatal(1,"DDR_PERSISTENCE_AFTER_REARM");
   checked=checked+1;
  end
  $display("REARM_IDLE_FRAME_PASS id=%0d generation=%0d native_idle=%0d drains=%0d",id,generation,native_idle,drains);
 end endtask
 initial begin
  repeat(8)tick();@(negedge nclk);ext=1;repeat(8)tick();
  frame(1);frame(2);
  if(drains!=2||ram.aw_count!=2||ram.b_count!=2||ram.ar_count!=2)$fatal(1,"TRANSACTION_CENSUS");
  $display("REARM_IDLE_PASS frames=2 pre_reset_drains=%0d bytes=%0d AW=%0d B=%0d AR=%0d",drains,checked,ram.aw_count,ram.b_count,ram.ar_count);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"REARM_IDLE_PASS");$fclose(donefile);$finish;
 end
 initial begin #2000000;$fatal(1,"REARM_IDLE_TIMEOUT");end
 `undef RESET_EMPTY
endmodule
