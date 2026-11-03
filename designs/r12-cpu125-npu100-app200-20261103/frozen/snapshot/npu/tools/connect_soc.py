from pathlib import Path
import re,xml.etree.ElementTree as ET
r=Path(__file__).resolve().parents[2]
iface='''
    // NPU control endpoint, synchronous to the peripheral/core clock.
    output wire npu_wr_valid_o,input wire npu_wr_ready_i,
    output wire [11:0] npu_wr_addr_o,output wire [31:0] npu_wr_data_o,
    input wire npu_wr_rsp_valid_i,output wire npu_wr_rsp_ready_o,
    output wire npu_rd_valid_o,input wire npu_rd_ready_i,
    output wire [11:0] npu_rd_addr_o,input wire [31:0] npu_rd_data_i,
    input wire npu_rd_rsp_valid_i,output wire npu_rd_rsp_ready_o,
'''
ctrl_ports=list(dict.fromkeys(re.findall(r'\bnpu_\w+\b',iface)))
p=r/'snapshot/source/soc/soc_peripheral_subsystem.v';s=p.read_text()
def change(a,b):
 global s
 assert s.count(a)==1,(p,a[:80],s.count(a));s=s.replace(a,b)
change('    parameter [31:0] UART_BASE_ADDR', '    parameter integer ENABLE_NPU=0,\n    parameter [31:0] UART_BASE_ADDR')
change('    // LED CSR outputs.',iface+'    // LED CSR outputs.')
change("localparam [1:0] TARGET_BAD  = 2'd3;","localparam [2:0] TARGET_NPU=3'd3;\n    localparam [2:0] TARGET_BAD=3'd4;")
s=s.replace('localparam [1:0] TARGET_','localparam [2:0] TARGET_')
change('function [1:0] decode_target;','function [2:0] decode_target;')
change('            else\n                decode_target = TARGET_BAD;',"            else if (ENABLE_NPU!=0 && addr[31:12]==20'h10003)\n                decode_target = TARGET_NPU;\n            else\n                decode_target = TARGET_BAD;")
change('    reg [1:0]  wr_target_r, wr_bresp_r;','    reg [2:0] wr_target_r;reg [1:0] wr_bresp_r;')
change('    reg [1:0]  rd_target_r, rd_rresp_r;','    reg [2:0] rd_target_r;reg [1:0] rd_rresp_r;')
change('    // LED register state.', '''    wire wr_npu_selected=(wr_target_r==TARGET_NPU);
    wire rd_npu_selected=(rd_target_r==TARGET_NPU);
    assign npu_wr_valid_o=wr_complete&&wr_npu_selected&&!wr_aw_sent_r&&(wr_wstrb_r==4'hf);
    assign npu_wr_addr_o=wr_addr_r[11:0];
    assign npu_wr_data_o=wr_wdata_r;
    assign npu_wr_rsp_ready_o=wr_aw_sent_r&&wr_npu_selected&&!wr_bvalid_r;
    assign npu_rd_valid_o=rd_active_r&&rd_npu_selected&&!rd_sent_r;
    assign npu_rd_addr_o=rd_addr_r[11:0];
    assign npu_rd_rsp_ready_o=rd_sent_r&&rd_npu_selected&&!rd_rvalid_r;
    // LED register state.''')
change('''            end else if (wr_complete && !wr_internal_done_r &&''','''            end else if (wr_complete && wr_npu_selected) begin
                if(wr_wstrb_r!=4'hf && !wr_internal_done_r)begin
                    wr_internal_done_r<=1;wr_bvalid_r<=1;wr_bresp_r<=2'b10;
                end
                if(npu_wr_valid_o&&npu_wr_ready_i)begin wr_aw_sent_r<=1;wr_w_sent_r<=1;end
                if(npu_wr_rsp_valid_i&&npu_wr_rsp_ready_o)begin wr_bvalid_r<=1;wr_bresp_r<=0;end
            end else if (wr_complete && !wr_internal_done_r &&''')
change('''            end else if (rd_active_r && !rd_internal_done_r &&''','''            end else if (rd_active_r && rd_npu_selected) begin
                if(npu_rd_valid_o&&npu_rd_ready_i)rd_sent_r<=1;
                if(npu_rd_rsp_valid_i&&npu_rd_rsp_ready_o)begin
                    rd_rdata_r<=npu_rd_data_i;rd_rresp_r<=0;rd_rvalid_r<=1;
                end
            end else if (rd_active_r && !rd_internal_done_r &&''')
p.write_text(s)
p=r/'snapshot/source/soc/cpu_ddr_storage_subsystem.v';s=p.read_text()
change('    input wire clk_i, input wire rst_i, input wire ddr_init_done_i,',iface+'    input wire clk_i, input wire rst_i, input wire ddr_init_done_i,')
change('module cpu_ddr_storage_subsystem #(\n','module cpu_ddr_storage_subsystem #(\n    parameter integer ENABLE_NPU=0,\n')
change('    soc_peripheral_subsystem #(\n','    soc_peripheral_subsystem #(\n        .ENABLE_NPU(ENABLE_NPU),\n')
change('        .clk_i(clk_i), .rst_i(PERIPHERAL_RESET_SEPARATE ?',
       ',\n'.join('        .'+n+'('+n+')' for n in ctrl_ports)+',\n        .clk_i(clk_i), .rst_i(PERIPHERAL_RESET_SEPARATE ?')
p.write_text(s)
p=r/'snapshot/source/colorbar2hdmi_ddr_test.sv';s=p.read_text()
raw=(r/'npu/integration/npu_soc_endpoint.sv').read_text()
raw=raw[raw.index(' output wire nw_req_o'):raw.index('\n);')]
rawnames=list(dict.fromkeys(re.findall(r'\b(n[wr]_\w+_[io])\b',raw)))
decls=[]
for m in re.finditer(r'\b(?:input|output)\s+wire\s+(\[[^\]]+\])?\s*([^;]+?)(?=,\s*(?:input|output)\s+wire|$)',raw,re.S):
 width,ns=m.groups();decls.append('wire '+(width or '')+' '+ns.strip().rstrip(',')+';')
ctrl_decl=re.sub(r'\b(?:input|output) wire', 'wire',iface)
ctrl_decl=re.sub(r',\s*(?=wire)', ';\n    ',ctrl_decl).rstrip().rstrip(',')+';'
change('    wire core_clk, soc_clk_200, soc_pll_locked;','''    wire core_clk, soc_clk_200, soc_pll_locked;
    wire npu_clk_50,npu_pll_locked,npu_rst_n,npu_irq;
    npu50_pll u_npu_pll(.clkin1(ref_clk),.clkout0(npu_clk_50),.lock(npu_pll_locked));
    // Flush both ends of every NPU link from the same hardware-reset event.
    // A CPU loader halt/reset must not erase NPU's DDR transaction ownership.
    wire npu_link_rst_n;
    rst_sync #(.STAGES(8)) u_npu_link_rst(.clk(core_clk),
      .rst_n_in(ddr_ip_reset_n&&pll_lock&&npu_pll_locked),.rst_n_out(npu_link_rst_n));
    rst_sync #(.STAGES(8)) u_npu_rst(.clk(npu_clk_50),
      .rst_n_in(ddr_ip_reset_n&&pll_lock&&npu_pll_locked),.rst_n_out(npu_rst_n));
'''+ctrl_decl+'\n'+'\n'.join(decls)+'''
    npu_soc_endpoint u_npu_endpoint(
      .clk(core_clk),.rst_n(npu_link_rst_n),.npu_clk(npu_clk_50),.npu_rst_n(npu_rst_n),
      .wr_valid_i(npu_wr_valid_o),.wr_ready_o(npu_wr_ready_i),.wr_addr_i(npu_wr_addr_o),.wr_data_i(npu_wr_data_o),
      .wr_rsp_valid_o(npu_wr_rsp_valid_i),.wr_rsp_ready_i(npu_wr_rsp_ready_o),
      .rd_valid_i(npu_rd_valid_o),.rd_ready_o(npu_rd_ready_i),.rd_addr_i(npu_rd_addr_o),.rd_data_o(npu_rd_data_i),
      .rd_rsp_valid_o(npu_rd_rsp_valid_i),.rd_rsp_ready_i(npu_rd_rsp_ready_o),.irq_o(npu_irq),
'''+',\n'.join('.'+n+'('+n+')' for n in rawnames)+');')
change('    DMA4DDR_ctrl_v1 #(\n','    DMA4DDR_ctrl_v1 #(\n        .ENABLE_NPU(1),\n')
change('        .I_ui_rstn        (dma_ui_rst_n),','        .I_ui_rstn        (dma_ui_rst_n && npu_link_rst_n),')
change('        .M_AXI_ARESETn    (dma_axi_rst_n),','        .M_AXI_ARESETn    (dma_axi_rst_n && npu_link_rst_n),')
# Connect new raw channels by their direction/name convention.
raw_con=[]
for n in rawnames:
 prefix='I' if n.endswith('_o') else 'O'
 raw_con.append('        .'+prefix+'_'+n[:-2].upper()+'('+n+')')
change('        .W1_addr_base     (cpu_dma_w1_addr_base),',',\n'.join(raw_con)+',\n        .W1_addr_base     (cpu_dma_w1_addr_base),')
change('    ) u_cpu_ddr_storage (','        .ENABLE_NPU(1)\n    ) u_cpu_ddr_storage (') # add comma to previous parameter
s=s.replace('.CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT)\n', '.CPU_CACHE_ADDR_MAX(`SOC_CPU_PRIVATE_CACHE_LIMIT),\n')
change('.cpu_intr_i   (1\'b0)', '.cpu_intr_i   (npu_irq)')
change('        .clk_i             (core_clk), .cpu_clk_i(core_clk), .rst_i             (cpu_storage_rst),',
       ',\n'.join('        .'+n+'('+n+')' for n in ctrl_ports)+',\n        .clk_i             (core_clk), .cpu_clk_i(core_clk), .rst_i             (cpu_storage_rst),')
p.write_text(s)
# A separate generated PLL wrapper: unchanged feedback/VCO, output divider20
# produces 50MHz. Existing CPU/video/DDR PLL wrappers remain untouched.
p=r/'snapshot/ipcore/cpu200_pll/cpu200_pll.v';s=p.read_text().replace('module cpu200_pll (','module npu50_pll (')
s=s.replace('STATIC_RATIO0    = 5.0','STATIC_RATIO0    = 20.0').replace('STATIC_DUTY0     = 5;','STATIC_DUTY0     = 20;')
(r/'npu/integration/npu50_pll.v').write_text(s)
p=r/'main200.fdc';s=p.read_text()
s+='\n# NPU 50MHz, actual PLL output; no timing exceptions added.\ncreate_generated_clock -name {npu_clk_50} -source [get_ports {clk_p}] [get_pins {u_npu_pll/clkout0}] -master_clock [get_clocks {ref_clk}] -multiply_by {2} -divide_by {5}\n'
p.write_text(s)
# Production PDS explicitly adds only the new adapters and PLL, never old PF26 DDR.
f=r/'S30_R17_NPU_SOC_V2.pds';tree=ET.parse(f)
inp=tree.find(".//members[@category='design_set']/task/action/inputs")
new=['npu_shared_dma.sv','npu_mmio_cdc.sv','npu_soc_endpoint.sv','npu50_pll.v']
for n in new:
 item=ET.SubElement(inp,'item',{'type':'FILE','file':'npu/integration/'+n,'format':'verilog','library':'work'})
 options=ET.SubElement(item,'options')
 for name,value in [('format','verilog'),('library','work')]:ET.SubElement(options,'option',{'name':name,'type':'string','value':value})
ET.indent(tree,space='    ');tree.write(f,encoding='utf-8',xml_declaration=True)
print('connected board top, CPU peripheral facade, MMIO, shared DMA and 50MHz PLL')
