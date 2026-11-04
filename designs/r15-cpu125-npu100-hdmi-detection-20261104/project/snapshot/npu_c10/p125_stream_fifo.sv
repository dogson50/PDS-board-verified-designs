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
   if(take&&!bypass)begin mem[wp]<=s_data;wp<=wp+1'b1;end
   if(refill)begin m_data<=mem[rp];rp<=rp+1'b1;m_valid<=1;end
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
 // Preserve arbitrary data and the exact FIFO state/ports. For the local
 // 290-bit packet queue, use LUTRAM for only the two flag bits that
 // otherwise occupy an additional half BRAM.
 wire[W-1:0]memory_head;
 if(W==290&&DEPTH==256)begin:packet_tail
  (* syn_ramstyle="block_ram" *)logic[287:0]payload[0:DEPTH-1];
  (* syn_ramstyle="lut_ram" *)logic[1:0]flags[0:DEPTH-1];
  always_ff@(posedge clk)if(rst_n&&take&&!bypass)begin
   payload[wp]<=s_data[287:0];flags[wp]<=s_data[289:288];
  end
  assign memory_head={flags[rp],payload[rp]};
 end else begin:ordinary_storage
  (* syn_ramstyle="block_ram" *)logic[W-1:0]mem[0:DEPTH-1];
  always_ff@(posedge clk)if(rst_n&&take&&!bypass)mem[wp]<=s_data;
  assign memory_head=mem[rp];
 end
 logic[AW-1:0] wp,rp; logic[AW:0] count;
 wire take=s_valid&&s_ready;
 wire refill=(!m_valid||m_ready)&&(count!=0);
 wire bypass=take&&(count==0)&&(!m_valid||m_ready);
 assign s_ready=count<DEPTH;
 assign occupancy=count+m_valid;
 always_ff @(posedge clk)begin
  if(!rst_n)begin wp<=0;rp<=0;count<=0;m_valid<=0;end
  else begin
   if(take&&!bypass)begin wp<=wp+1'b1;end
   if(refill)begin m_data<=memory_head;rp<=rp+1'b1;m_valid<=1;end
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
module p125_stream_fifo_bpage #(parameter DEPTH=256,AW=$clog2(DEPTH),TAIL_META_BITS=0,TAIL_META_LSB=0)(
 input logic clk,rst_n,input logic s_valid,output logic s_ready,
 input logic[289:0]s_data,output logic m_valid,input logic m_ready,
 output logic[289:0]m_data,output logic[AW:0]occupancy,
 output logic payload_we,payload_re,output logic[9:0]payload_wa,payload_ra,
 output logic[255:0]payload_wd,input logic[255:0]payload_rd,
 output logic[13:0]payload_meta_wd,input logic[13:0]payload_meta_rd
);
 localparam LOCAL_META_BITS=34-TAIL_META_BITS;
 (* syn_ramstyle="lut_ram" *)logic[LOCAL_META_BITS-1:0]metadata[0:DEPTH-1];
 logic[AW-1:0]wp,rp;logic[AW:0]count;
 logic head_external;logic[255:0]direct_head;
 logic[LOCAL_META_BITS-1:0]metadata_head;
 logic[33:0]direct_metadata;wire[33:0]external_metadata;
 wire[LOCAL_META_BITS-1:0]local_input;
 for(genvar b=0;b<34;b++)begin:metadata_partition
  if(b>=TAIL_META_LSB&&b<TAIL_META_LSB+TAIL_META_BITS)begin:in_payload
   assign external_metadata[b]=payload_meta_rd[b-TAIL_META_LSB];
  end else begin:in_lutram
   localparam LOCAL_BIT=b<TAIL_META_LSB?b:b-TAIL_META_BITS;
   assign external_metadata[b]=metadata_head[LOCAL_BIT];
   assign local_input[LOCAL_BIT]=s_data[256+b];
  end
 end
 for(genvar b=0;b<14;b++)begin:metadata_tail_output
  if(b<TAIL_META_BITS)assign payload_meta_wd[b]=s_data[256+TAIL_META_LSB+b];
  else assign payload_meta_wd[b]=0;
 end
 wire[33:0]head_metadata=head_external?external_metadata:direct_metadata;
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
   if(take&&!bypass)begin metadata[wp]<=local_input;wp<=wp+1'b1;end
   if(refill)begin metadata_head<=metadata[rp];head_external<=1;rp<=rp+1'b1;m_valid<=1;end
   else if(bypass)begin direct_metadata<=s_data[289:256];direct_head<=s_data[255:0];head_external<=0;m_valid<=1;end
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
