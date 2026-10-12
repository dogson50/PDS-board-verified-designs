`timescale 1ns/1ps
// Behavioral external DDR/DMA service at the declared streaming boundary.
// This is not a DDR PHY, SD-card model or board-timing proof.
module ddr_stream_memory(input wire clk, rst,
 input wire [31:0] r3_addr,r3_words,input wire r3_start,
 output reg r3_valid,output reg[31:0]r3_data,output reg r3_last,input wire r3_ready,
 input wire [31:0] r2_addr,r2_words,input wire r2_start,
 output reg r2_valid,output reg[31:0]r2_data,output reg r2_last,input wire r2_ready,
 input wire [31:0] w_addr,w_words,input wire w_start,w_valid,
 input wire[31:0]w_data,input wire[3:0]w_strb,output wire w_ready,output reg w_done);
 reg[31:0] mem[int unsigned];
 integer ticks=0, writes=0, read3_commands=0, read2_commands=0;
 integer r3_left=0,r2_left=0,w_left=0,d3=0,d2=0,dw=0;
 reg[31:0] a3,a2,aw;
 function automatic[31:0] read_word(input[31:0]addr);
  if(mem.exists(addr))read_word=mem[addr];else read_word=32'ha5a5a5a5;
 endfunction
 task automatic check_addr(input[31:0]addr,input[31:0]words);
  if(!words || !((addr>=32'h04000000 && addr<=32'h07ffffff &&
       words<=((32'h08000000-addr)>>2)) ||
      (addr>=32'h10000000 && addr<=32'h1fffffff && words<=((32'h20000000-addr)>>2))))
    $fatal(1,"DDR address/count escaped private/shared arena addr=%h words=%h",addr,words);
 endtask
 assign w_ready=(w_left!=0)&&(ticks%7!=0);
 integer k;
 reg[31:0] prior;
 always@(posedge clk)begin
  ticks<=ticks+1;w_done<=0;
  if(rst)begin r3_valid<=0;r2_valid<=0;r3_last<=0;r2_last<=0;
   r3_data<=0;r2_data<=0;r3_left<=0;r2_left<=0;w_left<=0;d3<=0;d2<=0;dw<=0;
  end else begin
   if(r3_start)begin
    if(r3_left||r3_valid)$fatal(1,"overlapping R3 command");check_addr(r3_addr,r3_words);
    a3<=r3_addr;r3_left<=r3_words;d3<=5;read3_commands<=read3_commands+1;
   end
   if(r2_start)begin
    if(r2_left||r2_valid)$fatal(1,"overlapping R2 command");check_addr(r2_addr,r2_words);
    a2<=r2_addr;r2_left<=r2_words;d2<=3;read2_commands<=read2_commands+1;
   end
   if(d3)d3<=d3-1;
   if(d2)d2<=d2-1;
   if(r3_left&&!r3_valid&&!d3&&ticks%11!=0)begin
    r3_data<=read_word(a3);r3_last<=r3_left==1;r3_valid<=1;
   end
   if(r2_left&&!r2_valid&&!d2&&ticks%13!=0)begin
    r2_data<=read_word(a2);r2_last<=r2_left==1;r2_valid<=1;
   end
   if(r3_valid&&r3_ready)begin r3_valid<=0;r3_left<=r3_left-1;a3<=a3+4;d3<=2;end
   if(r2_valid&&r2_ready)begin r2_valid<=0;r2_left<=r2_left-1;a2<=a2+4;d2<=1;end
   if(w_start)begin
    if(w_left||dw)$fatal(1,"overlapping W1 command");check_addr(w_addr,w_words);
    aw<=w_addr;w_left<=w_words;writes<=writes+1;
   end
   if(w_valid&&w_ready)begin
    prior=read_word(aw);
    for(k=0;k<4;k=k+1)if(w_strb[k])prior[k*8+:8]=w_data[k*8+:8];
    if(|w_strb)mem[aw]=prior;
    aw<=aw+4;w_left<=w_left-1;if(w_left==1)dw<=17;
   end
   if(dw)begin dw<=dw-1;if(dw==1)w_done<=1;end
  end
 end
endmodule
