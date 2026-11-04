`timescale 1ns/1ps
// PF26 streams -> dedicated channels INSIDE the existing shared DMA.
// No AXI master is instantiated here. All payloads cross through the R17 CDC
// channel; completion is a queued event, never a synchronised pulse.
module npu_shared_dma #(
 parameter [31:0] DDR_LOCAL_BASE = 32'h10000000,
 parameter ARRIVAL_FRONTIER=0,
 parameter ALLOW_READ256=0,localparam RB=ALLOW_READ256?256:128,RK=RB/8
)(
 input wire clk,rst_n,ui_clk,ui_rst_n,clear_error_i,
 input wire[2:0]rd_blocks_i,
 input wire rd_cmd_valid_i,output wire rd_cmd_ready_o,input wire rd_wide_i,
 input wire [31:0] rd_addr_i,input wire [15:0] rd_bytes_i,
 output wire rd_valid_o,input wire rd_ready_i,output wire [63:0] rd_data_o,
 output wire [7:0] rd_keep_o,output wire rd_last_o,rd_error_o,
 output wire rd128_valid_o,input wire rd128_ready_i,output wire[127:0]rd128_data_o,output wire[15:0]rd128_keep_o,
 input wire rd256_i,output wire rd256_valid_o,input wire rd256_ready_i,
 output wire[255:0]rd256_data_o,output wire[31:0]rd256_keep_o,
 input wire wr_compact_i,wr_wide_i,
 input wire wr_cmd_valid_i,output wire wr_cmd_ready_o,
 input wire [31:0] wr_addr_i,input wire [15:0] wr_bytes_i,
 input wire wr_valid_i,output wire wr_ready_o,input wire [127:0] wr_data_i,
 input wire [15:0] wr_keep_i,input wire wr_last_i,
 output wire wr_error_o,fenced_o,busy_o,output reg bus_error_o,
 input wire bg_start_i,input wire [31:0] bg_addr_i,bg_words_i,
 output reg bg_busy_o,output reg [31:0] rd_bytes_count_o,wr_bytes_count_o,
 output wire [31:0] pending_b_o,
 output wire nw_req_o,input wire nw_grant_i,output wire [31:0] nw_addr_o,
 output wire [15:0] nw_beats_o,output wire [255:0] nw_data_o,
 output wire [31:0] nw_strb_o,input wire nw_take_i,nw_done_i,nw_error_i,nw_pending_b_i,
 output wire nr_req_o,input wire nr_grant_i,output wire [31:0] nr_addr_o,
 output wire [15:0] nr_beats_o,input wire [255:0] nr_data_i,
 input wire nr_valid_i,nr_done_i,nr_error_i
);
 // Both reset inputs must assert together for a link flush. Each release is
 // synchronised locally; the SoC wrapper supplies a common reset source.
 reg ra,wa,wbg,rd_error,read_wide,read_quad,write_wide;
 reg bg_pending;
 reg [31:0] bg_addr,bg_words,bg_index;
 reg [31:0] words_left;
 wire rc_ready,wc_ready,wd_ready,rx_valid,rx_ready,done_valid,done_error;
 wire [RB+RK+1:0] rx_payload;
 wire rcmd_valid,wcmd_valid,wd_valid;
 wire [68:0] rcmd_payload;wire[65:0]wcmd_payload;
 wire [144:0] wd_payload;
 wire rcmd_take,wcmd_take,wd_take;
 wire rx_put,rx_space,done_put,done_space;
 wire [RB+RK+1:0] rx_put_payload;
 wire done_put_error;
 wire bg_launch=bg_pending && !wa && wc_ready;
 assign rd_cmd_ready_o=rst_n && !ra && rc_ready;
 assign wr_cmd_ready_o=rst_n && !wa && !bg_busy_o && !bg_start_i && wc_ready;
 wire main_wlaunch=wr_cmd_valid_i && wr_cmd_ready_o;
 assign wr_ready_o=wa && !wbg && words_left!=0 && wd_ready;
 assign rd_valid_o=ra && rx_valid && !read_wide && !read_quad;
 assign rd128_valid_o=ra && rx_valid && read_wide && !read_quad;
 assign rd256_valid_o=ALLOW_READ256 && ra && rx_valid && read_quad;
 generate if(ALLOW_READ256)begin
  assign rd256_data_o=rx_payload[255:0];
  assign rd256_keep_o=rx_payload[RB+:32];
 end else begin assign rd256_data_o=0;assign rd256_keep_o=0;end endgenerate
 assign rd128_data_o=rx_payload[127:0];assign rd128_keep_o=rx_payload[RB+:16];
 assign rd_last_o=rx_payload[RB+RK];assign rd_keep_o=rx_payload[RB+:8];assign rd_data_o=rx_payload[63:0];
 assign rd_error_o=rd_error || (ra && rx_valid && rx_payload[RB+RK+1]);
 wire read_take=read_quad?rd256_ready_i:(read_wide?rd128_ready_i:rd_ready_i);
 assign rx_ready=ra && read_take;
 assign wr_error_o=bus_error_o;
 assign busy_o=ra || wa || bg_busy_o;
 assign fenced_o=!busy_o && pending_b_o==0;
 (* PAP_ASYNC_REG=1, syn_preserve=1 *) reg pb_meta,pb_sync;
 assign pending_b_o={31'd0,pb_sync};
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n)begin pb_meta<=0;pb_sync<=0;end
  else begin pb_meta<=nw_pending_b_i;pb_sync<=pb_meta;end
 end
 axi_cdc_channel #(.WIDTH(69),.FIFO_ADDR_WIDTH(2)) u_rcmd(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(rd_cmd_valid_i&&!ra),.wr_ready_o(rc_ready),
  .wr_payload_i({rd_blocks_i,(ALLOW_READ256!=0 && rd256_i),rd_wide_i,rd_addr_i,16'd0,rd_bytes_i}),.rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),
  .rd_valid_o(rcmd_valid),.rd_ready_i(rcmd_take),.rd_payload_o(rcmd_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(66),.FIFO_ADDR_WIDTH(2)) u_wcmd(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(main_wlaunch||bg_launch),.wr_ready_o(wc_ready),
  .wr_payload_i(bg_launch?{2'b00,bg_addr,(bg_words<<3)}:{wr_wide_i,wr_compact_i,wr_addr_i,16'd0,wr_bytes_i}),
  .rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),.rd_valid_o(wcmd_valid),
  .rd_ready_i(wcmd_take),.rd_payload_o(wcmd_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(145),.FIFO_ADDR_WIDTH(5)) u_wdata(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),
  .wr_valid_i(wa&&words_left!=0&&(wbg||wr_valid_i)),.wr_ready_o(wd_ready),
  .wr_payload_i(wbg?{(words_left==1),16'h00ff,64'd0,(64'h51a7000000000000+{32'd0,bg_index})}:
                         {wr_last_i,wr_keep_i,wr_data_i}),
  .rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),.rd_valid_o(wd_valid),
  .rd_ready_i(wd_take),.rd_payload_o(wd_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(RB+RK+2),.FIFO_ADDR_WIDTH(5)) u_rdata(
  .wr_clk_i(ui_clk),.wr_rst_n_i(ui_rst_n),.wr_valid_i(rx_put),.wr_ready_o(rx_space),
  .wr_payload_i(rx_put_payload),.rd_clk_i(clk),.rd_rst_n_i(rst_n),
  .rd_valid_o(rx_valid),.rd_ready_i(rx_ready),.rd_payload_o(rx_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(1),.FIFO_ADDR_WIDTH(2)) u_wdone(
  .wr_clk_i(ui_clk),.wr_rst_n_i(ui_rst_n),.wr_valid_i(done_put),.wr_ready_o(done_space),
  .wr_payload_i(done_put_error),.rd_clk_i(clk),.rd_rst_n_i(rst_n),
  .rd_valid_o(done_valid),.rd_ready_i(wa),.rd_payload_o(done_error),.rd_empty_o());

 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   ra<=0;wa<=0;wbg<=0;rd_error<=0;read_wide<=0;read_quad<=0;write_wide<=0;bus_error_o<=0;bg_pending<=0;
   bg_busy_o<=0;bg_addr<=0;bg_words<=0;bg_index<=0;words_left<=0;
   rd_bytes_count_o<=0;wr_bytes_count_o<=0;
  end else begin
   if(clear_error_i)begin bus_error_o<=0;rd_bytes_count_o<=0;wr_bytes_count_o<=0;end
   if(rd_cmd_valid_i&&rd_cmd_ready_o)begin
    ra<=1;rd_error<=0;read_wide<=rd_wide_i;read_quad<=ALLOW_READ256!=0 && rd256_i;rd_bytes_count_o<=rd_bytes_count_o+32'(rd_bytes_i)*32'(rd_blocks_i);
   end
   if(ra&&rx_valid)begin
    if(rx_payload[RB+RK+1])begin rd_error<=1;bus_error_o<=1;end
    if(read_take&&rd_last_o)ra<=0;
   end
   // Capture the public one-cycle background request even during a main write.
   if(bg_start_i&&!bg_busy_o)begin
    bg_busy_o<=1;bg_addr<=bg_addr_i;bg_words<=bg_words_i;bg_index<=0;
    if(bg_words_i==0 || bg_words_i>32'h02000000)begin
     bg_pending<=0;bg_busy_o<=0;bus_error_o<=1;
    end else bg_pending<=1;
   end
   if(main_wlaunch)begin
    wa<=1;wbg<=0;write_wide<=wr_wide_i;words_left<=wr_compact_i?(({16'd0,wr_bytes_i}+31)>>5):(wr_wide_i?(({16'd0,wr_bytes_i}+15)>>4):(({16'd0,wr_bytes_i}+7)>>3));
    wr_bytes_count_o<=wr_bytes_count_o+{16'd0,wr_bytes_i};
   end else if(bg_launch)begin wa<=1;wbg<=1;write_wide<=0;words_left<=bg_words;bg_pending<=0;end
   if(wa&&words_left!=0&&wd_ready&&(wbg||wr_valid_i))begin
    words_left<=words_left-1; if(wbg)bg_index<=bg_index+1;
   end
   if(done_valid&&wa)begin
    wa<=0;if(wbg)bg_busy_o<=0;
    if(done_error)bus_error_o<=1;
   end
  end
 end

 function automatic bad_cmd(input [31:0] a,input [31:0] n);
  reg [32:0] ending;
  begin ending={1'b0,a}+{1'b0,n};
   bad_cmd=(n==0)||(a[2:0]!=0)||(a[31:28]!=0)||(ending>33'h010000000);
  end
 endfunction
 function automatic [7:0] chunk_beats(input [31:0] a,input [31:0] n);
  reg [31:0] total,pageleft;
  begin total=(n+{27'd0,a[4:0]}+31)>>5;pageleft=(4096-{20'd0,a[11:5],5'd0})>>5;
   if(total>128)total=128;if(total>pageleft)total=pageleft;
   chunk_beats=total[7:0];
  end
 endfunction
 function automatic [4:0] read_chunk_beats(input [31:0] a,input [31:0] n);
  reg [31:0] total,pageleft;
  begin total=(n+{27'd0,a[4:0]}+31)>>5;pageleft=(4096-{20'd0,a[11:5],5'd0})>>5;
   if(total>16)total=16;if(total>pageleft)total=pageleft;
   read_chunk_beats=total[4:0];
  end
 endfunction
 function automatic [7:0] byte_keep(input [31:0] n);
  begin byte_keep=(n>=8)?8'hff:(8'hff>>(8-n[3:0]));end
 endfunction


 generate if(ARRIVAL_FRONTIER)begin:arrival_frontier

 // Reserve an entire native burst before grant. Returned beats publish into
 // one128-word ring at their physical write edge; no whole-burst ready bit.
 // The async1R/clocked1W LUTRAM is local to UI; the existing CDC carries the
 // complete payload/keep/last/error bundle. Feature/A publication is unchanged.
 localparam R_IDLE=0,R_RUN=1,R_BAD=4;
 localparam RF_WAIT=0,RF_REQ=1,RF_BUS=2;
 reg[2:0]rs;reg[1:0]rfs;
 reg[31:0]raddr,rleft,rfaddr,rfleft,rfblockbase,rblockbytes;
 reg[2:0]rblocks_left,rfblocks_left;
 reg[6:0]rbeats,rrecv;
 reg[6:0]write_ptr,read_ptr;reg[7:0]ring_count;
 reg[1:0]subword;reg rwide,rquad,rerr;
 (* syn_ramstyle="lut_ram" *)reg[255:0]ring_payload[0:127];
 wire[31:0]read_step=rquad?32'd32:(rwide?32'd16:32'd8);
 wire[2:0]word_step=rquad?3'd4:(rwide?3'd2:3'd1);
 function automatic[6:0]arrival_chunk(input[31:0]a,n,input quad);
  reg[31:0]total,pageleft,limit;
  begin
   total=(n+{27'd0,a[4:0]}+31)>>5;
   pageleft=(4096-{20'd0,a[11:5],5'd0})>>5;limit=quad?64:16;
   if(total>limit)total=limit;if(total>pageleft)total=pageleft;
   return total[6:0];
  end
 endfunction
 wire[6:0]next_beats=arrival_chunk(rfaddr,rfleft,rquad);
 wire[31:0]fetch_capacity=(32'(rbeats)<<5)-32'(rfaddr[4:0]);
 wire[31:0]fetch_bytes=rfleft<fetch_capacity?rfleft:fetch_capacity;
 wire receiving=rs==R_RUN&&rfs==RF_BUS&&nr_valid_i;
 wire native_bad=rs==R_RUN&&rfs==RF_BUS&&nr_done_i&&
                  (rerr||nr_error_i||rrecv+(nr_valid_i?1:0)!=rbeats);
 wire descriptor_last=rleft<=read_step&&rblocks_left==1;
 // Last must wait for real native completion, including its error status.
 wire native_finished=rfleft==0&&rfs==RF_WAIT&&rfblocks_left==1;
 wire emit=rs==R_RUN&&ring_count!=0&&!native_bad&&
           (!descriptor_last||native_finished);
 wire release_word=emit&&rx_space&&
                   (rleft<=read_step||{1'b0,subword}+word_step==4);
 wire[255:0]shifted=ring_payload[read_ptr]>>(subword*64);
 wire[RK-1:0]keep_value=rquad?RK'((rleft>=32)?32'hffffffff:(32'hffffffff>>(32-rleft[5:0]))):
      RK'(rwide?((rleft>=16)?16'hffff:(16'hffff>>(16-rleft[4:0]))):byte_keep(rleft));
 wire[RB-1:0]data_value=rquad?RB'(shifted):RB'(rwide?shifted[127:0]:{64'd0,shifted[63:0]});
 assign rcmd_take=rs==R_IDLE;
 assign nr_req_o=rs==R_RUN&&rfs==RF_REQ;
 assign nr_addr_o={rfaddr[31:5],5'd0};assign nr_beats_o={9'd0,rbeats};
 assign rx_put=rs==R_BAD||emit;
 assign rx_put_payload=rs==R_BAD?{1'b1,1'b1,{RK{1'b0}},{RB{1'b0}}}:
                  {rerr,descriptor_last,keep_value,data_value};
 always@(posedge ui_clk)if(receiving)ring_payload[write_ptr]<=nr_data_i;
 always@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)begin
   rs<=R_IDLE;rfs<=RF_WAIT;raddr<=0;rleft<=0;rfaddr<=0;rfleft<=0;rfblockbase<=0;rblockbytes<=0;
   rblocks_left<=1;rfblocks_left<=1;rbeats<=0;rrecv<=0;
   write_ptr<=0;read_ptr<=0;ring_count<=0;subword<=0;rwide<=0;rquad<=0;rerr<=0;
  end else begin
   case({receiving,release_word})
    2'b10:ring_count<=ring_count+1'b1;
    2'b01:ring_count<=ring_count-1'b1;
    default:;
   endcase
   if(receiving)write_ptr<=write_ptr+1'b1;
   if(release_word)read_ptr<=read_ptr+1'b1;
   case(rs)
    R_IDLE:if(rcmd_valid)begin
     raddr<=DDR_LOCAL_BASE+rcmd_payload[63:32];rleft<=rcmd_payload[31:0];
     rfaddr<=DDR_LOCAL_BASE+rcmd_payload[63:32];rfleft<=rcmd_payload[31:0];
     rfblockbase<=DDR_LOCAL_BASE+rcmd_payload[63:32];rblockbytes<=rcmd_payload[31:0];
     rblocks_left<=rcmd_payload[68:66];rfblocks_left<=rcmd_payload[68:66];
     rwide<=rcmd_payload[64];rquad<=rcmd_payload[65];rerr<=0;rfs<=RF_WAIT;
     write_ptr<=0;read_ptr<=0;ring_count<=0;subword<=rcmd_payload[36:35];
     rs<=(bad_cmd(rcmd_payload[63:32],rcmd_payload[31:0])||
       rcmd_payload[68:66]==0||rcmd_payload[68:66]>4||
       (rcmd_payload[68:66]>1&&(!rcmd_payload[64]||rcmd_payload[3:0]!=0||rcmd_payload[31:0]>4096||
        ({1'b0,rcmd_payload[63:32]}+{1'b0,rcmd_payload[31:0]}+
         ((33'(rcmd_payload[68:66])-1)<<12)>33'h010000000)))||
       (rcmd_payload[64]&&rcmd_payload[35:32]!=0)||
       (rcmd_payload[65]&&(!ALLOW_READ256||rcmd_payload[36:32]!=0)))?R_BAD:R_RUN;
    end
    R_RUN:begin
     case(rfs)
      RF_WAIT:if(rfleft!=0&&32'(ring_count)+32'(next_beats)<=128)begin
       rbeats<=next_beats;rrecv<=0;rfs<=RF_REQ;
      end
      RF_REQ:if(nr_grant_i)begin rfs<=RF_BUS;rrecv<=0;end
      RF_BUS:begin
       if(nr_valid_i)rrecv<=rrecv+1'b1;
       if(nr_error_i)rerr<=1;
       if(nr_done_i)begin
        if(native_bad)begin rs<=R_BAD;rerr<=1;end
        if(fetch_bytes==rfleft&&rfblocks_left>1)begin
         rfaddr<=rfblockbase+4096;rfblockbase<=rfblockbase+4096;
         rfleft<=rblockbytes;rfblocks_left<=rfblocks_left-1'b1;
        end else begin rfaddr<=rfaddr+fetch_bytes;rfleft<=rfleft-fetch_bytes;end
        rfs<=RF_WAIT;
       end
      end
      default:rfs<=RF_WAIT;
     endcase
     if(emit&&rx_space)begin
      raddr<=raddr+read_step;rleft<=rleft>read_step?rleft-read_step:0;
      if(rleft<=read_step)begin
       if(rblocks_left==1)rs<=R_IDLE;
       else begin
        rblocks_left<=rblocks_left-1'b1;rleft<=rblockbytes;
        raddr<=raddr+4096-rblockbytes+read_step;
        subword<=(raddr+4096-rblockbytes+read_step)>>3;
       end
      end else if(release_word)subword<=0;
      else subword<=2'({1'b0,subword}+word_step);
     end
    end
    R_BAD:if(rx_space)begin rs<=R_IDLE;ring_count<=0;end
    default:rs<=R_IDLE;
   endcase
  end
 end
`ifndef SYNTHESIS
 always@(posedge ui_clk)if(ui_rst_n&&rs==R_RUN)begin
  if(ring_count>128)$fatal(1,"arrival frontier ring overflow");
  if(receiving&&ring_count==128&&!release_word)$fatal(1,"native burst exceeded reserved ring space");
  if(receiving&&emit&&write_ptr==read_ptr)$fatal(1,"arrival RAM read/write alias");
  if(receiving&&rrecv>=rbeats)$fatal(1,"native burst extra beat");
  if(nr_req_o&&(nr_beats_o==0||nr_beats_o>64||nr_addr_o[11:0]+32'(nr_beats_o)*32>4096))
   $fatal(1,"arrival native burst boundary violation");
  if(emit&&descriptor_last&&!native_finished)$fatal(1,"arrival last before native completion");
 end
`endif

 end else begin:complete_chunk_read
 // Two bounded16-beat read chunks. The native bus never waits for CDC
 // emission; a bank is reserved before a request and remains occupied
 // until its final emitted word. Fetch and emit cursors are independent.
 // No request size, native master, DDR model, output ABI or error/Fence
 // semantics changes. All data/keep/last/error metadata stays together.
 localparam R_IDLE=0,R_RUN=1,R_BAD=4;
 localparam RF_WAIT=0,RF_REQ=1,RF_BUS=2;
 reg [2:0]rs;
 reg [1:0]rfs;
 reg [31:0]raddr,rleft,rfaddr,rfleft,rfblockbase;
 reg[31:0]rblockbytes;reg[2:0]rblocks_left,rfblocks_left;
 reg [4:0]rbeats,rrecv;
 reg [5:0]rword;
 reg rerr,rwide,rquad,rferr,read_fill_bank,read_exec_bank,read_emitting;
 reg [1:0]read_ready_bank;
 reg [4:0]read_bank_beats[0:1];
 reg [1:0]read_bank_skip[0:1];
 reg [1:0]read_bank_error;
 wire[31:0]read_step=rquad?32'd32:(rwide?32'd16:32'd8);
 wire[6:0]word_step=rquad?7'd4:(rwide?7'd2:7'd1);
 wire[15:0]wide_keep=(rleft>=16)?16'hffff:(16'hffff>>(16-rleft[4:0]));
 wire[31:0]fetch_capacity=({27'd0,rbeats}<<5)-{27'd0,rfaddr[4:0]};
 wire[31:0]fetch_bytes=rfleft<fetch_capacity?rfleft:fetch_capacity;
 // One write and one asynchronous read, always to disjoint chunk banks.
 // Only512 extra payload bytes per instantiated read DMA, no unbounded FIFO.
 reg [255:0]rmem[0:31];
 assign rcmd_take=(rs==R_IDLE);
 assign nr_req_o=(rs==R_RUN&&rfs==RF_REQ);
 assign nr_addr_o={rfaddr[31:5],5'd0};
 assign nr_beats_o={11'd0,rbeats};
 assign rx_put=(rs==R_RUN&&read_emitting)||(rs==R_BAD);
 wire[255:0]rshift=rmem[{read_exec_bank,rword[5:2]}]>>(rword[1:0]*64);
 wire[RK-1:0]read_keep=rquad?RK'((rleft>=32)?32'hffffffff:(32'hffffffff>>(32-rleft[5:0]))):
         RK'(rwide?wide_keep:{8'd0,byte_keep(rleft)});
 wire[RB-1:0]read_payload=rquad?RB'(rshift):RB'(rwide?rshift[127:0]:{64'd0,rshift[63:0]});
 assign rx_put_payload=(rs==R_BAD)?{1'b1,1'b1,{RK{1'b0}},{RB{1'b0}}}:
        {rerr,(rleft<=read_step&&rblocks_left==1),read_keep,read_payload};
 always@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)begin
   rs<=R_IDLE;rfs<=RF_WAIT;raddr<=0;rleft<=0;rfaddr<=0;rfleft<=0;rfblockbase<=0;rblockbytes<=0;rblocks_left<=1;rfblocks_left<=1;
   rbeats<=0;rrecv<=0;rword<=0;rerr<=0;rwide<=0;rquad<=0;rferr<=0;
   read_fill_bank<=0;read_exec_bank<=0;read_emitting<=0;read_ready_bank<=0;
   read_bank_beats[0]<=0;read_bank_beats[1]<=0;
   read_bank_skip[0]<=0;read_bank_skip[1]<=0;read_bank_error<=0;
  end else case(rs)
   R_IDLE:if(rcmd_valid)begin
    raddr<=DDR_LOCAL_BASE+rcmd_payload[63:32];rleft<=rcmd_payload[31:0];
    rfblockbase<=DDR_LOCAL_BASE+rcmd_payload[63:32];rblockbytes<=rcmd_payload[31:0];
    rblocks_left<=rcmd_payload[68:66];rfblocks_left<=rcmd_payload[68:66];
    rfaddr<=DDR_LOCAL_BASE+rcmd_payload[63:32];rfleft<=rcmd_payload[31:0];
    rerr<=0;rwide<=rcmd_payload[64];rquad<=rcmd_payload[65];rferr<=0;rfs<=RF_WAIT;
    read_fill_bank<=0;read_exec_bank<=0;read_emitting<=0;read_ready_bank<=0;
    rs<=(bad_cmd(rcmd_payload[63:32],rcmd_payload[31:0]) ||
         rcmd_payload[68:66]==0||rcmd_payload[68:66]>4 ||
         (rcmd_payload[68:66]>1&&(!rcmd_payload[64]||rcmd_payload[3:0]!=0||rcmd_payload[31:0]>4096||
          ({1'b0,rcmd_payload[63:32]}+{1'b0,rcmd_payload[31:0]}+
           ((33'(rcmd_payload[68:66])-1)<<12)>33'h010000000))) ||
         (rcmd_payload[64]&&rcmd_payload[35:32]!=0)||
         (rcmd_payload[65]&&(!ALLOW_READ256||rcmd_payload[36:32]!=0)))?R_BAD:R_RUN;
   end
   R_RUN:begin
    case(rfs)
     RF_WAIT:if(rfleft!=0&&!read_ready_bank[read_fill_bank])begin
      rbeats<=read_chunk_beats(rfaddr,rfleft);rrecv<=0;rferr<=0;rfs<=RF_REQ;
     end
     RF_REQ:if(nr_grant_i)begin rfs<=RF_BUS;rrecv<=0;rferr<=0;end
     RF_BUS:begin
      if(nr_valid_i)begin rmem[{read_fill_bank,rrecv[3:0]}]<=nr_data_i;rrecv<=rrecv+1;end
      if(nr_error_i)rferr<=1;
      if(nr_done_i)begin
       read_bank_beats[read_fill_bank]<=rbeats;
       read_bank_skip[read_fill_bank]<=rfaddr[4:3];
       read_bank_error[read_fill_bank]<=rferr||nr_error_i||rrecv+(nr_valid_i?1:0)!=rbeats;
       read_ready_bank[read_fill_bank]<=1;
       if(fetch_bytes==rfleft&&rfblocks_left>1)begin
        rfaddr<=rfblockbase+4096;rfblockbase<=rfblockbase+4096;
        rfleft<=rblockbytes;rfblocks_left<=rfblocks_left-1;
       end else begin rfaddr<=rfaddr+fetch_bytes;rfleft<=rfleft-fetch_bytes;end
       read_fill_bank<=!read_fill_bank;rfs<=RF_WAIT;
      end
     end
     default:rfs<=RF_WAIT;
    endcase
    if(!read_emitting&&read_ready_bank[read_exec_bank])begin
     read_emitting<=1;rword<={4'd0,read_bank_skip[read_exec_bank]};
     rerr<=read_bank_error[read_exec_bank];
    end
    if(read_emitting&&rx_space)begin
     rleft<=rleft>read_step?rleft-read_step:0;raddr<=raddr+read_step;
     if(rleft<=read_step)begin
      read_ready_bank[read_exec_bank]<=0;read_emitting<=0;
      if(rblocks_left==1)rs<=R_IDLE;
      else begin
       rblocks_left<=rblocks_left-1;rleft<=rblockbytes;
       raddr<=raddr+4096-rblockbytes+read_step;
       read_exec_bank<=!read_exec_bank;rword<=0;
      end
     end else if({1'b0,rword}+word_step=={read_bank_beats[read_exec_bank],2'b00})begin
      read_ready_bank[read_exec_bank]<=0;read_emitting<=0;
      read_exec_bank<=!read_exec_bank;rword<=0;
     end else rword<=rword+word_step;
    end
   end
   R_BAD:if(rx_space)rs<=R_IDLE;
   default:rs<=R_IDLE;
  endcase
 end
`ifndef SYNTHESIS
 always@(posedge ui_clk)if(ui_rst_n&&rs==R_RUN)begin
  if(rfs==RF_BUS&&read_emitting&&read_fill_bank==read_exec_bank)
   $fatal(1,"pingpong read/write chunk alias");
  if(rfs==RF_BUS&&nr_valid_i&&rrecv>=rbeats)
   $fatal(1,"pingpong native read overflow");
  if(read_emitting&&!read_ready_bank[read_exec_bank])
   $fatal(1,"pingpong emission without complete chunk");
  if(read_emitting&&rx_space&&rleft<=read_step&&rblocks_left==1&&(rfleft!=0||rfs!=RF_WAIT||rfblocks_left!=1))
   $fatal(1,"pingpong final word before all native requests complete");
 end
`endif

 end endgenerate

 // Write chunk is collected in full before grant: no FIFO starvation of the
 // shared video/CPU/SD interface. The owner stays busy through BRESP.
 localparam W_IDLE=0,W_ZERO=1,W_FILL=2,W_REQ=3,W_BUS=4,W_DONE=5,W_BAD=6;
 reg [2:0] ws;
 reg [31:0] waddr,wleft;
 reg [7:0] wbeats,wzero,wsend;
 reg [8:0] wword;
 reg werr,wcompact,wwide;
 wire compact_bad_w=wcmd_payload[64] && (wcmd_payload[36:32]!=0 || wcmd_payload[4:0]!=0);
 wire bad_write_w=bad_cmd(wcmd_payload[63:32],wcmd_payload[31:0]) || compact_bad_w || (wcmd_payload[65] && (wcmd_payload[64] || wcmd_payload[35:32]!=0));
 wire[31:0]write_step_w=wcompact?32'd32:(wwide?32'd16:32'd8);
 wire write_final_w=wleft<=write_step_w;
 wire[255:0]compact_line_w={104'd0,wd_payload[47:24],104'd0,wd_payload[23:0]};
 reg[255:0] assemble_data;
 reg[31:0] assemble_keep;
 reg[255:0] packed_data_w;
 reg[31:0] packed_keep_w;
 always@*begin
  packed_data_w=assemble_data;packed_keep_w=assemble_keep;
  if(wwide)begin
   packed_data_w[wword[1]*128+:128]=wd_payload[127:0];
   packed_keep_w[wword[1]*16+:16]=wd_payload[143:128] & (wleft>=16?16'hffff:(16'hffff>>(16-wleft)));
  end else begin
   packed_data_w[wword[1:0]*64+:64]=wd_payload[63:0];
   packed_keep_w[wword[1:0]*8+:8]=wd_payload[135:128]&byte_keep(wleft);
  end
 end
 (* ram_style="block" *) reg [255:0] wmem[0:127];
 (* ram_style="block" *) reg [31:0] smem[0:127];
 reg[255:0] wline;reg[31:0] sline;
 wire[6:0] wread_index=wsend[6:0]+7'(ws==W_BUS && nw_take_i);
 always@(posedge ui_clk)begin wline<=wmem[wread_index];sline<=smem[wread_index];end
 assign wcmd_take=(ws==W_IDLE);
 assign wd_take=(ws==W_FILL)||(ws==W_BAD);
 assign nw_req_o=(ws==W_REQ);
 // Address remains stable while filling/draining; waddr tracks next payload.
 reg [31:0] wchunk_addr;
 assign nw_addr_o=wchunk_addr;
 assign nw_beats_o={8'd0,wbeats};
 assign nw_data_o=wline;
 assign nw_strb_o=sline;
 assign done_put=(ws==W_DONE);
 assign done_put_error=werr;
 always @(posedge ui_clk or negedge ui_rst_n) begin
  if(!ui_rst_n)begin
   wcompact<=0;wwide<=0;ws<=W_IDLE;waddr<=0;wleft<=0;wbeats<=0;wzero<=0;wsend<=0;wword<=0;werr<=0;wchunk_addr<=0;assemble_data<=0;assemble_keep<=0;
  end else case(ws)
   W_IDLE:if(wcmd_valid)begin
    wcompact<=wcmd_payload[64];wwide<=wcmd_payload[65];
    waddr<=DDR_LOCAL_BASE+wcmd_payload[63:32];wleft<=wcmd_payload[31:0];assemble_data<=0;assemble_keep<=0;
    wchunk_addr<=DDR_LOCAL_BASE+{wcmd_payload[63:37],5'd0};
    wbeats<=chunk_beats(wcmd_payload[63:32],wcmd_payload[31:0]);
    wword<={7'd0,wcmd_payload[36:35]};wzero<=0;werr<=bad_write_w;
    if(wcmd_payload[31:0]==0)ws<=W_DONE;
    else ws<=bad_write_w?W_BAD:W_FILL;
   end
   W_FILL:if(wd_valid)begin
    if(wcompact)begin
     wmem[wword[8:2]]<=compact_line_w;smem[wword[8:2]]<=32'hffffffff;
     if(wd_payload[143:128]!=16'h003f)werr<=1;
    end else if((wwide?wword[1:0]==2:wword[1:0]==3) || write_final_w)begin
     wmem[wword[8:2]]<=packed_data_w;smem[wword[8:2]]<=packed_keep_w;
     assemble_data<=0;assemble_keep<=0;
    end else begin assemble_data<=packed_data_w;assemble_keep<=packed_keep_w;end
    if(wd_payload[144]!=write_final_w)werr<=1;
    wleft<=write_final_w?0:wleft-write_step_w;waddr<=waddr+write_step_w;
    if(write_final_w||{1'b0,wword}+(wcompact?4:(wwide?2:1))=={wbeats,2'b00})begin ws<=W_REQ;wsend<=0;end
    else wword<=wword+(wcompact?4:(wwide?2:1));
   end
   W_REQ:if(nw_grant_i)ws<=W_BUS;
   W_BUS:begin
    if(nw_take_i)wsend<=wsend+1;
    if(nw_error_i)werr<=1;
    if(nw_done_i)begin
     if(wleft==0)ws<=W_DONE;
     else begin
      wchunk_addr<={waddr[31:5],5'd0};wbeats<=chunk_beats(waddr,wleft);
      wword<=0;wzero<=0;assemble_data<=0;assemble_keep<=0;ws<=W_FILL;
     end
    end
   end
   W_DONE:if(done_space)ws<=W_IDLE;
   W_BAD:if(wd_valid)begin
    if(write_final_w)begin wleft<=0;ws<=W_DONE;end else wleft<=wleft-write_step_w;
   end
   default:ws<=W_IDLE;
  endcase
 end
endmodule
