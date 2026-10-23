`timescale 1ns/1ps
module tb_machine_timer;
    reg clk=0,rst=1,wr=0;
    always #3 clk=~clk;
    reg [63:0] now=0;
    reg [11:0] wa=0,ra=0;
    reg [31:0] wd=0;reg [3:0] strb=15;
    wire [31:0] rd;wire [1:0] bre,rre;wire irq;
    soc_machine_timer dut(clk,rst,now,wr,wa,wd,strb,bre,ra,rd,rre,irq);
    task tick;begin @(posedge clk);#1;end endtask
    task write_reg(input [11:0] address,input [31:0] data,input [3:0] mask,input [1:0] expected);
        begin
            @(negedge clk);wa=address;wd=data;strb=mask;wr=1;#1;
            if(bre!==expected)$fatal(1,"timer write response");
            tick;@(negedge clk);wr=0;
        end
    endtask
    task settle(input bit expected);
        begin repeat(4)tick;if(irq!==expected)$fatal(1,"timer irq time=%h got=%b",now,irq);end
    endtask
    initial begin
        tick;tick;@(negedge clk);rst=0;
        settle(0);
        ra=12'h010;#1;if(rd!==32'h58544d31 || rre!==0)$fatal(1,"timer ID");
        write_reg(8,100,15,0);write_reg(12,0,15,0);
        now=99;settle(0);now=100;settle(1);now=101;settle(1);
        write_reg(8,200,1,2);ra=8;#1;if(rd!==100)$fatal(1,"partial write modified compare");
        write_reg(0,0,15,3);write_reg(16,0,15,3);
        write_reg(8,-1,15,0);write_reg(12,1,15,0);write_reg(8,10,15,0);
        now=64'h00000000ffffffff;settle(0);
        now=64'h0000000100000009;settle(0);
        now=64'h000000010000000a;settle(1);
        now=64'h0000000200000000;settle(1);
        write_reg(8,-1,15,0);write_reg(12,-1,15,0);settle(0);
        ra=4;#1;if(rd!==2)$fatal(1,"time high");ra=0;#1;if(rd!==0)$fatal(1,"time low");
        ra=12'h014;#1;if(rre!==3)$fatal(1,"unknown timer register");
        @(negedge clk);rst=1;tick;if(irq!==0)$fatal(1,"reset IRQ");
        $display("PASS machine timer equality/rollover/high-word/rearm/partial-write/reset/errors");$finish;
    end
    initial begin #10000;$fatal(1,"timeout");end
endmodule
