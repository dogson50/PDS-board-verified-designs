`timescale 1ns/1ps
// Native four-bit card stimulus. Checks host command CRC7, supplies R1/R2/R3/
// R6/R7 and valid CMD6 status/data CRC16. No DUT hierarchy access or forces.
module sd_file_card_model(input wire clk,input wire rst_n,inout wire cmd,inout wire [3:0] dat,
                          output integer commands=0,output integer sectors=0);
 reg[7:0]payload[0:511];integer image_fd,image_bytes;string image_path;
 initial begin
  if(!$value$plusargs("SD_IMAGE=%s",image_path))$fatal(1,"missing SD_IMAGE");
  image_fd=$fopen(image_path,"rb");if(!image_fd)$fatal(1,"missing SD image");
  if($fseek(image_fd,0,2)!=0)$fatal(1,"SD image seek");
  image_bytes=$ftell(image_fd);if(image_bytes!=67108864)$fatal(1,"SD capacity mismatch");
 end
 reg multi_active=0;integer next_lba=0,read_generation=0;
 reg cmd_oe=0,cmd_out=1,dat_oe=0;reg [3:0] dat_out=15;
 assign cmd=cmd_oe?cmd_out:1'bz;
 assign dat=dat_oe?dat_out:4'bzzzz;
 function automatic [6:0] crc7bit(input [6:0] c,input bit b);
  crc7bit={c[5:0],1'b0}^((c[6]^b)?7'h09:0);
 endfunction
 function automatic [15:0] crc16bit(input [15:0] c,input bit b);
  crc16bit={c[14:0],1'b0}^((c[15]^b)?16'h1021:0);
 endfunction
 task automatic response(input integer index,input [31:0] arg,input bit long_response);
  reg [135:0] bits;reg [6:0] c;integer n,len;
  begin
   len=long_response?136:48;bits=0;
   bits[len-1-:40]={2'b00,index[5:0],arg};
   c=0;for(n=len-1;n>=8;n--)c=crc7bit(c,bits[n]);bits[7:0]={c,1'b1};
   repeat(3)@(negedge clk);
   cmd_oe=1;
   for(n=len-1;n>=0;n--)begin cmd_out=bits[n];@(negedge clk);end
   cmd_oe=0;cmd_out=1;
  end
 endtask
 task automatic block_data(input bit switch_status,input bit selected,input integer lba,input bit cancellable,input integer token);
  reg [15:0] crc[0:3];reg [3:0] nib;reg [7:0] value;integer count,slot;
  begin : transfer
   if(!switch_status)begin
    if(lba<0||lba>=image_bytes/512)$fatal(1,"SD LBA out of bounds %0d",lba);
    if($fseek(image_fd,lba*512,0)!=0||$fread(payload,image_fd)!=512)
     $fatal(1,"SD sector read failed LBA=%0d",lba);
   end
   count=switch_status?128:1024;
   for(integer lane=0;lane<4;lane++)crc[lane]=0;
   repeat(110)@(posedge clk);
   if(cancellable&&(!multi_active||token!=read_generation))disable transfer;
   #3;dat_oe=1;dat_out=0;
   for(integer n=0;n<count;n++)begin
    @(posedge clk);#3;if(cancellable&&(!multi_active||token!=read_generation))begin dat_oe=0;dat_out=15;disable transfer;end

    if(switch_status)begin
     nib=0;if(n==27)nib=2;if(n==33)nib=selected?1:0;
    end else begin value=payload[n/2];nib=(n%2==0)?value[7:4]:value[3:0];end
    dat_out=nib;
    for(integer lane=0;lane<4;lane++)crc[lane]=crc16bit(crc[lane],nib[lane]);
   end
   for(integer n=15;n>=0;n--)begin
    @(posedge clk);#3;if(cancellable&&(!multi_active||token!=read_generation))begin dat_oe=0;dat_out=15;disable transfer;end
dat_out={crc[3][n],crc[2][n],crc[1][n],crc[0][n]};
   end
   @(posedge clk);#3;dat_out=15;
   @(posedge clk);#3;dat_oe=0;
   if(!switch_status)sectors++;
  end
 endtask
 initial forever begin
  integer token;
  wait(rst_n&&multi_active);token=read_generation;
  block_data(0,0,next_lba,1,token);
  if(token==read_generation)next_lba=next_lba+1;
 end
 initial forever begin
  reg [47:0] req;reg [6:0] crc;integer index;reg [31:0] arg;
  @(posedge clk);
  if(rst_n && cmd===1'b0)begin
   req=0;
   for(integer n=46;n>=0;n--)begin @(posedge clk);req[n]=cmd;end
   if(req[46]!==1'b1||req[0]!==1'b1)$fatal(1,"SD command framing");
   crc=0;for(integer n=47;n>=8;n--)crc=crc7bit(crc,req[n]);
   if(crc!==req[7:1])$fatal(1,"SD host command CRC");
   index=req[45:40];arg=req[39:8];commands++;
   $display("SD_CARD_COMMAND time=%0t CMD%0d arg=%h",$time,index,arg);
   case(index)
    0: repeat(260)@(posedge clk);
    8: response(8,32'h1aa,0);
    41: response(63,32'hc0100000,0);
    2: response(63,0,1);
    3: response(3,32'h12340000,0);
    6: begin
     response(6,0,0);
     if(arg!=2)block_data(1,arg[31],0,0,0);
    end
    17: begin
     if(multi_active)$fatal(1,"CMD17 during multi read");
     response(17,0,0);block_data(0,0,arg,0,0);
    end
    18: begin
     if(multi_active)$fatal(1,"Repeated CMD18 before CMD12");
     response(18,0,0);read_generation++;next_lba=arg;multi_active=1;
    end
    12: begin
     if(!multi_active)$fatal(1,"CMD12 without CMD18");
     multi_active=0;read_generation++;response(12,0,0);
    end
    7,16,55:response(index,0,0);
    default:$fatal(1,"unsupported SD command %0d",index);
   endcase
  end
 end
endmodule
