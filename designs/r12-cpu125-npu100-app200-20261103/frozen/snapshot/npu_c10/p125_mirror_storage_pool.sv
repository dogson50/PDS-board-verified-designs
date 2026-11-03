// Phase-exclusive backing storage for all large quant+activation mirrors.
// Prefix: clients0/1 coexist, one per bank. SPPF: clients2/3 coexist.
// Generic: pixel parity selects a bank; both contain two1280-word slots. A phase may
// change only after the surrounding production path's final DDR B Fence.
module p125_mirror_storage_pool #(parameter EXTERNAL_MODE=0)(
 input logic[4:0][1:0]s_mode,
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[4:0]s_we,s_re,input logic[4:0][12:0]s_wa,s_ra,
 input logic[4:0][255:0]s_wd,output logic[4:0][255:0]s_rd,
 output logic protocol_error,output logic[511:0]generic_pair_rd
);
 localparam BANK_WORDS=512,GENERIC_WORDS=256;
 logic[1:0][1:0]write_modes;
 logic[1:0]we,re;logic[1:0][11:0]wa,ra;logic[1:0][255:0]wd,rd;
 // Exact original table;32 parallel byte lookups, no serialized sharing.
 (* syn_romstyle="logic" *)logic[7:0]silu[0:255];
 initial $readmemh("silu.mem",silu);
 logic[1:0][127:0]compact_rd;logic[1:0][1:0]mode_rd;
 logic[1:0]forward_q=0;logic[1:0][127:0]forward_payload_q;logic[1:0][1:0]forward_mode_q;wire[1:0][255:0]decoded_rd;
 function automatic[7:0]silu_exact(input[7:0]x);
  logic[6:0]magnitude;logic two,nonzero,one;
  logic[5:0]positive;
  begin
   magnitude=x[7]?~x[6:0]:x[6:0];
   two=x[7]?(magnitude>=3&&magnitude<=19):(magnitude>=4&&magnitude<=20);
   nonzero=x[7]?(magnitude>=1&&magnitude<=32):(magnitude>=2&&magnitude<=33);
   one=nonzero&&!two;
   positive[0]=x[0]^one;
   positive[1]=x[1]^(two||(one&&!x[0]));
   positive[2]=x[2]^((two&&!(|x[1:1]))||(one&&!(|x[1:0])));
   positive[3]=x[3]^((two&&!(|x[2:1]))||(one&&!(|x[2:0])));
   positive[4]=x[4]^((two&&!(|x[3:1]))||(one&&!(|x[3:0])));
   positive[5]=x[5]^((two&&!(|x[4:1]))||(one&&!(|x[4:0])));
   silu_exact=x[7]?{7'(nonzero?127:0),one}:{1'b0,x[6],positive};
  end
 endfunction
 for(genvar b=0;b<2;b++)begin:expand
  wire[127:0]payload=forward_q[b]?forward_payload_q[b]:compact_rd[b];wire[127:0]activated;
  wire[1:0]selected_mode=forward_q[b]?forward_mode_q[b]:mode_rd[b];
  for(genvar l=0;l<16;l++)assign activated[l*8+:8]=silu_exact(payload[l*8+:8]);
  assign decoded_rd[b]={(payload&{128{selected_mode!=2}}),(selected_mode[0]?activated:payload)};
  assign rd[b]=decoded_rd[b];
 end
 always_comb begin
  we=0;re=0;wa=0;ra=0;wd=0;write_modes=0;
  if(phase==1)begin
   for(integer b=0;b<2;b++)begin
    we[b]=s_we[4]&&(s_wa[4]>=GENERIC_WORDS)==(b==1);
    re[b]=s_re[4];
    wa[b]=12'(s_wa[4]-(b==1?GENERIC_WORDS:0));
    ra[b]=12'(s_ra[4]);wd[b]=s_wd[4];write_modes[b]=s_mode[4];
   end
  end else begin
   for(integer b=0;b<2;b++)begin
    we[b]=phase==2?s_we[b+2]:s_we[b];re[b]=phase==2?s_re[b+2]:s_re[b];
    wa[b]=12'(phase==2?s_wa[b+2]:s_wa[b]);ra[b]=12'(phase==2?s_ra[b+2]:s_ra[b]);
    wd[b]=phase==2?s_wd[b+2]:s_wd[b];write_modes[b]=phase==2?s_mode[b+2]:s_mode[b];
   end
  end
 end
 assign s_rd[0]=rd[0];assign s_rd[1]=rd[1];
 assign s_rd[2]=rd[0];assign s_rd[3]=rd[1];assign s_rd[4]=rd[0];
 assign generic_pair_rd={rd[1],rd[0]};
 // Explicit 1024+1024+512 segmentation prevents a 2560-word logical bank
 // being silently expanded to4096 words. One selected read/write per bank
 // and one registered read selector preserve the original one-cycle port.
 for(genvar b=0;b<2;b++)begin:banks
  logic[1:0]read_segment;wire[2:0][127:0]q;wire[2:0][1:0]mq;
  // Capture the physical write bundle before canonical compression.
  // The following read forwards this pending write, preserving the original
  // externally visible memory edge, including phase changes and reset pulses.
  logic pending_write=0;logic[11:0]pending_address;logic[255:0]pending_word;
  logic[1:0]pending_mode;logic[127:0]pending_payload;
  always_ff@(posedge clk)begin
   pending_write<=we[b];
   if(we[b])begin pending_address<=wa[b];pending_word<=wd[b];pending_mode<=write_modes[b];
    pending_payload<=write_modes[b]==2?wd[b][127:0]:wd[b][255:128];end
   if(re[b])begin
    forward_q[b]<=pending_write&&pending_address[11:10]!=3&&
      pending_address[11:10]==ra[b][11:10]&&
      (ra[b][11:10]==2?pending_address[8:0]==ra[b][8:0]:pending_address[9:0]==ra[b][9:0]);
    // The existing canonical-write assertion also covers forwarded words.
    forward_payload_q[b]<=write_payload;forward_mode_q[b]<=write_mode;
   end
  end
  wire[127:0]quant=pending_word[255:128],activated=pending_word[127:0];
  wire[1:0]write_mode=EXTERNAL_MODE?pending_mode:(quant==activated?2'd0:quant==0?2'd2:2'd1);
  // If quant==activated==0 either payload is identical. The payload mux
  // therefore needs only quant==0; mode encoding remains unchanged.
  wire[127:0]write_payload=EXTERNAL_MODE?(pending_payload):(quant==0?activated:quant);
`ifndef SYNTHESIS
  // All written values must be represented exactly by the supported modes.
  always_ff@(posedge clk)if(pending_write&&write_mode==1)
   for(integer l=0;l<16;l++)if(activated[l*8+:8]!==silu[quant[l*8+:8]])
    $fatal(1,"canonical mirror representation mismatch bank=%0d lane=%0d",b,l);
`endif
  always_ff@(posedge clk)if(re[b])read_segment<=ra[b][11:10];
  assign compact_rd[b]=q[read_segment];assign mode_rd[b]=mq[read_segment];
  // All2560 logical words and their two mode bits stay in the same bank.
  // Merge pages0/1 into2048 deep, and keep the final512 words bounded.
  // One word-wide strobe lets the payload tail and mode share spare BRAM bits.
  wire[1:0][129:0]packed_q;
  for(genvar p=0;p<1;p++)begin:packed_segments
   localparam WORDS=BANK_WORDS,AW=$clog2(WORDS);
   wire write_select=pending_address<BANK_WORDS;
   wire read_select=ra[b]<BANK_WORDS;
   (* syn_ramstyle="block_ram" *)logic[129:0]mem[0:WORDS-1];
   logic[129:0]rq;
   always_ff@(posedge clk)begin
    if(pending_write&&write_select)mem[pending_address[AW-1:0]]<={write_mode,write_payload};
    if(re[b]&&read_select)rq<=mem[ra[b][AW-1:0]];
   end
   assign packed_q[p]=rq;
  end
  assign q[0]=packed_q[0][127:0];assign q[1]=packed_q[0][127:0];assign q[2]=packed_q[0][127:0];
  assign mq[0]=packed_q[0][129:128];assign mq[1]=packed_q[0][129:128];assign mq[2]=packed_q[0][129:128];

 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin protocol_error<=0;end
  else begin
   if(phase>2)protocol_error<=1;
   if(phase==0&&(|(s_we[4:2]|s_re[4:2])))protocol_error<=1;
   if(phase==1&&(|(s_we[3:0]|s_re[3:0])))protocol_error<=1;
   if(phase==2&&(|(s_we[1:0]|s_re[1:0])||s_we[4]||s_re[4]))protocol_error<=1;
   for(integer b=0;b<2;b++)begin
    if((we[b]&&wa[b]>=BANK_WORDS)||(re[b]&&ra[b]>=BANK_WORDS))protocol_error<=1;
    if(we[b]&&re[b]&&wa[b]==ra[b])protocol_error<=1;
   end
   if((s_we[4]&&s_wa[4]>=2*GENERIC_WORDS)||(s_re[4]&&s_ra[4]>=GENERIC_WORDS))protocol_error<=1;
  end
 end
endmodule
