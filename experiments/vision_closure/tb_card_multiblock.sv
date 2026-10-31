`timescale 1ns/1ps
// External stimulus regression only, not a DUT SD-controller qualification.
module tb_card_multiblock;
 reg clk=0, rst_n=0, host_oe=0, host_cmd=1;
 always #16 clk=~clk;
 tri1 cmd; tri1 [3:0] dat;
 assign cmd=host_oe?host_cmd:1'bz;
 integer commands,sectors,fd;
 string image;
 reg[7:0] expected[0:511];
 sd_file_card_model card(clk,rst_n,cmd,dat,commands,sectors);
 function automatic[6:0] crc7(input[6:0] c,input bit b);
  crc7={c[5:0],1'b0}^((c[6]^b)?7'h09:0);
 endfunction
 function automatic[15:0] crc16(input[15:0] c,input bit b);
  crc16={c[14:0],1'b0}^((c[15]^b)?16'h1021:0);
 endfunction
 task automatic command(input[5:0] index,input[31:0] address);
  reg[47:0] bits,reply;reg[6:0] crc;
  begin
   bits={2'b01,index,address,8'h01};crc=0;
   for(integer n=47;n>=8;n--)crc=crc7(crc,bits[n]);
   bits[7:1]=crc;
   @(negedge clk);host_oe=1;
   for(integer n=47;n>=0;n--)begin host_cmd=bits[n];@(negedge clk);end
   host_oe=0;host_cmd=1;
   do @(posedge clk);while(cmd!==0);
   reply=0;
   for(integer n=46;n>=0;n--)begin @(posedge clk);reply[n]=cmd;end
   crc=0;for(integer n=47;n>=8;n--)crc=crc7(crc,reply[n]);
   if(reply[45:40]!==index||reply[7:1]!==crc||reply[0]!==1'b1)
    $fatal(1,"card response framing/CRC index=%0d",index);
   @(negedge clk);
  end
 endtask
 task automatic block_check(input integer lba);
  reg[15:0] crc[0:3];reg[3:0] nib;
  begin
   if($fseek(fd,lba*512,0)||$fread(expected,fd)!=512)$fatal(1,"oracle read");
   for(integer lane=0;lane<4;lane++)crc[lane]=0;
   do @(negedge clk);while(dat!==0);
   for(integer n=0;n<1024;n++)begin
    @(negedge clk);nib=dat;
    if(nib!==(n%2==0?expected[n/2][7:4]:expected[n/2][3:0]))
     $fatal(1,"card bytes lba=%0d nibble=%0d",lba,n);
    for(integer lane=0;lane<4;lane++)crc[lane]=crc16(crc[lane],nib[lane]);
   end
   for(integer n=15;n>=0;n--)begin
    @(negedge clk);
    if(dat!=={crc[3][n],crc[2][n],crc[1][n],crc[0][n]})$fatal(1,"card data CRC");
   end
   @(negedge clk);if(dat!==15)$fatal(1,"card end bit");
   repeat(2)@(negedge clk);
  end
 endtask
 initial begin
  if(!$value$plusargs("SD_IMAGE=%s",image))$fatal(1,"missing image");
  fd=$fopen(image,"rb");if(!fd)$fatal(1,"oracle open");
  repeat(4)@(negedge clk);rst_n=1;
  command(18,32'h2ae2);block_check('h2ae2);block_check('h2ae3);command(12,0);
  repeat(140)@(negedge clk);if(dat!==15||sectors!=2)$fatal(1,"CMD12 failed to cancel queued block");
  command(18,32'h2b00);block_check('h2b00);command(12,0);
  repeat(140)@(negedge clk);
  if(commands!=4||sectors!=3||dat!==15)$fatal(1,"restart/cancel counters");
  $display("CARD_MODEL_MULTIBLOCK_PASS bytes=1536 CMD18=2 CMD12=2 sectors=3 CRC=checked clk=31.25MHz");
  $finish;
 end
 initial begin #200000;$fatal(1,"card model regression timeout");end
endmodule
