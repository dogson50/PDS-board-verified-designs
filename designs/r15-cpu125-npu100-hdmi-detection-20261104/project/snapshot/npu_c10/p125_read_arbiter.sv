// Native shared-DMA read arbitration. Ownership spans grant through done,
// including errors; no response can be redirected to the next requester.
module p125_read_arbiter #(parameter N=3,localparam OW=$clog2(N))(
 input logic clk,rst_n,input logic[N-1:0]s_req,output logic[N-1:0]s_grant,
 input logic[N-1:0][31:0]s_addr,input logic[N-1:0][15:0]s_beats,
 output logic[N-1:0][255:0]s_data,output logic[N-1:0]s_valid,s_done,s_error,
 output logic nr_req,input logic nr_grant,output logic[31:0]nr_addr,
 output logic[15:0]nr_beats,input logic[255:0]nr_data,input logic nr_valid,nr_done,nr_error
);
 logic active;logic[OW-1:0]owner,prefer,choice;logic found;logic[OW:0]candidate;
 always_comb begin
  choice=prefer;found=0;candidate=0;
  for(integer j=0;j<N;j++)begin
   candidate=(OW+1)'(prefer)+(OW+1)'(j);
   if(candidate>=N)candidate=candidate-(OW+1)'(N);
   if(!found&&s_req[candidate[OW-1:0]])begin choice=candidate[OW-1:0];found=1;end
  end
  nr_req=rst_n&&!active&&found;nr_addr=s_addr[choice];nr_beats=s_beats[choice];
  s_grant=0;s_valid=0;s_done=0;s_error=0;s_data='0;
  if(nr_req)s_grant[choice]=nr_grant;
  if(active)begin s_valid[owner]=nr_valid;s_done[owner]=nr_done;s_error[owner]=nr_error;s_data[owner]=nr_data;end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin active<=0;owner<=0;prefer<=0;end
  else begin
   if(nr_req&&nr_grant)begin active<=1;owner<=choice;end
   if(active&&nr_done)begin active<=0;prefer<=owner==N-1?0:owner+1'b1;end
  end
 end
endmodule
