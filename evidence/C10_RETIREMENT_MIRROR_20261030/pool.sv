module p125_retirement_storage_pool(
 input logic clk,rst_n,input logic[1:0]phase,
 input logic[4:0][1:0]s_select,
 input logic[4:0]s_lwe,s_hwe,s_re,input logic[4:0][8:0]s_wa,s_ra,
 input logic[4:0][3:0][65:0]s_wd,output logic[4:0][3:0][65:0]s_lrd,s_hrd,
 output logic protocol_error
);
 logic[1:0][1:0]rsel,selected_mesh_q;
 logic[1:0][7:0][32:0]bank_rd;
 logic[1:0]lwe,hwe,re;logic[1:0][8:0]wa,ra;
 logic[1:0][3:0][65:0]wd,lrd,hrd;logic generic_read_region;
 always_comb begin
  lwe=0;hwe=0;re=0;wa=0;ra=0;wd=0;rsel=0;
  for(integer b=0;b<2;b++)begin
   if(phase==1)begin
    lwe[b]=s_lwe[4]&&((s_wa[4]>=128)==(b==1));
    hwe[b]=s_hwe[4]&&((s_wa[4]>=128)==(b==1));
    re[b]=s_re[4]&&((s_ra[4]>=128)==(b==1));rsel[b]=s_select[4];
    wa[b]=9'(s_wa[4]-(b==1?128:0));ra[b]=9'(s_ra[4]-(b==1?128:0));wd[b]=s_wd[4];
   end else begin
    lwe[b]=phase==2?s_lwe[b+2]:s_lwe[b];hwe[b]=phase==2?s_hwe[b+2]:s_hwe[b];
    re[b]=phase==2?s_re[b+2]:s_re[b];rsel[b]=phase==2?s_select[b+2]:s_select[b];
    wa[b]=phase==2?s_wa[b+2]:s_wa[b];ra[b]=phase==2?s_ra[b+2]:s_ra[b];
    wd[b]=phase==2?s_wd[b+2]:s_wd[b];
   end
  end
 end
 assign s_lrd[0]=lrd[0];assign s_hrd[0]=hrd[0];
 assign s_lrd[2]=lrd[0];assign s_hrd[2]=hrd[0];
 assign s_lrd[1]=lrd[1];assign s_hrd[1]=hrd[1];
 assign s_lrd[3]=lrd[1];assign s_hrd[3]=hrd[1];
 assign s_lrd[4]=lrd[generic_read_region];assign s_hrd[4]=hrd[generic_read_region];
 for(genvar b=0;b<2;b++)begin:regions
  localparam WORDS=b==0?128:256,AW=$clog2(WORDS);
  // The sole consumer needs one mesh's low/high132-bit word per edge.
  // XOR half placement gives four distinct read banks and eight write banks.
  always_ff@(posedge clk)if(re[b])selected_mesh_q[b]<=rsel[b];
  for(genvar k=0;k<8;k++)begin:paired_bank
   localparam logic[1:0]MESH=2'(k/2);
   wire write_enable=lwe[b]||hwe[b];
   wire[1:0]write_mesh=MESH^{1'b0,hwe[b]};
   wire[AW:0]write_address={wa[b][AW-1:0],hwe[b]};
   wire[32:0]write_data=wd[b][write_mesh][(k%2)*33+:33];
   wire read_enable=re[b]&&(MESH==rsel[b]||MESH==(rsel[b]^2'd1));
   wire[AW:0]read_address={ra[b][AW-1:0],MESH!=rsel[b]};
   (* syn_ramstyle="block_ram" *)logic[32:0]payload[0:2*WORDS-1];
   always_ff@(posedge clk)begin
    if(write_enable)payload[write_address]<=write_data;
    if(read_enable)bank_rd[b][k]<=payload[read_address];
   end
  end
  for(genvar t=0;t<4;t++)begin:selected_broadcast
   assign lrd[b][t]={bank_rd[b][{selected_mesh_q[b],1'b1}],bank_rd[b][{selected_mesh_q[b],1'b0}]};
   assign hrd[b][t]={bank_rd[b][{(selected_mesh_q[b]^2'd1),1'b1}],bank_rd[b][{(selected_mesh_q[b]^2'd1),1'b0}]};
  end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin protocol_error<=0;generic_read_region<=0;end
  else begin
   if(s_re[4])generic_read_region<=s_ra[4]>=128;
   if(phase>2)protocol_error<=1;
   if(phase==0&&(|(s_lwe[4:2]|s_hwe[4:2]|s_re[4:2])))protocol_error<=1;
   if(phase==1&&(|(s_lwe[3:0]|s_hwe[3:0]|s_re[3:0])))protocol_error<=1;
   if(phase==2&&(|(s_lwe[1:0]|s_hwe[1:0]|s_re[1:0])||s_lwe[4]||s_hwe[4]||s_re[4]))protocol_error<=1;
   for(integer b=0;b<2;b++)begin
    if((lwe[b]||hwe[b])&&wa[b]>=(b==0?128:256))protocol_error<=1;
    if(re[b]&&ra[b]>=(b==0?128:256))protocol_error<=1;
    if(lwe[b]&&hwe[b])protocol_error<=1;
    if((lwe[b]||hwe[b])&&re[b]&&wa[b]==ra[b])protocol_error<=1;
   end
   if((s_lwe[4]||s_hwe[4])&&s_wa[4]>=256)protocol_error<=1;
   if(s_re[4]&&s_ra[4]>=256)protocol_error<=1;
  end
 end
endmodule
