`timescale 1ns/1ps
module tb_c10_retirement_cadence;
 localparam PIXELS=25600,TILES=800;
 reg clk=0,rst_n=0,s_valid=0,m_ready=0,force_stall=0;
 always #10 clk=~clk;
 wire s_ready,m_valid,m_last,error,done;
 reg[255:0]s_quant=0,s_activated=0;
 reg[31:0]s_mask=32'hffffffff;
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
  .clk,.rst_n,.s_valid,.s_ready,.s_quant,.s_activated,.s_mask,.s_tag,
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
 reg[7:0]silu[0:255];initial $readmemh("silu.mem",silu);
 integer cycle=0,received=0,stalls=0,accepted=0,case_id=0;
 integer total_outputs=0,completed_cases=0;
 reg stalled=0,allow_errors=0;
 reg[320:0]held;
 function automatic[7:0]qbyte(input integer tile,index,mesh,lane);
  qbyte=tile%3==2?8'd0:8'(tile*17+index*23+mesh*37+lane*11);
 endfunction
 function automatic[7:0]abyte(input integer tile,index,mesh,lane);
  abyte=tile%3==0?qbyte(tile,index,mesh,lane):tile%3==1?silu[qbyte(tile,index,mesh,lane)]:8'(tile*7+index*13+mesh*29+lane);
 endfunction
 always@(posedge clk)begin
  cycle=cycle+1;
  if(cycle>1200000)$fatal(1,"retirement cadence budget");
  if(!rst_n)begin received=0;stalls=0;accepted=0;stalled=0;end
  else begin
   if(!allow_errors&&(error||pool_error))$fatal(1,"production retirement protocol error");
   if(stalled&&(!m_valid||{m_last,m_tag,m_quant,m_activated}!==held))$fatal(1,"unstable retirement output");
   stalled=m_valid&&!m_ready;held={m_last,m_tag,m_quant,m_activated};
   if(stalled)stalls++;
   if(s_valid&&s_ready)accepted++;
   if(m_valid&&m_ready)begin
    automatic integer tile=received/64,pixel=(received%64)/2,group_index=received%2;
    automatic integer mesh=(pixel/16)*2+group_index;
    if(m_tag!=={8'd19,32'(tile*32+pixel),16'(group_index),8'd0}||m_last!==(received==PIXELS*2-1))
     $fatal(1,"retirement order/tag/last count=%0d",received);
    for(integer lane=0;lane<16;lane++)begin
     automatic integer index=2*(pixel%16)+lane/8;
     if(m_quant[lane*8+:8]!==qbyte(tile,index,mesh,lane%8)||
        m_activated[lane*8+:8]!==abyte(tile,index,mesh,lane%8))
      $fatal(1,"retirement data case=%0d pixel=%0d group=%0d lane=%0d",case_id,tile*32+pixel,group_index,lane);
    end
    received++;
   end
  end
 end
 task automatic reset_case;
  @(negedge clk);rst_n=0;s_valid=0;m_ready=0;force_stall=0;
  repeat(4)@(negedge clk);rst_n=1;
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
     // A legal consumer may retain tile0 while tile1 starts filling.
     wait(s_valid&&s_tag[20:5]==1);@(negedge clk);m_ready=1;
    end else begin @(negedge clk);m_ready=1;end
   end
   begin for(integer tile=0;tile<TILES;tile++)send_tile(tile,gap);end
  join
  wait(done);@(negedge clk);#1;
  if(received!=PIXELS*2||accepted!=TILES*32||watermark!=TILES||error||pool_error)
   $fatal(1,"incomplete retirement case");
  if(held_consumer&&(monitor.overlap[1]==0||stalls==0))$fatal(1,"missing directed overlap");
  if(!held_consumer&&monitor.overlap[1]!=0)$fatal(1,"unexpected free-running cadence overlap");
  $display("RETIRE_CADENCE_CASE gap=%0d consumer_hold=%0d outputs=%0d accepted=%0d overlap=%0d hold=%0d checks=%0d stalls=%0d",
   gap,held_consumer,received,accepted,monitor.overlap[1],monitor.holds[1],monitor.checks[1],stalls);
  total_outputs+=received;completed_cases++;
 endtask
 initial begin
  run_case(144,0);run_case(288,0);run_case(144,1);run_case(288,1);
  reset_case();allow_errors=1;s_mask=0;
  @(negedge clk);s_valid=1;s_tag=0;s_quant=0;s_activated=0;
  @(posedge clk);@(negedge clk);s_valid=0;
  if(!error)$fatal(1,"bad mask not rejected");
  s_mask=32'hffffffff;reset_case();allow_errors=0;
  repeat(5)@(negedge clk);
  if(m_valid||done||error||pool_error||watermark!=0)$fatal(1,"reset did not clear partial tile/error");
  if(completed_cases!=4||total_outputs!=204800)$fatal(1,"vacuous cadence regression");
  begin integer f;f=$fopen("qualification.done","w");$fdisplay(f,"RETIREMENT_CADENCE_PASS");$fclose(f);end
  $display("RETIREMENT_CADENCE_PASS cases=%0d outputs=%0d cycles=%0d NOT_COMPUTE_OR_FULL74",completed_cases,total_outputs,cycle);$finish;
 end
endmodule
