from pathlib import Path
r=Path(__file__).resolve().parents[2]
p=r/'snapshot/source/ddr/DMA4DDR_ctrl_v1.v'
s=p.read_text()
def change(a,b):
 global s
 assert s.count(a)==1,(a[:100],s.count(a))
 s=s.replace(a,b)
change('    parameter integer ENABLE_R4 = 1,','    parameter integer ENABLE_R4 = 1,\n    parameter integer ENABLE_NPU = 0,')
change('  input  wire         M_AXI_ACLK,','''    // Dedicated, UI-clock NPU channels; each request is one aligned burst
    // of 1..16 physical beats, with its data buffered by npu_shared_dma.
    input wire I_NW_req, input wire [31:0] I_NW_addr,
    input wire [15:0] I_NW_beats, output wire O_NW_grant,
    input wire [AXI_DATA_WIDTH-1:0] I_NW_data,
    input wire [AXI_DATA_WIDTH/8-1:0] I_NW_strb,
    output wire O_NW_take, output reg O_NW_done,
    output wire O_NW_error, output reg O_NW_pending_b,
    input wire I_NR_req, input wire [31:0] I_NR_addr,
    input wire [15:0] I_NR_beats, output wire O_NR_grant,
    output wire [AXI_DATA_WIDTH-1:0] O_NR_data,
    output wire O_NR_valid, output reg O_NR_done,
    output wire O_NR_error,
  input  wire         M_AXI_ACLK,''')
change('           ddr2uart_mode=4;','           ddr2uart_mode=4,\n           ddr2npu_mode=5;')
change('    resize2ddr_mode: O_fdma_wdata_r=O_fdma_w3data;','''    resize2ddr_mode: O_fdma_wdata_r=O_fdma_w3data;
    accel2ddr_mode: begin O_fdma_wdata_r=I_NW_data; O_fdma_wstrb_r=I_NW_strb; end''')
start=s.index('    IDLE:begin\n',s.index('reg [3:0]WR_S'))
end=s.index('    WDDR_REQ: begin',start)
s=s[:start]+'''    IDLE:begin
      if (arb_valid) begin
        arb_next <= (arb_choice==10)?0:arb_choice+1;
        npu_write_owner <= (arb_choice==9);
        npu_read_owner <= (arb_choice==10);
        case(arb_choice)
          0:begin O_fdma_wsize_r<=FDMA_W0X_BURST; O_fdma_waddr_r<=align_axi_write_addr(W0_BASEADDR+{O_fdma_w0bufn,W0_addr}); ddr_write_mode<=isp2ddr_mode; WR_S<=WDDR_REQ;end
          1:begin O_fdma_rsize_r<=FDMA_R0X_BURST; O_fdma_raddr_r<=R0_BASEADDR+{O_fdma_r0bufn,R0_addr}; ddr_read_mode<=ddr2lcd_mode; WR_S<=RDDR_REQ;end
          2:begin O_fdma_rsize_r<=FDMA_R1X_BURST; O_fdma_raddr_r<=R1_BASEADDR+{O_fdma_r1bufn,R1_addr}; ddr_read_mode<=ddr2udp_mode; WR_S<=RDDR_REQ;end
          3:begin O_fdma_wsize_r<=W1_burst_size_auto; O_fdma_waddr_r<=align_axi_write_addr(W1_addr_base+W1_addr); ddr_write_mode<=core2ddr_mode; WR_S<=WDDR_REQ;end
          4:begin O_fdma_wsize_r<=W2_burst_size_auto; O_fdma_waddr_r<=align_axi_write_addr(W2_addr_base+W2_addr); ddr_write_mode<=sd2ddr_mode; WR_S<=WDDR_REQ;end
          5:begin O_fdma_wsize_r<=FDMA_W3X_BURST; O_fdma_waddr_r<=align_axi_write_addr(W3_BASEADDR+{O_fdma_w3bufn,W3_addr}); ddr_write_mode<=resize2ddr_mode; WR_S<=WDDR_REQ;end
          6:begin O_fdma_rsize_r<=R2_burst_size_auto; O_fdma_raddr_r<=R2_addr_base+R2_addr; ddr_read_mode<=ddr2core_mode; WR_S<=RDDR_REQ;end
          7:begin O_fdma_rsize_r<=R3_burst_size_auto; O_fdma_raddr_r<=R3_addr_base+R3_addr; ddr_read_mode<=ddr2accel_mode; WR_S<=RDDR_REQ;end
          8:begin O_fdma_rsize_r<=R4_burst_size_auto; O_fdma_raddr_r<=R4_addr_base+R4_addr; ddr_read_mode<=ddr2uart_mode; WR_S<=RDDR_REQ;end
          9:begin O_fdma_wsize_r<=I_NW_beats; O_fdma_waddr_r<=I_NW_addr; ddr_write_mode<=accel2ddr_mode; WR_S<=WDDR_REQ;end
          10:begin O_fdma_rsize_r<=I_NR_beats; O_fdma_raddr_r<=I_NR_addr; ddr_read_mode<=ddr2npu_mode; WR_S<=RDDR_REQ;end
          default:WR_S<=IDLE;
        endcase
      end
    end
''' + s[end:]
change('reg  [15:0]O_fdma_wsize_r;','''// Rotating priority across ALL old clients and both NPU directions.
// Advance on grant, hold owner until the physical request has completed.
reg [3:0] arb_next,arb_choice;
reg arb_valid,npu_write_owner,npu_read_owner;
wire [10:0] arb_requests={
 (ENABLE_NPU!=0 && I_NR_req && !I_fdma_rbusy),
 (ENABLE_NPU!=0 && I_NW_req && !I_fdma_wbusy),
 (R4_REQ && R4_MS==S_DATA1 && !I_fdma_rbusy),
 (R3_REQ && R3_MS==S_DATA1 && !I_fdma_rbusy),
 (R2_REQ && R2_MS==S_DATA1 && !I_fdma_rbusy),
 (W3_REQ && W3_MS==S_DATA1 && !I_fdma_wbusy),
 (W2_REQ && W2_MS==S_DATA1 && !I_fdma_wbusy),
 (W1_REQ && W1_MS==S_DATA1 && !I_fdma_wbusy),
 (R1_REQ && R1_MS==S_DATA1 && !I_fdma_rbusy),
 (R0_REQ && R0_MS==S_DATA1 && !I_fdma_rbusy),
 (W0_REQ && W0_MS==S_DATA1 && !I_fdma_wbusy)};
integer ai,ax;
always @* begin
 arb_valid=0;arb_choice=0;ax=0;
 for(ai=0;ai<11;ai=ai+1)begin
  ax=arb_next+ai;if(ax>=11)ax=ax-11;
  if(!arb_valid && arb_requests[ax])begin arb_valid=1;arb_choice=ax;end
 end
end
assign O_NW_grant=(WR_S==IDLE)&&arb_valid&&(arb_choice==9);
assign O_NR_grant=(WR_S==IDLE)&&arb_valid&&(arb_choice==10);
assign O_NW_take=npu_write_owner&&I_fdma_wvalid;
assign O_NW_error=O_NW_done&&I_fdma_werror;
assign O_NR_data=I_fdma_rdata;
assign O_NR_valid=npu_read_owner&&I_fdma_rvalid;
reg npu_rerror;
reg [15:0] npu_rbeats;
assign O_NR_error=O_NR_done&&npu_rerror;
always @(posedge I_ui_clk)begin
 if(!I_ui_rstn)begin npu_rerror<=0;npu_rbeats<=0;O_NW_pending_b<=0;end
 else begin
  if(O_NR_grant)begin npu_rerror<=0;npu_rbeats<=0;end
  if(npu_read_owner&&M_AXI_RVALID&&M_AXI_RREADY)begin
   npu_rbeats<=npu_rbeats+1;
   if(M_AXI_RRESP!=0 || M_AXI_RID!=0 || M_AXI_RLAST!=(npu_rbeats+1==O_fdma_rsize_r))npu_rerror<=1;
  end
  case({(npu_write_owner&&M_AXI_AWVALID&&M_AXI_AWREADY),
         (npu_write_owner&&M_AXI_BVALID&&M_AXI_BREADY)})
   2'b10:O_NW_pending_b<=1;
   2'b01:O_NW_pending_b<=0;
   default:;
  endcase
 end
end
reg  [15:0]O_fdma_wsize_r;''')
change("              WR_S            <= 2'd0;","""              WR_S            <= 2'd0;
              arb_next<=0;npu_write_owner<=0;npu_read_owner<=0;
              O_NW_done<=0;O_NR_done<=0;""")
change('  else begin\n    case(WR_S)','  else begin\n    O_NW_done<=0;O_NR_done<=0;\n    case(WR_S)')
change('''      if(I_fdma_wbusy==0&&I_fdma_rbusy==0)
              WR_S            <= 0;''','''      if(I_fdma_wbusy==0&&I_fdma_rbusy==0)begin
              WR_S<=IDLE;
              O_NW_done<=npu_write_owner;O_NR_done<=npu_read_owner;
              npu_write_owner<=0;npu_read_owner<=0;
      end''')
p.write_text(s,encoding='utf-8')
print(p)
