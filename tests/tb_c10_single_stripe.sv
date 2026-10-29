`timescale 1ns/1ps
module tb_c10_single_stripe;
  logic clk=0, rst_n=0, enable=1, generic_weight_phase=1, cfg_generic_weight_slot=0;
  always #5 clk=~clk;
  logic [1:0] cfg_valid=0, cfg_ready, retire_credit=3;
  logic [1:0][31:0] cfg_pixels=0;
  logic [1:0][15:0] cfg_k=0;
  logic [1:0][8:0] cfg_cout=0;
  logic [1:0][3:0] cfg_nt_log2=0;
  logic [1:0][4:0] cfg_shift=0;
  logic [1:0][1:0] cfg_activation=0;
  logic [1:0] s_valid=0, s_ready, w_valid=0, bias_valid=0, m_valid, m_ready=3;
  logic [1:0][511:0] s_data=0;
  logic [1:0][15:0] s_tile=0,s_group=0;
  logic [1:0][6:0] s_row=0,s_count=0;
  logic [1:0][2:0] s_lanes=0;
  logic [1:0][13:0] w_addr=0;
  logic [1:0][255:0] w_data=0;
  logic [1:0][1:0] w_part_mask=0;
  logic [1:0][7:0] bias_addr=0;
  logic [1:0][31:0] bias_data=0;
  wire protocol_error;
  wire [1:0] done,sa_cmdValid,sa_inValid;
  logic [1:0] sa_cmdReady=0,sa_cmdLegal=3,sa_inReady=0,sa_outValid=0;
  logic [1:0][1023:0] sa_outData=0;
  logic [1:0][31:0] sa_outMask=0;
  logic [1:0][15:0] sa_outTag=0;
  logic [1:0][4:0] sa_outIndex=0;
  logic [1:0][1:0] sa_outMode=0;
  logic [10:0] sa_products=1024;
  wire [1:0][511:0] sa_a,sa_b;
  wire [1:0][15:0] sa_cmdK,sa_cmdTag;
  logic packet_phase=0;
  logic [3:0] packet_we=0,packet_re=0;
  logic [3:0][9:0] packet_wa=0,packet_ra=0;
  logic [3:0][255:0] packet_wd=0;
  logic [31:0][71:0] upper_rd=0;
  logic [1055:0] transform_sum=0;
  logic [255:0] transform_quant=0,transform_activated=0;
  wire upper_phase;
  wire [31:0] upper_we,upper_re;
  wire [31:0][8:0] upper_wa,upper_ra;
  wire [31:0][71:0] upper_wd;
  wire [1023:0] transform_bias;
  wire [4:0] transform_shift;
  wire [1:0] transform_activation;
  wire observed_read;
  wire [3:0][255:0] packet_rd;
  wire [1:0][1023:0] m_raw;
  wire [1:0][255:0] m_quant,m_activated;
  wire [1:0][31:0] m_mask;
  wire [1:0][23:0] m_tag;
  wire [1:0][63:0] owner_products;
  wire [1:0][1:0] sa_cmdMode;
  wire [1:0][6:0] sa_cmdM,sa_cmdN;
  wire [1:0] sa_cmdAccumulate,sa_cmdDefer,sa_outReady;
  p125_graph74_frontend #(.EXTERNAL_UPPER(0)) dut(.*);
  integer cycles=0, commands=0, accepted=0, stalls=0;
  integer k_index[0:1],stripe[0:1],tile[0:1],sent_row[0:1],sent_group[0:1];
  integer jobs=0, expected_commands=0;
  logic native_job=0, chain_job=0;
  function automatic [7:0] pattern(input integer owner,input integer pixel,input integer k);
    pattern=8'(owner*53+pixel*7+k*3);
  endfunction
  always @(negedge clk) if(rst_n)begin
    sa_cmdReady=sa_cmdValid[0]?2'b01:2'b10;
    sa_inReady=(cycles%7==2||cycles%7==3)?0:3;
    for(integer f=0;f<2;f++)begin
      s_valid[f]=(f==0||chain_job)&&tile[f]<(chain_job?2:native_job?2:2);
      s_tile[f]=16'(tile[f]);s_group[f]=16'(sent_group[f]);
      s_row[f]=7'(sent_row[f]);s_count[f]=native_job?64:32;s_lanes[f]=4;
      for(integer l=0;l<4;l++)for(integer b=0;b<16;b++)
        s_data[f][l*128+b*8+:8]=pattern(f,tile[f]*(native_job?64:32)+sent_row[f]+l,sent_group[f]*16+b);
    end
  end
  always @(posedge clk)if(rst_n)begin
    cycles<=cycles+1;
    if(protocol_error)$fatal(1,"frontend protocol error job=%0d",jobs);
    if(|(sa_inValid&~sa_inReady))stalls<=stalls+1;
    for(integer f=0;f<2;f++)begin
      if(s_valid[f]&&s_ready[f])begin
        if(sent_group[f]==cfg_k[f]/16-1)begin
          sent_group[f]=0;
          if(sent_row[f]==(native_job?60:28))begin sent_row[f]=0;tile[f]=tile[f]+1;end
          else sent_row[f]=sent_row[f]+4;
        end else sent_group[f]=sent_group[f]+1;
      end
      if(sa_cmdValid[f]&&sa_cmdReady[f])begin
        k_index[f]=0;stripe[f]=int'(sa_cmdTag[f])>>cfg_nt_log2[f];commands<=commands+1;
      end
      if(sa_inValid[f]&&sa_inReady[f])begin
        for(integer r=0;r<(native_job?64:32);r++)
          if(sa_a[f][r*8+:8]!==pattern(f,stripe[f]*(native_job?64:32)+r,k_index[f]))
            $fatal(1,"A mismatch job=%0d owner=%0d stripe=%0d k=%0d row=%0d got=%h expected=%h",jobs,f,stripe[f],k_index[f],r,sa_a[f][r*8+:8],pattern(f,stripe[f]*(native_job?64:32)+r,k_index[f]));
        k_index[f]=k_index[f]+1;accepted<=accepted+1;
      end
    end
  end
  task automatic run_job(input bit native_mode,input bit chain_mode);
    begin
      rst_n=0;s_valid=0;cfg_valid=0;native_job=native_mode;chain_job=chain_mode;
      generic_weight_phase=!chain_mode;
      for(integer f=0;f<2;f++)begin
        tile[f]=0;sent_row[f]=0;sent_group[f]=0;k_index[f]=0;stripe[f]=0;
        cfg_pixels[f]=native_mode?128:64;
        cfg_k[f]=chain_mode?(f==0?256:512):native_mode?144:2304;
        cfg_cout[f]=chain_mode?(f==0?128:256):native_mode?16:32;
        cfg_nt_log2[f]=chain_mode?(f==0?2:3):0;
      end
      repeat(5)@(negedge clk);rst_n=1;
      @(negedge clk);cfg_valid=chain_mode?3:1;
      @(negedge clk);cfg_valid=0;
      expected_commands=commands+(chain_mode?24:2);
      wait(commands==expected_commands);
      wait(!dut.feeding&&!dut.rd_valid);
      repeat(3)@(negedge clk);
      if(tile[0]!=2||(chain_mode&&tile[1]!=2))$fatal(1,"producer did not complete");
      if(protocol_error)$fatal(1,"post job protocol error");
      $display("SINGLE_STRIPE_JOB_PASS job=%0d native=%0d chain=%0d commands=%0d accepted=%0d cycles=%0d",jobs,native_mode,chain_mode,commands,accepted,cycles);
      jobs=jobs+1;
    end
  endtask
  initial begin
    run_job(0,0);run_job(1,0);run_job(0,1);
    if(stalls==0)$fatal(1,"no feed backpressure");
    $display("C10_SINGLE_STRIPE_PORT_PASS jobs=%0d commands=%0d accepted=%0d stalls=%0d cycles=%0d",jobs,commands,accepted,stalls,cycles);
    $finish;
  end
  initial begin #2000000;$fatal(1,"directed timeout job=%0d cmd=%0d",jobs,commands);end
endmodule
