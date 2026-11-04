// Fixed physical partitions:18 banks for three activation mirrors,
//12 for three MAX5 histories,2 for the branch2 alignment payload+index.
// The same32 banks serve the independent upper A rows in M64/Cout80 jobs.
// Prefix owns19 banks until actual Fence/idle/pair drain; virtual PAD needs no physical SPPF visit.
// SPPF then owns32 banks until the existing late upper-A phase. No extra RAM ports.
module p125_upper_sppf_storage_pool(

 input logic clk,rst_n,a_phase,prefix_phase,
 input logic[6:0]rgb_we,rgb_re,input logic[6:0][12:0]rgb_wa,rgb_ra,
 input logic[6:0][23:0]rgb_wd,output logic[6:0][23:0]rgb_rd,
 output logic rgb_pair_pending,
 input logic[31:0]a_we,a_re,input logic[31:0][8:0]a_wa,a_ra,
 input logic[31:0][71:0]a_wd,output logic[31:0][71:0]a_rd,
 input logic[2:0]mirror_we,mirror_re,input logic[2:0][10:0]mirror_wa,mirror_ra,
 input logic[2:0][127:0]mirror_wd,output logic[2:0][127:0]mirror_rd,
 input logic[2:0]history_we,history_re,input logic[2:0][9:0]history_wa,history_ra,
 input logic[2:0][127:0]history_wd,output logic[2:0][127:0]history_rd,
 input logic align_we,align_re,input logic[8:0]align_wa,align_ra,
 input logic[143:0]align_wd,output logic[143:0]align_rd,
 output logic protocol_error
);

 wire[31:0]p_we,p_re;wire[31:0][8:0]p_wa,p_ra;wire[31:0][71:0]p_wd;
 logic[6:0][23:0]half_rgb;logic[6:0]half_valid;logic[6:0][2:0]rgb_segment;logic[6:0]rgb_odd;
 assign rgb_pair_pending=|half_valid;
 for(genvar c=0;c<7;c++)begin:rgb_selectors
  localparam BASE=c<4?c*2:c==4?8:c==5?13:16;
  always_ff@(posedge clk)begin
   if(!rst_n)half_valid[c]<=0;
   else if(rgb_we[c])begin
    if(!rgb_wa[c][0])begin half_rgb[c]<=rgb_wd[c];half_valid[c]<=1;end
    else half_valid[c]<=0;
   end
   if(rgb_re[c])begin rgb_segment[c]<=3'(rgb_ra[c]>>10);rgb_odd[c]<=rgb_ra[c][0];end
  end
  assign rgb_rd[c]=q[BASE+int'(rgb_segment[c])][int'(rgb_odd[c])*24+:24];
 end
 wire[31:0]s_we,s_re;wire[31:0][8:0]s_wa,s_ra;
 wire[31:0][71:0]s_wd,q;
 logic[2:0][1:0]mirror_segment;logic[2:0]history_segment;
 for(genvar i=0;i<3;i++)begin:read_selectors
  always_ff@(posedge clk)begin
   if(mirror_re[i])mirror_segment[i]<=2'(mirror_ra[i]>>9);
   if(history_re[i])history_segment[i]<=history_ra[i][9];
  end
  assign mirror_rd[i]={q[i*2+1][63:0],q[i*2][63:0]};
  assign history_rd[i]={q[18+i*4+int'(history_segment[i])*2+1][63:0],q[18+i*4+int'(history_segment[i])*2][63:0]};
 end
 assign align_rd={q[31],q[30]};

 for(genvar b=0;b<32;b++)begin:physical_bank
  if(b<19)begin:prefix_owner
   localparam C=b<8?b/2:b<13?4:b<16?5:6;
   localparam BASE=C<4?C*2:C==4?8:C==5?13:16,S=b-BASE;
   assign p_we[b]=rgb_we[C]&&rgb_wa[C][0]&&(rgb_wa[C]>>10)==S;
   assign p_re[b]=rgb_re[C]&&(rgb_ra[C]>>10)==S;
   assign p_wa[b]=rgb_wa[C][9:1];assign p_ra[b]=rgb_ra[C][9:1];
   assign p_wd[b]={24'd0,rgb_wd[C],half_rgb[C]};
  end else begin:prefix_unused
   assign p_we[b]=0;assign p_re[b]=0;assign p_wa[b]=0;assign p_ra[b]=0;assign p_wd[b]=0;
  end
  if(b<6)begin:mirror_owner
   localparam C=b/2,S=0,L=b%2;
   assign s_we[b]=mirror_we[C]&&(mirror_wa[C]>>9)==S;
   assign s_re[b]=mirror_re[C]&&(mirror_ra[C]>>9)==S;
   assign s_wa[b]=mirror_wa[C][8:0];assign s_ra[b]=mirror_ra[C][8:0];
   assign s_wd[b]={8'd0,mirror_wd[C][L*64+:64]};
  end else if(b<18)begin:unused_sppf_mirror_banks
   assign s_we[b]=0;assign s_re[b]=0;assign s_wa[b]=0;assign s_ra[b]=0;assign s_wd[b]=0;
  end else if(b<30)begin:history_owner
   localparam C=(b-18)/4,S=((b-18)%4)/2,L=b%2;
   assign s_we[b]=history_we[C]&&(history_wa[C]>>9)==S;
   assign s_re[b]=history_re[C]&&(history_ra[C]>>9)==S;
   assign s_wa[b]=history_wa[C][8:0];assign s_ra[b]=history_ra[C][8:0];
   assign s_wd[b]={8'd0,history_wd[C][L*64+:64]};
  end else begin:align_owner
   assign s_we[b]=align_we;assign s_re[b]=align_re;
   assign s_wa[b]=align_wa;assign s_ra[b]=align_ra;
   assign s_wd[b]=align_wd[(b-30)*72+:72];
  end
  // Explicit mutually exclusive owners retain prefix priority for every input.
  wire po=prefix_phase,ao=!prefix_phase&&a_phase,so=!prefix_phase&&!a_phase;
  wire we=(po&&p_we[b])||(ao&&a_we[b])||(so&&s_we[b]);
  wire re=(po&&p_re[b])||(ao&&a_re[b])||(so&&s_re[b]);
  wire[8:0]wa=(b>=19)?(a_phase?a_wa[b]:s_wa[b]):(({9{po}}&p_wa[b])|({9{ao}}&a_wa[b])|({9{so}}&s_wa[b]));
  wire[8:0]ra=(b>=19)?(a_phase?a_ra[b]:s_ra[b]):(({9{po}}&p_ra[b])|({9{ao}}&a_ra[b])|({9{so}}&s_ra[b]));
  wire[71:0]wd=(b>=19)?(a_phase?a_wd[b]:s_wd[b]):(({72{po}}&p_wd[b])|({72{ao}}&a_wd[b])|({72{so}}&s_wd[b]));
  (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:511];logic[71:0]rq;
  always_ff@(posedge clk)begin
   if(we)mem[wa]<=wd;
   if(re)rq<=mem[ra];
  end
  assign q[b]=rq;assign a_rd[b]=rq;
`ifndef SYNTHESIS
  always_ff@(posedge clk)if(rst_n&&we&&re&&wa==ra)
   $fatal(1,"arch32 physical bank read/write alias bank%0d",b);
`endif
 end

 wire sppf_access=(|(mirror_we|mirror_re|history_we|history_re))||align_we||align_re;
 wire a_access=|(a_we|a_re),rgb_access=|(rgb_we|rgb_re);
 wire wrong_owner=prefix_phase?(a_phase||a_access||sppf_access):(rgb_access||(a_phase?sppf_access:a_access));
 always_ff@(posedge clk)begin
  if(!rst_n)protocol_error<=0;
  else if(wrong_owner||
    (mirror_we[0]&&mirror_wa[0]>=256)||(mirror_re[0]&&mirror_ra[0]>=256)||
    (mirror_we[1]&&mirror_wa[1]>=256)||(mirror_re[1]&&mirror_ra[1]>=256)||
    (mirror_we[2]&&mirror_wa[2]>=256)||(mirror_re[2]&&mirror_ra[2]>=256)||
    (history_we[0]&&history_wa[0]>=640)||(history_re[0]&&history_ra[0]>=640)||
    (history_we[1]&&history_wa[1]>=640)||(history_re[1]&&history_ra[1]>=640)||
    (history_we[2]&&history_wa[2]>=640)||(history_re[2]&&history_ra[2]>=640))protocol_error<=1;
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&wrong_owner)$fatal(1,"arch32 upper A/SPPF live owner collision");
`endif
endmodule
