// Reference-workload prototype. Single clock; transport/CDC integration is separate.
// The input/output DDR layout is the production group16 TILE4 layout.
module vision_rowtile_core #(parameter LUT_FILE="silu.mem",
 parameter integer LANES=16, RECURSIVE_AGU=1, SINGLE_OUTPUT=1)(
 input wire clock,reset,
 input wire cmd_valid,output wire cmd_ready,cmd_legal,
 input wire[15:0]cfg_h,cfg_w,cfg_oh,cfg_ow,cfg_cin,cfg_y,cfg_rows,
 input wire[4:0]cfg_n,cfg_shift,
 input wire cfg_kernel3,cfg_stride2,cfg_activation,cfg_compact,
 input wire[15:0]cfg_group_offset,
 input wire[31:0]cfg_src,cfg_weight,cfg_bias,cfg_dst,
 input wire[31:0]source_group_base,
 output wire rd_cmd, input wire rd_cmd_ready,
 output wire[31:0]rd_addr,output wire[8:0]rd_words,
 output wire rd_source,output wire[4:0]rd_group,output wire[31:0]rd_source_offset,
 input wire rd_valid,output wire rd_ready,input wire[127:0]rd_data,
 input wire rd_last,rd_error,
 output wire wr_cmd,input wire wr_cmd_ready,
 output wire[31:0]wr_addr,output wire[8:0]wr_words,
 output wire wr_valid,input wire wr_ready,output wire[127:0]wr_data,
 output wire wr_last,input wire wr_rsp_valid,wr_rsp_error,output wire wr_rsp_ready,
 output wire done,output reg error,output reg[3:0]error_code,
 output wire obs_valid,output wire[31:0]obs_pixel,
 output wire[511:0]obs_raw,output wire[127:0]obs_quant,obs_activated,
 output reg[63:0]cycles,feed_ticks,useful_products,
 output wire[10:0]active_products,
 output reg[31:0]read_bytes,write_bytes,read_commands,write_commands,read_wait,write_wait
);
 localparam IDLE=0,BCMD=1,BDATA=2,ICMD=3,IDATA=4,CHECK=5,RCMD=6,RDATA=7,
            EXEC=8,DRAIN=9,RETIRE=10,WCMD=11,WREAD=12,WDATA=13,WRESP=14,FINISH=15,FAULT=16;
 reg[4:0]state;
 reg[15:0]h,w,oh,ow,cin,y,yend,x,groups,group_offset,row_stride;
 reg[4:0]n,shift;reg kernel3,stride2,activation,compact;
 reg[31:0]src,weight,bias,dst,group_bytes;
 reg[11:0]ksize,ki;
 reg[8:0]ci;reg[1:0]kx,ky;
 reg[15:0]load_strip,load_group,load_index,ic_group;
 reg[15:0]strip_tag[0:1];reg[1:0]strip_valid;
 reg[8:0]beat,transfer_words;
 reg[11:0]weight_row;
 reg[31:0]watchdog;
 reg bad_read;
 reg[3:0]retire;reg[2:0]drain;
 reg[15:0]write_index;
 localparam BANK_BITS=LANES==8?3:4;
 localparam A_BITS=LANES==8?10:9;
 localparam A_DEPTH=1<<A_BITS;
 reg[31:0]read_cursor,strip_cursor,group_cursor,write_cursor,pixel_row;
 reg[31:0]source_strip_offset;
 assign rd_source=state==RCMD;
 assign rd_group=load_group[4:0];
 assign rd_source_offset=source_strip_offset+(32'(load_index)<<4);
 reg[15:0]x_column,load_column;
 wire[15:0]column_step=stride2?groups<<1:groups;
 wire[15:0]cfg_groups=(cfg_cin+15)>>4;
 wire[31:0]cfg_row_stride=((32'(cfg_w)+((LANES<<(cfg_stride2?1:0))-1))>>(BANK_BITS+(cfg_stride2?1:0)))*
                          (cfg_stride2?2:1)*32'(cfg_groups);
 // Geometry is bounded before use. Keep enough bits for every possible
 // offset, including invalid descriptors; never truncate a carry into legality.
 wire[40:0]cfg_src_span=(41'(cfg_group_offset)+41'(cfg_groups))*41'(cfg_h[9:0])*41'(cfg_w[9:0])*16;
 wire[41:0]cfg_src_end={10'd0,cfg_src}+{1'b0,cfg_src_span};
 wire[32:0]cfg_dst_end={1'b0,cfg_dst}+33'(cfg_oh[9:0])*33'(cfg_ow[9:0])*16;
 wire[15:0]cfg_k=cfg_kernel3?(cfg_cin<<3)+cfg_cin:cfg_cin;
 wire[32:0]cfg_weight_end={1'b0,cfg_weight}+(cfg_compact?33'(cfg_k)<<4:
       (33'(cfg_groups-1)<<12)+(cfg_kernel3?33'd2304:33'd256));
 wire[32:0]cfg_bias_end={1'b0,cfg_bias}+33'd64;
 assign cmd_legal=cfg_h!=0&&cfg_h<=640&&cfg_w!=0&&cfg_w<=640&&
   cfg_h[1:0]==0&&cfg_w[1:0]==0&&cfg_oh!=0&&cfg_ow!=0&&cfg_ow<=320&&
   cfg_oh==(cfg_stride2?cfg_h>>1:cfg_h)&&cfg_ow==(cfg_stride2?cfg_w>>1:cfg_w)&&
   cfg_ow[1:0]==0&&cfg_cin!=0&&cfg_cin<=512&&cfg_n!=0&&cfg_n<=16&&
   cfg_row_stride<=(cfg_kernel3?A_DEPTH/8:A_DEPTH/4)&&cfg_k<=2304&&
   cfg_y[1:0]==0&&cfg_rows!=0&&cfg_rows[1:0]==0&&32'(cfg_y)+cfg_rows<=cfg_oh&&
   cfg_shift>=3&&cfg_shift<=9&&cfg_src[3:0]==0&&cfg_dst[3:0]==0&&
   cfg_weight[11:0]==0&&cfg_bias[5:0]==0&&(!cfg_compact||cfg_cin<=16)&&
   cfg_src_end[41:32]==0&&!cfg_dst_end[32]&&!cfg_weight_end[32]&&!cfg_bias_end[32];
 assign cmd_ready=!reset&&state==IDLE;
 assign done=!reset&&state==FINISH&&!error;

 // Graph ROM resolves actual Concat segments before 4KiB burst splitting.
 wire[31:0]row_address=source_group_base+source_strip_offset+(32'(load_index)<<4);
 wire[15:0]row_remaining=(w<<2)-load_index;
 wire[8:0]row_boundary=9'd256-{1'b0,row_address[11:4]};
 wire[8:0]row_words=row_remaining<row_boundary?9'(row_remaining):row_boundary;
 assign rd_cmd=!reset&&(state==BCMD||state==ICMD||state==RCMD);
 assign rd_addr=state==BCMD?weight+32'(ic_group)*4096:state==ICMD?bias:row_address;
 assign rd_words=state==BCMD?(compact?9'(ksize):(kernel3?9'd144:9'd16)):state==ICMD?9'd4:row_words;
 assign rd_ready=!reset&&(state==BDATA||state==IDATA||state==RDATA);
 wire rput=rd_valid&&rd_ready;
 wire good_rput=rput&&!bad_read&&!rd_error;

 reg[31:0]bias_word[0:15];
 wire[15:0]b_channel=(ic_group<<4)+{12'd0,beat[3:0]};
 wire b_we=good_rput&&state==BDATA&&(compact||b_channel<cin);
 wire[11:0]b_wa=compact?12'(beat):weight_row+12'(beat[3:0]);
 (* syn_ramstyle="block_ram" *)reg[127:0]b_mem[0:2303];
 reg[127:0]b_q;
 wire issue=state==EXEC&&ki<ksize;
 assign active_products=issue?11'((x+LANES<=ow?LANES:ow-x)*n):11'd0;
 always@(posedge clock)begin
  if(b_we)b_mem[b_wa]<=rd_data;
  if(issue)b_q<=b_mem[ki];
 end

 // Bank=(x/stride)%16. The x%stride component remains in the address,
 // so both stride1 and stride2 have one unique read per bank per feed.
 wire[15:0]load_y=(load_strip<<2)+{14'd0,load_index[3:2]};
 wire[15:0]load_x=((load_index>>4)<<2)+{14'd0,load_index[1:0]};
 wire[BANK_BITS-1:0]write_bank=BANK_BITS'(load_x>>(stride2?1:0));
 function automatic[15:0]row_offset(input[2:0]v);
  row_offset=(v[0]?row_stride:16'd0)+(v[1]?row_stride<<1:16'd0)+(kernel3&&v[2]?row_stride<<2:16'd0);
 endfunction
 wire[A_BITS-1:0]a_wa=RECURSIVE_AGU?A_BITS'(row_offset(load_y[2:0])+load_column+
   (stride2&&load_x[0]?groups:0)+load_group):A_BITS'(32'(load_y[2:0])*row_stride+
   (32'(load_x)>>(BANK_BITS+(stride2?1:0)))*(stride2?2:1)*groups+
   (stride2?32'(load_x[0])*groups:0)+load_group);
 wire a_we=good_rput&&state==RDATA;
 integer iy,ix[0:LANES-1],relative_x[0:LANES-1];
 reg[BANK_BITS-1:0]bank_for_lane[0:LANES-1],bank_q[0:LANES-1];
 reg[A_BITS-1:0]a_ra[0:LANES-1];reg[LANES-1:0]a_re,pad,pad_q;
 reg[3:0]byte_q;
 wire[127:0]a_word_q[0:LANES-1];wire[7:0]a_byte_q[0:LANES-1];
 always@*begin
  iy=int'(y)*(stride2?2:1)+int'(ky)-(kernel3?1:0);
  a_re=0;pad=0;
  for(integer b=0;b<LANES;b=b+1)a_ra[b]=0;
  for(integer l=0;l<LANES;l=l+1)begin
   ix[l]=(int'(x)+l)*(stride2?2:1)+int'(kx)-(kernel3?1:0);
   pad[l]=x+l>=ow||iy<0||iy>=h||ix[l]<0||ix[l]>=w;
   bank_for_lane[l]=BANK_BITS'($unsigned(ix[l])>>(stride2?1:0));
   relative_x[l]=l*(stride2?2:1)+int'(kx)-(kernel3?1:0);
   if(!pad[l])begin
    a_re[bank_for_lane[l]]=1;
    if(RECURSIVE_AGU)a_ra[bank_for_lane[l]]=A_BITS'(row_offset(3'(iy))+x_column+
      (relative_x[l]<0?-int'(column_step):relative_x[l]>=(LANES<<(stride2?1:0))?int'(column_step):0)+
      (stride2&&(ix[l]&1)?int'(groups):0)+(int'(ci)>>4));
    else a_ra[bank_for_lane[l]]=A_BITS'((iy&7)*int'(row_stride)+
      ($unsigned(ix[l])>>(BANK_BITS+(stride2?1:0)))*(stride2?2:1)*int'(groups)+
      (stride2?(ix[l]&1)*int'(groups):0)+(int'(ci)>>4));
   end
  end
 end
 for(genvar bank=0;bank<LANES;bank=bank+1)begin:line_bank
  (* syn_ramstyle="block_ram" *)reg[127:0]mem[0:A_DEPTH-1];
  reg[127:0]q;
  always@(posedge clock)begin
   if(a_we&&write_bank==bank)mem[a_wa]<=rd_data;
   if(issue&&a_re[bank])q<=mem[a_ra[bank]];
  end
  assign a_word_q[bank]=q;
  assign a_byte_q[bank]=q[byte_q*8+:8];
 end

 reg rd_valid_q,first_q,mac_feed,mac_first;
 reg[LANES*8-1:0]a_reg;reg[127:0]b_reg;
 wire[511:0]raw_rows[0:LANES-1];
 always@(posedge clock)begin
  if(reset)begin rd_valid_q<=0;mac_feed<=0;first_q<=0;mac_first<=0;end
  else begin
   rd_valid_q<=issue;mac_feed<=rd_valid_q;
   if(issue)begin
    byte_q<=ci[3:0];pad_q<=pad;first_q<=ki==0;
    for(integer l=0;l<LANES;l=l+1)bank_q[l]<=bank_for_lane[l];
   end
   if(rd_valid_q)begin
    for(integer l=0;l<LANES;l=l+1)a_reg[l*8+:8]<=pad_q[l]?8'd0:a_byte_q[bank_q[l]];
    b_reg<=b_q;mac_first<=first_q;
   end
  end
 end
 for(genvar m=0;m<LANES;m=m+1)begin:row_mac
  for(genvar p=0;p<8;p=p+1)begin:pair_mac
   bbl_mac2_s8_exact mac(.clk(clock),.rst_n(!reset),.feed(mac_feed),.first(mac_first),
    .a0(a_reg[m*8+:8]),.a1(a_reg[m*8+:8]),
    .b0(b_reg[p*16+:8]),.b1(b_reg[p*16+8+:8]),
    .s0(raw_rows[m][p*64+:32]),.s1(raw_rows[m][p*64+32+:32]),
    .canonical0(),.canonical1());
  end
 end
 wire[511:0]bias_bus;
 for(genvar c=0;c<16;c=c+1)assign bias_bus[c*32+:32]=bias_word[c];
 assign obs_raw=raw_rows[retire];
 p125_post_transform #(.LANES(16),.LUT_FILE(LUT_FILE)) post(
  .s_raw(obs_raw),.s_bias(bias_bus),.s_shift(shift),.s_activation({1'b0,activation}),
  .m_sum(),.m_quant(obs_quant),.m_activated(obs_activated));
 assign obs_valid=!reset&&state==RETIRE&&32'(x)+retire<ow;
 assign obs_pixel=(RECURSIVE_AGU?pixel_row:32'(y)*ow)+x+retire;
 wire[127:0]stored_activation;
 for(genvar c=0;c<16;c=c+1)assign stored_activation[c*8+:8]=c<n?obs_activated[c*8+:8]:8'd0;
 wire[15:0]pixel_x=x+{12'd0,retire};
 wire[10:0]out_wa=11'((32'(pixel_x)>>2)*16+32'(y[1:0])*4+32'(pixel_x[1:0]));
 (* syn_ramstyle="block_ram" *)reg[127:0]out_mem[0:1279];
 reg[127:0]out_q;
 wire out_re=state==WREAD||(state==WDATA&&wr_ready&&!wr_last);
 wire[15:0]out_ra=state==WREAD?write_index:write_index+beat+1;
 always@(posedge clock)begin
  if(obs_valid)out_mem[out_wa]<=stored_activation;
  if(SINGLE_OUTPUT)begin if(out_re)out_q<=out_mem[out_ra];end
  else begin
   if(state==WREAD)out_q<=out_mem[write_index];
   if(state==WDATA&&wr_ready&&!wr_last)out_q<=out_mem[write_index+beat+1];
  end
 end
 wire[31:0]write_address=RECURSIVE_AGU?write_cursor:
       dst+32'(y>>2)*32'(ow)*64+32'(write_index)*16;
 wire[15:0]write_remaining=(ow<<2)-write_index;
 wire[8:0]write_boundary=9'd256-{1'b0,write_address[11:4]};
 assign wr_addr=write_address;
 assign wr_words=write_remaining<write_boundary?9'(write_remaining):write_boundary;
 assign wr_cmd=!reset&&state==WCMD;
 assign wr_valid=!reset&&state==WDATA;
 assign wr_data=out_q;
 assign wr_last=beat+1==transfer_words;
 assign wr_rsp_ready=!reset&&state==WRESP;
 integer ymin,ymax,smin,smax;
 reg rows_ready;
 always@*begin
  ymin=int'(y)*(stride2?2:1)-(kernel3?1:0);
  ymax=int'(y)*(stride2?2:1)+(kernel3?1:0);
  if(ymin<0)ymin=0;if(ymax>=h)ymax=int'(h)-1;
  smin=ymin>>2;smax=ymax>>2;
  rows_ready=strip_valid[smin&1]&&strip_tag[smin&1]==smin&&
             strip_valid[smax&1]&&strip_tag[smax&1]==smax;
 end
 always@(posedge clock)begin
  if(reset)begin
   state<=IDLE;error<=0;error_code<=0;cycles<=0;feed_ticks<=0;useful_products<=0;
   read_bytes<=0;write_bytes<=0;read_commands<=0;write_commands<=0;read_wait<=0;write_wait<=0;
   h<=0;w<=0;oh<=0;ow<=0;cin<=0;y<=0;yend<=0;x<=0;groups<=0;group_offset<=0;row_stride<=0;
   n<=0;shift<=0;kernel3<=0;stride2<=0;activation<=0;compact<=0;src<=0;weight<=0;bias<=0;dst<=0;group_bytes<=0;
   ksize<=0;ki<=0;ci<=0;kx<=0;ky<=0;load_strip<=0;load_group<=0;load_index<=0;ic_group<=0;
   strip_valid<=0;strip_tag[0]<=0;strip_tag[1]<=0;beat<=0;transfer_words<=0;weight_row<=0;
   watchdog<=0;bad_read<=0;retire<=0;drain<=0;write_index<=0;
   read_cursor<=0;strip_cursor<=0;group_cursor<=0;write_cursor<=0;pixel_row<=0;x_column<=0;load_column<=0;
   source_strip_offset<=0;
  end else begin
   if(state!=IDLE&&state!=FAULT)cycles<=cycles+1;
   if(issue)begin feed_ticks<=feed_ticks+1;useful_products<=useful_products+
          64'((x+LANES<=ow?LANES:ow-x)*n);end
   if(rd_cmd&&!rd_cmd_ready||rd_ready&&!rd_valid)read_wait<=read_wait+1;
   if(wr_cmd&&!wr_cmd_ready||wr_valid&&!wr_ready||state==WRESP&&!wr_rsp_valid)write_wait<=write_wait+1;
   if(rput)begin
    read_bytes<=read_bytes+16;beat<=beat+1;
    if(rd_error||rd_last!=(beat+1==transfer_words))begin bad_read<=1;error<=1;error_code<=rd_error?2:3;end
   end
   if(wr_valid&&wr_ready)begin write_bytes<=write_bytes+16;beat<=beat+1;end
   if(rd_cmd&&rd_cmd_ready)begin beat<=0;transfer_words<=rd_words;bad_read<=0;read_commands<=read_commands+1;end
   if(wr_cmd&&wr_cmd_ready)begin beat<=0;transfer_words<=wr_words;write_commands<=write_commands+1;end
   if(state==IDLE||rput||wr_valid&&wr_ready||wr_rsp_valid&&wr_rsp_ready||issue||state==RETIRE)watchdog<=0;
   else watchdog<=watchdog+1;
   case(state)
    IDLE:if(cmd_valid)begin
     if(!cmd_legal)begin error<=1;error_code<=1;state<=FAULT;end
     else begin
      h<=cfg_h;w<=cfg_w;oh<=cfg_oh;ow<=cfg_ow;cin<=cfg_cin;
      y<=cfg_y;yend<=cfg_y+cfg_rows;x<=0;groups<=cfg_groups;group_offset<=cfg_group_offset;
      row_stride<=16'(cfg_row_stride);n<=cfg_n;shift<=cfg_shift;kernel3<=cfg_kernel3;
      stride2<=cfg_stride2;activation<=cfg_activation;compact<=cfg_compact;src<=cfg_src;weight<=cfg_weight;bias<=cfg_bias;dst<=cfg_dst;
      group_bytes<=32'(cfg_h)*cfg_w*16;ksize<=12'(cfg_kernel3?cfg_cin*9:cfg_cin);
      ic_group<=0;weight_row<=0;load_group<=0;load_index<=0;
      load_strip<=16'((int'(cfg_y)*(cfg_stride2?2:1)-(cfg_kernel3&&cfg_y!=0?1:0))>>2);
      strip_valid<=0;write_index<=0;error<=0;error_code<=0;cycles<=0;feed_ticks<=0;useful_products<=0;
      read_bytes<=0;write_bytes<=0;read_commands<=0;write_commands<=0;read_wait<=0;write_wait<=0;
      state<=BCMD;
      x_column<=0;load_column<=0;
      source_strip_offset<=32'((int'(cfg_y)*(cfg_stride2?2:1)-(cfg_kernel3&&cfg_y!=0?1:0))>>2)*cfg_w*64;
      pixel_row<=32'(cfg_y)*cfg_ow;
      write_cursor<=cfg_dst+32'(cfg_y>>2)*cfg_ow*64;
      read_cursor<=cfg_src+32'(cfg_group_offset)*cfg_h*cfg_w*16+
        32'((int'(cfg_y)*(cfg_stride2?2:1)-(cfg_kernel3&&cfg_y!=0?1:0))>>2)*cfg_w*64;
      strip_cursor<=cfg_src+32'(cfg_group_offset)*cfg_h*cfg_w*16+
        32'((int'(cfg_y)*(cfg_stride2?2:1)-(cfg_kernel3&&cfg_y!=0?1:0))>>2)*cfg_w*64;
      group_cursor<=cfg_src+32'(cfg_group_offset)*cfg_h*cfg_w*16+
        32'((int'(cfg_y)*(cfg_stride2?2:1)-(cfg_kernel3&&cfg_y!=0?1:0))>>2)*cfg_w*64;
     end
    end
    BCMD:if(rd_cmd_ready)state<=BDATA;
    BDATA:if(rput)begin
     if(beat[3:0]==15)weight_row<=weight_row+cin;
     if(rd_last)begin
      if(bad_read||rd_error||beat+1!=transfer_words)state<=FAULT;
      else if(ic_group+1==groups)state<=ICMD;
      else begin ic_group<=ic_group+1;weight_row<=12'((ic_group+1)<<4);state<=BCMD;end
     end
    end
    ICMD:if(rd_cmd_ready)state<=IDATA;
    IDATA:if(rput)begin
     for(integer c=0;c<4;c=c+1)bias_word[beat*4+c]<=rd_data[c*32+:32];
     if(rd_last)state<=bad_read||rd_error||beat+1!=transfer_words?FAULT:CHECK;
    end
    CHECK:if(rows_ready)begin ki<=0;ci<=0;kx<=0;ky<=0;state<=EXEC;end else state<=RCMD;
    RCMD:if(rd_cmd_ready)state<=RDATA;
    RDATA:if(rput)begin
     load_index<=load_index+1;
     read_cursor<=read_cursor+16;
     if(load_index[3:0]==15&&((load_x+1)&((LANES<<(stride2?1:0))-1))==0)
       load_column<=load_column+column_step;
     if(rd_last)begin
      if(bad_read||rd_error||beat+1!=transfer_words)state<=FAULT;
      else if(load_index+1==w*4)begin
       load_index<=0;load_column<=0;
       if(load_group+1==groups)begin
        strip_valid[load_strip[0]]<=1;strip_tag[load_strip[0]]<=load_strip;
        load_group<=0;load_strip<=load_strip+1;state<=CHECK;
        strip_cursor<=strip_cursor+(32'(w)<<6);
        source_strip_offset<=source_strip_offset+(32'(w)<<6);
        group_cursor<=strip_cursor+(32'(w)<<6);
        read_cursor<=strip_cursor+(32'(w)<<6);
       end else begin load_group<=load_group+1;state<=RCMD;
        group_cursor<=group_cursor+group_bytes;read_cursor<=group_cursor+group_bytes;
       end
      end else state<=RCMD;
     end
    end
    EXEC:if(issue)begin
     ki<=ki+1;
     if(ci+1==cin)begin ci<=0;if(!kernel3||kx==2)begin kx<=0;ky<=ky+1;end else kx<=kx+1;end
     else ci<=ci+1;
     if(ki+1==ksize)begin drain<=0;state<=DRAIN;end
    end
    DRAIN:if(drain==5)begin retire<=0;state<=RETIRE;end else drain<=drain+1;
    RETIRE:if(retire==LANES-1)begin
     if(x+LANES>=ow)begin
      x<=0;x_column<=0;
      if(y[1:0]==3)begin write_index<=0;state<=WCMD;end
      else begin y<=y+1;pixel_row<=pixel_row+ow;state<=CHECK;end
     end else begin x<=x+LANES;x_column<=x_column+column_step;ki<=0;ci<=0;kx<=0;ky<=0;state<=EXEC;end
    end else retire<=retire+1;
    WCMD:if(wr_cmd_ready)state<=WREAD;
    WREAD:state<=WDATA;
    WDATA:if(wr_ready&&wr_last)state<=WRESP;
    WRESP:if(wr_rsp_valid)begin
     if(wr_rsp_error)begin error<=1;error_code<=4;state<=FAULT;end
     else begin
      write_cursor<=write_cursor+(32'(transfer_words)<<4);
      if(write_index+transfer_words==ow*4)begin
       if(y+1==yend)state<=FINISH;
       else begin y<=y+1;pixel_row<=pixel_row+ow;state<=CHECK;end
      end else begin write_index<=write_index+transfer_words;state<=WCMD;end
     end
    end
    FINISH:state<=IDLE;
    FAULT:state<=FAULT;
    default:begin error<=1;error_code<=6;state<=FAULT;end
   endcase
   if(state!=IDLE&&state!=FINISH&&state!=FAULT&&watchdog>=200000)begin
    error<=1;error_code<=5;state<=FAULT;
   end
  end
 end
`ifndef SYNTHESIS
 always@(posedge clock)if(!reset&&issue)begin
  for(integer l=0;l<LANES;l=l+1)for(integer r=l+1;r<LANES;r=r+1)
   if(!pad[l]&&!pad[r]&&bank_for_lane[l]==bank_for_lane[r])$fatal(1,"ROWTILE_BANK_CONFLICT");
  for(integer b=0;b<LANES;b=b+1)if(a_re[b]&&a_ra[b]>=A_DEPTH)$fatal(1,"ROWTILE_READ_ADDRESS");
  if(a_we)$fatal(1,"ROWTILE_SIMULTANEOUS_FILL_CONSUME");
 end
`endif
endmodule
