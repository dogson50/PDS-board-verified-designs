`timescale 1ns/1ps
// Isolated port/capacity experiment, not a drop-in C10 frontend replacement.
// A phase transition requires drained responses and a new payload fill.
module paired_a_store #(parameter PAIRED=1)(
 input logic clk,rst_n,native_mode,
 input logic w_valid,output logic w_ready,input logic[8:0]w_addr,
 input logic[31:0]w_mask,input logic[31:0][71:0]w_data,
 input logic r_valid,output logic r_ready,input logic[8:0]r_addr,
 output logic m_valid,input logic m_ready,output logic[31:0][71:0]m_data,
 output logic fence_ready,protocol_error
);
 localparam IDLE=0,W0=1,W1=2,R0=3,R1=4,RESPONSE=5;
 logic[2:0]state;
 logic mode_q;logic[8:0]address_q;logic[31:0]mask_q;
 logic[31:0][71:0]data_q,first_q;
 localparam BANKS=PAIRED?16:32;
 wire[BANKS-1:0][71:0]read_q;
 wire[31:0][71:0]response_data;
 assign fence_ready=state==IDLE&&!m_valid;
 assign w_ready=rst_n&&fence_ready;
 assign r_ready=rst_n&&fence_ready&&!w_valid;
 for(genvar bank=0;bank<BANKS;bank++)begin:ram_bank
  localparam WORDS=PAIRED?512:256,AW=$clog2(WORDS);
  (* syn_ramstyle="block_ram" *)logic[71:0]mem[0:WORDS-1];
  logic[71:0]rq;
  wire odd=state==W1||state==R1;
  wire[AW-1:0]physical_address=AW'(PAIRED&&!mode_q?{odd,address_q[7:0]}:address_q);
  wire[71:0]word_data=PAIRED?(mode_q?{36'd0,data_q[2*bank+1][17:0],data_q[2*bank][17:0]}:
                            (odd?data_q[2*bank+1]:data_q[2*bank])):data_q[bank];
  for(genvar lane=0;lane<8;lane++)begin:byte_enable
   wire selected;
   if(PAIRED)begin
    if(lane<4)assign selected=mode_q?mask_q[2*bank+(lane/2)]:mask_q[2*bank+int'(odd)];
    else assign selected=!mode_q&&mask_q[2*bank+int'(odd)];
   end else assign selected=mask_q[bank]&&(!mode_q||lane<2);
   always_ff@(posedge clk)if((state==W0||state==W1)&&selected)
    mem[physical_address][lane*9+:9]<=word_data[lane*9+:9];
  end
  always_ff@(posedge clk)if(state==R0||state==R1)rq<=mem[physical_address];
  assign read_q[bank]=rq;
  if(PAIRED)begin
   assign response_data[2*bank]=mode_q?{54'd0,rq[17:0]}:first_q[2*bank];
   assign response_data[2*bank+1]=mode_q?{54'd0,rq[35:18]}:rq;
  end else assign response_data[bank]=mode_q?{54'd0,rq[17:0]}:rq;
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   state<=IDLE;m_valid<=0;protocol_error<=0;mode_q<=0;address_q<=0;mask_q<=0;data_q<=0;first_q<=0;m_data<=0;
  end else begin
   if(m_valid&&m_ready)m_valid<=0;
   case(state)
    IDLE:begin
     if(w_valid&&w_ready)begin
      if(w_addr[8])protocol_error<=1;
      else begin address_q<=w_addr;mask_q<=w_mask;data_q<=w_data;mode_q<=native_mode;state<=W0;end
     end else if(r_valid&&r_ready)begin
      if(r_addr[8])protocol_error<=1;
      else begin address_q<=r_addr;mode_q<=native_mode;state<=R0;end
     end
    end
    W0:state<=PAIRED&&!mode_q?W1:IDLE;
    W1:state<=IDLE;
    R0:state<=PAIRED&&!mode_q?R1:RESPONSE;
    R1:begin
     for(integer b=0;b<16;b++)first_q[2*b]<=read_q[b];
     state<=RESPONSE;
    end
    RESPONSE:begin
     m_data<=response_data;
     m_valid<=1;state<=IDLE;
    end
    default:begin state<=IDLE;protocol_error<=1;end
   endcase
  end
 end
endmodule
