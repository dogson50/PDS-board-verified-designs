// Registered two-client arbitration in the UI clock domain. Capture the
// address/length together; hold ownership through the native completion.
module p125_native_read_mux(
 input logic clk,rst_n,input logic[1:0]s_req,output logic[1:0]s_grant,
 input logic[1:0][31:0]s_addr,input logic[1:0][15:0]s_beats,
 output logic[1:0][255:0]s_data,output logic[1:0]s_valid,s_done,s_error,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,
 input logic nr_valid,nr_done,nr_error
);
 logic active,pending,owner,prefer;
 wire choice=s_req[prefer]?prefer:!prefer;
 assign nr_req=rst_n&&pending;
 always_comb begin
  s_grant=0;s_valid=0;s_done=0;s_error=0;s_data=0;
  // Grant transfers the complete request into this registered queue. This
  // also freezes any upstream arbiter immediately; delaying its grant until
  // downstream acceptance could let it select a different arriving client.
  if(rst_n&&!active&&!pending&&(|s_req))s_grant[choice]=1;
  if(active)begin s_valid[owner]=nr_valid;s_done[owner]=nr_done;s_error[owner]=nr_error;s_data[owner]=nr_data;end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;pending<=0;owner<=0;prefer<=0;nr_addr<=0;nr_beats<=0;end
  else begin
   if(!active&&!pending&&(|s_req))begin
    pending<=1;owner<=choice;nr_addr<=s_addr[choice];nr_beats<=s_beats[choice];
   end
   if(nr_req&&nr_grant)begin pending<=0;active<=1;end
   if(active&&nr_done)begin active<=0;prefer<=!owner;end
  end
 end
endmodule
