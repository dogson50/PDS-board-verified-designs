// Fixed Graph74 non-convolution operators. One owner, synchronous 1R1W RAMs.
// No output is published before its final real write response.
module vision_vector_ops(
 input wire clock,reset,cmd_valid,output wire cmd_ready,
 input wire[2:0]cfg_kind,input wire[15:0]cfg_h,cfg_w,cfg_src_w,
 input wire[31:0]cfg_a,cfg_b,cfg_dst,cfg_bytes,
 output wire rd_cmd,input wire rd_cmd_ready,output wire[31:0]rd_addr,
 output wire[8:0]rd_words,input wire rd_valid,output wire rd_ready,
 input wire[127:0]rd_data,input wire rd_last,rd_error,
 output wire wr_cmd,input wire wr_cmd_ready,output wire[31:0]wr_addr,
 output wire[8:0]wr_words,output wire wr_valid,input wire wr_ready,
 output wire[127:0]wr_data,output wire wr_last,
 input wire wr_rsp_valid,wr_rsp_error,output wire wr_rsp_ready,
 output wire done,output reg error,output reg[3:0]error_code,
 output reg[63:0]cycles,output reg[31:0]read_bytes,write_bytes
);
 localparam IDLE=0,ACMD=1,ADATA=2,BCMD=3,BDATA=4,CREAD=5,CALC=6,
            WCMD=7,WREAD=8,WDATA=9,WRESP=10,FINISH=11,FAULT=12;
 reg[3:0]state;reg[2:0]kind;
 reg[15:0]height,width,src_width,up_y,tile_x,tile_y;
 reg[31:0]a_base,b_base,out_base,total_bytes,chunk_offset,watchdog;
 reg[8:0]load_count,out_count,load_index,calc_index,write_index,beat,transfer_words;
 reg[4:0]kernel_index;reg[127:0]pool_acc;
 reg bad_read,pad_q;
 (* syn_ramstyle="block_ram" *)reg[127:0]a_mem[0:511],b_mem[0:511];
 reg[127:0]a_q,b_q;
 wire read_a=state==ADATA,read_b=state==BDATA;
 wire put=rd_valid&&rd_ready;
 wire[31:0]read_address=(state==ACMD?a_base:b_base)+(32'(load_index)<<4);
 wire[8:0]read_boundary=9'd256-{1'b0,read_address[11:4]};
 wire[8:0]read_left=load_count-load_index;
 assign rd_cmd=!reset&&(state==ACMD||state==BCMD);
 assign rd_addr=read_address;
 assign rd_words=read_left<read_boundary?read_left:read_boundary;
 assign rd_ready=!reset&&(read_a||read_b);
 wire[15:0]px=tile_x+{14'd0,calc_index[1:0]};
 wire[15:0]py=tile_y+{14'd0,calc_index[3:2]};
 integer iy,ix;reg read_pad;reg[8:0]a_ra;
 always@*begin
  iy=0;ix=0;read_pad=0;a_ra=calc_index;
  if(kind==3)begin
   iy=int'(py)+int'(kernel_index/5)-2;
   ix=int'(px)+int'(kernel_index%5)-2;
   read_pad=iy<0||ix<0||iy>=20||ix>=20;
   a_ra=9'(((iy>>2)*5+(ix>>2))*16+(iy&3)*4+(ix&3));
  end else if(kind==4)begin
   iy=(up_y[2]?2:0)+int'(calc_index[3:2]>>1);ix=int'(px>>1);
   a_ra=9'((ix>>2)*16+iy*4+(ix&3));
  end
 end
 function automatic[7:0]sat(input signed[7:0]a,b);
  reg signed[8:0]s;begin s={a[7],a}+{b[7],b};sat=s>127?8'h7f:s< -128?8'h80:s[7:0];end
 endfunction
 wire[127:0]pool_previous=kernel_index==0?{16{8'h80}}:pool_acc;
 wire[127:0]pool_value=pad_q?{16{8'h80}}:a_q;
 wire[127:0]pool_next,sum;
 for(genvar lane=0;lane<16;lane=lane+1)begin:arithmetic
  assign pool_next[lane*8+:8]=$signed(pool_previous[lane*8+:8])>$signed(pool_value[lane*8+:8])?
     pool_previous[lane*8+:8]:pool_value[lane*8+:8];
  assign sum[lane*8+:8]=sat($signed(a_q[lane*8+:8]),$signed(b_q[lane*8+:8]));
 end
 wire computed=state==CALC&&(kind!=3||kernel_index==24);
 wire b_we=put&&read_b&&!bad_read&&!rd_error||computed;
 wire[8:0]b_wa=read_b?load_index:calc_index;
 wire[127:0]b_wd=read_b?rd_data:kind==2?sum:kind==3?pool_next:a_q;
 wire b_re=state==CREAD&&kind==2||state==WREAD||state==WDATA&&wr_ready&&!wr_last;
 wire[8:0]b_ra=state==CREAD?calc_index:state==WREAD?write_index:write_index+beat+1;
 always@(posedge clock)begin
  if(put&&read_a&&!bad_read&&!rd_error)a_mem[load_index]<=rd_data;
  if(state==CREAD&&!read_pad)a_q<=a_mem[a_ra];
  if(b_we)b_mem[b_wa]<=b_wd;
  if(b_re)b_q<=b_mem[b_ra];
 end
 wire[31:0]write_address=out_base+(32'(write_index)<<4);
 wire[8:0]write_boundary=9'd256-{1'b0,write_address[11:4]};
 wire[8:0]write_left=out_count-write_index;
 assign wr_cmd=!reset&&state==WCMD;
 assign wr_addr=write_address;
 assign wr_words=write_left<write_boundary?write_left:write_boundary;
 assign wr_valid=!reset&&state==WDATA;
 assign wr_data=b_q;assign wr_last=beat+1==transfer_words;
 assign wr_rsp_ready=!reset&&state==WRESP;
 assign cmd_ready=!reset&&state==IDLE;
 assign done=!reset&&state==FINISH&&!error;
 wire[32:0]a_end={1'b0,cfg_a}+{1'b0,cfg_bytes};
 wire[32:0]b_end={1'b0,cfg_b}+{1'b0,cfg_bytes};
 wire[32:0]dst_end={1'b0,cfg_dst}+{1'b0,cfg_bytes};
 wire legal=(cfg_kind==2||cfg_kind==3||cfg_kind==4)&&cfg_bytes!=0&&cfg_bytes[3:0]==0&&
   cfg_a[3:0]==0&&cfg_b[3:0]==0&&cfg_dst[3:0]==0&&!a_end[32]&&!dst_end[32]&&
   (cfg_kind!=2||!b_end[32])&&
   (cfg_kind!=3||(cfg_h==20&&cfg_w==20&&cfg_bytes==6400))&&
   (cfg_kind!=4||((cfg_w==40||cfg_w==80)&&cfg_h==cfg_w&&cfg_src_w==cfg_w/2&&cfg_bytes==32'(cfg_h)*cfg_w*16));
 always@(posedge clock)begin
  if(reset)begin
   state<=IDLE;kind<=0;height<=0;width<=0;src_width<=0;up_y<=0;tile_x<=0;tile_y<=0;
   a_base<=0;b_base<=0;out_base<=0;total_bytes<=0;chunk_offset<=0;watchdog<=0;
   load_count<=0;out_count<=0;load_index<=0;calc_index<=0;write_index<=0;beat<=0;transfer_words<=0;
   kernel_index<=0;pool_acc<=0;bad_read<=0;pad_q<=0;error<=0;error_code<=0;
   cycles<=0;read_bytes<=0;write_bytes<=0;
  end else begin
   if(state!=IDLE&&state!=FAULT)cycles<=cycles+1;
   if(state==IDLE||put||wr_valid&&wr_ready||wr_rsp_valid&&wr_rsp_ready||state==CALC)watchdog<=0;
   else watchdog<=watchdog+1;
   if(rd_cmd&&rd_cmd_ready)begin beat<=0;transfer_words<=rd_words;bad_read<=0;end
   if(wr_cmd&&wr_cmd_ready)begin beat<=0;transfer_words<=wr_words;end
   if(put)begin
    beat<=beat+1;load_index<=load_index+1;read_bytes<=read_bytes+16;
    if(rd_error||rd_last!=(beat+1==transfer_words))begin
     bad_read<=1;error<=1;error_code<=rd_error?2:3;
    end
   end
   if(wr_valid&&wr_ready)begin beat<=beat+1;write_bytes<=write_bytes+16;end
   case(state)
    IDLE:if(cmd_valid)begin
     error<=!legal;error_code<=legal?0:1;cycles<=0;read_bytes<=0;write_bytes<=0;
     if(!legal)state<=FAULT;
     else begin
      kind<=cfg_kind;height<=cfg_h;width<=cfg_w;src_width<=cfg_src_w;
      a_base<=cfg_a;b_base<=cfg_b;out_base<=cfg_dst;total_bytes<=cfg_bytes;chunk_offset<=0;
      load_count<=cfg_kind==2?(cfg_bytes>=4096?9'd256:9'(cfg_bytes>>4)):cfg_kind==3?9'd400:9'(cfg_src_w<<2);
      out_count<=cfg_kind==2?(cfg_bytes>=4096?9'd256:9'(cfg_bytes>>4)):cfg_kind==3?9'd400:9'(cfg_w<<2);
      up_y<=0;tile_x<=0;tile_y<=0;load_index<=0;calc_index<=0;write_index<=0;kernel_index<=0;
      state<=ACMD;
     end
    end
    ACMD:if(rd_cmd_ready)state<=ADATA;
    BCMD:if(rd_cmd_ready)state<=BDATA;
    ADATA,BDATA:if(put&&rd_last)begin
     if(bad_read||rd_error||beat+1!=transfer_words)state<=FAULT;
     else if(load_index+1==load_count)begin
      load_index<=0;
      if(read_a&&kind==2)state<=BCMD;
      else begin calc_index<=0;tile_x<=0;tile_y<=0;kernel_index<=0;state<=CREAD;end
     end else state<=read_a?ACMD:BCMD;
    end
    CREAD:begin pad_q<=read_pad;state<=CALC;end
    CALC:begin
     if(kind==3)pool_acc<=pool_next;
     if(computed)begin
      kernel_index<=0;calc_index<=calc_index+1;
      if(calc_index[3:0]==15)begin
       if(tile_x+4==width)begin tile_x<=0;tile_y<=tile_y+4;end else tile_x<=tile_x+4;
      end
      if(calc_index+1==out_count)begin write_index<=0;state<=WCMD;end else state<=CREAD;
     end else begin kernel_index<=kernel_index+1;state<=CREAD;end
    end
    WCMD:if(wr_cmd_ready)state<=WREAD;
    WREAD:state<=WDATA;
    WDATA:if(wr_ready&&wr_last)state<=WRESP;
    WRESP:if(wr_rsp_valid)begin
     if(wr_rsp_error)begin error<=1;error_code<=4;state<=FAULT;end
     else if(write_index+transfer_words<out_count)begin write_index<=write_index+transfer_words;state<=WCMD;end
     else if(kind==2&&chunk_offset+(32'(load_count)<<4)<total_bytes)begin
      chunk_offset<=chunk_offset+(32'(load_count)<<4);
      a_base<=a_base+(32'(load_count)<<4);b_base<=b_base+(32'(load_count)<<4);out_base<=out_base+(32'(load_count)<<4);
      load_count<=total_bytes-chunk_offset-(32'(load_count)<<4)>=4096?9'd256:9'((total_bytes-chunk_offset-(32'(load_count)<<4))>>4);
      out_count<=total_bytes-chunk_offset-(32'(load_count)<<4)>=4096?9'd256:9'((total_bytes-chunk_offset-(32'(load_count)<<4))>>4);
      load_index<=0;state<=ACMD;
     end else if(kind==4&&up_y+4<height)begin
      up_y<=up_y+4;out_base<=out_base+(32'(width)<<6);
      calc_index<=0;write_index<=0;tile_x<=0;tile_y<=0;kernel_index<=0;
      if(up_y[2])begin a_base<=a_base+(32'(src_width)<<6);load_index<=0;state<=ACMD;end
      else state<=CREAD;
     end else state<=FINISH;
    end
    FINISH:state<=IDLE;
    FAULT:state<=FAULT;
    default:begin error<=1;error_code<=6;state<=FAULT;end
   endcase
   if(state!=IDLE&&state!=FINISH&&state!=FAULT&&watchdog>=200000)begin error<=1;error_code<=5;state<=FAULT;end
  end
 end
`ifndef SYNTHESIS
 always@(posedge clock)if(!reset)begin
  if(put&&load_index>=512)$fatal(1,"VECTOR_LOAD_RANGE");
  if(computed&&calc_index>=512)$fatal(1,"VECTOR_COMPUTE_RANGE");
  if(state==CREAD&&kind==3&&!read_pad&&a_ra>=400)$fatal(1,"VECTOR_POOL_RANGE");
  if(b_we&&b_re&&b_wa==b_ra)$fatal(1,"VECTOR_SAME_ADDRESS_CONFLICT");
 end
`endif
endmodule
