// Bounded mirror writeback to the EXISTING shared-DMA native client port.
// Packet CDC, two physical 128-beat buffers, fill/drain overlap, B completion
// and an ordered fence event. There is no additional DDR AXI master here.
// Both reset domains must reset together with the shared DMA.
module p125_mirror_writeback #(
 parameter FIFO_AW=6, localparam PW=332
)(
 output wire idle_ui_o,
 input logic clk,rst_n,ui_clk,ui_rst_n,
 input logic s_valid,output logic s_ready,input logic s_fence,s_flush,
 input logic[7:0]s_epoch,input logic[1:0]s_owner,
 input logic[31:0]s_addr,input logic[255:0]s_data,input logic[31:0]s_strb,
 output logic m_valid,input logic m_ready,output logic[7:0]m_epoch,
 output logic m_error,
 output logic nw_req,input logic nw_grant,output logic[31:0]nw_addr,
 output logic[15:0]nw_beats,output logic[255:0]nw_data,
 output logic[31:0]nw_strb,input logic nw_take,nw_done,nw_error,nw_pending_b,
 output logic protocol_error,
 output logic[31:0]ui_packets,ui_bursts,ui_retired_packets,ui_fences,
 output logic[31:0]ui_fill_drain_overlap,ui_credit_wait
);
 wire qv,qr;wire[PW-1:0]qp;
 axi_cdc_channel #(.WIDTH(PW),.FIFO_ADDR_WIDTH(FIFO_AW)) packets(
  .wr_clk_i(clk),.wr_rst_n_i(rst_n),.wr_valid_i(s_valid),.wr_ready_o(s_ready),
  .wr_payload_i({s_fence,s_flush,s_epoch,s_owner,s_addr,s_strb,s_data}),
  .rd_clk_i(ui_clk),.rd_rst_n_i(ui_rst_n),.rd_valid_o(qv),.rd_ready_i(qr),
  .rd_payload_o(qp),.rd_empty_o());
 wire fence,flush;wire[7:0]epoch;wire[1:0]owner;
 wire[31:0]addr,strb;wire[255:0]data;
 assign {fence,flush,epoch,owner,addr,strb,data}=qp;
 wire ack_space,ack_put;wire[8:0]ack;
 axi_cdc_channel #(.WIDTH(9),.FIFO_ADDR_WIDTH(2)) acknowledgments(
  .wr_clk_i(ui_clk),.wr_rst_n_i(ui_rst_n),.wr_valid_i(ack_put),.wr_ready_o(ack_space),
  .wr_payload_i({epoch,failed||protocol_error}),
  .rd_clk_i(clk),.rd_rst_n_i(rst_n),.rd_valid_o(m_valid),.rd_ready_i(m_ready),
  .rd_payload_o(ack),.rd_empty_o());
 assign {m_epoch,m_error}=ack;
 // Metadata is held until the native client has completed its DDR B response.
 (* syn_ramstyle="block_ram" *)logic[287:0]packed_buffer[0:255];
 logic fill_bank,exec_bank;logic[7:0]fill_count /* synthesis syn_useenables = 0 */;logic[7:0]send_count;
 logic[1:0]ready_bank;logic[31:0]base[0:1];logic[7:0]count[0:1];
 logic[7:0]bank_epoch[0:1];logic[1:0]bank_owner[0:1];
 logic failed;localparam IDLE=0,REQ=1,BUS=2,WAIT_B=3;
 logic[1:0]state;
 // Same-page equality excludes every carry into the high20 bits.
 // At every accepted packet the next 32-byte word follows its real address.
 // Bit7 preserves the original 4KiB overflow rejection. No issue cycle changes.
 (* syn_preserve=1 *)logic[7:0]expected_word;
 always_ff@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)expected_word<=0;
  else if(put)expected_word<={1'b0,addr[11:5]}+8'd1;
 end
 // Mirror only the active fill metadata; the two native-drain banks remain intact.
 (* syn_preserve=1 *)logic[24:0]fill_address_match;
 (* syn_preserve=1 *)logic[7:0]fill_epoch_match;
 (* syn_preserve=1 *)logic[1:0]fill_owner_match;
 always_ff@(posedge ui_clk)begin
  if(put&&fill_empty)begin
   fill_address_match<={addr[31:12],addr[4:0]};fill_epoch_match<=epoch;fill_owner_match<=owner;
  end
 end
 // Cached zero predicate follows the original increment/close priority exactly.
 (* syn_preserve=1 *)logic fill_empty;
 always_ff@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)fill_empty<=1;
  else if(capture_bank)fill_empty<=1;
  else if(put)fill_empty<=0;
 end
 wire compatible=fill_empty||
  (!expected_word[7]&&addr[11:5]==expected_word[6:0]&&addr[4:0]==fill_address_match[4:0]&&addr[31:12]==fill_address_match[24:5]&&
   epoch==fill_epoch_match&&owner==fill_owner_match);
 wire flush_before=qv&&!fill_empty&&(fence||!compatible);
 wire empty=(fill_empty)&&(ready_bank==0)&&(state==IDLE)&&!nw_pending_b;
 assign idle_ui_o=empty&&!qv;
 assign ack_put=ui_rst_n&&qv&&fence&&empty&&ack_space;
 assign qr=ui_rst_n&&(fence?(empty&&ack_space):(!ready_bank[fill_bank]&&compatible));
 wire put=qv&&qr&&!fence;
 wire close=put&&(flush||fill_count==127||addr[11:5]==127);
 // This event is consumed only on the non-reset branch of UI registers.
 wire terminal_word=flush||fill_count==127||addr[11:5]==127;
 wire capture_bank=qv&&(fill_empty?
   (!fence&&!ready_bank[fill_bank]&&terminal_word):
   (fence||!compatible||(!ready_bank[fill_bank]&&terminal_word)));
 wire release_bank=(state==WAIT_B)&&!nw_pending_b;
 wire read_first=(state==IDLE)&&ready_bank[exec_bank];
 wire read_next=(state==BUS)&&nw_take&&(send_count+1<count[exec_bank]);
 wire[7:0]ra={exec_bank,7'(read_first?0:send_count+1)};
 wire[7:0]wa={fill_bank,fill_count[6:0]};
 always_ff@(posedge ui_clk)begin
  if(put)packed_buffer[wa]<={strb,data};
  if(read_first||read_next){nw_strb,nw_data}<=packed_buffer[ra]
`ifndef SYNTHESIS
 ^288'($test$plusargs("FAULT_DATA"))
`endif
 ;
 end

 always_ff@(posedge ui_clk)begin
  if(capture_bank)count[fill_bank]<=fill_count+(close?1:0);
  if(put&&fill_empty)base[fill_bank]<=addr;
`ifndef SYNTHESIS
  if(!ui_rst_n&&$test$plusargs("POISON_RESET"))begin
   count[0]<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;count[1]<=$test$plusargs("POISON_ALT")?'ha5a5a5a5:'h5a5a5a5a;
   base[0]<=$test$plusargs("POISON_ALT")?'h5a5a5a5a:'ha5a5a5a5;base[1]<=$test$plusargs("POISON_ALT")?'ha5a5a5a5:'h5a5a5a5a;
  end
`endif
 end
 // Segmented binary increment; every carry uses the old counter value.
 for(genvar b=0;b<4;b++)begin:ui_packets_segments
  wire carry_in;
  if(b==0)assign carry_in=1'b1;else assign carry_in=&ui_packets[b*8-1:0];
  always_ff@(posedge ui_clk or negedge ui_rst_n)begin
   if(!ui_rst_n)ui_packets[b*8+:8]<=0;
   else if((put)&&carry_in)ui_packets[b*8+:8]<=ui_packets[b*8+:8]^{(&ui_packets[b*8+:7]),(&ui_packets[b*8+:6]),(&ui_packets[b*8+:5]),(&ui_packets[b*8+:4]),(&ui_packets[b*8+:3]),(&ui_packets[b*8+:2]),ui_packets[b*8],1'b1};
  end
 end
 for(genvar b=0;b<4;b++)begin:ui_bursts_segments
  wire carry_in;
  if(b==0)assign carry_in=1'b1;else assign carry_in=&ui_bursts[b*8-1:0];
  always_ff@(posedge ui_clk or negedge ui_rst_n)begin
   if(!ui_rst_n)ui_bursts[b*8+:8]<=0;
   else if(((state==REQ)&&nw_grant)&&carry_in)ui_bursts[b*8+:8]<=ui_bursts[b*8+:8]^{(&ui_bursts[b*8+:7]),(&ui_bursts[b*8+:6]),(&ui_bursts[b*8+:5]),(&ui_bursts[b*8+:4]),(&ui_bursts[b*8+:3]),(&ui_bursts[b*8+:2]),ui_bursts[b*8],1'b1};
  end
 end
 for(genvar b=0;b<4;b++)begin:ui_fences_segments
  wire carry_in;
  if(b==0)assign carry_in=1'b1;else assign carry_in=&ui_fences[b*8-1:0];
  always_ff@(posedge ui_clk or negedge ui_rst_n)begin
   if(!ui_rst_n)ui_fences[b*8+:8]<=0;
   else if((ack_put)&&carry_in)ui_fences[b*8+:8]<=ui_fences[b*8+:8]^{(&ui_fences[b*8+:7]),(&ui_fences[b*8+:6]),(&ui_fences[b*8+:5]),(&ui_fences[b*8+:4]),(&ui_fences[b*8+:3]),(&ui_fences[b*8+:2]),ui_fences[b*8],1'b1};
  end
 end
 for(genvar b=0;b<4;b++)begin:ui_fill_drain_overlap_segments
  wire carry_in;
  if(b==0)assign carry_in=1'b1;else assign carry_in=&ui_fill_drain_overlap[b*8-1:0];
  always_ff@(posedge ui_clk or negedge ui_rst_n)begin
   if(!ui_rst_n)ui_fill_drain_overlap[b*8+:8]<=0;
   else if((put&&(state==BUS))&&carry_in)ui_fill_drain_overlap[b*8+:8]<=ui_fill_drain_overlap[b*8+:8]^{(&ui_fill_drain_overlap[b*8+:7]),(&ui_fill_drain_overlap[b*8+:6]),(&ui_fill_drain_overlap[b*8+:5]),(&ui_fill_drain_overlap[b*8+:4]),(&ui_fill_drain_overlap[b*8+:3]),(&ui_fill_drain_overlap[b*8+:2]),ui_fill_drain_overlap[b*8],1'b1};
  end
 end
 for(genvar b=0;b<4;b++)begin:ui_credit_wait_segments
  wire carry_in;
  if(b==0)assign carry_in=1'b1;else assign carry_in=&ui_credit_wait[b*8-1:0];
  always_ff@(posedge ui_clk or negedge ui_rst_n)begin
   if(!ui_rst_n)ui_credit_wait[b*8+:8]<=0;
   else if((qv&&!qr)&&carry_in)ui_credit_wait[b*8+:8]<=ui_credit_wait[b*8+:8]^{(&ui_credit_wait[b*8+:7]),(&ui_credit_wait[b*8+:6]),(&ui_credit_wait[b*8+:5]),(&ui_credit_wait[b*8+:4]),(&ui_credit_wait[b*8+:3]),(&ui_credit_wait[b*8+:2]),ui_credit_wait[b*8],1'b1};
  end
 end
 assign nw_req=ui_rst_n&&(state==REQ);
 assign nw_addr=base[exec_bank]
`ifndef SYNTHESIS
 ^32'($test$plusargs("FAULT_CONTROL")?32:0)
`endif
 ;assign nw_beats={8'd0,count[exec_bank]};
 always_ff@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)begin
   fill_bank<=0;exec_bank<=0;fill_count<=0;send_count<=0;ready_bank<=0;
   state<=IDLE;
   failed<=0;protocol_error<=0;
   ui_retired_packets<=0;
  end else begin
   if(put)begin
    if(addr[4:0]!=0||strb==0)protocol_error<=1;
    
    if(fill_empty)begin bank_epoch[fill_bank]<=epoch;bank_owner[fill_bank]<=owner;end
    fill_count<=fill_count+1;
   end
   if(capture_bank)begin
    ready_bank[fill_bank]<=1;
    fill_bank<=!fill_bank;fill_count<=0;
   end
   case(state)
    IDLE:if(read_first)begin send_count<=0;state<=REQ;end
    REQ:if(nw_grant)begin state<=BUS;end
    BUS:begin
     if(nw_take)begin
      if(send_count>=count[exec_bank])protocol_error<=1;
      send_count<=send_count+1;
     end
     if(nw_error)failed<=1;
     if(nw_done)begin
      if(send_count+(nw_take?1:0)!=count[exec_bank])protocol_error<=1;
      state<=WAIT_B;
     end
    end
    WAIT_B:if(release_bank)begin
     ready_bank[exec_bank]<=0;ui_retired_packets<=ui_retired_packets+count[exec_bank];
     exec_bank<=!exec_bank;state<=IDLE;
    end
   endcase
   if(ack_put)begin failed<=0;end
   if(nw_done&&state!=BUS)protocol_error<=1;
  end
 end
`ifndef SYNTHESIS
 logic[1:0]p212_base_initialized=0,p212_count_initialized=0;
 integer p212_live_reads=0;
 always_ff@(posedge ui_clk)begin
  if(!ui_rst_n)begin p212_base_initialized<=0;p212_count_initialized<=0;end
  else begin
   if(release_bank)begin p212_base_initialized[exec_bank]<=0;p212_count_initialized[exec_bank]<=0;end
   if(put&&fill_empty)p212_base_initialized[fill_bank]<=1;
   if(capture_bank)p212_count_initialized[fill_bank]<=1;
   if(nw_req||state==BUS||state==WAIT_B)begin
    if(!p212_base_initialized[exec_bank]||!p212_count_initialized[exec_bank])$fatal(1,"P212_UNINITIALIZED_METADATA");
    p212_live_reads++;
   end
  end
 end
`endif

endmodule
