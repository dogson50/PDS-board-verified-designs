// Isolated whole-K replay prototype. Not a production Compute replacement.
// The producer must retain its stripe and submit the same K vectors twice.
module c10_k_replay_compute(
 input wire clock,reset,io_cmdValid,
 output wire io_cmdReady,io_cmdLegal,
 input wire[15:0]io_cmdTag,
 input wire[1:0]io_cmdMode,
 input wire[6:0]io_cmdM,io_cmdN,
 input wire[15:0]io_cmdK,
 input wire io_cmdAccumulate,io_cmdDefer,io_inValid,
 output wire io_inReady,
 input wire[511:0]io_a,io_b,
 output wire io_outValid,
 input wire io_outReady,
 output wire[1023:0]io_outData,
 output wire[31:0]io_outMask,
 output wire[15:0]io_outTag,
 output wire[4:0]io_outIndex,
 output wire[1:0]io_outMode,
 output reg[10:0]io_products,
 output reg[63:0]io_totalProducts,io_overlapCycles,io_captureWait,
 output wire io_idle
);
 localparam IDLE=0,FEED=1,DRAIN=2,STORE=3,OUTPUT=4;
 reg[2:0]state;
 reg phase,local_feed,local_first;
 reg[1:0]mode;
 reg[6:0]rows,cols;
 reg[15:0]tag,k,ki;
 reg[2:0]drain;
 reg[4:0]retire;
 reg[1:0][10:0]phase_products;
 wire fire=io_inValid&&io_inReady;
 wire[1:0][255:0][31:0]canonical;
 wire[15:0][31:0]live;
 wire[15:0][31:0]saved;
 wire[1:0]logical0={phase,1'b0};

 function automatic integer base_m(input integer md,tile);
  if(md==0)return tile*16;
  if(md==1)return (tile>>1)*16;
  return 0;
 endfunction
 function automatic integer base_n(input integer md,tile);
  if(md==0)return 0;
  if(md==1)return (tile&1)*16;
  return tile*16;
 endfunction
 function automatic integer extent(input integer size,base);
  if(size<=base)return 0;
  if(size-base>=16)return 16;
  return size-base;
 endfunction
 function automatic[10:0]product_count(input integer md,m,n,p);
  return 11'(extent(m,base_m(md,2*p))*extent(n,base_n(md,2*p))+
             extent(m,base_m(md,2*p+1))*extent(n,base_n(md,2*p+1)));
 endfunction

 assign io_cmdLegal=io_cmdK!=0&&io_cmdK<=2304&&io_cmdM!=0&&io_cmdN!=0&&
  !io_cmdAccumulate&&!io_cmdDefer&&
  ((io_cmdMode==0&&io_cmdM<=64&&io_cmdN<=16)||
   (io_cmdMode==1&&io_cmdM<=32&&io_cmdN<=32)||
   (io_cmdMode==2&&io_cmdM<=16&&io_cmdN<=64));
 assign io_cmdReady=!reset&&state==IDLE&&io_cmdLegal;
 assign io_inReady=!reset&&state==FEED;
 assign io_outValid=!reset&&state==OUTPUT;
 assign io_outTag=tag;
 assign io_outMode=mode;
 assign io_outIndex=retire;
 assign io_idle=state==IDLE;

 // Full-K reuse avoids a second live accumulator context and the 48-bit
 // per-product restore/MUX network of the rejected feedback candidate.
 for(genvar tile=0;tile<2;tile++)begin:physical_tile
  reg[15:0][7:0]a_reg,b_reg;
  always@(posedge clock)if(fire)begin
   for(integer lane=0;lane<16;lane++)begin
    a_reg[lane]<=base_m(mode,int'(logical0)+tile)+lane<int'(rows)?
       io_a[(base_m(mode,int'(logical0)+tile)+lane)*8+:8]:8'd0;
    b_reg[lane]<=base_n(mode,int'(logical0)+tile)+lane<int'(cols)?
       io_b[(base_n(mode,int'(logical0)+tile)+lane)*8+:8]:8'd0;
   end
  end
  for(genvar row=0;row<16;row++)begin:row_mac
   for(genvar pair=0;pair<8;pair++)begin:column_pair
    bbl_mac2_s8_exact #(.SNAPSHOT_COMMITTED(1)) mac(
     .clk(clock),.rst_n(!reset),.feed(local_feed),.first(local_first),
     .a0(a_reg[row]),.a1(a_reg[row]),.b0(b_reg[2*pair]),.b1(b_reg[2*pair+1]),
     .s0(),.s1(),.canonical0(canonical[tile][row*16+2*pair]),
     .canonical1(canonical[tile][row*16+2*pair+1]));
   end
  end
 end
 for(genvar lane=0;lane<16;lane++)begin:half_retire
  wire[31:0]word=canonical[lane/8][{retire,3'b0}+8'(lane%8)];
  wire[7:0]high=word[31:24]-{7'b0,word[23]};
  assign live[lane]={high,word[23:0]};
  // Preserve architectural exact32 values; no new truncation premise.
  (* syn_ramstyle="lut_ram" *)reg[31:0]mem[0:31];
  always@(posedge clock)if(!reset&&state==STORE)mem[retire]<=live[lane];
  assign saved[lane]=mem[retire];
  assign io_outData[lane*32+:32]=saved[lane];
  assign io_outData[(lane+16)*32+:32]=live[lane];
 end
 for(genvar lane=0;lane<32;lane++)begin:output_mask
  wire[7:0]flat={retire,3'b0}+8'(lane%8);
  assign io_outMask[lane]=base_m(mode,lane/8)+int'(flat[7:4])<int'(rows)&&
                         base_n(mode,lane/8)+int'(flat[3:0])<int'(cols);
 end
 always@(posedge clock)begin
  if(reset)begin
   state<=IDLE;phase<=0;local_feed<=0;local_first<=0;
   mode<=0;rows<=0;cols<=0;tag<=0;k<=0;ki<=0;drain<=0;retire<=0;
   phase_products<=0;io_products<=0;io_totalProducts<=0;
   io_overlapCycles<=0;io_captureWait<=0;
  end else begin
   local_feed<=fire;
   io_products<=fire?phase_products[phase]:11'd0;
   if(fire)begin
    local_first<=ki==0;
    io_totalProducts<=io_totalProducts+{53'd0,phase_products[phase]};
   end
   if(io_outValid&&!io_outReady)io_captureWait<=io_captureWait+1'b1;
   case(state)
    IDLE:if(io_cmdValid&&io_cmdReady)begin
     mode<=io_cmdMode;rows<=io_cmdM;cols<=io_cmdN;tag<=io_cmdTag;k<=io_cmdK;
     phase_products[0]<=product_count(io_cmdMode,io_cmdM,io_cmdN,0);
     phase_products[1]<=product_count(io_cmdMode,io_cmdM,io_cmdN,1);
     ki<=0;phase<=0;state<=FEED;
    end
    FEED:if(fire)begin
     if(ki+1==k)begin state<=DRAIN;drain<=0;end
     else ki<=ki+1'b1;
    end
    DRAIN:begin
     if(drain==3)begin retire<=0;state<=phase?OUTPUT:STORE;end
     else drain<=drain+1'b1;
    end
    STORE:begin
     if(retire==31)begin retire<=0;ki<=0;phase<=1;state<=FEED;end
     else retire<=retire+1'b1;
    end
    OUTPUT:if(io_outReady)begin
     if(retire==31)begin retire<=0;state<=IDLE;end
     else retire<=retire+1'b1;
    end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
