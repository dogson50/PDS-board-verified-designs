// op31 activated INT8 -> three real separable pools -> virtual concat.
// DDR mirrors are separate tagged output streams; backpressure is bounded.
module p125_sppf_stream #(parameter H=20,W=20,G=8,EXTERNAL_POOL=0)(
 output logic[2:0]history_we,history_re,
 output logic[2:0][$clog2(4*W*G)-1:0]history_wa,history_ra,
 output logic[2:0][127:0]history_wd,input logic[2:0][127:0]history_rd,
 output logic align_we,align_re,output logic[8:0]align_wa,align_ra,
 output logic[143:0]align_wd,input logic[143:0]align_rd,
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[15:0]m_index,output logic[1:0]m_branch,output logic[7:0]m_epoch,
 output logic[3:0]mirror_valid,input logic[3:0]mirror_ready,
 output logic[4*128-1:0]mirror_data,output logic[4*16-1:0]mirror_index,
 output logic protocol_error,
 output logic[31:0]input_words,output_words
);
 wire[3:0]pv,pr;
 wire[127:0]pd[0:3];wire[15:0]pi[0:3];wire[7:0]pe[0:3];
 wire[3:0]av,ar;wire[151:0]ad[0:3];
 wire[1:0]fv[0:2],fr[0:2];wire[151:0]fd[0:2];
 wire[3:0]bv,br;wire[151:0]bd[0:3];
 wire[3:0]jv,jr;wire[151:0]jd[0:3];
 logic[15:0]source_index;logic[15:0]pixel;logic[1:0]branch;
 logic[(G<2?1:$clog2(G))-1:0]group_index;
 assign pv[0]=s_valid;assign s_ready=pr[0];assign pd[0]=s_data;assign pi[0]=source_index;assign pe[0]=epoch;
 for(genvar b=0;b<3;b++)begin:stages
  p125_stream_fork fork_pool(.clk,.rst_n,.s_valid(pv[b]),.s_ready(pr[b]),.s_data({pe[b],pi[b],pd[b]}),
                             .m_valid(fv[b]),.m_ready(fr[b]),.m_data(fd[b]));
  assign av[b]=fv[b][0];assign fr[b][0]=ar[b];assign ad[b]=fd[b];
  p125_pool5_stream #(.H(H),.W(W),.G(G),.EXTERNAL(EXTERNAL_POOL)) pool(
    .history_we(history_we[b]),.history_re(history_re[b]),.history_wa(history_wa[b]),.history_ra(history_ra[b]),
    .history_wd(history_wd[b]),.history_rd(history_rd[b]),.clk,.rst_n,.epoch,
    .s_valid(fv[b][1]),.s_ready(fr[b][1]),.s_data(fd[b][127:0]),
    .m_valid(pv[b+1]),.m_ready(pr[b+1]),.m_data(pd[b+1]),.m_index(pi[b+1]),.m_epoch(pe[b+1]),
    .done(),.accepted(),.emitted());
 end
 assign av[3]=pv[3];assign pr[3]=ar[3];assign ad[3]={pe[3],pi[3],pd[3]};
 for(genvar b=0;b<4;b++)begin:branches
  // Mirrors have their own accepted-word state and cannot duplicate data.
  wire[1:0]mv,mr;wire[151:0]md;
  p125_stream_fork mirror_tee(.clk,.rst_n,.s_valid(av[b]),.s_ready(ar[b]),.s_data(ad[b]),.m_valid(mv),.m_ready(mr),.m_data(md));
  assign mirror_valid[b]=mv[1];assign mr[1]=mirror_ready[b];
  assign mirror_data[b*128+:128]=md[127:0];assign mirror_index[b*16+:16]=md[143:128];
  localparam D=b==0?2048:b==1?1024:b==2?512:32;
  wire payload_we,payload_re;wire[$clog2(D)-1:0]payload_wa,payload_ra;wire[143:0]payload_wd;
  if(b==2)begin
   assign align_we=payload_we;assign align_re=payload_re;assign align_wa=9'(payload_wa);assign align_ra=9'(payload_ra);assign align_wd=payload_wd;
  end
  p125_sppf_align_fifo #(.DEPTH(D),.EXTERNAL(EXTERNAL_POOL&&b==2)) align_fifo(
    .payload_we,.payload_re,.payload_wa,.payload_ra,.payload_wd,.payload_rd(align_rd),.clk,.rst_n,
    .s_valid(mv[0]),.s_ready(mr[0]),.s_data(md),
    .m_valid(jv[b]),.m_ready(jr[b]),.m_data(jd[b]),.occupancy());
 end
 assign m_valid=jv[branch];
 assign m_data=jd[branch][127:0];assign m_index=jd[branch][143:128];
 assign m_epoch=jd[branch][151:144];assign m_branch=branch;
 for(genvar b=0;b<4;b++)assign jr[b]=m_ready&&(branch==b);
 always_ff@(posedge clk)begin
  if(!rst_n)begin source_index<=0;pixel<=0;group_index<=0;branch<=0;protocol_error<=0;input_words<=0;output_words<=0;end
  else begin
   if(s_valid&&s_ready)begin source_index<=source_index+1'b1;input_words<=input_words+1;end
   if(m_valid&&m_ready)begin
    output_words<=output_words+1;
    if(m_index!=pixel*G+group_index||m_epoch!=epoch)protocol_error<=1;
    if(group_index==G-1)begin
     group_index<=0;
     if(branch==3)begin branch<=0;pixel<=pixel+1'b1;end else branch<=branch+1'b1;
    end else group_index<=group_index+1'b1;
   end
  end
 end
endmodule


// Keep the original FIFO control, capacity, bypass and held output. Only
// the144-bit payload+index uses the shared physical banks. Epoch is bounded
//8-bit local metadata (constant0 in the actual chain), never discarded.
module p125_sppf_align_fifo #(parameter DEPTH=512,EXTERNAL=0,AW=$clog2(DEPTH))(
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[151:0]s_data,output logic m_valid,input logic m_ready,
 output logic[151:0]m_data,output logic[AW:0]occupancy,
 output logic payload_we,payload_re,output logic[AW-1:0]payload_wa,payload_ra,
 output logic[143:0]payload_wd,input logic[143:0]payload_rd
);
 if(!EXTERNAL)begin:original
  p125_stream_fifo #(.W(152),.DEPTH(DEPTH),.AW(AW)) impl(.clk,.rst_n,.s_valid,.s_ready,.s_data,.m_valid,.m_ready,.m_data,.occupancy);
  assign payload_we=0;assign payload_re=0;assign payload_wa=0;assign payload_ra=0;assign payload_wd=0;
 end else begin:shared
  (* syn_ramstyle="lut_ram" *)logic[7:0]metadata[0:DEPTH-1];
  logic[AW-1:0]wp,rp;logic[AW:0]count;
  logic head_external;logic[7:0]head_metadata;logic[143:0]direct_head;
  wire take=s_valid&&s_ready;
  wire refill=(!m_valid||m_ready)&&(count!=0);
  wire bypass=take&&(count==0)&&(!m_valid||m_ready);
  assign s_ready=count<DEPTH;assign occupancy=count+m_valid;
  assign payload_we=rst_n&&take&&!bypass;assign payload_re=rst_n&&refill;
  assign payload_wa=wp;assign payload_ra=rp;assign payload_wd=s_data[143:0];
  assign m_data={head_metadata,head_external?payload_rd:direct_head};
  always_ff@(posedge clk)begin
   if(!rst_n)begin wp<=0;rp<=0;count<=0;m_valid<=0;head_external<=0;end
   else begin
    if(take&&!bypass)begin metadata[wp]<=s_data[151:144];wp<=wp+1'b1;end
    if(refill)begin head_metadata<=metadata[rp];head_external<=1;rp<=rp+1'b1;m_valid<=1;end
    else if(bypass)begin head_metadata<=s_data[151:144];direct_head<=s_data[143:0];head_external<=0;m_valid<=1;end
    else if(m_ready)m_valid<=0;
    case({take&&!bypass,refill})
     2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:;
    endcase
   end
  end
 end
endmodule
