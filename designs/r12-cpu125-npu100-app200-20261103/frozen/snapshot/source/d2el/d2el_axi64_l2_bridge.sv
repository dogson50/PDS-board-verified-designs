// SPDX-License-Identifier: MIT
// Vexii native cache-line AXI (8 x 64 bits) to existing L2 (2 x 8 x 32).
// Contract: aligned 64-byte INCR bursts only. MMIO uses a separate path.
// One read and one write transaction may be outstanding independently.
// Payload storage, not delayed READY, breaks the upstream/downstream paths.
module d2el_axi64_l2_bridge #(
    parameter integer SID_W=1,
    parameter integer MID_W=4
)(
    input wire clk, input wire reset,
    input wire s_arvalid, output wire s_arready,
    input wire [31:0] s_araddr, input wire [SID_W-1:0] s_arid,
    input wire [7:0] s_arlen, input wire [2:0] s_arsize,
    input wire [1:0] s_arburst, input wire [3:0] s_arcache, input wire [2:0] s_arprot,
    output reg s_rvalid, input wire s_rready,
    output reg [63:0] s_rdata, output wire [SID_W-1:0] s_rid,
    output reg [1:0] s_rresp, output reg s_rlast,
    input wire s_awvalid, output wire s_awready,
    input wire [31:0] s_awaddr, input wire [SID_W-1:0] s_awid,
    input wire [7:0] s_awlen, input wire [2:0] s_awsize,
    input wire [1:0] s_awburst, input wire [3:0] s_awcache, input wire [2:0] s_awprot,
    input wire s_wvalid, output wire s_wready,
    input wire [63:0] s_wdata, input wire [7:0] s_wstrb, input wire s_wlast,
    output wire s_bvalid, input wire s_bready,
    output wire [SID_W-1:0] s_bid, output wire [1:0] s_bresp,
    output wire m_arvalid, input wire m_arready,
    output wire [31:0] m_araddr, output wire [MID_W-1:0] m_arid,
    output wire [7:0] m_arlen, output wire [2:0] m_arsize,
    output wire [1:0] m_arburst, output wire [3:0] m_arcache, output wire [2:0] m_arprot,
    input wire m_rvalid, output wire m_rready,
    input wire [31:0] m_rdata, input wire [MID_W-1:0] m_rid,
    input wire [1:0] m_rresp, input wire m_rlast,
    output wire m_awvalid, input wire m_awready,
    output wire [31:0] m_awaddr, output wire [MID_W-1:0] m_awid,
    output wire [7:0] m_awlen, output wire [2:0] m_awsize,
    output wire [1:0] m_awburst, output wire [3:0] m_awcache, output wire [2:0] m_awprot,
    output wire m_wvalid, input wire m_wready,
    output wire [31:0] m_wdata, output wire [3:0] m_wstrb, output wire m_wlast,
    input wire m_bvalid, output wire m_bready,
    input wire [MID_W-1:0] m_bid, input wire [1:0] m_bresp
);
localparam R_IDLE=0, R_ADDR=1, R_DATA=2, R_DRAIN=3;
localparam W_IDLE=0, W_ADDR=1, W_DATA=2, W_RESP=3, W_DONE=4;
reg [1:0] rstate;
reg [2:0] wstate;
reg [31:0] raddr, waddr;
reg [SID_W-1:0] rid, wid;
reg [3:0] rcache, wcache;
reg [2:0] rprot, wprot;
reg rsegment, wsegment;
reg [2:0] rbeat, wbeat;
reg [31:0] rlow;
reg [1:0] rlow_resp, write_resp;
reg wbuf_valid, whalf;
reg [63:0] wbuf_data;
reg [7:0] wbuf_strb;

function automatic [1:0] merge_resp(input [1:0] a,b);
    // No exclusive accesses on this interface. Preserve DECERR over SLVERR.
    if(a==2'b11 || b==2'b11) merge_resp=2'b11;
    else if(a!=2'b00 || b!=2'b00) merge_resp=2'b10;
    else merge_resp=2'b00;
endfunction

assign s_arready=!reset && rstate==R_IDLE;
assign s_rid=rid;
assign m_arvalid=!reset && rstate==R_ADDR;
assign m_araddr={raddr[31:6],rsegment,5'b0};
assign m_arid={{(MID_W-SID_W){1'b0}},rid};
assign m_arlen=8'd7;
assign m_arsize=3'd2;
assign m_arburst=2'b01;
assign m_arcache=rcache;
assign m_arprot=rprot;
// One complete upstream beat is held while stalled. No combinational ready loop.
assign m_rready=!reset && rstate==R_DATA && !s_rvalid;
assign s_awready=!reset && wstate==W_IDLE;
assign s_wready=!reset && wstate==W_DATA && !wbuf_valid;
assign s_bvalid=!reset && wstate==W_DONE;
assign s_bid=wid;
assign s_bresp=write_resp;
assign m_awvalid=!reset && wstate==W_ADDR;
assign m_awaddr={waddr[31:6],wsegment,5'b0};
assign m_awid={{(MID_W-SID_W){1'b0}},wid};
assign m_awlen=8'd7;
assign m_awsize=3'd2;
assign m_awburst=2'b01;
assign m_awcache=wcache;
assign m_awprot=wprot;
assign m_wvalid=!reset && wstate==W_DATA && wbuf_valid;
assign m_wdata=whalf ? wbuf_data[63:32] : wbuf_data[31:0];
assign m_wstrb=whalf ? wbuf_strb[7:4] : wbuf_strb[3:0];
assign m_wlast=wbeat==7;
assign m_bready=!reset && wstate==W_RESP;

always @(posedge clk) begin
    if(reset) begin
        rstate<=R_IDLE; s_rvalid<=0; s_rdata<=0; s_rresp<=0; s_rlast<=0;
        rsegment<=0; rbeat<=0; rid<=0; raddr<=0; rcache<=0; rprot<=0;
        rlow<=0; rlow_resp<=0;
    end else begin
        if(s_rvalid && s_rready) begin
            s_rvalid<=0;
            if(s_rlast) rstate<=R_IDLE;
        end
        case(rstate)
        R_IDLE: if(s_arvalid && s_arready) begin
            rid<=s_arid; raddr<=s_araddr; rcache<=s_arcache; rprot<=s_arprot;
            rsegment<=0; rbeat<=0; rstate<=R_ADDR;
        end
        R_ADDR: if(m_arvalid && m_arready) rstate<=R_DATA;
        R_DATA: if(m_rvalid && m_rready) begin
            if(!rbeat[0]) begin rlow<=m_rdata; rlow_resp<=m_rresp; end
            else begin
                s_rvalid<=1; s_rdata<={m_rdata,rlow};
                s_rresp<=merge_resp(rlow_resp,m_rresp);
                s_rlast<=rsegment && rbeat==7;
            end
            rbeat<=rbeat+1'b1;
            if(rbeat==7) begin
                if(!rsegment) begin rsegment<=1; rstate<=R_ADDR; end
                else rstate<=R_DRAIN;
            end
        end
        default: ;
        endcase
    end
end

always @(posedge clk) begin
    if(reset) begin
        wstate<=W_IDLE; wsegment<=0; wbeat<=0; wbuf_valid<=0; whalf<=0;
        wid<=0; waddr<=0; wcache<=0; wprot<=0; write_resp<=0;
        wbuf_data<=0; wbuf_strb<=0;
    end else begin
        case(wstate)
        W_IDLE: if(s_awvalid && s_awready) begin
            wid<=s_awid; waddr<=s_awaddr; wcache<=s_awcache; wprot<=s_awprot;
            wsegment<=0; wbeat<=0; whalf<=0; write_resp<=0; wstate<=W_ADDR;
        end
        W_ADDR: if(m_awvalid && m_awready) wstate<=W_DATA;
        W_DATA: begin
            if(s_wvalid && s_wready) begin
                wbuf_data<=s_wdata; wbuf_strb<=s_wstrb; wbuf_valid<=1; whalf<=0;
            end
            if(m_wvalid && m_wready) begin
                whalf<=!whalf;
                if(whalf) wbuf_valid<=0;
                wbeat<=wbeat+1'b1;
                if(wbeat==7) wstate<=W_RESP;
            end
        end
        W_RESP: if(m_bvalid && m_bready) begin
            write_resp<=merge_resp(write_resp,m_bresp);
            if(!wsegment) begin wsegment<=1; wstate<=W_ADDR; end
            else wstate<=W_DONE;
        end
        W_DONE: if(s_bvalid && s_bready) wstate<=W_IDLE;
        default: wstate<=W_IDLE;
        endcase
    end
end

`ifndef SYNTHESIS
initial if(SID_W>MID_W || SID_W<1) $fatal(1,"Invalid bridge ID widths");
always @(posedge clk) if(!reset) begin
    if(s_arvalid && s_arready && (s_arlen!=7 || s_arsize!=3 || s_arburst!=1 || s_araddr[5:0]!=0))
        $fatal(1,"Read interface requires an aligned 64-byte line");
    if(s_awvalid && s_awready && (s_awlen!=7 || s_awsize!=3 || s_awburst!=1 || s_awaddr[5:0]!=0))
        $fatal(1,"Write interface requires an aligned 64-byte line");
    if(m_rvalid && m_rready && (m_rid!=m_arid || m_rlast!=(rbeat==7)))
        $fatal(1,"Downstream read ID/RLAST mismatch");
    if(s_wvalid && s_wready && s_wlast!=(wsegment && wbeat==6))
        $fatal(1,"Upstream WLAST mismatch");
    if(m_bvalid && m_bready && m_bid!=m_awid) $fatal(1,"Downstream BID mismatch");
end
`endif
endmodule
