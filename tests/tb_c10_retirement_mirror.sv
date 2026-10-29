`timescale 1ns/1ps
module tb_c10_retirement_mirror;
 localparam PIXELS=25600,TILES=800,W=160,G=2,WORDS=1280;
 reg clk=0,rst_n=0,s_valid=0,packet_ready=0;
 always #10 clk=~clk;
 wire s_ready,m_valid,m_ready,m_last,error,done;
 reg[255:0]s_quant=0,s_activated=0;
 reg[23:0]s_tag=0;
 wire[127:0]m_quant,m_activated;wire[63:0]m_tag;wire[15:0]watermark;
 wire lwe,hwe,re;wire[1:0]select_mesh;wire[8:0]wa,ra;
 wire[3:0][65:0]wd,lrd,hrd;
 wire[4:0][1:0]pool_select={6'd0,select_mesh,2'd0};
 wire[4:0]pool_lwe={3'd0,lwe,1'b0},pool_hwe={3'd0,hwe,1'b0},pool_re={3'd0,re,1'b0};
 wire[4:0][8:0]pool_wa={27'd0,wa,9'd0},pool_ra={27'd0,ra,9'd0};
 wire[4:0][3:0][65:0]pool_wd={792'd0,wd,264'd0};
 wire[4:0][3:0][65:0]pool_lrd,pool_hrd;
 wire pool_error;
 p125_retire_pixels #(.PIXELS(PIXELS),.MODE(1)) pixels(
  .clk,.rst_n,.s_valid,.s_ready,.s_quant,.s_activated,.s_mask(32'hffffffff),.s_tag,
  .m_valid,.m_ready,.m_quant,.m_activated,.m_tag,.m_last,
  .protocol_error(error),.done,.read_watermark(watermark),
  .retire_lwe(lwe),.retire_hwe(hwe),.retire_re(re),.retire_select(select_mesh),
  .retire_wa(wa),.retire_ra(ra),.retire_wd(wd),.retire_lrd(lrd),.retire_hrd(hrd));
 assign lrd=pool_lrd[1];assign hrd=pool_hrd[1];
 p125_retirement_storage_pool storage(.clk,.rst_n,.phase(2'd0),
  .s_select(pool_select),.s_lwe(pool_lwe),.s_hwe(pool_hwe),.s_re(pool_re),
  .s_wa(pool_wa),.s_ra(pool_ra),.s_wd(pool_wd),.s_lrd(pool_lrd),.s_hrd(pool_hrd),.protocol_error(pool_error));
 wire[1:0][7:0]pwe,pre;wire[1:0][7:0][8:0]pwa,pra;
 wire[1:0][7:0][32:0]pwd;
 for(genvar b=0;b<2;b++)for(genvar k=0;k<8;k++)begin:observe
  assign pwe[b][k]=storage.regions[b].paired_bank[k].write_enable;
  assign pre[b][k]=storage.regions[b].paired_bank[k].read_enable;
  assign pwa[b][k]=9'(storage.regions[b].paired_bank[k].write_address);
  assign pra[b][k]=9'(storage.regions[b].paired_bank[k].read_address);
  assign pwd[b][k]=storage.regions[b].paired_bank[k].write_data;
 end
 p125_retire_bank_pair_monitor monitor(.clk,.rst_n,.phase(2'd0),
  .lwe(storage.lwe),.hwe(storage.hwe),.re(storage.re),.wa(storage.wa),.ra(storage.ra),
  .rsel(storage.rsel),.wd(storage.wd),.lrd(storage.lrd),.hrd(storage.hrd),
  .pwe,.pre,.pwa,.pra,.pwd,.prd(storage.bank_rd));
 wire packet_valid,packet_flush,packet_last,mirror_error,mirror_done;
 wire[255:0]packet_data;wire[31:0]packet_addr;
 wire mw,mr;wire[12:0]mwa,mra;wire[255:0]mwd,mrd;
 p125_feature_mirror_packets_external #(.H(160),.W(160),.G(2),
  .ACT_BASE(32'h112d0200),.QUANT_BASE(32'h17190000)) mirror(
  .clk,.rst_n,.s_valid(m_valid),.s_ready(m_ready),.s_quant(m_quant),.s_activated(m_activated),.s_tag(m_tag),.s_last(m_last),
  .m_valid(packet_valid),.m_ready(packet_ready),.m_data(packet_data),.m_addr(packet_addr),
  .m_flush(packet_flush),.m_last(packet_last),.protocol_error(mirror_error),.done(mirror_done),
  .mirror_mem_we(mw),.mirror_mem_re(mr),.mirror_mem_wa(mwa),.mirror_mem_ra(mra),.mirror_mem_wd(mwd),.mirror_mem_rd(mrd));
 wire[4:0]mirror_we={3'd0,mw,1'b0},mirror_re={3'd0,mr,1'b0};
 wire[4:0][12:0]mirror_wa={39'd0,mwa,13'd0},mirror_ra={39'd0,mra,13'd0};
 wire[4:0][255:0]mirror_wd={768'd0,mwd,256'd0};
 wire[4:0][255:0]mirror_rd;wire mirror_pool_error;
 assign mrd=mirror_rd[1];
 p125_mirror_storage_pool mirror_storage(.clk,.rst_n,.phase(2'd0),
  .s_we(mirror_we),.s_re(mirror_re),.s_wa(mirror_wa),.s_ra(mirror_ra),.s_wd(mirror_wd),.s_rd(mirror_rd),
  .protocol_error(mirror_pool_error),.generic_pair_rd());
 reg[7:0]silu[0:255];initial $readmemh("silu.mem",silu);
 integer cycle=0,received=0,packets=0,stalls=0,accepted=0,case_id=0;
 integer packet_stalls=0,first_block_cycle=0,release_cycle=0;
 integer total_outputs=0,total_packets=0,completed_cases=0;
 reg stalled=0,packet_stalled=0;
 reg[320:0]held;reg[289:0]packet_held;
 function automatic[7:0]qbyte(input integer tile,index,mesh,lane);
  qbyte=tile%3==2?8'd0:8'(tile*17+index*23+mesh*37+lane*11);
 endfunction
 function automatic[7:0]abyte(input integer tile,index,mesh,lane);
  abyte=tile%3==0?qbyte(tile,index,mesh,lane):tile%3==1?silu[qbyte(tile,index,mesh,lane)]:8'(tile*7+index*13+mesh*29+lane);
 endfunction
 always@(posedge clk)begin
  cycle++;
  if(cycle>1200000)$fatal(1,"retirement mirror budget");
 end
 // Sources change only at negedge; sample stable bundles before the next transfer.
 always@(negedge clk)begin
  #2;
  if(!rst_n)begin
   received=0;packets=0;stalls=0;accepted=0;stalled=0;packet_stalled=0;
   packet_stalls=0;first_block_cycle=0;release_cycle=0;
  end else begin
   if(error||pool_error||mirror_error||mirror_pool_error)$fatal(1,"production chain protocol error");
   if(stalled&&(!m_valid||{m_last,m_tag,m_quant,m_activated}!==held))$fatal(1,"unstable retirement output");
   stalled=m_valid&&!m_ready;held={m_last,m_tag,m_quant,m_activated};
   if(stalled)begin stalls++;if(first_block_cycle==0)first_block_cycle=cycle;end
   if(packet_stalled&&(!packet_valid||{packet_last,packet_flush,packet_addr,packet_data}!==packet_held))
    $fatal(1,"unstable mirror output");
   packet_stalled=packet_valid&&!packet_ready;packet_held={packet_last,packet_flush,packet_addr,packet_data};
   if(packet_stalled)packet_stalls++;
   if(s_valid&&s_ready)accepted++;
   if(m_valid&&m_ready)begin
    automatic integer tile=received/64,pixel=(received%64)/2,group_index=received%2;
    automatic integer mesh=(pixel/16)*2+group_index;
    if(m_tag!=={8'd19,32'(tile*32+pixel),16'(group_index),8'd0}||m_last!==(received==PIXELS*2-1))
     $fatal(1,"retirement order/tag/last count=%0d",received);
    for(integer lane=0;lane<16;lane++)begin
     automatic integer index=2*(pixel%16)+lane/8;
     if(m_quant[lane*8+:8]!==qbyte(tile,index,mesh,lane%8)||m_activated[lane*8+:8]!==abyte(tile,index,mesh,lane%8))
      $fatal(1,"retirement data case=%0d pixel=%0d",case_id,tile*32+pixel);
    end
    received++;
   end
   if(packet_valid&&packet_ready)begin
    automatic integer stripe=packets/WORDS,quant_phase=(packets%WORDS)/(WORDS/2);
    automatic integer read_index=(packets%(WORDS/2))*2;
    automatic integer group_index=read_index/(W*4),local_i=read_index%(W*4);
    if(packet_addr!==(quant_phase?32'h17190000:32'h112d0200)+32'(group_index*PIXELS*16+stripe*W*4*16+local_i*16)||
       packet_flush!==(packets%(WORDS/2)==WORDS/2-1)||packet_last!==(packets==PIXELS*G-1))
     $fatal(1,"mirror address/flush/last packet=%0d",packets);
    for(integer half=0;half<2;half++)begin
     automatic integer i=local_i+half;
     automatic integer pixel=stripe*W*4+((i%16)/4)*W+(i/16)*4+i%4;
     automatic integer tile=pixel/32,mesh=((pixel%32)/16)*2+group_index;
     for(integer lane=0;lane<16;lane++)begin
      automatic integer index=2*(pixel%16)+lane/8;
      if(packet_data[(half*16+lane)*8+:8]!==
          (quant_phase?qbyte(tile,index,mesh,lane%8):abyte(tile,index,mesh,lane%8)))
       $fatal(1,"mirror packet byte case=%0d packet=%0d half=%0d lane=%0d",case_id,packets,half,lane);
     end
    end
    packets++;
   end
  end
 end
 task automatic reset_case;
  @(negedge clk);#1;rst_n=0;s_valid=0;packet_ready=0;
  repeat(4)@(negedge clk);#1;rst_n=1;
 endtask
 task automatic send_tile(input integer tile,gap);
  repeat(gap)@(negedge clk);
  for(integer index=0;index<32;index++)begin
   @(negedge clk);s_valid=1;s_tag=24'(tile*32+index);
   for(integer mesh=0;mesh<4;mesh++)for(integer lane=0;lane<8;lane++)begin
    s_quant[(mesh*8+lane)*8+:8]=qbyte(tile,index,mesh,lane);
    s_activated[(mesh*8+lane)*8+:8]=abyte(tile,index,mesh,lane);
   end
   @(posedge clk);while(!s_ready)@(posedge clk);
  end
  @(negedge clk);s_valid=0;
 endtask
 task automatic run_case(input integer gap,input bit held_consumer);
  case_id++;reset_case();
  fork
   begin
    if(held_consumer)begin
     // Stop the real mirror output until its two slots exert upstream pressure.
     wait(mirror.fill_stripe==2&&s_valid&&s_tag[20:5]==41);
     @(negedge clk);#1;release_cycle=cycle;packet_ready=1;
    end else begin @(negedge clk);#1;packet_ready=1;end
   end
   begin for(integer tile=0;tile<TILES;tile++)send_tile(tile,gap);end
  join
  wait(done&&mirror_done);@(negedge clk);#3;
  if(received!=PIXELS*2||packets!=PIXELS*G||accepted!=TILES*32||watermark!=TILES)
   $fatal(1,"incomplete real mirror chain");
  if(held_consumer&&(monitor.overlap[1]==0||stalls==0||packet_stalls==0||first_block_cycle==0||release_cycle<=first_block_cycle))
   $fatal(1,"actual mirror backpressure did not exercise retirement overlap");
  if(!held_consumer&&(monitor.overlap[1]!=0||stalls!=0))$fatal(1,"unexpected free-running overlap/stall");
  $display("RETIRE_MIRROR_CASE gap=%0d consumer_hold=%0d outputs=%0d packets=%0d accepted=%0d overlap=%0d hold=%0d checks=%0d stalls=%0d packet_stalls=%0d first_block=%0d release=%0d",
   gap,held_consumer,received,packets,accepted,monitor.overlap[1],monitor.holds[1],monitor.checks[1],stalls,packet_stalls,first_block_cycle,release_cycle);
  total_outputs+=received;total_packets+=packets;completed_cases++;
 endtask
 initial begin
  run_case(144,0);run_case(288,0);run_case(144,1);run_case(288,1);
  reset_case();repeat(5)@(negedge clk);#3;
  if(m_valid||packet_valid||done||mirror_done||error||pool_error||mirror_error||mirror_pool_error||watermark!=0)
   $fatal(1,"reset did not clear chain");
  if(completed_cases!=4||total_outputs!=204800||total_packets!=204800)$fatal(1,"vacuous real mirror regression");
  begin integer f;f=$fopen("qualification.done","w");$fdisplay(f,"RETIREMENT_MIRROR_PASS");$fclose(f);end
  $display("RETIREMENT_MIRROR_PASS cases=%0d outputs=%0d packets=%0d cycles=%0d NOT_COMPUTE_OR_FULL74",completed_cases,total_outputs,total_packets,cycle);
  $finish;
 end
endmodule
