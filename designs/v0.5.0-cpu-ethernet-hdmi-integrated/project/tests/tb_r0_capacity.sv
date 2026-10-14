`timescale 1ns/1ps
// Full-resolution return-path capacity check using vendor ODDR simulation.
// Every physical RGMII byte, Ethernet FCS and RGB565 payload is checked.
module tb_r0_capacity;
  parameter FIFO_ADDR_WIDTH=12;
  reg pix_clk=0,tx_clk=0,rst_n=0;
  GTP_GRS GRS_INST(.GRS_N(rst_n));
  always #6.734 pix_clk=~pix_clk;
  always #4 tx_clk=~tx_clk;
  reg valid=0,user=0,last=0;
  reg [31:0] data=0,seq=0;
  wire txc,ctrl; wire [3:0] txd;
  wire [31:0] accepted,frames,complete,dropped,overflow,highwater,packets,txframes,txdrops;
  ethernet_r0_return #(.FIFO_ADDR_WIDTH(FIFO_ADDR_WIDTH),.TX_IFG_CYCLES(12)) dut(
    .pix_clk(pix_clk),.pix_rst_n(rst_n),.tx_clk(tx_clk),.tx_rst_n(rst_n),.phy_ready(1'b1),
    .r0_tvalid(valid),.r0_tready(valid),.r0_tuser(user),.r0_tlast(last),.r0_tdata(data),
    .r0_frame_sequence(seq),.r0_frame_sequence_valid(1'b1),
    .phy_txc(txc),.phy_txctrl(ctrl),.phy_txd(txd),
    .accepted_pixel_count(accepted),.accepted_frame_count(frames),.selected_complete_count(complete),
    .dropped_frame_count(dropped),.overflow_count(overflow),.fifo_high_water(highwater),
    .packet_count(packets),.frame_count(txframes),.drop_count(txdrops));
  function automatic [15:0] pattern(input integer pixel);
    pattern = (pixel*73) ^ (pixel>>8) ^ 16'h952a;
  endfunction
  function automatic [31:0] rgb(input [15:0] p);
    rgb={8'd0,p[15:11],p[15:13],p[10:5],p[10:9],p[4:0],p[4:2]};
  endfunction
  function automatic [31:0] crc_byte(input [31:0] c,input [7:0] d);
    reg [31:0] v; integer i;
    begin v=c^d;for(i=0;i<8;i++)v=v[0]?(v>>1)^32'hedb88320:v>>1;crc_byte=v;end
  endfunction
  integer pos=0,payload_len=0,pid=0,checked_pixels=0,checked_packets=0;
  reg [3:0] low; reg lowctl;
  reg [7:0] bytevalue,hi;
  reg [31:0] crc=32'hffffffff;
  always @(posedge txc) begin #0.1; low=txd;lowctl=ctrl;end
  always @(negedge txc) begin
    #0.1;
    if(rst_n)begin
      if(lowctl)begin
        if(!ctrl)$fatal(1,"TX error on RGMII");
        bytevalue={txd,low};
        if(pos<7 && bytevalue!==8'h55)$fatal(1,"preamble mismatch pos=%0d byte=%h",pos,bytevalue);
        if(pos==7 && bytevalue!==8'hd5)$fatal(1,"SFD mismatch");
        if(pos>=8)crc=crc_byte(crc,bytevalue);
        if(pos==58)pid=bytevalue*256;
        if(pos==59)pid=pid+bytevalue;
        if(pos==68)payload_len=bytevalue*256;
        if(pos==69)payload_len=payload_len+bytevalue;
        if(pos>=70 && pos<70+payload_len)begin
          if((pos-70)%2==0)hi=bytevalue;
          else begin
            if({hi,bytevalue}!==pattern(pid*700+(pos-71)/2))
              $fatal(1,"TX RGB565 mismatch packet=%0d pixel=%0d",pid,(pos-71)/2);
            checked_pixels++;
          end
        end
        pos++;
      end else if(pos!=0)begin
        if(pos!=74+payload_len)$fatal(1,"packet length mismatch %0d",pos);
        if(crc!==32'hdebb20e3)$fatal(1,"TX FCS mismatch %h",crc);
        checked_packets++;pos=0;crc=32'hffffffff;
      end
    end
  end
  initial begin
    repeat(30)@(negedge pix_clk);rst_n=1;
    repeat(30)@(negedge pix_clk);
    // Two distinct 720p60 display frames, as a worst-case continuous return.
    // Camera30 repeats have less average load, but must also fit peak backlog.
    for(integer f=0;f<2;f++)begin
      seq=f;
      for(integer y=0;y<750;y++)begin
        for(integer x=0;x<1650;x++)begin
          @(negedge pix_clk);
          valid=y<720&&x<1280;user=valid&&y==0&&x==0;last=valid&&x==1279;
          if(valid)data=rgb(pattern(y*1280+x));
        end
      end
    end
    @(negedge pix_clk);valid=0;user=0;last=0;
    wait(txframes==2);repeat(100)@(negedge tx_clk);
    if(overflow||dropped||txdrops||complete!=2||checked_pixels!=1843200||checked_packets!=2634)
      $fatal(1,"capacity failure overflow=%0d drop=%0d/%0d complete=%0d pixels=%0d packets=%0d highwater=%0d",overflow,dropped,txdrops,complete,checked_pixels,checked_packets,highwater);
    $display("R0_CAPACITY_PASS frames=2 pixels=%0d packets=%0d highwater=%0d depth=%0d IFG=12 FCS=checked",checked_pixels,checked_packets,highwater,1<<FIFO_ADDR_WIDTH);
    $finish;
  end
  initial begin #60000000;$fatal(1,"return timeout txframes=%0d overflow=%0d",txframes,overflow);end
endmodule
