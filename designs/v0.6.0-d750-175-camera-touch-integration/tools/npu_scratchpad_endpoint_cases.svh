// Appended to the frozen endpoint/DDR-model fixture by run_scratchpad_ab.py.
parameter integer BANKS=4,DEPTH=128;
defparam ep.u_npu.u_engine.NPU_BANKS=BANKS;
defparam ep.u_npu.u_engine.NPU_DEPTH=DEPTH;
integer npu_cycles=0;
always@(posedge npu_clk)if(rst_n)npu_cycles=npu_cycles+1;
function automatic integer input_a(input integer kk,rr);
 input_a=(kk*7+rr*3+1)%17-8;
endfunction
function automatic integer input_b(input integer kk,cc);
 input_b=(kk*5+cc*11+2)%19-9;
endfunction
function automatic[127:0]load_desc(input integer bank,bytes_count,address);
 reg[127:0]d;
 begin d=0;d[127:124]=2;d[123:116]=8'h35;d[109:107]=bank;
  d[63:32]=address;d[31:16]=bytes_count;load_desc=d;end
endfunction
function automatic[127:0]gemm_desc(input integer kk);
 reg[127:0]d;
 begin d=0;d[127:124]=1;d[123:116]=8'h35;
  d[115:113]=BANKS-3;d[112:110]=BANKS-2;d[109:107]=BANKS-1;
  d[82:78]=16;d[77:73]=16;d[72:64]=kk;gemm_desc=d;end
endfunction
function automatic[127:0]store_desc;
 reg[127:0]d;
 begin d=0;d[127:124]=4;d[123:116]=8'h35;d[115:113]=BANKS-1;
  d[63:32]='h10000;d[31:16]=1024;store_desc=d;end
endfunction
task automatic raw_command(input[127:0]d,input integer expected_status);
 reg[31:0]s;
 integer tries;
 begin
  for(integer word_index=0;word_index<4;word_index=word_index+1)
   mmio_write('h100+word_index*4,d[word_index*32+:32]);
  mmio_write('h110,1);s=0;tries=0;
  while(!s[31]&&tries<5000)begin mmio_read('h120,s);tries=tries+1;end
  if(!s[31])begin
   $display("ENDPOINT_AB_TIMEOUT desc=%h queue=%b launchable=%b ready=%b busy=%b accumulate=%b rdmask=%h wrmask=%h",
    d,ep.u_npu.u_engine.u_npu.u_system.u_core.gemmq_out_valid_w,
    ep.u_npu.u_engine.u_npu.u_system.u_core.gemmq_head_launchable_w,
    ep.u_npu.u_engine.u_npu.u_system.u_core.gemm_cmd_ready_w,
    ep.u_npu.u_engine.u_npu.u_system.u_core.compute_busy_o,
    ep.u_npu.u_engine.u_npu.u_system.u_core.gemm_head_accumulate_w,
    ep.u_npu.u_engine.u_npu.u_system.u_core.gemmq_head_rd_mask_w,
    ep.u_npu.u_engine.u_npu.u_system.u_core.gemmq_head_wr_mask_w);
  end
  if(!s[31]||s[1:0]!==expected_status[1:0]||s[9:2]!==8'h35)
   $fatal(1,"raw completion op=%h got=%h expected=%0d",d[127:124],s,expected_status);
 end
endtask
task automatic matrix_case(input integer kk);
 integer begin_cycle,expected,got;
 reg[31:0]read_before,write_before,read_after,write_after;
 begin
  for(integer t=0;t<kk;t=t+1)for(integer lane=0;lane<16;lane=lane+1)begin
   ddr.mem['h1000+t*16+lane]=input_a(t,lane);
   ddr.mem['h4000+t*16+lane]=input_b(t,lane);
  end
  if(kk>DEPTH)begin
   // Core dispatch uses status 1 for malformed/bounds descriptors; status 3
   // denotes dependency errors (the MMIO submission wrapper also uses 3).
   raw_command(load_desc(BANKS-3,kk*16,'h1000),1);
   $display("ENDPOINT_AB_CAPACITY banks=%0d depth=%0d k=%0d status=REJECTED_BOUNDS",BANKS,DEPTH,kk);
  end else begin
   mmio_read('h038,read_before);mmio_read('h03c,write_before);begin_cycle=npu_cycles;
   raw_command(load_desc(BANKS-3,kk*16,'h1000),0);
   raw_command(load_desc(BANKS-2,kk*16,'h4000),0);
   raw_command(gemm_desc(kk),0);
   raw_command(store_desc(),0);
   mmio_read('h038,read_after);mmio_read('h03c,write_after);
   for(integer rr=0;rr<16;rr=rr+1)for(integer cc=0;cc<16;cc=cc+1)begin
    expected=0;
    for(integer t=0;t<kk;t=t+1)expected=expected+input_a(t,rr)*input_b(t,cc);
    got=$signed({ddr.mem['h10000+(rr*16+cc)*4+3],ddr.mem['h10000+(rr*16+cc)*4+2],
                 ddr.mem['h10000+(rr*16+cc)*4+1],ddr.mem['h10000+(rr*16+cc)*4]});
    if(got!==expected)$fatal(1,"endpoint matrix golden r=%0d c=%0d got=%0d expected=%0d",rr,cc,got,expected);
   end
   if(read_after-read_before!=kk*32||write_after-write_before!=1024)$fatal(1,"DMA byte accounting");
   $display("ENDPOINT_AB_GEMM banks=%0d depth=%0d k=%0d npu_cycles=%0d dma_read_bytes=%0d dma_write_bytes=%0d status=GOLDEN_PASS",
    BANKS,DEPTH,kk,npu_cycles-begin_cycle,read_after-read_before,write_after-write_before);
  end
 end
endtask
// Equal mathematical workload: partial sums stay in the real destination
// scratchpad bank; the next GEMM reads them through the accumulation port.
task automatic tiled_matrix_case(input integer total_k,tile_limit);
 integer begin_cycle,offset,tile_k,tiles,expected,got;
 reg[127:0]d;
 reg[31:0]read_before,write_before,read_after,write_after;
 begin
  if(tile_limit>DEPTH)$fatal(1,"tile exceeds configured scratchpad");
  for(integer t=0;t<total_k;t=t+1)for(integer lane=0;lane<16;lane=lane+1)begin
   ddr.mem['h1000+t*16+lane]=input_a(t,lane);
   ddr.mem['h4000+t*16+lane]=input_b(t,lane);
  end
  mmio_read('h038,read_before);mmio_read('h03c,write_before);
  begin_cycle=npu_cycles;offset=0;tiles=0;
  while(offset<total_k)begin
   tile_k=(total_k-offset>tile_limit)?tile_limit:total_k-offset;
   $display("ENDPOINT_AB_TILE offset=%0d k=%0d accumulate=%0d",offset,tile_k,offset!=0);
   raw_command(load_desc(BANKS-3,tile_k*16,'h1000+offset*16),0);
   raw_command(load_desc(BANKS-2,tile_k*16,'h4000+offset*16),0);
   d=gemm_desc(tile_k);d[61]=(offset!=0);raw_command(d,0);
   offset=offset+tile_k;tiles=tiles+1;
  end
  raw_command(store_desc(),0);
  mmio_read('h038,read_after);mmio_read('h03c,write_after);
  for(integer rr=0;rr<16;rr=rr+1)for(integer cc=0;cc<16;cc=cc+1)begin
   expected=0;
   for(integer t=0;t<total_k;t=t+1)expected=expected+input_a(t,rr)*input_b(t,cc);
   got=$signed({ddr.mem['h10000+(rr*16+cc)*4+3],ddr.mem['h10000+(rr*16+cc)*4+2],
                ddr.mem['h10000+(rr*16+cc)*4+1],ddr.mem['h10000+(rr*16+cc)*4]});
   if(got!==expected)$fatal(1,"tiled matrix golden r=%0d c=%0d got=%0d expected=%0d",rr,cc,got,expected);
  end
  if(read_after-read_before!=total_k*32||write_after-write_before!=1024)
   $fatal(1,"tiled DMA byte accounting");
  $display("ENDPOINT_AB_EQUAL_K banks=%0d depth=%0d k=%0d tile_limit=%0d tiles=%0d npu_cycles=%0d dma_read_bytes=%0d dma_write_bytes=%0d status=GOLDEN_PASS",
   BANKS,DEPTH,total_k,tile_limit,tiles,npu_cycles-begin_cycle,
   read_after-read_before,write_after-write_before);
 end
endtask
task automatic layer_case;
 reg[31:0]s,issued,completed,read_bytes,write_bytes;
 integer tries,begin_cycle,expected;
 begin
  for(integer i=0;i<256;i=i+1)begin
   ddr.mem['h1000+i]=0;ddr.mem['h4000+i]=0;ddr.mem['h8000+i]=0;ddr.mem['h10000+i]=8'h5a;
  end
  for(integer i=0;i<16;i=i+1)ddr.mem['h1000+i]=i-8;
  ddr.mem['h4000]=2;ddr.mem['h8000]=3;
  mmio_write('h010,'h1000);mmio_write('h014,'h4000);mmio_write('h018,'h8000);mmio_write('h01c,'h10000);
  mmio_write('h020,32'h00040004);mmio_write('h024,32'h00010001);
  mmio_write('h028,'h11);mmio_write('h02c,'h45);mmio_write('h040,1);mmio_write('h044,'h7f80);
  begin_cycle=npu_cycles;mmio_write('h008,2);s=0;tries=0;
  while(!s[1]&&tries<5000)begin mmio_read('h004,s);tries=tries+1;end
  if(!s[1])$fatal(1,"layer timeout %h",s);
  mmio_read('h070,issued);mmio_read('h074,completed);
  mmio_read('h038,read_bytes);mmio_read('h03c,write_bytes);
  if(BANKS<8)begin
   if(s[3:2]!==1)$fatal(1,"four-bank layer must reject fixed bank6/7 descriptors %h",s);
   $display("ENDPOINT_AB_LAYER banks=%0d depth=%0d status=UNSUPPORTED_FIXED_BANK6_7 issued=%0d completed=%0d",BANKS,DEPTH,issued,completed);
  end else begin
   if(s[3:2]!==0)$fatal(1,"layer error %h",s);
   for(integer i=0;i<256;i=i+1)begin
    expected=(i%16==0)?2*(i/16-8)+3:0;
    if(ddr.mem['h10000+i]!==expected[7:0])$fatal(1,"layer golden byte=%0d got=%h expected=%h",i,ddr.mem['h10000+i],expected[7:0]);
   end
   $display("ENDPOINT_AB_LAYER banks=%0d depth=%0d status=GOLDEN_PASS npu_cycles=%0d issued=%0d completed=%0d cumulative_read_bytes=%0d cumulative_write_bytes=%0d",
    BANKS,DEPTH,npu_cycles-begin_cycle,issued,completed,read_bytes,write_bytes);
  end
  mmio_write('h008,1);
 end
endtask
task automatic bounds_case;
 reg[127:0]d;
 reg[31:0]read_before,write_before,read_after,write_after;
 begin
  mmio_read('h038,read_before);mmio_read('h03c,write_before);
  if(BANKS<8)raw_command(load_desc(BANKS,16,'h1000),1);
  if(DEPTH<256)begin
   d=load_desc(0,16,'h1000);d[90:83]=DEPTH;raw_command(d,1);
  end
  d=load_desc(0,32,'h1000);d[90:83]=DEPTH-1;raw_command(d,1);
  mmio_read('h038,read_after);mmio_read('h03c,write_after);
  if(read_after!==read_before||write_after!==write_before)$fatal(1,"invalid descriptor caused DDR traffic");
  $display("ENDPOINT_AB_BOUNDS banks=%0d depth=%0d status=REJECTED_NO_DMA",BANKS,DEPTH);
 end
endtask
task automatic small_engines_case;
 reg[127:0]d,s;
 integer expected,got;
 begin
  // Nonzero bank/row fields exercise fixed queue offsets at both small widths.
  for(integer lane=0;lane<16;lane=lane+1)begin
   ddr.mem['h1000+lane]=lane-8;ddr.mem['h4000+lane]=3;
  end
  d=load_desc(1,16,'h1000);d[90:83]=17;raw_command(d,0);
  d=load_desc(2,16,'h4000);d[90:83]=41;raw_command(d,0);
  d=0;d[127:124]=7;d[123:116]='h35;d[115:113]=1;d[112:110]=2;d[109:107]=3;
  d[106:99]=17;d[98:91]=41;d[90:83]=63;d[82:74]=1;d[73:72]=1;
  raw_command(d,0);
  s=store_desc();s[115:113]=3;s[106:99]=63;s[31:16]=16;raw_command(s,0);
  for(integer lane=0;lane<16;lane=lane+1)
   if(ddr.mem['h10000+lane]!==8'(lane-5))$fatal(1,"raw tensor ADD lane=%0d",lane);
  // Route mode1 copies one packed pixel, with the unused src1 fields zero.
  d=0;d[127:124]=9;d[123:116]='h35;d[115:113]=1;d[109:107]=3;
  d[106:99]=17;d[90:83]=63;d[82:74]=1;d[73:69]=16;d[51:50]=1;
  raw_command(d,0);raw_command(s,0);
  for(integer lane=0;lane<16;lane=lane+1)
   if(ddr.mem['h10000+lane]!==8'(lane-8))$fatal(1,"raw route COPY lane=%0d",lane);
  // Nearest-neighbour1x1 ->2x2 repeats the same signed16-channel pixel.
  d=0;d[127:124]=10;d[123:116]='h35;d[115:113]=1;d[109:107]=3;
  d[106:99]=17;d[90:83]=63;d[82:75]=1;d[74:67]=1;d[66:59]=2;d[58:51]=2;
  d[34:26]=4;d[25:22]=2;d[21:18]=2;d[17:13]=16;
  raw_command(d,0);s[31:16]=64;raw_command(s,0);
  for(integer lane=0;lane<64;lane=lane+1)
   if(ddr.mem['h10000+lane]!==8'(lane%16-8))$fatal(1,"raw upsample lane=%0d",lane);
  // Signed2x2 max-pool: the fourth pixel wins independently in every lane.
  for(integer pixel=0;pixel<4;pixel=pixel+1)for(integer lane=0;lane<16;lane=lane+1)
   ddr.mem['h1000+pixel*16+lane]=pixel*3+lane-8;
  d=load_desc(1,64,'h1000);d[90:83]=17;raw_command(d,0);
  d=0;d[127:124]=8;d[123:116]='h35;d[115:113]=1;d[109:107]=3;
  d[106:99]=17;d[90:83]=63;d[82:75]=2;d[74:67]=2;d[66:62]=16;
  d[61:58]=2;d[57:54]=2;d[53:50]=2;d[49:46]=2;d[21:17]=1;d[16:9]=1;
  raw_command(d,0);s[31:16]=16;raw_command(s,0);
  for(integer lane=0;lane<16;lane=lane+1)
   if(ddr.mem['h10000+lane]!==8'(lane+1))$fatal(1,"raw pool MAX lane=%0d",lane);
  // Four independent signed INT32 lanes exercise the post queue.
  for(integer lane=0;lane<4;lane=lane+1)begin
   expected=(lane%2)?lane+7:-lane-100;
   for(integer b=0;b<4;b=b+1)ddr.mem['h1000+lane*4+b]=(expected>>(b*8));
  end
  d=load_desc(1,16,'h1000);d[90:83]=17;raw_command(d,0);
  d=0;d[127:124]=3;d[123:116]='h35;d[115:113]=1;d[109:107]=3;
  d[106:99]=17;d[90:83]=63;d[24:16]=1;d[1:0]=1;raw_command(d,0);raw_command(s,0);
  for(integer lane=0;lane<4;lane=lane+1)begin
   expected=(lane%2)?lane+7:0;
   got=$signed({ddr.mem['h10000+lane*4+3],ddr.mem['h10000+lane*4+2],
                ddr.mem['h10000+lane*4+1],ddr.mem['h10000+lane*4]});
   if(got!==expected)$fatal(1,"raw post RELU lane=%0d got=%0d expected=%0d",lane,got,expected);
  end
  $display("ENDPOINT_AB_ENGINES banks=%0d depth=%0d tensor_add=PASS route_copy=PASS upsample=PASS maxpool=PASS post_relu=PASS",BANKS,DEPTH);
 end
endtask
initial begin
 for(integer i=0;i<(1<<20);i=i+1)ddr.mem[i]=8'h5a;
 repeat(8)@(negedge ui_clk);rst_n=1;
 repeat(12)@(negedge ui_clk);
 matrix_case(64);matrix_case(192);
 tiled_matrix_case(192,128);
 if(DEPTH>=192)tiled_matrix_case(192,192);
 bounds_case();small_engines_case();
 layer_case();
 $display("SCRATCHPAD_ENDPOINT_AB_PASS banks=%0d depth=%0d",BANKS,DEPTH);
 $finish;
end
initial begin #20000000;$fatal(1,"endpoint A/B timeout");end
endmodule
