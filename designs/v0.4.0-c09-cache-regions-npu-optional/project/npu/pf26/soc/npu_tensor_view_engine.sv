`timescale 1ns/1ps
// Real DMA tensor-view/panel materializer. Only previous TILE4 tensors are inputs.
// Up to four channel-aligned slices concatenate without CPU copies. A 9-tile
// read cache (2304B) gathers spatial halos. Every emitted word is registered;
// data/keep/last stay stable under stalls. All writes retire through outer fence.
// cfg 404..410 source bases;414 segment groups;418 source group offsets;
// 41c H:W;420 output H:W;424 total groups;428 destination;
// 42c mode[1:0] (conv,pool5,up2),kernel[7:4],stride[11:8],pad[15:12].
module npu_tensor_view_engine(
 input wire clk,rst_n,input wire cfg_wr_i,input wire[11:0]cfg_addr_i,input wire[31:0]cfg_data_i,
 input wire[11:0]cfg_rd_addr_i,output reg[31:0]cfg_rd_data_o,
 input wire cmd_valid_i,output wire cmd_ready_o,output wire done_valid_o,input wire done_ready_i,
 output wire[1:0]done_status_o,output wire busy_o,
 output wire rd_cmd_valid_o,input wire rd_cmd_ready_i,output wire[31:0]rd_addr_o,output wire[15:0]rd_bytes_o,
 input wire rd_valid_i,output wire rd_ready_o,input wire[63:0]rd_data_i,input wire[7:0]rd_keep_i,input wire rd_last_i,rd_error_i,
 output wire wr_cmd_valid_o,input wire wr_cmd_ready_i,output wire[31:0]wr_addr_o,output wire[15:0]wr_bytes_o,
 output wire wr_valid_o,input wire wr_ready_i,output wire[63:0]wr_data_o,output wire[7:0]wr_keep_o,output wire wr_last_o
);
 localparam IDLE=0,SETUP=1,CACHE_SELECT=2,READ_CMD=3,READ_DATA=4,WRITE_CMD=5,MAP=6,FETCH=7,WRITE_DATA=8,NEXT=9,DONE=10,VALIDATE=11;
 reg[3:0]state;reg[1:0]status;
 // One shared configuration multiplier, clocked independently of the verdict.
 // Full-width snapshot is held in the existing runtime registers while busy.
 reg[3:0]val_phase;reg[1:0]val_segment;
 reg val_scalar_bad;
 reg[35:0]val_mul_a;reg[15:0]val_mul_b;reg[51:0]val_product;
 reg[31:0]val_src_area;reg[63:0]val_out_end,val_in_end;
 wire[1:0]val_next_segment=val_segment+2'd1;
 always@(posedge clk)if(rst_n && state==VALIDATE)val_product<=val_mul_a*val_mul_b;
 reg[31:0]cfg_base[0:3],cfg_segs,cfg_offsets,cfg_src_hw,cfg_out_hw,cfg_groups,cfg_channels,cfg_dst,cfg_mode;
 reg[31:0]base[0:3],segs,offsets,dst,src_hw,out_hw,channels_total,mode;
 // PDS06: cast only nonnegative div/rem operands to unsigned 32-bit.
 // Valid configuration: tile_r>=0, tw>0, cache_id>=0, cols>0;
 // partial FETCH: lin>=0, 1<=active_channels<=15, pix>=0, side>0.
 // Coordinates and padding arithmetic remain signed (including >>>).
 integer groups,group_r,tile_r,tiles,tw,sw,sh,ow,oh,src_tiles,src_tw;
 integer side,stride,pad,origin_x,origin_y,start_x,start_y,cols,rows,cache_id,cache_pos;
 // M50-01: division-free cache raster walk, synchronized to cache_id.
 integer cache_row,cache_col;
 // M50-03: output-tile raster coordinates, invariant tile_r=tile_row*tw+tile_col.
 integer tile_row,tile_col;
 integer out_pos,out_words,out_bytes,active_channels,emit_x,emit_y,emit_half,cache_index;
 // M50-07: full-width partial byte raster state. At the first byte of a word:
 // out_pos*8 = ((partial_y*side+partial_x)*active_channels)+partial_channel.
 // The original MAP cycle captures all gather metadata; FETCH consumes it.
 integer partial_x,partial_y,partial_channel;
 integer partial_next_x,partial_next_y,partial_next_channel;
 integer partial_lane_index[0:7],partial_lane_byte[0:7];
 reg[7:0]partial_lane_pad;
 integer walk_x,walk_y,walk_channel;

 // ADS port: partial-channel FETCH temporaries must not reuse the MAP registers.
 // The MAP registers are read only in the full-channel branch; every subsequent
 // full-channel FETCH is preceded by MAP, which overwrites them.
 reg partial_map_pad; integer partial_cache_index;
 // PF04 draft: registered destination walk; write_addr changes only at original SETUP.
 reg[31:0]write_cursor,write_tile_base,write_slot_bytes,write_group_step;
 // Two reserved elastic slots: cache read/metadata and output payload.
 integer issue_pos;
 reg map_valid,payload_valid;
 wire payload_ready_w=!payload_valid || wr_ready_i;
 wire map_ready_w=!map_valid || payload_ready_w;
 wire map_issue_w=(state==MAP) && (issue_pos<out_words) && map_ready_w;
 reg map_pad;reg[31:0]read_addr,write_addr;reg[63:0]payload;
 (* syn_ramstyle = "block_ram" *) reg[63:0]cache[0:287];reg[31:0]accepted,retired,read_tiles,write_words;
 integer k,total,selected_group,seg_lo,segment,tx,ty,sx,sy,idx,calc_side,calc_stride,calc_pad;
 reg[63:0]in_end,out_end;reg config_bad; integer lb,lin,pix,lx,ly,tcx,tcy,cidx;

 // M50-08: raw memory words and exact transaction metadata cross MAP together.
 // No cache write can coincide with MAP (WRITE only in original READ_DATA).
 integer gather_index_w[0:7],gather_byte_w[0:7];
 reg[7:0]gather_pad_w;
 integer gather_next_x_w,gather_next_y_w,gather_next_channel_w;
 integer gather_lx,gather_ly,gather_tcx,gather_tcy,gather_lane;
 integer full_read_x_w,full_read_y_w,full_read_index_w;
 integer cache_read_index_w[0:7];
 reg[63:0]cache_read_q[0:7];
 // SX05: each byte position is derived independently, never from the previous lane.
 // Accepted partial MAP bounds: active_channels1..15, channel<n, x<side, side4/6/9.
 // Full-width state and all signed spatial/address arithmetic remain untouched.
 wire[31:0]parallel_x[0:8],parallel_y[0:8],parallel_c[0:8];
 genvar cursor_lane;
 generate for(cursor_lane=0;cursor_lane<9;cursor_lane=cursor_lane+1)begin:g_parallel_cursor
  npu_view_cursor_step #(.STEP(cursor_lane)) u_step(
   .channel_i(partial_channel[3:0]),.channels_i(active_channels[3:0]),
   .x_i(partial_x[3:0]),.y_i(partial_y),.side_i(side[3:0]),
   .x_o(parallel_x[cursor_lane]),.y_o(parallel_y[cursor_lane]),.channel_o(parallel_c[cursor_lane]));
 end endgenerate
 always@*begin
  full_read_x_w=origin_x+emit_x;full_read_y_w=origin_y+emit_y;
  full_read_index_w=(((full_read_y_w>>>2)-start_y)*cols+((full_read_x_w>>>2)-start_x))*32+
                    ((full_read_y_w&3)*4+(full_read_x_w&3))*2+emit_half;
  for(gather_lane=0;gather_lane<8;gather_lane=gather_lane+1)begin
   gather_lx=origin_x+$signed(parallel_x[gather_lane]);gather_ly=origin_y+$signed(parallel_y[gather_lane]);
   gather_pad_w[gather_lane]=issue_pos*8+gather_lane>=out_bytes || gather_lx<0 || gather_ly<0 || gather_lx>=sw || gather_ly>=sh;
   gather_tcx=(gather_lx>>>2)-start_x;gather_tcy=(gather_ly>>>2)-start_y;
   gather_index_w[gather_lane]=(gather_tcy*cols+gather_tcx)*32+((gather_ly&3)*4+(gather_lx&3))*2+(parallel_c[gather_lane]>>3);
   gather_byte_w[gather_lane]=parallel_c[gather_lane]&7;
   cache_read_index_w[gather_lane]=(mode[1:0]==0 && active_channels<16)?gather_index_w[gather_lane]:full_read_index_w;
  end
  gather_next_x_w=parallel_x[8];gather_next_y_w=parallel_y[8];gather_next_channel_w=parallel_c[8];
 end
 genvar cache_port;
 generate for(cache_port=0;cache_port<8;cache_port=cache_port+1)begin:g_cache_read
  always@(posedge clk)begin
   if(map_issue_w)cache_read_q[cache_port]<=cache[cache_read_index_w[cache_port]];
  end
 end endgenerate
 always@(posedge clk)begin
  if(rst_n && state==READ_DATA && rd_valid_i)cache[cache_id*32+cache_pos]<=rd_data_i;
 end
 always@*begin
  calc_stride=cfg_mode[11:8];calc_pad=cfg_mode[15:12];
  calc_side=cfg_mode[1:0]==1?8:cfg_mode[1:0]==2?2:3*calc_stride+cfg_mode[7:4];
  total=0;config_bad=0;
  if(cfg_src_hw[31:16]==0||cfg_src_hw[15:0]==0||cfg_out_hw[31:16]==0||cfg_out_hw[15:0]==0||
     cfg_src_hw[17:16]!=0||cfg_src_hw[1:0]!=0||cfg_out_hw[17:16]!=0||cfg_out_hw[1:0]!=0||
     cfg_groups==0||cfg_groups>255||cfg_channels==0||cfg_channels>512||((cfg_channels+15)/16)!=cfg_groups||cfg_dst[2:0]!=0)config_bad=1;
  for(k=0;k<4;k=k+1)begin
   total=total+cfg_segs[k*8+:8];
  end
  if(total!=cfg_groups)config_bad=1;
  case(cfg_mode[1:0])
   0:if(!((cfg_mode[7:4]==1&&calc_stride==1&&calc_pad==0)||(cfg_mode[7:4]==3&&(calc_stride==1||calc_stride==2)&&calc_pad==1))||
     (calc_stride==1?{1'b0,cfg_out_hw[31:16]}:{cfg_out_hw[31:16],1'b0})!={1'b0,cfg_src_hw[31:16]}||(calc_stride==1?{1'b0,cfg_out_hw[15:0]}:{cfg_out_hw[15:0],1'b0})!={1'b0,cfg_src_hw[15:0]})config_bad=1;
   1:if(cfg_src_hw!=cfg_out_hw)config_bad=1;
   2:if(cfg_out_hw[31:16]!=cfg_src_hw[31:16]*2||cfg_out_hw[15:0]!=cfg_src_hw[15:0]*2)config_bad=1;
   default:config_bad=1;
  endcase
 end
 assign cmd_ready_o=state==IDLE;assign done_valid_o=state==DONE;assign done_status_o=status;assign busy_o=state!=IDLE;
 assign rd_cmd_valid_o=state==READ_CMD;assign rd_addr_o=read_addr;assign rd_bytes_o=256;assign rd_ready_o=state==READ_DATA;
 assign wr_cmd_valid_o=state==WRITE_CMD;assign wr_addr_o=write_addr;assign wr_bytes_o=out_bytes;
 assign wr_valid_o=(state==MAP)&&payload_valid;assign wr_data_o=payload;assign wr_keep_o=(out_pos==out_words-1 && ($unsigned(out_bytes)%32'd8)!=0)?((1<<($unsigned(out_bytes)%32'd8))-1):8'hff;assign wr_last_o=out_pos==out_words-1;
 always@*begin
  cfg_rd_data_o=0;
  case(cfg_rd_addr_i)
   12'h404:cfg_rd_data_o=cfg_base[0];12'h408:cfg_rd_data_o=cfg_base[1];12'h40c:cfg_rd_data_o=cfg_base[2];12'h410:cfg_rd_data_o=cfg_base[3];
   12'h414:cfg_rd_data_o=cfg_segs;12'h418:cfg_rd_data_o=cfg_offsets;12'h41c:cfg_rd_data_o=cfg_src_hw;12'h420:cfg_rd_data_o=cfg_out_hw;
   12'h424:cfg_rd_data_o=cfg_groups;12'h430:cfg_rd_data_o=cfg_channels;12'h428:cfg_rd_data_o=cfg_dst;12'h42c:cfg_rd_data_o=cfg_mode;
   12'h440:cfg_rd_data_o=accepted;12'h444:cfg_rd_data_o=retired;12'h448:cfg_rd_data_o=read_tiles;12'h44c:cfg_rd_data_o=write_words;
   default:begin end
  endcase
 end
 always@(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;status<=0;val_phase<=0;val_segment<=0;val_scalar_bad<=0;val_mul_a<=0;val_mul_b<=0;val_src_area<=0;val_out_end<=0;val_in_end<=0;cfg_segs<=0;cfg_offsets<=0;cfg_src_hw<=0;cfg_out_hw<=0;cfg_groups<=0;cfg_channels<=0;cfg_dst<=0;cfg_mode<=0;
   accepted<=0;retired<=0;read_tiles<=0;write_words<=0;payload<=0;read_addr<=0;write_addr<=0;
    map_valid<=0;payload_valid<=0;issue_pos<=0;
    write_cursor<=0;write_tile_base<=0;write_slot_bytes<=0;write_group_step<=0;
   for(k=0;k<4;k=k+1)cfg_base[k]<=0;
  end else begin
   if(cfg_wr_i&&state==IDLE)case(cfg_addr_i)
    12'h404:cfg_base[0]<=cfg_data_i;12'h408:cfg_base[1]<=cfg_data_i;12'h40c:cfg_base[2]<=cfg_data_i;12'h410:cfg_base[3]<=cfg_data_i;
    12'h414:cfg_segs<=cfg_data_i;12'h418:cfg_offsets<=cfg_data_i;12'h41c:cfg_src_hw<=cfg_data_i;12'h420:cfg_out_hw<=cfg_data_i;12'h430:cfg_channels<=cfg_data_i;
    12'h424:cfg_groups<=cfg_data_i;12'h428:cfg_dst<=cfg_data_i;12'h42c:cfg_mode<=cfg_data_i;default:begin end
   endcase
   case(state)
    IDLE:if(cmd_valid_i)begin
     accepted<=accepted+1;status<=0;
      begin val_scalar_bad<=config_bad;val_phase<=0;
      for(k=0;k<4;k=k+1)base[k]<=cfg_base[k];
      segs<=cfg_segs;offsets<=cfg_offsets;dst<=cfg_dst;src_hw<=cfg_src_hw;out_hw<=cfg_out_hw;channels_total<=cfg_channels;mode<=cfg_mode;
      sw<=cfg_src_hw[15:0];sh<=cfg_src_hw[31:16];ow<=cfg_out_hw[15:0];oh<=cfg_out_hw[31:16];
      groups<=cfg_groups;src_tw<=cfg_src_hw[15:0]/4;
      tw<=cfg_out_hw[15:0]/4;tile_r<=0;group_r<=0;tile_row<=0;tile_col<=0;
       write_cursor<=cfg_dst;write_tile_base<=cfg_dst;write_slot_bytes<=calc_side*calc_side*16;
      side<=calc_side;stride<=cfg_mode[1:0]==1?1:calc_stride;pad<=cfg_mode[1:0]==1?2:calc_pad;
      out_words<=calc_side*calc_side*2;out_bytes<=calc_side*calc_side*16;active_channels<=16;state<=VALIDATE;
     end
    end
     VALIDATE:begin
      case(val_phase)
       0:if(val_scalar_bad)begin status<=3;state<=DONE;end else begin
        val_mul_a<={20'd0,src_hw[31:16]};val_mul_b<=src_hw[15:0];val_phase<=1;
       end
       1:val_phase<=2;
       2:begin
        val_src_area<=val_product[31:0];src_tiles<={4'd0,val_product[31:4]};
        val_mul_a<={22'd0,out_hw[31:18]};val_mul_b<={2'd0,out_hw[15:2]};val_phase<=3;
       end
       3:val_phase<=4;
       4:begin
        tiles<={4'd0,val_product[27:0]};
        val_mul_a<={8'd0,val_product[27:0]};val_mul_b<={8'd0,groups[7:0]};val_phase<=5;
       end
       5:val_phase<=6;
       6:begin val_mul_a<=val_product[35:0];val_mul_b<=write_slot_bytes[15:0];val_phase<=7;end
       7:val_phase<=8;
       8:begin val_out_end<={32'd0,dst}+{12'd0,val_product};val_phase<=9;end
       9:if(val_out_end>64'h40000000)begin status<=3;state<=DONE;end else begin
        val_segment<=0;val_mul_a<={4'd0,val_src_area};
        val_mul_b<={8'd0,segs[7:0]}+{8'd0,offsets[7:0]};val_phase<=10;
       end
       10:val_phase<=11;
       11:begin val_in_end<={32'd0,base[val_segment]}+({12'd0,val_product}<<4);val_phase<=12;end
       12:if(segs[val_segment*8+:8]!=0 && (base[val_segment][7:0]!=0 || val_in_end>64'h40000000 ||
              ({32'd0,dst}<val_in_end && val_out_end>{32'd0,base[val_segment]})))begin status<=3;state<=DONE;end
          else if(val_segment==3)state<=SETUP;
          else begin
           val_segment<=val_next_segment;val_mul_a<={4'd0,val_src_area};
           val_mul_b<={8'd0,segs[val_next_segment*8+:8]}+{8'd0,offsets[val_next_segment*8+:8]};val_phase<=10;
          end
       default:begin status<=3;state<=DONE;end
      endcase
     end
     SETUP:begin
     sx=mode[1:0]==2?(tile_col)*2:(tile_col)*4*stride-pad;
     sy=mode[1:0]==2?(tile_row)*2:(tile_row)*4*stride-pad;
     origin_x<=sx;origin_y<=sy;start_x<=sx>>>2;start_y<=sy>>>2;
     cols<=$unsigned((sx&3)+side+3)/32'd4;rows<=$unsigned((sy&3)+side+3)/32'd4;cache_id<=0;cache_row<=0;cache_col<=0;
     if(mode[1:0]==0 && group_r+1==groups && (channels_total[3:0]!=0)) begin active_channels<=channels_total[3:0];out_bytes<=side*side*channels_total[3:0];out_words<=$unsigned(side*side*channels_total[3:0]+7)/32'd8;end
     else begin active_channels<=16;out_bytes<=side*side*16;out_words<=side*side*2;end
     write_addr<=write_cursor;
     write_group_step<=mode[1:0]==1?(tiles<<10):(tiles<<6);
     state<=CACHE_SELECT;
    end
    CACHE_SELECT:begin
     if(cache_id==cols*rows)begin out_pos<=0;emit_x<=0;emit_y<=0;emit_half<=0;partial_x<=0;partial_y<=0;partial_channel<=0;state<=WRITE_CMD;end else begin
      tx=start_x+cache_col;ty=start_y+cache_row;
      if(tx<0||ty<0||tx>=src_tw||ty>=$signed($unsigned(sh)/32'd4))begin
       cache_id<=cache_id+1;
       if(cache_col+1==cols)begin cache_col<=0;cache_row<=cache_row+1;end
       else cache_col<=cache_col+1;
      end
      else begin
       seg_lo=0;segment=0;selected_group=0;
       for(k=0;k<4;k=k+1)begin
        if(group_r>=seg_lo&&group_r<seg_lo+segs[k*8+:8])begin segment=k;selected_group=group_r-seg_lo+offsets[k*8+:8];end
        seg_lo=seg_lo+segs[k*8+:8];
       end
       read_addr<=base[segment]+((selected_group*src_tiles)+ty*src_tw+tx)*256;cache_pos<=0;state<=READ_CMD;
      end
     end
    end
    READ_CMD:if(rd_cmd_ready_i)begin state<=READ_DATA;read_tiles<=read_tiles+1;end
    READ_DATA:if(rd_valid_i)begin
     if(rd_error_i||rd_keep_i!=8'hff||rd_last_i!=(cache_pos==31))status<=2;
     if(rd_last_i)begin
      if(status!=0||rd_error_i||rd_keep_i!=8'hff||cache_pos!=31)state<=DONE;
      else begin
       cache_id<=cache_id+1;
       if(cache_col+1==cols)begin cache_col<=0;cache_row<=cache_row+1;end
       else cache_col<=cache_col+1;
       state<=CACHE_SELECT;
      end
     end else if(cache_pos<31)cache_pos<=cache_pos+1; // drain malformed excess until LAST
    end
     WRITE_CMD:if(wr_cmd_ready_i)begin
      state<=MAP;issue_pos<=0;map_valid<=0;payload_valid<=0;
     end
     MAP:begin
      // Pop/copy and issue may happen together. Nonblocking assignments preserve
      // the old read+metadata tuple for payload while a new tuple is captured.
      if(payload_ready_w)begin
       payload_valid<=map_valid;
       if(map_valid)begin
        if(mode[1:0]==0 && active_channels<16)begin
         for(lb=0;lb<8;lb=lb+1)begin
          if(partial_lane_pad[lb])payload[lb*8+:8]<=0;
          else payload[lb*8+:8]<=cache_read_q[lb][partial_lane_byte[lb]*8+:8];
         end
        end else payload<=map_pad?(mode[1:0]==1?64'h8080808080808080:64'd0):cache_read_q[0];
       end
      end
      if(map_ready_w)map_valid<=map_issue_w;
      if(map_issue_w)begin
       sx=origin_x+emit_x;sy=origin_y+emit_y;
       map_pad<=sx<0||sy<0||sx>=sw||sy>=sh;
       idx=((sy>>>2)-start_y)*cols+((sx>>>2)-start_x);
       cache_index<=idx*32+((sy&3)*4+(sx&3))*2+emit_half;
       if(mode[1:0]==0 && active_channels<16)begin
        partial_lane_pad<=gather_pad_w;
        for(lb=0;lb<8;lb=lb+1)begin
         partial_lane_index[lb]<=gather_index_w[lb];partial_lane_byte[lb]<=gather_byte_w[lb];
        end
        partial_x<=gather_next_x_w;partial_y<=gather_next_y_w;partial_channel<=gather_next_channel_w;
       end
       issue_pos<=issue_pos+1;emit_half<=!emit_half;
       if(emit_half)begin if(emit_x==side-1)begin emit_x<=0;emit_y<=emit_y+1;end else emit_x<=emit_x+1;end
      end
      if(payload_valid && wr_ready_i)begin
       write_words<=write_words+1;
       if(out_pos==out_words-1)state<=NEXT;
       else out_pos<=out_pos+1;
      end
     end
    NEXT:begin
     if(group_r+1<groups)begin
      write_cursor<=write_cursor+(mode[1:0]==0?write_slot_bytes:write_group_step);
      group_r<=group_r+1;state<=SETUP;end
     else if(tile_r+1<tiles)begin
      if(mode[1:0]==0)write_cursor<=write_cursor+write_slot_bytes;
      else begin write_tile_base<=write_tile_base+write_slot_bytes;write_cursor<=write_tile_base+write_slot_bytes;end
      group_r<=0;tile_r<=tile_r+1;
      if(tile_col+1==tw)begin tile_col<=0;tile_row<=tile_row+1;end
      else tile_col<=tile_col+1;
      state<=SETUP;
     end
     else state<=DONE;
    end
    DONE:if(done_ready_i)begin retired<=retired+1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule

// Constant STEP0..8, no runtime division: all / and % below are elaboration constants.
// Only instantiated on validated partial-mode cursor operands (see contract).
module npu_view_cursor_step #(parameter integer STEP=0)(
 input wire[3:0]channel_i,channels_i,x_i,side_i,input wire[31:0]y_i,
 output wire[31:0]x_o,y_o,channel_o
);
 localparam[63:0]QUOTIENT={4'(STEP/15),4'(STEP/14),4'(STEP/13),4'(STEP/12),4'(STEP/11),4'(STEP/10),4'(STEP/9),4'(STEP/8),4'(STEP/7),4'(STEP/6),4'(STEP/5),4'(STEP/4),4'(STEP/3),4'(STEP/2),4'(STEP/1),4'd0};
 localparam[63:0]REMAINDER={4'(STEP%15),4'(STEP%14),4'(STEP%13),4'(STEP%12),4'(STEP%11),4'(STEP%10),4'(STEP%9),4'(STEP%8),4'(STEP%7),4'(STEP%6),4'(STEP%5),4'(STEP%4),4'(STEP%3),4'(STEP%2),4'(STEP%1),4'd0};
 wire[3:0]q0=QUOTIENT[{channels_i,2'b00}+:4];
 wire[3:0]r0=REMAINDER[{channels_i,2'b00}+:4];
 wire[4:0]csum={1'b0,channel_i}+{1'b0,r0};
 wire carry_c=(csum>={1'b0,channels_i});
 wire[4:0]crem=carry_c?(csum-{1'b0,channels_i}):csum;
 wire[4:0]dx={1'b0,q0}+{4'd0,carry_c};
 wire[5:0]xsum={2'd0,x_i}+{1'b0,dx};
 wire[5:0]side1={2'd0,side_i},side2={1'b0,side_i,1'b0};
 wire carry_x1=xsum>=side1,carry_x2=xsum>=side2;
 wire[5:0]xrem=carry_x2?(xsum-side2):carry_x1?(xsum-side1):xsum;
 wire[1:0]dy=carry_x2?2'd2:carry_x1?2'd1:2'd0;
 assign x_o={26'd0,xrem};
 assign y_o=y_i+{30'd0,dy};
 assign channel_o={27'd0,crem};
endmodule

`timescale 1ns/1ps
// Private packet cache. An already issued replay keeps its accepted ownership;
// invalidation prevents every later hit and every pending fill commit.
module npu_view_tile_reuse(
 input wire clk,rst_n,owner_start_i,owner_end_i,kill_i,
 input wire cmd_valid_i,output wire cmd_ready_o,input wire[31:0]addr_i,input wire[15:0]bytes_i,
 output wire cmd_valid_o,input wire cmd_ready_i,output wire[31:0]addr_o,output wire[15:0]bytes_o,
 input wire data_valid_i,output wire data_ready_o,input wire[63:0]data_i,input wire[7:0]keep_i,input wire last_i,error_i,
 output wire data_valid_o,input wire data_ready_i,output wire[63:0]data_o,output wire[7:0]keep_o,output wire last_o,error_o
);
 localparam IDLE=0,LOOKUP=1,SELECT=2,DDR_CMD=3,DDR_DATA=4,REPLAY=5;
 reg[2:0]state;
 reg owner_active,owner_taint,cacheable,packet_bad;
 reg[31:0]address;reg[15:0]length;
 reg[63:0]valid;
 reg[23:0]tag[0:63];reg[5:0]rank[0:63];
 reg[5:0]slot,fill_pos,issue_pos;
 reg payload_valid,payload_last;reg[63:0]payload;
 (* syn_ramstyle="block_ram" *) reg[63:0]packet_mem[0:2047];
 wire invalidate=kill_i||owner_taint||owner_start_i||owner_end_i;
 wire request_ok=(bytes_i==256)&&(addr_i[7:0]==0)&&(addr_i[31:30]==0);
 wire replay_load=(state==REPLAY)&&(!payload_valid||data_ready_i)&&(issue_pos<32)&&
                  !(invalidate&&issue_pos==0&&!payload_valid);
 wire fill_write=rst_n&&(state==DDR_DATA)&&data_valid_i&&data_ready_i&&
                 cacheable&&!invalidate&&owner_active&&(fill_pos<32);
 wire clean_commit=(state==DDR_DATA)&&data_valid_i&&data_ready_i&&last_i&&
                   fill_pos==31&&!packet_bad&&!error_i&&keep_i==8'hff&&
                   cacheable&&!invalidate&&owner_active;
 function automatic[2:0]first8(input[7:0]mask);
  begin
   casez(mask)
    8'b???????1:first8=0;8'b??????10:first8=1;8'b?????100:first8=2;8'b????1000:first8=3;
    8'b???10000:first8=4;8'b??100000:first8=5;8'b?1000000:first8=6;default:first8=7;
   endcase
  end
 endfunction
 // Packed score/slot: invalid beats every valid rank; ties choose lower slot.
 function automatic[12:0]best(input[12:0]a,input[12:0]b);
  begin best=(a[12:6]>=b[12:6])?a:b;end
 endfunction
 wire[7:0]match[0:7];wire[12:0]victim_w[0:7];
 reg[7:0]bank_hit;reg[2:0]bank_index[0:7];reg[12:0]bank_victim[0:7];
 genvar bank,lane;
 generate for(bank=0;bank<8;bank=bank+1)begin:g_bank
  wire[12:0]score[0:7];wire[12:0]pair0,pair1,pair2,pair3,half0,half1;
  for(lane=0;lane<8;lane=lane+1)begin:g_lane
   localparam[5:0]SLOT=bank*8+lane;
   assign match[bank][lane]=valid[SLOT]&&(tag[SLOT]==address[31:8]);
   assign score[lane]={valid[SLOT]?{1'b0,rank[SLOT]}:7'd64,SLOT};
  end
  assign pair0=best(score[0],score[1]);assign pair1=best(score[2],score[3]);
  assign pair2=best(score[4],score[5]);assign pair3=best(score[6],score[7]);
  assign half0=best(pair0,pair1);assign half1=best(pair2,pair3);
  assign victim_w[bank]=best(half0,half1);
 end endgenerate
 wire[12:0]vpair0=best(bank_victim[0],bank_victim[1]),vpair1=best(bank_victim[2],bank_victim[3]);
 wire[12:0]vpair2=best(bank_victim[4],bank_victim[5]),vpair3=best(bank_victim[6],bank_victim[7]);
 wire[12:0]vhalf0=best(vpair0,vpair1),vhalf1=best(vpair2,vpair3);
 wire[12:0]victim=best(vhalf0,vhalf1);
 wire[2:0]hit_bank=first8(bank_hit);
 wire[5:0]hit_slot={hit_bank,bank_index[hit_bank]};
 wire selected_hit=(|bank_hit)&&cacheable&&!invalidate&&owner_active;
 wire touch_hit=(state==SELECT)&&selected_hit;
 wire[5:0]touch_slot=touch_hit?hit_slot:slot;
 wire[5:0]touch_rank=touch_hit?rank[hit_slot]:6'd63;
 assign cmd_ready_o=state==IDLE;
 assign cmd_valid_o=state==DDR_CMD;assign addr_o=address;assign bytes_o=length;
 assign data_ready_o=(state==DDR_DATA)&&data_ready_i;
 assign data_valid_o=(state==REPLAY)?payload_valid:((state==DDR_DATA)&&data_valid_i);
 assign data_o=(state==REPLAY)?payload:data_i;
 assign keep_o=(state==REPLAY)?8'hff:keep_i;
 assign last_o=(state==REPLAY)?payload_last:last_i;
 assign error_o=(state==REPLAY)?1'b0:error_i;
 // Separate processes preserve uninitialized payload semantics. No simultaneous
 // RAM read/write can occur because replay and DDR fill are distinct states.
 always@(posedge clk)begin
  if(fill_write)packet_mem[{slot,fill_pos[4:0]}]<=data_i;
  if(replay_load)begin payload<=packet_mem[{slot,issue_pos[4:0]}];payload_last<=issue_pos==31;end
 end
 integer i,b;
 always@(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;owner_active<=0;owner_taint<=0;cacheable<=0;packet_bad<=0;
   address<=0;length<=0;valid<=0;slot<=0;fill_pos<=0;issue_pos<=0;payload_valid<=0;bank_hit<=0;
   for(i=0;i<64;i=i+1)begin tag[i]<=0;rank[i]<=0;end
   for(b=0;b<8;b=b+1)begin bank_index[b]<=0;bank_victim[b]<=0;end
  end else begin
   if(owner_start_i)begin owner_active<=1;owner_taint<=kill_i;end
   else if(owner_end_i)begin owner_active<=0;owner_taint<=0;end
   else if(kill_i&&owner_active)owner_taint<=1;
   if(invalidate)begin valid<=0;cacheable<=0;end
   if((touch_hit||clean_commit)&&!invalidate)begin
    for(i=0;i<64;i=i+1)if(valid[i]&&rank[i]<touch_rank)rank[i]<=rank[i]+1'b1;
    rank[touch_slot]<=0;
   end
   case(state)
    IDLE:if(cmd_valid_i)begin
     address<=addr_i;length<=bytes_i;fill_pos<=0;packet_bad<=0;payload_valid<=0;
     cacheable<=request_ok&&owner_active&&!invalidate;
     state<=LOOKUP;
    end
    LOOKUP:begin
     for(b=0;b<8;b=b+1)begin bank_hit[b]<=|match[b];bank_index[b]<=first8(match[b]);bank_victim[b]<=victim_w[b];end
     state<=SELECT;
    end
    SELECT:begin
     if(selected_hit)begin slot<=hit_slot;issue_pos<=0;payload_valid<=0;state<=REPLAY;end
     else begin
      slot<=victim[5:0];
      if(cacheable&&!invalidate&&owner_active)valid[victim[5:0]]<=0;
      state<=DDR_CMD;
     end
    end
    DDR_CMD:if(cmd_ready_i)state<=DDR_DATA;
    DDR_DATA:if(data_valid_i&&data_ready_i)begin
     if(error_i||keep_i!=8'hff||last_i!=(fill_pos==31))packet_bad<=1;
     if(last_i)begin
      if(clean_commit)begin tag[slot]<=address[31:8];valid[slot]<=1;end
      state<=IDLE;
     end else if(fill_pos<32)fill_pos<=fill_pos+1'b1;
    end
    REPLAY:begin
     if(invalidate&&issue_pos==0&&!payload_valid)begin state<=DDR_CMD;cacheable<=0;end
     else if(payload_valid&&data_ready_i&&payload_last)begin state<=IDLE;payload_valid<=0;end
     else if(!payload_valid||data_ready_i)begin
      payload_valid<=replay_load;
      if(replay_load)issue_pos<=issue_pos+1'b1;
     end
    end
    default:begin state<=IDLE;valid<=0;cacheable<=0;payload_valid<=0;end
   endcase
  end
 end
endmodule
