`timescale 1ns/1ps
module tb_shared_dma;
 parameter N_HALF=10, U_HALF=2.5, DELAY=37;
reg  clk=0;
reg  rst_n=0;
reg  ui_clk=0;
reg  ui_rst_n=0;
reg  clear_error_i=0;
reg  rd_cmd_valid_i=0;
wire  rd_cmd_ready_o;
reg [31:0] rd_addr_i=0;
reg [15:0] rd_bytes_i=0;
wire  rd_valid_o;
reg  rd_ready_i=0;
wire [63:0] rd_data_o;
wire [7:0] rd_keep_o;
wire  rd_last_o;
wire  rd_error_o;
reg  wr_cmd_valid_i=0;
wire  wr_cmd_ready_o;
reg [31:0] wr_addr_i=0;
reg [15:0] wr_bytes_i=0;
reg  wr_valid_i=0;
wire  wr_ready_o;
reg [63:0] wr_data_i=0;
reg [7:0] wr_keep_i=0;
reg  wr_last_i=0;
wire  wr_error_o;
wire  fenced_o;
wire  busy_o;
wire  bus_error_o;
reg  bg_start_i=0;
reg [31:0] bg_addr_i=0;
reg [31:0] bg_words_i=0;
wire  bg_busy_o;
wire [31:0] rd_bytes_count_o;
wire [31:0] wr_bytes_count_o;
wire [31:0] pending_b_o;
wire  nw_req_o;
wire  nw_grant_i;
wire [31:0] nw_addr_o;
wire [15:0] nw_beats_o;
wire [255:0] nw_data_o;
wire [31:0] nw_strb_o;
wire  nw_take_i;
wire  nw_done_i;
wire  nw_error_i;
wire  nw_pending_b_i;
wire  nr_req_o;
wire  nr_grant_i;
wire [31:0] nr_addr_o;
wire [15:0] nr_beats_o;
wire [255:0] nr_data_i;
wire  nr_valid_i;
wire  nr_done_i;
wire  nr_error_i;
 always #(N_HALF) clk=~clk;
 always #(U_HALF) ui_clk=~ui_clk;
 npu_shared_dma dut(.*);
 reg inject_read_error=0,inject_write_error=0,cpu_error=0;
 reg [31:0] c1_addr=32'h20000,c1_words=128,c1_data=0;
 reg [3:0] c1_strb=15;reg c1_start=0,c1_valid=0;wire c1_ready,c1_done,c1_error;
 reg [31:0] c2_addr=32'h30000,c2_words=128,c2_data=0;
 reg [3:0] c2_strb=15;reg c2_start=0,c2_valid=0;wire c2_ready,c2_done,c2_error;
 reg [31:0] cr_addr=32'h40000,cr_words=128;reg cr_start=0,cr_ready=1;
 wire [31:0] cr_data;wire cr_valid,cr_last;
 shared_dma_fixture #(.DELAY(DELAY)) ram(
 .clk(ui_clk),.rst_n(ui_rst_n),.inject_read_error(inject_read_error),.inject_write_error(inject_write_error),
 .cpu_error(cpu_error),.c1_addr(c1_addr),.c1_words(c1_words),.c1_data(c1_data),.c1_strb(c1_strb),
 .c1_start(c1_start),.c1_valid(c1_valid),.c1_ready(c1_ready),.c1_done(c1_done),.c1_error(c1_error),
 .c2_addr(c2_addr),.c2_words(c2_words),.c2_data(c2_data),.c2_strb(c2_strb),
 .c2_start(c2_start),.c2_valid(c2_valid),.c2_ready(c2_ready),.c2_done(c2_done),.c2_error(c2_error),
 .cr_addr(cr_addr),.cr_words(cr_words),.cr_start(cr_start),.cr_ready(cr_ready),
 .cr_data(cr_data),.cr_valid(cr_valid),.cr_last(cr_last),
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
 function automatic [7:0] pat(input integer a);pat=(a*37+91)^8'hc7;endfunction
 integer checks=0,commands=0,delayed_fence_checks=0,read_stalls=0;
 reg [73:0] saved_rx;reg held_rx=0;
 always @(posedge clk)if(rst_n)begin
  if(held_rx&&{rd_error_o,rd_last_o,rd_keep_o,rd_data_o}!==saved_rx)$fatal(1,"read payload changed under stall");
  held_rx<=rd_valid_o&&!rd_ready_i;
  saved_rx<={rd_error_o,rd_last_o,rd_keep_o,rd_data_o};
  if(held_rx)read_stalls<=read_stalls+1;
  if(ram.btimer>0 && dut.wa)begin
   delayed_fence_checks<=delayed_fence_checks+1;
   if(fenced_o)$fatal(1,"early fence before BRESP");
  end
 end else held_rx<=0;
 task automatic clear_err;
  @(negedge clk);clear_error_i=1;@(negedge clk);clear_error_i=0;
 endtask
 task automatic write_cmd(input integer a,n,input integer expect_err);
  integer j,k,words;
  begin
   @(negedge clk);wr_addr_i=a;wr_bytes_i=n;wr_cmd_valid_i=1;
   do @(posedge clk);while(!wr_cmd_ready_o);
   @(negedge clk);wr_cmd_valid_i=0;
   words=(n+7)/8;
   for(j=0;j<words;j=j+1)begin
    repeat(j%3)@(negedge clk);
    wr_valid_i=1;wr_last_i=(j==words-1);wr_keep_i=0;
    for(k=0;k<8;k=k+1)begin wr_data_i[k*8+:8]=pat(a+j*8+k);wr_keep_i[k]=(j*8+k<n);end
    do @(posedge clk);while(!wr_ready_o);
    @(negedge clk);wr_valid_i=0;
   end
   wait(fenced_o);@(negedge clk);
   if(bus_error_o!==expect_err[0])$fatal(1,"write error got=%b expected=%b a=%h n=%0d",bus_error_o,expect_err[0],a,n);
   commands=commands+1;
  end
 endtask
 task automatic read_cmd(input integer a,n,input integer expect_err,input integer bad);
  integer pos,k;reg [7:0] keep;
  begin
   @(negedge clk);rd_addr_i=a;rd_bytes_i=n;rd_cmd_valid_i=1;
   do @(posedge clk);while(!rd_cmd_ready_o);
   @(negedge clk);rd_cmd_valid_i=0;pos=0;
   while(pos<n || (bad&&pos==0))begin
    rd_ready_i=0;repeat(3)@(negedge clk);rd_ready_i=1;
    do @(posedge clk);while(!rd_valid_o);
    keep=bad?0:((n-pos>=8)?255:255>>(8-(n-pos)));
    if(rd_keep_o!==keep || rd_last_o!==(bad||pos+8>=n))$fatal(1,"read shape a=%h n=%d pos=%d keep=%h last=%b",a,n,pos,rd_keep_o,rd_last_o);
    if(rd_error_o!==expect_err[0])$fatal(1,"read error status");
    for(k=0;k<8;k=k+1)if(keep[k])begin
     if(rd_data_o[k*8+:8]!==ram.mem[(a+pos+k)&20'hfffff])$fatal(1,"read data a=%h pos=%d byte=%d",a,pos,k);
     checks=checks+1;
    end
    @(negedge clk);rd_ready_i=0;pos=bad?((n==0)?1:n):pos+8;
   end
   wait(fenced_o);commands=commands+1;
  end
 endtask
 task automatic transfer(input integer a,n);
  integer k;
  begin
   for(k=a-32;k<a+n+32;k=k+1)ram.mem[k]=8'ha5;
   write_cmd(a,n,0);
   for(k=a-32;k<a+n+32;k=k+1)begin
    if(ram.mem[k]!==((k>=a&&k<a+n)?pat(k):8'ha5))$fatal(1,"guard/write byte a=%h n=%d index=%h got=%h",a,n,k,ram.mem[k]);
    checks=checks+1;
   end
   read_cmd(a,n,0,0);
  end
 endtask
 task automatic legacy_write(input integer channel);
  integer j,pass;
  begin for(pass=0;pass<3;pass=pass+1)begin
   @(negedge ui_clk);if(channel==1)c1_start=1;else c2_start=1;
   repeat(2)@(negedge ui_clk);c1_start=0;c2_start=0;
   for(j=0;j<128;j=j+1)begin
    if(channel==1)begin c1_valid=1;c1_data=32'hcd010000+j;end
    else begin c2_valid=1;c2_data=32'hcd020000+j;end
    do @(posedge ui_clk);while(channel==1?!c1_ready:!c2_ready);
    @(negedge ui_clk);if(channel==1)c1_valid=0;else c2_valid=0;
   end
   if(channel==1)begin wait(c1_done);if(c1_error!==cpu_error)$fatal(1,"CPU error isolation");end
   else begin wait(c2_done);if(c2_error!==cpu_error)$fatal(1,"SD error isolation");end
   repeat(8)@(negedge ui_clk);
  end end
 endtask
 task automatic legacy_read;
  integer j,pass;
  begin for(pass=0;pass<3;pass=pass+1)begin
   @(negedge ui_clk);cr_start=1;repeat(2)@(negedge ui_clk);cr_start=0;
   for(j=0;j<128;j=j+1)begin
    do @(posedge ui_clk);while(!cr_valid);
    if(cr_data!==32'h55443322 || cr_last!==(j==127))$fatal(1,"legacy CPU read data/last j=%d",j);
   end
   repeat(15)@(negedge ui_clk);
  end end
 endtask
 integer i,j,b0;
 initial begin
  for(i=0;i<1048576;i=i+1)ram.mem[i]=8'ha5;
  for(i=0;i<512;i=i+1)ram.mem[32'h40000+i]=(i%4==0)?8'h22:(i%4==1)?8'h33:(i%4==2)?8'h44:8'h55;
  repeat(6)@(negedge clk);rst_n=1;ui_rst_n=1;repeat(6)@(negedge clk);
  transfer('h108,1);transfer('h210,7);transfer('h308,8);transfer('h418,9);
  transfer('h518,31);transfer('h600,32);transfer('h718,33);
  transfer('h808,511);transfer('h1018,512);transfer('h1ff8,513);transfer('h4ff8,4096);
  transfer('h7ff8,65535);
  $display("PASS byte counts, all prefix lanes, guards, 4KiB and maximum length");
  fork
   transfer('h1018,8191);
   legacy_write(1);
   legacy_write(2);
   legacy_read;
  join
  for(j=0;j<128;j=j+1)for(i=0;i<4;i=i+1)begin
   if(ram.mem['h20000+j*4+i]!==((32'hcd010000+j)>>(i*8)&255))$fatal(1,"CPU write payload");
   if(ram.mem['h30000+j*4+i]!==((32'hcd020000+j)>>(i*8)&255))$fatal(1,"SD write payload");
  end
  if(ram.legacy_grants<9 || ram.npu_grants<20)$fatal(1,"vacuous arbitration coverage");
  $display("PASS CPU W1 / SD W2 / CPU R2 / NPU concurrency");
  inject_read_error=1;read_cmd('h108,128,1,0);inject_read_error=0;clear_err;
  inject_write_error=1;write_cmd('h108,128,1);inject_write_error=0;clear_err;
  cpu_error=1;
  fork legacy_write(1);transfer('h818,128);join
  cpu_error=0;
  clear_err;transfer('h818,128);
  $display("PASS response errors, ownership isolation and recovery");
  b0=ram.aw_count;write_cmd('h109,9,1);clear_err;
  read_cmd('h10000000,8,1,1);clear_err;
  write_cmd('h108,0,1);clear_err;read_cmd('h108,0,1,1);clear_err;
  if(ram.aw_count!=b0)$fatal(1,"invalid write accessed DDR");
  @(negedge clk);bg_start_i=1;bg_addr_i='h16008;bg_words_i=131;
  @(negedge clk);bg_start_i=0;
  wait(bg_busy_o);wait(fenced_o);
  for(j=0;j<131;j=j+1)for(i=0;i<8;i=i+1)
   if(ram.mem['h16008+j*8+i]!==((64'h51a7000000000000+j)>>(i*8)&255))$fatal(1,"background payload");
  @(negedge clk);bg_start_i=1;bg_addr_i='h18000;bg_words_i=8192;
  @(negedge clk);bg_start_i=0;wait(bg_busy_o);repeat(7)@(negedge clk);
  rst_n=0;ui_rst_n=0;repeat(6)@(negedge clk);rst_n=1;ui_rst_n=1;
  repeat(10)@(negedge clk);transfer('h108,513);
  if(delayed_fence_checks<10||read_stalls<10)$fatal(1,"vacuous stall coverage");
  $display("SHARED_DMA_PASS checks=%0d commands=%0d grants=%0d legacy=%0d max_grant_wait=%0d fence_checks=%0d read_stalls=%0d",checks,commands,ram.grants,ram.legacy_grants,ram.max_wait,delayed_fence_checks,read_stalls);
  $finish;
 end
 initial begin #100000000;$fatal(1,"timeout rs=%d ws=%d WR_S=%d",dut.rs,dut.ws,ram.u_ddr.WR_S);end
endmodule
