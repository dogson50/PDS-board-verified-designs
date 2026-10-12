`timescale 1ns/1ps
// NPU DMA-side native tensor/preparation engine. Not a software callback.
// Whole source is snapshotted before writing: exact or offset aliases are safe.
// The 3 elastic stages carry payload, active lanes, keep and last together.
// Modes: 0 U8 normalize + 4x4 halo panels for 3x3/s1; 1 TILE4->PIXEL16;
//        2 per-channel requant + programmable INT8 SiLU; 3 vector->GEMM A;
//        4 four contiguous RGB888 rows -> Q1.7 TILE4/PIXEL16 (padded lanes zero).
// Configuration is immutable for a job. No synthesis/PPA claim accompanies it.
module npu_native_tensor_engine #(parameter integer MAX_BYTES=16384)(
 input wire clk,rst_n,
 input wire cfg_wr_i,input wire[11:0]cfg_addr_i,input wire[31:0]cfg_data_i,
 input wire[11:0]cfg_rd_addr_i,output reg[31:0]cfg_rd_data_o,
 input wire cmd_valid_i,output wire cmd_ready_o,
 output wire done_valid_o,input wire done_ready_i,output wire[1:0]done_status_o,
 output wire busy_o,
 output wire rd_cmd_valid_o,input wire rd_cmd_ready_i,output wire[31:0]rd_addr_o,output wire[15:0]rd_bytes_o,
 input wire rd_valid_i,output wire rd_ready_o,input wire[63:0]rd_data_i,input wire[7:0]rd_keep_i,input wire rd_last_i,rd_error_i,
 output wire wr_cmd_valid_o,input wire wr_cmd_ready_i,output wire[31:0]wr_addr_o,output wire[15:0]wr_bytes_o,
 output wire wr_valid_o,input wire wr_ready_i,output wire[63:0]wr_data_o,output wire[7:0]wr_keep_o,output wire wr_last_o
);
 localparam IDLE=0,READ_CMD=1,READ_DATA=2,WRITE_CMD=3,WRITE_DATA=4,DONE=5,VALIDATE=6;
 reg[2:0]state;
 reg[3:0]val_phase;reg val_scalar_bad;
 reg[31:0]val_channels,val_mode,val_bytes,val_mul_a,val_mul_b;
 reg[63:0]val_product,val_in,val_out;
 reg[32:0]val_src_end,val_dst_end;
 reg scalar_bad;
 always@(posedge clk)if(rst_n&&state==VALIDATE)val_product<=val_mul_a*val_mul_b;
 // Scalar verdict uses only the acceptance-edge configuration. It does not
 // include products, whole-byte limits or address+length arithmetic.
 always@*begin
  scalar_bad=0;
  case(cfg_mode)
   0:scalar_bad=(cfg_hw[31:16]<6)||(cfg_hw[15:0]<6)||((cfg_hw[31:16]-2)%4!=0)||((cfg_hw[15:0]-2)%4!=0)||
       !(cfg_channels==1||cfg_channels==3)||(cfg_norm[31:21]!=0);
   1:scalar_bad=(cfg_channels!=16)||(cfg_hw[31:16]==0)||(cfg_hw[15:0]==0)||
       (cfg_hw[31:16]%4!=0)||(cfg_hw[15:0]%4!=0);
   2:scalar_bad=(cfg_channels==0)||(cfg_channels>16)||(cfg_bytes%16!=0)||
       !(&lut_written)||((coeff_written&(16'hffff>>(16-cfg_channels)))!=(16'hffff>>(16-cfg_channels)));
   3:scalar_bad=(cfg_channels==0)||(cfg_channels>16)||(cfg_bytes!=16);
   4:scalar_bad=(cfg_hw[31:16]!=4)||(cfg_channels!=3)||(cfg_hw[15:0]==0)||(cfg_hw[1:0]!=0)||(cfg_hw[15:0]>960);
   default:scalar_bad=1;
  endcase
  if(cfg_src[2:0]!=0||cfg_dst[2:0]!=0)scalar_bad=1;
 end
 reg[31:0]cfg_src,cfg_dst,cfg_bytes,cfg_hw,cfg_channels,cfg_mode,cfg_norm;
 reg[7:0]lut[0:255]; reg[255:0]lut_written;
 reg signed[15:0]cfg_mul[0:15],job_mul[0:15];
 reg[4:0]cfg_shift[0:15],job_shift[0:15];
 reg signed[7:0]cfg_zp[0:15],job_zp[0:15];reg[15:0]coeff_written;
 reg[3:0]coeff_index;
 reg[31:0]src,dst;reg[15:0]in_bytes,out_bytes,h,w;reg[4:0]channels;
 reg[2:0]mode;reg[4:0]norm_shift;reg signed[15:0]norm_offset;
 reg[15:0]read_pos,issue_pos;reg[1:0]status;
 // M50-05: full32-bit address cursors advance only with original issue.
 reg[31:0]panel_row,panel_col,panel_byte,pixel_row,pixel_col;
 // M50-02: full-capacity source banks, synchronous reads in existing p0 stage.
 // Exact prepare arithmetic is moved after that boundary, with issue context.
 // Attribute requests DRM inference; only the mapped report proves implementation.
 localparam integer SOURCE_WORDS=(MAX_BYTES+7)/8;
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank0[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank1[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank2[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank3[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank4[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank5[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank6[0:SOURCE_WORDS-1];
 (* syn_ramstyle = "block_ram" *) reg [7:0] source_bank7[0:SOURCE_WORDS-1];
 reg p0_valid,p1_valid,p2_valid;
 wire signed[23:0]p0_data[0:7];reg[15:0]p0_pos;
 reg[7:0]p0_source_active;
 reg[2:0]p0_prepare_mode;
 reg signed[15:0]p0_prepare_offset;
 reg[4:0]p0_prepare_shift;
 reg signed[15:0]p0_prepare_mul[0:7];
 reg[63:0]p1_data,p2_data;reg[7:0]p0_keep,p1_keep,p2_keep,p1_active;
 reg p0_last,p1_last,p2_last;
 reg[31:0]accepted_count,retired_count;
 wire p2_ready=!p2_valid||wr_ready_i;
 wire p1_ready=!p1_valid||p2_ready;
 wire p0_ready=!p0_valid||p1_ready;
 wire issue=(state==WRITE_DATA)&&p0_ready&&(issue_pos<out_bytes);
 wire[16:0]read_remaining={1'b0,in_bytes}-{1'b0,read_pos};
 wire[7:0]expected_keep=read_remaining>=8?8'hff:(8'hff>>(8-read_remaining));
 wire expected_last=read_remaining<=8;
 wire read_bad=(rd_keep_i!=expected_keep)||(rd_last_i!=expected_last)||rd_error_i;
 integer lane,j,chidx;reg signed[31:0]qvalue;
 reg[63:0]in_calc,out_calc;reg config_bad;
 always@*begin
  in_calc=cfg_bytes;out_calc=cfg_bytes;config_bad=0;
  case(cfg_mode)
   0:begin
    in_calc={32'd0,cfg_hw[31:16]}*cfg_hw[15:0]*cfg_channels;
    out_calc=((cfg_hw[31:16]-2)/4)*((cfg_hw[15:0]-2)/4)*64'd576;
    config_bad=(cfg_hw[31:16]<6)||(cfg_hw[15:0]<6)||((cfg_hw[31:16]-2)%4!=0)||((cfg_hw[15:0]-2)%4!=0)||
      !(cfg_channels==1||cfg_channels==3)||(in_calc!=cfg_bytes)||(cfg_norm[31:21]!=0);
   end
   1:begin
    in_calc={32'd0,cfg_hw[31:16]}*cfg_hw[15:0]*64'd16;out_calc=in_calc;
    config_bad=(cfg_channels!=16)||(cfg_hw[31:16]==0)||(cfg_hw[15:0]==0)||
     (cfg_hw[31:16]%4!=0)||(cfg_hw[15:0]%4!=0)||(in_calc!=cfg_bytes);
   end
   2:begin
    config_bad=(cfg_channels==0)||(cfg_channels>16)||(cfg_bytes%16!=0)||
     !(&lut_written)||((coeff_written & (16'hffff>>(16-cfg_channels)))!=(16'hffff>>(16-cfg_channels)));
   end
   3:begin out_calc=cfg_channels*64'd16;config_bad=(cfg_channels==0)||(cfg_channels>16)||(cfg_bytes!=16);end
   4:begin
    in_calc=64'd12*cfg_hw[15:0];out_calc=64'd64*cfg_hw[15:0];
    config_bad=cfg_hw[31:16]!=4||cfg_channels!=3||cfg_hw[15:0]==0||cfg_hw[1:0]!=0||cfg_hw[15:0]>960;
   end
   default:config_bad=1;
  endcase
  if(in_calc==0||in_calc>MAX_BYTES||out_calc==0||out_calc>(cfg_mode==4?65528:MAX_BYTES)||in_calc!=cfg_bytes||cfg_src[2:0]!=0||cfg_dst[2:0]!=0||
   ({32'd0,cfg_src}+in_calc)>64'h40000000||({32'd0,cfg_dst}+out_calc)>64'h40000000)config_bad=1;
 end
 always@*begin
  cfg_rd_data_o=0;
  case(cfg_rd_addr_i)
   12'h204:cfg_rd_data_o=cfg_src;
   12'h208:cfg_rd_data_o=cfg_dst;
   12'h20c:cfg_rd_data_o=cfg_bytes;
   12'h210:cfg_rd_data_o=cfg_hw;
   12'h214:cfg_rd_data_o=cfg_channels;
   12'h218:cfg_rd_data_o=cfg_mode;
   12'h21c:cfg_rd_data_o=cfg_norm;
   12'h220:cfg_rd_data_o={15'd0,(&lut_written),coeff_written};
   12'h224:cfg_rd_data_o=accepted_count;
   12'h228:cfg_rd_data_o=retired_count;
   12'h22c:cfg_rd_data_o={16'd0,out_bytes};
   12'h310:cfg_rd_data_o={28'd0,coeff_index};
   12'h314:cfg_rd_data_o={16'd0,cfg_mul[coeff_index]};
   12'h318:cfg_rd_data_o={19'd0,cfg_zp[coeff_index],cfg_shift[coeff_index]};
   default:begin end
  endcase
 end
 // All configuration writes are additionally ownership-gated by the MMIO wrapper.
 always@(posedge clk)begin
  if(!rst_n)begin
   cfg_src<=0;cfg_dst<=0;cfg_bytes<=0;cfg_hw<=0;cfg_channels<=0;cfg_mode<=0;cfg_norm<=32'h00030080;
   lut_written<=0;coeff_written<=0;coeff_index<=0;
   for(j=0;j<16;j=j+1)begin cfg_mul[j]<=1;cfg_shift[j]<=0;cfg_zp[j]<=0;end
  end else if(cfg_wr_i&&state==IDLE)begin
   case(cfg_addr_i)
    12'h204:cfg_src<=cfg_data_i;
    12'h208:cfg_dst<=cfg_data_i;
    12'h20c:cfg_bytes<=cfg_data_i;
    12'h210:cfg_hw<=cfg_data_i;
    12'h214:cfg_channels<=cfg_data_i;
    12'h218:cfg_mode<=cfg_data_i;
    12'h21c:cfg_norm<=cfg_data_i;
    12'h300:begin lut[cfg_data_i[15:8]]<=cfg_data_i[7:0];lut_written[cfg_data_i[15:8]]<=1;end
    12'h304:begin lut_written<=0;coeff_written<=0;end
    12'h310:coeff_index<=cfg_data_i[3:0];
    12'h314:begin cfg_mul[coeff_index]<=cfg_data_i[15:0];coeff_written[coeff_index]<=0;end
    12'h318:begin cfg_shift[coeff_index]<=cfg_data_i[4:0];cfg_zp[coeff_index]<=cfg_data_i[12:5];coeff_written[coeff_index]<=1;end
    default:begin end
   endcase
  end
 end
 // M50-02: one selected source address per lane before synchronous read.
 // All address arithmetic retains the original unsigned32 widths and formulas.
 function automatic [32:0] prepare_lookup;
  input [31:0] pos;
  input [2:0] lookup_mode;input [15:0] lookup_w;input [4:0] lookup_channels;
  input [31:0] lookup_panel_row,lookup_panel_col,lookup_panel_byte,lookup_pixel_row,lookup_pixel_col;
  reg [31:0] tile,local_pos,y,x,c,pixel,source_index,tiles_w;
  reg active;
  begin
   source_index=0;active=0;
   case(lookup_mode)
    0:begin
     //576 is a multiple of8: all lanes of one issue share a panel cursor.
     local_pos=lookup_panel_byte+{29'd0,pos[2:0]};
     if(lookup_channels==1 && local_pos<36)begin
      y=local_pos/6;x=local_pos%6;
      source_index=(lookup_panel_row*4+y)*lookup_w+lookup_panel_col*4+x;
      active=1;
     end else if(lookup_channels==3 && local_pos<108)begin
      y=local_pos/18;x=(local_pos/3)%6;c=local_pos%3;
      source_index=((lookup_panel_row*4+y)*lookup_w+lookup_panel_col*4+x)*3+c;
      active=1;
     end
    end
    1:begin
     c=pos%16;y=lookup_pixel_row;x=lookup_pixel_col;
     source_index=((y/4)*(lookup_w/4)+x/4)*256+((y%4)*4+x%4)*16+c;
     active=1;
    end
    2:begin c=pos%16;if(c<lookup_channels)begin source_index=pos;active=1;end end
    3:begin if(pos%16==0)begin source_index=pos/16;active=1;end end
    4:begin
     tile=pos>>8;local_pos=pos&255;y=(local_pos>>6);x=(tile<<2)+((local_pos>>4)&3);c=pos&15;
     if(c<3)begin source_index=(y*lookup_w+x)*3+c;active=1;end
    end
    default:begin end
   endcase
   prepare_lookup={active,source_index};
  end
 endfunction
 function automatic signed[23:0] prepare_value;
  input [7:0] data;
  input active;
  input [2:0] value_mode;
  input signed[15:0] value_offset;
  input [4:0] value_shift;
  input signed[15:0] value_mul;
  reg signed[23:0]v;
  begin
   v=0;
   if(active)case(value_mode)
    0:begin
     v=($signed({1'b0,data})-value_offset)>>>value_shift;
     if(v>127)v=127;else if(v< -128)v=-128;
    end
    1:v=$signed(data);
    2:v=$signed(data)*$signed(value_mul);
    3:v=$signed(data);
    4:begin v=({1'b0,data}*24'd128+24'd127)/24'd255;if(v>127)v=127;end
    default:begin end
   endcase
   prepare_value=v;
  end
 endfunction
 wire [32:0]issue_source_w[0:7];
 genvar sl;
 generate for(sl=0;sl<8;sl=sl+1)begin:G_SOURCE_READ
  wire[31:0]pos_w={16'd0,issue_pos}+sl;
  assign issue_source_w[sl]=prepare_lookup(pos_w,mode,w,channels,panel_row,panel_col,panel_byte,pixel_row,pixel_col);
  reg[2:0]bank_r;
  reg[7:0]q0_r,q1_r,q2_r,q3_r,q4_r,q5_r,q6_r,q7_r;
  reg[7:0]source_w;
  // No reset on memory output registers: p0_source_active masks reset state.
  // Source write phase and issue phase are disjoint, with no bypass exception.
  always @(posedge clk)if(rst_n && issue)begin
   q0_r<=source_bank0[issue_source_w[sl][31:3]];
   q1_r<=source_bank1[issue_source_w[sl][31:3]];
   q2_r<=source_bank2[issue_source_w[sl][31:3]];
   q3_r<=source_bank3[issue_source_w[sl][31:3]];
   q4_r<=source_bank4[issue_source_w[sl][31:3]];
   q5_r<=source_bank5[issue_source_w[sl][31:3]];
   q6_r<=source_bank6[issue_source_w[sl][31:3]];
   q7_r<=source_bank7[issue_source_w[sl][31:3]];
   bank_r<=issue_source_w[sl][2:0];
  end
  always @*case(bank_r)
   0:source_w=q0_r;1:source_w=q1_r;2:source_w=q2_r;3:source_w=q3_r;
   4:source_w=q4_r;5:source_w=q5_r;6:source_w=q6_r;7:source_w=q7_r;
   default:source_w=8'hxx;
  endcase
  assign p0_data[sl]=prepare_value(source_w,p0_source_active[sl],p0_prepare_mode,p0_prepare_offset,p0_prepare_shift,p0_prepare_mul[sl]);
 end endgenerate
 assign cmd_ready_o=(state==IDLE);
 assign busy_o=(state!=IDLE);
 assign done_valid_o=(state==DONE);assign done_status_o=status;
 assign rd_cmd_valid_o=(state==READ_CMD);assign rd_addr_o=src;assign rd_bytes_o=in_bytes;
 assign rd_ready_o=(state==READ_DATA);
 assign wr_cmd_valid_o=(state==WRITE_CMD);assign wr_addr_o=dst;assign wr_bytes_o=out_bytes;
 assign wr_valid_o=(state==WRITE_DATA)&&p2_valid;
 assign wr_data_o=p2_data;assign wr_keep_o=p2_keep;assign wr_last_o=p2_last;
 always@(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;val_phase<=0;val_scalar_bad<=0;val_channels<=0;val_mode<=0;val_bytes<=0;val_mul_a<=0;val_mul_b<=0;val_in<=0;val_out<=0;val_src_end<=0;val_dst_end<=0;src<=0;dst<=0;in_bytes<=0;out_bytes<=0;h<=0;w<=0;channels<=0;mode<=0;norm_shift<=0;norm_offset<=0;
   read_pos<=0;issue_pos<=0;panel_row<=0;panel_col<=0;panel_byte<=0;pixel_row<=0;pixel_col<=0;status<=0;accepted_count<=0;retired_count<=0;
   p0_valid<=0;p1_valid<=0;p2_valid<=0;p0_pos<=0;p0_keep<=0;p1_keep<=0;p2_keep<=0;
   p0_last<=0;p1_last<=0;p2_last<=0;p1_active<=0;p1_data<=0;p2_data<=0;
   p0_source_active<=0;p0_prepare_mode<=0;p0_prepare_offset<=0;p0_prepare_shift<=0;
   for(lane=0;lane<8;lane=lane+1)p0_prepare_mul[lane]<=0;
   for(lane=0;lane<16;lane=lane+1)begin job_mul[lane]<=0;job_shift[lane]<=0;job_zp[lane]<=0;end
  end else begin
   case(state)
    IDLE:if(cmd_valid_i)begin
     accepted_count<=accepted_count+1;status<=0;val_scalar_bad<=scalar_bad;val_phase<=0;val_channels<=cfg_channels;val_mode<=cfg_mode;val_bytes<=cfg_bytes;
     src<=cfg_src;dst<=cfg_dst;in_bytes<=in_calc[15:0];out_bytes<=out_calc[15:0];h<=cfg_hw[31:16];w<=cfg_hw[15:0];
     channels<=cfg_channels[4:0];mode<=cfg_mode[2:0];norm_offset<=cfg_norm[15:0];norm_shift<=cfg_norm[20:16];
     for(lane=0;lane<16;lane=lane+1)begin job_mul[lane]<=cfg_mul[lane];job_shift[lane]<=cfg_shift[lane];job_zp[lane]<=cfg_zp[lane];end
     read_pos<=0;issue_pos<=0;panel_row<=0;panel_col<=0;panel_byte<=0;pixel_row<=0;pixel_col<=0;p0_valid<=0;p1_valid<=0;p2_valid<=0;
     state<=VALIDATE;
    end
    VALIDATE:begin
     case(val_phase)
      0:if(val_scalar_bad)begin status<=3;state<=DONE;end else begin
       case(val_mode)
        0,1:begin val_mul_a<={16'd0,h};val_mul_b<={16'd0,w};val_phase<=1;end
        2:begin val_in<={32'd0,val_bytes};val_out<={32'd0,val_bytes};val_phase<=9;end
        3:begin val_in<={32'd0,val_bytes};val_out<={28'd0,val_channels,4'd0};val_phase<=9;end
        4:begin val_in<=({48'd0,w}<<3)+({48'd0,w}<<2);val_out<={42'd0,w,6'd0};val_phase<=9;end
        default:begin status<=3;state<=DONE;end
       endcase
      end
      1:val_phase<=2;
      2:if(val_mode==1)begin val_in<={28'd0,val_product[31:0],4'd0};val_out<={28'd0,val_product[31:0],4'd0};val_phase<=9;end
        else begin val_mul_a<=val_product[31:0];val_mul_b<=val_channels;val_phase<=3;end
      3:val_phase<=4;
      4:begin val_in<=val_product;val_mul_a<=({16'd0,h}-32'd2)>>2;val_mul_b<=({16'd0,w}-32'd2)>>2;val_phase<=5;end
      5:val_phase<=6;
      6:begin val_mul_a<=val_product[31:0];val_mul_b<=576;val_phase<=7;end
      7:val_phase<=8;
      8:begin val_out<=val_product;val_phase<=9;end
      9:if(val_in==0||val_in>MAX_BYTES||val_out==0||val_out>(val_mode==4?65528:MAX_BYTES)||val_in!={32'd0,val_bytes})begin status<=3;state<=DONE;end
        else begin
         // Prior full64 range checks prove both lengths fit32 bits. Carry is
         // retained, so domain-end checks are identical to the original64 sums.
         val_src_end<={1'b0,src}+{1'b0,val_in[31:0]};val_dst_end<={1'b0,dst}+{1'b0,val_out[31:0]};val_phase<=10;
        end
      10:if(val_src_end>33'h040000000||val_dst_end>33'h040000000)begin status<=3;state<=DONE;end else state<=READ_CMD;
      default:begin status<=3;state<=DONE;end
     endcase
    end
    READ_CMD:if(rd_cmd_ready_i)state<=READ_DATA;
    READ_DATA:if(rd_valid_i)begin
     if(rd_keep_i[0]&&(read_pos+16'd0<in_bytes)) source_bank0[read_pos>>3]<=rd_data_i[0+:8];
     if(rd_keep_i[1]&&(read_pos+16'd1<in_bytes)) source_bank1[read_pos>>3]<=rd_data_i[8+:8];
     if(rd_keep_i[2]&&(read_pos+16'd2<in_bytes)) source_bank2[read_pos>>3]<=rd_data_i[16+:8];
     if(rd_keep_i[3]&&(read_pos+16'd3<in_bytes)) source_bank3[read_pos>>3]<=rd_data_i[24+:8];
     if(rd_keep_i[4]&&(read_pos+16'd4<in_bytes)) source_bank4[read_pos>>3]<=rd_data_i[32+:8];
     if(rd_keep_i[5]&&(read_pos+16'd5<in_bytes)) source_bank5[read_pos>>3]<=rd_data_i[40+:8];
     if(rd_keep_i[6]&&(read_pos+16'd6<in_bytes)) source_bank6[read_pos>>3]<=rd_data_i[48+:8];
     if(rd_keep_i[7]&&(read_pos+16'd7<in_bytes)) source_bank7[read_pos>>3]<=rd_data_i[56+:8];
     read_pos<=read_pos+8;
     if(read_bad)status<=2;
     if(expected_last)state<=(read_bad||status!=0)?DONE:WRITE_CMD;
    end
    WRITE_CMD:if(wr_cmd_ready_i)state<=WRITE_DATA;
    WRITE_DATA:begin
     if(p2_ready)begin
      p2_valid<=p1_valid;p2_keep<=p1_keep;p2_last<=p1_last;
      for(lane=0;lane<8;lane=lane+1)
       p2_data[lane*8+:8]<=(mode==2)?(p1_active[lane]?lut[p1_data[lane*8+:8]]:8'd0):p1_data[lane*8+:8];
     end
     if(p1_ready)begin
      p1_valid<=p0_valid;p1_keep<=p0_keep;p1_last<=p0_last;
      for(lane=0;lane<8;lane=lane+1)begin
       chidx=(p0_pos+lane)%16;
       qvalue=$signed(p0_data[lane]);
       if(mode==2)begin qvalue=(qvalue>>>job_shift[chidx])+$signed(job_zp[chidx]);end
       if(qvalue>127)qvalue=127;else if(qvalue< -128)qvalue=-128;
       p1_data[lane*8+:8]<=qvalue[7:0];p1_active[lane]<=chidx<channels;
      end
     end
     if(p0_ready)begin
      p0_valid<=issue;
      if(issue)begin
       p0_pos<=issue_pos;p0_keep<=out_bytes-issue_pos>=8?8'hff:(8'hff>>(8-(out_bytes-issue_pos)));
       p0_last<=issue_pos+8>=out_bytes;issue_pos<=issue_pos+8;
       if(mode==0)begin
        if(panel_byte==568)begin
         panel_byte<=0;
         if(panel_col+1==(({16'd0,w}-32'd2)>>2))begin panel_col<=0;panel_row<=panel_row+1;end
         else panel_col<=panel_col+1;
        end else panel_byte<=panel_byte+8;
       end
       if(mode==1 && issue_pos[3])begin
        if(pixel_col+1==w)begin pixel_col<=0;pixel_row<=pixel_row+1;end
        else pixel_col<=pixel_col+1;
       end
       p0_prepare_mode<=mode;p0_prepare_offset<=norm_offset;p0_prepare_shift<=norm_shift;
       for(lane=0;lane<8;lane=lane+1)begin
        p0_source_active[lane]<=issue_pos+lane<out_bytes && issue_source_w[lane][32];
        p0_prepare_mul[lane]<=job_mul[(issue_pos+lane)%16];
       end
      end
     end
     if(wr_valid_o&&wr_ready_i&&wr_last_o)begin state<=DONE;p0_valid<=0;p1_valid<=0;p2_valid<=0;end
    end
    DONE:if(done_ready_i)begin state<=IDLE;retired_count<=retired_count+1;end
    default:state<=IDLE;
   endcase
  end
 end
`ifndef SYNTHESIS
 reg stalled;reg[72:0]held;
 always@(posedge clk)begin
  if(!rst_n)begin stalled<=0;held<=0;end
  else begin
   if(stalled&&(!wr_valid_o||{wr_last_o,wr_keep_o,wr_data_o}!==held))$fatal(1,"NATIVE tensor output changed under backpressure");
   stalled<=wr_valid_o&&!wr_ready_i;held<={wr_last_o,wr_keep_o,wr_data_o};
   if(cfg_wr_i&&busy_o)$fatal(1,"NATIVE tensor config changed while busy");
  end
 end
`endif
endmodule
