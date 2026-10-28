// A complete NPU-domain read transaction has one owner through its last
// accepted 128-bit beat. Native DDR/CDC buffering remains in the frozen DMA.
module p125_stream_read_mux(
 output wire selected_owner,
 input logic[1:0][2:0]s_blocks,output logic[2:0]rd_blocks,
 input logic clk,rst_n,input logic[1:0]s_cmd,output logic[1:0]s_cmd_ready,
 input logic[1:0][31:0]s_addr,input logic[1:0][15:0]s_bytes,
 output logic[1:0]s_valid,input logic[1:0]s_ready,
 output logic[1:0][127:0]s_data,output logic[1:0][15:0]s_keep,
 output logic[1:0]s_last,s_error,
 output logic rd_cmd,input logic rd_cmd_ready,output logic[31:0]rd_addr,
 output logic[15:0]rd_bytes,input logic rd_valid,output logic rd_ready,
 input logic[127:0]rd_data,input logic[15:0]rd_keep,input logic rd_last,rd_error
);
 logic active,owner,prefer,pending;
 assign selected_owner=owner;logic[2:0]blocks_q;
 logic[31:0]address_q;logic[15:0]bytes_q;
 wire choice=s_cmd[prefer]?prefer:!prefer;
 // Accept the complete command into a one-entry register before presenting
 // it to the DMA. Later arrivals cannot replace a stalled transaction.
 assign rd_cmd=pending;assign rd_addr=address_q;assign rd_bytes=bytes_q;assign rd_blocks=blocks_q;
 assign rd_ready=active&&s_ready[owner];
 for(genvar f=0;f<2;f++)begin
  assign s_cmd_ready[f]=rst_n&&!active&&!pending&&choice==f;
  assign s_valid[f]=active&&owner==f&&rd_valid;assign s_data[f]=rd_data;assign s_keep[f]=rd_keep;
  assign s_last[f]=rd_last;assign s_error[f]=rd_error;
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin blocks_q<=1;active<=0;owner<=0;prefer<=0;pending<=0;address_q<=0;bytes_q<=0;end
  else begin
   if(!active&&!pending&&(|s_cmd))begin
    pending<=1;owner<=choice;address_q<=s_addr[choice];bytes_q<=s_bytes[choice];blocks_q<=s_blocks[choice];
   end
   if(rd_cmd&&rd_cmd_ready)begin active<=1;pending<=0;end
   if(active&&rd_valid&&rd_ready&&rd_last)begin active<=0;prefer<=!owner;end
  end
 end
endmodule
