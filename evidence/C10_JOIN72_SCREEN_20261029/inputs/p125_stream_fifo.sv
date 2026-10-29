// One synchronous RAM read + one RAM write; registered output; no RAM reset.
module p125_stream_fifo #(parameter W=152, DEPTH=1024, AW=$clog2(DEPTH), BLOCK_RAM=0)(
 input logic clk,rst_n,
 input logic s_valid, output logic s_ready,input logic[W-1:0] s_data,
 output logic m_valid,input logic m_ready,output logic[W-1:0]m_data,
 output logic[AW:0] occupancy
);
 if(DEPTH<=256&&!BLOCK_RAM)begin:small_storage
  p125_stream_fifo_lut #(.W(W),.DEPTH(DEPTH),.AW(AW)) impl(.*);
 end else begin:large_storage
  p125_stream_fifo_block #(.W(W),.DEPTH(DEPTH),.AW(AW)) impl(.*);
 end
endmodule

// One synchronous RAM read + one RAM write; registered output; no RAM reset.
module p125_stream_fifo_lut #(parameter W=152, DEPTH=1024, AW=$clog2(DEPTH))(
 input logic clk,rst_n,
 input logic s_valid, output logic s_ready,input logic[W-1:0] s_data,
 output logic m_valid,input logic m_ready,output logic[W-1:0]m_data,
 output logic[AW:0] occupancy
);
 (* syn_ramstyle="lut_ram" *) logic[W-1:0] mem[0:DEPTH-1];
 logic[AW-1:0] wp,rp; logic[AW:0] count;
 wire take=s_valid&&s_ready;
 wire refill=(!m_valid||m_ready)&&(count!=0);
 wire bypass=take&&(count==0)&&(!m_valid||m_ready);
 assign s_ready=count<DEPTH;
 assign occupancy=count+m_valid;
 always_ff @(posedge clk)begin
  if(!rst_n)begin wp<=0;rp<=0;count<=0;m_valid<=0;end
  else begin
   if(take&&!bypass)begin mem[wp]<=s_data;if(wp==DEPTH-1)wp<=0;else wp<=wp+1'b1;end
   if(refill)begin m_data<=mem[rp];if(rp==DEPTH-1)rp<=0;else rp<=rp+1'b1;m_valid<=1;end
   else if(bypass)begin m_data<=s_data;m_valid<=1;end
   else if(m_ready)m_valid<=0;
   case({take&&!bypass,refill})
    2'b10:count<=count+1'b1;
    2'b01:count<=count-1'b1;
    default:;
   endcase
  end
 end
endmodule
// One synchronous RAM read + one RAM write; registered output; no RAM reset.
module p125_stream_fifo_block #(parameter W=152, DEPTH=1024, AW=$clog2(DEPTH))(
 input logic clk,rst_n,
 input logic s_valid, output logic s_ready,input logic[W-1:0] s_data,
 output logic m_valid,input logic m_ready,output logic[W-1:0]m_data,
 output logic[AW:0] occupancy
);
 (* syn_ramstyle="block_ram" *) logic[W-1:0] mem[0:DEPTH-1];
 logic[AW-1:0] wp,rp; logic[AW:0] count;
 wire take=s_valid&&s_ready;
 wire refill=(!m_valid||m_ready)&&(count!=0);
 wire bypass=take&&(count==0)&&(!m_valid||m_ready);
 assign s_ready=count<DEPTH;
 assign occupancy=count+m_valid;
 always_ff @(posedge clk)begin
  if(!rst_n)begin wp<=0;rp<=0;count<=0;m_valid<=0;end
  else begin
   if(take&&!bypass)begin mem[wp]<=s_data;if(wp==DEPTH-1)wp<=0;else wp<=wp+1'b1;end
   if(refill)begin m_data<=mem[rp];if(rp==DEPTH-1)rp<=0;else rp<=rp+1'b1;m_valid<=1;end
   else if(bypass)begin m_data<=s_data;m_valid<=1;end
   else if(m_ready)m_valid<=0;
   case({take&&!bypass,refill})
    2'b10:count<=count+1'b1;
    2'b01:count<=count-1'b1;
    default:;
   endcase
  end
 end
endmodule


// Independent per-destination acceptance. Each accepted source is delivered
// exactly once to both sinks, even if their ready patterns differ.
module p125_stream_fork #(parameter W=152, REFILL=0)(
 input logic clk,rst_n,input logic s_valid,output logic s_ready,input logic[W-1:0]s_data,
 output logic[1:0]m_valid,input logic[1:0]m_ready,output logic[W-1:0]m_data
);
 logic[1:0]pending;
 assign s_ready=REFILL?((pending&~m_ready)==0):(pending==0);
 assign m_valid=pending;
 always_ff@(posedge clk)begin
  if(!rst_n)pending<=0;
  else if(s_valid&&s_ready)begin m_data<=s_data;pending<=2'b11;end
  else pending<=pending&~m_ready;
 end
endmodule

// Payload resides in one synchronous external1R1W page. Metadata retains
// the original local LUTRAM. The RAM output itself is the held refill
// payload, so it is never sampled through an extra clocked register.
module p125_stream_fifo_bpage #(parameter DEPTH=256,AW=$clog2(DEPTH))(
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[289:0]s_data,output logic m_valid,input logic m_ready,
 output logic[289:0]m_data,output logic[AW:0]occupancy,
 output logic payload_we,payload_re,output logic[9:0]payload_wa,payload_ra,
 output logic[255:0]payload_wd,input logic[255:0]payload_rd
);
 (* syn_ramstyle="lut_ram" *)logic[33:0]metadata[0:DEPTH-1];
 logic[AW-1:0]wp,rp;logic[AW:0]count;
 logic head_external;logic[255:0]direct_head;logic[33:0]head_metadata;
 wire take=s_valid&&s_ready;
 wire refill=(!m_valid||m_ready)&&(count!=0);
 wire bypass=take&&(count==0)&&(!m_valid||m_ready);
 assign s_ready=count<DEPTH;assign occupancy=count+m_valid;
 assign payload_we=rst_n&&take&&!bypass;assign payload_re=rst_n&&refill;
 assign payload_wa=10'(wp);assign payload_ra=10'(rp);assign payload_wd=s_data[255:0];
 assign m_data={head_metadata,head_external?payload_rd:direct_head};
 always_ff@(posedge clk)begin
  if(!rst_n)begin wp<=0;rp<=0;count<=0;m_valid<=0;head_external<=0;end
  else begin
   if(take&&!bypass)begin metadata[wp]<=s_data[289:256];wp<=wp+1'b1;end
   if(refill)begin head_metadata<=metadata[rp];head_external<=1;rp<=rp+1'b1;m_valid<=1;end
   else if(bypass)begin head_metadata<=s_data[289:256];direct_head<=s_data[255:0];head_external<=0;m_valid<=1;end
   else if(m_ready)m_valid<=0;
   case({take&&!bypass,refill})
    2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:;
   endcase
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n&&payload_we&&payload_re&&payload_wa==payload_ra)
  $fatal(1,"external FIFO read/write address collision");
`endif
endmodule
