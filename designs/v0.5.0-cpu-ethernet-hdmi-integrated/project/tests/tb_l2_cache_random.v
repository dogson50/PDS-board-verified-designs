`timescale 1ns/1ps
module tb_l2_cache_random;
  parameter OPERATIONS=12000;
  parameter DROP_FIRST_WRITEBACK=0; // Negative control for the independent oracle.
  reg clk=0,rst=1; always #5 clk=~clk;
  reg req_v=0,req_w=0; reg [31:0] req_a; reg [255:0] req_d; reg [31:0] req_s; wire req_r;
  wire rsp_v; reg rsp_r=0; wire [255:0] rsp_d; wire rsp_e;
  wire mm_v,mm_w; wire [31:0] mm_a; wire [255:0] mm_d; wire mm_rsp_r; wire mm_req_r=1'b1;
  reg mr_v=0,mr_e=0; reg [255:0] mr_d; reg pending=0; reg [31:0] paddr; reg pwrite; reg [255:0] pdata;
  reg maint_v=0; reg [1:0] maint_cmd; reg [31:0] maint_addr; wire maint_r,maint_done,maint_err; reg maint_done_r=0;
  wire busy,hit,miss,wb;
  reg [255:0] mem [0:65535];
  // Independent oracle backing memory: the reference must not repair the
  // DUT's RAM before a real dirty writeback has happened.
  reg [255:0] ref_mem [0:65535]; integer i;
  integer read_requests=0,writebacks=0,maintenance_sweeps=0;
  l2_cache_core dut(.*,.clk_i(clk),.rst_i(rst),.req_valid_i(req_v),.req_ready_o(req_r),.req_write_i(req_w),.req_addr_i(req_a),.req_wdata_i(req_d),.req_wstrb_i(req_s),.rsp_valid_o(rsp_v),.rsp_ready_i(rsp_r),.rsp_rdata_o(rsp_d),.rsp_error_o(rsp_e),.mem_req_valid_o(mm_v),.mem_req_ready_i(mm_req_r),.mem_req_write_o(mm_w),.mem_req_addr_o(mm_a),.mem_req_wdata_o(mm_d),.mem_rsp_valid_i(mr_v),.mem_rsp_ready_o(mm_rsp_r),.mem_rsp_rdata_i(mr_d),.mem_rsp_error_i(mr_e),.maint_valid_i(maint_v),.maint_ready_o(maint_r),.maint_cmd_i(maint_cmd),.maint_addr_i(maint_addr),.maint_done_o(maint_done),.maint_done_ready_i(maint_done_r),.maint_error_o(maint_err),.busy_o(busy),.hit_event_o(hit),.miss_event_o(miss),.writeback_event_o(wb));
  always @(posedge clk) begin
    mr_v<=0; mr_e<=0;
    if(pending) begin mr_v<=1; mr_d<=mem[paddr[20:5]]; pending<=0; end
    if(mm_v && mm_req_r) begin
      paddr<=mm_a; pwrite<=mm_w; pdata<=mm_d;
      if(mm_w)begin
        if(!DROP_FIRST_WRITEBACK || writebacks!=0)mem[mm_a[20:5]]<=mm_d;
        writebacks<=writebacks+1;
      end
      else read_requests<=read_requests+1;
      pending<=1;
    end
  end
  reg rv[0:2047],rdt[0:2047],rlru[0:1023]; reg [16:0] rtag[0:2047]; reg [255:0] rdata[0:2047];
  reg [255:0] exp; integer expe; integer s,t,w,idx; reg [255:0] wd; reg [31:0] st;
  function integer ix(input [31:0] a); ix=a[14:5]; endfunction
  function integer mi(input [31:0] a); mi=a[20:5]; endfunction
  task automatic merge_ref(input [255:0] oldl,input [255:0] newl,input [31:0] str,output [255:0] outl);
    integer k; begin outl=oldl; for(k=0;k<32;k=k+1) if(str[k]) outl[k*8 +:8]=newl[k*8 +:8]; end
  endtask
  task automatic model_and_send(input bit wr,input [31:0] a,input [255:0] d,input [31:0] str);
    integer ss,ww,vi; reg [255:0] base,merged; reg [16:0] tg; begin
      ss=a[14:5]; tg=a[31:15];
      if(rv[ss*2] && rtag[ss*2]==tg) ww=0; else if(rv[ss*2+1] && rtag[ss*2+1]==tg) ww=1; else ww=-1;
      if(ww>=0) begin
        idx=ss*2+ww; base=rdata[idx]; merge_ref(base,d,str,merged); exp=wr?merged:base; if(wr) begin rdata[idx]=merged; rdt[idx]=1; end rlru[ss]=~ww;
      end else begin
        vi = !rv[ss*2] ? 0 : (!rv[ss*2+1] ? 1 : rlru[ss]); idx=ss*2+vi;
        if(rv[idx] && rdt[idx]) ref_mem[{rtag[idx][5:0],ss[9:0]}] = rdata[idx];
        if(wr && (&str)) begin merged=d; exp=d; end else begin base=ref_mem[mi(a)]; merge_ref(base,d,str,merged); exp=wr?merged:base; end
        rdata[idx]=merged; rtag[idx]=tg; rv[idx]=1; rdt[idx]=wr; rlru[ss]=~vi;
      end
      expe=0; @(posedge clk); while(!req_r) @(posedge clk); req_a<=a; req_w<=wr; req_d<=d; req_s<=str; req_v<=1; @(posedge clk); req_v<=0; rsp_r<=1; while(!rsp_v) @(posedge clk); if(rsp_e || rsp_d!==exp) $fatal(1,"random mismatch a=%h wr=%b got=%h exp=%h e=%b",a,wr,rsp_d,exp,rsp_e); @(posedge clk); rsp_r<=0;
    end
  endtask
  task automatic clean_and_check(input bit invalidate);
    integer e,j;begin
      for(e=0;e<2048;e=e+1)begin
        if(rv[e]&&rdt[e])ref_mem[(rtag[e][5:0]<<10)|(e>>1)]=rdata[e];
        rdt[e]=0;if(invalidate)rv[e]=0;
      end
      @(negedge clk);while(!maint_r)@(negedge clk);
      maint_addr=0;maint_cmd=invalidate?1:0;maint_v=1;maint_done_r=1;
      @(negedge clk);maint_v=0;
      while(!maint_done)@(negedge clk);
      if(maint_err)$fatal(1,"full maintenance returned error");
      @(negedge clk);maint_done_r=0;
      for(j=0;j<65536;j=j+1)
        if(mem[j]!==ref_mem[j])$fatal(1,"independent writeback mismatch line=%0d actual=%h expected=%h",j,mem[j],ref_mem[j]);
      maintenance_sweeps=maintenance_sweeps+1;
    end
  endtask
  integer n,k; reg [31:0] ra,rsx; reg [255:0] rwd;
  initial begin
    for(i=0;i<65536;i=i+1) mem[i]={32'h10000000+i,32'h20000000+i,32'h30000000+i,32'h40000000+i,32'h50000000+i,32'h60000000+i,32'h70000000+i,32'h80000000+i};
    for(i=0;i<65536;i=i+1) ref_mem[i]=mem[i];
    for(i=0;i<2048;i=i+1) begin rv[i]=0; rdt[i]=0; rtag[i]=0; rdata[i]=0; end for(i=0;i<1024;i=i+1) rlru[i]=0;
    repeat(4) @(posedge clk); rst<=0; while(busy) @(posedge clk); repeat(2) @(posedge clk);
    for(n=0;n<OPERATIONS;n=n+1) begin
      s=$urandom_range(0,1023); t=$urandom_range(0,7); ra=32'h84000000 | (t<<15) | (s<<5);
      if($urandom_range(0,99)<58) begin rsx=0; rwd=0; model_and_send(0,ra,rwd,rsx); end
      else begin rsx=0; rsx[$urandom_range(0,31)]=1'b1; if($urandom_range(0,9)==0) rsx=32'hffffffff; for(k=0;k<8;k=k+1) rwd[k*32 +:32]=$urandom; model_and_send(1,ra,rwd,rsx); end
      if(n%2000==1999)clean_and_check((n/2000)%2);
    end
    clean_and_check(1);
    if(writebacks<1000 || maintenance_sweeps<7)$fatal(1,"insufficient stress coverage");
    $display("L2 random PASS operations=%0d sets=1024 independent_backing_memory=1 writebacks=%0d reads=%0d full_sweeps=%0d",n,writebacks,read_requests,maintenance_sweeps); $finish;
  end
endmodule
