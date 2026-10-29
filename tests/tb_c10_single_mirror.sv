`timescale 1ns/1ps
module tb_c10_single_mirror;
  logic clk=0,rst_n=0;
  always #5 clk=~clk;
  logic [1:0] phase=0;
  wire [4:0] s_we,s_re;
  wire [4:0][12:0] s_wa,s_ra;
  wire [4:0][255:0] s_wd,s_rd;
  wire [511:0] generic_pair_rd;
  wire protocol_error;
  p125_mirror_storage_pool storage(.*);
  wire [1:0] pv,pr,mv,ml,mf,pe,pdone;
  wire [1:0][255:0] md;
  wire [1:0][31:0] ma;
  logic [1:0] mr=0;
  integer sent[0:2],received[0:2];
  integer cycles=0,stalls=0;
  function automatic [127:0] value(input integer pixel,input integer group_id);
    for(integer b=0;b<16;b++)value[b*8+:8]=8'(pixel*13+group_id*17+b);
  endfunction
  for(genvar f=0;f<2;f++)begin:prefix
    localparam W=f==0?320:160,G=f==0?1:2,TOTAL=8*W*G;
    wire [127:0] data=value(sent[f]/G,sent[f]%G);
    assign pv[f]=phase==0&&sent[f]<TOTAL&&(cycles%11!=f+1);
    p125_feature_mirror_packets_external #(.H(8),.W(W),.G(G),.EPOCH(19),
      .ACT_BASE(32'h11000000+f*32'h100000),.QUANT_BASE(32'h17000000+f*32'h100000)) dut(
      .clk,.rst_n,.s_valid(pv[f]),.s_ready(pr[f]),.s_quant(data),.s_activated(data),
      .s_tag({8'd19,32'(sent[f]/G),16'(sent[f]%G),8'd0}),.s_last(sent[f]==TOTAL-1),
      .m_valid(mv[f]),.m_ready(mr[f]),.m_data(md[f]),.m_addr(ma[f]),.m_flush(mf[f]),.m_last(ml[f]),
      .protocol_error(pe[f]),.done(pdone[f]),.mirror_mem_we(s_we[f]),.mirror_mem_re(s_re[f]),
      .mirror_mem_wa(s_wa[f]),.mirror_mem_ra(s_ra[f]),.mirror_mem_wd(s_wd[f]),.mirror_mem_rd(s_rd[f]));
  end
  assign s_we[3:2]=0;assign s_re[3:2]=0;assign s_wa[3:2]=0;assign s_ra[3:2]=0;assign s_wd[3:2]=0;
  logic start=0;
  wire ready,busy,done,gs_ready,gm_valid,gm_flush,gm_last,ge;
  wire [255:0] gm_data;
  wire [31:0] gm_addr;
  logic gm_ready=0;
  wire gs_valid=phase==1&&busy&&sent[2]<5120&&(cycles%13!=2);
  wire [127:0] gd=value(sent[2]/4,sent[2]%4);
  p125_runtime_mirror_external generic_dut(
    .clk,.rst_n,.start,.ready,.busy,.done,.cfg_h(16'd8),.cfg_w(16'd160),.cfg_groups(16'd4),
    .cfg_epoch(8'd23),.cfg_act_base(32'h12000000),.cfg_quant_base(32'h18000000),.cfg_quant(1'b1),
    .s_valid(gs_valid),.s_ready(gs_ready),.s_quant(gd),.s_activated(gd),
    .s_tag({8'd23,32'(sent[2]/4),16'(sent[2]%4),8'd0}),.s_last(sent[2]==5119),
    .m_valid(gm_valid),.m_ready(gm_ready),.m_data(gm_data),.m_addr(gm_addr),.m_flush(gm_flush),.m_last(gm_last),
    .protocol_error(ge),.mirror_mem_we(s_we[4]),.mirror_mem_re(s_re[4]),.mirror_mem_wa(s_wa[4]),
    .mirror_mem_ra(s_ra[4]),.mirror_mem_wd(s_wd[4]),.mirror_mem_rd(s_rd[4]),.mirror_pair_rd(generic_pair_rd));
  task automatic check_packet(input integer f,input integer width,input integer groups,
                              input [255:0] data,input [31:0] address,input bit flush,input bit last);
    integer words,stripe,within_phase,local_word,group_id,local_i,raster0,raster1;
    reg [31:0] expected_address,base;
    begin
      words=4*width*groups;stripe=received[f]/words;
      within_phase=received[f]%words;local_word=(within_phase%(words/2))*2;
      group_id=local_word/(width*4);local_i=local_word%(width*4);
      raster0=((local_i%16)/4)*width+(local_i/16)*4+local_i%4;
      raster1=(((local_i+1)%16)/4)*width+((local_i+1)/16)*4+(local_i+1)%4;
      base=f==2?(within_phase>=words/2?32'h18000000:32'h12000000):
        (within_phase>=words/2?32'h17000000:32'h11000000)+f*32'h100000;
      expected_address=base+(group_id*8*width+stripe*width*4+local_i)*16;
      if(data!=={value(stripe*width*4+raster1,group_id),value(stripe*width*4+raster0,group_id)}||address!==expected_address)
        $fatal(1,"mirror data/address f=%0d packet=%0d addr=%h expected=%h",f,received[f],address,expected_address);
      if(flush!==(within_phase%(words/2)==words/2-1)||last!==(received[f]==8*width*groups-1))
        $fatal(1,"mirror flush/last f=%0d packet=%0d",f,received[f]);
      received[f]=received[f]+1;
    end
  endtask
  always @(negedge clk)begin
    mr[0]=cycles%7!=1&&cycles%7!=2;mr[1]=cycles%9!=4;gm_ready=cycles%5!=1;
  end
  always @(posedge clk)if(rst_n)begin
    cycles<=cycles+1;
    if(protocol_error||(|pe)||ge)$fatal(1,"mirror protocol error phase=%0d pool=%b prefix=%b generic=%b",phase,protocol_error,pe,ge);
    if(phase==0)for(integer f=0;f<2;f++)begin
      if(pv[f]&&pr[f])sent[f]<=sent[f]+1;
      if(mv[f]&&!mr[f])stalls<=stalls+1;
      if(mv[f]&&mr[f])check_packet(f,f==0?320:160,f==0?1:2,md[f],ma[f],mf[f],ml[f]);
    end
    if(phase==1)begin
      if(gs_valid&&gs_ready)sent[2]<=sent[2]+1;
      if(gm_valid&&!gm_ready)stalls<=stalls+1;
      if(gm_valid&&gm_ready)check_packet(2,160,4,gm_data,gm_addr,gm_flush,gm_last);
    end
  end
  initial begin
    for(integer f=0;f<3;f++)begin sent[f]=0;received[f]=0;end
    repeat(6)@(negedge clk);rst_n=1;
    wait(&pdone);@(negedge clk);
    if(received[0]!=2560||received[1]!=2560)$fatal(1,"prefix counts");
    // Both output streams are drained before phase ownership changes.
    phase=1;start=1;@(negedge clk);start=0;
    wait(done);@(negedge clk);
    if(received[2]!=5120||stalls==0)$fatal(1,"generic count/coverage");
    $display("C10_SINGLE_MIRROR_PORT_PASS prefix=%0d,%0d generic=%0d stalls=%0d cycles=%0d",received[0],received[1],received[2],stalls,cycles);
    $finish;
  end
  initial begin #2000000;$fatal(1,"mirror timeout sent=%0d,%0d,%0d received=%0d,%0d,%0d",sent[0],sent[1],sent[2],received[0],received[1],received[2]);end
endmodule
