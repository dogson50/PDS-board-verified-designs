`timescale 1ns/1ps
// Isolated benchmark memory model, NOT the production DDR/L2 subsystem.
// One outstanding read and write per port. Registered responses; one read
// beat per two cycles. AW and W may arrive independently; W waits for AW.
module d2el_axi_memory_port #(
    parameter DW=64, IDW=1, READ_DELAY=2
)(
    input wire clk, reset,
    input wire arvalid, output wire arready,
    input wire [31:0] araddr, input wire [IDW-1:0] arid,
    input wire [7:0] arlen, input wire [2:0] arsize, input wire [1:0] arburst,
    output reg rvalid, input wire rready,
    output reg [DW-1:0] rdata, output reg [IDW-1:0] rid,
    output wire [1:0] rresp, output reg rlast,
    input wire awvalid, output wire awready,
    input wire [31:0] awaddr, input wire [IDW-1:0] awid,
    input wire [7:0] awlen, input wire [2:0] awsize, input wire [1:0] awburst,
    input wire wvalid, output wire wready,
    input wire [DW-1:0] wdata, input wire [DW/8-1:0] wstrb, input wire wlast,
    output reg bvalid, input wire bready,
    output reg [IDW-1:0] bid, output wire [1:0] bresp
);
reg reading, writing;
reg [31:0] ra, wa;
reg [IDW-1:0] ri;
reg [7:0] rn, wn;
reg [2:0] rs, ws;
reg [1:0] rb, wb;
integer wait_cycles;
assign arready = !reset && !reading && !rvalid;
assign awready = !reset && !writing && !bvalid;
assign wready = !reset && writing && !bvalid;
assign rresp=2'b00;
assign bresp=2'b00;
always @(posedge clk) begin
    if(reset) begin
        reading<=0; writing<=0; rvalid<=0; bvalid<=0;
        rdata<=0; rid<=0; rlast<=0; bid<=0; wait_cycles<=0;
    end else begin
        if(arvalid && arready) begin
            if(arsize > $clog2(DW/8) || arburst > 1)
                $fatal(1,"Unsupported read size/burst");
            reading<=1; ra<=araddr; ri<=arid; rn<=arlen; rs<=arsize; rb<=arburst;
            wait_cycles<=READ_DELAY;
        end
        if(reading && !rvalid) begin
            if(wait_cycles != 0) wait_cycles<=wait_cycles-1;
            else begin
                rvalid<=1; rdata<=tb_d2el.read_mem(ra, DW/8); rid<=ri; rlast<=rn==0;
            end
        end
        if(rvalid && rready) begin
            rvalid<=0;
            if(rlast) reading<=0;
            else begin rn<=rn-1; if(rb==1) ra<=ra+(1<<rs); end
        end
        if(awvalid && awready) begin
            if(awsize > $clog2(DW/8) || awburst > 1)
                $fatal(1,"Unsupported write size/burst");
            writing<=1; wa<=awaddr; bid<=awid; wn<=awlen; ws<=awsize; wb<=awburst;
        end
        if(wvalid && wready) begin
            if(wlast !== (wn==0)) $fatal(1,"WLAST disagrees with AWLEN");
            tb_d2el.write_mem(wa, wdata, wstrb, DW/8);
            if(wn==0) begin writing<=0; bvalid<=1; end
            else begin wn<=wn-1; if(wb==1) wa<=wa+(1<<ws); end
        end
        if(bvalid && bready) bvalid<=0;
    end
end
endmodule
