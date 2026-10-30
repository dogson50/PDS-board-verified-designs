`timescale 1ns/1ps
module tb_graph_directed;
 GTP_GRS GRS_INST(.GRS_N(1'b1));
 reg clock=0;always #10 clock=~clock;
 reg reset=1,cmd_valid=0;reg[6:0]cmd_op;
 wire cmd_ready,done,error;wire[3:0]error_code;
 wire rd_cmd,rd_ready,wr_cmd,wr_valid,wr_last,wr_rsp_ready;
 reg rd_cmd_ready=0,rd_valid=0,rd_last=0,rd_error=0,wr_cmd_ready=0,wr_ready=0,wr_rsp_valid=0,wr_rsp_error=0;
 wire[31:0]rd_addr,wr_addr,obs_pixel;wire[8:0]rd_words,wr_words;
 reg[127:0]rd_data=0;wire[127:0]wr_data,obs_quant,obs_activated;wire[511:0]obs_raw;
 wire obs_valid;wire[6:0]obs_op;wire[4:0]obs_group;
 vision_graph_kernel dut(.*);
 reg[127:0]mem[int unsigned],expected[int unsigned],qexp[int unsigned];reg[511:0]raw[int unsigned];
 bit written[int unsigned],seen[int unsigned];
 string root,path;integer fd,cf,got,id,fault,cyc,ra,rleft,wa,wleft,bd,rb,wb,ar,aw,br,n=0,donefile,obs_count;
 integer op,w,h,dst,bytes_count,off,x,y;
 bit ractive,wactive,bpending,injected,rs,cs,ws;reg[40:0]hr,hw;reg[127:0]held;reg hl;
 reg[31:0]a,z;reg[127:0]v,q;reg[511:0]r;
 function automatic[31:0]crc(input[31:0]old,input[127:0]wordv);
  reg[31:0]s;begin s=old;for(integer j=0;j<16;j=j+1)begin s=s^wordv[j*8+:8];for(integer b=0;b<8;b=b+1)s=(s>>1)^(s[0]?32'hedb88320:0);end crc=s;end
 endfunction
 task tick;begin
  @(negedge clock);rd_cmd_ready=!ractive&&cyc%7!=0;rd_valid=ractive&&cyc%5!=0;
  if(rd_valid&&!mem.exists(ra))$fatal(1,"GRAPH_LAYER_UNINITIALIZED_READ addr=%h",ra);
  rd_data=mem.exists(ra)?mem[ra]:0;rd_last=rleft==1;rd_error=fault==2&&!injected&&rd_valid;
  wr_cmd_ready=!wactive&&!bpending&&cyc%11!=0;wr_ready=wactive&&cyc%4!=0;
  wr_rsp_valid=bpending&&bd==0;wr_rsp_error=fault==4;
  @(posedge clock);if(!reset)begin
   if(rs&&(!rd_cmd||{rd_addr,rd_words}!==hr))$fatal(1,"GRAPH_LAYER_RD_UNSTABLE");
   if(cs&&(!wr_cmd||{wr_addr,wr_words}!==hw))$fatal(1,"GRAPH_LAYER_WCMD_UNSTABLE");
   if(ws&&(!wr_valid||wr_data!==held||wr_last!==hl))$fatal(1,"GRAPH_LAYER_WDATA_UNSTABLE");
   rs=rd_cmd&&!rd_cmd_ready;hr={rd_addr,rd_words};cs=wr_cmd&&!wr_cmd_ready;hw={wr_addr,wr_words};ws=wr_valid&&!wr_ready;held=wr_data;hl=wr_last;
   if(done&&(ractive||wactive||bpending||aw!=br))$fatal(1,"GRAPH_LAYER_PREMATURE_DONE");
   if(obs_valid)begin
    x=obs_pixel%w;y=obs_pixel/w;
    off=(((obs_group*(h/4)+y/4)*(w/4)+x/4)*16+(y%4)*4+x%4)*16;
    a=dst+off;
    if(obs_op!=op||seen.exists(a)||!raw.exists(a)||obs_raw!==raw[a]||obs_quant!==qexp[a]||obs_activated!==expected[a])
     $fatal(1,"GRAPH_LAYER_RAW_QUANT_ACT op=%0d group=%0d pixel=%0d",op,obs_group,obs_pixel);
    seen[a]=1;obs_count=obs_count+1;
   end
   if(rd_cmd&&rd_cmd_ready)begin
    if(ractive||!rd_words||{1'b0,rd_addr[11:0]}+rd_words*16>4096)$fatal(1,"GRAPH_LAYER_RD_BURST");
    ractive=1;ra=rd_addr;rleft=rd_words;ar=ar+1;
   end
   if(rd_valid&&rd_ready)begin if(rd_error)injected=1;rb=rb+16;ra=ra+16;rleft=rleft-1;if(!rleft)ractive=0;end
   if(wr_cmd&&wr_cmd_ready)begin
    if(wactive||bpending||!wr_words||{1'b0,wr_addr[11:0]}+wr_words*16>4096)$fatal(1,"GRAPH_LAYER_WR_BURST");
    wactive=1;wa=wr_addr;wleft=wr_words;aw=aw+1;
   end
   if(wr_valid&&wr_ready)begin
    if(!wactive||wr_last!==(wleft==1)||written.exists(wa))$fatal(1,"GRAPH_LAYER_WR_ORDER");
    if(!expected.exists(wa)||wr_data!==expected[wa])$fatal(1,"GRAPH_LAYER_NUMERIC op=%0d addr=%h",op,wa);
    mem[wa]=wr_data;written[wa]=1;wb=wb+16;wa=wa+16;wleft=wleft-1;
    if(!wleft)begin wactive=0;bpending=1;bd=9;end
   end
   if(wr_rsp_valid&&wr_rsp_ready)begin bpending=0;br=br+1;end else if(bpending&&bd>0)bd=bd-1;
  end
  #1;cyc=cyc+1;
 end endtask
 initial begin
  if(!$value$plusargs("DATA=%s",root))$fatal(1,"missing DATA");
  cf=$fopen({root,"/cases.hex"},"r");if(!cf)$fatal(1,"missing cases");
  while(!$feof(cf))begin
   got=$fscanf(cf,"%h %h %h %h %h %h %h\n",id,op,h,w,dst,bytes_count,fault);
   if(got!=7)$fatal(1,"bad case");cmd_op=op;mem.delete();expected.delete();raw.delete();qexp.delete();seen.delete();written.delete();
   if(op<74)begin
    path=$sformatf("%s/data_%0d.hex",root,op);fd=$fopen(path,"r");if(!fd)$fatal(1,"missing data");
    while($fscanf(fd,"%h %h\n",a,v)==2)mem[a]=v;$fclose(fd);
    path=$sformatf("%s/expect_%0d.hex",root,op);fd=$fopen(path,"r");if(!fd)$fatal(1,"missing oracle");
    while($fscanf(fd,"%h %h %h %h\n",a,r,q,v)==4)begin raw[a]=r;qexp[a]=q;expected[a]=v;end $fclose(fd);
   end
   reset=1;cmd_valid=0;ractive=0;wactive=0;bpending=0;injected=0;rs=0;cs=0;ws=0;
   cyc=0;rb=0;wb=0;ar=0;aw=0;br=0;obs_count=0;repeat(5)tick();reset=0;tick();cmd_valid=1;tick();cmd_valid=0;
   while(!done&&!error&&cyc<2000000)tick();
   if(fault)begin
    if(!error||done||error_code!=fault)$fatal(1,"GRAPH_LAYER_EXPECTED_ERROR id=%0d code=%0d",id,error_code);
    repeat(4)begin tick();if(done)$fatal(1,"GRAPH_LAYER_ERROR_DONE");end
    $display("GRAPH_LAYER_NEGATIVE_PASS id=%0d code=%0d",id,error_code);
   end else begin
    if(!done||error||written.num()!=expected.num()||seen.num()!=expected.num()||wb!=bytes_count||aw!=br)$fatal(1,"GRAPH_LAYER_COMPLETION op=%0d code=%0d",op,error_code);
    z=32'hffffffff;foreach(expected[index])begin if(!written.exists(index)||mem[index]!==expected[index])$fatal(1,"GRAPH_LAYER_DDR_COMPARE");z=crc(z,mem[index]);end
    $display("GRAPH_LAYER_PASS op=%0d cycles=%0d read_bytes=%0d write_bytes=%0d AR=%0d AW=%0d B=%0d raw_words=%0d CRC=%0h",op,cyc,rb,wb,ar,aw,br,obs_count,~z);
   end
   n=n+1;
  end
  if(n!=6)$fatal(1,"GRAPH_LAYER_MISSING_CASES");$display("GRAPH_LAYER_DIRECTED_PASS cases=%0d",n);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"GRAPH_LAYER_DIRECTED_PASS");$fclose(donefile);$finish;
 end
 initial begin #200000000;$fatal(1,"GRAPH_LAYER_GLOBAL_TIMEOUT");end
endmodule
