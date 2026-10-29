`timescale 1ns/1ps
module tb_c10_operand_groups;
  reg clock=0, reset=1;
  always #10 clock=~clock;
  reg cmd_valid=0, in_valid=0, out_ready=0;
  reg [15:0] tag=0, k=1;
  reg [1:0] mode=0;
  reg [6:0] m=64,n=16;
  reg accumulate=0,defer=0;
  reg [511:0] a=0,b=0;
  wire ready0,ready1,legal0,legal1,in_ready0,in_ready1,valid0,valid1,idle0,idle1;
  wire [1023:0] data0,data1;
  wire [31:0] mask0,mask1;
  wire [15:0] tag0,tag1;
  wire [4:0] index0,index1;
  wire [1:0] mode0,mode1;
  wire [10:0] products0,products1;
  wire [63:0] total0,total1,overlap0,overlap1,wait0,wait1;
  integer cycle=0,outputs=0,commands=0,feeds=0,stalls=0,fd;
  reg initialized=0;
  P125AdaptiveComputeRef ref_dut(
    .clock(clock),.reset(reset),.io_cmdValid(cmd_valid),.io_cmdReady(ready0),.io_cmdLegal(legal0),
    .io_cmdTag(tag),.io_cmdMode(mode),.io_cmdM(m),.io_cmdN(n),.io_cmdK(k),
    .io_cmdAccumulate(accumulate),.io_cmdDefer(defer),.io_inValid(in_valid),.io_inReady(in_ready0),
    .io_a(a),.io_b(b),.io_outValid(valid0),.io_outReady(out_ready),.io_outData(data0),
    .io_outMask(mask0),.io_outTag(tag0),.io_outIndex(index0),.io_outMode(mode0),.io_products(products0),
    .io_totalProducts(total0),.io_overlapCycles(overlap0),.io_captureWait(wait0),.io_idle(idle0));
  P125AdaptiveCompute dut(
    .clock(clock),.reset(reset),.io_cmdValid(cmd_valid),.io_cmdReady(ready1),.io_cmdLegal(legal1),
    .io_cmdTag(tag),.io_cmdMode(mode),.io_cmdM(m),.io_cmdN(n),.io_cmdK(k),
    .io_cmdAccumulate(accumulate),.io_cmdDefer(defer),.io_inValid(in_valid),.io_inReady(in_ready1),
    .io_a(a),.io_b(b),.io_outValid(valid1),.io_outReady(out_ready),.io_outData(data1),
    .io_outMask(mask1),.io_outTag(tag1),.io_outIndex(index1),.io_outMode(mode1),.io_products(products1),
    .io_totalProducts(total1),.io_overlapCycles(overlap1),.io_captureWait(wait1),.io_idle(idle1));
  always @(negedge clock) out_ready=(cycle%11>=4);
  always @(posedge clock) begin
    cycle=cycle+1;
    if(!reset && valid0 && out_ready) outputs=outputs+1;
    if(!reset && valid0 && !out_ready) stalls=stalls+1;
    if(!reset && dut.fire) initialized=1;
    #1;
    if(!reset) begin
      if({ready0,legal0,in_ready0,valid0,idle0,total0,overlap0,wait0,products0} !==
         {ready1,legal1,in_ready1,valid1,idle1,total1,overlap1,wait1,products1})
        $fatal(1,"control/cycle mismatch at %0d",cycle);
      if(valid0 && {data0,mask0,tag0,index0,mode0} !== {data1,mask1,tag1,index1,mode1})
        $fatal(1,"compute mismatch at %0d",cycle);
    end
    if(initialized) begin
// GENERATED_OPERAND_ASSERTIONS
    end
    if(cycle>40000) $fatal(1,"operand groups timeout");
  end
  task command(input integer which,input integer count,input integer do_acc,input integer do_defer);
    begin
      @(negedge clock);
      mode=which; m=(which==0?64:(which==1?32:16)); n=(which==0?16:(which==1?32:64));
      k=count; accumulate=do_acc; defer=do_defer; if(!do_acc) tag=tag+1;
      cmd_valid=1;
      @(posedge clock);
      while(!ready0) @(posedge clock);
      commands=commands+1;
      @(negedge clock);cmd_valid=0;
    end
  endtask
  task payload(input integer count);
    integer beat,i;
    begin
      beat=0;
      while(beat<count) begin
        @(negedge clock);
        in_valid=(cycle%5!=0);
        for(i=0;i<64;i=i+1) begin a[i*8+:8]=$random; b[i*8+:8]=$random; end
        @(posedge clock);
        if(in_valid && in_ready0) begin beat=beat+1;feeds=feeds+1;end
      end
      @(negedge clock);in_valid=0;
    end
  endtask
  integer which;
  initial begin
    repeat(4) @(negedge clock);reset=0;
    for(which=0;which<3;which=which+1) begin
      command(which,1,0,0);payload(1);
      command(which,33,0,0);payload(33);
      command(which,17,0,0);payload(17);
      command(which,19,0,0);payload(19);
      command(which,2304,0,0);payload(2304);
    end
    wait(idle0 && !valid0);
    command(0,256,0,0);payload(5);
    @(negedge clock);reset=1;in_valid=0;cmd_valid=0;initialized=0;
    repeat(4) @(negedge clock);reset=0;
    command(2,257,0,0);payload(257);
    wait(idle0 && !valid0);
    repeat(5) @(negedge clock);
    if(commands!=17 || outputs<384 || stalls==0 || feeds<7300)
      $fatal(1,"vacuous exercise commands=%0d outputs=%0d feeds=%0d",commands,outputs,feeds);
    fd=$fopen("qualification.done","w");$fdisplay(fd,"OPERAND_GROUPS_PASS");$fclose(fd);
    $display("OPERAND_GROUPS_PASS cycles=%0d commands=%0d feeds=%0d outputs=%0d stalls=%0d overlap=%0d",cycle,commands,feeds,outputs,stalls,overlap0);
    $finish;
  end
endmodule
