// Signed exact MAX5x5, SAME padding -128, raster y/x/group order.
// One circular 1R1W history. The oldest row is read before overwrite.
// Vertical candidates are deliberately serialized, with real backpressure.
module p125_pool5_stream #(parameter H=20,W=20,G=8,DEPTH=W*G,EXTERNAL=0,localparam AW=$clog2(4*DEPTH))(
 output logic history_we,history_re,output logic[AW-1:0]history_wa,history_ra,
 output logic[127:0]history_wd,input logic[127:0]history_rd,
 input logic clk,rst_n,input logic[7:0]epoch,
 input logic s_valid,output logic s_ready,input logic[127:0]s_data,
 output logic m_valid,input logic m_ready,output logic[127:0]m_data,
 output logic[15:0]m_index,output logic[7:0]m_epoch,
 output logic done,output logic[31:0]accepted,emitted
);
 localparam PAD={16{8'h80}};
 localparam CW=$clog2(W+4),RW=$clog2(H+5),GW=(G<2?1:$clog2(G));
 logic[CW-1:0]sx;logic[RW-1:0]sy;logic[GW-1:0]sg;
 logic scanning,qactive;logic[1:0]phase,qoldest;
 logic[RW-1:0]qy;logic[AW-1:0]qa;logic[15:0]qi;logic[7:0]qe;
 logic[127:0]ring0[0:G-1];
 logic[127:0]ring1[0:G-1];
 logic[127:0]ring2[0:G-1];
 logic[127:0]ring3[0:G-1];
 logic[127:0]line_q,vertical;
 wire advance=!m_valid||m_ready;
 wire actual=sy>=2&&sy<H+2&&sx>=2&&sx<W+2;
 wire step=scanning&&!qactive&&advance&&(!actual||s_valid);
 wire[127:0]v=actual?s_data:PAD;
 function automatic[127:0]vmax(input[127:0]a,b);
  for(integer l=0;l<16;l++)begin
   automatic logic[7:0]av=a[l*8+:8],bv=b[l*8+:8];
   automatic logic take_a=(av[7]!=bv[7])?!av[7]:(av[6:0]>bv[6:0]);
   vmax[l*8+:8]={av[7]&bv[7],take_a?av[6:0]:bv[6:0]};
  end
 endfunction
 wire[127:0]hm=vmax(v,vmax(ring1[0],ring3[0]));
 wire[1:0]next_bank=qoldest+phase+2'd1;
 wire first_read=step&&sx>=4;
 wire read_more=qactive&&phase<3;
 // Both expressions are truncated modulo 2**AW in the original.
 wire[AW-1:0]scan_offset=AW'((int'(sx)-4)*G+int'(sg));
 wire[AW-1:0]read_bank=first_read?AW'(int'(sy[1:0])*DEPTH):AW'(int'(next_bank)*DEPTH);
 wire[AW-1:0]read_offset=first_read?scan_offset:qa;
 wire[AW-1:0]read_addr=read_bank+read_offset;
 wire[AW-1:0]write_addr=AW'(int'(qoldest)*DEPTH+int'(qa));
 // Scan rows0/1 are exactly signed -128. They are virtual history,
 // including after reset over stale RAM. Keep every original scan phase.
 wire use_old=qy>=6-int'(phase);
 wire[127:0]updated_vertical=use_old?vmax(vertical,line_q):vertical;
 assign s_ready=rst_n&&scanning&&!qactive&&advance&&actual;
 assign done=!scanning&&!qactive&&!m_valid;
 assign history_we=qactive&&phase==0&&qy>=2;
 assign history_re=(first_read&&sy>=6)||(read_more&&int'(qy)>=5-int'(phase));
 assign history_wa=write_addr;assign history_ra=read_addr;assign history_wd=vertical;
 if(EXTERNAL)begin:shared_history
  assign line_q=history_rd;
 end else begin:original_history
  (* syn_ramstyle="block_ram" *)logic[127:0]line_mem[0:4*DEPTH-1];
  always_ff@(posedge clk)begin
   if(history_re)line_q<=line_mem[read_addr];
   if(history_we)line_mem[write_addr]<=vertical;
  end
 end
 always_ff@(posedge clk)begin
  if(!rst_n)begin
   sx<=0;sy<=0;sg<=0;scanning<=1;qactive<=0;phase<=0;qoldest<=0;
   qy<=0;qa<=0;qi<=0;qe<=0;vertical<=0;
   m_valid<=0;accepted<=0;emitted<=0;
  end else begin
   if(m_valid&&m_ready)begin m_valid<=0;emitted<=emitted+1;end
   if(s_valid&&s_ready)accepted<=accepted+1;
   if(qactive)begin
    vertical<=updated_vertical;
    if(phase==3)begin
     qactive<=0;
     if(qy>=4)begin m_valid<=1;m_data<=updated_vertical;m_index<=qi;m_epoch<=qe;end
    end else phase<=phase+1;
   end
   if(step)begin
    // Each group receives columns 0..3 before any sx>=4 capture.
    // All four delay values then belong to this row, including after reset.
    for(integer r=0;r<G-1;r++)ring0[r]<=ring0[r+1];
    ring0[G-1]<=v;
    for(integer r=0;r<G-1;r++)ring1[r]<=ring1[r+1];
    ring1[G-1]<=vmax(v,ring0[0]);
    for(integer r=0;r<G-1;r++)ring2[r]<=ring2[r+1];
    ring2[G-1]<=ring1[0];
    for(integer r=0;r<G-1;r++)ring3[r]<=ring3[r+1];
    ring3[G-1]<=ring2[0];
    if(sx>=4)begin
     qactive<=1;phase<=0;qoldest<=sy[1:0];qa<=AW'((int'(sx)-4)*G+int'(sg));
     vertical<=hm;qy<=sy;qe<=epoch;
     qi<=16'((int'(sy>=4?sy-4:0)*W+(int'(sx)-4))*G+int'(sg));
    end
    if(sg==G-1)begin
     sg<=0;
     if(sx==W+3)begin sx<=0;if(sy==H+3)scanning<=0;else sy<=sy+1'b1;end
     else sx<=sx+1'b1;
    end else sg<=sg+1'b1;
   end
  end
 end
`ifndef SYNTHESIS
 always_ff@(posedge clk)if(rst_n)begin
  if((first_read||read_more)&&int'(read_addr)>=4*DEPTH)$fatal(1,"SPPF circular read out of bounds");
  if(qactive&&phase==0&&(write_addr==read_addr))$fatal(1,"SPPF history read/write alias");
 end
`endif
endmodule
