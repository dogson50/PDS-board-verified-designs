// Two reserved runtime contexts. Read the frozen model's 16-channel weight
// groups from DDR (0x20000 OC-group /4096 IC-group strides), then folded
// rounding INT32 biases. Every IC16 block contains kernel-position/IC16
// rows; transpose the DDR ordering into the runtime engine's linear K.
// The caller configures only a free context; enabled is its weight fence.
module p125_runtime_weights #(parameter EARLY_TILES=0, COALESCE_IC4=0, PACKED_PHYSICAL=0)(
 output logic[1:0][7:0]tile_ready,
 input logic clk,rst_n,input logic[1:0]cfg_valid,output logic[1:0]cfg_ready,
 input logic[1:0][31:0]cfg_weight,cfg_bias,
 input logic[1:0][15:0]cfg_k,cfg_cin,input logic[1:0][8:0]cfg_cout,
 input logic[1:0][3:0]cfg_kernel,
 output logic[1:0]enabled,w_valid,bias_valid,
 output logic[1:0][1:0]w_part_mask,
 output logic[1:0][13:0]w_addr,output logic[1:0][255:0]w_data,
 output logic[1:0][7:0]bias_addr,output logic[1:0][31:0]bias_data,
 output logic protocol_error,output logic[1:0][31:0]loaded_bytes,
 output logic[2:0]rd_blocks,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 generate if(PACKED_PHYSICAL==0)begin:legacy_layout

 logic[1:0]pending;logic busy,owner,prefer,isbias,command_active,read_finished;
 logic[1:0][31:0]weight,bias;logic[1:0][15:0]ksize,cin;logic[1:0][8:0]cout;
 logic[1:0][15:0]block_bytes;
 // Address invariant (mod2^14): pair_base=(group_index>>1)*K,
 // row_base=(index>>4)*Cin+16*ic_group. No read/DDR stage changes.
 logic[13:0]weight_pair_base,weight_row_base;
 always_ff@(posedge clk)begin
  if(!rst_n)begin weight_pair_base<=0;weight_row_base<=0;end
  else begin
   if(!busy&&pending!=0)begin weight_pair_base<=0;weight_row_base<=0;end
   if(rd_cmd&&rd_cmd_ready)weight_row_base<=14'(ic_group<<4);
   if(rd_valid&&rd_ready&&!isbias)begin
    if(index==block_bytes[owner]/16-1&&command_blocks_left>1)
     weight_row_base<=14'((ic_group+16'd1)<<4);
    else if(index==16'hffff)weight_row_base<=14'(ic_group<<4);
    else if(index[3:0]==15)weight_row_base<=weight_row_base+14'(cin[owner]);
   end
   if(busy&&command_active&&read_finished&&bleft==0)begin
    if(isbias&&EARLY_TILES!=0)weight_pair_base<=0;
    else if(!isbias&&ic_group+1==cin[owner]/16&&group_index+1!=cout[owner]/16)begin
     if(group_index==31)weight_pair_base<=0;
     else if(group_index[0])weight_pair_base<=weight_pair_base+14'(ksize[owner]);
    end
   end
  end
 end
 logic[15:0]ic_group;logic[2:0]command_blocks_left;
 logic[4:0]group_index;logic[15:0]index;logic[7:0]bindex;
 logic[127:0]bshift;logic[2:0]bleft;
 // Bias validity/count retains reset; payload is overwritten before first use.
 always_ff@(posedge clk)begin
  if(bleft!=0)bshift<=bshift>>32;
  if(rd_valid&&rd_ready&&isbias)bshift<=rd_data;
`ifndef SYNTHESIS
  if(!rst_n&&$test$plusargs("POISON_RESET"))
   bshift<={16{$test$plusargs("POISON_ALT")?8'h3c:8'ha5}};
`endif
 end

`ifndef SYNTHESIS
 logic p202_bias_initialized=0;
 integer p202_bias_reads=0;
 always_ff@(posedge clk)begin
  if(!rst_n||(!busy&&pending!=0))p202_bias_initialized<=0;
  else begin
   if(rd_valid&&rd_ready&&isbias)p202_bias_initialized<=1;
   if(bleft!=0)begin
    if(!p202_bias_initialized)$fatal(1,"P202_UNINITIALIZED_BIAS");
    p202_bias_reads++;
   end
  end
 end
`endif

 assign cfg_ready[0]=!pending[0]&&!(busy&&owner==0);
 assign cfg_ready[1]=!pending[1]&&!(busy&&owner==1);
 assign rd_cmd=busy&&!command_active;
 assign rd_addr=isbias?bias[owner]:weight[owner]+32'(group_index)*32'h20000+32'(ic_group)*4096;
 assign rd_bytes=isbias?16'(cout[owner])*4:block_bytes[owner];
 wire[15:0]remaining_ic_groups=(cin[owner]>>4)-ic_group;
 assign rd_blocks=(!isbias&&COALESCE_IC4!=0)?
  (remaining_ic_groups>=4?3'd4:3'(remaining_ic_groups)):3'd1;
 assign rd_ready=busy&&command_active&&(!isbias||bleft==0);
 always_comb begin
  w_valid=0;bias_valid=0;w_addr=0;w_data=0;w_part_mask=0;bias_addr=0;bias_data=0;
  if(rd_valid&&rd_ready&&!isbias)begin
   w_valid[owner]=1;w_addr[owner]=14'(weight_pair_base+weight_row_base+14'(index[3:0]));
   w_data[owner]=group_index[0]?{rd_data,128'd0}:{128'd0,rd_data};
   w_part_mask[owner]=group_index[0]?2'b10:2'b01;
  end
  if(bleft!=0)begin bias_valid[owner]=1;bias_addr[owner]=bindex;bias_data[owner]=bshift[31:0];end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pending<=0;busy<=0;owner<=0;prefer<=0;isbias<=0;command_active<=0;read_finished<=0;
   command_blocks_left<=1;tile_ready<=0;enabled<=0;weight<=0;bias<=0;ksize<=0;cin<=0;cout<=0;block_bytes<=0;group_index<=0;ic_group<=0;index<=0;bindex<=0;bleft<=0;
   protocol_error<=0;loaded_bytes<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   for(integer f=0;f<2;f++)if(cfg_valid[f]&&cfg_ready[f])begin
    if(cfg_k[f]==0||cfg_k[f]>4095||cfg_cin[f]==0||cfg_cin[f][3:0]!=0||
       (cfg_kernel[f]!=1&&cfg_kernel[f]!=3)||cfg_k[f]!=(cfg_kernel[f]==3?cfg_cin[f]*9:cfg_cin[f])||
       cfg_cout[f]==0||cfg_cout[f][3:0]!=0||cfg_cout[f]>256)protocol_error<=1;
    pending[f]<=1;tile_ready[f]<=0;enabled[f]<=0;weight[f]<=cfg_weight[f];bias[f]<=cfg_bias[f];ksize[f]<=cfg_k[f];cin[f]<=cfg_cin[f];cout[f]<=cfg_cout[f];loaded_bytes[f]<=0;
    block_bytes[f]<=cfg_kernel[f]==3?16'd2304:16'd256;
   end
   if(!busy&&pending!=0)begin
    owner<=pending[prefer]?prefer:!prefer;pending[pending[prefer]?prefer:!prefer]<=0;
    busy<=1;group_index<=0;ic_group<=0;isbias<=EARLY_TILES!=0;command_active<=0;read_finished<=0;index<=0;bindex<=0;bleft<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin command_active<=1;read_finished<=0;index<=0;command_blocks_left<=rd_blocks;end
   if(bleft!=0)begin bleft<=bleft-1;bindex<=bindex+1;end
   if(rd_valid&&rd_ready)begin
    if(rd_keep!=16'hffff||rd_last!=((index==rd_bytes/16-1)&&(isbias||command_blocks_left==1)))protocol_error<=1;
    if(!isbias&&index==block_bytes[owner]/16-1&&command_blocks_left>1)begin
     index<=0;ic_group<=ic_group+1;command_blocks_left<=command_blocks_left-1;
    end else index<=index+1;
    loaded_bytes[owner]<=loaded_bytes[owner]+16;
    if(isbias)begin bleft<=4;end
    if(rd_last)read_finished<=1;
   end
   if(busy&&command_active&&read_finished&&bleft==0)begin
    command_active<=0;read_finished<=0;
    if(isbias)begin
     if(EARLY_TILES!=0)begin isbias<=0;group_index<=0;ic_group<=0;end
     else begin enabled[owner]<=1;busy<=0;prefer<=!owner;end
    end
    else if(ic_group+1==cin[owner]/16)begin
     // All K rows for both OC16 halves (or the legal N16 tail)
     // have reached the physical B banks. Bias was drained first.
     if(EARLY_TILES!=0&&(group_index[0]||group_index+1==cout[owner]/16))
      tile_ready[owner][group_index[3:1]]<=1;
     ic_group<=0;
     if(group_index+1==cout[owner]/16)begin
      if(EARLY_TILES!=0)begin enabled[owner]<=1;busy<=0;prefer<=!owner;end
      else begin isbias<=1;bindex<=0;end
     end
     else group_index<=group_index+1;
    end else ic_group<=ic_group+1;
   end
  end
 end

 end else begin:packed_layout
 // Each OC32 pair occupies its original two-OC16 DDR reservation.
 // Offline data alternates low/high halves of each physical B word.
 logic[1:0]pending;
 logic busy,owner,prefer,isbias,command_active,read_finished;
 logic[1:0][31:0]weight,bias;
 logic[1:0][11:0]ksize;
 logic[1:0][8:0]cout;
 logic[2:0]pair_id;
 logic[14:0]write_pointer;
 wire half=write_pointer[0];
 wire[13:0]word_cursor=write_pointer[14:1];
 logic[31:0]read_cursor;
 logic[12:0]pair_remaining;
 logic[11:0]command_left;
 logic[7:0]bindex;
 logic[127:0]bshift;
 logic[2:0]bleft;
 // Bias validity/count retains reset; payload is overwritten before first use.
 always_ff@(posedge clk)begin
  if(bleft!=0)bshift<=bshift>>32;
  if(rd_valid&&rd_ready&&isbias)bshift<=rd_data;
`ifndef SYNTHESIS
  if(!rst_n&&$test$plusargs("POISON_RESET"))
   bshift<={16{$test$plusargs("POISON_ALT")?8'h3c:8'ha5}};
`endif
 end

`ifndef SYNTHESIS
 logic p202_bias_initialized=0;
 integer p202_bias_reads=0;
 always_ff@(posedge clk)begin
  if(!rst_n||(!busy&&pending!=0))p202_bias_initialized<=0;
  else begin
   if(rd_valid&&rd_ready&&isbias)p202_bias_initialized<=1;
   if(bleft!=0)begin
    if(!p202_bias_initialized)$fatal(1,"P202_UNINITIALIZED_BIAS");
    p202_bias_reads++;
   end
  end
 end
`endif

 wire next_owner=pending[prefer]?prefer:!prefer;
 wire tail_half=cout[owner][4]&&{1'b0,pair_id}==cout[owner][8:5];
 function automatic[15:0]pair_beats(input[15:0]k,input[8:0]channels,input[2:0]pair_number);
  return channels[4]&&{1'b0,pair_number}==channels[8:5]?k:16'(k<<1);
 endfunction
 assign cfg_ready[0]=!pending[0]&&!(busy&&owner==0);
 assign cfg_ready[1]=!pending[1]&&!(busy&&owner==1);
 assign rd_cmd=busy&&!command_active;
 assign rd_addr=isbias?bias[owner]:read_cursor;
 assign rd_bytes=isbias?16'(cout[owner])*4:
                 pair_remaining>16'd4095 ? 16'hfff0 : 16'(pair_remaining<<4);
 assign rd_blocks=3'd1;
 assign rd_ready=busy&&command_active&&(!isbias||bleft==0);
 for(genvar f=0;f<2;f++)begin:weight_data_ports
  assign w_data[f][127:0]=rd_data;
  assign w_data[f][255:128]=rd_data;
 end
 always_comb begin
  w_valid=0;bias_valid=0;w_addr={word_cursor,word_cursor};w_part_mask=0;bias_addr=0;bias_data=0;
  if(rd_valid&&rd_ready&&!isbias)begin
   w_valid[owner]=1;
   w_part_mask[owner]=half?2'b10:2'b01;
  end
  if(bleft!=0)begin bias_valid[owner]=1;bias_addr[owner]=bindex;bias_data[owner]=bshift[31:0];end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   pending<=0;busy<=0;owner<=0;prefer<=0;isbias<=0;command_active<=0;read_finished<=0;
   weight<=0;bias<=0;ksize<=0;cout<=0;pair_id<=0;write_pointer<=0;read_cursor<=0;
   pair_remaining<=0;command_left<=0;bindex<=0;bleft<=0;
   protocol_error<=0;loaded_bytes<=0;tile_ready<=0;enabled<=0;
  end else begin
   if(rd_error)protocol_error<=1;
   for(integer f=0;f<2;f++)if(cfg_valid[f]&&cfg_ready[f])begin
    if(cfg_k[f]==0||cfg_k[f]>4095||cfg_cin[f]==0||cfg_cin[f][3:0]!=0||
       (cfg_kernel[f]!=1&&cfg_kernel[f]!=3)||cfg_k[f]!=(cfg_kernel[f]==3?cfg_cin[f]*9:cfg_cin[f])||
       cfg_cout[f]==0||cfg_cout[f][3:0]!=0||cfg_cout[f]>256)protocol_error<=1;
    pending[f]<=1;tile_ready[f]<=0;enabled[f]<=0;
    weight[f]<=cfg_weight[f];bias[f]<=cfg_bias[f];ksize[f]<=cfg_k[f];cout[f]<=cfg_cout[f];loaded_bytes[f]<=0;
   end
   if(!busy&&pending!=0)begin
    owner<=next_owner;pending[next_owner]<=0;busy<=1;pair_id<=0;write_pointer<=0;
    read_cursor<=weight[next_owner];pair_remaining<=pair_beats(ksize[next_owner],cout[next_owner],3'd0);
    isbias<=EARLY_TILES!=0;command_active<=0;read_finished<=0;bindex<=0;bleft<=0;
   end
   if(rd_cmd&&rd_cmd_ready)begin
    command_active<=1;read_finished<=0;command_left<=rd_bytes[15:4];
   end
   if(bleft!=0)begin bleft<=bleft-1;bindex<=bindex+1;end
   if(rd_valid&&rd_ready)begin
    if(rd_keep!=16'hffff||rd_last!=(command_left==1))protocol_error<=1;
    command_left<=command_left-1;loaded_bytes[owner]<=loaded_bytes[owner]+16;
    if(isbias)begin bleft<=4;end
    else begin
     read_cursor<=read_cursor+32'd16;pair_remaining<=pair_remaining-1;
     write_pointer<=write_pointer+(tail_half?15'd2:15'd1);
    end
    if(rd_last)read_finished<=1;
   end
   if(busy&&command_active&&read_finished&&bleft==0)begin
    command_active<=0;read_finished<=0;
    if(isbias)begin
     if(EARLY_TILES!=0)begin
      isbias<=0;pair_id<=0;write_pointer<=0;
      read_cursor<=weight[owner];pair_remaining<=pair_beats(ksize[owner],cout[owner],3'd0);
     end else begin enabled[owner]<=1;busy<=0;prefer<=!owner;end
    end else if(pair_remaining==0)begin
     if(EARLY_TILES!=0)tile_ready[owner][pair_id]<=1;
     if(({2'b0,pair_id}+5'd1)==(({1'b0,cout[owner]}+10'd31)>>5))begin
      if(EARLY_TILES!=0)begin enabled[owner]<=1;busy<=0;prefer<=!owner;end
      else begin isbias<=1;bindex<=0;end
     end else begin
      pair_id<=pair_id+1;
      if(PACKED_PHYSICAL==1)read_cursor<=weight[owner]+(({29'd0,pair_id}+32'd1)<<18);
      pair_remaining<=pair_beats(ksize[owner],cout[owner],pair_id+3'd1);
     end
    end
   end
  end
 end

 end endgenerate
endmodule
