`timescale 1ns/1ps
module tb_c10_boot_read_ports;
  logic clk_i=0,rst_i=1;
  always #4 clk_i=~clk_i;
  logic i_arvalid_i=0,i_rready_i=0,d_arvalid_i=0,d_rready_i=0;
  logic d_awvalid_i=0,d_wvalid_i=0,d_bready_i=0,d_wlast_i=0;
  logic [31:0] i_araddr_i=0,d_araddr_i=0,d_awaddr_i=0,d_wdata_i=0;
  logic [3:0] i_arid_i=3,d_arid_i=5,d_awid_i=7,d_wstrb_i=15;
  logic [7:0] i_arlen_i=0,d_arlen_i=0,d_awlen_i=0;
  logic [2:0] i_arsize_i=2,d_arsize_i=2,d_awsize_i=2;
  logic [1:0] i_arburst_i=1,d_arburst_i=1,d_awburst_i=1;
  wire [1:0] i_arready_o,i_rvalid_o,i_rlast_o,d_arready_o,d_rvalid_o,d_rlast_o;
  wire [1:0] d_awready_o,d_wready_o,d_bvalid_o;
  wire [1:0][31:0] i_rdata_o,d_rdata_o;
  wire [1:0][1:0] i_rresp_o,d_rresp_o,d_bresp_o;
  wire [1:0][3:0] i_rid_o,d_rid_o,d_bid_o;
`define BOOT_PORTS(g) \
    .clk_i,.rst_i,.i_arvalid_i,.i_arready_o(i_arready_o[g]),.i_araddr_i,.i_arid_i, \
    .i_arlen_i,.i_arsize_i,.i_arburst_i,.i_rvalid_o(i_rvalid_o[g]),.i_rready_i, \
    .i_rdata_o(i_rdata_o[g]),.i_rresp_o(i_rresp_o[g]),.i_rid_o(i_rid_o[g]),.i_rlast_o(i_rlast_o[g]), \
    .d_awvalid_i,.d_awready_o(d_awready_o[g]),.d_awaddr_i,.d_awid_i,.d_awlen_i,.d_awsize_i,.d_awburst_i, \
    .d_wvalid_i,.d_wready_o(d_wready_o[g]),.d_wdata_i,.d_wstrb_i,.d_wlast_i, \
    .d_bvalid_o(d_bvalid_o[g]),.d_bready_i,.d_bresp_o(d_bresp_o[g]),.d_bid_o(d_bid_o[g]), \
    .d_arvalid_i,.d_arready_o(d_arready_o[g]),.d_araddr_i,.d_arid_i,.d_arlen_i,.d_arsize_i,.d_arburst_i, \
    .d_rvalid_o(d_rvalid_o[g]),.d_rready_i,.d_rdata_o(d_rdata_o[g]),.d_rresp_o(d_rresp_o[g]), \
    .d_rid_o(d_rid_o[g]),.d_rlast_o(d_rlast_o[g])
  soc_boot_sram_base baseline(`BOOT_PORTS(0));
  soc_boot_sram candidate(`BOOT_PORTS(1));
`undef BOOT_PORTS
  logic [31:0] expected[0:16383];
  integer cycles=0,read_count=0,writes=0,overlap_cycles=0;
  always @(posedge clk_i) if(!rst_i) begin
    cycles<=cycles+1;
    if ({i_arready_o[0],i_rvalid_o[0],i_rlast_o[0],i_rdata_o[0],i_rresp_o[0],i_rid_o[0],
         d_arready_o[0],d_rvalid_o[0],d_rlast_o[0],d_rdata_o[0],d_rresp_o[0],d_rid_o[0],
         d_awready_o[0],d_wready_o[0],d_bvalid_o[0],d_bresp_o[0],d_bid_o[0]} !==
        {i_arready_o[1],i_rvalid_o[1],i_rlast_o[1],i_rdata_o[1],i_rresp_o[1],i_rid_o[1],
         d_arready_o[1],d_rvalid_o[1],d_rlast_o[1],d_rdata_o[1],d_rresp_o[1],d_rid_o[1],
         d_awready_o[1],d_wready_o[1],d_bvalid_o[1],d_bresp_o[1],d_bid_o[1]})
      $fatal(1,"cycle-exact AXI mismatch cycle=%0d",cycles);
    if(candidate.d_commit_read_q && (i_rvalid_o[1]||d_rvalid_o[1]))
      overlap_cycles<=overlap_cycles+1;
  end
  task automatic write_words(input integer address,input integer count,input bit w_first,input bit partial);
    logic [31:0] value;
    logic [3:0] mask;
    begin
      fork
        begin
          repeat(w_first?12:0)@(negedge clk_i);
          @(negedge clk_i);d_awaddr_i=32'(address*4);d_awlen_i=8'(count-1);d_awvalid_i=1;
          do @(posedge clk_i);while(!d_awready_o[1]);
          @(negedge clk_i);d_awvalid_i=0;
        end
        begin
          repeat(w_first?0:5)@(negedge clk_i);
          for(integer k=0;k<count;k++)begin
            value=32'h91ac0000^(32'(address+k)*32'h10203)^(partial?32'h00ffa55a:0);
            mask=partial?4'(1+(k%15)):15;
            @(negedge clk_i);d_wdata_i=value;d_wstrb_i=mask;d_wlast_i=(k==count-1);d_wvalid_i=1;
            do @(posedge clk_i);while(!d_wready_o[1]);
            for(integer b=0;b<4;b++)if(mask[b])expected[address+k][b*8+:8]=value[b*8+:8];
            @(negedge clk_i);d_wvalid_i=0;
          end
        end
      join
      wait(d_bvalid_o[1]);
      repeat(4)@(negedge clk_i);
      if(d_bresp_o[1]!==0||d_bid_o[1]!==d_awid_i)$fatal(1,"write response");
      d_bready_i=1;@(posedge clk_i);@(negedge clk_i);d_bready_i=0;
      writes=writes+count;
    end
  endtask
  task automatic read_words(input bit data_port,input integer address,input integer count,input bit invalid=0);
    integer received;
    begin
      @(negedge clk_i);
      if(data_port)begin d_araddr_i=32'(address*4);d_arlen_i=8'(count-1);d_arvalid_i=1;end
      else begin i_araddr_i=32'(address*4);i_arlen_i=8'(count-1);i_arvalid_i=1;end
      do @(posedge clk_i);while(!(data_port?d_arready_o[1]:i_arready_o[1]));
      @(negedge clk_i);if(data_port)d_arvalid_i=0;else i_arvalid_i=0;
      received=0;
      while(received<count)begin
        @(negedge clk_i);
        if(data_port)d_rready_i=(cycles%5!=1);else i_rready_i=(cycles%7!=2);
        @(posedge clk_i);
        if(data_port?(d_rvalid_o[1]&&d_rready_i):(i_rvalid_o[1]&&i_rready_i))begin
          if((data_port?d_rresp_o[1]:i_rresp_o[1])!==(invalid?2'b11:2'b00))$fatal(1,"read response");
          if((data_port?d_rdata_o[1]:i_rdata_o[1])!==(invalid?32'd0:expected[address+received]))
            $fatal(1,"read data port=%0d address=%0d",data_port,address+received);
          if((data_port?d_rlast_o[1]:i_rlast_o[1])!==(received==count-1))$fatal(1,"RLAST");
          if((data_port?d_rid_o[1]:i_rid_o[1])!==(data_port?d_arid_i:i_arid_i))$fatal(1,"RID");
          received=received+1;
        end
      end
      @(negedge clk_i);if(data_port)d_rready_i=0;else i_rready_i=0;
      read_count=read_count+count;
    end
  endtask
  initial begin
    logic [31:0] same_address_old;
    repeat(5)@(negedge clk_i);rst_i=0;
    for(integer a=0;a<128;a+=8)write_words(a,8,1'(a/8),0);
    for(integer a=0;a<128;a+=8)begin
      fork read_words(0,a,8);read_words(1,a,8);join
    end
    same_address_old=expected[80];
    fork
      write_words(80,1,0,1);
      begin
        wait(candidate.d_commit_write_q);
        @(negedge clk_i);i_araddr_i=320;d_araddr_i=320;
        i_arlen_i=0;d_arlen_i=0;i_arvalid_i=1;d_arvalid_i=1;
        @(posedge clk_i);@(negedge clk_i);i_arvalid_i=0;d_arvalid_i=0;
        if(!i_rvalid_o[1]||!d_rvalid_o[1]||i_rdata_o[1]!==same_address_old||d_rdata_o[1]!==same_address_old)
          $fatal(1,"same-address read/write must return pre-write word");
        i_rready_i=1;d_rready_i=1;
        @(posedge clk_i);@(negedge clk_i);i_rready_i=0;d_rready_i=0;
      end
    join
    if(expected[80]===same_address_old)$fatal(1,"partial write did not change data");
    read_words(0,80,1);read_words(1,80,1);
    // Merge reads overlap unrelated I/D reads, preserving the genuinely independent port.
    fork
      begin for(integer n=0;n<12;n++)write_words(64+n,1,1'(n),1);end
      begin for(integer n=0;n<16;n++)read_words(0,0,8);end
      begin for(integer n=0;n<16;n++)read_words(1,16,8);end
    join
    for(integer a=64;a<80;a+=8)begin fork read_words(0,a,8);read_words(1,a,8);join end
    write_words(16376,8,0,0);
    fork read_words(0,16376,8);read_words(1,16376,8);join
    read_words(0,16384,1,1);read_words(1,16384,1,1);
    // Reset while a response is held must discard the transaction without clearing RAM.
    @(negedge clk_i);i_arvalid_i=1;i_araddr_i=0;i_arlen_i=7;
    @(posedge clk_i);@(negedge clk_i);i_arvalid_i=0;rst_i=1;
    repeat(3)@(negedge clk_i);rst_i=0;
    read_words(0,0,8);read_words(1,0,8);
    if(overlap_cycles==0)$fatal(1,"missing merge/read concurrency");
    $display("C10_BOOT_READ_PORTS_PASS cycles=%0d writes=%0d read_words=%0d overlap=%0d capacity=65536 latency_delta=0 partial_data_change=PASS same_address_old_word=PASS",cycles,writes,read_count,overlap_cycles);
    $finish;
  end
  initial begin #2000000;$fatal(1,"timeout");end
endmodule
