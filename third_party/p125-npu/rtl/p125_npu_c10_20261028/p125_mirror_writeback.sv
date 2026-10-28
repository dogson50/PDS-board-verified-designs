// Bounded mirror writeback to the EXISTING shared-DMA native client port.
// Packet CDC, two physical 128-beat buffers, fill/drain overlap, B completion
// and an ordered fence event. There is no additional DDR AXI master here.
// Both reset domains must reset together with the shared DMA.
module p125_mirror_writeback #(
 parameter FIFO_AW=6, localparam PW=332
)(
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
 (* syn_ramstyle="lut_ram" *)logic[255:0]dmem[0:255];
 (* syn_ramstyle="lut_ram" *)logic[31:0]smem[0:255];
 logic fill_bank,exec_bank;logic[7:0]fill_count,send_count;
 logic[1:0]ready_bank;logic[31:0]base[0:1];logic[7:0]count[0:1];
 logic[7:0]bank_epoch[0:1];logic[1:0]bank_owner[0:1];
 logic failed;localparam IDLE=0,REQ=1,BUS=2,WAIT_B=3;
 logic[1:0]state;
 wire compatible=fill_count==0||
  (addr==base[fill_bank]+32'(fill_count)*32&&addr[31:12]==base[fill_bank][31:12]&&
   epoch==bank_epoch[fill_bank]&&owner==bank_owner[fill_bank]);
 wire flush_before=qv&&fill_count!=0&&(fence||!compatible);
 wire empty=(fill_count==0)&&(ready_bank==0)&&(state==IDLE)&&!nw_pending_b;
 assign ack_put=ui_rst_n&&qv&&fence&&empty&&ack_space;
 assign qr=ui_rst_n&&(fence?(empty&&ack_space):(!ready_bank[fill_bank]&&compatible));
 wire put=qv&&qr&&!fence;
 wire close=put&&(flush||fill_count==127||addr[11:5]==127);
 wire release_bank=(state==WAIT_B)&&!nw_pending_b;
 wire read_first=(state==IDLE)&&ready_bank[exec_bank];
 wire read_next=(state==BUS)&&nw_take&&(send_count+1<count[exec_bank]);
 wire[7:0]ra={exec_bank,7'(read_first?0:send_count+1)};
 wire[7:0]wa={fill_bank,fill_count[6:0]};
 always_ff@(posedge ui_clk)begin
  if(put)begin dmem[wa]<=data;smem[wa]<=strb;end
  if(read_first||read_next)begin nw_data<=dmem[ra];nw_strb<=smem[ra];end
 end
 assign nw_req=ui_rst_n&&(state==REQ);
 assign nw_addr=base[exec_bank];assign nw_beats={8'd0,count[exec_bank]};
 always_ff@(posedge ui_clk or negedge ui_rst_n)begin
  if(!ui_rst_n)begin
   fill_bank<=0;exec_bank<=0;fill_count<=0;send_count<=0;ready_bank<=0;
   count[0]<=0;count[1]<=0;base[0]<=0;base[1]<=0;state<=IDLE;
   failed<=0;protocol_error<=0;ui_packets<=0;ui_bursts<=0;
   ui_retired_packets<=0;ui_fences<=0;ui_fill_drain_overlap<=0;ui_credit_wait<=0;
  end else begin
   if(qv&&!qr)ui_credit_wait<=ui_credit_wait+1;
   if(put)begin
    if(addr[4:0]!=0||strb==0)protocol_error<=1;
    ui_packets<=ui_packets+1;
    if(state==BUS)ui_fill_drain_overlap<=ui_fill_drain_overlap+1;
    if(fill_count==0)begin base[fill_bank]<=addr;bank_epoch[fill_bank]<=epoch;bank_owner[fill_bank]<=owner;end
    fill_count<=fill_count+1;
   end
   if(close||flush_before)begin
    count[fill_bank]<=fill_count+(close?1:0);ready_bank[fill_bank]<=1;
    fill_bank<=!fill_bank;fill_count<=0;
   end
   case(state)
    IDLE:if(read_first)begin send_count<=0;state<=REQ;end
    REQ:if(nw_grant)begin state<=BUS;ui_bursts<=ui_bursts+1;end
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
   if(ack_put)begin failed<=0;ui_fences<=ui_fences+1;end
   if(nw_done&&state!=BUS)protocol_error<=1;
  end
 end
endmodule
