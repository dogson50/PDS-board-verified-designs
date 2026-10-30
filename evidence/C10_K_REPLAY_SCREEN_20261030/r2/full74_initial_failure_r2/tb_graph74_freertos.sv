`timescale 1ns/1ps
`include "soc_address_map.vh"
module tb_graph74 #(parameter DDR_STRESS=0);

 integer arch14_pair_reads=0,arch14_pair_writes=0,arch14_pair_rw=0,arch14_pair_stalls=0;
 always@(posedge clk)if(ep.run_n&&ep.engine.mirror_storage.phase==1)begin
  if(ep.engine.mirror_mem_re[4])begin
   if(ep.engine.mirror_storage.re!=2'b11||ep.engine.mirror_storage.ra[0]!=ep.engine.mirror_storage.ra[1])$fatal(1,"arch14 physical paired read absent");
   arch14_pair_reads++;
  end
  if(ep.engine.mirror_mem_we[4])begin
   if($countones(ep.engine.mirror_storage.we)!=1)$fatal(1,"arch14 physical write replication");
   arch14_pair_writes++;
  end
  if(ep.engine.mirror_mem_re[4]&&ep.engine.mirror_mem_we[4])arch14_pair_rw++;
  if(ep.engine.job.pv&&!ep.engine.job.pr)arch14_pair_stalls++;
 end
 integer arch16_overlap_grants=0,arch16_dual_owner=0,arch16_payload_overlap=0,arch16_R_during_B=0;
 always@(posedge ui_clk)if(ep.run_ui)begin
  if(ddr.u_ddr.npu_overlap_fire)arch16_overlap_grants++;
  if(ddr.u_ddr.npu_write_owner&&ddr.u_ddr.npu_read_owner)begin
   arch16_dual_owner++;
   if(ddr.u_ddr.O_NW_take&&ddr.u_ddr.O_NR_valid)arch16_payload_overlap++;
   if(ddr.u_ddr.O_NR_valid&&ddr.u_ddr.O_NW_pending_b&&!ddr.wactive)arch16_R_during_B++;
  end
 end
 // UI observer. bins0..7 are exclusive;18..25 and other counters overlap.
 longint arch17_ui[0:77][0:25],arch17_begin[0:77][0:25],arch17_end[0:77][0:25];
 bit arch17_started=0;
 initial for(integer o=0;o<78;o++)for(integer b=0;b<26;b++)begin
  arch17_ui[o][b]=0;arch17_begin[o][b]=0;arch17_end[o][b]=0;
 end
 always@(posedge ui_clk)if(ep.run_ui)begin
  automatic integer o=77;
  automatic integer b=7;
  automatic logic[32:0]rlo={1'b0,ddr.u_ddr.I_NR_addr};
  automatic logic[32:0]rhi=rlo+33'(ddr.u_ddr.I_NR_beats)*32;
  automatic logic[32:0]wlo={1'b0,ddr.u_ddr.O_fdma_waddr_r};
  automatic logic[32:0]whi=wlo+33'(ddr.u_ddr.O_fdma_wsize_r)*32;
  automatic logic[32:0]nwlo={1'b0,ddr.u_ddr.I_NW_addr};
  automatic logic[32:0]nwhi=nwlo+33'(ddr.u_ddr.I_NW_beats)*32;
  automatic logic[32:0]nrlo={1'b0,ddr.u_ddr.O_fdma_raddr_r};
  automatic logic[32:0]nrhi=nrlo+33'(ddr.u_ddr.O_fdma_rsize_r)*32;
  automatic bit only_read=ddr.u_ddr.npu_read_owner&&!ddr.u_ddr.npu_write_owner;
  automatic bit disjoint=(nwhi<=nrlo||nrhi<=nwlo);
  automatic bit guards=ddr.u_ddr.I_NW_beats!=0&&ddr.u_ddr.I_NW_beats<=128&&ddr.u_ddr.O_fdma_rsize_r!=0&&ddr.u_ddr.O_fdma_rsize_r<=64&&
   ddr.u_ddr.I_NW_addr[4:0]==0&&ddr.u_ddr.O_fdma_raddr_r[4:0]==0&&!nwhi[32]&&!nrhi[32];
  if(!op1_visible)o=74;
  else if(ep.engine.chain_mode)o=75;
  else if(ep.engine.job.busy)o=int'(ep.engine.job.op);
  else if(ep.post_busy)o=76;
  if(ddr.u_ddr.WR_S==0)b=ddr.u_ddr.arb_valid?1:0;
  else if(ddr.u_ddr.npu_write_owner)begin
   if(ddr.u_ddr.O_NW_take)b=2;
   else if(ddr.u_ddr.O_NW_pending_b&&!ddr.wactive)b=3;
   else b=4;
  end else if(ddr.u_ddr.npu_read_owner)b=ddr.u_ddr.O_NR_valid?5:6;
  arch17_ui[o][b]++;
  if(ddr.u_ddr.I_NR_req&&!ddr.u_ddr.O_NR_grant&&ddr.u_ddr.npu_write_owner)begin
   arch17_ui[o][8]++;
   if(rhi<=wlo||whi<=rlo)arch17_ui[o][9]++;
  end
  if(ddr.u_ddr.I_NW_req&&!ddr.u_ddr.O_NW_grant&&ddr.u_ddr.npu_read_owner)begin
   arch17_ui[o][10]++;
   if(disjoint)arch17_ui[o][11]++;
  end
  if(ddr.u_ddr.I_NW_req&&ddr.u_ddr.I_NR_req)arch17_ui[o][12]++;
  if(ddr.u_ddr.O_NW_grant)arch17_ui[o][13]++;
  if(ddr.u_ddr.O_NR_grant)arch17_ui[o][14]++;
  if(ddr.u_ddr.npu_write_owner&&ddr.u_ddr.npu_read_owner)arch17_ui[o][15]++;
  if(ddr.u_ddr.O_NW_take)arch17_ui[o][16]++;
  if(ddr.u_ddr.O_NR_valid)arch17_ui[o][17]++;
  if(only_read&&ddr.u_ddr.WR_S==5&&ddr.u_ddr.I_fdma_rbusy&&!ddr.u_ddr.I_fdma_wbusy&&
     ddr.u_ddr.npu_overlap_state==0&&ddr.u_ddr.I_NW_req&&guards&&disjoint&&!ddr.u_ddr.legacy_pending)arch17_ui[o][18]++;
  if((ddr.u_ddr.npu_overlap_state==2||ddr.u_ddr.npu_write_overlap_state==2)&&!ddr.u_ddr.I_fdma_rbusy&&ddr.u_ddr.I_fdma_wbusy)arch17_ui[o][19]++;
  if((ddr.u_ddr.npu_overlap_state==2||ddr.u_ddr.npu_write_overlap_state==2)&&!ddr.u_ddr.I_fdma_wbusy&&ddr.u_ddr.I_fdma_rbusy)arch17_ui[o][20]++;
  if(ddr.u_ddr.npu_overlap_state==1)arch17_ui[o][21]++;
  if(only_read&&ddr.u_ddr.I_NW_req&&ddr.u_ddr.legacy_pending)arch17_ui[o][22]++;
  if(only_read&&ddr.u_ddr.I_NW_req&&!disjoint)arch17_ui[o][23]++;
  if(ddr.u_ddr.O_NW_take&&ddr.u_ddr.O_NR_valid)arch17_ui[o][24]++;
  if(ddr.u_ddr.npu_overlap_fire)arch17_ui[o][25]++;
 end
 always@(posedge clk)if(rst_n&&ep.n_rd_en&&ep.n_rd_addr==12'h00c)begin
  if(!arch17_started)begin
   arch17_started=1;
   for(integer o=0;o<78;o++)for(integer b=0;b<26;b++)arch17_begin[o][b]=arch17_ui[o][b];
  end
  for(integer o=0;o<78;o++)for(integer b=0;b<26;b++)arch17_end[o][b]=arch17_ui[o][b];
 end
 task automatic arch17_report;
  longint value;
  if(!arch17_started)$fatal(1,"arch17 missing original CPU window");
  for(integer o=0;o<78;o++)for(integer b=0;b<26;b++)begin
   value=arch17_end[o][b]-arch17_begin[o][b];
   if(value<0)$fatal(1,"arch17 negative event delta");
   if(value)$display("ARCH17_UI group=%0d bin=%0d cycles=%0d",o,b,value);
  end
 endtask

 integer arch19_early_read_done=0,arch19_read_regrants=0;
 integer arch19_reads_in_write=0,arch19_max_reads_in_write=0;
 always@(posedge ui_clk)if(ep.run_ui)begin
  if(ddr.u_ddr.O_NW_grant)arch19_reads_in_write=0;
  if(ddr.u_ddr.O_NR_done&&ddr.u_ddr.I_fdma_wbusy)arch19_early_read_done++;
  if(ddr.u_ddr.O_NR_grant&&ddr.u_ddr.npu_write_owner)begin
   arch19_read_regrants++;arch19_reads_in_write++;
   if(arch19_reads_in_write>arch19_max_reads_in_write)arch19_max_reads_in_write=arch19_reads_in_write;
  end
 end
 integer arch20_early_write_done=0,arch20_writes_in_read=0,arch20_max_writes_in_read=0;
 always@(posedge ui_clk)if(ep.run_ui)begin
  if(ddr.u_ddr.O_NR_grant)arch20_writes_in_read=0;
  if(ddr.u_ddr.O_NW_done&&ddr.u_ddr.I_fdma_rbusy)arch20_early_write_done++;
  if(ddr.u_ddr.O_NW_grant&&ddr.u_ddr.npu_read_owner)begin
   arch20_writes_in_read++;
   if(arch20_writes_in_read>arch20_max_writes_in_read)arch20_max_writes_in_read=arch20_writes_in_read;
  end
 end
 integer arch18_write_side_grants=0;
 always@(posedge ui_clk)if(ep.run_ui&&ddr.u_ddr.npu_write_overlap_fire)arch18_write_side_grants++;
 // Verification only: no signals driven back into the hardware.
 wire[3:0][15:0]arch21_flags;
 for(genvar p=0;p<2;p++)begin:arch21_preprocess
  assign arch21_flags[p]={8'd0,
   ep.engine.prefix01.preprocess_mirror[p].packer.ready_bank[ep.engine.prefix01.preprocess_mirror[p].packer.load_stripe[0]],
   ep.engine.prefix01.iv[p+1]&&!ep.engine.prefix01.ir[p+1],
   ep.engine.prefix01.preprocess_mirror[p].packer.m_valid&&!ep.engine.prefix01.preprocess_mirror[p].packer.m_ready,
   ep.engine.prefix01.preprocess_mirror[p].packer.m_valid&&ep.engine.prefix01.preprocess_mirror[p].packer.m_ready,
   ep.engine.prefix01.preprocess_mirror[p].packer.pop,
   ep.engine.prefix01.preprocess_mirror[p].packer.issue,
   ep.engine.prefix01.preprocess_mirror[p].packer.put,1'b1};
 end
 assign arch21_flags[2]={8'd0,
  ep.engine.prefix01.output0.ready_bank[ep.engine.prefix01.output0.fill_stripe[0]],
  ep.engine.prefix01.output0.s_valid&&!ep.engine.prefix01.output0.s_ready,
  ep.engine.prefix01.output0.m_valid&&!ep.engine.prefix01.output0.m_ready,
  ep.engine.prefix01.output0.m_valid&&ep.engine.prefix01.output0.m_ready,
  ep.engine.prefix01.output0.pop,ep.engine.prefix01.output0.issue,ep.engine.prefix01.output0.put,1'b1};
 assign arch21_flags[3]={8'd0,
  ep.engine.prefix01.output1.ready_bank[ep.engine.prefix01.output1.fill_stripe[0]],
  ep.engine.prefix01.output1.s_valid&&!ep.engine.prefix01.output1.s_ready,
  ep.engine.prefix01.output1.m_valid&&!ep.engine.prefix01.output1.m_ready,
  ep.engine.prefix01.output1.m_valid&&ep.engine.prefix01.output1.m_ready,
  ep.engine.prefix01.output1.pop,ep.engine.prefix01.output1.issue,ep.engine.prefix01.output1.put,1'b1};
 longint arch21_counts[0:3][0:13][0:7];
 longint arch21_last[0:3];
 longint arch21_refine[0:13][0:15];
 initial begin
  for(integer p=0;p<4;p++)begin
   arch21_last[p]=0;
   for(integer b=0;b<14;b++)for(integer k=0;k<8;k++)arch21_counts[p][b][k]=0;
  end
  for(integer b=0;b<14;b++)for(integer k=0;k<16;k++)arch21_refine[b][k]=0;
 end
 always@(posedge clk)if(rst_n&&attr_begin_cycle>=0&&ep.run_n&&!op1_visible)begin
  automatic integer b=9;
  automatic integer k=15;
  if(ep.engine.prefix01.copy_start)b=7;
  else if(op0_visible)b=8;
  else if(ep.engine.prefix01.enabled!=2'b11)b=2;
  else if((ep.engine.prefix01.cv&~ep.engine.prefix01.cr)!=0)b=6;
  else if((ep.engine.prefix01.pv&~ep.engine.prefix01.pr)!=0)b=7;
  else if(ep.engine.prefix01.wv!=0)b=3;
  if(|(ep.engine.sa_inValid&ep.engine.sa_inReady))b=0;
  for(integer p=0;p<4;p++)begin
   for(integer f=0;f<8;f++)if(arch21_flags[p][f])arch21_counts[p][b][f]++;
   if(arch21_flags[p][4])arch21_last[p]=ep.cycles;
  end
  if(ep.engine.prefix01.copy_start)k=0;
  else if(ep.engine.prefix01.output0.s_valid&&!ep.engine.prefix01.output0.s_ready)k=1;
  else if(ep.engine.prefix01.output1.s_valid&&!ep.engine.prefix01.output1.s_ready)k=2;
  else if((ep.engine.prefix01.iv&~ep.engine.prefix01.ir)!=0)k=3;
  else if(ep.engine.prefix01.window0.load_y<=ep.engine.prefix01.window0.ymax)begin
   if(ep.engine.prefix01.camera_valid&&!ep.engine.prefix01.camera_ready)k=4;
   else if(!ep.engine.prefix01.camera_valid&&!ep.engine.prefix01.camera_done)k=5;
   else if(ep.engine.prefix01.iv==0)k=6;
   else k=7;
  end else if(ep.engine.prefix01.wv[0]&&!ep.engine.prefix01.wr[0])k=8;
  else if(ep.engine.prefix01.wv[1]&&!ep.engine.prefix01.wr[1])k=9;
  else if(ep.engine.prefix01.wv!=0)k=10;
  else if(ep.engine.prefix01.cdone==2'b11)k=11;
  else if(ep.engine.prefix01.pv!=0)k=12;
  else k=13;
  arch21_refine[b][k]++;
 end
 task automatic arch21_report;
  for(integer p=0;p<4;p++)begin
   $display("ARCH21_LAST producer=%0d cycle=%0d",p,arch21_last[p]);
   for(integer b=0;b<14;b++)for(integer k=0;k<8;k++)if(arch21_counts[p][b][k])
    $display("ARCH21_PREFIX producer=%0d primary=%0d signal=%0d cycles=%0d",p,b,k,arch21_counts[p][b][k]);
  end
  for(integer b=0;b<14;b++)for(integer k=0;k<16;k++)if(arch21_refine[b][k])
   $display("ARCH21_REFINE primary=%0d detail=%0d cycles=%0d",b,k,arch21_refine[b][k]);
 endtask

 integer arch22_bonus=0,arch22_normal=0;
 always@(posedge clk)if(ep.run_n&&!op1_visible&&!ep.engine.packet_pool.active&&ep.engine.packet_pool.found)begin
  if(ep.engine.packet_pool.choice_bonus)arch22_bonus++;else arch22_normal++;
 end
 integer arch11_commands,arch11_feeds;
 always@(posedge clk)begin
  if(!ep.run_n)begin arch11_commands=0;arch11_feeds=0;end
  else if(ep.engine.job.busy&&(ep.engine.job.op==59||ep.engine.job.op==60||ep.engine.job.op==65||ep.engine.job.op==66))begin
   if(ep.engine.runtime.sa_cmdValid[0]&&ep.engine.runtime.sa_cmdReady[0])begin
    if(ep.engine.runtime.sa_cmdMode[0]!=0||ep.engine.runtime.sa_cmdM[0]!=64||ep.engine.runtime.sa_cmdN[0]!=16||
       (ep.engine.runtime.sa_cmdTag[0]&7)>=5)$fatal(1,"arch11 adaptive command mismatch");
    arch11_commands++;
   end
   if(ep.engine.runtime.sa_inValid[0]&&ep.engine.runtime.sa_inReady[0])arch11_feeds++;
  end
 end


 integer perf3_commands,perf3_feeds;
 always@(posedge clk)begin
  if(!ep.run_n)begin perf3_commands=0;perf3_feeds=0;end
  else if(ep.engine.job.busy&&(ep.engine.job.op==3||ep.engine.job.op==4))begin
   if(ep.engine.runtime.sa_cmdValid[0]&&ep.engine.runtime.sa_cmdReady[0])begin
    if(ep.engine.runtime.sa_cmdMode[0]!=0||ep.engine.runtime.sa_cmdM[0]!=64||ep.engine.runtime.sa_cmdN[0]!=16||ep.engine.runtime.sa_cmdK[0]!=144)
     $fatal(1,"perf3 adaptive command mismatch");
    perf3_commands++;
   end
   if(ep.engine.runtime.sa_inValid[0]&&ep.engine.runtime.sa_inReady[0])perf3_feeds++;
  end
 end


 logic[320:0]perf2_reference[0:102399];
 integer perf2_accepted,perf2_consumed[0:1],perf2_refills;
 always@(posedge clk)begin
  if(!ep.run_n)begin perf2_accepted=0;perf2_consumed[0]=0;perf2_consumed[1]=0;perf2_refills=0;end
  else begin
   for(integer f=0;f<2;f++)if(ep.engine.prefix01.fork_valid[f]&&ep.engine.prefix01.fork_ready[f])begin
    if(perf2_consumed[f]>=perf2_accepted||ep.engine.prefix01.fork_data!==perf2_reference[perf2_consumed[f]])
     $fatal(1,"perf2 fork lost/duplicated/reordered data sink=%0d index=%0d",f,perf2_consumed[f]);
    perf2_consumed[f]++;
   end
   if(ep.engine.prefix01.pv[0]&&ep.engine.prefix01.pr[0])begin
    if(perf2_accepted>=102400)$fatal(1,"perf2 excess input");
    perf2_reference[perf2_accepted]={ep.engine.prefix01.plast[0],ep.engine.prefix01.ptag[0],ep.engine.prefix01.pq[0],ep.engine.prefix01.pa[0]};
    perf2_accepted++;
    if(|ep.engine.prefix01.fork0.pending)perf2_refills++;
   end
  end
 end


 logic[127:0]perf1_values[0:3][0:1919];
 logic[47:0]perf1_tags[0:3][0:1919];
 bit perf1_written[0:3][0:1919];
 integer perf1_y,perf1_g,perf1_index,perf1_w,perf1_groups,perf1_slots;
 integer perf1_runs,perf1_early,perf1_checks,perf1_pending;
 logic[511:0]perf1_expected;
 always@(posedge clk)begin
  if(!ep.run_n)begin
   perf1_runs=0;perf1_early=0;perf1_checks=0;perf1_pending=0;
   perf1_y=0;perf1_g=0;perf1_index=0;
  end else begin
   if(perf1_pending)begin
    if(ep.engine.job.window.m_data!==perf1_expected)$fatal(1,"perf1 physical response mismatch");
    perf1_checks++;perf1_pending=0;
   end
   if(ep.engine.job.configure&&ep.engine.job.kind==1&&ep.engine.job.kernel==1)begin
    perf1_runs++;perf1_y=0;perf1_g=0;perf1_index=0;
    perf1_w=int'(ep.engine.job.src_w);perf1_groups=int'(ep.engine.job.cin)>>4;
    perf1_slots=perf1_w*perf1_groups>640?2:3;
    for(integer b=0;b<4;b++)for(integer k=0;k<1920;k++)perf1_written[b][k]=0;
   end
   if(ep.engine.job.window.busy&&ep.engine.job.window.piece_mode)begin
    // Check reads before recording this edge's writes: no same-edge publish.
    if(ep.engine.job.window.issue)begin
     perf1_expected=0;
     for(integer l=0;l<4;l++)if(!ep.engine.job.window.pad[l])begin
      automatic integer y=int'(ep.engine.job.window.ex_y);
      automatic integer x=int'(ep.engine.job.window.ex_x)+l;
      automatic integer g=int'(ep.engine.job.window.cg);
      automatic integer b=x%4;
      automatic integer addr=(((y/4)%perf1_slots)*4+y%4)*(perf1_w*perf1_groups/4)+(x/4)*perf1_groups+g;
      if(addr<0||addr>=1920||!perf1_written[b][addr]||
        perf1_tags[b][addr]!=={16'(y),16'(x),16'(g)})
       $fatal(1,"perf1 read before physical commit y=%0d x=%0d g=%0d",y,x,g);
      perf1_expected[l*128+:128]=perf1_values[b][addr];
     end
     perf1_pending=1;
     if(int'(ep.engine.job.window.load_y)<=ep.engine.job.window.ymax)perf1_early++;
    end
    if(ep.engine.job.window.put)begin
     if($countones(ep.engine.job.feature_we)!=2)$fatal(1,"perf4 two-bank commit missing");
     for(integer word=0;word<2;word++)begin
      automatic integer y=perf1_y+(perf1_index/4)%4;
      automatic integer x=(perf1_index/16)*4+perf1_index%4;
      automatic integer b=x%4;
      automatic integer addr=(((y/4)%perf1_slots)*4+y%4)*(perf1_w*perf1_groups/4)+(x/4)*perf1_groups+perf1_g;
      if(!ep.engine.job.feature_we[b]||int'(ep.engine.job.feature_wa[b])!=addr)
       $fatal(1,"perf4 physical write coordinate mismatch");
      perf1_written[b][addr]=1;
      perf1_tags[b][addr]={16'(y),16'(x),16'(perf1_g)};
      perf1_values[b][addr]=word==0?ep.engine.job.rdata[0]:ep.engine.job.dd256[255:128];
      perf1_index++;
      if(ep.engine.job.rl[0]&&word==1)begin
       if(perf1_index!=perf1_w*4)$fatal(1,"perf4 TILE4 length mismatch");
       perf1_index=0;perf1_g++;
       if(perf1_g==perf1_groups)begin perf1_g=0;perf1_y+=4;end
      end
     end
    end
   end
  end
 end



 integer arrival_native_beats=0,arrival_early_words=0,arrival_peak=0;
 always@(posedge ui_clk)if(ep.run_ui)begin
  if(ep.shared_reads.native_owner==3&&ep.shared_reads.nr_req&&ep.shared_reads.nr_grant)
   arrival_native_beats+=int'(ep.shared_reads.nr_beats);
  if(ep.shared_reads.used[3]>arrival_peak)
   arrival_peak=int'(ep.shared_reads.used[3]);
  if(ep.shared_reads.emit_found&&ep.shared_reads.emit_choice==3&&ep.shared_reads.native_active&&ep.shared_reads.native_owner==3)arrival_early_words++;
 end
 wire shared_post_directed_done;
 p125_shared_post_protocol_test directed_shared_post(.clk,.done(shared_post_directed_done));
 longint shared_post_accept[0:1]='{default:0},shared_post_stall[0:1]='{default:0};
 longint shared_post_refill[0:1]='{default:0},shared_post_owner_changes=0;
 integer shared_post_last_owner=-1;
 logic[7:0]shared_post_silu[0:255];
 initial $readmemh("silu.mem",shared_post_silu);
 function automatic[7:0]shared_post_reference(input signed[31:0]raw,bias,input[4:0]shift);
  logic signed[63:0]wide,result;
  begin
   wide=64'($signed(raw))+64'($signed(bias));result=wide >>> shift;
   shared_post_reference=result>127?8'h7f:result< -128?8'h80:8'(result);
  end
 endfunction
 wire[1:0]sp_sv={ep.engine.runtime.post.s_valid,ep.engine.prefix01.conv0.post.s_valid};
 wire[1:0]sp_sr={ep.engine.runtime.post.s_ready,ep.engine.prefix01.conv0.post.s_ready};
 wire[1:0]sp_mv={ep.engine.runtime.post.m_valid,ep.engine.prefix01.conv0.post.m_valid};
 wire[1:0]sp_mr={ep.engine.runtime.post.m_ready,ep.engine.prefix01.conv0.post.m_ready};
 wire[1:0][1023:0]sp_raw={ep.engine.runtime.post.s_raw,ep.engine.prefix01.conv0.post.s_raw};
 wire[1:0][1023:0]sp_bias={ep.engine.runtime.post.s_bias,ep.engine.prefix01.conv0.post.s_bias};
 wire[1:0][4:0]sp_shift={ep.engine.runtime.post.s_shift,ep.engine.prefix01.conv0.post.s_shift};
 wire[1:0][1:0]sp_activation={ep.engine.runtime.post.s_activation,ep.engine.prefix01.conv0.post.s_activation};
 wire[1:0][23:0]sp_tag={ep.engine.runtime.post.s_tag,ep.engine.prefix01.conv0.post.s_tag};
 wire[1:0][1023:0]sp_mraw={ep.engine.runtime.post.m_raw,ep.engine.prefix01.conv0.post.m_raw};
 wire[1:0][255:0]sp_mquant={ep.engine.runtime.post.m_quant,ep.engine.prefix01.conv0.post.m_quant};
 wire[1:0][255:0]sp_mact={ep.engine.runtime.post.m_activated,ep.engine.prefix01.conv0.post.m_activated};
 wire[1:0][23:0]sp_mtag={ep.engine.runtime.post.m_tag,ep.engine.prefix01.conv0.post.m_tag};
 wire[1:0][31:0]sp_mask={ep.engine.runtime.sa_outMask[ep.engine.runtime.out_owner],ep.engine.prefix01.conv0.mask};
 wire[1:0][31:0]sp_mmask={ep.engine.runtime.post_mask,ep.engine.prefix01.conv0.m_mask};
 logic[1:0]sp_expected_valid=0;
 logic[1:0][1023:0]sp_expected_raw;
 logic[1:0][255:0]sp_expected_quant,sp_expected_act;
 logic[1:0][23:0]sp_expected_tag;
 logic[1:0][31:0]sp_expected_mask;
 always@(posedge clk)begin
  if(!rst_n)sp_expected_valid=0;
  else begin
   if(!$onehot0(sp_sv))$fatal(1,"two shared transform inputs valid");
   for(integer owner=0;owner<2;owner++)begin
    if(sp_mv[owner]!==sp_expected_valid[owner])$fatal(1,"shared post valid edge changed");
    if(sp_expected_valid[owner])begin
     if(sp_mraw[owner]!==sp_expected_raw[owner]||sp_mquant[owner]!==sp_expected_quant[owner]||
        sp_mact[owner]!==sp_expected_act[owner]||sp_mtag[owner]!==sp_expected_tag[owner]||
        sp_mmask[owner]!==sp_expected_mask[owner])
      $fatal(1,"shared post independent payload/hold/tag/mask mismatch owner=%0d",owner);
    end
    if(sp_mv[owner]&&!sp_mr[owner])shared_post_stall[owner]++;
    if(sp_sv[owner]&&sp_sr[owner])begin
     if(sp_shift[owner]<3||sp_shift[owner]>9)$fatal(1,"shared post shift premise");
     shared_post_accept[owner]++;
     if(sp_mv[owner]&&sp_mr[owner])shared_post_refill[owner]++;
     if(shared_post_last_owner>=0&&shared_post_last_owner!=owner)shared_post_owner_changes++;
     shared_post_last_owner=owner;
     sp_expected_raw[owner]=sp_raw[owner];sp_expected_tag[owner]=sp_tag[owner];
     sp_expected_mask[owner]=sp_mask[owner];
     for(integer lane=0;lane<32;lane++)begin
      automatic logic[7:0]q=shared_post_reference($signed(sp_raw[owner][lane*32+:32]),
       $signed(sp_bias[owner][lane*32+:32]),sp_shift[owner]);
      sp_expected_quant[owner][lane*8+:8]=q;
      sp_expected_act[owner][lane*8+:8]=sp_activation[owner]==1?shared_post_silu[q]:
       sp_activation[owner]==2&&q[7]?8'd0:q;
     end
    end
    if(sp_sr[owner])sp_expected_valid[owner]=sp_sv[owner];
   end
  end
 end


 wire[1:0][7:0]bp_we,bp_re;
 wire[1:0][7:0][8:0]bp_wa,bp_ra;
 wire[1:0][7:0][32:0]bp_wd;
 for(genvar b=0;b<2;b++)begin:observe_bank_region
  for(genvar k=0;k<8;k++)begin:observe_bank
   assign bp_we[b][k]=ep.engine.retirement_storage.regions[b].paired_bank[k].write_enable;
   assign bp_re[b][k]=ep.engine.retirement_storage.regions[b].paired_bank[k].read_enable;
   assign bp_wa[b][k]=9'(ep.engine.retirement_storage.regions[b].paired_bank[k].write_address);
   assign bp_ra[b][k]=9'(ep.engine.retirement_storage.regions[b].paired_bank[k].read_address);
   assign bp_wd[b][k]=ep.engine.retirement_storage.regions[b].paired_bank[k].write_data;
  end
 end
 p125_retire_bank_pair_monitor bank_pair_monitor(.clk,.rst_n(rst_n&&ep.run_n),
  .phase(ep.engine.retirement_storage.phase),
  .lwe(ep.engine.retirement_storage.lwe),.hwe(ep.engine.retirement_storage.hwe),
  .re(ep.engine.retirement_storage.re),.wa(ep.engine.retirement_storage.wa),
  .ra(ep.engine.retirement_storage.ra),.rsel(ep.engine.retirement_storage.rsel),
  .wd(ep.engine.retirement_storage.wd),.lrd(ep.engine.retirement_storage.lrd),
  .hrd(ep.engine.retirement_storage.hrd),.pwe(bp_we),.pre(bp_re),
  .pwa(bp_wa),.pra(bp_ra),.pwd(bp_wd),.prd(ep.engine.retirement_storage.bank_rd));

 // Independent16-bit sigmoid argmax over all80 actual class-row values.
 // The unchanged row RAMs remain a simulation reference; unused DUT class
 // rows can be removed by synthesis. No oracle data enters the DUT.
 logic[15:0]class_stream_reference_lut[0:255];longint class_stream_points=0;
 initial $readmemh("rtl/post/cy_sigmoid.mem",class_stream_reference_lut);
 always@(posedge clk)begin
  if(!rst_n)class_stream_points=0;
  else if(ep.run_n&&ep.post.state_r==ep.post.S_POINT)begin
   automatic integer expected_class=0;
   automatic logic[15:0]expected_score=class_stream_reference_lut[ep.post.cls_mem_rdata[0][7:0]];
   automatic logic[639:0]all_logits={ep.post.cls_mem_rdata[4],ep.post.cls_mem_rdata[3],ep.post.cls_mem_rdata[2],ep.post.cls_mem_rdata[1],ep.post.cls_mem_rdata[0]};
   for(integer c=1;c<80;c++)begin
    automatic logic[15:0]score=class_stream_reference_lut[all_logits[c*8+:8]];
    if(score>expected_score)begin expected_score=score;expected_class=c;end
   end
   if(ep.post.class_tree_pack_w!=={8'(expected_class),expected_score})
    $fatal(1,"class stream changed a point score/tie/owner head=%0d tile=%0d point=%0d got=%h class=%0d score=%0d",
     ep.post.head_r,ep.post.tile_r,ep.post.point_r,ep.post.class_tree_pack_w,expected_class,expected_score);
   class_stream_points++;
  end
 end


 longint pf_starts=0,pf_hits=0,pf_completions=0,pf_feed_overlap=0;
 longint pf_weight_beats=0,pf_bias_words=0,pf_expected_weight=0,pf_expected_bias=0;
 longint pf_entry_weight=0,pf_entry_bias=0;
 logic pf_watch_active;
 logic[1:0]pf_slot_seen;
 always@(posedge clk)begin
  if(!rst_n)begin
   pf_starts=0;pf_hits=0;pf_completions=0;pf_feed_overlap=0;
   pf_weight_beats=0;pf_bias_words=0;pf_expected_weight=0;pf_expected_bias=0;
   pf_entry_weight=0;pf_entry_bias=0;pf_watch_active=0;pf_slot_seen=0;
  end else if(ep.run_n)begin
   if(ep.engine.pf_launch)begin
    if(pf_watch_active)$fatal(1,"prefetch reused live descriptor");
    pf_starts++;pf_watch_active=1;pf_entry_weight=0;pf_entry_bias=0;
    pf_expected_weight=int'(ep.engine.pf_next_k)*int'(ep.engine.pf_next_cout)/16;
    pf_expected_bias=int'(ep.engine.pf_next_cout);
    if(((int'(ep.engine.pf_next_cout)+31)/32)*int'(ep.engine.pf_next_k)>4608)
     $fatal(1,"prefetch B reservation overflows");
    if(!ep.engine.g_weights_complete||!ep.engine.job_busy||ep.engine.chain_mode)
     $fatal(1,"prefetch starts before foreground drained");
   end
   if(ep.engine.job_start&&ep.engine.job_ready&&ep.engine.pf_match)begin
    pf_hits++;
    if(ep.engine.d_weight!=ep.engine.pf_weight||ep.engine.d_bias!=ep.engine.pf_bias||
       ep.engine.job_op!=ep.engine.pf_op||ep.engine.d_cin!=ep.engine.pf_cin||
       ep.engine.d_cout!=ep.engine.pf_cout||ep.engine.d_k!=ep.engine.pf_kernel)
     $fatal(1,"prefetch cache identity mismatch");
    pf_slot_seen[ep.engine.pf_slot]=1;
   end
   if(ep.engine.bg_w_valid)begin
    pf_entry_weight++;pf_weight_beats++;
    if(!pf_watch_active||ep.engine.p31_w_addr[0]>=4608)
     $fatal(1,"unowned prefetch physical weight write");
    if(ep.engine.runtime.weight_wa!==14'(ep.engine.p31_w_addr[0]+(ep.engine.pf_slot?4608:0)))
     $fatal(1,"prefetch payload physical slot mismatch");
   end
   if(ep.engine.bg_bias_valid)begin pf_entry_bias++;pf_bias_words++;end
   if(ep.engine.pf_loading&&ep.engine.read_valid[1]&&ep.engine.read_ready[1]&&
      |(ep.engine.sa_inValid&ep.engine.sa_inReady))pf_feed_overlap++;
   if(ep.engine.pf_loading&&ep.engine.p31_weights_ready[0])begin
    if(!pf_watch_active||pf_entry_weight!=pf_expected_weight||pf_entry_bias!=pf_expected_bias)
     $fatal(1,"prefetch enabled before exact weight/bias drain got=%0d/%0d expected=%0d/%0d",
      pf_entry_weight,pf_entry_bias,pf_expected_weight,pf_expected_bias);
    pf_completions++;pf_watch_active=0;
   end
   if(ep.engine.state==ep.engine.SWITCH_CHAIN&&!ep.engine.npu_phase_ack[1])begin
    if(ep.engine.pf_valid||ep.engine.pf_loading||pf_watch_active||
       ep.shared_reads.client_active[4]||ep.shared_reads.cmd_pending[4]||
       ep.shared_reads.rx_valid[4]||ep.shared_reads.context_active[4])
     $fatal(1,"chain changes B ownership with live prefetch/CDC data");
   end
  end
 end


 // Independent logical FIFO scoreboard: compare complete290-bit packets.
 logic[289:0]bp_expected[0:3][0:1024];
 integer bp_wp[0:3],bp_rp[0:3],bp_count[0:3];
 longint bp_accepts[0:3],bp_outputs[0:3],bp_writes[0:3],bp_reads[0:3],bp_stalls[0:3];
 logic[3:0]bp_stalled;logic[289:0]bp_hold[0:3];
 always@(posedge clk)begin
  if(!rst_n)begin
   bp_stalled=0;
   for(integer b=0;b<4;b++)begin
    bp_wp[b]=0;bp_rp[b]=0;bp_count[b]=0;bp_accepts[b]=0;bp_outputs[b]=0;
    bp_writes[b]=0;bp_reads[b]=0;bp_stalls[b]=0;
   end
  end else if(ep.run_n)begin
   for(integer b=0;b<4;b++)begin
    if(!ep.engine.queue_rst_n)begin
     if(bp_count[b]!=0)$fatal(1,"packet phase reset discarded pending logical packets");
     bp_wp[b]=0;bp_rp[b]=0;bp_stalled[b]=0;
    end else begin
     if(bp_stalled[b]&&(!ep.engine.packet_pool.qv[b+1]||ep.engine.packet_pool.qd[b+1]!==bp_hold[b]))
      $fatal(1,"external packet output changed while stalled queue%0d",b+1);
     bp_stalled[b]=ep.engine.packet_pool.qv[b+1]&&!ep.engine.packet_pool.qr[b+1];
     if(bp_stalled[b])begin bp_hold[b]=ep.engine.packet_pool.qd[b+1];bp_stalls[b]++;end
     if(ep.engine.packet_we[b])bp_writes[b]++;
     if(ep.engine.packet_re[b])bp_reads[b]++;
     if(ep.engine.packet_pool.s_valid[b+1]&&ep.engine.packet_pool.s_ready[b+1])begin
      if(bp_count[b]>=(b==0?1025:257))$fatal(1,"packet reference queue overflow");
      bp_expected[b][bp_wp[b]]={ep.engine.packet_pool.s_last[b+1],ep.engine.packet_pool.s_flush[b+1],ep.engine.packet_pool.s_addr[b+1],ep.engine.packet_pool.s_data[b+1]};
      bp_wp[b]=(bp_wp[b]+1)%(b==0?1025:257);bp_count[b]++;bp_accepts[b]++;
     end
     if(ep.engine.packet_pool.qv[b+1]&&ep.engine.packet_pool.qr[b+1])begin
      if(bp_count[b]==0||ep.engine.packet_pool.qd[b+1]!==bp_expected[b][bp_rp[b]])
       $fatal(1,"external packet payload/metadata/order mismatch queue%0d",b+1);
      bp_rp[b]=(bp_rp[b]+1)%(b==0?1025:257);bp_count[b]--;bp_outputs[b]++;
     end
    end
   end
  end
 end


 // Independent transaction-level phase/Fence scoreboard; no physical FSM state.
 longint sw_packets[0:2],sw_fences[0:2],sw_acks[0:2];
 integer sw_score_owner=-1;bit sw_score_fenced=0;logic[7:0]sw_score_epoch;
 always@(posedge clk)begin
  if(!rst_n)begin
   sw_score_owner=-1;sw_score_fenced=0;sw_score_epoch=0;
   for(integer p=0;p<3;p++)begin sw_packets[p]=0;sw_fences[p]=0;sw_acks[p]=0;end
  end else if(ep.run_n)begin
   for(integer p=0;p<3;p++)begin
    if(ep.engine.sw_valid[p]&&ep.engine.sw_ready[p])begin
     if(sw_score_fenced||(sw_score_owner!=-1&&sw_score_owner!=p))
      $fatal(1,"mirror phase changed or packet followed queued Fence");
     sw_score_owner=p;
     if(ep.engine.sw_fence[p])begin
      sw_fences[p]++;sw_score_fenced=1;sw_score_epoch=ep.engine.sw_epoch[p];
     end else sw_packets[p]++;
    end
    if(ep.engine.sw_ack[p])begin
     if(sw_score_owner!=p||!sw_score_fenced||ep.engine.sw_ack_epoch[p]!=sw_score_epoch||ep.engine.sw_ack_error[p])
      $fatal(1,"mirror ACK without matching accepted phase/epoch/Fence");
     sw_acks[p]++;sw_score_owner=-1;sw_score_fenced=0;
    end
   end
  end
 end


 // Independent bounded-descriptor/native-request address scoreboard.
 longint weight_blocks_commands=0,weight_blocks_native=0,weight_blocks_payload=0;
 longint weight_blocks_total=0,weight_blocks_multi=0;
 logic weight_blocks_live=0,arrival_quad=0;
 logic[31:0]weight_blocks_base,weight_blocks_next;
 integer weight_blocks_size,weight_blocks_left,weight_blocks_remaining;
 always@(posedge ui_clk)begin
  if(!ep.run_ui)begin
   weight_blocks_live=0;weight_blocks_commands=0;weight_blocks_native=0;
   weight_blocks_payload=0;weight_blocks_total=0;weight_blocks_multi=0;
   weight_blocks_base=0;weight_blocks_next=0;
   weight_blocks_size=0;weight_blocks_left=0;weight_blocks_remaining=0;
  end else begin
   if(ep.shared_reads.cq_take&&ep.shared_reads.cmd_id==3)begin
    if(weight_blocks_live)$fatal(1,"descriptor replaced before all native requests");
    weight_blocks_commands++;arrival_quad=ep.shared_reads.cmd_quad;
    weight_blocks_remaining=int'(ep.shared_reads.cmd_blocks);
    weight_blocks_base=32'h10000000+ep.shared_reads.command_addr;
    weight_blocks_next=weight_blocks_base;
    weight_blocks_size=int'(ep.shared_reads.command_bytes);
    weight_blocks_left=weight_blocks_size;
    if(weight_blocks_remaining<1||weight_blocks_remaining>4||weight_blocks_size<=0)
     $fatal(1,"illegal bounded descriptor");
    weight_blocks_total+=weight_blocks_remaining;
    if(weight_blocks_remaining>1)begin
     weight_blocks_multi++;
     if(weight_blocks_size!=256&&weight_blocks_size!=2304)
      $fatal(1,"coalesced descriptor outside valid IC16 payload");
    end
    weight_blocks_live=1;
   end
   if(ep.shared_reads.native_owner==3&&ep.shared_reads.nr_req&&ep.shared_reads.nr_grant)begin
    automatic integer offset=int'(weight_blocks_next&31);
    automatic integer expected_beats=(weight_blocks_left+offset+31)/32;
    automatic integer page_beats=(4096-int'((weight_blocks_next&32'hffffffe0)&4095))/32;
    automatic integer take;
    if(!weight_blocks_live)$fatal(1,"native read without retained descriptor");
    if(expected_beats>(arrival_quad?64:16))expected_beats=arrival_quad?64:16;
    if(expected_beats>page_beats)expected_beats=page_beats;
    if(ep.shared_reads.nr_addr!==(weight_blocks_next&32'hffffffe0)||
       int'(ep.shared_reads.nr_beats)!=expected_beats)
     $fatal(1,"native read changed valid block coverage addr=%h expected=%h beats=%0d expected=%0d",
      ep.shared_reads.nr_addr,weight_blocks_next,ep.shared_reads.nr_beats,expected_beats);
    take=expected_beats*32-offset;
    if(take>weight_blocks_left)take=weight_blocks_left;
    weight_blocks_native++;weight_blocks_payload+=take;
    weight_blocks_left-=take;weight_blocks_next+=32'(take);
    if(weight_blocks_left==0)begin
     weight_blocks_remaining--;
     if(weight_blocks_remaining==0)weight_blocks_live=0;
     else begin
      weight_blocks_base+=4096;weight_blocks_next=weight_blocks_base;
      weight_blocks_left=weight_blocks_size;
     end
    end
   end
  end
 end


 // Verification-only observer of actual successful writer Fence ACKs.
 // These bits are not driven by the new head-ready scoreboard.
 logic[73:0]goal80_fenced_seen=0;
 longint goal80_post_feed_overlap=0,goal80_post_wait_head=0;
 integer goal80_head_commands[0:2]='{default:0};
 always@(posedge clk)begin
  if(!ep.run_n)goal80_fenced_seen<=0;
  else begin
   if(ep.engine.job.ack_valid&&!ep.engine.job.ack_error)begin
    if(nw_pending||ddr.aw_count!=ddr.b_count||!ep.engine.job.fence_sent)
     $fatal(1,"post producer Fence ACK before real B completion");
    goal80_fenced_seen[ep.engine.job.ack_epoch[6:0]]<=1;
   end
   if(ep.post_busy&&|(ep.engine.sa_inValid&ep.engine.sa_inReady))goal80_post_feed_overlap++;
   if(ep.post.state_r==1&&!ep.post_head_ready[ep.post.head_r])goal80_post_wait_head++;
   if(ep.post_rcmd&&ep.post_rready)begin
    case(ep.post.head_r)
     0:if(!goal80_fenced_seen[58]||!goal80_fenced_seen[61])$fatal(1,"head0 read before producer B Fence");
     1:if(!goal80_fenced_seen[64]||!goal80_fenced_seen[67])$fatal(1,"head1 read before producer B Fence");
     2:if(!goal80_fenced_seen[70]||!goal80_fenced_seen[73])$fatal(1,"head2 read before producer B Fence");
     default:$fatal(1,"invalid post head");
    endcase
    goal80_head_commands[ep.post.head_r]++;
   end
  end
 end

 longint goal80_post_data_feed=0,goal80_post_point_feed=0;
 always@(posedge clk)if(ep.run_n&&|(ep.engine.sa_inValid&ep.engine.sa_inReady))begin
  if(ep.post_rvalid&&ep.post_rtake)goal80_post_data_feed++;
  if(ep.post.state_r==3||ep.post.state_r==4||ep.post.state_r==9)goal80_post_point_feed++;
 end

 // Independent observations of the actual next-command predicates. Original
 // full-window attribution and its priority are left byte-for-byte intact.
 longint goal80_ready_live[0:73],goal80_ready_hist[0:73][0:8];
 initial for(integer op=0;op<74;op++)begin
  goal80_ready_live[op]=0;
  for(integer reason=0;reason<9;reason++)goal80_ready_hist[op][reason]=0;
 end
 always@(posedge clk)if(ep.run_n&&ep.engine.job.busy&&ep.engine.job.kind==1)begin
  automatic integer op=int'(ep.engine.job.op);
  automatic integer reason=8;
  if(|(ep.engine.sa_inValid&ep.engine.sa_inReady))reason=0;
  else if(ep.engine.job.fence_pending)reason=1;
  else if(ep.engine.runtime.feeding||ep.engine.runtime.rd_valid)reason=2;
  else if(ep.engine.runtime.exec_stripe[0]>=ep.engine.runtime.stripes[0])reason=3;
  else if(!ep.engine.job.weight_tile_ready[0][ep.engine.job.next_weight_tile])reason=4;
  else if((ep.engine.job.next_tag[0]>>ep.engine.job.ntlog)>=ep.engine.job.watermark+2)reason=5;
  else if(!ep.engine.runtime.ready_bank[0][ep.engine.runtime.exec_stripe[0][0]])reason=6;
  else if(!ep.engine.sa_cmdReady[2])reason=7;
  goal80_ready_live[op]++;
  goal80_ready_hist[op][reason]++;
 end
 task automatic goal80_ready_report;
  longint total;
  for(integer op=0;op<74;op++)if(goal80_ready_live[op]!=0)begin
   total=0;
   for(integer reason=0;reason<9;reason++)total+=goal80_ready_hist[op][reason];
   if(total!=goal80_ready_live[op])$fatal(1,"Generic ready observations must reconcile");
   $display("GOAL80_GENERIC_READY op=%0d live=%0d feed=%0d fence=%0d in_flight=%0d tail_retire=%0d current_weight_tile=%0d retire_slots=%0d operands=%0d array_busy=%0d command_boundary=%0d",op,goal80_ready_live[op],goal80_ready_hist[op][0],goal80_ready_hist[op][1],goal80_ready_hist[op][2],goal80_ready_hist[op][3],goal80_ready_hist[op][4],goal80_ready_hist[op][5],goal80_ready_hist[op][6],goal80_ready_hist[op][7],goal80_ready_hist[op][8]);
  end
 endtask
 integer bram250_sppf_peak[0:3]='{default:0};
 for(genvar b=0;b<4;b++)begin:bram250_sppf_monitor
  always@(posedge clk)if(rst_n&&ep.engine.chain_mode)
   if(ep.engine.chain31.sppf.branches[b].align_fifo.occupancy>bram250_sppf_peak[b])
    bram250_sppf_peak[b]<=int'(ep.engine.chain31.sppf.branches[b].align_fifo.occupancy);
 end
 reg clk=0;always #5 clk=~clk;reg ui_clk=0;always #2.941176 ui_clk=~ui_clk;
 reg rst_n=0;wire op0_visible,op1_visible,protocol_error;wire[63:0]useful_products;wire[10:0]products;
 wire nr_req,nr_grant,nr_valid,nr_done,nr_error,nw_req,nw_grant,nw_take,nw_done,nw_error,nw_pending;
 wire[31:0]nr_addr,nw_addr,nw_strb;wire[15:0]nr_beats,nw_beats;wire[255:0]nr_data,nw_data;
wire nw_req_o;
wire nw_grant_i;
wire [31:0] nw_addr_o;
wire [15:0] nw_beats_o;
wire [255:0] nw_data_o;
wire [31:0] nw_strb_o;
wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i;
wire nr_req_o;
wire nr_grant_i;
wire [31:0] nr_addr_o;
wire [15:0] nr_beats_o;
wire [255:0] nr_data_i;
wire nr_valid_i,nr_done_i,nr_error_i;
reg  s_awvalid_i=0;
wire  s_awready_o;
reg [31:0] s_awaddr_i=0;
reg [3:0] s_awid_i=0;
reg [7:0] s_awlen_i=0;
reg [2:0] s_awsize_i=0;
reg [1:0] s_awburst_i=0;
reg  s_awlock_i=0;
reg [3:0] s_awcache_i=0;
reg [2:0] s_awprot_i=0;
reg [3:0] s_awqos_i=0;
reg [3:0] s_awregion_i=0;
reg  s_wvalid_i=0;
wire  s_wready_o;
reg [31:0] s_wdata_i=0;
reg [3:0] s_wstrb_i=0;
reg  s_wlast_i=0;
wire  s_bvalid_o;
reg  s_bready_i=0;
wire [1:0] s_bresp_o;
wire [3:0] s_bid_o;
reg  s_arvalid_i=0;
wire  s_arready_o;
reg [31:0] s_araddr_i=0;
reg [3:0] s_arid_i=0;
reg [7:0] s_arlen_i=0;
reg [2:0] s_arsize_i=0;
reg [1:0] s_arburst_i=0;
reg  s_arlock_i=0;
reg [3:0] s_arcache_i=0;
reg [2:0] s_arprot_i=0;
reg [3:0] s_arqos_i=0;
reg [3:0] s_arregion_i=0;
wire  s_rvalid_o;
reg  s_rready_i=0;
wire [31:0] s_rdata_o;
wire [1:0] s_rresp_o;
wire [3:0] s_rid_o;
wire  s_rlast_o;
wire  npu_wr_valid_o;
wire  npu_wr_ready_i;
wire [11:0] npu_wr_addr_o;
wire [31:0] npu_wr_data_o;
wire  npu_wr_rsp_valid_i;
wire  npu_wr_rsp_ready_o;
wire  npu_rd_valid_o;
wire  npu_rd_ready_i;
wire [11:0] npu_rd_addr_o;
wire [31:0] npu_rd_data_i;
wire  npu_rd_rsp_valid_i;
wire  npu_rd_rsp_ready_o;
 wire irq;
wire [31:0] dma_w2_addr_base_o;
wire [31:0] dma_w2_filesize_o;
wire  dma_w2_write_start_o;
wire  dma_w2_tvalid_o;
wire  dma_w2_tready_i;
wire [31:0] dma_w2_tdata_o;
wire [3:0] dma_w2_tstrb_o;
wire  dma_w2_done_i;
wire  dma_w2_error_i;
wire [31:0] dma_r3_addr_base_o;
wire [31:0] dma_r3_filesize_o;
wire  dma_r3_read_start_o;
wire  dma_r3_tvalid_i;
wire  dma_r3_tready_o;
wire [31:0] dma_r3_tdata_i;
wire  dma_r3_tlast_i;
wire [31:0] dma_r2_addr_base_o;
wire [31:0] dma_r2_filesize_o;
wire  dma_r2_read_start_o;
wire  dma_r2_tvalid_i;
wire  dma_r2_tready_o;
wire [31:0] dma_r2_tdata_i;
wire  dma_r2_tlast_i;
wire [31:0] dma_w1_addr_base_o;
wire [31:0] dma_w1_filesize_o;
wire  dma_w1_write_start_o;
wire  dma_w1_tvalid_o;
wire  dma_w1_tready_i;
wire [31:0] dma_w1_tdata_o;
wire [3:0] dma_w1_tstrb_o;
wire  dma_w1_done_i;
wire  dma_w1_error_i;
 cpu_ddr_storage_subsystem #(
        .PERIPHERAL_RESET_SEPARATE(1),
        .RESET_VECTOR_ADDR (32'h84300000),
        .BOOT_INIT_FILE(""),
        .CPU_ASYNC_CLOCK(0),
         .CPU_REGISTER_I_READ_RESP(1), .CPU_REGISTER_D_READ_RESP(1), .CPU_REGISTER_D_WRITE_RESP(1), .CPU_SYNC_DRAIN_HALT(1),
        .UART_CLOCK_HZ(170_000_000), .SD_CLOCK_HZ(170_000_000),
        .SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1),
        .CPU_SUPPORT_LOAD_BYPASS(1), .CPU_SUPPORT_MUL_BYPASS(1),
        .CPU_SUPPORT_MUL_E1_BYPASS(0), .CPU_REGISTER_MEM_COMPLETE(1),
        .CPU_EXTRA_DECODE_STAGE(1), .CPU_USE_PARTIAL_MULTIPLIER(1),
        .CPU_MUL_REDUCE_AT_WB(1),
        .CPU_REGISTERED_BRANCH_REDIRECT(1), .CPU_REGISTER_DIV_COMPLETE(1),
        .CPU_SUPPORT_REGFILE_DISTRIBUTED(2),
        .CPU_ENABLE_BRANCH_PREDICTOR(1), .CPU_ENABLE_BRANCH_PREDICTOR_REDIRECT(1),
        // DDR private data uses L1; Boot SRAM, video, MMIO and shared DMA bypass it.
        .CPU_CACHE_BOOT_ENABLE(1), .CPU_CACHE_DMA_ENABLE(0), .CPU_CHECK_EXECUTE(1),
        .CPU_L2_ENABLE(1), .CPU_L2_INDEX_BITS(10),
        .CPU_CACHE_ADDR_MIN(`SOC_CPU_PRIVATE_CACHE_BASE), .CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT),
        .ENABLE_NPU(1)
    ) cpu(
.npu_wr_valid_o(npu_wr_valid_o),
.npu_wr_ready_i(npu_wr_ready_i),
.npu_wr_addr_o(npu_wr_addr_o),
.npu_wr_data_o(npu_wr_data_o),
.npu_wr_rsp_valid_i(npu_wr_rsp_valid_i),
.npu_wr_rsp_ready_o(npu_wr_rsp_ready_o),
.npu_rd_valid_o(npu_rd_valid_o),
.npu_rd_ready_i(npu_rd_ready_i),
.npu_rd_addr_o(npu_rd_addr_o),
.npu_rd_data_i(npu_rd_data_i),
.npu_rd_rsp_valid_i(npu_rd_rsp_valid_i),
.npu_rd_rsp_ready_o(npu_rd_rsp_ready_o),
.clk_i(ui_clk),
.rst_i(!rst_n),
.ddr_init_done_i(1'b1),
.peripheral_rst_i(!rst_n),
.cpu_clk_i(ui_clk),
.cpu_intr_i(irq),
.cpu_timer_intr_i(1'b0),
.uart_rxd_i(1'b1),
.uart_txd_o(),
.sdclk_o(),
.sdcmd_io(),
.sddat_io(),
.led_bus_value_o(),
.led_bus_override_o(),
.dma_w2_addr_base_o(dma_w2_addr_base_o),
.dma_w2_filesize_o(dma_w2_filesize_o),
.dma_w2_write_start_o(dma_w2_write_start_o),
.dma_w2_tvalid_o(dma_w2_tvalid_o),
.dma_w2_tready_i(dma_w2_tready_i),
.dma_w2_tdata_o(dma_w2_tdata_o),
.dma_w2_tstrb_o(dma_w2_tstrb_o),
.dma_w2_done_i(dma_w2_done_i),
.dma_w2_error_i(dma_w2_error_i),
.dma_r3_addr_base_o(dma_r3_addr_base_o),
.dma_r3_filesize_o(dma_r3_filesize_o),
.dma_r3_read_start_o(dma_r3_read_start_o),
.dma_r3_tvalid_i(dma_r3_tvalid_i),
.dma_r3_tready_o(dma_r3_tready_o),
.dma_r3_tdata_i(dma_r3_tdata_i),
.dma_r3_tlast_i(dma_r3_tlast_i),
.dma_r2_addr_base_o(dma_r2_addr_base_o),
.dma_r2_filesize_o(dma_r2_filesize_o),
.dma_r2_read_start_o(dma_r2_read_start_o),
.dma_r2_tvalid_i(dma_r2_tvalid_i),
.dma_r2_tready_o(dma_r2_tready_o),
.dma_r2_tdata_i(dma_r2_tdata_i),
.dma_r2_tlast_i(dma_r2_tlast_i),
.dma_w1_addr_base_o(dma_w1_addr_base_o),
.dma_w1_filesize_o(dma_w1_filesize_o),
.dma_w1_write_start_o(dma_w1_write_start_o),
.dma_w1_tvalid_o(dma_w1_tvalid_o),
.dma_w1_tready_i(dma_w1_tready_i),
.dma_w1_tdata_o(dma_w1_tdata_o),
.dma_w1_tstrb_o(dma_w1_tstrb_o),
.dma_w1_done_i(dma_w1_done_i),
.dma_w1_error_i(dma_w1_error_i));
 p125_graph74_cpu_endpoint ep(
 .clk(ui_clk),.rst_n(rst_n),.npu_clk(clk),.npu_rst_n(rst_n),
 .wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
 .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
 .rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
 .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(irq),.op0_visible,.op1_visible,.protocol_error,.useful_products,.products,
.nw_req_o(nw_req_o),
.nw_grant_i(nw_grant_i),
.nw_addr_o(nw_addr_o),
.nw_beats_o(nw_beats_o),
.nw_data_o(nw_data_o),
.nw_strb_o(nw_strb_o),
.nw_take_i(nw_take_i),
.nw_done_i(nw_done_i),
.nw_error_i(nw_error_i),
.nw_pending_b_i(nw_pending_b_i),
.nr_req_o(nr_req_o),
.nr_grant_i(nr_grant_i),
.nr_addr_o(nr_addr_o),
.nr_beats_o(nr_beats_o),
.nr_data_i(nr_data_i),
.nr_valid_i(nr_valid_i),
.nr_done_i(nr_done_i),
.nr_error_i(nr_error_i));

 assign nr_req=nr_req_o;assign nr_grant_i=nr_grant;assign nr_addr=nr_addr_o;assign nr_beats=nr_beats_o;
 assign nr_data_i=nr_data;assign nr_valid_i=nr_valid;assign nr_done_i=nr_done;assign nr_error_i=nr_error;
 assign nw_req=nw_req_o;assign nw_grant_i=nw_grant;assign nw_addr=nw_addr_o;assign nw_beats=nw_beats_o;assign nw_data=nw_data_o;assign nw_strb=nw_strb_o;
 assign nw_take_i=nw_take;assign nw_done_i=nw_done;assign nw_error_i=nw_error;assign nw_pending_b_i=nw_pending;
 assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;
 shared_dma_fixture #(.DELAY(DDR_STRESS?113:37),.READ_LATENCY(DDR_STRESS?19:7),.STALL(1)) ddr(
  .clk(ui_clk),.rst_n,.inject_read_error(1'b0),.inject_write_error(1'b0),.cpu_error(1'b0),
  .c1_addr(dma_w1_addr_base_o),.c1_words(dma_w1_filesize_o),.c1_start(dma_w1_write_start_o),.c1_valid(dma_w1_tvalid_o),.c1_data(dma_w1_tdata_o),.c1_strb(dma_w1_tstrb_o),.c1_ready(dma_w1_tready_i),.c1_done(dma_w1_done_i),.c1_error(dma_w1_error_i),
  .c2_addr(dma_w2_addr_base_o),.c2_words(dma_w2_filesize_o),.c2_start(dma_w2_write_start_o),.c2_valid(dma_w2_tvalid_o),.c2_data(dma_w2_tdata_o),.c2_strb(dma_w2_tstrb_o),.c2_ready(dma_w2_tready_i),.c2_done(dma_w2_done_i),.c2_error(dma_w2_error_i),
  .cr_addr(dma_r2_addr_base_o),.cr_words(dma_r2_filesize_o),.cr_start(dma_r2_read_start_o),.cr_ready(dma_r2_tready_o),.cr_data(dma_r2_tdata_i),.cr_valid(dma_r2_tvalid_i),.cr_last(dma_r2_tlast_i),
  .nw_req_o(nw_req),.nw_grant_i(nw_grant),.nw_addr_o(nw_addr),.nw_beats_o(nw_beats),
  .nw_data_o(nw_data),.nw_strb_o(nw_strb),.nw_take_i(nw_take),.nw_done_i(nw_done),.nw_error_i(nw_error),.nw_pending_b_i(nw_pending),
  .nr_req_o(nr_req),.nr_addr_o(nr_addr),.nr_beats_o(nr_beats),.nr_grant_i(nr_grant),.nr_data_i(nr_data),.nr_valid_i(nr_valid),.nr_done_i(nr_done),.nr_error_i(nr_error));




 // Observation only. Exactly one primary bin is charged per NPU clock.
 // These bins identify the first observed blocking stage by declared
 // priority, not independent causal speedups. Busy/overlap stays separate.
 // The firmware's first/last cycle-MMIO reads delimit its ORIGINAL window.
 localparam ATTR_GROUPS=78,ATTR_BINS=14,ATTR_SIGNALS=13;

 localparam DEEP_BINS=24;
 longint deep_hist[0:ATTR_GROUPS-1][0:ATTR_BINS-1][0:DEEP_BINS-1];
 longint deep_begin[0:ATTR_GROUPS-1][0:ATTR_BINS-1][0:DEEP_BINS-1];
 longint deep_end[0:ATTR_GROUPS-1][0:ATTR_BINS-1][0:DEEP_BINS-1];
 integer deep_reason;
 longint attr_hist[0:ATTR_GROUPS-1][0:ATTR_BINS-1];
 longint attr_begin_hist[0:ATTR_GROUPS-1][0:ATTR_BINS-1];
 longint attr_end_hist[0:ATTR_GROUPS-1][0:ATTR_BINS-1];
 longint attr_busy[0:73][0:ATTR_SIGNALS-1];
 longint attr_begin_busy[0:73][0:ATTR_SIGNALS-1];
 longint attr_end_busy[0:73][0:ATTR_SIGNALS-1];
 integer attr_begin_cycle=-1,attr_end_cycle=-1;
 integer attr_op,attr_reason,attr_f;
 logic[3:0]attr_feed;
 initial begin
  for(integer g=0;g<ATTR_GROUPS;g++)for(integer b=0;b<ATTR_BINS;b++)begin

   attr_hist[g][b]=0;attr_begin_hist[g][b]=0;attr_end_hist[g][b]=0;
   for(integer d=0;d<DEEP_BINS;d++)begin deep_hist[g][b][d]=0;deep_begin[g][b][d]=0;deep_end[g][b][d]=0;end
  end
  for(integer g=0;g<74;g++)for(integer b=0;b<ATTR_SIGNALS;b++)begin
   attr_busy[g][b]=0;attr_begin_busy[g][b]=0;attr_end_busy[g][b]=0;
  end
 end
 always@(posedge clk)if(rst_n)begin
  // Sample BEFORE incrementing: cycle-MMIO values use the same preedge
  // endpoint counter. A difference of snapshots is exactly elapsed.
  if(ep.n_rd_en&&ep.n_rd_addr==12'h00c)begin
   if(attr_begin_cycle<0)begin
    attr_begin_cycle=int'(ep.cycles);
    for(integer g=0;g<ATTR_GROUPS;g++)for(integer b=0;b<ATTR_BINS;b++)attr_begin_hist[g][b]=attr_hist[g][b];

    for(integer g=0;g<74;g++)for(integer b=0;b<ATTR_SIGNALS;b++)attr_begin_busy[g][b]=attr_busy[g][b];
    for(integer g=0;g<ATTR_GROUPS;g++)for(integer b=0;b<ATTR_BINS;b++)for(integer d=0;d<DEEP_BINS;d++)deep_begin[g][b][d]=deep_hist[g][b][d];
   end
   attr_end_cycle=int'(ep.cycles);
   for(integer g=0;g<ATTR_GROUPS;g++)for(integer b=0;b<ATTR_BINS;b++)attr_end_hist[g][b]=attr_hist[g][b];

   for(integer g=0;g<74;g++)for(integer b=0;b<ATTR_SIGNALS;b++)attr_end_busy[g][b]=attr_busy[g][b];
   for(integer g=0;g<ATTR_GROUPS;g++)for(integer b=0;b<ATTR_BINS;b++)for(integer d=0;d<DEEP_BINS;d++)deep_end[g][b][d]=deep_hist[g][b][d];
  end
  attr_feed=ep.run_n?(ep.engine.sa_inValid&ep.engine.sa_inReady):4'd0;
  if($countones(attr_feed)>1)$fatal(1,"attribution: multiple physical feed owners");
  attr_op=77;attr_reason=8; // CPU/MMIO/ACK when no active producer/post
  if(ep.run_n&&!op1_visible)begin
   attr_op=74;attr_reason=9; // Concurrent prefix01, no invented split
   if(ep.engine.prefix01.copy_start)attr_reason=7;
   else if(op0_visible)attr_reason=8;
   else if(ep.engine.prefix01.enabled!=2'b11)attr_reason=2;
   else if((ep.engine.prefix01.cv&~ep.engine.prefix01.cr)!=0)attr_reason=6;
   else if((ep.engine.prefix01.pv&~ep.engine.prefix01.pr)!=0)attr_reason=7;
   else if(ep.engine.prefix01.wv!=0)attr_reason=3;
  end else if(ep.run_n&&ep.engine.state==4)begin
   attr_op=75;attr_reason=9; // Actual op31/SPPF/op35 producer chain
   if((ep.engine.f_m_valid&~ep.engine.f_m_ready)!=0)attr_reason=6;
   else if((ep.engine.f_s_valid&~ep.engine.f_s_ready)==2'b11)attr_reason=4;
   else if((ep.engine.sa_cmdValid&~ep.engine.sa_cmdReady)!=0)attr_reason=10;
   else if(ep.engine.f_s_valid!=0)attr_reason=3;
  end else if(ep.run_n&&ep.engine.job.busy)begin
   attr_op=int'(ep.engine.job.op);attr_reason=9;
   if(ep.engine.job.fence_pending)attr_reason=7;
   else if(ep.engine.job.kind==1)begin
    if(!ep.engine.job.weight_ready[0])attr_reason=2;
    else if(ep.engine.job.pixel_valid&&!ep.engine.job.pixel_ready)attr_reason=7;
    else if(ep.engine.f_m_valid[0]&&!ep.engine.f_m_ready[0])attr_reason=6;
    else if(!ep.engine.runtime.retire_credit[0])attr_reason=5;
    else if(ep.engine.runtime.ready_bank[0][ep.engine.runtime.exec_stripe[0][0]])attr_reason=10;
    else if(!ep.engine.job.window.ready_rows&&!ep.engine.job.window.exhausted)attr_reason=1;
    else if(ep.engine.runtime.exec_stripe[0]<ep.engine.runtime.stripes[0])attr_reason=3;
    else attr_reason=6;
   end else if(ep.engine.job.kind==2)attr_reason=11;
   else if(ep.engine.job.kind==4)attr_reason=12;
   else if(ep.engine.job.kind==5)attr_reason=7;
  end else if(ep.post_busy)begin attr_op=76;attr_reason=13;end
  else if(ep.run_n&&(ep.engine.state==1||ep.engine.state==3))begin attr_op=77;attr_reason=9;end
  // An accepted physical feed always takes precedence over another
  // owner's stalls. Its products emerge through the unchanged pipeline.
  if(attr_feed!=0)attr_reason=0;

  // Nested exclusive refinements. These identify observed handshake states,
  // not independent recoverable cycle savings; parent priority is unchanged.
  deep_reason=0;
  if(attr_reason!=0&&attr_op==74)begin
   if(ep.engine.prefix01.copy_start)deep_reason=1;
   else if(op0_visible)deep_reason=2;
   else if(ep.engine.prefix01.enabled!=2'b11)deep_reason=3;
   else if((ep.engine.prefix01.pv&~ep.engine.prefix01.pr)!=0)deep_reason=4;
   else if((ep.engine.prefix01.fork_valid&~ep.engine.prefix01.fork_ready)!=0)deep_reason=5;
   else if((ep.engine.prefix01.cv&~ep.engine.prefix01.cr)!=0)deep_reason=6;
   else if((ep.engine.prefix01.wv&~ep.engine.prefix01.wr)!=0)deep_reason=7;
   else if((ep.engine.sa_cmdValid&~ep.engine.sa_cmdReady)!=0)deep_reason=8;
   else if(ep.engine.prefix01.wv!=0)deep_reason=9;
   else if((ep.engine.prefix01.iv&~ep.engine.prefix01.ir)!=0)deep_reason=10;
   else if(ep.engine.prefix01.window0.load_y<=ep.engine.prefix01.window0.ymax)begin
    if(ep.engine.prefix01.camera_valid&&!ep.engine.prefix01.camera_ready)deep_reason=11;
    else if(!ep.engine.prefix01.camera_valid&&!ep.engine.prefix01.camera_done)deep_reason=12;
    else if(ep.engine.prefix01.iv==0)deep_reason=13;
    else deep_reason=14;
   end else if(ep.engine.prefix01.rt_s_valid)deep_reason=15;
   else if(ep.engine.prefix01.cdone==2'b11)deep_reason=16;
   else deep_reason=17;
  end else if(attr_reason!=0&&attr_op<74&&ep.engine.job.busy)begin
   if(ep.engine.job.kind==1)begin
    if(attr_reason==1)begin
     if(ep.engine.job.window.command_active)begin
      if(ep.engine.job.window.put)deep_reason=1;
      else if(ep.engine.job.read_owner)deep_reason=2;
      else deep_reason=3;
     end else if(ep.engine.job.window.rd_cmd)begin
      if(ep.engine.job.window.rd_cmd_ready)deep_reason=4;
      else deep_reason=5;
     end else if(ep.engine.job.window.load_y>=ep.engine.job.window.height)deep_reason=6;
     else deep_reason=7;
    end else if(attr_reason==3)begin
     if(ep.engine.job.wv&&ep.engine.job.wr)deep_reason=8;
     else if(ep.engine.runtime.pack_busy)deep_reason=9;
     else if(!ep.engine.job.wv)deep_reason=10;
     else deep_reason=11;
    end else if(attr_reason==5)begin
     if(!ep.engine.job.weight_tile_ready[0][ep.engine.job.next_weight_tile])deep_reason=12;
     else deep_reason=13;
    end else if(attr_reason==9)begin
     if(!ep.engine.job.configured)deep_reason=14;
     else if(ep.engine.job.fence_pending)deep_reason=15;
     else deep_reason=16;
    end
   end else if(ep.engine.job.kind==2)begin
    if(ep.engine.job.residual.legacy.state==0)deep_reason=1;
    else if(ep.engine.job.residual.legacy.state==1)deep_reason=ep.engine.job.residual.legacy.put?2:3;
    else if(ep.engine.job.residual.legacy.state==2)deep_reason=4;
    else if(ep.engine.job.residual.legacy.state==3)begin
     if(ep.engine.job.residual.m_valid&&!ep.engine.job.residual.m_ready)deep_reason=5;
     else deep_reason=ep.engine.job.residual.legacy.put?6:7;
    end else deep_reason=8;
   end
  end
  deep_hist[attr_op][attr_reason][deep_reason]++;
  attr_hist[attr_op][attr_reason]++;
  if(ep.run_n)begin
   for(integer f=0;f<4;f++)if(attr_feed[f])begin
    automatic integer op=f<2?f:ep.engine.prefix_runtime_phase?1:ep.engine.chain_mode?(f==2?31:35):int'(ep.engine.job.op);
    attr_busy[op][0]++;
   end
   // Generic op live observations may overlap; never sum these as cycles.
   if(ep.engine.job.busy&&ep.engine.job.kind==1)begin
    attr_f=int'(ep.engine.job.op);
    attr_busy[attr_f][1]++;
    if(!ep.engine.job.weight_ready[0])attr_busy[attr_f][2]++;
    if(!ep.engine.job.window.ready_rows&&!ep.engine.job.window.exhausted)attr_busy[attr_f][3]++;
    if(ep.engine.job.wv&&ep.engine.job.wr)attr_busy[attr_f][4]++;
    if(ep.engine.job.wv&&!ep.engine.job.wr)attr_busy[attr_f][5]++;
    if(!ep.engine.runtime.retire_credit[0]&&ep.engine.job.weight_ready[0])attr_busy[attr_f][6]++;
    if(ep.engine.f_m_valid[0]&&!ep.engine.f_m_ready[0])attr_busy[attr_f][7]++;
    if(ep.engine.job.pixel_valid&&!ep.engine.job.pixel_ready)attr_busy[attr_f][8]++;
    if(ep.engine.job.fence_pending)attr_busy[attr_f][9]++;
    if(ep.engine.runtime.ready_bank[0][ep.engine.runtime.exec_stripe[0][0]]&&ep.engine.runtime.exec_stripe[0]<ep.engine.runtime.stripes[0])attr_busy[attr_f][10]++;
    if(ep.engine.sa_cmdValid[2]&&!ep.engine.sa_cmdReady[2])attr_busy[attr_f][11]++;
    if(attr_feed[2]&&ep.engine.f_m_valid[0]&&ep.engine.f_m_ready[0])attr_busy[attr_f][12]++;
   end
  end
 end


 integer join_packets=0,join_output_packets=0,join_feed_overlap=0,join_skipped=0,join_queue_peak=0;
 always@(posedge clk)if(rst_n)begin
  if(ep.engine.job.join_queue_occupancy>join_queue_peak)join_queue_peak=ep.engine.job.join_queue_occupancy;
  if(ep.engine.job.tap_accept)join_packets++;
  if(ep.engine.job.join_output&&ep.engine.job.join_write_valid&&ep.engine.job.write_ready)begin
   join_output_packets++;
   if(|(ep.engine.sa_inValid&ep.engine.sa_inReady))join_feed_overlap++;
  end
  if(ep.engine.job.configure&&ep.engine.job.kind==2&&ep.engine.job.skip_add)join_skipped++;
 end
 task automatic attr_report;
  longint total,value;
  begin
   $display("ARCH6_FRONTIER native_beats=%0d early_words=%0d peak_ring=%0d capacity_words=128",arrival_native_beats,arrival_early_words,arrival_peak);
   $display("ARCH7_JOIN B_packets=%0d Add_packets=%0d Add_MAC_overlap=%0d deferred_commands=%0d",join_packets,join_output_packets,join_feed_overlap,join_skipped);
   if(join_packets!=33600||join_output_packets!=33600||join_skipped!=6||join_feed_overlap==0)$fatal(1,"real producer join coverage");
   $display("ARCH7_BATCH peak=%0d capacity=129",join_queue_peak);
   total=0;
   if(attr_end_cycle-attr_begin_cycle!=int'(ep.phase0_o))
    $fatal(1,"original CPU window mismatch begin=%0d end=%0d elapsed=%0d",attr_begin_cycle,attr_end_cycle,ep.phase0_o);
   for(integer g=0;g<ATTR_GROUPS;g++)for(integer b=0;b<ATTR_BINS;b++)begin
    value=attr_end_hist[g][b]-attr_begin_hist[g][b];total+=value;

    if(value!=0)$display("CPU74_ATTR_PRIMARY group=%0d bin=%0d cycles=%0d",g,b,value);
    begin
     automatic longint subtotal=0,detail;
     for(integer d=0;d<DEEP_BINS;d++)begin
      detail=deep_end[g][b][d]-deep_begin[g][b][d];subtotal+=detail;
      if(detail!=0)$display("CPU74_DEEP group=%0d primary=%0d detail=%0d cycles=%0d",g,b,d,detail);
     end
     if(subtotal!=value)$fatal(1,"nested exclusive sum mismatch");
    end
   end
   if(total!=ep.phase0_o)$fatal(1,"exclusive attribution does not sum to original window total=%0d expected=%0d",total,ep.phase0_o);
   for(integer g=0;g<74;g++)for(integer b=0;b<ATTR_SIGNALS;b++)begin
    value=attr_end_busy[g][b]-attr_begin_busy[g][b];
    if(value!=0)$display("CPU74_ATTR_BUSY op=%0d signal=%0d cycles=%0d",g,b,value);
   end
   $display("CPU74_ATTR_SUMMARY original_CPU_cycles=%0d attributed_cycles=%0d begin_cycle=%0d end_cycle=%0d exclusive=1 priority_observational=1",ep.phase0_o,total,attr_begin_cycle,attr_end_cycle);
  end
 endtask

 integer cycle=0,peak=0,cpu_reports=0,total_raw=0;reg[31:0]last_report=0;
 integer last_activity=0,last_aw=-1,last_ar=-1;reg[63:0]last_products=0;
 integer first_feed[0:73],last_feed[0:73],feed_ticks[0:73],load_ticks[0:73];
 integer last_retire0=-1,last_retire31=-1;
 integer feed0_load1=0,feed1_load0=0,feed0_retire1=0,feed1_retire0=0;
 integer feed31_load35=0,feed35_load31=0,feed31_retire35=0,feed35_retire31=0;
 // Observe accepted transactions in the complete CPU74 run. A single
 // physical array interleaves MAC work; overlap here means feed/load/retire
 // from different operators, never two independently duplicated arrays.
 always@(posedge clk)if(rst_n&&ep.run_n)begin
  for(integer f=0;f<4;f++)if(ep.engine.sa_inValid[f]&&ep.engine.sa_inReady[f])begin
   automatic integer op=f<2?f:ep.engine.prefix_runtime_phase?1:ep.engine.chain_mode?(f==2?31:35):int'(ep.engine.job.op);
   if(first_feed[op]<0)first_feed[op]=cycle;
   last_feed[op]=cycle;feed_ticks[op]++;
  end
  for(integer f=0;f<2;f++)begin
   if(ep.engine.prefix01.wv[f]&&ep.engine.prefix01.wr[f])load_ticks[f]++;
   if(!ep.engine.prefix_runtime_phase&&ep.engine.f_s_valid[f]&&ep.engine.f_s_ready[f])begin
    automatic integer op=ep.engine.chain_mode?(f==0?31:35):int'(ep.engine.job.op);
    load_ticks[op]++;
   end
  end
  if(ep.engine.prefix01.cv[0]&&ep.engine.prefix01.cr[0])last_retire0=cycle;
  if(ep.engine.sa_inValid[0]&&ep.engine.sa_inReady[0])begin
   if(ep.engine.prefix01.wv[1]&&ep.engine.prefix01.wr[1])feed0_load1++;
   if(ep.engine.prefix01.cv[1]&&ep.engine.prefix01.cr[1])feed0_retire1++;
  end
  if(ep.engine.prefix_runtime_phase&&ep.engine.sa_inValid[3]&&ep.engine.sa_inReady[3])begin
   if(ep.engine.prefix01.wv[0]&&ep.engine.prefix01.wr[0])feed1_load0++;
   if(ep.engine.prefix01.cv[0]&&ep.engine.prefix01.cr[0])feed1_retire0++;
  end
  if(ep.engine.chain_mode)begin
   if(ep.engine.f_m_valid[0]&&ep.engine.f_m_ready[0])last_retire31=cycle;
   if(ep.engine.sa_inValid[2]&&ep.engine.sa_inReady[2])begin
    if(ep.engine.f_s_valid[1]&&ep.engine.f_s_ready[1])feed31_load35++;
    if(ep.engine.f_m_valid[1]&&ep.engine.f_m_ready[1])feed31_retire35++;
   end
   if(ep.engine.sa_inValid[3]&&ep.engine.sa_inReady[3])begin
    if(ep.engine.f_s_valid[0]&&ep.engine.f_s_ready[0])feed35_load31++;
    if(ep.engine.f_m_valid[0]&&ep.engine.f_m_ready[0])feed35_retire31++;
   end
  end
 end
 GTP_GRS GRS_INST(.GRS_N(1'b1));
 integer heights[0:73],widths[0:73],channels[0:73],kinds[0:73],byte_counts[0:73],gold_offsets[0:73],raw_offsets[0:73],raw_counts[0:73],quant_offsets[0:73],activations[0:73];
 reg[31:0]destinations[0:73],expected_products[0:73];
 reg[31:0]gold_raw[0:15097599];reg[7:0]gold_quant[0:13887999],gold_act[0:24108799];
 bit op0_quant_snapshot_valid; reg[7:0]op0_quant_snapshot[0:1638399];
 bit seen_raw[0:15097599];reg[23:0]rgb[0:409599];reg[127:0]feature[0:409599];
 function automatic integer tileoff(input integer y,x,c,h,w);
  return (((((c/16)*(h/4)+y/4)*(w/4)+x/4)*4+y%4)*4+x%4)*16+c%16;
 endfunction
 function automatic[31:0]raw_value(input integer i);
  return {gold_raw[i][7:0],gold_raw[i][15:8],gold_raw[i][23:16],gold_raw[i][31:24]};
 endfunction
 task automatic check_raw(input integer op,input logic[1023:0]r,input logic[255:0]q,a,input logic[31:0]mask,input logic[23:0]tag);
  integer nt,p,pixel,ch,off,index,valid;reg[7:0]expected_q;
  begin
   nt=channels[op]<=32?1:channels[op]<=64?2:channels[op]<=128?4:8;
   for(integer t=0;t<4;t++)for(integer l=0;l<8;l++)begin
    p=int'(tag[4:0])*8+l;
    if(op==0||op==3||op==4)begin pixel=int'(tag[20:5])*64+t*16+p/16;ch=p%16;end
    else if(op==59||op==60||op==65||op==66)begin pixel=(int'(tag[20:5])/8)*64+t*16+p/16;ch=(int'(tag[20:5])%8)*16+p%16;end
    else begin pixel=(int'(tag[20:5])/nt)*32+(t/2)*16+p/16;ch=(int'(tag[20:5])%nt)*32+(t%2)*16+p%16;end
    valid=pixel<heights[op]*widths[op]&&ch<channels[op];
    if(mask[t*8+l]!==1'(valid))$fatal(1,"RAW mask op=%0d pixel=%0d channel=%0d mask=%h tag=%h",op,pixel,ch,mask,tag);
    if(valid)begin
     off=tileoff(pixel/widths[op],pixel%widths[op],ch,heights[op],widths[op]);index=raw_offsets[op]+off;expected_q=quant_offsets[op]<0?gold_act[gold_offsets[op]+off]:gold_quant[quant_offsets[op]+off];
     if(index<0||index>=15097600||seen_raw[index]||r[(t*8+l)*32+:32]!==raw_value(index)||q[(t*8+l)*8+:8]!==expected_q||a[(t*8+l)*8+:8]!==gold_act[gold_offsets[op]+off])
      $fatal(1,"RAW/quant/act op=%0d pixel=%0d ch=%0d raw=%0d expected=%0d q=%h expectedq=%h act=%h expecteda=%h index=%0d tag=%h",op,pixel,ch,$signed(r[(t*8+l)*32+:32]),$signed(raw_value(index)),q[(t*8+l)*8+:8],expected_q,a[(t*8+l)*8+:8],gold_act[gold_offsets[op]+off],index,tag);
     seen_raw[index]=1;raw_counts[op]++;total_raw++;
    end
   end
  end
 endtask
 task automatic check_visible(input integer op);
  begin
   if(kinds[op]==1&&raw_counts[op]!=byte_counts[op])$fatal(1,"RAW coverage op=%0d got=%0d expected=%0d",op,raw_counts[op],byte_counts[op]);
   if(nw_pending||ddr.aw_count!=ddr.b_count)$fatal(1,"CPU observed op%0d before final B Fence",op);
   for(integer i=0;i<byte_counts[op];i++)begin
    if(ddr.mem[destinations[op]+i]!==gold_act[gold_offsets[op]+i])$fatal(1,"CPU-visible activation op=%0d off=%0d got=%h expected=%h addr=%h",op,i,ddr.mem[destinations[op]+i],gold_act[gold_offsets[op]+i],destinations[op]+i);
    if(kinds[op]==1&&activations[op]&&
       ((op==0 ? (!op0_quant_snapshot_valid || op0_quant_snapshot[i]!==gold_quant[quant_offsets[op]+i]) :
                 (ddr.mem['h07000000+i]!==gold_quant[quant_offsets[op]+i]))))
     $fatal(1,"CPU-visible quant op=%0d off=%0d got=%h expected=%h",op,i,
       op==0?op0_quant_snapshot[i]:ddr.mem['h07000000+i],gold_quant[quant_offsets[op]+i]);
   end
   if(kinds[op]==1&&!activations[op])for(integer i=0;i<byte_counts[op];i++)if(ddr.mem['h07000000+i]!==8'ha5)$fatal(1,"linear head wrote public quant op=%0d",op);
   for(integer i=1;i<=256;i++)if(ddr.mem[destinations[op]-i]!==8'ha5)$fatal(1,"frozen producer guard overwritten op=%0d",op);
   if(op==1)begin
    for(integer p=0;p<409600;p++)begin
     automatic integer off=tileoff(p/640,p%640,0,640,640);
     for(integer b=0;b<3;b++)if(ddr.mem['h02400000+p*3+b]!==rgb[p][b*8+:8])$fatal(1,"resize mirror %0d",p);
     for(integer b=0;b<16;b++)if(ddr.mem['h00400000+off+b]!==feature[p][b*8+:8])$fatal(1,"input mirror %0d",p);
    end
   end
   // The first FreeRTOS report closes op0 and op1 together.  Keep the
   // live public quant window intact until op1 has been checked; clearing it
   // after op0 would erase the next legal result in the same report edge.
   if(kinds[op]==1&&op!=0)for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;
  end
 endtask
 always@(posedge clk)begin
  cycle<=cycle+1;
  if(rst_n)begin
   if(last_aw!=ddr.aw_count||last_ar!=ddr.ar_count||last_products!=useful_products)begin
    last_activity=cycle;last_aw=ddr.aw_count;last_ar=ddr.ar_count;last_products=useful_products;
   end
   // CPU MMIO progress is real forward progress during FreeRTOS
      // startup: console_puts legitimately polls UART_STATUS while the TX
      // serializer drains a byte.  The original endpoint watchdog only
      // watched DDR/NPU counters and could abort in the middle of a valid
      // UART transfer.  Keep the watchdog active once MMIO also goes quiet.
      if ((cpu.c_d_arvalid&&cpu.c_d_arready) || (cpu.c_d_awvalid&&cpu.c_d_awready))
        last_activity=cycle;
      if(ep.run_n&&cycle-last_activity>100000)begin
      $display("C10_STALL_SNAPSHOT cycle=%0d run_n=%b started=%b op0_visible=%b op1_visible=%b protocol_error=%b state=%0d job_op=%0d loaded_rows=%0d camera_done=%b ingress_done=%b wdone0=%b sw_valid0=%b sw_fence0=%b sw_ack0=%b ddr_aw=%0d ddr_ar=%0d ddr_b=%0d",
        cycle,ep.run_n,ep.started,ep.op0_visible,ep.op1_visible,ep.protocol_error,
        ep.engine.state,ep.engine.job_op,ep.engine.job.window.load_y,
        ep.engine.prefix01.camera_done,ep.engine.prefix01.ingress_done,
        ep.engine.prefix01.wdone[0],ep.engine.sw_valid[0],ep.engine.sw_fence[0],ep.engine.sw_ack[0],
        ddr.aw_count,ddr.ar_count,ddr.b_count);
      $fatal(1,"CPU74 stalled job=%0d state=%0d loaded_rows=%0d free_before=%0d ymax=%0d tile=%0d base_y=%0d base_x=%0d",ep.engine.job_op,ep.engine.state,ep.engine.job.window.load_y,ep.engine.job.window.free_before,ep.engine.job.window.ymax,ep.engine.job.window.tile_pixel,ep.engine.job.window.base_y,ep.engine.job.window.base_x);
    end
   if(products>peak)peak=products;
   if(protocol_error)begin $display("CPU74_POST_ERROR dma=%b post_state=%0d post_offset=%h phase_half=%b",ep.post_dma_error,ep.post.state_r,ep.post_raddr,ep.post_half);end
   if(protocol_error)$fatal(1,"CPU74 protocol state=%0d job=%0d kind=%0d control=%b joberr=%b jobctrl=%b window=%b raster=%b weights=%b retire=%b mirror=%b add=%b copy=%b writer=%b shared=%b prefix=%b chain=%b rt=%b",ep.engine.state,ep.engine.job_op,ep.engine.job.kind,ep.engine.control_error,ep.engine.job_error,ep.engine.job.control_error,ep.engine.job.we,ep.engine.job.raster_error,ep.engine.job.weight_error,ep.engine.job.retire_error,ep.engine.job.mirror_error,ep.engine.job.le,ep.engine.job.ce,ep.engine.job.write_error,ep.engine.core_error,ep.engine.prefix_error,ep.engine.p31_protocol_error,ep.engine.f_protocol_error);
   if(ep.op0_visible&&!op0_quant_snapshot_valid)begin
    for(integer i=0;i<1638400;i++)op0_quant_snapshot[i]=ddr.mem['h07000000+i];
    op0_quant_snapshot_valid=1'b1;
    $display("SIM_ONLY_OP0_QUANT_SNAPSHOT first=%h second=%h",op0_quant_snapshot[0],op0_quant_snapshot[1]);
   end
   if(ep.engine.prefix01.cv[0]&&ep.engine.prefix01.cr[0])check_raw(0,ep.engine.prefix01.craw[0],ep.engine.prefix01.cq[0],ep.engine.prefix01.ca[0],ep.engine.prefix01.cmask[0],ep.engine.prefix01.ctag[0]);
   if(ep.engine.prefix01.cv[1]&&ep.engine.prefix01.cr[1])check_raw(1,ep.engine.prefix01.craw[1],ep.engine.prefix01.cq[1],ep.engine.prefix01.ca[1],ep.engine.prefix01.cmask[1],ep.engine.prefix01.ctag[1]);
   for(integer f=0;f<2;f++)if(!ep.engine.prefix_runtime_phase&&ep.engine.f_m_valid[f]&&ep.engine.f_m_ready[f])
    check_raw(ep.engine.chain_mode?(f==0?31:35):int'(ep.engine.job.op),ep.engine.f_m_raw[f],ep.engine.f_m_quant[f],ep.engine.f_m_activated[f],ep.engine.f_m_mask[f],ep.engine.f_m_tag[f]);
   if(ep.report_o!=last_report)begin
    if(ep.report_o[31:20]==12'hbad)$fatal(1,"CPU74 firmware failure %h state=%0d job=%0d products=%0d visible=%b op=%0d",ep.report_o,ep.engine.state,ep.engine.job_op,useful_products,ep.gvisible,ep.gop);
    if(ep.report_o[31:24]==8'h91)begin
     if(cpu_reports==0)begin
      check_visible(0);
      $display("CPU74_OP_PASS op=0 cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cycle,raw_counts[0],expected_products[0],ddr.aw_count,ddr.b_count,feed_ticks[0],load_ticks[0],first_feed[0],last_feed[0]);
      check_visible(1);
      $display("CPU74_OP_PASS op=1 cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cycle,raw_counts[1],expected_products[1],ddr.aw_count,ddr.b_count,feed_ticks[1],load_ticks[1],first_feed[1],last_feed[1]);
      cpu_reports=2;
     end else begin
      if(ep.report_o[23:0]!=cpu_reports)$fatal(1,"CPU completion order expected%0d got%h",cpu_reports,ep.report_o);
      check_visible(cpu_reports);
      $display("CPU74_OP_PASS op=%0d cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cpu_reports,cycle,raw_counts[cpu_reports],expected_products[cpu_reports],ddr.aw_count,ddr.b_count,feed_ticks[cpu_reports],load_ticks[cpu_reports],first_feed[cpu_reports],last_feed[cpu_reports]);
      cpu_reports++;
     end
    end
    last_report=ep.report_o;
   end
   if(cycle%1000000==0)$display("CPU74_PROGRESS cycles=%0d reports=%0d job=%0d state=%0d pixels=%0d prod=%0d",cycle,cpu_reports,ep.engine.job_op,ep.engine.state,total_raw,useful_products);
  end
 end
 integer sim_mmio_debug_count=0;
 always@(posedge ui_clk)if(rst_n)begin
  if(cpu.c_d_arvalid&&cpu.c_d_arready&&cpu.c_d_araddr[31:28]==4'h1&&sim_mmio_debug_count<8)begin
   $display("CPU_MMIO_READ pc=%h addr=%h",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_araddr);
   sim_mmio_debug_count=sim_mmio_debug_count+1;
  end
  if(cpu.c_d_awvalid&&cpu.c_d_awready&&cpu.c_d_awaddr[31:28]==4'h1&&sim_mmio_debug_count<8)begin
   $display("CPU_MMIO_WRITE pc=%h addr=%h data=%h strb=%h",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_awaddr,cpu.c_d_wdata,cpu.c_d_wstrb);
   sim_mmio_debug_count=sim_mmio_debug_count+1;
  end
 end
 integer sim_expected_ecall_count=0; integer sim_expected_timer_count=0;
 always@(posedge ui_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==4'd9)begin
  if(cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception && cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code==32'h0000000b) begin
   sim_expected_ecall_count=sim_expected_ecall_count+1;
  end else if(!cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception && cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code==32'h00000000 && cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_buffer_i_valid) begin
   sim_expected_timer_count=sim_expected_timer_count+1;
  end else begin
    $display("CPU_UNEXPECTED_TRAP pc=%h code=%h exception=%b tval=%h",cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_pc,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_tval);
    $fatal(1,"CPU committed unexpected trap");
  end
 end
 initial begin
  string rawfile,qfile,actfile,indir,boot;integer fd,n;
  if(!$value$plusargs("RAW=%s",rawfile)||!$value$plusargs("QUANT=%s",qfile)||!$value$plusargs("REFERENCE=%s",actfile)||!$value$plusargs("DATA=%s",indir)||!$value$plusargs("BOOT=%s",boot))$fatal(1,"missing graph74 independent files");
  fd=$fopen(rawfile,"rb");n=$fread(gold_raw,fd,0,15097600);$fclose(fd);if(n!=60390400)$fatal(1,"RAW oracle length %0d",n);
  fd=$fopen(qfile,"rb");n=$fread(gold_quant,fd,0,13888000);$fclose(fd);if(n!=13888000)$fatal(1,"quant oracle length");
  fd=$fopen(actfile,"rb");n=$fread(gold_act,fd,0,24108800);$fclose(fd);if(n!=24108800)$fatal(1,"activation oracle length");
  $readmemh({indir,"/rgb.mem"},rgb);$readmemh({indir,"/feature.mem"},feature);
  $readmemh(boot,cpu.u_boot_sram.mem_i);$readmemh(boot,cpu.u_boot_sram.mem_d);
  heights[0]=320;
  widths[0]=320;
  channels[0]=16;
  kinds[0]=1;
  byte_counts[0]=1638400;
  gold_offsets[0]=6553600;
  raw_offsets[0]=0;
  quant_offsets[0]=0;
  activations[0]=1;
  destinations[0]=18088192;
  expected_products[0]=44236800;
  heights[1]=160;
  widths[1]=160;
  channels[1]=32;
  kinds[1]=1;
  byte_counts[1]=819200;
  gold_offsets[1]=8192000;
  raw_offsets[1]=1638400;
  quant_offsets[1]=1638400;
  activations[1]=1;
  destinations[1]=19726848;
  expected_products[1]=117964800;
  heights[2]=160;
  widths[2]=160;
  channels[2]=32;
  kinds[2]=1;
  byte_counts[2]=819200;
  gold_offsets[2]=9011200;
  raw_offsets[2]=2457600;
  quant_offsets[2]=2457600;
  activations[2]=1;
  destinations[2]=20546304;
  expected_products[2]=26214400;
  heights[3]=160;
  widths[3]=160;
  channels[3]=16;
  kinds[3]=1;
  byte_counts[3]=409600;
  gold_offsets[3]=9830400;
  raw_offsets[3]=3276800;
  quant_offsets[3]=3276800;
  activations[3]=1;
  destinations[3]=21365760;
  expected_products[3]=58982400;
  heights[4]=160;
  widths[4]=160;
  channels[4]=16;
  kinds[4]=1;
  byte_counts[4]=409600;
  gold_offsets[4]=10240000;
  raw_offsets[4]=3686400;
  quant_offsets[4]=3686400;
  activations[4]=1;
  destinations[4]=21775616;
  expected_products[4]=58982400;
  heights[5]=160;
  widths[5]=160;
  channels[5]=16;
  kinds[5]=2;
  byte_counts[5]=409600;
  gold_offsets[5]=10649600;
  raw_offsets[5]=-1;
  quant_offsets[5]=-1;
  activations[5]=0;
  destinations[5]=22185472;
  expected_products[5]=0;
  heights[6]=160;
  widths[6]=160;
  channels[6]=32;
  kinds[6]=1;
  byte_counts[6]=819200;
  gold_offsets[6]=11059200;
  raw_offsets[6]=4096000;
  quant_offsets[6]=4096000;
  activations[6]=1;
  destinations[6]=22595328;
  expected_products[6]=39321600;
  heights[7]=80;
  widths[7]=80;
  channels[7]=64;
  kinds[7]=1;
  byte_counts[7]=409600;
  gold_offsets[7]=11878400;
  raw_offsets[7]=4915200;
  quant_offsets[7]=4915200;
  activations[7]=1;
  destinations[7]=23414784;
  expected_products[7]=117964800;
  heights[8]=80;
  widths[8]=80;
  channels[8]=64;
  kinds[8]=1;
  byte_counts[8]=409600;
  gold_offsets[8]=12288000;
  raw_offsets[8]=5324800;
  quant_offsets[8]=5324800;
  activations[8]=1;
  destinations[8]=23824640;
  expected_products[8]=26214400;
  heights[9]=80;
  widths[9]=80;
  channels[9]=32;
  kinds[9]=1;
  byte_counts[9]=204800;
  gold_offsets[9]=12697600;
  raw_offsets[9]=5734400;
  quant_offsets[9]=5734400;
  activations[9]=1;
  destinations[9]=24234496;
  expected_products[9]=58982400;
  heights[10]=80;
  widths[10]=80;
  channels[10]=32;
  kinds[10]=1;
  byte_counts[10]=204800;
  gold_offsets[10]=12902400;
  raw_offsets[10]=5939200;
  quant_offsets[10]=5939200;
  activations[10]=1;
  destinations[10]=24439552;
  expected_products[10]=58982400;
  heights[11]=80;
  widths[11]=80;
  channels[11]=32;
  kinds[11]=2;
  byte_counts[11]=204800;
  gold_offsets[11]=13107200;
  raw_offsets[11]=-1;
  quant_offsets[11]=-1;
  activations[11]=0;
  destinations[11]=24644608;
  expected_products[11]=0;
  heights[12]=80;
  widths[12]=80;
  channels[12]=32;
  kinds[12]=1;
  byte_counts[12]=204800;
  gold_offsets[12]=13312000;
  raw_offsets[12]=6144000;
  quant_offsets[12]=6144000;
  activations[12]=1;
  destinations[12]=24849664;
  expected_products[12]=58982400;
  heights[13]=80;
  widths[13]=80;
  channels[13]=32;
  kinds[13]=1;
  byte_counts[13]=204800;
  gold_offsets[13]=13516800;
  raw_offsets[13]=6348800;
  quant_offsets[13]=6348800;
  activations[13]=1;
  destinations[13]=25054720;
  expected_products[13]=58982400;
  heights[14]=80;
  widths[14]=80;
  channels[14]=32;
  kinds[14]=2;
  byte_counts[14]=204800;
  gold_offsets[14]=13721600;
  raw_offsets[14]=-1;
  quant_offsets[14]=-1;
  activations[14]=0;
  destinations[14]=25259776;
  expected_products[14]=0;
  heights[15]=80;
  widths[15]=80;
  channels[15]=64;
  kinds[15]=1;
  byte_counts[15]=409600;
  gold_offsets[15]=13926400;
  raw_offsets[15]=6553600;
  quant_offsets[15]=6553600;
  activations[15]=1;
  destinations[15]=25464832;
  expected_products[15]=52428800;
  heights[16]=40;
  widths[16]=40;
  channels[16]=128;
  kinds[16]=1;
  byte_counts[16]=204800;
  gold_offsets[16]=14336000;
  raw_offsets[16]=6963200;
  quant_offsets[16]=6963200;
  activations[16]=1;
  destinations[16]=25874688;
  expected_products[16]=117964800;
  heights[17]=40;
  widths[17]=40;
  channels[17]=128;
  kinds[17]=1;
  byte_counts[17]=204800;
  gold_offsets[17]=14540800;
  raw_offsets[17]=7168000;
  quant_offsets[17]=7168000;
  activations[17]=1;
  destinations[17]=26079744;
  expected_products[17]=26214400;
  heights[18]=40;
  widths[18]=40;
  channels[18]=64;
  kinds[18]=1;
  byte_counts[18]=102400;
  gold_offsets[18]=14745600;
  raw_offsets[18]=7372800;
  quant_offsets[18]=7372800;
  activations[18]=1;
  destinations[18]=26284800;
  expected_products[18]=58982400;
  heights[19]=40;
  widths[19]=40;
  channels[19]=64;
  kinds[19]=1;
  byte_counts[19]=102400;
  gold_offsets[19]=14848000;
  raw_offsets[19]=7475200;
  quant_offsets[19]=7475200;
  activations[19]=1;
  destinations[19]=26387456;
  expected_products[19]=58982400;
  heights[20]=40;
  widths[20]=40;
  channels[20]=64;
  kinds[20]=2;
  byte_counts[20]=102400;
  gold_offsets[20]=14950400;
  raw_offsets[20]=-1;
  quant_offsets[20]=-1;
  activations[20]=0;
  destinations[20]=26490112;
  expected_products[20]=0;
  heights[21]=40;
  widths[21]=40;
  channels[21]=64;
  kinds[21]=1;
  byte_counts[21]=102400;
  gold_offsets[21]=15052800;
  raw_offsets[21]=7577600;
  quant_offsets[21]=7577600;
  activations[21]=1;
  destinations[21]=26592768;
  expected_products[21]=58982400;
  heights[22]=40;
  widths[22]=40;
  channels[22]=64;
  kinds[22]=1;
  byte_counts[22]=102400;
  gold_offsets[22]=15155200;
  raw_offsets[22]=7680000;
  quant_offsets[22]=7680000;
  activations[22]=1;
  destinations[22]=26695424;
  expected_products[22]=58982400;
  heights[23]=40;
  widths[23]=40;
  channels[23]=64;
  kinds[23]=2;
  byte_counts[23]=102400;
  gold_offsets[23]=15257600;
  raw_offsets[23]=-1;
  quant_offsets[23]=-1;
  activations[23]=0;
  destinations[23]=26798080;
  expected_products[23]=0;
  heights[24]=40;
  widths[24]=40;
  channels[24]=128;
  kinds[24]=1;
  byte_counts[24]=204800;
  gold_offsets[24]=15360000;
  raw_offsets[24]=7782400;
  quant_offsets[24]=7782400;
  activations[24]=1;
  destinations[24]=26900736;
  expected_products[24]=52428800;
  heights[25]=20;
  widths[25]=20;
  channels[25]=256;
  kinds[25]=1;
  byte_counts[25]=102400;
  gold_offsets[25]=15564800;
  raw_offsets[25]=7987200;
  quant_offsets[25]=7987200;
  activations[25]=1;
  destinations[25]=27105792;
  expected_products[25]=117964800;
  heights[26]=20;
  widths[26]=20;
  channels[26]=256;
  kinds[26]=1;
  byte_counts[26]=102400;
  gold_offsets[26]=15667200;
  raw_offsets[26]=8089600;
  quant_offsets[26]=8089600;
  activations[26]=1;
  destinations[26]=27208448;
  expected_products[26]=26214400;
  heights[27]=20;
  widths[27]=20;
  channels[27]=128;
  kinds[27]=1;
  byte_counts[27]=51200;
  gold_offsets[27]=15769600;
  raw_offsets[27]=8192000;
  quant_offsets[27]=8192000;
  activations[27]=1;
  destinations[27]=27311104;
  expected_products[27]=58982400;
  heights[28]=20;
  widths[28]=20;
  channels[28]=128;
  kinds[28]=1;
  byte_counts[28]=51200;
  gold_offsets[28]=15820800;
  raw_offsets[28]=8243200;
  quant_offsets[28]=8243200;
  activations[28]=1;
  destinations[28]=27362560;
  expected_products[28]=58982400;
  heights[29]=20;
  widths[29]=20;
  channels[29]=128;
  kinds[29]=2;
  byte_counts[29]=51200;
  gold_offsets[29]=15872000;
  raw_offsets[29]=-1;
  quant_offsets[29]=-1;
  activations[29]=0;
  destinations[29]=27414016;
  expected_products[29]=0;
  heights[30]=20;
  widths[30]=20;
  channels[30]=256;
  kinds[30]=1;
  byte_counts[30]=102400;
  gold_offsets[30]=15923200;
  raw_offsets[30]=8294400;
  quant_offsets[30]=8294400;
  activations[30]=1;
  destinations[30]=27465472;
  expected_products[30]=39321600;
  heights[31]=20;
  widths[31]=20;
  channels[31]=128;
  kinds[31]=1;
  byte_counts[31]=51200;
  gold_offsets[31]=16025600;
  raw_offsets[31]=8396800;
  quant_offsets[31]=8396800;
  activations[31]=1;
  destinations[31]=27568128;
  expected_products[31]=13107200;
  heights[32]=20;
  widths[32]=20;
  channels[32]=128;
  kinds[32]=3;
  byte_counts[32]=51200;
  gold_offsets[32]=16076800;
  raw_offsets[32]=-1;
  quant_offsets[32]=-1;
  activations[32]=0;
  destinations[32]=27619584;
  expected_products[32]=0;
  heights[33]=20;
  widths[33]=20;
  channels[33]=128;
  kinds[33]=3;
  byte_counts[33]=51200;
  gold_offsets[33]=16128000;
  raw_offsets[33]=-1;
  quant_offsets[33]=-1;
  activations[33]=0;
  destinations[33]=27671040;
  expected_products[33]=0;
  heights[34]=20;
  widths[34]=20;
  channels[34]=128;
  kinds[34]=3;
  byte_counts[34]=51200;
  gold_offsets[34]=16179200;
  raw_offsets[34]=-1;
  quant_offsets[34]=-1;
  activations[34]=0;
  destinations[34]=27722496;
  expected_products[34]=0;
  heights[35]=20;
  widths[35]=20;
  channels[35]=256;
  kinds[35]=1;
  byte_counts[35]=102400;
  gold_offsets[35]=16230400;
  raw_offsets[35]=8448000;
  quant_offsets[35]=8448000;
  activations[35]=1;
  destinations[35]=27773952;
  expected_products[35]=52428800;
  heights[36]=40;
  widths[36]=40;
  channels[36]=256;
  kinds[36]=4;
  byte_counts[36]=409600;
  gold_offsets[36]=16332800;
  raw_offsets[36]=-1;
  quant_offsets[36]=-1;
  activations[36]=0;
  destinations[36]=27876608;
  expected_products[36]=0;
  heights[37]=40;
  widths[37]=40;
  channels[37]=128;
  kinds[37]=1;
  byte_counts[37]=204800;
  gold_offsets[37]=16742400;
  raw_offsets[37]=8550400;
  quant_offsets[37]=8550400;
  activations[37]=1;
  destinations[37]=28286464;
  expected_products[37]=78643200;
  heights[38]=40;
  widths[38]=40;
  channels[38]=64;
  kinds[38]=1;
  byte_counts[38]=102400;
  gold_offsets[38]=16947200;
  raw_offsets[38]=8755200;
  quant_offsets[38]=8755200;
  activations[38]=1;
  destinations[38]=28491520;
  expected_products[38]=58982400;
  heights[39]=40;
  widths[39]=40;
  channels[39]=64;
  kinds[39]=1;
  byte_counts[39]=102400;
  gold_offsets[39]=17049600;
  raw_offsets[39]=8857600;
  quant_offsets[39]=8857600;
  activations[39]=1;
  destinations[39]=28594176;
  expected_products[39]=58982400;
  heights[40]=40;
  widths[40]=40;
  channels[40]=128;
  kinds[40]=1;
  byte_counts[40]=204800;
  gold_offsets[40]=17152000;
  raw_offsets[40]=8960000;
  quant_offsets[40]=8960000;
  activations[40]=1;
  destinations[40]=28696832;
  expected_products[40]=39321600;
  heights[41]=80;
  widths[41]=80;
  channels[41]=128;
  kinds[41]=4;
  byte_counts[41]=819200;
  gold_offsets[41]=17356800;
  raw_offsets[41]=-1;
  quant_offsets[41]=-1;
  activations[41]=0;
  destinations[41]=28901888;
  expected_products[41]=0;
  heights[42]=80;
  widths[42]=80;
  channels[42]=64;
  kinds[42]=1;
  byte_counts[42]=409600;
  gold_offsets[42]=18176000;
  raw_offsets[42]=9164800;
  quant_offsets[42]=9164800;
  activations[42]=1;
  destinations[42]=29721344;
  expected_products[42]=78643200;
  heights[43]=80;
  widths[43]=80;
  channels[43]=32;
  kinds[43]=1;
  byte_counts[43]=204800;
  gold_offsets[43]=18585600;
  raw_offsets[43]=9574400;
  quant_offsets[43]=9574400;
  activations[43]=1;
  destinations[43]=30131200;
  expected_products[43]=58982400;
  heights[44]=80;
  widths[44]=80;
  channels[44]=32;
  kinds[44]=1;
  byte_counts[44]=204800;
  gold_offsets[44]=18790400;
  raw_offsets[44]=9779200;
  quant_offsets[44]=9779200;
  activations[44]=1;
  destinations[44]=30336256;
  expected_products[44]=58982400;
  heights[45]=80;
  widths[45]=80;
  channels[45]=64;
  kinds[45]=1;
  byte_counts[45]=409600;
  gold_offsets[45]=18995200;
  raw_offsets[45]=9984000;
  quant_offsets[45]=9984000;
  activations[45]=1;
  destinations[45]=30541312;
  expected_products[45]=39321600;
  heights[46]=40;
  widths[46]=40;
  channels[46]=64;
  kinds[46]=1;
  byte_counts[46]=102400;
  gold_offsets[46]=19404800;
  raw_offsets[46]=10393600;
  quant_offsets[46]=10393600;
  activations[46]=1;
  destinations[46]=30951168;
  expected_products[46]=58982400;
  heights[47]=40;
  widths[47]=40;
  channels[47]=128;
  kinds[47]=1;
  byte_counts[47]=204800;
  gold_offsets[47]=19507200;
  raw_offsets[47]=10496000;
  quant_offsets[47]=10496000;
  activations[47]=1;
  destinations[47]=31053824;
  expected_products[47]=39321600;
  heights[48]=40;
  widths[48]=40;
  channels[48]=64;
  kinds[48]=1;
  byte_counts[48]=102400;
  gold_offsets[48]=19712000;
  raw_offsets[48]=10700800;
  quant_offsets[48]=10700800;
  activations[48]=1;
  destinations[48]=31258880;
  expected_products[48]=58982400;
  heights[49]=40;
  widths[49]=40;
  channels[49]=64;
  kinds[49]=1;
  byte_counts[49]=102400;
  gold_offsets[49]=19814400;
  raw_offsets[49]=10803200;
  quant_offsets[49]=10803200;
  activations[49]=1;
  destinations[49]=31361536;
  expected_products[49]=58982400;
  heights[50]=40;
  widths[50]=40;
  channels[50]=128;
  kinds[50]=1;
  byte_counts[50]=204800;
  gold_offsets[50]=19916800;
  raw_offsets[50]=10905600;
  quant_offsets[50]=10905600;
  activations[50]=1;
  destinations[50]=31464192;
  expected_products[50]=39321600;
  heights[51]=20;
  widths[51]=20;
  channels[51]=128;
  kinds[51]=1;
  byte_counts[51]=51200;
  gold_offsets[51]=20121600;
  raw_offsets[51]=11110400;
  quant_offsets[51]=11110400;
  activations[51]=1;
  destinations[51]=31669248;
  expected_products[51]=58982400;
  heights[52]=20;
  widths[52]=20;
  channels[52]=256;
  kinds[52]=1;
  byte_counts[52]=102400;
  gold_offsets[52]=20172800;
  raw_offsets[52]=11161600;
  quant_offsets[52]=11161600;
  activations[52]=1;
  destinations[52]=31720704;
  expected_products[52]=39321600;
  heights[53]=20;
  widths[53]=20;
  channels[53]=128;
  kinds[53]=1;
  byte_counts[53]=51200;
  gold_offsets[53]=20275200;
  raw_offsets[53]=11264000;
  quant_offsets[53]=11264000;
  activations[53]=1;
  destinations[53]=31823360;
  expected_products[53]=58982400;
  heights[54]=20;
  widths[54]=20;
  channels[54]=128;
  kinds[54]=1;
  byte_counts[54]=51200;
  gold_offsets[54]=20326400;
  raw_offsets[54]=11315200;
  quant_offsets[54]=11315200;
  activations[54]=1;
  destinations[54]=31874816;
  expected_products[54]=58982400;
  heights[55]=20;
  widths[55]=20;
  channels[55]=256;
  kinds[55]=1;
  byte_counts[55]=102400;
  gold_offsets[55]=20377600;
  raw_offsets[55]=11366400;
  quant_offsets[55]=11366400;
  activations[55]=1;
  destinations[55]=31926272;
  expected_products[55]=39321600;
  heights[56]=80;
  widths[56]=80;
  channels[56]=64;
  kinds[56]=1;
  byte_counts[56]=409600;
  gold_offsets[56]=20480000;
  raw_offsets[56]=11468800;
  quant_offsets[56]=11468800;
  activations[56]=1;
  destinations[56]=32028928;
  expected_products[56]=235929600;
  heights[57]=80;
  widths[57]=80;
  channels[57]=64;
  kinds[57]=1;
  byte_counts[57]=409600;
  gold_offsets[57]=20889600;
  raw_offsets[57]=11878400;
  quant_offsets[57]=11878400;
  activations[57]=1;
  destinations[57]=32438784;
  expected_products[57]=235929600;
  heights[58]=80;
  widths[58]=80;
  channels[58]=64;
  kinds[58]=1;
  byte_counts[58]=409600;
  gold_offsets[58]=21299200;
  raw_offsets[58]=12288000;
  quant_offsets[58]=-1;
  activations[58]=0;
  destinations[58]=32848640;
  expected_products[58]=26214400;
  heights[59]=80;
  widths[59]=80;
  channels[59]=80;
  kinds[59]=1;
  byte_counts[59]=512000;
  gold_offsets[59]=21708800;
  raw_offsets[59]=12697600;
  quant_offsets[59]=12288000;
  activations[59]=1;
  destinations[59]=33258496;
  expected_products[59]=294912000;
  heights[60]=80;
  widths[60]=80;
  channels[60]=80;
  kinds[60]=1;
  byte_counts[60]=512000;
  gold_offsets[60]=22220800;
  raw_offsets[60]=13209600;
  quant_offsets[60]=12800000;
  activations[60]=1;
  destinations[60]=33770752;
  expected_products[60]=368640000;
  heights[61]=80;
  widths[61]=80;
  channels[61]=80;
  kinds[61]=1;
  byte_counts[61]=512000;
  gold_offsets[61]=22732800;
  raw_offsets[61]=13721600;
  quant_offsets[61]=-1;
  activations[61]=0;
  destinations[61]=34283008;
  expected_products[61]=40960000;
  heights[62]=40;
  widths[62]=40;
  channels[62]=64;
  kinds[62]=1;
  byte_counts[62]=102400;
  gold_offsets[62]=23244800;
  raw_offsets[62]=14233600;
  quant_offsets[62]=13312000;
  activations[62]=1;
  destinations[62]=34795264;
  expected_products[62]=117964800;
  heights[63]=40;
  widths[63]=40;
  channels[63]=64;
  kinds[63]=1;
  byte_counts[63]=102400;
  gold_offsets[63]=23347200;
  raw_offsets[63]=14336000;
  quant_offsets[63]=13414400;
  activations[63]=1;
  destinations[63]=34897920;
  expected_products[63]=58982400;
  heights[64]=40;
  widths[64]=40;
  channels[64]=64;
  kinds[64]=1;
  byte_counts[64]=102400;
  gold_offsets[64]=23449600;
  raw_offsets[64]=14438400;
  quant_offsets[64]=-1;
  activations[64]=0;
  destinations[64]=35000576;
  expected_products[64]=6553600;
  heights[65]=40;
  widths[65]=40;
  channels[65]=80;
  kinds[65]=1;
  byte_counts[65]=128000;
  gold_offsets[65]=23552000;
  raw_offsets[65]=14540800;
  quant_offsets[65]=13516800;
  activations[65]=1;
  destinations[65]=35103232;
  expected_products[65]=147456000;
  heights[66]=40;
  widths[66]=40;
  channels[66]=80;
  kinds[66]=1;
  byte_counts[66]=128000;
  gold_offsets[66]=23680000;
  raw_offsets[66]=14668800;
  quant_offsets[66]=13644800;
  activations[66]=1;
  destinations[66]=35231488;
  expected_products[66]=92160000;
  heights[67]=40;
  widths[67]=40;
  channels[67]=80;
  kinds[67]=1;
  byte_counts[67]=128000;
  gold_offsets[67]=23808000;
  raw_offsets[67]=14796800;
  quant_offsets[67]=-1;
  activations[67]=0;
  destinations[67]=35359744;
  expected_products[67]=10240000;
  heights[68]=20;
  widths[68]=20;
  channels[68]=64;
  kinds[68]=1;
  byte_counts[68]=25600;
  gold_offsets[68]=23936000;
  raw_offsets[68]=14924800;
  quant_offsets[68]=13772800;
  activations[68]=1;
  destinations[68]=35488000;
  expected_products[68]=58982400;
  heights[69]=20;
  widths[69]=20;
  channels[69]=64;
  kinds[69]=1;
  byte_counts[69]=25600;
  gold_offsets[69]=23961600;
  raw_offsets[69]=14950400;
  quant_offsets[69]=13798400;
  activations[69]=1;
  destinations[69]=35513856;
  expected_products[69]=14745600;
  heights[70]=20;
  widths[70]=20;
  channels[70]=64;
  kinds[70]=1;
  byte_counts[70]=25600;
  gold_offsets[70]=23987200;
  raw_offsets[70]=14976000;
  quant_offsets[70]=-1;
  activations[70]=0;
  destinations[70]=35539712;
  expected_products[70]=1638400;
  heights[71]=20;
  widths[71]=20;
  channels[71]=80;
  kinds[71]=1;
  byte_counts[71]=32000;
  gold_offsets[71]=24012800;
  raw_offsets[71]=15001600;
  quant_offsets[71]=13824000;
  activations[71]=1;
  destinations[71]=35565568;
  expected_products[71]=73728000;
  heights[72]=20;
  widths[72]=20;
  channels[72]=80;
  kinds[72]=1;
  byte_counts[72]=32000;
  gold_offsets[72]=24044800;
  raw_offsets[72]=15033600;
  quant_offsets[72]=13856000;
  activations[72]=1;
  destinations[72]=35597824;
  expected_products[72]=23040000;
  heights[73]=20;
  widths[73]=20;
  channels[73]=80;
  kinds[73]=1;
  byte_counts[73]=32000;
  gold_offsets[73]=24076800;
  raw_offsets[73]=15065600;
  quant_offsets[73]=-1;
  activations[73]=0;
  destinations[73]=35630080;
  expected_products[73]=2560000;
  for(integer i=0;i<74;i++)begin raw_counts[i]=0;first_feed[i]=-1;last_feed[i]=-1;feed_ticks[i]=0;load_ticks[i]=0;end
  #0.001;for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;
  for(integer i=0;i<819200;i++)ddr.mem['h07190000+i]=8'ha5;
  for(integer i=0;i<51200;i++)ddr.mem['h07300000+i]=8'ha5;
  for(integer i=0;i<102400;i++)ddr.mem['h07310000+i]=8'ha5;
  repeat(30)@(negedge ui_clk);rst_n=1;
  wait(ep.report_o==32'h600dcafe);@(negedge clk);
  if(cpu_reports!=74||total_raw!=15097600||useful_products!=64'd4371456000||peak!=512||ep.phase1_o!=74||{ep.phase4_o,ep.phase2_o}!=64'd4371456000||nw_pending||ddr.aw_count!=ddr.b_count)$fatal(1,"CPU74 whole accounting reports=%0d raw=%0d products=%0d peak=%0d",cpu_reports,total_raw,useful_products,peak);
  if(!ep.post_done||ep.post.position_count_r!=8400||ep.post.total_candidates_r!=28||ep.post.nms_kept_r!=4||ep.post.nms_pairs_r!=41||ep.post.nms_signature_r!=1797171503||ep.post.checksum_r!=579111)$fatal(1,"real postprocessing accounting failed");
  if(ep.post.det_record(0)!=={32'd7294,8'd0,16'd57723,32'd444,32'd267,32'd271,32'd200})$fatal(1,"post detection 0 failed");
  if(ep.post.det_record(1)!=={32'd7217,8'd0,16'd42687,32'd424,32'd300,32'd273,32'd260})$fatal(1,"post detection 1 failed");
  if(ep.post.det_record(2)!=={32'd8210,8'd5,16'd38840,32'd384,32'd455,32'd216,32'd194})$fatal(1,"post detection 2 failed");
  if(ep.post.det_record(3)!=={32'd7347,8'd0,16'd34813,32'd429,32'd455,32'd281,32'd410})$fatal(1,"post detection 3 failed");
  if(first_feed[1]<0||first_feed[1]>=last_retire0||feed0_load1==0||feed1_load0==0||first_feed[35]<0||first_feed[35]>=last_retire31)$fatal(1,"CPU74 real cross-operator overlap lost");
  if(goal80_post_feed_overlap==0||goal80_head_commands[0]!=3600||goal80_head_commands[1]!=900||goal80_head_commands[2]!=225)
   $fatal(1,"early post overlap/ordered command coverage failed");
  $display("GOAL80_POST_OVERLAP feed_overlap=%0d head_wait=%0d head0_commands=%0d head1_commands=%0d head2_commands=%0d",goal80_post_feed_overlap,goal80_post_wait_head,goal80_head_commands[0],goal80_head_commands[1],goal80_head_commands[2]);
  if(goal80_post_data_feed==0||goal80_post_point_feed==0)
   $fatal(1,"post productive work did not overlap actual MAC inputs");
  $display("GOAL80_POST_PRODUCTIVE_OVERLAP DDR_data_and_feed=%0d point_work_and_feed=%0d busy_includes_wait=1",goal80_post_data_feed,goal80_post_point_feed);
  if(weight_blocks_live||weight_blocks_multi==0)
   $fatal(1,"bounded weight descriptors incomplete or never exercised");
  $display("GOAL80_WEIGHT_BLOCKS commands=%0d native=%0d payload=%0d blocks=%0d multiple=%0d",
   weight_blocks_commands,weight_blocks_native,weight_blocks_payload,weight_blocks_total,weight_blocks_multi);
  if(sw_score_owner!=-1||sw_score_fenced)$fatal(1,"mirror transaction remains at final CPU window");
  for(integer p=0;p<3;p++)begin
   if(sw_packets[p]==0||sw_fences[p]==0||sw_fences[p]!=sw_acks[p])
    $fatal(1,"mirror phase was not exercised or retained a Fence");
   $display("GOAL80_SHARED_WRITER phase=%0d packets=%0d fences=%0d acks=%0d",p,sw_packets[p],sw_fences[p],sw_acks[p]);
  end
  for(integer b=0;b<4;b++)begin
   if(bp_count[b]!=0||bp_accepts[b]==0||bp_accepts[b]!=bp_outputs[b]||
      bp_writes[b]<128||bp_reads[b]!=bp_writes[b])
    $fatal(1,"external FIFO final coverage/empty invariant failed");
   $display("GOAL80_PACKET_BPAGE queue=%0d accepted=%0d output=%0d writes=%0d reads=%0d stalls=%0d",
     b+1,bp_accepts[b],bp_outputs[b],bp_writes[b],bp_reads[b],bp_stalls[b]);
  end
  if(pf_starts==0||pf_hits!=pf_starts||pf_completions!=pf_starts||
     pf_feed_overlap==0||pf_watch_active||ep.engine.pf_valid||ep.engine.pf_loading||pf_slot_seen!=3)
   $fatal(1,"prefetch full74 coverage/drain incomplete starts=%0d hits=%0d done=%0d overlap=%0d slots=%b",
    pf_starts,pf_hits,pf_completions,pf_feed_overlap,pf_slot_seen);
  $display("GOAL80_NEXT_WEIGHTS starts=%0d hits=%0d completions=%0d weight_beats=%0d bias_words=%0d data_and_feed=%0d slots=%0d",
   pf_starts,pf_hits,pf_completions,pf_weight_beats,pf_bias_words,pf_feed_overlap,pf_slot_seen);
  if(class_stream_points!=8400)$fatal(1,"class stream point coverage incomplete");
  $display("GOAL80_CLASS_STREAM points=%0d",class_stream_points);
  bank_pair_monitor.report();
  begin
   if(!shared_post_directed_done)$fatal(1,"directed shared post did not finish");
   if(shared_post_owner_changes==0)$fatal(1,"shared post owner switching untested");
   for(integer owner=0;owner<2;owner++)begin
    if(shared_post_accept[owner]==0||shared_post_refill[owner]==0)
     $fatal(1,"shared post coverage incomplete owner=%0d",owner);
    $display("GOAL80_SHARED_POST owner=%0d accepts=%0d stalls=%0d refills=%0d",
     owner,shared_post_accept[owner],shared_post_stall[owner],shared_post_refill[owner]);
   end
   $display("GOAL80_SHARED_POST_OWNER_CHANGES count=%0d",shared_post_owner_changes);
  end
  if(perf1_runs!=22||perf1_early==0||perf1_checks==0)$fatal(1,"perf1 coverage missing");
  $display("PERF1_PIECE_READY runs=%0d early_quads=%0d checked_quads=%0d",perf1_runs,perf1_early,perf1_checks);
  if(perf2_accepted!=102400||perf2_consumed[0]!=102400||perf2_consumed[1]!=102400||perf2_refills==0)
   $fatal(1,"perf2 integrated fork coverage missing");
  $display("PERF2_FORK_REFILL inputs=%0d sink0=%0d sink1=%0d refills=%0d",perf2_accepted,perf2_consumed[0],perf2_consumed[1],perf2_refills);
  if(perf3_commands!=800||perf3_feeds!=115200)$fatal(1,"perf3 adaptive integration coverage missing");
  $display("PERF3_M64_N16 commands=%0d feed_ticks=%0d extra_A_bits=%0d",perf3_commands,perf3_feeds,73728);
  if(arch11_commands!=1250||arch11_feeds!=882000)$fatal(1,"arch11 adaptive integration coverage missing commands=%0d feeds=%0d",arch11_commands,arch11_feeds);
  $display("ARCH11_MESH80 commands=%0d feed_ticks=%0d upper_A_bits=%0d",arch11_commands,arch11_feeds,589824);
  $display("ARCH14_PAIR reads=%0d writes=%0d simultaneous_rw=%0d stalls=%0d",arch14_pair_reads,arch14_pair_writes,arch14_pair_rw,arch14_pair_stalls);
  if(arch16_overlap_grants==0||arch16_payload_overlap==0)$fatal(1,"arch16 actual overlap not exercised");
  $display("ARCH16_OVERLAP grants=%0d dual_owner=%0d payload=%0d read_during_B=%0d",arch16_overlap_grants,arch16_dual_owner,arch16_payload_overlap,arch16_R_during_B);
  if(arch18_write_side_grants==0)$fatal(1,"arch18 reverse companion not exercised");
  $display("ARCH18_DUPLEX write_side_grants=%0d",arch18_write_side_grants);
  arch17_report();
  if(arch19_early_read_done==0||arch19_max_reads_in_write<2)$fatal(1,"arch19 early completion/reissue not exercised");
  $display("ARCH19_READ_COMPLETION early=%0d regrants=%0d max_reads_per_write=%0d",arch19_early_read_done,arch19_read_regrants,arch19_max_reads_in_write);
  if(arch20_early_write_done==0)$fatal(1,"arch20 independent write completion not exercised");
  $display("ARCH20_WRITE_COMPLETION early=%0d max_writes_per_read=%0d",arch20_early_write_done,arch20_max_writes_in_read);
  arch21_report();
  $display("ARCH22_URGENCY bonus=%0d normal=%0d",arch22_bonus,arch22_normal);
  goal80_ready_report();
  attr_report();
  $display("CPU74_REAL_OVERLAP first0=%0d first1=%0d last_retire0=%0d first31=%0d first35=%0d last_retire31=%0d feed0_load1=%0d feed1_load0=%0d feed0_retire1=%0d feed1_retire0=%0d feed31_load35=%0d feed35_load31=%0d feed31_retire35=%0d feed35_retire31=%0d",first_feed[0],first_feed[1],last_retire0,first_feed[31],first_feed[35],last_retire31,feed0_load1,feed1_load0,feed0_retire1,feed1_retire0,feed31_load35,feed35_load31,feed31_retire35,feed35_retire31);
  if(ep.post.area290_dfl_point_count!=8400||ep.post.area290_dfl_result_count!=33600)
   $fatal(1,"AREA290 shared DFL workload incomplete");
  $display("AREA290_DFL_SHARING pipelines=1 points=%0d results=%0d min_ready_slack=%0d",ep.post.area290_dfl_point_count,ep.post.area290_dfl_result_count,ep.post.area290_dfl_min_slack);
  $display("BRAM250_SPPF_HIGHWATER d0=%0d d1=%0d d2=%0d d3=%0d",bram250_sppf_peak[0],bram250_sppf_peak[1],bram250_sppf_peak[2],bram250_sppf_peak[3]);
  arch37_lifetime_report();
  $display("PASS P125_CPU74 stress=%0d cycles=%0d hardware_cycles=%0d ops=74 conv=63 raw32=%0d quant=%0d activated=%0d useful=%0d peak=%0d CPU_mhz=170 NPU_mhz=100 source_oracle_preloaded=0 arrays=1 DDR_aw=%0d DDR_b=%0d DDR_ar=%0d activation_bytes=17555200 preprocess_bytes=7782400 detections=4 verified_bytes=17555200 full74_function=1 resources_qualified=0",DDR_STRESS,ep.phase0_o,ep.phase3_o,total_raw,total_raw,total_raw,useful_products,peak,ddr.aw_count,ddr.b_count,ddr.ar_count);
  $finish;
 end
 initial begin #2000000000;$fatal(1,"CPU74 timeout reports=%0d job=%0d state=%0d raw=%0d products=%0d",cpu_reports,ep.engine.job_op,ep.engine.state,total_raw,useful_products);end
 // Verification-only dynamic lifetime and paired-word feasibility observer.
 `define A37P ep.engine.prefix01
 longint a37_tick=0,a37_transition=-1,a37_first_sppf=-1,a37_last_rgb=-1;
 longint a37_access[0:6],a37_last[0:6],a37_reads[0:6];
 longint a37_fence19=-1,a37_fence20=-1;
 bit a37_prev_visible=0;
 bit a37_pair_complete[0:6][0:2559];
 bit a37_half_valid[0:6];integer a37_half_addr[0:6];
 task automatic a37_visit(input integer n,input bit we,re,input integer wa,ra);
  if(we||re)begin
   a37_access[n]++;a37_last[n]=a37_tick;a37_last_rgb=a37_tick;
   if(ep.engine.op1_visible)$fatal(1,"ARCH37 RGB access after visible owner boundary n=%0d",n);
  end
  if(re)begin
   a37_reads[n]++;
   if(!a37_pair_complete[n][ra>>1])$fatal(1,"ARCH37 read before complete48-bit pair n=%0d ra=%0d",n,ra);
   if(we&&(wa>>1)==(ra>>1))$fatal(1,"ARCH37 packed physical read/write alias n=%0d",n);
  end
  if(we)begin
   if(!wa[0])begin
    if(a37_half_valid[n])$fatal(1,"ARCH37 unfinished pair overwritten n=%0d",n);
    a37_pair_complete[n][wa>>1]=0;a37_half_valid[n]=1;a37_half_addr[n]=wa;
   end else begin
    if(!a37_half_valid[n]||a37_half_addr[n]+1!=wa)$fatal(1,"ARCH37 pair write order n=%0d wa=%0d",n,wa);
    a37_pair_complete[n][wa>>1]=1;a37_half_valid[n]=0;
   end
  end
 endtask
 always@(posedge clk)begin
  if(!ep.run_n)begin
   a37_tick=0;a37_transition=-1;a37_first_sppf=-1;a37_last_rgb=-1;a37_prev_visible=0;
   a37_fence19=-1;a37_fence20=-1;
   for(integer n=0;n<7;n++)begin
    a37_access[n]=0;a37_last[n]=-1;a37_reads[n]=0;a37_half_valid[n]=0;
    for(integer a=0;a<2560;a++)a37_pair_complete[n][a]=0;
   end
  end else begin
   a37_tick++;
   for(integer b=0;b<4;b++)a37_visit(b,
    `A37P.window0.put&&`A37P.window0.wb==b,
    `A37P.window0.issue&&`A37P.window0.read_enable[b],
    int'(`A37P.window0.wa),int'(`A37P.window0.read_addr[b]));
   a37_visit(4,`A37P.preprocess_mirror[0].packer.put,`A37P.preprocess_mirror[0].packer.issue,
    int'(`A37P.preprocess_mirror[0].packer.wa),int'(`A37P.preprocess_mirror[0].packer.ra));
   for(integer b=0;b<2;b++)a37_visit(5+b,
    `A37P.preprocess_mirror[1].packer.put&&`A37P.preprocess_mirror[1].packer.load_index[0]==b,
    `A37P.preprocess_mirror[1].packer.issue,
    int'(`A37P.preprocess_mirror[1].packer.tiled_pair.pwa),int'(`A37P.preprocess_mirror[1].packer.tiled_pair.pra));
   if(`A37P.ack_valid&&!`A37P.ack_error)begin
    if(`A37P.ack_epoch==19)a37_fence19=a37_tick;
    if(`A37P.ack_epoch==20)a37_fence20=a37_tick;
   end
   if(ep.engine.op1_visible&&!a37_prev_visible)begin
    a37_transition=a37_tick;
    if(a37_fence19<0||a37_fence20<0||!`A37P.camera_done||!`A37P.ingress_done||!`A37P.wdone[0])
     $fatal(1,"ARCH37 owner boundary lacks actual camera/window/Fences");
    for(integer n=0;n<7;n++)if(a37_half_valid[n])$fatal(1,"ARCH37 incomplete pair at owner transition");
   end
   a37_prev_visible=ep.engine.op1_visible;
   if((|(ep.engine.sppf_history_we|ep.engine.sppf_history_re|ep.engine.sppf_mirror_we|ep.engine.sppf_mirror_re))||ep.engine.sppf_align_we||ep.engine.sppf_align_re)begin
    if(a37_first_sppf<0)a37_first_sppf=a37_tick;
    if(!ep.engine.op1_visible||a37_tick<=a37_last_rgb+1)$fatal(1,"ARCH37 actual SPPF/RGB live collision");
   end
  end
 end
 task arch37_lifetime_report;
  if(a37_transition<0||a37_first_sppf<0||a37_last_rgb<0)$fatal(1,"ARCH37 missing dynamic phases");
  $display("ARCH37_LIFETIME transition=%0d first_sppf=%0d last_rgb=%0d fence19=%0d fence20=%0d gap=%0d",a37_transition,a37_first_sppf,a37_last_rgb,a37_fence19,a37_fence20,a37_first_sppf-a37_last_rgb);
  for(integer n=0;n<7;n++)begin
   if(a37_access[n]==0||a37_reads[n]==0||a37_half_valid[n])$fatal(1,"ARCH37 physical channel coverage");
   $display("ARCH37_RGB_PORT n=%0d access=%0d reads=%0d last=%0d",n,a37_access[n],a37_reads[n],a37_last[n]);
  end
 endtask
 `undef A37P

endmodule

// Verification-only finite protocol stress; no connection to endpoint controls.
module p125_shared_post_protocol_test(input logic clk,output logic done);
 logic rst_n=0;logic[1:0]sv=0,mr=0;
 wire[1:0]sr,mv;
 logic[1023:0]raw=0,bias=0;logic[4:0]shift=3;
 logic[1:0]activation=0;logic[23:0]tag=0;
 wire[255:0]quant,act;
 wire[1:0][1023:0]mraw;
 wire[1:0][255:0]mquant,mact;
 wire[1:0][23:0]mtag;
 p125_post_transform #(.LANES(32)) transform(.s_raw(raw),.s_bias(bias),
  .s_shift(shift),.s_activation(activation),.m_quant(quant),.m_activated(act));
 for(genvar i=0;i<2;i++)begin:slots
  p125_post_stream #(.LANES(32),.EXTERNAL_TRANSFORM(1)) entry(
   .external_quant(quant),.external_activated(act),.clk,.rst_n,
   .s_valid(sv[i]),.s_ready(sr[i]),.s_raw(raw),.s_bias(bias),
   .s_shift(shift),.s_activation(activation),.s_tag(tag),
   .m_valid(mv[i]),.m_ready(mr[i]),.m_raw(mraw[i]),
   .m_quant(mquant[i]),.m_activated(mact[i]),.m_tag(mtag[i]));
 end
 logic[7:0]silu_reference[0:255];
 initial $readmemh("silu.mem",silu_reference);
 function automatic[7:0]reference_quant(input signed[31:0]r,b,input[4:0]s);
  logic signed[63:0]wide;
  begin
   wide=(64'($signed(r))+64'($signed(b))) >>> s;
   reference_quant=wide>127?8'h7f:wide< -128?8'h80:8'(wide);
  end
 endfunction
 logic[1:0]expected_valid=0;
 logic[1:0][1023:0]expected_raw;
 logic[1:0][255:0]expected_quant,expected_act;
 logic[1:0][23:0]expected_tag;
 integer accepted[0:1]='{default:0},stalled[0:1]='{default:0},refilled[0:1]='{default:0};
 integer dual_held=0,owner_changes=0,last_owner=-1;
 logic[31:0]prng=32'h1251024;
 always@(posedge clk)begin
  if(!rst_n)expected_valid=0;
  else begin
   if(!$onehot0(sv))$fatal(1,"directed shared post input owner collision");
   if(mv==3&&mr==0)dual_held++;
   for(integer i=0;i<2;i++)begin
    if(mv[i]!==expected_valid[i])$fatal(1,"directed shared post valid mismatch");
    if(expected_valid[i])begin
     if(mraw[i]!==expected_raw[i]||mquant[i]!==expected_quant[i]||
        mact[i]!==expected_act[i]||mtag[i]!==expected_tag[i])
      $fatal(1,"directed shared post independent slot/payload/hold mismatch i=%0d",i);
    end
    if(mv[i]&&!mr[i])stalled[i]++;
    if(sv[i]&&sr[i])begin
     accepted[i]++;
     if(mv[i]&&mr[i])refilled[i]++;
     if(last_owner>=0&&last_owner!=i)owner_changes++;
     last_owner=i;
     expected_raw[i]=raw;expected_tag[i]=tag;
     for(integer l=0;l<32;l++)begin
      automatic logic[7:0]q=reference_quant($signed(raw[l*32+:32]),$signed(bias[l*32+:32]),shift);
      expected_quant[i][l*8+:8]=q;
      expected_act[i][l*8+:8]=activation==1?silu_reference[q]:q;
     end
    end
    if(sr[i])expected_valid[i]=sv[i];
   end
  end
 end
 initial begin
  done=0;
  for(integer tick=0;tick<600;tick++)begin
   @(negedge clk);
   rst_n=tick>=3;
   mr[0]=(tick%11)>4;mr[1]=(tick%13)>5;
   // A blocked source transaction remains stable until accepted.
   if((sv&~sr)==0)begin
    sv=tick%5==0?2'b00:2'b01<<((tick/3)%2);
    shift=5'(3+(tick%7));activation=2'(tick%2);tag=24'(tick);
    for(integer l=0;l<32;l++)begin
     prng=prng^(prng<<13);prng=prng^(prng>>17);prng=prng^(prng<<5);
     raw[l*32+:32]=(tick%3==0)?32'(((tick%260)-130)*(1<<shift)+l):prng;
     prng=prng^(prng<<13);prng=prng^(prng>>17);prng=prng^(prng<<5);
     bias[l*32+:32]=(tick%3==0)?32'(l-16):prng;
    end
   end
  end
  @(negedge clk);sv=0;mr=3;
  repeat(4)@(negedge clk);
  for(integer i=0;i<2;i++)
   if(accepted[i]==0||stalled[i]==0||refilled[i]==0)
    $fatal(1,"directed shared post coverage incomplete i=%0d",i);
  if(dual_held==0||owner_changes==0)$fatal(1,"directed shared post independent ownership untested");
  $display("GOAL80_SHARED_POST_DIRECTED accepts0=%0d accepts1=%0d stalls0=%0d stalls1=%0d refills0=%0d refills1=%0d dual_held=%0d owner_changes=%0d",
   accepted[0],accepted[1],stalled[0],stalled[1],refilled[0],refilled[1],dual_held,owner_changes);
  done=1;
 end
endmodule

// Verification-only independent logical and physical references.
module p125_retire_bank_pair_monitor(
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[1:0]lwe,hwe,re,input logic[1:0][8:0]wa,ra,
 input logic[1:0][1:0]rsel,
 input logic[1:0][3:0][65:0]wd,lrd,hrd,
 input logic[1:0][7:0]pwe,pre,input logic[1:0][7:0][8:0]pwa,pra,
 input logic[1:0][7:0][32:0]pwd,prd
);
 logic[65:0]canonical[0:1][0:3][0:1][0:255];
 bit written[0:1][0:1][0:255];
 logic[65:0]expected_lo[0:1],expected_hi[0:1];
 bit expected_valid[0:1];
 logic[32:0]physical[0:1][0:7][0:511],physical_expected[0:1][0:7];
 bit physical_written[0:1][0:7][0:511],physical_valid[0:1][0:7];
 longint low_writes[0:1],high_writes[0:1],reads[0:1],holds[0:1],checks[0:1],overlap[0:1];
 longint mesh_reads[0:1][0:3],bank_writes[0:1][0:7],bank_reads[0:1][0:7];
 longint bank_checks[0:1][0:7],bank_rw[0:1][0:7],phase_reads[0:2];
 integer max_wa[0:1],max_ra[0:1];
 always@(posedge clk)begin
  if(!rst_n)begin
   for(integer b=0;b<2;b++)begin
    low_writes[b]=0;high_writes[b]=0;reads[b]=0;holds[b]=0;checks[b]=0;overlap[b]=0;
    max_wa[b]=0;max_ra[b]=0;expected_valid[b]=0;
    for(integer a=0;a<256;a++)for(integer h=0;h<2;h++)written[b][h][a]=0;
    for(integer m=0;m<4;m++)mesh_reads[b][m]=0;
    for(integer k=0;k<8;k++)begin
     bank_writes[b][k]=0;bank_reads[b][k]=0;bank_checks[b][k]=0;bank_rw[b][k]=0;physical_valid[b][k]=0;
     for(integer a=0;a<512;a++)physical_written[b][k][a]=0;
    end
   end
   for(integer p=0;p<3;p++)phase_reads[p]=0;
  end else begin
   for(integer b=0;b<2;b++)begin
    automatic integer depth=b==0?128:256;
    automatic integer w=int'(wa[b]),r=int'(ra[b]),m=int'(rsel[b]);
    if(lwe[b]&&hwe[b])$fatal(1,"paired retirement writes both halves");
    if((lwe[b]||hwe[b])&&w>=depth)$fatal(1,"paired retirement logical write range");
    if(re[b])begin
     if(r>=depth||phase>2)$fatal(1,"paired retirement logical read range/phase");
     if((lwe[b]||hwe[b])&&w==r)$fatal(1,"paired retirement logical collision");
     if(!written[b][0][r]||!written[b][1][r])$fatal(1,"paired retirement reads uninitialized logical word");
     expected_lo[b]=canonical[b][m][0][r];expected_hi[b]=canonical[b][m][1][r];expected_valid[b]=1;
     reads[b]++;mesh_reads[b][m]++;phase_reads[phase]++;
     if(r>max_ra[b])max_ra[b]=r;
     if(lwe[b]||hwe[b])overlap[b]++;
    end else if(expected_valid[b])holds[b]++;
    // Validate every actual single physical write and synchronous read port.
    for(integer k=0;k<8;k++)begin
     automatic integer want_read_half=-1,want_write_mesh=-1;
     automatic integer half=int'(hwe[b]);
     for(integer mesh=0;mesh<4;mesh++)begin
      if(k/2==(mesh^half))want_write_mesh=mesh;
     end
     for(integer h=0;h<2;h++)if(k/2==(m^h))want_read_half=h;
     if(pwe[b][k]!== (lwe[b]||hwe[b]))$fatal(1,"paired retirement physical write-enable bank=%0d",k);
     if(pre[b][k]!== (re[b]&&want_read_half>=0))$fatal(1,"paired retirement physical read-enable bank=%0d",k);
     if(pre[b][k])begin
      if(pra[b][k]!==9'(2*r+want_read_half))$fatal(1,"paired retirement physical read address");
      if(!physical_written[b][k][pra[b][k]])$fatal(1,"paired retirement physical uninitialized read");
      physical_expected[b][k]=physical[b][k][pra[b][k]];physical_valid[b][k]=1;bank_reads[b][k]++;
     end
     if(pwe[b][k])begin
      if(pwa[b][k]!==9'(2*w+half)||pwd[b][k]!==wd[b][want_write_mesh][(k%2)*33+:33])
       $fatal(1,"paired retirement physical write address/data region=%0d bank=%0d",b,k);
      if(pre[b][k]&&pwa[b][k]==pra[b][k])$fatal(1,"paired retirement physical collision");
      physical[b][k][pwa[b][k]]=pwd[b][k];physical_written[b][k][pwa[b][k]]=1;bank_writes[b][k]++;
      if(pre[b][k])bank_rw[b][k]++;
     end
    end
    if(lwe[b]||hwe[b])begin
     for(integer mesh=0;mesh<4;mesh++)canonical[b][mesh][int'(hwe[b])][w]=wd[b][mesh];
     written[b][int'(hwe[b])][w]=1;
     if(lwe[b])low_writes[b]++;else high_writes[b]++;
     if(w>max_wa[b])max_wa[b]=w;
    end
   end
  end
 end
 always@(negedge clk)if(rst_n)begin
  for(integer b=0;b<2;b++)begin
   if(expected_valid[b])begin
    for(integer mesh=0;mesh<4;mesh++)if(lrd[b][mesh]!==expected_lo[b]||hrd[b][mesh]!==expected_hi[b])
     $fatal(1,"paired retirement selected132-bit read edge/hold mismatch region=%0d",b);
    checks[b]++;
   end
   for(integer k=0;k<8;k++)if(physical_valid[b][k])begin
    if(prd[b][k]!==physical_expected[b][k])$fatal(1,"paired retirement physical33-bit edge/hold mismatch region=%0d bank=%0d",b,k);
    bank_checks[b][k]++;
   end
  end
 end
 task report;
  for(integer b=0;b<2;b++)begin
   if(low_writes[b]==0||high_writes[b]==0||reads[b]==0||holds[b]==0||checks[b]==0||overlap[b]==0)
    $fatal(1,"paired retirement region coverage incomplete region=%0d",b);
   $display("GOAL80_RETIRE_BANK_PAIRS region=%0d lwrites=%0d hwrites=%0d reads=%0d held=%0d checks=%0d overlap=%0d max_wa=%0d max_ra=%0d",b,low_writes[b],high_writes[b],reads[b],holds[b],checks[b],overlap[b],max_wa[b],max_ra[b]);
   for(integer m=0;m<4;m++)begin
    if(mesh_reads[b][m]==0)$fatal(1,"paired retirement selected-mesh coverage incomplete");
    $display("GOAL80_RETIRE_BANK_PAIR_MESH region=%0d mesh=%0d reads=%0d",b,m,mesh_reads[b][m]);
   end
   for(integer k=0;k<8;k++)begin
    if(bank_writes[b][k]==0||bank_reads[b][k]==0||bank_checks[b][k]==0)
     $fatal(1,"paired retirement physical-bank coverage incomplete region=%0d bank=%0d",b,k);
    $display("GOAL80_RETIRE_BANK_PAIR_PHYSICAL region=%0d bank=%0d writes=%0d reads=%0d checks=%0d simultaneous_rw=%0d",b,k,bank_writes[b][k],bank_reads[b][k],bank_checks[b][k],bank_rw[b][k]);
   end
  end
  for(integer p=0;p<3;p++)begin
   if(phase_reads[p]==0)$fatal(1,"paired retirement phase coverage incomplete");
   $display("GOAL80_RETIRE_BANK_PAIR_PHASE phase=%0d reads=%0d",p,phase_reads[p]);
  end
 endtask
endmodule
