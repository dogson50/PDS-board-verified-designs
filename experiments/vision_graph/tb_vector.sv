`timescale 1ns/1ps
module tb_vector;
 reg clock=0;always #10 clock=~clock;
 reg reset=1,cmd_valid=0;wire cmd_ready;
 reg[2:0]cfg_kind;reg[15:0]cfg_h,cfg_w,cfg_src_w;
 reg[31:0]cfg_a,cfg_b,cfg_dst,cfg_bytes;
 wire rd_cmd,rd_ready,wr_cmd,wr_valid,wr_last,wr_rsp_ready,done,error;
 reg rd_cmd_ready=0,rd_valid=0,rd_last=0,rd_error=0,wr_cmd_ready=0,wr_ready=0,wr_rsp_valid=0,wr_rsp_error=0;
 wire[31:0]rd_addr,wr_addr,read_bytes,write_bytes;wire[8:0]rd_words,wr_words;
 reg[127:0]rd_data=0;wire[127:0]wr_data;wire[3:0]error_code;wire[63:0]cycles;
 vision_vector_ops dut(.*);
 reg[127:0]mem[int unsigned],expected[int unsigned];bit written[int unsigned];
 string root,path;integer fd,cf,got,c[0:12],id,fault,cyc,ra,rleft,wa,wleft,bd,rb,wb,ar,aw,br,n=0,donefile;
 bit ractive,wactive,bpending,injected,rs,cs,ws;reg[40:0]hr,hw;reg[127:0]held;reg hl;
 reg[31:0]a,z;reg[127:0]v;
 function automatic[31:0]crc(input[31:0]old,input[127:0]wordv);
  reg[31:0]s;begin s=old;for(integer j=0;j<16;j=j+1)begin s=s^wordv[j*8+:8];for(integer b=0;b<8;b=b+1)s=(s>>1)^(s[0]?32'hedb88320:0);end crc=s;end
 endfunction
 task tick;begin
  @(negedge clock);rd_cmd_ready=!ractive&&cyc%7!=0;rd_valid=ractive&&cyc%5!=0;
  if(rd_valid&&!mem.exists(ra))$fatal(1,"VECTOR_UNINITIALIZED_READ addr=%h",ra);
  rd_data=mem.exists(ra)?mem[ra]:0;rd_last=rleft==1||(fault==4&&!injected&&rd_valid);rd_error=fault==1&&!injected&&rd_valid;
  wr_cmd_ready=!wactive&&!bpending&&cyc%11!=0;wr_ready=wactive&&cyc%4!=0;
  wr_rsp_valid=bpending&&bd==0&&fault!=5;wr_rsp_error=fault==2;
  @(posedge clock);if(!reset)begin
   if(rs&&(!rd_cmd||{rd_addr,rd_words}!==hr))$fatal(1,"VECTOR_RD_UNSTABLE");
   if(cs&&(!wr_cmd||{wr_addr,wr_words}!==hw))$fatal(1,"VECTOR_WCMD_UNSTABLE");
   if(ws&&(!wr_valid||wr_data!==held||wr_last!==hl))$fatal(1,"VECTOR_WDATA_UNSTABLE");
   rs=rd_cmd&&!rd_cmd_ready;hr={rd_addr,rd_words};cs=wr_cmd&&!wr_cmd_ready;hw={wr_addr,wr_words};ws=wr_valid&&!wr_ready;held=wr_data;hl=wr_last;
   if(done&&(ractive||wactive||bpending||aw!=br))$fatal(1,"VECTOR_PREMATURE_DONE");
   if(rd_cmd&&rd_cmd_ready)begin
    if(ractive||!rd_words||{1'b0,rd_addr[11:0]}+rd_words*16>4096)$fatal(1,"VECTOR_RD_BURST");
    ractive=1;ra=rd_addr;rleft=rd_words;ar=ar+1;
   end
   if(rd_valid&&rd_ready)begin if(rd_error||fault==4)injected=1;rb=rb+16;ra=ra+16;rleft=rleft-1;if(!rleft)ractive=0;end
   if(wr_cmd&&wr_cmd_ready)begin
    if(wactive||bpending||!wr_words||{1'b0,wr_addr[11:0]}+wr_words*16>4096)$fatal(1,"VECTOR_WR_BURST");
    wactive=1;wa=wr_addr;wleft=wr_words;aw=aw+1;
   end
   if(wr_valid&&wr_ready)begin
    if(!wactive||wr_last!==(wleft==1)||written.exists(wa))$fatal(1,"VECTOR_WR_ORDER");
    if(!expected.exists(wa)||wr_data!==expected[wa])$fatal(1,"VECTOR_NUMERIC id=%0d addr=%h got=%h expected=%h",id,wa,wr_data,expected[wa]);
    mem[wa]=wr_data;written[wa]=1;wb=wb+16;wa=wa+16;wleft=wleft-1;
    if(!wleft)begin wactive=0;bpending=1;bd=9;end
   end
   if(wr_rsp_valid&&wr_rsp_ready)begin bpending=0;br=br+1;end else if(bpending&&bd>0)bd=bd-1;
  end
  #1;cyc=cyc+1;
 end endtask
 task initialize;begin
  reset=1;cmd_valid=0;ractive=0;wactive=0;bpending=0;injected=0;rs=0;cs=0;ws=0;
  cyc=0;rb=0;wb=0;ar=0;aw=0;br=0;written.delete();repeat(5)tick();reset=0;tick();
 end endtask
 initial begin
  if(!$value$plusargs("DATA=%s",root))$fatal(1,"missing DATA");
  cf=$fopen({root,"/vector_cases.hex"},"r");if(!cf)$fatal(1,"missing cases");
  while(!$feof(cf))begin
   got=$fscanf(cf,"%h %h %h %h %h %h %h %h %h %h %h %h %h\n",c[0],c[1],c[2],c[3],c[4],c[5],c[6],c[7],c[8],c[9],c[10],c[11],c[12]);
   if(got!=13)$fatal(1,"bad case");id=c[0];fault=c[11];cfg_kind=c[1];cfg_h=c[2];cfg_w=c[3];cfg_src_w=c[4];cfg_a=c[5];cfg_b=c[6];cfg_dst=c[7];cfg_bytes=c[8];
   mem.delete();expected.delete();path=$sformatf("%s/vector_data_%0d.hex",root,c[9]);fd=$fopen(path,"r");if(!fd)$fatal(1,"missing data");
   while($fscanf(fd,"%h %h\n",a,v)==2)mem[a]=v;$fclose(fd);
   path=$sformatf("%s/vector_expect_%0d.hex",root,c[9]);fd=$fopen(path,"r");if(!fd)$fatal(1,"missing oracle");
   while($fscanf(fd,"%h %h\n",a,v)==2)expected[a]=v;$fclose(fd);
   initialize();cmd_valid=1;tick();cmd_valid=0;
   if(c[12])begin while(cyc<c[12])tick();initialize();cmd_valid=1;tick();cmd_valid=0;end
   while(!done&&!error&&cyc<600000)tick();
   if(fault)begin
    if(!error||done||error_code!=(fault==1?2:fault==2?4:fault==3?1:fault==4?3:5))$fatal(1,"VECTOR_EXPECTED_ERROR id=%0d code=%0d",id,error_code);
    repeat(4)begin tick();if(done)$fatal(1,"VECTOR_ERROR_BECAME_DONE");end
    $display("VECTOR_NEGATIVE_PASS id=%0d error=%0d",id,error_code);
   end else begin
    if(!done||error||written.num()!=expected.num()||rb!=read_bytes||wb!=write_bytes||aw!=br)$fatal(1,"VECTOR_COMPLETION id=%0d state=%0d cycles=%0d",id,dut.state,cyc);
    z=32'hffffffff;foreach(expected[index])begin if(!written.exists(index)||mem[index]!==expected[index])$fatal(1,"VECTOR_DDR_COMPARE");z=crc(z,mem[index]);end
    $display("VECTOR_CASE_PASS id=%0d cycles=%0d read_bytes=%0d write_bytes=%0d AR=%0d AW=%0d B=%0d CRC=%0h",id,cycles,rb,wb,ar,aw,br,~z);
   end
   n=n+1;
  end
  if(n!=22)$fatal(1,"VECTOR_MISSING_CASES");$display("VECTOR_DIRECTED_PASS cases=%0d",n);
  donefile=$fopen("qualification.done","w");$fdisplay(donefile,"VECTOR_DIRECTED_PASS");$fclose(donefile);$finish;
 end
 initial begin #500000000;$fatal(1,"VECTOR_GLOBAL_TIMEOUT");end
endmodule
