`timescale 1ns/1ps
module mdio_case #(parameter ID2=16'hc916,RX=1,BAD_READBACK=0,NO_ACK=0)(output reg finished=0);
 reg clk=0,rst_n=0;
 always #4 clk=~clk;
 tri1 mdio;
 wire mdc,done,found;
 wire [15:0] id1,id2,bmsr,tx,rx;
 wire [31:0] status;
 rtl8211f_mdio_init #(.RX_DELAY_ENABLE(RX),.STARTUP_WAIT_CYCLES(2),.POLL_PERIOD_CYCLES(16)) dut(
  .clk,.rst_n,.mdc,.mdio,.init_done(done),.phy_found(found),.phy_id1(id1),.phy_id2(id2),
  .phy_bmsr(bmsr),.phy_delay_tx(tx),.phy_delay_rx(rx),.diag_status(status));

 integer bitno=0,writes=0;
 reg [1:0] op=0;
 reg [4:0] address=0,register=0;
 reg [15:0] data=0,read_value=0,page=0,extension=0,delay_f_tx=16'h0009,delay_f_rx=16'h0011,delay_e=16'h0021;
 wire selected=address==0&&!NO_ACK;
 assign mdio=(selected&&op==2'b10&&bitno>=47&&bitno<=63) ?
             (bitno==47 ? 1'b0 : read_value[63-bitno]) : 1'bz;
 always @(negedge dut.u_mdio.busy) begin bitno=0;op=0;address=0;register=0;data=0;end
 always @(posedge mdc) begin
  if(bitno==34||bitno==35)op={op[0],mdio};
  if(bitno>=36&&bitno<=40)address={address[3:0],mdio};
  if(bitno>=41&&bitno<=45)register={register[3:0],mdio};
  if(bitno==45) begin
   read_value=16'hffff;
   if(selected) begin
    case(register)
     2:read_value=16'h001c;
     3:read_value=ID2;
     0:read_value=16'h1140;
     1:read_value=16'h796d;
     5'h11:if(page==16'hd08&&ID2==16'hc916)read_value=BAD_READBACK ? 16'h0009 : delay_f_tx;
     5'h15:if(page==16'hd08&&ID2==16'hc916)read_value=delay_f_rx;
     5'h1c:if(page==7&&extension==16'ha4&&ID2==16'hc915)read_value=BAD_READBACK ? 16'h0021 : delay_e;
     default:read_value=0;
    endcase
   end
  end
  if(bitno>=48)data={data[14:0],mdio};
  if(bitno==63&&selected&&op==2'b01) begin
   writes=writes+1;
   case(register)
    31:page=data;
    5'h1e:begin
     if(ID2!=16'hc915||page!=7||data!=16'ha4)$fatal(1,"Wrong E extension");
     extension=data;
    end
    5'h1c:begin
     if(ID2!=16'hc915||page!=7||extension!=16'ha4)$fatal(1,"Wrong E page");
     if(data!=(RX ? 16'h3821 : 16'h2821))$fatal(1,"E unrelated bits or delay policy changed");
     delay_e=data;
    end
    5'h11:begin
     if(ID2!=16'hc916||page!=16'hd08||data!=16'h0109)$fatal(1,"Wrong F TX contract");
     delay_f_tx=data;
    end
    5'h15:begin
     if(ID2!=16'hc916||page!=16'hd08||data!=(RX ? 16'h0019 : 16'h0011))$fatal(1,"Wrong F RX contract");
     delay_f_rx=data;
    end
    0:if(page!=0||!data[15])$fatal(1,"Wrong BMCR reset");
    default:$fatal(1,"Unexpected PHY write");
   endcase
  end
  bitno=bitno+1;
 end
 initial begin
  #50;rst_n=1;
  wait(done||status[31:24]==8'he0);
  if(NO_ACK||ID2==16'hc917) begin
   if(done||writes||!status[5])$fatal(1,"Unknown/noACK PHY was accepted or written");
  end else if(BAD_READBACK) begin
   if(done||!status[5])$fatal(1,"Delay mismatch accepted");
  end else begin
   if(!done||!found||{id1,id2}!={16'h001c,16'(ID2)}||status[5:0]!=6'h1f||!bmsr[2])$fatal(1,"PHY qualification mismatch");
   if(ID2==16'hc915&&(tx!=delay_e||rx!=delay_e))$fatal(1,"E readback missing");
   if(ID2==16'hc916&&(tx!=delay_f_tx||rx!=delay_f_rx))$fatal(1,"F readback missing");
  end
  $display("MDIO_CASE_PASS id2=%h rx=%0d bad_readback=%0d no_ack=%0d writes=%0d",ID2,RX,BAD_READBACK,NO_ACK,writes);
  finished=1;
 end
endmodule

module tb_mdio_models;
 wire [7:0] finished;
 mdio_case #(.ID2(16'hc916),.RX(1)) f1(finished[0]);
 mdio_case #(.ID2(16'hc916),.RX(0)) f0(finished[1]);
 mdio_case #(.ID2(16'hc915),.RX(1)) e1(finished[2]);
 mdio_case #(.ID2(16'hc915),.RX(0)) e0(finished[3]);
 mdio_case #(.ID2(16'hc917)) unknown_phy(finished[4]);
 mdio_case #(.BAD_READBACK(1)) mismatch_f(finished[5]);
 mdio_case #(.ID2(16'hc915),.BAD_READBACK(1)) mismatch_e(finished[6]);
 mdio_case #(.NO_ACK(1)) no_ack(finished[7]);
 initial begin wait(&finished);$display("MDIO_MODELS_PASS real_clause22_serial E/F/unknown/noACK/readback_mismatch");$finish;end
 initial begin #10000000;$fatal(1,"MDIO timeout");end
endmodule
