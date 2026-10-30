`timescale 1ns/1ps
module tb_c10_k_replay;
  GTP_GRS GRS_INST(.GRS_N(1'b1));
  reg clock=0, reset=1, stall_all=0;
  always #10 clock=~clock;
  reg [1:0] cv=0, iv=0, oready=0;
  reg [15:0] tag[2], kval[2];
  reg [1:0] mode[2];
  reg [6:0] m[2], n[2];
  reg [511:0] a[2], b[2];
  wire [1:0] cr, legal, ir, ov, idle;
  wire [1023:0] data[2];
  wire [31:0] mask[2];
  wire [15:0] otag[2];
  wire [4:0] index[2];
  wire [1:0] omode[2];
  wire [63:0] total[2];
  P125AdaptiveComputeRef ref_dut(
    .clock(clock),.reset(reset),.io_cmdValid(cv[0]),.io_cmdReady(cr[0]),.io_cmdLegal(legal[0]),
    .io_cmdTag(tag[0]),.io_cmdMode(mode[0]),.io_cmdM(m[0]),.io_cmdN(n[0]),.io_cmdK(kval[0]),
    .io_cmdAccumulate(1'b0),.io_cmdDefer(1'b0),.io_inValid(iv[0]),.io_inReady(ir[0]),
    .io_a(a[0]),.io_b(b[0]),.io_outValid(ov[0]),.io_outReady(oready[0]),.io_outData(data[0]),
    .io_outMask(mask[0]),.io_outTag(otag[0]),.io_outIndex(index[0]),.io_outMode(omode[0]),
    .io_totalProducts(total[0]),.io_idle(idle[0]),.io_products(),.io_overlapCycles(),.io_captureWait());
  c10_k_replay_compute dut(
    .clock(clock),.reset(reset),.io_cmdValid(cv[1]),.io_cmdReady(cr[1]),.io_cmdLegal(legal[1]),
    .io_cmdTag(tag[1]),.io_cmdMode(mode[1]),.io_cmdM(m[1]),.io_cmdN(n[1]),.io_cmdK(kval[1]),
    .io_cmdAccumulate(1'b0),.io_cmdDefer(1'b0),.io_inValid(iv[1]),.io_inReady(ir[1]),
    .io_a(a[1]),.io_b(b[1]),.io_outValid(ov[1]),.io_outReady(oready[1]),.io_outData(data[1]),
    .io_outMask(mask[1]),.io_outTag(otag[1]),.io_outIndex(index[1]),.io_outMode(omode[1]),
    .io_totalProducts(total[1]),.io_idle(idle[1]),.io_products(),.io_overlapCycles(),.io_captureWait());
  reg [1078:0] results[2][32][32];
  reg [31:0] seen[2][32];
  reg [1078:0] held[2];
  reg [1:0] was_stalled=0,input_stalled=0;
  reg[1023:0]input_held[2];
  integer outputs[2], commands[2], feeds[2], finished[2], stalls[2];
  integer cycle=0, comparisons=0, d, j, fd;
  reg [1078:0] payload;
  always @(negedge clock) begin
    oready[0]=!stall_all && cycle%11>=4;
    oready[1]=!stall_all && cycle%13>=5;
  end
  always @(posedge clock) begin
    cycle=cycle+1;
    if(cycle>60000) $fatal(1,"serial retirement timeout commands=%0d/%0d feeds=%0d/%0d outputs=%0d/%0d",commands[0],commands[1],feeds[0],feeds[1],outputs[0],outputs[1]);
    for(d=0;d<2;d=d+1) begin
      if(reset)begin was_stalled[d]=0;input_stalled[d]=0;end
      else begin
        if(input_stalled[d]&&(!iv[d]||{a[d],b[d]}!==input_held[d]))
          $fatal(1,"source changed a stalled input dut=%0d",d);
        input_stalled[d]=iv[d]&&!ir[d];input_held[d]={a[d],b[d]};
        payload={data[d],mask[d],otag[d],index[d],omode[d]};
        if(was_stalled[d] && (!ov[d] || payload!==held[d]))
          $fatal(1,"unstable output during stall dut=%0d cycle=%0d",d,cycle);
        was_stalled[d]=ov[d] && !oready[d]; held[d]=payload;
        if(ov[d] && !oready[d]) stalls[d]=stalls[d]+1;
        if(cv[d] && cr[d]) commands[d]=commands[d]+1;
        if(iv[d] && ir[d]) feeds[d]=feeds[d]+1;
        if(ov[d] && oready[d]) begin
          if(otag[d]>=32 || seen[d][otag[d]][index[d]])
            $fatal(1,"duplicate or bad result tag=%0d index=%0d",otag[d],index[d]);
          results[d][otag[d]][index[d]]=payload;
          seen[d][otag[d]][index[d]]=1;
          if(seen[1-d][otag[d]][index[d]]) begin
            if(payload!==results[1-d][otag[d]][index[d]])
              $fatal(1,"baseline/candidate data mismatch tag=%0d index=%0d",otag[d],index[d]);
            comparisons=comparisons+1;
          end
          outputs[d]=outputs[d]+1;
        end
      end
    end
    if(!reset && dut.state==4 && (dut.fire || cr[1]))
      $fatal(1,"accumulator ownership violation");
  end
  task automatic job(input integer id,input integer number,input integer which,input integer count,
           input integer rows,input integer cols,input integer send_count);
    integer beat,lane,logical_beat,target; bit pending;
    begin
      @(negedge clock);
      tag[id]=number; mode[id]=which; kval[id]=count; m[id]=rows; n[id]=cols; cv[id]=1;
      @(posedge clock); while(!cr[id]) @(posedge clock);
      @(negedge clock); cv[id]=0;
      beat=0; pending=0; target=(id==1 && send_count==count)?2*send_count:send_count;
      while(beat<target) begin
        @(negedge clock);
        if(!pending)pending=cycle%5!=0;
        iv[id]=pending; logical_beat=beat%count;
        for(lane=0;lane<64;lane=lane+1) begin
          // Deliberately force both signed24 overflow directions at K2304.
          a[id][lane*8+:8]=count==2304 ? 8'h80 : ((logical_beat*19+lane*37+number*11)^8'h9d);
          b[id][lane*8+:8]=count==2304 ? (lane%2 ? 8'h7f : 8'h80) : ((logical_beat*7+lane*23+number*41)^8'hd3);
        end
        @(posedge clock);
        if(iv[id] && ir[id])begin beat=beat+1;pending=0;end
      end
      @(negedge clock); iv[id]=0;
    end
  endtask
  task automatic suite(input integer id);
    integer which,number;
    begin
      number=0;
      for(which=0;which<3;which=which+1) begin
        job(id,number,which,1,which==0?64:which==1?32:16,which==0?16:which==1?32:64,1); number=number+1;
        job(id,number,which,2,7,9,2); number=number+1;
        job(id,number,which,33,which==0?64:which==1?32:16,which==0?16:which==1?32:64,33); number=number+1;
        job(id,number,which,2304,which==0?64:which==1?32:16,which==0?16:which==1?32:64,2304); number=number+1;
      end
      wait(seen[id][11]==32'hffffffff); finished[id]=cycle;
    end
  endtask
  initial begin
    for(d=0;d<2;d=d+1) begin
      tag[d]=0;kval[d]=1;mode[d]=0;m[d]=64;n[d]=16;a[d]=0;b[d]=0;
      outputs[d]=0;commands[d]=0;feeds[d]=0;stalls[d]=0;
      for(j=0;j<32;j=j+1) seen[d][j]=0;
    end
    repeat(4) @(negedge clock); reset=0;
    fork suite(0); suite(1); join
    if(comparisons!=384 || total[0]!==total[1]) $fatal(1,"incomplete suite");
    fork job(0,20,0,256,64,16,5); job(1,20,0,256,64,16,5); join
    @(negedge clock); reset=1; cv=0;iv=0;
    repeat(4) @(negedge clock); reset=0; stall_all=1;
    fork job(0,21,2,1,16,64,1); job(1,21,2,1,16,64,1); join
    wait(ov==2'b11); repeat(10) @(negedge clock);
    reset=1;repeat(4) @(negedge clock);reset=0;stall_all=0;
    fork job(0,22,1,257,32,32,257); job(1,22,1,257,32,32,257); join
    wait(seen[0][22]==32'hffffffff && seen[1][22]==32'hffffffff);
    repeat(5) @(negedge clock);
    if(ov || comparisons!=416 || outputs[0]!=416 || outputs[1]!=416 ||
       stalls[0]==0 || stalls[1]==0 || commands[0]!=15 || commands[1]!=15 || feeds[1]!=2*feeds[0]-5)
      $fatal(1,"vacuous or incomplete reset verification");
    fd=$fopen("qualification.done","w");$fdisplay(fd,"C10_K_REPLAY_DIRECTED_PASS");$fclose(fd);
    $display("C10_K_REPLAY_DIRECTED_PASS comparisons=%0d commands=%0d/%0d outputs=%0d/%0d feeds=%0d/%0d stalls=%0d/%0d suite_cycles=%0d/%0d",comparisons,commands[0],commands[1],outputs[0],outputs[1],feeds[0],feeds[1],stalls[0],stalls[1],finished[0],finished[1]);
    $finish;
  end
endmodule
