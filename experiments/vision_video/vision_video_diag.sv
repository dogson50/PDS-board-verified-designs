`timescale 1ns/1ps
// Passive counters and a bundled-data mailbox. Only the request/ack toggles
// cross synchronizers; the source holds its entire bank until the next request.
module vision_diag_bank #(
 parameter E=1, S=1, parameter [E-1:0] FAULTS=0
)(
 input wire clk, reset_n, request,
 input wire [E-1:0] events, input wire [32*S-1:0] state_words,
 output reg ack, output reg [32*(3+E+S)-1:0] held
);
 (* ASYNC_REG="TRUE", PAP_ASYNC_REG=1, syn_preserve=1 *) reg [1:0] reset_sync, request_sync;
 reg [31:0] ticks, first_tick, first_events;
 reg [31:0] counts[0:E-1];
 wire [E-1:0] faults=events & FAULTS;
 wire local_reset_n=reset_sync[1];
 always @(posedge clk or negedge reset_n)
  if(!reset_n) reset_sync<=0; else reset_sync<={reset_sync[0],1'b1};
 always @(posedge clk or negedge local_reset_n) begin
  if(!local_reset_n) begin
   request_sync<=0;ack<=0;held<=0;ticks<=0;first_tick<=0;first_events<=0;
   for(integer i=0;i<E;i=i+1)counts[i]<=0;
  end else begin
   request_sync<={request_sync[0],request};ticks<=ticks+1'b1;
   for(integer i=0;i<E;i=i+1)
    if(events[i] && counts[i]!=32'hffffffff)counts[i]<=counts[i]+1'b1;
   if(first_events==0 && |faults)begin first_tick<=ticks;first_events<=32'(faults);end
   if(request_sync[1]!=ack)begin
    held[0+:32]<=ticks;held[32+:32]<=first_tick;held[64+:32]<=first_events;
    for(integer i=0;i<E;i=i+1)held[32*(3+i)+:32]<=counts[i];
    held[32*(3+E)+:32*S]<=state_words;
    ack<=request_sync[1];
   end
  end
 end
endmodule

module vision_video_diag #(parameter TIMEOUT_CYCLES=50000)(
 input wire reset_n, recovered_rx_clk, pc_rx_clk, core_clk, pix_clk, npu_clk,
 input wire rd_en,input wire [11:0] rd_addr,output reg [31:0] rd_data,
 input wire recovered_rx_valid,recovered_rx_error,staged_valid,staged_packet_good,
 input wire [31:0] recovered_fcs_bad,staged_fcs_bad,staged_fcs_malformed,
 input wire [31:0] rx_filtered_packets,slot_storage_drops,gmii_cdc_status,phy_status_ref,phy_delays_ref,
 input wire [31:0] pc_fcs_good_count,pc_fcs_bad_count,pc_fcs_malformed_count,
 input wire [31:0] mac_filtered_packets,mac_storage_drops,gated_fcs_bad,gated_fcs_malformed,
 input wire [31:0] pc_packet_count,pc_pixel_count,pc_header_reject_count,pc_active_frame_id,
 input wire [31:0] pc_gate_debug,w0_input_debug,
 input wire pc_frame_start_pulse,pc_frame_done_pulse,pc_frame_bad_pulse,
 input wire video_w0_tvalid,diag_w0_full,pc_w0_abort_toggle,pc_w0_abort_done_toggle,
 input wire diag_w0_done,diag_w0_error,input wire [7:0] diag_w0_bufn,
 input wire [31:0] w0_state_debug,diag_w0_addr,input wire [7:0] diag_w0_native,
 input wire dma_axi_awvalid,dma_axi_awready,dma_axi_bvalid,dma_axi_bready,
 input wire [1:0] dma_axi_bresp,
 input wire r0_tvalid,r0_tready,r0_tuser,r0_en,r0_frame_sequence_valid,
 input wire [31:0] r0_frame_sequence,input wire tx_init_done,init_fail
);
 (* ASYNC_REG="TRUE", PAP_ASYNC_REG=1, syn_preserve=1 *) reg[1:0] rr,pr,ur,xr,nr;
 always @(posedge recovered_rx_clk or negedge reset_n)if(!reset_n)rr<=0;else rr<={rr[0],1'b1};
 always @(posedge pc_rx_clk or negedge reset_n)if(!reset_n)pr<=0;else pr<={pr[0],1'b1};
 always @(posedge core_clk or negedge reset_n)if(!reset_n)ur<=0;else ur<={ur[0],1'b1};
 always @(posedge pix_clk or negedge reset_n)if(!reset_n)xr<=0;else xr<={xr[0],1'b1};
 always @(posedge npu_clk or negedge reset_n)if(!reset_n)nr<=0;else nr<={nr[0],1'b1};
 reg rx_prev,staged_prev,abort_prev,ack_prev,busy_prev;
 (* ASYNC_REG="TRUE", PAP_ASYNC_REG=1 *) reg[1:0] tx_sync,fail_sync;
 always @(posedge pix_clk or negedge xr[1])
  if(!xr[1])begin tx_sync<=0;fail_sync<=0;end
  else begin tx_sync<={tx_sync[0],tx_init_done};fail_sync<={fail_sync[0],init_fail};end
 always @(posedge recovered_rx_clk or negedge rr[1])
  if(!rr[1])begin rx_prev<=0;staged_prev<=0;end
  else begin rx_prev<=recovered_rx_valid;staged_prev<=staged_valid;end
 always @(posedge pc_rx_clk or negedge pr[1])
  if(!pr[1])abort_prev<=0;else abort_prev<=pc_w0_abort_toggle;
 always @(posedge core_clk or negedge ur[1])
  if(!ur[1])begin ack_prev<=0;busy_prev<=0;end
  else begin ack_prev<=pc_w0_abort_done_toggle;busy_prev<=diag_w0_native[2];end
 wire [3:0] re={staged_prev&&!staged_valid&&!staged_packet_good,recovered_rx_error,
                          rx_prev&&!recovered_rx_valid,recovered_rx_valid};
 wire [5:0] pe={pc_w0_abort_toggle!=abort_prev,diag_w0_full,video_w0_tvalid,
               pc_frame_done_pulse,pc_frame_bad_pulse,pc_frame_start_pulse};
 wire w0_owner=diag_w0_native[4];
 wire b_take=dma_axi_bvalid&&dma_axi_bready;
 wire [8:0] ue={b_take&&dma_axi_bresp!=0,
   w0_owner&&busy_prev&&!diag_w0_native[2],w0_owner&&b_take&&dma_axi_bresp!=0,
   w0_owner&&b_take,w0_owner&&dma_axi_awvalid&&dma_axi_awready,diag_w0_native[0],
   pc_w0_abort_done_toggle!=ack_prev,diag_w0_done&&diag_w0_error,diag_w0_done&&!diag_w0_error};
 wire take=r0_tvalid&&r0_tready;
 reg [31:0] last_r0_sequence;reg sequence_seen;
 // The descriptor head is undefined after its final pop. Retain only a
 // sequence actually associated with an accepted pixel, never an empty head.
 always @(posedge pix_clk or negedge xr[1])begin
  if(!xr[1])begin last_r0_sequence<=0;sequence_seen<=0;end
  else if(take&&r0_frame_sequence_valid)begin last_r0_sequence<=r0_frame_sequence;sequence_seen<=1;end
 end
 wire [3:0] xe={r0_tvalid&&!r0_tready,r0_en,take&&r0_tuser,take};
 reg request,busy,valid,failed;reg [31:0] generation;reg [3:0] timeout_mask;
 reg [$clog2(TIMEOUT_CYCLES+1)-1:0] timer;
 wire [3:0] ack;
 (* ASYNC_REG="TRUE", PAP_ASYNC_REG=1, syn_preserve=1 *) reg [3:0] ack_meta,ack_sync;
 reg settle;
 wire [3:0] ack_mask=ack_sync^{4{!request}};
 wire [32*11-1:0] rh;
 wire [32*26-1:0] ph;
 wire [32*15-1:0] uh;
 wire [32*9-1:0] xh;
 vision_diag_bank #(.E(4),.S(4),.FAULTS(4'b1100)) rx_bank(
  .clk(recovered_rx_clk),.reset_n(reset_n),.request(request),.events(re),.ack(ack[0]),.held(rh),
  .state_words({slot_storage_drops,staged_fcs_malformed,staged_fcs_bad,recovered_fcs_bad}));
 vision_diag_bank #(.E(6),.S(17),.FAULTS(6'b110010)) parser_bank(
  .clk(pc_rx_clk),.reset_n(reset_n),.request(request),.events(pe),.ack(ack[1]),.held(ph),
  .state_words({phy_delays_ref,phy_status_ref,gmii_cdc_status,rx_filtered_packets,
   w0_input_debug,pc_gate_debug,pc_active_frame_id,pc_header_reject_count,
   pc_pixel_count,pc_packet_count,gated_fcs_malformed,gated_fcs_bad,mac_storage_drops,
   mac_filtered_packets,pc_fcs_malformed_count,pc_fcs_bad_count,pc_fcs_good_count}));
 vision_diag_bank #(.E(9),.S(3),.FAULTS(9'b101000010)) ui_bank(
  .clk(core_clk),.reset_n(reset_n),.request(request),.events(ue),.ack(ack[2]),.held(uh),
  .state_words({16'd0,diag_w0_bufn,diag_w0_native,diag_w0_addr,w0_state_debug}));
 vision_diag_bank #(.E(4),.S(2)) pixel_bank(
  .clk(pix_clk),.reset_n(reset_n),.request(request),.events(xe),.ack(ack[3]),.held(xh),
  .state_words({25'd0,sequence_seen,fail_sync[1],tx_sync[1],r0_frame_sequence_valid,r0_en,r0_tready,r0_tvalid,last_r0_sequence}));
 // One outstanding request. Timeout is fail-stop until common reset: a late
 // ACK must never be mistaken for a different snapshot generation.
 always @(posedge npu_clk or negedge nr[1])begin
  if(!nr[1])begin request<=0;busy<=0;valid<=0;failed<=0;generation<=0;
   timer<=0;ack_meta<=0;ack_sync<=0;settle<=0;timeout_mask<=0;end
  else begin
   ack_meta<=ack;ack_sync<=ack_meta;
   if(rd_en && rd_addr==12'h800 && !busy && !failed)begin
    request<=~request;busy<=1;valid<=0;timer<=0;settle<=0;
   end else if(busy)begin
    if(&ack_mask)begin
     if(settle)begin busy<=0;valid<=1;generation<=generation+1'b1;end
     else settle<=1;
    end else if(timer==TIMEOUT_CYCLES-1)begin
     busy<=0;failed<=1;valid<=0;timeout_mask<=~ack_mask;
    end
    else begin timer<=timer+1'b1;settle<=0;end
   end
  end
 end
 always @*begin
  rd_data=0;
  case(rd_addr)
   12'h800:rd_data=32'h56444731; // read triggers; writes are never accepted
   12'h804:rd_data={29'd0,failed,valid,busy};
   12'h808:rd_data=generation;
   12'h80c:rd_data={28'd0,ack_mask};
   12'h810:rd_data={8'd9,8'd15,8'd26,8'd11};
   12'h814:rd_data={28'd0,timeout_mask};
   default:if(valid && rd_addr[1:0]==0)case(rd_addr[11:8])
    9:if(rd_addr[7:2]<11)rd_data=rh[32*rd_addr[7:2]+:32];
    10:if(rd_addr[7:2]<26)rd_data=ph[32*rd_addr[7:2]+:32];
    11:if(rd_addr[7:2]<15)rd_data=uh[32*rd_addr[7:2]+:32];
    12:if(rd_addr[7:2]<9)rd_data=xh[32*rd_addr[7:2]+:32];
    default:rd_data=0;
   endcase
  endcase
 end
endmodule
