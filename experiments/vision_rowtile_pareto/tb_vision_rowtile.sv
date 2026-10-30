`timescale 1ns/1ps
module tb_vision_rowtile;
 GTP_GRS GRS_INST(.GRS_N(1'b1));
 reg clock=0;always #10 clock=~clock;
 reg reset=1,cmd_valid=0;
 wire cmd_ready,cmd_legal;
 reg[15:0]cfg_h,cfg_w,cfg_oh,cfg_ow,cfg_cin,cfg_y,cfg_rows,cfg_group_offset;
 reg[4:0]cfg_n,cfg_shift;
 reg cfg_kernel3,cfg_stride2,cfg_activation,cfg_compact;
 reg[31:0]cfg_src,cfg_weight,cfg_bias,cfg_dst;
 wire rd_cmd,rd_ready,wr_cmd,wr_valid,wr_last,wr_rsp_ready,done,error,obs_valid;
 reg rd_cmd_ready=0,rd_valid=0,rd_last=0,rd_error=0,wr_cmd_ready=0,wr_ready=0,wr_rsp_valid=0,wr_rsp_error=0;
 wire[31:0]rd_addr,wr_addr,obs_pixel;wire[8:0]rd_words,wr_words;
 reg[127:0]rd_data=0;wire[127:0]wr_data,obs_quant,obs_activated;wire[511:0]obs_raw;
 wire[3:0]error_code;
 wire[63:0]cycles,feed_ticks,useful_products;
 wire[31:0]read_bytes,write_bytes,read_commands,write_commands,read_wait,write_wait;
 vision_rowtile dut(.*);
 reg[127:0]mem[int unsigned],act[int unsigned],qexp[int unsigned];
 reg[511:0]raw[int unsigned];bit seen[int unsigned],written[int unsigned];
 integer rh[int],wh[int];
 string root,path;integer fd,cf,got,id,fixture,fault,reset_after,total_cases=0;
 integer c[0:21],cyc,ra,rleft,ri,wa,wleft,wi,bd,observed,rb,wb,rc,wc,bc;
 bit ractive,wactive,bpending,injected,rs,ws,wcs,rcs,finished;
 reg[127:0]held_w;reg held_last;reg[40:0]held_rc,held_wc;
 reg[31:0]address,pixel;reg[127:0]wordv,qe,av;reg[511:0]rv;
 integer ix,iy,wordoff,donefile;
 function automatic[31:0]crcword(input[31:0]old,input[127:0]v);
  reg[31:0]z;begin z=old;for(integer j=0;j<16;j=j+1)begin
   z=z^v[j*8+:8];for(integer b=0;b<8;b=b+1)z=(z>>1)^(z[0]?32'hedb88320:0);
  end crcword=z;end
 endfunction
 task tick;
  begin
   @(negedge clock);
   rd_cmd_ready=!ractive&&cyc%7!=0;
   rd_valid=ractive&&cyc%5!=0;
   rd_data=mem.exists(ra)?mem[ra]:0;rd_last=rleft==1||(fault==4&&!injected&&rd_valid);
   rd_error=rd_valid&&fault==1&&!injected;
   wr_cmd_ready=!wactive&&!bpending&&cyc%11!=0;
   wr_ready=wactive&&cyc%4!=0;
   wr_rsp_valid=bpending&&bd==0&&fault!=5;wr_rsp_error=fault==2;
   @(posedge clock);
   if(!reset)begin
    if(rcs&&(!rd_cmd||{rd_addr,rd_words}!==held_rc))$fatal(1,"ROWTILE_RD_COMMAND_UNSTABLE");
    if(wcs&&(!wr_cmd||{wr_addr,wr_words}!==held_wc))$fatal(1,"ROWTILE_WR_COMMAND_UNSTABLE");
    if(ws&&(!wr_valid||wr_data!==held_w||wr_last!==held_last))$fatal(1,"ROWTILE_WDATA_UNSTABLE");
    rcs=rd_cmd&&!rd_cmd_ready;held_rc={rd_addr,rd_words};
    wcs=wr_cmd&&!wr_cmd_ready;held_wc={wr_addr,wr_words};
    ws=wr_valid&&!wr_ready;held_w=wr_data;held_last=wr_last;
    if(done&&(ractive||wactive||bpending||bc!=wc))$fatal(1,"ROWTILE_PREMATURE_DONE");
    if(obs_valid)begin
     pixel=obs_pixel;
     if(!raw.exists(pixel)||seen.exists(pixel))$fatal(1,"ROWTILE_PIXEL_ORDER id=%0d pixel=%0d",id,pixel);
     if(obs_raw!==raw[pixel]||obs_quant!==qexp[pixel]||obs_activated!==act[pixel])
      $fatal(1,"ROWTILE_NUMERIC id=%0d pixel=%0d raw=%h expected=%h",id,pixel,obs_raw,raw[pixel]);
     seen[pixel]=1;observed=observed+1;
    end
    if(rd_cmd&&rd_cmd_ready)begin
     if(ractive||rd_words==0||{1'b0,rd_addr[11:0]}+rd_words*16>4096)$fatal(1,"ROWTILE_READ_BURST");
     ractive=1;ra=rd_addr;rleft=rd_words;rc=rc+1;
     rh[rd_words]=rh.exists(rd_words)?rh[rd_words]+1:1;
    end
    if(rd_valid&&rd_ready)begin
     if(rd_error||fault==4)injected=1;
     rb=rb+16;ra=ra+16;rleft=rleft-1;if(rleft==0||rd_last)ractive=0;
    end
    if(wr_cmd&&wr_cmd_ready)begin
     if(wactive||bpending||wr_words==0||{1'b0,wr_addr[11:0]}+wr_words*16>4096)$fatal(1,"ROWTILE_WRITE_BURST");
     wactive=1;wa=wr_addr;wleft=wr_words;wc=wc+1;
     wh[wr_words]=wh.exists(wr_words)?wh[wr_words]+1:1;
    end
    if(wr_valid&&wr_ready)begin
     if(!wactive||wr_last!==(wleft==1)||written.exists(wa))$fatal(1,"ROWTILE_WRITE_ORDER");
     wordoff=(wa-cfg_dst)/16;
     ix=(wordoff/16)*4+wordoff%4;iy=(wordoff%16)/4;
     iy=iy+(wordoff/(cfg_ow*4))*4;ix=ix%cfg_ow;pixel=iy*cfg_ow+ix;
     if(!act.exists(pixel)||wr_data!==act[pixel])$fatal(1,"ROWTILE_DDR_DATA id=%0d addr=%h pixel=%0d got=%h expected=%h",id,wa,pixel,wr_data,act[pixel]);
     mem[wa]=wr_data;written[wa]=1;wb=wb+16;wa=wa+16;wleft=wleft-1;
     if(wleft==0)begin wactive=0;bpending=1;bd=9;end
    end
    if(wr_rsp_valid&&wr_rsp_ready)begin bpending=0;bc=bc+1;end
    else if(bpending&&bd>0)bd=bd-1;
   end else begin rcs=0;wcs=0;ws=0;end
   #1;cyc=cyc+1;
  end
 endtask
 task initialize;
  begin
   reset=1;cmd_valid=0;ractive=0;wactive=0;bpending=0;injected=0;
   observed=0;rb=0;wb=0;rc=0;wc=0;bc=0;cyc=0;rcs=0;wcs=0;ws=0;
   seen.delete();written.delete();rh.delete();wh.delete();repeat(5)tick();reset=0;tick();
  end
 endtask
 reg[31:0]crc_actual,crc_expected;
 initial begin
  if(!$value$plusargs("DATA=%s",root))$fatal(1,"missing DATA");
  cf=$fopen({root,"/cases.hex"},"r");if(!cf)$fatal(1,"missing cases");
  while(!$feof(cf))begin
   got=$fscanf(cf,"%h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h\n",
    c[0],c[1],c[2],c[3],c[4],c[5],c[6],c[7],c[8],c[9],c[10],c[11],c[12],c[13],c[14],c[15],c[16],c[17],c[18],c[19],c[20],c[21]);
   if(got!=22)$fatal(1,"bad case record %0d",got);
   id=c[0];fixture=c[1];fault=c[19];reset_after=c[20];
   cfg_h=c[2];cfg_w=c[3];cfg_oh=c[4];cfg_ow=c[5];cfg_cin=c[6];cfg_n=c[7];
   cfg_kernel3=c[8];cfg_stride2=c[9];cfg_activation=c[10];cfg_shift=c[11];cfg_group_offset=c[12];
   cfg_y=c[13];cfg_rows=c[14];cfg_src=c[15];cfg_weight=c[16];cfg_bias=c[17];cfg_dst=c[18];cfg_compact=c[21];
   mem.delete();raw.delete();qexp.delete();act.delete();
   path=$sformatf("%s/data_%0d.hex",root,fixture);fd=$fopen(path,"r");if(!fd)$fatal(1,"missing data");
   while($fscanf(fd,"%h %h\n",address,wordv)==2)mem[address]=wordv;$fclose(fd);
   path=$sformatf("%s/expect_%0d.hex",root,fixture);fd=$fopen(path,"r");if(!fd)$fatal(1,"missing expected");
   while($fscanf(fd,"%h %h %h %h\n",pixel,rv,qe,av)==4)begin raw[pixel]=rv;qexp[pixel]=qe;act[pixel]=av;end
   $fclose(fd);initialize();cmd_valid=1;tick();cmd_valid=0;
   if(reset_after!=0)begin
    while(feed_ticks<reset_after&&cyc<100000)tick();
    if(feed_ticks<reset_after)$fatal(1,"reset injection not reached");
    initialize();cmd_valid=1;tick();cmd_valid=0;
   end
   while(!done&&!error&&cyc<500000)tick();
   if(fault!=0)begin
    if(!error||done||error_code!=(fault==1?2:fault==2?4:fault==4?3:fault==5?5:1))$fatal(1,"ROWTILE_EXPECTED_ERROR id=%0d code=%0d",id,error_code);
    repeat(4)begin tick();if(done)$fatal(1,"error became PASS");end
    $display("ROWTILE_NEGATIVE_PASS id=%0d error=%0d",id,error_code);
   end else begin
    if(!done||error||observed!=raw.num()||wb!=cfg_rows*cfg_ow*16||bc!=wc||rb!=read_bytes||wb!=write_bytes||rc!=read_commands||wc!=write_commands)
     $fatal(1,"ROWTILE_COMPLETION id=%0d observed=%0d expected=%0d code=%0d cycles=%0d",id,observed,raw.num(),error_code,cyc);
    crc_actual=32'hffffffff;crc_expected=32'hffffffff;
    for(integer index=cfg_y*cfg_ow;index<(cfg_y+cfg_rows)*cfg_ow;index=index+1)begin
     iy=index/cfg_ow;ix=index%cfg_ow;
     address=cfg_dst+((iy/4*(cfg_ow/4)+ix/4)*16+(iy%4)*4+ix%4)*16;
     if(!written.exists(address))$fatal(1,"missing DDR word");
     crc_actual=crcword(crc_actual,mem[address]);crc_expected=crcword(crc_expected,act[index]);
    end
    if(crc_actual!==crc_expected||read_wait==0||write_wait==0)$fatal(1,"ROWTILE_CRC_STALL_COVERAGE");
    $display("ROWTILE_CASE_PASS id=%0d cycles=%0d feed=%0d products=%0d read_bytes=%0d write_bytes=%0d AR=%0d AW=%0d B=%0d CRC=%h read_wait=%0d write_wait=%0d",
     id,cycles,feed_ticks,useful_products,rb,wb,rc,wc,bc,~crc_actual,read_wait,write_wait);
    foreach(rh[len])$display("ROWTILE_READ_BURST id=%0d words=%0d count=%0d",id,len,rh[len]);
    foreach(wh[len])$display("ROWTILE_WRITE_BURST id=%0d words=%0d count=%0d",id,len,wh[len]);
   end
   total_cases=total_cases+1;
  end
  if(total_cases!=20)$fatal(1,"missing cases");
  $display("ROWTILE_DIRECTED_PASS cases=%0d",total_cases);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"ROWTILE_DIRECTED_PASS");$fclose(donefile);$finish;
 end
 initial begin #100000000;$fatal(1,"ROWTILE_GLOBAL_TIMEOUT");end
endmodule
