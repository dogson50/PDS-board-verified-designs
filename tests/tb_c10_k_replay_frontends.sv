`timescale 1ns/1ps
// Exercise the real producer RAMs, not a replacement producer model. The sink
// models the two-pass Compute contract; numerical Compute is tested separately.
module c10_replay_producer_probe #(parameter ID=0, RGB=0, REPLAY=0)(
 input wire clk,rst_n,
 output reg finished=0,
 output wire[1:0]cv,iv,
 output wire[1:0][15:0]tag,k,
 output wire[1:0][511:0]a,b,
 output reg[1:0]cr=0,ir=0,
 output reg[1:0]accepted_cmd=0,accepted_feed=0
);
 reg[1:0]cfg_valid=0,s_valid=0,w_valid=0;
 wire[1:0]cfg_ready,s_ready;
 reg[1:0][511:0]s_data=0;
 reg[1:0][15:0]s_tile=0,s_group=0;
 reg[1:0][6:0]s_row=0,s_count=0;
 reg[1:0][13:0]w_addr=0;
 reg[1:0][255:0]w_data=0;
 wire protocol_error;
 integer cycle=0,owner=0,remaining=0,pass=0,wait_cycles=0,commands=0;
 reg busy=0,prefer=0;

`define COMMON_PORTS .clk(clk),.rst_n(rst_n),.enable(1'b1), \
 .transform_sum('0),.transform_quant('0),.transform_activated('0), \
 .sa_cmdLegal('1),.sa_products('0),.sa_outValid('0),.sa_outData('0), \
 .sa_outMask('0),.sa_outTag('0),.sa_outIndex('0),.sa_outMode('0), \
 .protocol_error(protocol_error)
`define RGB_PORTS `COMMON_PORTS, .retire_credit(1'b1),.w_part_mask(2'b11), \
 .s_valid(s_valid[0]),.s_ready(s_ready[0]),.s_data(s_data[0]), \
 .s_tile(s_tile[0]),.s_kgroup(s_group[0]),.s_row(s_row[0]),.s_count(s_count[0]), \
 .w_valid(w_valid[0]),.w_addr(w_addr[0][4:0]),.w_data(w_data[0]), \
 .bias_valid(1'b0),.bias_addr('0),.bias_data('0),.m_ready(1'b1), \
 .sa_cmdValid(cv[0]),.sa_cmdReady(cr[0]),.sa_cmdTag(tag[0]),.sa_cmdK(k[0]), \
 .sa_inValid(iv[0]),.sa_inReady(ir[0]),.sa_a(a[0]),.sa_b(b[0]), \
 .sa_totalProducts('0),.sa_overlapCycles('0),.sa_captureWait('0),.sa_idle(!busy)
`define GENERIC_PORTS `COMMON_PORTS, .upper_rd('0),.packet_we('0),.packet_re('0), \
 .packet_wa('0),.packet_ra('0),.packet_wd('0),.packet_phase(1'b0), \
 .generic_weight_phase(1'b0),.cfg_generic_weight_slot(1'b0), \
 .cfg_valid(cfg_valid),.cfg_ready(cfg_ready),.cfg_pixels({32'd96,32'd96}), \
 .cfg_k({16'd32,16'd16}),.cfg_cout({9'd64,9'd32}),.cfg_nt_log2({4'd1,4'd0}), \
 .cfg_shift({5'd6,5'd6}),.cfg_activation('0),.retire_credit(2'b11), \
 .s_valid(s_valid),.s_ready(s_ready),.s_data(s_data),.s_tile(s_tile), \
 .s_group(s_group),.s_row(s_row),.s_count(s_count),.s_lanes({3'd4,3'd4}), \
 .w_valid(w_valid),.w_addr(w_addr),.w_data(w_data),.w_part_mask(4'b1111), \
 .bias_valid('0),.bias_addr('0),.bias_data('0),.m_ready(2'b11), \
 .sa_cmdValid(cv),.sa_cmdReady(cr),.sa_cmdTag(tag),.sa_cmdK(k), \
 .sa_inValid(iv),.sa_inReady(ir),.sa_a(a),.sa_b(b)

 generate if(RGB)begin:rgb_probe
  assign cv[1]=0;assign iv[1]=0;assign tag[1]=0;assign k[1]=0;
  assign a[1]=0;assign b[1]=0;
  if(REPLAY)begin:candidate
   p125_rgb_frontend #(.PIXELS(192)) producer(`RGB_PORTS);
  end else begin:reference_design
   p125_rgb_frontend_ref #(.PIXELS(192)) producer(`RGB_PORTS);
  end
 end else begin:generic_probe
  if(REPLAY)begin:candidate
   p125_graph74_frontend producer(`GENERIC_PORTS);
  end else begin:reference_design
   p125_graph74_frontend_ref producer(`GENERIC_PORTS);
  end
 end endgenerate
`undef GENERIC_PORTS
`undef RGB_PORTS
`undef COMMON_PORTS

 always@(negedge clk)begin
  cycle++;
  cr=0;ir=0;
  if(rst_n&&!busy&&cycle%7!=0)begin
   if(cv[prefer])cr[prefer]=1;
   else cr[!prefer]=1;
  end
  if(rst_n&&busy&&remaining>0&&wait_cycles==0&&cycle%5>=2)ir[owner]=1;
 end
 always@(posedge clk)begin
  accepted_cmd=cv&cr;accepted_feed=iv&ir;
  if(!rst_n)begin busy=0;remaining=0;pass=0;wait_cycles=0;commands=0;prefer=0;end
  else begin
   if(protocol_error)$fatal(1,"producer error id=%0d",ID);
   if(accepted_cmd!=0)begin
    if(busy||accepted_cmd==3)$fatal(1,"command ownership id=%0d",ID);
    owner=accepted_cmd[0]?0:1;remaining=int'(k[owner]);
    busy=1;pass=0;commands++;prefer=!owner;
   end
   if(wait_cycles>0)begin
    wait_cycles--;
    if(wait_cycles==0&&remaining==0)busy=0;
   end
   if(accepted_feed!=0)begin
    if(!busy||accepted_feed!=(2'b01<<owner)||remaining<=0)
     $fatal(1,"feed ownership id=%0d",ID);
    remaining--;
    if(remaining==0)begin
     if(REPLAY&&!pass)begin remaining=int'(k[owner]);pass=1;wait_cycles=37;end
     else wait_cycles=43;
    end
   end
  end
 end

 task automatic weights(input integer f,input integer words);
  for(integer x=0;x<words;x++)begin
   @(negedge clk);w_valid[f]=1;w_addr[f]=14'(x);
   for(integer l=0;l<32;l++)w_data[f][l*8+:8]=8'(f*71+x*19+l*13);
  end
  @(negedge clk);w_valid[f]=0;
 endtask
 task automatic fill(input integer f);
  integer row_limit,group_limit;
  row_limit=RGB?64:32;group_limit=RGB?9:(f==0?1:2);
  for(integer tile=0;tile<3;tile++)
   for(integer row=0;row<row_limit;row+=4)
    for(integer group_id=0;group_id<group_limit;group_id++)begin
     @(negedge clk);
     s_valid[f]=1;s_tile[f]=16'(tile);s_row[f]=7'(row);
     s_group[f]=16'(group_id);s_count[f]=7'(row_limit);
     for(integer l=0;l<4;l++)for(integer v=0;v<16;v++)
      s_data[f][l*128+v*8+:8]=8'(f*53+tile*29+(row+l)*17+group_id*11+v*7);
     @(posedge clk);while(!s_ready[f])@(posedge clk);
     @(negedge clk);s_valid[f]=0;
    end
 endtask
 initial begin
  wait(rst_n);
  if(RGB)begin weights(0,27);fill(0);end
  else begin
   @(negedge clk);cfg_valid=3;
   @(posedge clk);if(cfg_ready!=3)$fatal(1,"initial configure not ready id=%0d",ID);
   @(negedge clk);cfg_valid=0;
   // The production weight pool has one arbitrated write port.
   weights(0,16);weights(1,64);
   fork fill(0);fill(1);join
  end
  wait(commands==(RGB?3:9)&&!busy);
  repeat(5)@(negedge clk);finished=1;
 end
endmodule

module tb_c10_k_replay_frontends;
 reg clk=0,rst_n=0;
 always #10 clk=~clk;
 wire[3:0]finished;
 wire[3:0][1:0]cv,iv,cr,ir,cmd_fire,feed_fire;
 wire[3:0][1:0][15:0]tag,k;
 wire[3:0][1:0][511:0]a,b;
 for(genvar i=0;i<4;i++)begin:probe
  c10_replay_producer_probe #(.ID(i),.RGB(i>=2),.REPLAY(i%2)) p(
   .clk,.rst_n,.finished(finished[i]),.cv(cv[i]),.iv(iv[i]),.cr(cr[i]),.ir(ir[i]),
   .tag(tag[i]),.k(k[i]),.a(a[i]),.b(b[i]),.accepted_cmd(cmd_fire[i]),.accepted_feed(feed_fire[i]));
 end
 reg[1023:0]reference[0:1][0:1][0:7][0:31];
 bit seen[0:1][0:1][0:7][0:31];
 integer beat[0:3],active_owner[0:3],active_tag[0:3],active_k[0:3];
 integer comparisons=0,base_feeds=0,replay_feeds=0,owner_overlap=0;
 reg[3:0][1:0]stalled=0;
 reg[1023:0]held[0:3][0:1];
 // Sample handshake inputs directly. The probe's bookkeeping is not the oracle.
 always@(posedge clk)if(rst_n)begin
  for(integer i=0;i<4;i++)begin
   for(integer f=0;f<2;f++)begin
    if(stalled[i][f]&&(!iv[i][f]||{a[i][f],b[i][f]}!==held[i][f]))
     $fatal(1,"producer changed stalled vector id=%0d context=%0d",i,f);
    stalled[i][f]=iv[i][f]&&!ir[i][f];held[i][f]={a[i][f],b[i][f]};
    if(cv[i][f]&&cr[i][f])begin
     active_owner[i]=f;active_tag[i]=int'(tag[i][f]);active_k[i]=int'(k[i][f]);beat[i]=0;
     if(tag[i][f]>=8||k[i][f]>32)$fatal(1,"scoreboard bounds");
    end
    if(iv[i][f]&&ir[i][f])begin
     if(f!=active_owner[i])$fatal(1,"feed context changed");
     if($isunknown({a[i][f],b[i][f]}))$fatal(1,"uninitialized accepted operand id=%0d",i);
     if(i%2==0)begin
      reference[i/2][f][active_tag[i]][beat[i]]={a[i][f],b[i][f]};
      seen[i/2][f][active_tag[i]][beat[i]]=1;base_feeds++;
     end else begin
      if(!seen[i/2][f][active_tag[i]][beat[i]%active_k[i]]||
         {a[i][f],b[i][f]}!==reference[i/2][f][active_tag[i]][beat[i]%active_k[i]])
       $fatal(1,"replay vector mismatch id=%0d context=%0d tag=%0d k=%0d",i,f,active_tag[i],beat[i]);
      comparisons++;replay_feeds++;
     end
     beat[i]++;
    end
   end
  end
  if(probe[1].p.generic_probe.candidate.producer.ready_bank[0]!=0&&
     probe[1].p.generic_probe.candidate.producer.ready_bank[1]!=0)owner_overlap++;
 end
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  wait(&finished);
  if(base_feeds!=321||replay_feeds!=642||comparisons!=642||owner_overlap==0)
   $fatal(1,"incomplete producer coverage base=%0d replay=%0d overlap=%0d",base_feeds,replay_feeds,owner_overlap);
  begin integer fd;fd=$fopen("qualification.done","w");$fdisplay(fd,"C10_K_REPLAY_FRONTENDS_PASS");$fclose(fd);end
  $display("C10_K_REPLAY_FRONTENDS_PASS comparisons=%0d base_feeds=%0d replay_feeds=%0d overlap=%0d",comparisons,base_feeds,replay_feeds,owner_overlap);
  $finish;
 end
 initial begin #2000000;$fatal(1,"producer replay timeout finished=%b",finished);end
endmodule
