`timescale 1ns/1ps
module tb_l2_cache_core;
  reg clk=0, rst=1;
  always #5 clk=~clk;
  reg req_v=0, req_w=0; reg [31:0] req_a; reg [255:0] req_d; reg [31:0] req_s;
  wire req_r;
  wire rsp_v; reg rsp_r=0; wire [255:0] rsp_d; wire rsp_e;
  wire mm_v; wire mm_w; wire [31:0] mm_a; wire [255:0] mm_d; wire mm_rsp_r; wire mm_req_r=1'b1;
  reg mr_v=0, mr_e=0; reg [255:0] mr_d;
  reg m_pending=0, force_error=0; reg [31:0] paddr; reg pwrite; reg [255:0] pdata;
  reg maint_v=0; reg [1:0] maint_cmd; reg [31:0] maint_addr; wire maint_r;
  wire maint_done; reg maint_done_r=0; wire maint_err;
  wire busy, hit, miss, wb;
  reg [255:0] mem [0:2047]; integer i; integer mem_reads=0, mem_writes=0;
  l2_cache_core dut(.*,
    .clk_i(clk), .rst_i(rst), .req_valid_i(req_v), .req_ready_o(req_r),
    .req_write_i(req_w), .req_addr_i(req_a), .req_wdata_i(req_d), .req_wstrb_i(req_s),
    .rsp_valid_o(rsp_v), .rsp_ready_i(rsp_r), .rsp_rdata_o(rsp_d), .rsp_error_o(rsp_e),
    .mem_req_valid_o(mm_v), .mem_req_ready_i(mm_req_r), .mem_req_write_o(mm_w), .mem_req_addr_o(mm_a), .mem_req_wdata_o(mm_d),
    .mem_rsp_valid_i(mr_v), .mem_rsp_ready_o(mm_rsp_r), .mem_rsp_rdata_i(mr_d), .mem_rsp_error_i(mr_e),
    .maint_valid_i(maint_v), .maint_ready_o(maint_r), .maint_cmd_i(maint_cmd), .maint_addr_i(maint_addr),
    .maint_done_o(maint_done), .maint_done_ready_i(maint_done_r), .maint_error_o(maint_err),
    .busy_o(busy), .hit_event_o(hit), .miss_event_o(miss), .writeback_event_o(wb));
  // One-cycle, lossless line memory.  Address is line-aligned; 11 bits gives
  // ample locations for the directed aliases below.
  always @(posedge clk) begin
    mr_v <= 0; mr_e <= 0;
    if (m_pending) begin
      mr_v <= 1; mr_e <= force_error; force_error <= 0;
      mr_d <= mem[paddr[15:5]];
      m_pending <= 0;
    end
    if (mm_v && mm_req_r) begin
      paddr <= mm_a; pwrite <= mm_w; pdata <= mm_d;
      if (mm_w) begin mem[mm_a[15:5]] <= mm_d; mem_writes <= mem_writes+1; end
      else mem_reads <= mem_reads+1;
      m_pending <= 1;
    end
  end
  task automatic line_read(input [31:0] a, output [255:0] d, output integer e);
    begin @(posedge clk); while(!req_r) @(posedge clk);
      req_a<=a; req_w<=0; req_d<=0; req_s<=0; req_v<=1;
      @(posedge clk); req_v<=0; rsp_r<=1;
      while(!rsp_v) @(posedge clk); d=rsp_d; e=rsp_e;
      @(posedge clk); rsp_r<=0;
    end
  endtask
  task automatic line_write(input [31:0] a, input [255:0] d, input [31:0] s, output integer e);
    begin @(posedge clk); while(!req_r) @(posedge clk);
      req_a<=a; req_w<=1; req_d<=d; req_s<=s; req_v<=1;
      @(posedge clk); req_v<=0; rsp_r<=1;
      while(!rsp_v) @(posedge clk); e=rsp_e;
      @(posedge clk); rsp_r<=0;
    end
  endtask
  task automatic maintenance(input [1:0] c, input [31:0] a, output integer e);
    begin @(posedge clk); while(!maint_r) @(posedge clk);
      maint_addr<=a; maint_cmd<=c; maint_v<=1;
      @(posedge clk); maint_v<=0; maint_done_r<=1;
      while(!maint_done) @(posedge clk); e=maint_err;
      @(posedge clk); maint_done_r<=0;
    end
  endtask
  reg [255:0] x,y; integer e; reg [255:0] A,B,C; integer oldreads, oldwrites;
  integer cycles;
  always @(posedge clk) begin
    cycles=cycles+1;
    if (cycles>200000) $fatal(1,"timeout state=%0d busy=%b reqr=%b rsp=%b mmv=%b mmp=%b",dut.state_q,busy,req_r,rsp_v,mm_v,m_pending);
  end
  initial begin
    cycles=0;
    for(i=0;i<2048;i=i+1) mem[i]={32'h10000000+i,32'h20000000+i,32'h30000000+i,32'h40000000+i,32'h50000000+i,32'h60000000+i,32'h70000000+i,32'h80000000+i};
    A=mem[0]; B=mem[11'h400]; C=256'h0123456789abcdef_0011223344556677_8899aabbccddeeff_ffeeddccbbaa9988;
    repeat(4) @(posedge clk); rst<=0; while(busy) @(posedge clk); repeat(3) @(posedge clk);
    line_read(32'h84000000,x,e); if(e || x!==A) $fatal(1,"read miss bad %h e=%0d",x,e);
    oldreads=mem_reads; line_read(32'h84000000,x,e); if(e || x!==A || mem_reads!=oldreads) $fatal(1,"read hit bad");
    line_write(32'h84000000, C, 32'h0000000f, e); if(e) $fatal(1,"write hit err");
    line_read(32'h84000000,x,e); if(e || x[31:0]!==C[31:0] || x[255:32]!==A[255:32]) $fatal(1,"merge bad %h",x);
    // Fill the second way, then a third same-set line forces dirty way 0 out.
    line_read(32'h84008000,y,e); if(e) $fatal(1,"conflict read err");
    line_read(32'h84010000,y,e); if(e) $fatal(1,"second conflict read err");
    if(mem_writes==0) $fatal(1,"dirty victim was not written back");
    // Full-line write miss can install directly and does not read memory.
    oldreads=mem_reads; line_write(32'h84018000,C,32'hffffffff,e); if(e || mem_reads!=oldreads) $fatal(1,"full write miss reread");
    // Maintenance handshake, line clean-invalidate (cmd=3 by module contract).
    @(posedge clk); while(!maint_r) @(posedge clk); maint_addr<=32'h84018000; maint_cmd<=3; maint_v<=1;
    @(posedge clk); maint_v<=0; maint_done_r<=1; while(!maint_done) @(posedge clk); if(maint_err) $fatal(1,"maintenance error");
    @(posedge clk); maint_done_r<=0;
    // Exercise both-way full clean and full clean+invalidate.  A full line
    // write creates a dirty entry; clean must write it and retain the hit.
    line_write(32'h84020000,C,32'hffffffff,e); if(e) $fatal(1,"dirty setup failed");
    oldwrites=mem_writes; maintenance(0,0,e); if(e || mem_writes<=oldwrites) $fatal(1,"full clean missed dirty");
    oldreads=mem_reads; line_read(32'h84020000,x,e); if(e || x!==C || mem_reads!=oldreads) $fatal(1,"full clean did not retain line");
    maintenance(1,0,e); if(e) $fatal(1,"full invalidate error");
    oldreads=mem_reads; line_read(32'h84020000,x,e); if(e || x!==C || mem_reads<=oldreads) $fatal(1,"full invalidate did not evict");
    $display("L2 directed PASS reads=%0d writes=%0d",mem_reads,mem_writes);
    $finish;
  end
endmodule
