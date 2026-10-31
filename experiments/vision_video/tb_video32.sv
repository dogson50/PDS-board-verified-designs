`timescale 1ns/1ps
module tb_video32;
 reg clk=0,uclk=0,rst_n=0;
 always #10 clk=~clk;
 always #4 uclk=~uclk;
 reg frame_valid=0;reg [31:0] frame_base=0,frame_id=0;
 wire cmd,cmdready,valid,take,last,err,wide,quad;
 wire [31:0] addr,keep;wire [15:0] bytes;wire [2:0] blocks;wire [255:0] data;
 wire mv,ml,done,error;reg mr=0;wire [47:0] pair;
 wire [31:0] source_bytes,source_pairs,accepted_frame_id;
 reg [5:0] s_cmd='0,s_ready='0;
 wire [5:0] s_cmd_ready,s_valid,s_last,s_error;
 reg [5:0][31:0] s_addr='0;reg [5:0][15:0] s_bytes='0;
 reg [5:0][2:0] s_blocks='0;reg [5:0] s_wide='0,s_quad='0;
 wire [5:0][255:0] s_data;wire [5:0][31:0] s_keep;
 wire nr_req;reg nr_grant=0,nr_valid=0,nr_done=0,nr_error=0;
 wire [31:0] nr_addr;wire [15:0] nr_beats;reg [255:0] nr_data=0;
 reg [31:0] video[0:921599];reg [47:0] golden[0:230399];
 integer mode=0,case_no=0,cycles=0,pairs=0,commands=0,bursts=0,total_beats=0,completion_file;
 integer pending=0,beat=0,length=0,delay_count=0;reg [31:0] burst_addr=0;
 reg injecting=0;reg [31:0] rng=32'h53c0a511;
 reg stalled=0;reg [48:0] held_output;
 string dir;
 always @*begin
  s_cmd='0;s_ready='0;s_addr='0;s_bytes='0;s_blocks='0;s_wide='0;s_quad='0;
  s_cmd[1]=cmd;s_addr[1]=addr;s_bytes[1]=bytes;s_blocks[1]=blocks;
  s_wide[1]=wide;s_quad[1]=quad;s_ready[1]=take;
 end
 assign cmdready=s_cmd_ready[1];assign valid=s_valid[1]&&mode!=5;
 assign data=s_data[1];assign keep=(mode==2&&pairs==0)?32'h00007fff:s_keep[1];
 assign last=(mode==3&&pairs==0)?1'b1:s_last[1];assign err=s_error[1];
 vision_video32_reader #(.WAIT_LIMIT(512)) dut(
  .clk,.rst_n,.frame_valid,.frame_base,.frame_id,.tr_cmd(cmd),.tr_cmd_ready(cmdready),
  .tr_addr(addr),.tr_bytes(bytes),.tr_blocks(blocks),.tr_wide(wide),.tr_quad(quad),
  .tr_valid(valid),.tr_take(take),.tr_data(data),.tr_keep(keep),.tr_last(last),.tr_error(err),
  .m_valid(mv),.m_ready(mr),.m_pair(pair),.m_last(ml),.done,.protocol_error(error),
  .source_bytes,.source_pairs,.accepted_frame_id);
 p125_unified_tagged_read_engine #(.CAMERA_VIDEO(1)) engine(
  .clk,.rst_n,.ui_clk(uclk),.ui_rst_n(rst_n),.s_cmd,.s_cmd_ready,.s_addr,.s_bytes,.s_blocks,
  .s_wide,.s_quad,.s_valid,.s_ready,.s_data,.s_keep,.s_last,.s_error,
  .nr_req,.nr_grant,.nr_addr,.nr_beats,.nr_data,.nr_valid,.nr_done,.nr_error,.idle_n_o(),.idle_ui_o());
 // Native DDR port has no RREADY: issue only after engine reserves burst credit.
 always @(negedge uclk)begin
  nr_grant=0;nr_valid=0;nr_done=0;nr_error=0;
  if(!rst_n)begin pending=0;beat=0;delay_count=0;bursts=0;total_beats=0;end
  else if(pending==0&&nr_req&&cycles%5!=0)begin
   if(nr_addr<frame_base||nr_addr+nr_beats*32>frame_base+3686400||nr_beats==0||nr_beats>16||
      (nr_addr%4096)+nr_beats*32>4096)$fatal(1,"native address/burst boundary");
   nr_grant=1;burst_addr=nr_addr;length=nr_beats;beat=0;pending=1;bursts=bursts+1;
  end else if(pending==1)begin
   if(cycles%7!=2)begin
    for(integer k=0;k<8;k=k+1)nr_data[k*32+:32]=video[(burst_addr-frame_base)/4+beat*8+k];
    nr_valid=1;beat=beat+1;total_beats=total_beats+1;
    if(beat==length)begin pending=2;delay_count=3;end
   end
  end else if(pending==2)begin
   if(delay_count>0)delay_count=delay_count-1;
   else begin nr_done=1;nr_error=mode==4;pending=0;end
  end
 end
 always @(negedge clk)begin
  rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};mr=rng[2:0]!=0;
 end
 always @(posedge clk)begin
  if(!rst_n)begin cycles=0;pairs=0;commands=0;stalled=0;end
  else begin
   cycles=cycles+1;
   if(cycles>2000000)$fatal(1,"video bounded watchdog case=%0d",case_no);
   if(stalled&&{ml,pair}!==held_output)$fatal(1,"output changed while stalled");
   stalled=mv&&!mr;held_output={ml,pair};
   if(cmd&&cmdready)begin
    if(addr!==frame_base+commands*10240||bytes!=5120||blocks!=1||!wide||quad)$fatal(1,"row descriptor");
    commands=commands+1;
   end
   if(mv&&mr)begin
    if(pair!==golden[pairs]||ml!==(pairs==230399))$fatal(1,"pixel/frame golden pair=%0d got=%h expected=%h",pairs,pair,golden[pairs]);
    pairs=pairs+1;
   end
  end
 end
 task automatic reset_case(input integer m,input integer n);
  begin
   @(negedge clk);rst_n=0;frame_valid=0;mode=m;case_no=n;
   repeat(12)@(negedge clk);rst_n=1;
   repeat(4)@(negedge clk);frame_valid=1;
  end
 endtask
 initial begin
  if(!$value$plusargs("DATA=%s",dir))$fatal(1,"DATA required");
  $readmemh({dir,"/video0.hex"},video);$readmemh({dir,"/pairs0.hex"},golden);
  frame_base=0;frame_id=32'hc001;
  reset_case(0,0);wait(done||error);@(negedge clk);
  if(error||pairs!=230400||commands!=360||source_bytes!=1843200||source_pairs!=230400||accepted_frame_id!=frame_id)$fatal(1,"frame0 completion");
  $display("VIDEO_FRAME_PASS id=%h pairs=%0d bytes=%0d commands=%0d bursts=%0d beats=%0d cycles=%0d",frame_id,pairs,source_bytes,commands,bursts,total_beats,cycles);
  rst_n=0;repeat(12)@(negedge clk);
  $readmemh({dir,"/video1.hex"},video);$readmemh({dir,"/pairs1.hex"},golden);
  frame_base=32'h02000000;frame_id=32'hc002;
  reset_case(0,1);wait(done||error);@(negedge clk);
  if(error||pairs!=230400||commands!=360||source_bytes!=1843200||accepted_frame_id!=frame_id)$fatal(1,"frame1 completion");
  $display("VIDEO_FRAME_PASS id=%h pairs=%0d bytes=%0d commands=%0d bursts=%0d beats=%0d cycles=%0d",frame_id,pairs,source_bytes,commands,bursts,total_beats,cycles);
  for(integer f=2;f<=5;f=f+1)begin
   reset_case(f,f);wait(error);repeat(10)@(negedge clk);
   if(done)$fatal(1,"fault reported success");
   $display("VIDEO_FAULT_PASS mode=%0d pairs=%0d cycles=%0d",f,pairs,cycles);
  end
  frame_base=32'h03000000;reset_case(0,6);wait(error);@(negedge clk);
  if(commands!=0||bursts!=0||done)$fatal(1,"illegal frame address escaped");
  $display("VIDEO_BAD_ADDRESS_PASS");
  // Reset halfway through a live frame, then prove clean restart at pair0.
  frame_base=32'h01000000;reset_case(0,7);wait(pairs==123);reset_case(0,8);
  wait(done||error);@(negedge clk);if(error||pairs!=230400)$fatal(1,"reset restart");
  $display("VIDEO_RESET_PASS");
  $display("VIDEO32_SUITE_PASS frames=3 full_pixels=2764800 faults=5 reset_midframe=1");
  completion_file=$fopen("qualification.done","w");
  $fdisplay(completion_file,"VIDEO32_SUITE_PASS");$fclose(completion_file);
  $finish;
 end
endmodule
