// One existing native DDR write port, two buffered producers. Own the port
// through the B response, not merely the final accepted W beat.
module p125_native_write_mux(
 output wire idle_o,
 input logic clk,rst_n,input logic[1:0]s_req,output logic[1:0]s_grant,
 input logic[1:0][31:0]s_addr,input logic[1:0][15:0]s_beats,
 input logic[1:0][255:0]s_data,input logic[1:0][31:0]s_strb,
 output logic[1:0]s_take,s_done,s_error,s_pending_b,
 output logic nw_req,input logic nw_grant,output logic[31:0]nw_addr,
 output logic[15:0]nw_beats,output logic[255:0]nw_data,output logic[31:0]nw_strb,
 input logic nw_take,nw_done,nw_error,nw_pending_b
);
 logic active,pending,waiting,owner,prefer;
 assign idle_o=!active&&!pending&&!waiting&&!(|s_req)&&!nw_pending_b;
 wire choice=s_req[prefer]?prefer:!prefer;
 assign nw_req=rst_n&&pending;
 assign nw_data=s_data[owner];assign nw_strb=s_strb[owner];
 // Both fence clients observe outstanding B transactions on the common port.
 assign s_pending_b={2{nw_pending_b}};
 always_comb begin
  s_grant=0;s_take=0;s_done=0;s_error=0;
  // Grant acknowledges the registered request queue, before DDR accepts it.
  if(rst_n&&!active&&!pending&&(|s_req))s_grant[choice]=1;
  if(active&&!waiting)begin s_take[owner]=nw_take;s_done[owner]=nw_done;s_error[owner]=nw_error;end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;pending<=0;waiting<=0;owner<=0;prefer<=0;nw_addr<=0;nw_beats<=0;end
  else begin
   if(!active&&!pending&&(|s_req))begin
    pending<=1;owner<=choice;nw_addr<=s_addr[choice];nw_beats<=s_beats[choice];
   end
   if(nw_req&&nw_grant)begin pending<=0;active<=1;end
   if(active&&!waiting&&nw_done)waiting<=1;
   if(active&&waiting&&!nw_pending_b)begin active<=0;waiting<=0;prefer<=!owner;end
  end
 end
endmodule
