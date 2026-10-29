`timescale 1ns/1ps
module tb_c10_canonical_encode_min;
 reg clk=0,rst_n=0,valid=0;
 always #10 clk=~clk;
 reg[255:0]quant=0,activated=0;
 reg[23:0]tag=0;
 wire ready,m_valid,m_ready,m_last,error;
 wire[127:0]m_quant,m_activated;wire[63:0]m_tag;
 wire[3:0][65:0]wd;
 reg[7:0]silu[0:255];initial $readmemh("silu.mem",silu);
 p125_retire_pixels #(.PIXELS(25600),.MODE(1)) dut(
  .clk,.rst_n,.s_valid(valid),.s_ready(ready),.s_quant(quant),.s_activated(activated),.s_mask(32'hffffffff),.s_tag(tag),
  .m_valid,.m_ready,.m_quant,.m_activated,.m_tag,.m_last,.protocol_error(error),.done(),.read_watermark(),
  .retire_lwe(),.retire_hwe(),.retire_re(),.retire_select(),.retire_wa(),.retire_ra(),.retire_wd(wd),
  .retire_lrd(264'd0),.retire_hrd(264'd0));
 // Actual consumer ready topology; no pool/read-value or pixel-output qualification.
 p125_feature_mirror_packets_external #(.H(160),.W(160),.G(2)) consumer(
  .clk,.rst_n,.s_valid(m_valid),.s_ready(m_ready),.s_quant(m_quant),.s_activated(m_activated),.s_tag(m_tag),.s_last(m_last),
  .m_valid(),.m_ready(1'b1),.m_data(),.m_addr(),.m_flush(),.m_last(),.protocol_error(),.done(),
  .mirror_mem_we(),.mirror_mem_re(),.mirror_mem_wa(),.mirror_mem_ra(),.mirror_mem_wd(),.mirror_mem_rd(256'd0));
 integer writes=0;
 always@(posedge clk)if(rst_n&&valid&&ready)begin
  for(integer mesh=0;mesh<4;mesh++)begin
   automatic reg[63:0]q=quant[mesh*64+:64],a=activated[mesh*64+:64];
   automatic reg[65:0]expected=q==a?{2'd0,q}:q==0?{2'd2,a}:{2'd1,q};
   if(wd[mesh]!==expected)$fatal(1,"CANONICAL_MIN_MISMATCH tag=%0d mesh=%0d q=%h a=%h wd=%h expected=%h",tag,mesh,q,a,wd[mesh],expected);
  end
  writes++;
 end
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  for(integer index=0;index<32;index++)begin
   @(negedge clk);valid=1;tag=24'(index);
   for(integer lane=0;lane<32;lane++)begin
    quant[lane*8+:8]=index%3==2?0:8'(index*17+lane*11);
    activated[lane*8+:8]=index%3==0?quant[lane*8+:8]:index%3==1?silu[quant[lane*8+:8]]:8'(index*7+lane);
   end
   @(posedge clk);if(!ready)$fatal(1,"unexpected source stall in first tile");
  end
  @(negedge clk);valid=0;#1;
  if(writes!=32||error)$fatal(1,"incomplete canonical-only proof");
  begin integer f;f=$fopen("qualification.done","w");$fdisplay(f,"CANONICAL_MIN_PASS");$fclose(f);end
  $display("CANONICAL_MIN_PASS writes=%0d NO_STORAGE_PIXEL_OR_FULL74_QUALIFICATION",writes);$finish;
 end
 initial begin #20000;$fatal(1,"canonical mini timeout");end
endmodule
