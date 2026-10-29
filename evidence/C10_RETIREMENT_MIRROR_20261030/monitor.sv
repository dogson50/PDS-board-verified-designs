module p125_retire_bank_pair_monitor(
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[1:0]lwe,hwe,re,input logic[1:0][8:0]wa,ra,
 input logic[1:0][1:0]rsel,
 input logic[1:0][3:0][65:0]wd,lrd,hrd,
 input logic[1:0][7:0]pwe,pre,input logic[1:0][7:0][8:0]pwa,pra,
 input logic[1:0][7:0][32:0]pwd,prd
);
 logic[65:0]canonical[0:1][0:3][0:1][0:255];
 bit written[0:1][0:1][0:255];
 logic[65:0]expected_lo[0:1],expected_hi[0:1];
 bit expected_valid[0:1];
 logic[32:0]physical[0:1][0:7][0:511],physical_expected[0:1][0:7];
 bit physical_written[0:1][0:7][0:511],physical_valid[0:1][0:7];
 longint low_writes[0:1],high_writes[0:1],reads[0:1],holds[0:1],checks[0:1],overlap[0:1];
 longint mesh_reads[0:1][0:3],bank_writes[0:1][0:7],bank_reads[0:1][0:7];
 longint bank_checks[0:1][0:7],bank_rw[0:1][0:7],phase_reads[0:2];
 integer max_wa[0:1],max_ra[0:1];
 always@(posedge clk)begin
  if(!rst_n)begin
   for(integer b=0;b<2;b++)begin
    low_writes[b]=0;high_writes[b]=0;reads[b]=0;holds[b]=0;checks[b]=0;overlap[b]=0;
    max_wa[b]=0;max_ra[b]=0;expected_valid[b]=0;
    for(integer a=0;a<256;a++)for(integer h=0;h<2;h++)written[b][h][a]=0;
    for(integer m=0;m<4;m++)mesh_reads[b][m]=0;
    for(integer k=0;k<8;k++)begin
     bank_writes[b][k]=0;bank_reads[b][k]=0;bank_checks[b][k]=0;bank_rw[b][k]=0;physical_valid[b][k]=0;
     for(integer a=0;a<512;a++)physical_written[b][k][a]=0;
    end
   end
   for(integer p=0;p<3;p++)phase_reads[p]=0;
  end else begin
   for(integer b=0;b<2;b++)begin
    automatic integer depth=b==0?128:256;
    automatic integer w=int'(wa[b]),r=int'(ra[b]),m=int'(rsel[b]);
    if(lwe[b]&&hwe[b])$fatal(1,"paired retirement writes both halves");
    if((lwe[b]||hwe[b])&&w>=depth)$fatal(1,"paired retirement logical write range");
    if(re[b])begin
     if(r>=depth||phase>2)$fatal(1,"paired retirement logical read range/phase");
     if((lwe[b]||hwe[b])&&w==r)$fatal(1,"paired retirement logical collision");
     if(!written[b][0][r]||!written[b][1][r])$fatal(1,"paired retirement reads uninitialized logical word");
     expected_lo[b]=canonical[b][m][0][r];expected_hi[b]=canonical[b][m][1][r];expected_valid[b]=1;
     reads[b]++;mesh_reads[b][m]++;phase_reads[phase]++;
     if(r>max_ra[b])max_ra[b]=r;
     if(lwe[b]||hwe[b])overlap[b]++;
    end else if(expected_valid[b])holds[b]++;
    // Validate every actual single physical write and synchronous read port.
    for(integer k=0;k<8;k++)begin
     automatic integer want_read_half=-1,want_write_mesh=-1;
     automatic integer half=int'(hwe[b]);
     for(integer mesh=0;mesh<4;mesh++)begin
      if(k/2==(mesh^half))want_write_mesh=mesh;
     end
     for(integer h=0;h<2;h++)if(k/2==(m^h))want_read_half=h;
     if(pwe[b][k]!== (lwe[b]||hwe[b]))$fatal(1,"paired retirement physical write-enable bank=%0d",k);
     if(pre[b][k]!== (re[b]&&want_read_half>=0))$fatal(1,"paired retirement physical read-enable bank=%0d",k);
     if(pre[b][k])begin
      if(pra[b][k]!==9'(2*r+want_read_half))$fatal(1,"paired retirement physical read address");
      if(!physical_written[b][k][pra[b][k]])$fatal(1,"paired retirement physical uninitialized read");
      physical_expected[b][k]=physical[b][k][pra[b][k]];physical_valid[b][k]=1;bank_reads[b][k]++;
     end
     if(pwe[b][k])begin
      if(pwa[b][k]!==9'(2*w+half)||pwd[b][k]!==wd[b][want_write_mesh][(k%2)*33+:33])
       $fatal(1,"paired retirement physical write address/data region=%0d bank=%0d",b,k);
      if(pre[b][k]&&pwa[b][k]==pra[b][k])$fatal(1,"paired retirement physical collision");
      physical[b][k][pwa[b][k]]=pwd[b][k];physical_written[b][k][pwa[b][k]]=1;bank_writes[b][k]++;
      if(pre[b][k])bank_rw[b][k]++;
     end
    end
    if(lwe[b]||hwe[b])begin
     for(integer mesh=0;mesh<4;mesh++)canonical[b][mesh][int'(hwe[b])][w]=wd[b][mesh];
     written[b][int'(hwe[b])][w]=1;
     if(lwe[b])low_writes[b]++;else high_writes[b]++;
     if(w>max_wa[b])max_wa[b]=w;
    end
   end
  end
 end
 always@(negedge clk)if(rst_n)begin
  for(integer b=0;b<2;b++)begin
   if(expected_valid[b])begin
    for(integer mesh=0;mesh<4;mesh++)if(lrd[b][mesh]!==expected_lo[b]||hrd[b][mesh]!==expected_hi[b])
     $fatal(1,"paired retirement selected132-bit read edge/hold mismatch region=%0d",b);
    checks[b]++;
   end
   for(integer k=0;k<8;k++)if(physical_valid[b][k])begin
    if(prd[b][k]!==physical_expected[b][k])$fatal(1,"paired retirement physical33-bit edge/hold mismatch region=%0d bank=%0d",b,k);
    bank_checks[b][k]++;
   end
  end
 end
 task report;
  for(integer b=0;b<2;b++)begin
   if(low_writes[b]==0||high_writes[b]==0||reads[b]==0||holds[b]==0||checks[b]==0||overlap[b]==0)
    $fatal(1,"paired retirement region coverage incomplete region=%0d",b);
   $display("GOAL80_RETIRE_BANK_PAIRS region=%0d lwrites=%0d hwrites=%0d reads=%0d held=%0d checks=%0d overlap=%0d max_wa=%0d max_ra=%0d",b,low_writes[b],high_writes[b],reads[b],holds[b],checks[b],overlap[b],max_wa[b],max_ra[b]);
   for(integer m=0;m<4;m++)begin
    if(mesh_reads[b][m]==0)$fatal(1,"paired retirement selected-mesh coverage incomplete");
    $display("GOAL80_RETIRE_BANK_PAIR_MESH region=%0d mesh=%0d reads=%0d",b,m,mesh_reads[b][m]);
   end
   for(integer k=0;k<8;k++)begin
    if(bank_writes[b][k]==0||bank_reads[b][k]==0||bank_checks[b][k]==0)
     $fatal(1,"paired retirement physical-bank coverage incomplete region=%0d bank=%0d",b,k);
    $display("GOAL80_RETIRE_BANK_PAIR_PHYSICAL region=%0d bank=%0d writes=%0d reads=%0d checks=%0d simultaneous_rw=%0d",b,k,bank_writes[b][k],bank_reads[b][k],bank_checks[b][k],bank_rw[b][k]);
   end
  end
  for(integer p=0;p<3;p++)begin
   if(phase_reads[p]==0)$fatal(1,"paired retirement phase coverage incomplete");
   $display("GOAL80_RETIRE_BANK_PAIR_PHASE phase=%0d reads=%0d",p,phase_reads[p]);
  end
 endtask
endmodule
