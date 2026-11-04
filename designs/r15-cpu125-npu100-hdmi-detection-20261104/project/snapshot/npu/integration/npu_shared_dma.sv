`timescale 1ns/1ps
// PF26 streams -> dedicated channels INSIDE the existing shared DMA.
// No AXI master is instantiated here. All payloads cross through the R17 CDC
// channel; completion is a queued event, never a synchronised pulse.
module npu_shared_dma #(
 parameter [31:0] DDR_LOCAL_BASE = 32'h10000000
)(
 input wire clk,rst_n,ui_clk,ui_rst_n,clear_error_i,
 input wire rd_cmd_valid_i,output wire rd_cmd_ready_o,
 input wire [31:0] rd_addr_i,input wire [15:0] rd_bytes_i,
 output wire rd_valid_o,input wire rd_ready_i,output wire [63:0] rd_data_o,
 output wire [7:0] rd_keep_o,output wire rd_last_o,rd_error_o,
 input wire wr_cmd_valid_i,output wire wr_cmd_ready_o,
 input wire [31:0] wr_addr_i,input wire [15:0] wr_bytes_i,
 input wire wr_valid_i,output wire wr_ready_o,input wire [63:0] wr_data_i,
 input wire [7:0] wr_keep_i,input wire wr_last_i,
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
 reg ra,wa,wbg,rd_error;
 reg bg_pending;
 reg [31:0] bg_addr,bg_words,bg_index;
 reg [31:0] words_left;
 wire rc_ready,wc_ready,wd_ready,rx_valid,rx_ready,done_valid,done_error;
 wire [73:0] rx_payload;
 wire rcmd_valid,wcmd_valid,wd_valid;
 wire [63:0] rcmd_payload,wcmd_payload;
 wire [72:0] wd_payload;
 wire rcmd_take,wcmd_take,wd_take;
 wire rx_put,rx_space,done_put,done_space;
 wire [73:0] rx_put_payload;
 wire done_put_error;
 wire bg_launch=bg_pending && !wa && wc_ready;
 assign rd_cmd_ready_o=rst_n && !ra && rc_ready;
 assign wr_cmd_ready_o=rst_n && !wa && !bg_busy_o && !bg_start_i && wc_ready;
 wire main_wlaunch=wr_cmd_valid_i && wr_cmd_ready_o;
 assign wr_ready_o=wa && !wbg && words_left!=0 && wd_ready;
 assign rd_valid_o=ra && rx_valid;
 assign {rd_last_o,rd_keep_o,rd_data_o}=rx_payload[72:0];
 assign rd_error_o=rd_error || (ra && rx_valid && rx_payload[73]);
 assign rx_ready=ra && rd_ready_i;
 assign wr_error_o=bus_error_o;
 assign busy_o=ra || wa || bg_busy_o;
 assign fenced_o=!busy_o && pending_b_o==0;
 (* PAP_ASYNC_REG=1, syn_preserve=1 *) reg pb_meta,pb_sync;
 assign pending_b_o={31'd0,pb_sync};
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n)begin pb_meta<=0;pb_sync<=0;end
  else begin pb_meta<=nw_pending_b_i;pb_sync<=pb_meta;end
 end
 axi_cdc_channel #(.WIDTH(64),.FIFO_ADDR_WIDTH(2)) u_rcmd(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(rd_cmd_valid_i&&!ra),.wr_ready_o(rc_ready),
  .wr_payload_i({rd_addr_i,16'd0,rd_bytes_i}),.rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),
  .rd_valid_o(rcmd_valid),.rd_ready_i(rcmd_take),.rd_payload_o(rcmd_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(64),.FIFO_ADDR_WIDTH(2)) u_wcmd(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(main_wlaunch||bg_launch),.wr_ready_o(wc_ready),
  .wr_payload_i(bg_launch?{bg_addr,(bg_words<<3)}:{wr_addr_i,16'd0,wr_bytes_i}),
  .rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),.rd_valid_o(wcmd_valid),
  .rd_ready_i(wcmd_take),.rd_payload_o(wcmd_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(73),.FIFO_ADDR_WIDTH(5)) u_wdata(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),
  .wr_valid_i(wa&&words_left!=0&&(wbg||wr_valid_i)),.wr_ready_o(wd_ready),
  .wr_payload_i(wbg?{(words_left==1),8'hff,(64'h51a7000000000000+{32'd0,bg_index})}:
                         {wr_last_i,wr_keep_i,wr_data_i}),
  .rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),.rd_valid_o(wd_valid),
  .rd_ready_i(wd_take),.rd_payload_o(wd_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(74),.FIFO_ADDR_WIDTH(5)) u_rdata(
  .wr_clk_i(ui_clk),.wr_rst_n_i(ui_rst_n),.wr_valid_i(rx_put),.wr_ready_o(rx_space),
  .wr_payload_i(rx_put_payload),.rd_clk_i(clk),.rd_rst_n_i(rst_n),
  .rd_valid_o(rx_valid),.rd_ready_i(rx_ready),.rd_payload_o(rx_payload),.rd_empty_o());
 axi_cdc_channel #(.WIDTH(1),.FIFO_ADDR_WIDTH(2)) u_wdone(
  .wr_clk_i(ui_clk),.wr_rst_n_i(ui_rst_n),.wr_valid_i(done_put),.wr_ready_o(done_space),
  .wr_payload_i(done_put_error),.rd_clk_i(clk),.rd_rst_n_i(rst_n),
  .rd_valid_o(done_valid),.rd_ready_i(wa),.rd_payload_o(done_error),.rd_empty_o());

 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   ra<=0;wa<=0;wbg<=0;rd_error<=0;bus_error_o<=0;bg_pending<=0;
   bg_busy_o<=0;bg_addr<=0;bg_words<=0;bg_index<=0;words_left<=0;
   rd_bytes_count_o<=0;wr_bytes_count_o<=0;
  end else begin
   if(clear_error_i)begin bus_error_o<=0;rd_bytes_count_o<=0;wr_bytes_count_o<=0;end
   if(rd_cmd_valid_i&&rd_cmd_ready_o)begin
    ra<=1;rd_error<=0;rd_bytes_count_o<=rd_bytes_count_o+{16'd0,rd_bytes_i};
   end
   if(ra&&rx_valid)begin
    if(rx_payload[73])begin rd_error<=1;bus_error_o<=1;end
    if(rd_ready_i&&rd_last_o)ra<=0;
   end
   // Capture the public one-cycle background request even during a main write.
   if(bg_start_i&&!bg_busy_o)begin
    bg_busy_o<=1;bg_addr<=bg_addr_i;bg_words<=bg_words_i;bg_index<=0;
    if(bg_words_i==0 || bg_words_i>32'h02000000)begin
     bg_pending<=0;bg_busy_o<=0;bus_error_o<=1;
    end else bg_pending<=1;
   end
   if(main_wlaunch)begin
    wa<=1;wbg<=0;words_left<=({16'd0,wr_bytes_i}+7)>>3;
    wr_bytes_count_o<=wr_bytes_count_o+{16'd0,wr_bytes_i};
   end else if(bg_launch)begin wa<=1;wbg<=1;words_left<=bg_words;bg_pending<=0;end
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
 function automatic [4:0] chunk_beats(input [31:0] a,input [31:0] n);
  reg [31:0] total,pageleft;
  begin total=(n+{27'd0,a[4:0]}+31)>>5;pageleft=(4096-{20'd0,a[11:5],5'd0})>>5;
   if(total>16)total=16;if(total>pageleft)total=pageleft;
   chunk_beats=total[4:0];
  end
 endfunction
 function automatic [7:0] byte_keep(input [31:0] n);
  begin byte_keep=(n>=8)?8'hff:(8'hff>>(8-n[3:0]));end
 endfunction

 // Read chunk buffer: physical bus never waits for the NPU to drain a chunk.
 localparam R_IDLE=0,R_REQ=1,R_BUS=2,R_EMIT=3,R_BAD=4;
 reg [2:0] rs;
 reg [31:0] raddr,rleft;
 reg [4:0] rbeats,rrecv;
 reg [5:0] rword;
 reg rerr;
 reg [255:0] rmem[0:15];
 assign rcmd_take=(rs==R_IDLE);
 assign nr_req_o=(rs==R_REQ);
 assign nr_addr_o={raddr[31:5],5'd0};
 assign nr_beats_o={11'd0,rbeats};
 assign rx_put=(rs==R_EMIT)||(rs==R_BAD);
 wire [255:0] rshift=rmem[rword[5:2]]>>(rword[1:0]*64);
 assign rx_put_payload=(rs==R_BAD)?{1'b1,1'b1,8'd0,64'd0}:
        {rerr,(rleft<=8),byte_keep(rleft),rshift[63:0]};
 always @(posedge ui_clk or negedge ui_rst_n) begin
  if(!ui_rst_n)begin rs<=R_IDLE;raddr<=0;rleft<=0;rbeats<=0;rrecv<=0;rword<=0;rerr<=0;end
  else case(rs)
   R_IDLE:if(rcmd_valid)begin
    raddr<=DDR_LOCAL_BASE+rcmd_payload[63:32];rleft<=rcmd_payload[31:0];rerr<=0;
    rbeats<=chunk_beats(rcmd_payload[63:32],rcmd_payload[31:0]);
    rword<={4'd0,rcmd_payload[36:35]};rrecv<=0;
    rs<=bad_cmd(rcmd_payload[63:32],rcmd_payload[31:0])?R_BAD:R_REQ;
   end
   R_REQ:if(nr_grant_i)begin rs<=R_BUS;rrecv<=0;rerr<=0;end
   R_BUS:begin
    if(nr_valid_i)begin rmem[rrecv[3:0]]<=nr_data_i;rrecv<=rrecv+1;end
    if(nr_error_i)rerr<=1;
    if(nr_done_i)rs<=R_EMIT;
   end
   R_EMIT:if(rx_space)begin
    rleft<=(rleft>8)?rleft-8:0;raddr<=raddr+8;
    if(rleft<=8)rs<=R_IDLE;
    else if({1'b0,rword}+1=={rbeats,2'b00})begin
     rbeats<=chunk_beats(raddr+8,rleft-8);rword<=0;rs<=R_REQ;
    end else rword<=rword+1;
   end
   R_BAD:if(rx_space)rs<=R_IDLE;
   default:rs<=R_IDLE;
  endcase
 end

 // Write chunk is collected in full before grant: no FIFO starvation of the
 // shared video/CPU/SD interface. The owner stays busy through BRESP.
 localparam W_IDLE=0,W_ZERO=1,W_FILL=2,W_REQ=3,W_BUS=4,W_DONE=5,W_BAD=6;
 reg [2:0] ws;
 reg [31:0] waddr,wleft;
 reg [4:0] wbeats,wzero,wsend;
 reg [5:0] wword;
 reg werr;
 reg [255:0] wmem[0:15];reg [31:0] smem[0:15];
 assign wcmd_take=(ws==W_IDLE);
 assign wd_take=(ws==W_FILL)||(ws==W_BAD);
 assign nw_req_o=(ws==W_REQ);
 // Address remains stable while filling/draining; waddr tracks next payload.
 reg [31:0] wchunk_addr;
 assign nw_addr_o=wchunk_addr;
 assign nw_beats_o={11'd0,wbeats};
 assign nw_data_o=wmem[wsend[3:0]];
 assign nw_strb_o=smem[wsend[3:0]];
 assign done_put=(ws==W_DONE);
 assign done_put_error=werr;
 always @(posedge ui_clk or negedge ui_rst_n) begin
  if(!ui_rst_n)begin
   ws<=W_IDLE;waddr<=0;wleft<=0;wbeats<=0;wzero<=0;wsend<=0;wword<=0;werr<=0;wchunk_addr<=0;
  end else case(ws)
   W_IDLE:if(wcmd_valid)begin
    waddr<=DDR_LOCAL_BASE+wcmd_payload[63:32];wleft<=wcmd_payload[31:0];
    wchunk_addr<=DDR_LOCAL_BASE+{wcmd_payload[63:37],5'd0};
    wbeats<=chunk_beats(wcmd_payload[63:32],wcmd_payload[31:0]);
    wword<={4'd0,wcmd_payload[36:35]};wzero<=0;werr<=bad_cmd(wcmd_payload[63:32],wcmd_payload[31:0]);
    if(wcmd_payload[31:0]==0)ws<=W_DONE;
    else ws<=bad_cmd(wcmd_payload[63:32],wcmd_payload[31:0])?W_BAD:W_ZERO;
   end
   W_ZERO:begin
    wmem[wzero[3:0]]<=0;smem[wzero[3:0]]<=0;
    if(wzero+1==wbeats)ws<=W_FILL;else wzero<=wzero+1;
   end
   W_FILL:if(wd_valid)begin
    wmem[wword[5:2]][wword[1:0]*64+:64]<=wd_payload[63:0];
    smem[wword[5:2]][wword[1:0]*8+:8]<=wd_payload[71:64]&byte_keep(wleft);
    if(wd_payload[72]!=(wleft<=8))werr<=1;
    wleft<=(wleft>8)?wleft-8:0;waddr<=waddr+8;
    if(wleft<=8||{1'b0,wword}+1=={wbeats,2'b00})begin ws<=W_REQ;wsend<=0;end
    else wword<=wword+1;
   end
   W_REQ:if(nw_grant_i)ws<=W_BUS;
   W_BUS:begin
    if(nw_take_i)wsend<=wsend+1;
    if(nw_error_i)werr<=1;
    if(nw_done_i)begin
     if(wleft==0)ws<=W_DONE;
     else begin
      wchunk_addr<={waddr[31:5],5'd0};wbeats<=chunk_beats(waddr,wleft);
      wword<=0;wzero<=0;ws<=W_ZERO;
     end
    end
   end
   W_DONE:if(done_space)ws<=W_IDLE;
   W_BAD:if(wd_valid)begin
    if(wleft<=8)begin wleft<=0;ws<=W_DONE;end else wleft<=wleft-8;
   end
   default:ws<=W_IDLE;
  endcase
 end
endmodule
