`timescale 1ns/1ps
// External behavioral SDHC card at the native pin boundary. No DUT forces.
// Supports the initialization/read subset used by the actual controller.
// It deliberately varies block gaps; analog pad/PCB behavior is not modeled.
module native_sd_card(input wire reset, sdclk, inout wire cmd, inout wire [3:0] dat);
  byte unsigned disk[0:4194303];
  reg cmd_oe=0,cmd_value=1,dat_oe=0;
  reg[3:0]dat_value=15;
  assign cmd=cmd_oe?cmd_value:1'bz;
  assign dat=dat_oe?dat_value:4'bzzzz;
  integer commands=0,blocks=0,hs_blocks=0,read_commands=0;
  integer cmd_bits=0,fd,loaded;
  reg[47:0]shift=0;
  reg[5:0]request_cmd;
  reg[31:0]request_arg;
  reg response_active=0,app_prefix=0;
  reg data_pending=0,data_hs=0,data_multi=0,stop_read=0;
  reg[31:0]data_lba=0;
  event command_event,data_event;

  function automatic[6:0] crc7(input[39:0]bits);
    reg[6:0]c;integer i;reg feedback;
    begin c=0;for(i=39;i>=0;i=i-1)begin
      feedback=c[6]^bits[i];c={c[5:0],1'b0};if(feedback)c=c^7'h09;
    end crc7=c;end
  endfunction
  function automatic[15:0] crc16(input[15:0]c,input bit value);
    crc16={c[14:0],1'b0}^((c[15]^value)?16'h1021:16'h0000);
  endfunction

  initial begin
    fd=$fopen("sd.img","rb");if(!fd)$fatal(1,"missing SD image");
    loaded=$fread(disk,fd);$fclose(fd);
    if(loaded!=4194304)$fatal(1,"wrong SD image bytes %0d",loaded);
  end

  always@(posedge sdclk)begin
    if(reset)begin cmd_bits=0;shift=0;end
    else if(!response_active)begin
      if(cmd_bits==0)begin
        if(cmd===1'b0)begin shift=0;cmd_bits=1;end
      end else begin
        if(cmd!==1'b0&&cmd!==1'b1)$fatal(1,"unknown SD command bit");
        shift={shift[46:0],cmd};
        if(cmd_bits==47)begin
          cmd_bits=0;
          if(shift[47:46]!==2'b01||shift[0]!==1'b1||crc7(shift[47:8])!==shift[7:1])
            $fatal(1,"bad host SD command/CRC packet=%h",shift);
          request_cmd=shift[45:40];request_arg=shift[39:8];
          response_active=1;commands=commands+1;
          $display("SD_CARD_CMD index=%0d arg=%h",request_cmd,request_arg);
          ->command_event;
        end else cmd_bits=cmd_bits+1;
      end
    end
  end

  task automatic respond(input[5:0]index,input[31:0]argument);
    reg[39:0]head;reg[47:0]bits;integer i;
    begin
      head={2'b00,index,argument};bits={head,crc7(head),1'b1};
      repeat(5)@(negedge sdclk);
      cmd_oe=1;
      for(i=47;i>=0;i=i-1)begin cmd_value=bits[i];@(negedge sdclk);end
      cmd_oe=0;cmd_value=1;
    end
  endtask

  initial forever begin
    @command_event;
    case(request_cmd)
      0:begin app_prefix=0;repeat(4)@(negedge sdclk);end
      8:respond(8,32'h000001aa);
      55:begin app_prefix=1;respond(55,32'h00000020);end
      41:begin if(!app_prefix)$fatal(1,"ACMD41 without CMD55");app_prefix=0;respond(63,32'hc0100000);end
      2:respond(63,32'h12345678); // Remaining R2 bits are ignored by this host.
      3:respond(3,32'h12340000);
      7:respond(7,0);
      6:begin
        if(app_prefix)begin
          if(request_arg!=2)$fatal(1,"unsupported ACMD6");app_prefix=0;respond(6,0);
        end else begin
          if(request_arg!=32'h00fffff1&&request_arg!=32'h80fffff1)$fatal(1,"unsupported CMD6 switch");
          if(data_pending)$fatal(1,"overlapping data phase");
          data_hs=1;data_multi=0;data_pending=1;stop_read=0;
          ->data_event;respond(6,0);
        end
      end
      16:begin if(request_arg!=512)$fatal(1,"unsupported block size");respond(16,0);end
      17,18:begin
        if(data_pending)$fatal(1,"overlapping SD read");
        if(request_arg>=8192)$fatal(1,"read outside modeled SD card");
        data_hs=0;data_multi=request_cmd==18;data_lba=request_arg;data_pending=1;stop_read=0;
        read_commands=read_commands+1;->data_event;respond(request_cmd,0);
      end
      12:begin stop_read=1;respond(12,0);end
      default:$fatal(1,"unsupported SD command %0d",request_cmd);
    endcase
    response_active=0;
  end

  task automatic send_block(input bit highspeed,input[31:0]lba);
    reg[15:0]crc[0:3];reg[3:0]nibble;reg[7:0]value;
    integer n,lane,total;
    begin
      total=highspeed?128:1024;
      for(lane=0;lane<4;lane=lane+1)crc[lane]=0;
      @(negedge sdclk);dat_oe=1;dat_value=0;
      for(n=0;n<total&&!stop_read;n=n+1)begin
        @(negedge sdclk);
        if(highspeed)begin
          nibble=0;
          case(n)
            27:nibble=2; // group 1 supports high speed
            33:nibble=1; // selected function 1
            35:nibble=1; // status version 1, busy bits clear
          endcase
        end else begin
          value=disk[lba*512+(n>>1)];
          nibble=n[0]?value[3:0]:value[7:4];
        end
        dat_value=nibble;
        for(lane=0;lane<4;lane=lane+1)crc[lane]=crc16(crc[lane],nibble[lane]);
      end
      if(!stop_read)begin
        for(n=15;n>=0;n=n-1)begin
          @(negedge sdclk);for(lane=0;lane<4;lane=lane+1)dat_value[lane]=crc[lane][n];
        end
        @(negedge sdclk);dat_value=15;
        @(negedge sdclk);dat_oe=0;
        if(highspeed)hs_blocks=hs_blocks+1;else blocks=blocks+1;
      end else begin dat_oe=0;dat_value=15;end
    end
  endtask

  initial forever begin
    @data_event;
    // Legal finite card access latency. Host command completion currently
    // waits for the full response receive window before arming data reads.
    repeat(180)@(negedge sdclk);
    send_block(data_hs,data_lba);
    while(data_multi&&!stop_read)begin
      data_lba=data_lba+1;
      repeat(40)@(negedge sdclk);
      if(!stop_read)send_block(0,data_lba);
    end
    data_pending=0;
  end
endmodule
