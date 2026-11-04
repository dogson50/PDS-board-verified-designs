// One physical four-bank row store serves both DDR B16 intake and spatial
// window/raster reads. There is no separate TILE4-to-raster stripe memory.
// A whole four-row DDR block is reserved before issuing any of its bursts;
// readers see it only after every channel group has arrived. Thus one 1R1W
// port per bank suffices, with no read/write alias and no read-during-write
// primitive semantics dependency. Upsample reuses this store in raster mode.
module p125_graph74_ddr_view4 #(
 parameter MAX_ROW_WORDS=640,RING=12,EXTERNAL_ADDRESS_PREP=0,EXTERNAL_SEGMENT_PREP=0,EXTERNAL_PIXEL_PREP=0,EXTERNAL_ROW_PREP=0,
 localparam DEPTH=RING*MAX_ROW_WORDS/4,AW=$clog2(DEPTH)
)(
 output logic[3:0]feature_we,feature_re,
 output logic[3:0][10:0]feature_wa,feature_ra,
 output logic[3:0][127:0]feature_wd,input logic[3:0][127:0]feature_rd,
 input logic clk,rst_n,start,output logic ready,busy,done,
 input logic[15:0]cfg_h,cfg_w,cfg_cin,input logic[3:0]cfg_kernel,
 input logic[1:0]cfg_stride,input logic[7:0]cfg_epoch,input logic cfg_raster,input logic cfg_mesh64,
 input logic[31:0]cfg_prepared_pixels,cfg_prepared_row_words,
 input logic[31:0]cfg_prepared_group_bytes,
  input logic[2:0]cfg_segments,input logic[3:0][31:0]cfg_base,
 input logic[3:0][31:0]cfg_block_stride,
 input logic[3:0][15:0]cfg_fragment_bytes,input logic[15:0]cfg_band_bytes,
 input logic[10:0]cfg_native_reverse_step,input logic[1:0]cfg_native_pattern,
 input logic[1:0]cfg_single_span,
 input logic[3:0][15:0]cfg_offset,input logic[3:0][17:0]cfg_segment_end_i,
 output logic m_valid,input logic m_ready,output logic[511:0]m_data,
 output logic[15:0]m_tile,m_group,output logic[6:0]m_row,m_count,
 output logic[63:0]m_raster_tag,output logic m_last,
 output logic protocol_error,output logic[31:0]output_words,source_bytes,
 input logic[255:0]rd256_data,input logic[31:0]rd256_keep,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
`ifndef SYNTHESIS
 initial if(RING!=12)$fatal(1,"DDR view ring requires three four-row slots");
`endif
`ifndef SYNTHESIS
 wire p203_fault_data=$test$plusargs("FAULT_DATA");
 wire p203_fault_control=$test$plusargs("FAULT_CONTROL");
`else
 wire p203_fault_data=1'b0,p203_fault_control=1'b0;
`endif
 wire[17:0]cfg_total_count=cfg_segment_end_i[3];
 // One common width/group product; the capacity check needs no second multiplier.
 wire[31:0]cfg_row_words=EXTERNAL_ROW_PREP?cfg_prepared_row_words:32'(cfg_w)*32'(cfg_cin>>4);
 // Independent sticky causes retain the original error edge and reset.
 logic[6:0]sticky_errors;
 assign protocol_error=|sticky_errors;
 logic[15:0]height,width,groups,oh,ow,row_bank_words;
 logic stride2,raster_mode,mesh64;logic[3:0]kernel;logic[7:0]epoch;
 logic[2:0]segments;
 logic[3:0][15:0]offset;
 logic[31:0]group_bytes;
 logic[15:0]load_y,load_group,load_index,free_before,tile_id,base_y,base_x,ex_y,ex_x,cg;
 logic[3:0][31:0]block_stride;
 logic[3:0][15:0]fragment_bytes;
 logic[15:0]band_bytes,response_index,command_words,block_pixel,block_x,write_x;
 logic[1:0]block_row,write_local_y;
 logic single_span,source_bands;logic[15:0]segment_group_first;
 (* syn_keep=1 *)wire[25:0]cfg_row_half_0=(cfg_cin[4]?(26'(cfg_w)<<0):26'd0)+(cfg_cin[5]?(26'(cfg_w)<<1):26'd0)+(cfg_cin[6]?(26'(cfg_w)<<2):26'd0)+(cfg_cin[7]?(26'(cfg_w)<<3):26'd0)+(cfg_cin[8]?(26'(cfg_w)<<4):26'd0)+(cfg_cin[9]?(26'(cfg_w)<<5):26'd0);
 (* syn_keep=1 *)wire[25:0]cfg_row_half_1=(cfg_cin[10]?(26'(cfg_w)<<6):26'd0)+(cfg_cin[11]?(26'(cfg_w)<<7):26'd0)+(cfg_cin[12]?(26'(cfg_w)<<8):26'd0)+(cfg_cin[13]?(26'(cfg_w)<<9):26'd0)+(cfg_cin[14]?(26'(cfg_w)<<10):26'd0)+(cfg_cin[15]?(26'(cfg_w)<<11):26'd0);
 wire[31:0]cfg_exact_band_bytes=32'(cfg_row_half_0+cfg_row_half_1)<<6;
 wire block_end=block_pixel+16'd16==16'(width<<2);
 wire group_end=load_group==groups-1;
 wire segment_group_end={2'd0,load_group}+18'd1==segment_end[current_segment];
 wire last_source={1'b0,current_segment}+3'd1==segments;
 wire advance_block=source_bands?segment_group_end:group_end;
 wire pixel_end=load_index==(piece_mode?16'd14:16'd15);
 wire[16:0]next_block_x={1'b0,block_x}+17'd16;
 wire[15:0]following_block_x=next_block_x>={1'b0,width}?16'(next_block_x-width):16'(next_block_x);
 wire[1:0]following_block_row=block_row+2'(next_block_x>={1'b0,width});
 logic command_active;logic[1:0]load_slot,slot_count;
 logic[31:0]pixels,tile_pixel;logic[6:0]row;
 (* syn_preserve=1 *) logic[3:0]ky,kx;logic exhausted;
 (* syn_keep=1 *) wire[7:0]kernel_row_lo=(ky[0]?8'(kernel):8'd0)+(ky[1]?(8'(kernel)<<1):8'd0);
 (* syn_keep=1 *) wire[7:0]kernel_row_hi=(ky[2]?(8'(kernel)<<2):8'd0)+(ky[3]?(8'(kernel)<<3):8'd0);
 (* syn_keep=1 *) wire[7:0]kernel_row_product=kernel_row_lo+kernel_row_hi;
 // Terminal predicates follow the original accepted iterator updates.
 // Preserve the original widened comparisons, including zero-size inputs.
 logic at_group_end,at_kx_end,at_ky_end;
 always_ff@(posedge clk)begin
  if(!rst_n)begin at_group_end<=0;at_kx_end<=0;at_ky_end<=0;end
  else if(start&&ready)begin
   at_group_end<=(cfg_cin>>4)==1;
   at_kx_end<=cfg_kernel==1;at_ky_end<=cfg_kernel==1;
  end else if(issue)begin
   at_group_end<=at_group_end?(groups==1):(16'(cg+16'd1)==groups-1);
   if(at_group_end)begin
    at_kx_end<=at_kx_end?(kernel==1):(4'(kx+4'd1)==kernel-1);
    if(at_kx_end)at_ky_end<=at_ky_end?(kernel==1):(4'(ky+4'd1)==kernel-1);
   end
  end
 end
 // Read coordinates advance only with the accepted iterator. The physical
 // ring row is independent of the DDR producer's moving publication frontier.
 // Both are held through arbitrary response or downstream backpressure.
 logic signed[17:0]input_y;
 (* syn_keep=1 *) wire signed[17:0]input_y_inc=input_y+18'sd1;
 (* syn_keep=1 *) wire signed[17:0]input_y_rewind=input_y-18'(kernel-1);
 (* syn_keep=1 *) wire signed[17:0]input_y_step=input_y+18'(stride2?2:1)-18'(kernel-1);
 logic signed[17:0]lane_x[0:3];
 (* syn_keep=1 *) wire signed[17:0]lane_x_inc[0:3],lane_x_rewind[0:3],lane_x_step[0:3];
 // Modular addition permits the common origin before lane offsets.
 // Prepare the following x origin on the same edge as ex_x, before its live product.
 logic[17:0]lane_step_origin;
 always_ff@(posedge clk)begin
  if(!rst_n)lane_step_origin<=18'd4;
  else if(start&&ready)lane_step_origin<=18'(32'(cfg_raster?1:4)<<(cfg_stride==2))-18'(cfg_kernel>>1);
  else if(issue&&at_group_end&&at_kx_end&&at_ky_end)
   lane_step_origin<=18'((32'(column_following_x)+32'(step))<<stride2)-18'(kernel>>1);
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&lane_step_origin!==
     (18'((32'(ex_x)+32'(step))<<stride2)-18'(kernel>>1)))
  $fatal(1,"P118_STEP_ORIGIN_ALIGNMENT");
`endif
 for(genvar l=0;l<4;l++)begin:prepared_lane_math
  assign lane_x_inc[l]=lane_x[l]+18'sd1;
  assign lane_x_rewind[l]=lane_x[l]-18'(kernel-1);
  assign lane_x_step[l]=lane_step_origin+18'(l<<stride2);
 end
 // The column product tracks exactly the same accepted x-coordinate
 // edge. RAM requests retain their original cycle; no extra read stage.
 (* syn_preserve=1 *)logic[AW-1:0]lane_column[0:3];
 function automatic[AW-1:0]column_product(input signed[17:0]x,input st2,input[15:0]g);
  integer xx;
  logic[AW-1:0]coefficient;
  begin
   xx=int'(x);
   // Only the low AW product bits are observable. The shifted term
   // has bit zero clear, so the parity term is a disjoint OR.
   coefficient=st2?AW'(xx>>3):AW'(xx>>2);
   if(st2)coefficient=(coefficient<<1)|AW'(x[0]);
   if(AW<=32)column_product=coefficient*AW'(g);
   else column_product=AW'((((xx>>(2+int'(st2)))<<st2)+(st2?(xx&1):0))*int'(g));
  end
 endfunction
 // The initial x is in[-7,6] for every4-bit kernel and lane0..3.
 // Its column coefficient is exactly one of{-2,-1,0,1}; no multiplier
 // or configuration mux is needed in the live column-product operand.
 function automatic[AW-1:0]initial_column(input[1:0]lane,input[3:0]k,input st2,input[15:0]g);
  logic signed[4:0]x;logic[AW-1:0]gg;
  begin
   x=5'(lane<<st2)-5'(k>>1);gg=AW'(g);
   if(st2)initial_column=x[4]?(x[0]?-gg:-(gg<<1)):(x[0]?gg:AW'(0));
   else initial_column=x[4]?(x[2]?-gg:-(gg<<1)):AW'(0);
  end
 endfunction
 // ex_x and its wrap predicate advance together. Explicit16-bit sums
 // preserve the original comparison's wrap behavior, including tiny widths.
 logic column_wrap;
 wire[15:0]column_x_step=ex_x+16'(step);
 wire[15:0]column_following_x=column_wrap?16'd0:column_x_step;
 wire[15:0]column_following_step=column_following_x+16'(step);
 always_ff@(posedge clk)begin
  if(!rst_n)column_wrap<=1;
  else if(start&&ready)column_wrap<=16'(cfg_raster?1:4)>=(cfg_w>>(cfg_stride==2));
  else if(issue&&at_group_end&&at_kx_end&&at_ky_end)column_wrap<=column_following_step>=ow;
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&column_wrap!==(ex_x+step>=ow))
  $fatal(1,"COLUMN_WRAP_ALIGNMENT_MISMATCH");
`endif
 // Consecutive lane coordinates differ by stride, modulo 2^18.
 // The discarded wrap changes the coefficient by 2^16, invisible for AW<=16.
 function automatic[AW-1:0]column_offset(input signed[17:0]origin,input[1:0]distance,input st2,input[15:0]g);
  logic carry;
  begin
   carry=st2?({1'b0,origin[2:0]}+4'(distance<<1)>=4'd8):
             ({1'b0,origin[1:0]}+3'(distance)>=3'd4);
   column_offset=carry?(st2?(AW'(g)<<1):AW'(g)):AW'(0);
  end
 endfunction
 wire signed[17:0]column_origin_0=!at_kx_end?lane_x_inc[0]:
   !at_ky_end?lane_x_rewind[0]:lane_x_step[0];
 wire[AW-1:0]column_product_0=column_product(column_origin_0,stride2,groups);
 for(genvar l=0;l<4;l++)begin:prepared_column
  wire signed[17:0]next_x=!at_kx_end?lane_x_inc[l]:
   !at_ky_end?lane_x_rewind[l]:lane_x_step[l];
  always_ff@(posedge clk)begin
   if(!rst_n)lane_column[l]<=0;
   else if(start&&ready)lane_column[l]<=initial_column(2'(l),cfg_kernel,cfg_stride==2,cfg_cin>>4);
   else if(issue&&at_group_end)begin
    if(at_kx_end&&at_ky_end&&column_wrap)lane_column[l]<=initial_column(2'(l),kernel,stride2,groups);
    else lane_column[l]<=AW<=16?column_product_0+column_offset(column_origin_0,2'(l),stride2,groups):column_product(next_x,stride2,groups);
   end
  end
`ifndef SYNTHESIS
  always_ff@(posedge clk)if(rst_n&&lane_column[l]!==column_product(lane_x[l],stride2,groups))
   $fatal(1,"COLUMN_ALIGNMENT_MISMATCH lane=%0d",l);
`endif
 end
 logic[3:0]ring_y;
 // Keep only the invariant pitch; the four-bit row product is exact.
 (* syn_preserve=1 *) logic[AW-1:0]row_pitch;
 always_ff@(posedge clk)begin
  if(!rst_n)row_pitch<=0;
  else if(start&&ready)row_pitch<=AW'(cfg_row_words>>2);
 end
 function automatic[AW-1:0]row_base(input[3:0]r);
  return (r[0]?row_pitch:AW'(0))+(r[1]?(row_pitch<<1):AW'(0))+
         (r[2]?(row_pitch<<2):AW'(0))+(r[3]?(row_pitch<<3):AW'(0));
 endfunction
 wire[AW-1:0]read_row_base=row_base(ring_y);
 wire[AW-1:0]read_group_base=read_row_base+AW'(cg);
 function automatic[3:0]ring_step(input[3:0]r,input signed[2:0]delta,input[1:0]slots);
  logic signed[5:0]n,limit;
  begin
   limit=slots==2?6'sd8:6'sd12;
   n=$signed({2'b0,r})+6'(delta);
   if(n<0)n=n+limit;
   else if(n>=limit)n=n-limit;
   ring_step=4'(n);
  end
 endfunction
 (* syn_keep=1 *) wire[3:0]ring_inc=ring_step(ring_y,3'sd1,slot_count);
 (* syn_keep=1 *) wire[3:0]ring_rewind=ring_step(ring_y,-3'(kernel-1),slot_count);
 (* syn_keep=1 *) wire[3:0]ring_advance=ring_step(ring_y,3'(stride2?2:1)-3'(kernel-1),slot_count);
 wire[6:0]mesh_m=mesh64?7'd64:7'd32;
 // Count is constant within a tile. Every supported output image has at
 // least100 pixels (h,w>=20, stride<=2), so the first tile is always full.
 // Later counts advance only with the existing last issued tile request.
 logic[6:0]cur_m;
 logic[3:0]piece_row_live;
 always_ff@(posedge clk)begin
  if(!rst_n)piece_row_live<=0;
  else if(start&&ready)piece_row_live<=cfg_raster?4'b0001:4'b1111;
  else if(issue&&at_group_end&&at_kx_end&&at_ky_end)begin
   if(row+step>=cur_m)begin
    for(integer l=0;l<4;l++)piece_row_live[l]<=l<int'(raster_mode?7'd1:(remaining_after_tile>=mesh_m?mesh_m:7'(remaining_after_tile)));
   end else begin
    for(integer l=0;l<4;l++)piece_row_live[l]<=int'(7'(row+step))+l<int'(cur_m);
   end
  end
 end
 wire[31:0]tile_after=tile_pixel+32'(cur_m);
 wire[31:0]remaining_after_tile=pixels-tile_after;
 wire[6:0]step=raster_mode?7'd1:7'd4;
 integer iy[0:3],ix[0:3],read_slot[0:3],block_distance[0:3],ymax,next_min,end_y,end_x,next_y,next_x,pad_size;
 logic[1:0]rb[0:3],rb_q[0:3];logic[AW-1:0]ra[0:3];logic[3:0]pad,pad_q;
 always_comb begin
  pad_size=int'(kernel>>1);
  end_y=int'(base_y);end_x=int'(base_x)+int'(cur_m)-1;
  next_y=int'(base_y);next_x=int'(base_x)+int'(cur_m);
  for(integer n=0;n<2;n++)begin
   if(end_x>=int'(ow))begin end_x=end_x-int'(ow);end_y=end_y+1;end
   if(next_x>=int'(ow))begin next_x=next_x-int'(ow);next_y=next_y+1;end
  end
  ymax=(end_y<<stride2)+pad_size;if(ymax>=int'(height))ymax=int'(height)-1;
  next_min=(next_y<<stride2)-pad_size;if(next_min<0)next_min=0;if(next_min>int'(height))next_min=int'(height);
  for(integer l=0;l<4;l++)begin
   iy[l]=int'(input_y);
   ix[l]=int'(lane_x[l]);
   pad[l]=!piece_row_live[l]||iy[l]<0||iy[l]>=int'(height)||ix[l]<0||ix[l]>=int'(width);
   rb[l]=pad[l]?2'(l):2'(ix[l]>>stride2);
   // load_slot points to the next unpublished block. Any visible row is
   // in one of the preceding three blocks. This bounded relative mapping
   // needs one subtraction, and never synthesizes a signed %12 operator.
   block_distance[l]=int'(load_y>>2)-(iy[l]>>2);
   read_slot[l]=int'(load_slot)+int'(slot_count)-block_distance[l];
   if(read_slot[l]>=int'(slot_count))read_slot[l]=read_slot[l]-int'(slot_count);
   ra[l]=pad[l]?0:AW'(read_group_base+lane_column[l]);
  end
 end
  // ARCH60: configuration is sampled on the original Window start edge.
  // The production Job prepares group bytes on its existing earlier start edge.
  // No preparation-valid wait or additional first-command cycle is introduced.
  wire[31:0]cfg_group_stride=EXTERNAL_ADDRESS_PREP?cfg_prepared_group_bytes:
                                    32'(cfg_h)*32'(cfg_w)*32'd16;
  logic[3:0][17:0]segment_end;
  logic[3:0][31:0]segment_head;
  logic[31:0]rd_cursor,row_offset,row_step,wrap_step;
  logic[1:0]current_segment,first_segment;
  logic[15:0]physical_group;
  logic found,first_found;
  logic[3:0][17:0]cfg_segment_end;
  logic[3:0][31:0]cfg_segment_head;
  logic[1:0]cfg_first_segment,next_segment;
  logic cfg_first_found,next_found;
  wire[15:0]next_load_group=load_group+16'd1;
  always_comb begin
   cfg_first_segment=0;cfg_first_found=0;
   for(integer i=0;i<4;i++)begin
    cfg_segment_end[i]=cfg_segment_end_i[i];
    cfg_segment_head[i]=EXTERNAL_SEGMENT_PREP?cfg_base[i]:cfg_base[i]+32'(cfg_offset[i])*cfg_group_stride;
    if(i<cfg_segments&&!cfg_first_found&&cfg_segment_end_i[i]!=(i==0?18'd0:cfg_segment_end_i[i-1]))begin
     cfg_first_found=1;cfg_first_segment=2'(i);
    end
   end
   next_segment=0;next_found=0;
   for(integer i=0;i<4;i++)begin
    if(i<segments&&!next_found&&18'(next_load_group)<segment_end[i])begin
     next_segment=2'(i);next_found=1;
    end
   end
  end
 assign ready=!busy;
 // Reserve the entire TILE4 block, not just the next arriving row. The
 // load_y watermark is published only at the last group's final response.
 assign rd_cmd=busy&&load_y<height&&32'(load_y)+4<=32'(free_before)+32'(slot_count)*4&&!command_active;
 assign rd_addr=rd_cursor^32'(p203_fault_control);
 assign rd_bytes=source_bands?16'(block_stride[current_segment]):single_span?band_bytes:fragment_bytes[current_segment];
 assign rd_ready=busy&&command_active;
 wire put=rd_valid&&rd_ready;
 wire[15:0]write_y=load_y+16'(write_local_y);
 // CPU-compiled bank-native progression; no coordinate product feeds writes.
 logic[1:0]native_pattern;
 logic[2:0]native_phase,native_phase_next;
 logic[AW-1:0]native_reverse_step,native_slot_step;
 logic[AW-1:0]native_address,native_group_origin,native_block_origin,native_slot_origin;
 logic[AW-1:0]native_address_next,native_group_next,native_block_next,native_slot_next;
 wire native_reverse=native_phase[0]&&native_phase!=3'd7;
 wire native_increment=native_pattern==2?native_phase[1:0]==2'd2:native_phase[1:0]==2'd3;
 wire[AW-1:0]native_delta=native_pattern==1?
   (native_reverse?native_reverse_step:AW'(groups)):(native_increment?AW'(groups):AW'(0));
 always_comb begin
  native_slot_next=native_slot_origin;native_block_next=native_block_origin;
  native_group_next=native_group_origin;
  native_address_next=native_address+native_delta;
  native_phase_next=native_phase+(native_pattern==2?3'd2:3'd1);
  if(pixel_end)begin
   native_phase_next=0;
   if(advance_block)begin
    if(block_end)begin
     if(!source_bands||last_source)
      native_slot_next=load_slot==slot_count-1?AW'(0):native_slot_origin+native_slot_step;
     native_block_next=native_slot_next;
    end else native_block_next=native_block_origin+(AW'(groups)<<2);
    native_group_next=native_block_next+(source_bands?AW'(segment_group_first):AW'(0));
   end else native_group_next=native_group_origin+AW'(1);
   native_address_next=native_group_next;
  end
  if(rd_last&&source_bands)begin
   native_block_next=native_slot_next;
   native_group_next=native_slot_next+(last_source?AW'(0):AW'(next_load_group));
   native_address_next=native_group_next;native_phase_next=0;
  end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   native_pattern<=0;native_reverse_step<=0;native_slot_step<=0;
   native_address<=0;native_group_origin<=0;native_block_origin<=0;native_slot_origin<=0;native_phase<=0;
  end else if(start&&ready)begin
   native_pattern<=cfg_native_pattern;native_reverse_step<=AW'(cfg_native_reverse_step);
   native_slot_step<=AW'(cfg_row_words);
   native_address<=0;native_group_origin<=0;native_block_origin<=0;native_slot_origin<=0;native_phase<=0;
  end else if(put)begin
   native_address<=native_address_next;native_group_origin<=native_group_next;
   native_block_origin<=native_block_next;native_slot_origin<=native_slot_next;native_phase<=native_phase_next;
  end
 end
 wire[1:0]wb=native_pattern==1?native_phase[2:1]:native_phase[1:0];
 wire[AW-1:0]wa=native_address;
`ifndef SYNTHESIS
 wire[AW-1:0]native_reference_address=AW'(row_base({load_slot,write_local_y})+
  (((write_x>>(2+int'(stride2)))<<stride2)+(stride2?(write_x&1):0))*groups+load_group);
 always@(posedge clk)if(rst_n&&put&&!protocol_error)begin
  if(native_address!==native_reference_address||wb!==2'(write_x>>stride2))
   $fatal(1,"P180_NATIVE_CURSOR_ALIGNMENT");
 end
`endif
 // 1x1 can use a physically completed channel/quad of the current block.
 // load_index counts completed write edges; equality never publishes the
 // word being written now. The original whole-block rule remains for3x3.
 wire piece_mode=kernel==1&&!stride2&&!raster_mode;
 logic piece_ready;
 logic[3:0]piece_wait_index,piece_active_lane;
 wire[17:0]piece_block_end={2'b0,block_pixel}+18'd16;
 wire[17:0]piece_written_end={2'b0,block_pixel}+{2'b0,load_index};
 wire[17:0]piece_row_offset=(input_y[0]?{2'b0,width}:18'd0)+
   (input_y[1]?{1'b0,width,1'b0}:18'd0);
 wire[17:0]piece_position[0:3];
 for(genvar l=0;l<4;l++)begin:piece_parallel_threshold
  assign piece_position[l]=piece_row_offset+{2'b0,lane_x[l][15:0]};
`ifndef SYNTHESIS
  always@(posedge clk)if(rst_n&&piece_active_lane[l])begin
   if(piece_position[l]!==18'((iy[l]&3)*int'(width)+ix[l]))
    $fatal(1,"P182_POSITION_ALIGNMENT");
   if(piece_wait_index[l]!==(
    ((iy[l]&3)*int'(width)+ix[l])>=int'(block_pixel)+16||
     (((iy[l]&3)*int'(width)+ix[l])>=int'(block_pixel)&&
      (cg>load_group||(cg==load_group&&
       (!command_active||((iy[l]&3)*int'(width)+ix[l])-int'(block_pixel)>=int'(load_index)))))))
    $fatal(1,"P182_THRESHOLD_ALIGNMENT");
  end
`endif
 end
 // A completed B16 block publishes every group; within the current
 // block only already accepted words of the current group are visible.
 always_comb begin
  for(integer l=0;l<4;l++)begin
   piece_active_lane[l]=piece_row_live[l]&&ix[l]>=0&&ix[l]<int'(width);
   // With an active lane, 0<=x<width: position fits in 18 unsigned bits.
   // Compare parallel thresholds instead of subtracting before comparison.
   piece_wait_index[l]=piece_active_lane[l]&&
    (piece_position[l]>=piece_block_end||
     (piece_position[l]>={2'b0,block_pixel}&&
      (cg>load_group||(cg==load_group&&
       (!command_active||piece_position[l]>=piece_written_end)))));
  end
  piece_ready=!(iy[0]>=0&&iy[0]<int'(height)&&iy[0]>=int'(load_y)&&
    (((|piece_active_lane)&&(iy[0]>=int'(load_y)+4||(source_bands&&!last_source)))||(|piece_wait_index)));
 end
 // Compare the three possible tile-end rows in parallel. The original
 // two wrap steps are equivalent to these thresholds for nonnegative x.
 wire[16:0]tile_end_x={1'b0,base_x}+17'(cur_m)-17'd1;
 // Tile geometry changes only at configuration and tile retirement.
 logic wrap_once,wrap_twice;
 wire[6:0]following_m=raster_mode?7'd1:(remaining_after_tile>=mesh_m?mesh_m:7'(remaining_after_tile));
 (* syn_keep=1 *) wire[16:0]following_end_x={1'b0,16'(next_x)}+17'(following_m)-17'd1;
 wire[16:0]initial_end_x=17'(cfg_raster?7'd1:(cfg_mesh64?7'd64:7'd32))-17'd1;
 wire[15:0]initial_ow=cfg_w>>(cfg_stride==2);
 always_ff@(posedge clk)begin
  if(!rst_n)begin wrap_once<=1;wrap_twice<=1;end
  else if(start&&ready)begin
   wrap_once<=initial_end_x>={1'b0,initial_ow};wrap_twice<=initial_end_x>=({1'b0,initial_ow}<<1);
  end else if(issue&&end_tile)begin
   wrap_once<=following_end_x>={1'b0,ow};wrap_twice<=following_end_x>=({1'b0,ow}<<1);
  end
 end
 wire[17:0]tile_y0=({2'b0,base_y}<<stride2)+18'(kernel>>1);
 wire[17:0]tile_y1=tile_y0+(stride2?18'd2:18'd1);
 wire[17:0]tile_y2=tile_y0+(stride2?18'd4:18'd2);
 wire full_rows_ready=load_y>=height ||
   (wrap_twice ? {2'b0,load_y}>tile_y2 :
    wrap_once ? {2'b0,load_y}>tile_y1 : {2'b0,load_y}>tile_y0);
 wire ready_rows=!raster_mode?piece_ready:full_rows_ready;
 wire issue=busy&&!exhausted&&ready_rows&&(!m_valid||m_ready);
 wire end_tile=row+step>=cur_m&&at_ky_end&&at_kx_end&&at_group_end;
 wire[1:0]bank_origin=stride2?lane_x[0][2:1]:lane_x[0][1:0];
 logic[127:0]rq[0:3];logic[AW-1:0]read_addr[0:3];logic[3:0]read_enable;
 for(genvar bank=0;bank<4;bank++)begin:cyclic_read_bank
  wire[1:0]source_lane=2'(bank)-bank_origin;
  assign read_addr[bank]=ra[source_lane];
  assign read_enable[bank]=!pad[source_lane];
 end
 for(genvar b=0;b<4;b++)begin:external_feature_bank
  assign feature_we[b]=put&&(wb==b||(piece_mode&&2'(wb+1'b1)==b));
  assign feature_re[b]=issue&&read_enable[b];
  assign feature_wa[b]=11'(wa);assign feature_ra[b]=11'(read_addr[b]);
  assign feature_wd[b]=piece_mode&&b!=wb?rd256_data[255:128]:rd_data;
  assign rq[b]=feature_rd[b];
 end
 logic[1:0]return_origin;
 logic[3:0]return_pad;
 // Like rb_q, this bundle survives reset. A reset clears pad_q and
 // exposes even the previous padded lane's retained bank choice.
 always_ff@(posedge clk)begin
  if(rst_n&&issue)begin return_origin<=bank_origin;return_pad<=pad;end
 end
 for(genvar l=0;l<4;l++)begin:cyclic_return_bank
  wire[1:0]source_bank=return_pad[l]?2'(l):2'(return_origin+2'(l));
  assign m_data[l*128+:128]=(pad_q[l]?128'd0:rq[source_bank])^128'(p203_fault_data);
 end
 // These job descriptors are overwritten before busy can consume them.
 always_ff@(posedge clk)begin
  if(start&&ready)begin
   block_stride<=cfg_block_stride;fragment_bytes<=cfg_fragment_bytes;
   segment_end<=cfg_segment_end;
  end
`ifndef SYNTHESIS
  if(!rst_n&&$test$plusargs("POISON_RESET"))begin
   block_stride<={16{$test$plusargs("POISON_ALT")?8'h3c:8'ha5}};
   fragment_bytes<={8{$test$plusargs("POISON_ALT")?8'hc3:8'h5a}};
   segment_end<={9{$test$plusargs("POISON_ALT")?8'h69:8'h96}};

  end
`endif
 end

`ifndef SYNTHESIS
 logic p203_descriptor_initialized=0;
 integer p203_live_descriptor_cycles=0;
 always_ff@(posedge clk)begin
  if(!rst_n)p203_descriptor_initialized<=0;
  else begin
   if(start&&ready)p203_descriptor_initialized<=1;
   if(busy)begin
    if(!p203_descriptor_initialized)$fatal(1,"P203_UNINITIALIZED_DESCRIPTOR");
    p203_live_descriptor_cycles++;
   end
  end
 end
`endif
 logic release_q,last_q;logic[15:0]free_q;
 assign m_last=last_q;
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   busy<=0;done<=0;sticky_errors<=0;output_words<=0;source_bytes<=0;m_valid<=0;exhausted<=0;
   height<=0;width<=0;groups<=0;oh<=0;ow<=0;row_bank_words<=0;stride2<=0;raster_mode<=0;mesh64<=0;kernel<=0;epoch<=0;
   segments<=0;offset<=0;group_bytes<=0;
   band_bytes<=0;single_span<=0;source_bands<=0;segment_group_first<=0;
   response_index<=0;command_words<=0;block_pixel<=0;block_x<=0;block_row<=0;
   write_x<=0;write_local_y<=0;
    
`ifndef SYNTHESIS
    if($test$plusargs("POISON_RESET"))segment_head<={16{$test$plusargs("POISON_ALT")?8'hf0:8'h0f}};
`endif
rd_cursor<=0;row_offset<=0;row_step<=0;wrap_step<=0;
    current_segment<=0;first_segment<=0;physical_group<=0;found<=0;first_found<=0;command_active<=0;load_slot<=0;slot_count<=3;
   load_y<=0;load_group<=0;load_index<=0;free_before<=0;tile_id<=0;tile_pixel<=0;pixels<=0;cur_m<=0;
   base_y<=0;base_x<=0;ex_y<=0;ex_x<=0;cg<=0;row<=0;ky<=0;kx<=0;pad_q<=0;input_y<=0;ring_y<=0;
   for(integer l=0;l<4;l++)lane_x[l]<=0;
   release_q<=0;last_q<=0;free_q<=0;m_tile<=0;m_group<=0;m_row<=0;m_count<=0;m_raster_tag<=0;
  end else begin
   if(rd_error)sticky_errors[0]<=1;
   if(start&&ready)begin
    if((cfg_mesh64&&(cfg_raster||cfg_w<40||cfg_cin>128||cfg_kernel!=3||cfg_stride!=1))||cfg_h<20||cfg_w<20||cfg_h[1:0]!=0||cfg_w[1:0]!=0||cfg_cin==0||cfg_cin[3:0]!=0||
       cfg_row_words>32'((MAX_ROW_WORDS*3)/2)||
       (cfg_kernel==3&&cfg_row_words>MAX_ROW_WORDS)||(cfg_kernel!=1&&cfg_kernel!=3)||
       (cfg_stride!=1&&cfg_stride!=2)||(cfg_stride==2&&cfg_w[2:0]!=0)||
       cfg_segments==0||cfg_segments>4||
       cfg_total_count!={6'b0,cfg_cin[15:4]}||
       (cfg_raster&&(cfg_kernel!=1||cfg_stride!=1)))sticky_errors[1]<=1;
    busy<=1;done<=0;output_words<=0;source_bytes<=0;m_valid<=0;exhausted<=0;
    height<=cfg_h;width<=cfg_w;groups<=cfg_cin>>4;slot_count<=cfg_row_words>MAX_ROW_WORDS?2:3;stride2<=cfg_stride==2;raster_mode<=cfg_raster;mesh64<=cfg_mesh64;kernel<=cfg_kernel;epoch<=cfg_epoch;
    segments<=cfg_segments;offset<=cfg_offset;
    
    band_bytes<=cfg_band_bytes;single_span<=cfg_single_span==1;source_bands<=cfg_single_span==2;segment_group_first<=0;
    response_index<=0;command_words<=0;block_pixel<=0;block_x<=0;block_row<=0;
    write_x<=0;write_local_y<=0;
    if(cfg_single_span==1&&(cfg_segments!=1||cfg_offset[0]!=0||
       cfg_block_stride[0]!=(32'(cfg_cin>>4)<<8)||
       cfg_band_bytes!=cfg_exact_band_bytes))sticky_errors[1]<=1;
    if(cfg_single_span>2)sticky_errors[1]<=1;
    for(integer i=0;i<4;i++)if(i<cfg_segments)begin
     if(cfg_single_span==2&&(cfg_block_stride[i]==0||cfg_block_stride[i]>65535||cfg_offset[i]!=0))sticky_errors[1]<=1;
     if(cfg_fragment_bytes[i]!=(32'(cfg_segment_end_i[i]-(i==0?18'd0:cfg_segment_end_i[i-1]))<<8)||
        cfg_block_stride[i]<cfg_fragment_bytes[i]||
        (|cfg_base[i][7:0])||(|cfg_block_stride[i][7:0]))sticky_errors[1]<=1;
    end
     segment_head<=cfg_segment_head;
     first_segment<=cfg_first_segment;current_segment<=cfg_first_segment;
     first_found<=cfg_first_found;found<=cfg_first_found;
     physical_group<=cfg_offset[cfg_first_segment];
     rd_cursor<=cfg_first_found?cfg_segment_head[cfg_first_segment]:32'd0;
     row_offset<=0;row_step<=32'(cfg_w)<<6;
     wrap_step<=cfg_group_stride-(cfg_group_stride<<16);
    group_bytes<=cfg_group_stride;command_active<=0;load_slot<=0;slot_count<=cfg_row_words>MAX_ROW_WORDS?2:3;
    oh<=cfg_h>>(cfg_stride==2);ow<=cfg_w>>(cfg_stride==2);
    pixels<=EXTERNAL_PIXEL_PREP?cfg_prepared_pixels:32'(cfg_h>>(cfg_stride==2))*32'(cfg_w>>(cfg_stride==2));
    row_bank_words<=16'(cfg_row_words>>2);
    load_y<=0;load_group<=0;load_index<=0;free_before<=0;tile_id<=0;tile_pixel<=0;
    cur_m<=cfg_raster?7'd1:(cfg_mesh64?7'd64:7'd32);
    base_y<=0;base_x<=0;ex_y<=0;ex_x<=0;cg<=0;row<=0;ky<=0;kx<=0;release_q<=0;last_q<=0;free_q<=0;
    input_y<=-$signed({14'd0,cfg_kernel>>1});
    for(integer l=0;l<4;l++)lane_x[l]<=18'(l<<(cfg_stride==2))-18'(cfg_kernel>>1);
    ring_y<=cfg_kernel==3?4'd11:4'd0;
   end
   if(rd_cmd&&rd_cmd_ready)begin
    command_active<=1;response_index<=0;command_words<=rd_bytes>>4;
    if(!found)sticky_errors[2]<=1;
   end
   if(put)begin
    if(rd_keep!=16'hffff||rd_last!=(response_index+(piece_mode?16'd2:16'd1)==command_words)||
       (piece_mode&&rd256_keep!=32'hffffffff)||wa>=DEPTH)sticky_errors[3]<=1;
    source_bytes<=source_bytes+(piece_mode?32:16);
    response_index<=response_index+(piece_mode?16'd2:16'd1);
    if(pixel_end)begin
     load_index<=0;
     if(advance_block)begin
      load_group<=source_bands?segment_group_first:16'd0;
      block_pixel<=block_end?16'd0:block_pixel+16'd16;
      block_x<=block_end?16'd0:following_block_x;
      block_row<=block_end?2'd0:following_block_row;
      write_x<=block_end?16'd0:following_block_x;
      write_local_y<=block_end?2'd0:following_block_row;
      if(block_end&&(!source_bands||last_source))begin
       load_y<=load_y+4;load_slot<=load_slot==slot_count-1?2'd0:load_slot+1'b1;
      end
     end else begin
      load_group<=load_group+1;write_x<=block_x;write_local_y<=block_row;
     end
    end else begin
     load_index<=load_index+(piece_mode?16'd2:16'd1);
     if(write_x+(piece_mode?16'd2:16'd1)==width)begin
      write_x<=0;write_local_y<=write_local_y+1'b1;
     end else write_x<=write_x+(piece_mode?16'd2:16'd1);
    end
    if(rd_last)begin
     command_active<=0;
     if(source_bands)begin
      if(!block_end||!segment_group_end||!pixel_end)sticky_errors[3]<=1;
      block_pixel<=0;block_x<=0;block_row<=0;write_x<=0;write_local_y<=0;
      if(last_source)begin
       for(integer i=0;i<4;i++)segment_head[i]<=segment_head[i]+block_stride[i];
       current_segment<=first_segment;found<=first_found;load_group<=0;segment_group_first<=0;
       rd_cursor<=segment_head[first_segment]+block_stride[first_segment];
      end else begin
       current_segment<=next_segment;found<=next_found;
       load_group<=next_load_group;segment_group_first<=next_load_group;
       rd_cursor<=segment_head[next_segment];
      end
     end else if(single_span)rd_cursor<=rd_cursor+32'(band_bytes);
     else if(group_end&&pixel_end)begin
      for(integer i=0;i<4;i++)segment_head[i]<=segment_head[i]+block_stride[i];
      current_segment<=first_segment;found<=first_found;
      rd_cursor<=segment_head[first_segment]+block_stride[first_segment];
     end else begin
      current_segment<=next_segment;found<=next_found;
      rd_cursor<=segment_head[next_segment];
     end
    end
   end
   if(m_valid&&m_ready)begin
    output_words<=output_words+1;if(release_q)free_before<=free_q;
    if(last_q)begin done<=1;busy<=0;end
   end
   if(!m_valid||m_ready)begin
    m_valid<=issue;
    if(issue)begin
`ifndef SYNTHESIS
     if(!raster_mode&&!piece_ready)$fatal(1,"S46 read before committed word frontier");
`endif
     pad_q<=pad;for(integer l=0;l<4;l++)rb_q[l]<=rb[l];
     for(integer a=0;a<4;a++)for(integer b=a+1;b<4;b++)if(!pad[a]&&!pad[b]&&rb[a]==rb[b])sticky_errors[4]<=1;
     for(integer l=0;l<4;l++)if(!pad[l]&&(ra[l]>=DEPTH||block_distance[l]<(raster_mode?1:0)||block_distance[l]>int'(slot_count)))sticky_errors[5]<=1;
     // Compare lane addresses before the bank mux. Duplicate read banks are
     // already errors above, so the combined sticky-error predicate is exact
     // even when multiple lanes select one bank and the mux uses the last.
     for(integer l=0;l<4;l++)if(put&&!pad[l]&&wa==ra[l]&&
       (rb[l]==wb||(piece_mode&&rb[l]==2'(wb+1'b1))))sticky_errors[6]<=1;
     m_tile<=tile_id;m_row<=row;m_count<=cur_m;m_group<=16'((16'(kernel_row_product)+kx)*groups+cg);
     m_raster_tag<={epoch,tile_pixel,cg,8'd0};
     release_q<=end_tile;free_q<=16'(tile_after==pixels?int'(height):next_min);
     last_q<=end_tile&&tile_after==pixels;
     if(at_group_end)begin
      // Prepare the next accepted iterator's x bundle on the same edge.
      // This keeps kernel/ex_x arithmetic out of the live address multiplier.
      for(integer l=0;l<4;l++)begin
       if(!at_kx_end)lane_x[l]<=lane_x_inc[l];
       else if(!at_ky_end)lane_x[l]<=lane_x_rewind[l];
       else if(ex_x+step>=ow)lane_x[l]<=18'(l<<stride2)-18'(kernel>>1);
       else lane_x[l]<=lane_x_step[l];
      end
      cg<=0;
      if(at_kx_end)begin
       kx<=0;
       if(at_ky_end)begin
        ky<=0;
        if(ex_x+step>=ow)begin
         input_y<=input_y_step;
         ring_y<=ring_advance;
        end else begin
         input_y<=input_y_rewind;
         ring_y<=ring_rewind;
        end
        if(ex_x+step>=ow)begin ex_x<=0;ex_y<=ex_y+1;end else ex_x<=ex_x+16'(step);
        if(row+step>=cur_m)begin
         row<=0;tile_pixel<=tile_after;tile_id<=tile_id+1;base_y<=16'(next_y);base_x<=16'(next_x);
         cur_m<=raster_mode?7'd1:(remaining_after_tile>=mesh_m?mesh_m:7'(remaining_after_tile));
         if(tile_after==pixels)exhausted<=1;
        end else row<=row+step;
       end else begin
        ky<=ky+1;input_y<=input_y_inc;
        ring_y<=ring_inc;
       end
      end else kx<=kx+1;
     end else cg<=cg+1;
    end
   end
  end
 end
endmodule
