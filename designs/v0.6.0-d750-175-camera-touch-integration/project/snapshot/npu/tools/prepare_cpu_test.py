from pathlib import Path
import re,subprocess,struct
r=Path(__file__).resolve().parents[2];tests=r/'npu/tests';e=r/'npu/evidence'
tools=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
(tests/'cpu_start.S').write_text('.section .text.start\n.globl _start\n_start:\n li sp,0xf000\n call main\n1: j 1b\n')
(tests/'cpu_link.ld').write_text('ENTRY(_start)\nSECTIONS { . = 0x2000; .text : { *(.text.start) *(.text*) } .rodata : { *(.rodata*) } .data : { *(.data*) } .bss : { *(.bss*) *(COMMON) } }\n')
cmd=[str(tools/'riscv-none-elf-gcc.exe'),'-march=rv32im_zicsr','-mabi=ilp32','-O2','-mno-relax','-msmall-data-limit=0','-nostdlib','-nostartfiles','-ffreestanding','-fno-builtin',
 '-Wl,--no-relax,--build-id=none','-T',str(tests/'cpu_link.ld'),str(tests/'cpu_start.S'),str(tests/'cpu_npu_driver.c'),'-o',str(e/'cpu_npu.elf')]
subprocess.run(cmd,check=True)
subprocess.run([str(tools/'riscv-none-elf-objcopy.exe'),'-O','binary',str(e/'cpu_npu.elf'),str(e/'cpu_npu.bin')],check=True)
binary=(e/'cpu_npu.bin').read_bytes();image=bytearray(65536);image[8192:8192+len(binary)]=binary
(tests/'cpu_npu.memh').write_text('\n'.join(f'{x[0]:08x}' for x in struct.iter_unpack('<I',image))+'\n')
tb=(tests/'tb_npu_soc.sv').read_text();start=tb.index(' soc_peripheral_subsystem #');end=tb.index(' npu_soc_endpoint ep(',start)
hdr=(r/'snapshot/source/soc/cpu_ddr_storage_subsystem.v').read_text();hdr=hdr[hdr.index(') (')+3:hdr.index('\n);')];hdr=re.sub(r'//[^\n]*','',hdr)
ports=re.findall(r'\b(input|output|inout)\s+wire\s+(\[[^\]]+\])?\s*([^;]+?)(?=,\s*(?:input|output|inout)\s+wire|$)',hdr,re.S)
names=[];wires=[];con={}
for dr,width,ns in ports:
 for n in re.findall(r'\b\w+\b',ns):
  names.append((dr,n))
  if n.startswith('npu_'):con[n]=n
  elif n.startswith('dma_'):
   wires.append('wire '+(width or '')+' '+n+';');con[n]=n
con.update({'clk_i':'ui_clk','cpu_clk_i':'ui_clk','rst_i':'!rst_n','peripheral_rst_i':'!rst_n',
 'ddr_init_done_i':"1'b1",'uart_rxd_i':"1'b1",'cpu_intr_i':'irq'})
board=(r/'snapshot/source/colorbar2hdmi_ddr_test.sv').read_text();params=board[board.index('cpu_ddr_storage_subsystem #(')+len('cpu_ddr_storage_subsystem #('):board.index(') u_cpu_ddr_storage')]
params=re.sub(r'\.BOOT_INIT_FILE\([^\n]+', '.BOOT_INIT_FILE("npu/tests/cpu_npu.memh"),',params)
cpu='\n'.join(wires)+'\n cpu_ddr_storage_subsystem #('+params+') cpu(\n'
cpu+=',\n'.join('.'+n+'('+con.get(n,"1'b0" if dr=='input' else '')+')' for dr,n in names)+');\n'
tb=tb[:start]+cpu+tb[end:]
tb=tb.replace('module tb_npu_soc;','module tb_cpu_npu;')
# Replace fixture constants with actual storage endpoint DMA streams.
for prefix,ch in [('c1','w1'),('c2','w2')]:
 for signal,tail in [('addr','addr_base_o'),('words','filesize_o'),('data','tdata_o'),('strb','tstrb_o'),('start','write_start_o'),('valid','tvalid_o')]:
  tb=re.sub(r'\.'+prefix+'_'+signal+r'\([^)]*\)', '.'+prefix+'_'+signal+'(dma_'+ch+'_'+tail+')',tb)
 # Fixture outputs were omitted in native-only test; add them.
 old='.'+prefix+'_valid(dma_'+ch+'_tvalid_o),'
 new=old+f'\n .{prefix}_ready(dma_{ch}_tready_i),.{prefix}_done(dma_{ch}_done_i),.{prefix}_error(dma_{ch}_error_i),'
 assert old in tb;tb=tb.replace(old,new)
for signal,tail in [('addr','addr_base_o'),('words','filesize_o'),('start','read_start_o'),('ready','tready_o')]:
 tb=re.sub(r'\.cr_'+signal+r'\([^)]*\)', '.cr_'+signal+'(dma_r2_'+tail+')',tb)
tb=tb.replace('.cr_ready(dma_r2_tready_o),','.cr_ready(dma_r2_tready_o),\n .cr_data(dma_r2_tdata_i),.cr_valid(dma_r2_tvalid_i),.cr_last(dma_r2_tlast_i),')
# Boot execution never requests R3; assert it stays unused instead of faking replies.
insert='\n assign dma_r3_tvalid_i=0;assign dma_r3_tdata_i=0;assign dma_r3_tlast_i=0;\n'
tb=tb[:tb.index(' integer writes=')]+insert+'''
 integer cycles=0,irq_cycles=0,ctrl_writes=0,ctrl_reads=0;
 initial begin
  for(integer i=0;i<1048576;i=i+1)ram.mem[i]=8'h5a;
  repeat(30)@(negedge ui_clk);rst_n=1;
 end
 always @(posedge ui_clk)if(rst_n)begin
  cycles=cycles+1;
  if(cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_w!=0)
   $fatal(1,"CPU trap cause=%h PC=%h addr=%h",cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_w,cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_pc_w,cpu.u_cpu.u_cpu.u_core.csr_writeback_exception_addr_w);
  if(cycles%100000==0)begin $display("CPU_PROGRESS cycles=%0d ctrl_writes=%0d ctrl_reads=%0d",cycles,ctrl_writes,ctrl_reads);$fflush();end
  if(irq)irq_cycles=irq_cycles+1;
  if(npu_wr_valid_o&&npu_wr_ready_i)ctrl_writes=ctrl_writes+1;
  if(npu_rd_valid_o&&npu_rd_ready_i)ctrl_reads=ctrl_reads+1;
  if(dma_r3_read_start_o)$fatal(1,"unexpected DDR instruction fetch");
  if(cpu.u_boot_sram.mem_d[1024]===32'hbad00001)$fatal(1,"CPU firmware failed code=%h PC=%h",cpu.u_boot_sram.mem_d[1025],cpu.u_cpu.u_cpu.u_core.lsu_opcode_pc_w);
  if(cpu.u_boot_sram.mem_d[1024]===32'h600d600d)begin
   if(cpu.u_boot_sram.mem_d[1025]!==32'h00040003)$fatal(1,"CPU signature incomplete");
   if(irq_cycles<10||ctrl_writes<28||ctrl_reads<10||ram.legacy_grants<100||ram.npu_grants<8)$fatal(1,"vacuous CPU integration");
   $display("CPU_NPU_PASS cycles=%0d ctrl_writes=%0d ctrl_reads=%0d irq_cycles=%0d DDR_R=%0d DDR_W=%0d legacy_grants=%0d npu_grants=%0d",cycles,ctrl_writes,ctrl_reads,irq_cycles,ram.ar_count,ram.aw_count,ram.legacy_grants,ram.npu_grants);
   $finish;
  end
  if(cycles>2000000)$fatal(1,"CPU timeout PC=%h result=%h detail=%h dma=%d/%d",cpu.u_cpu.u_cpu.u_core.lsu_opcode_pc_w,cpu.u_boot_sram.mem_d[1024],cpu.u_boot_sram.mem_d[1025],ep.u_dma.rs,ep.u_dma.ws);
 end
endmodule
'''
(tests/'tb_cpu_npu.sv').write_text(tb)
# Active CPU + L2 sources selected from the PDS, not globbed PF26 provenance.
import xml.etree.ElementTree as ET
tree=ET.parse(r/'S30_R17_NPU_SOC_V2.pds')
src=[]
for item in tree.findall(".//members[@category='design_set']//item[@type='FILE']"):
 f=item.get('file','')
 if f.startswith(('snapshot/source/cpu/','snapshot/source/soc/','snapshot/source/uart/','snapshot/source/sd/','snapshot/source/cdc/')) and f.endswith(('.v','.sv')):src.append(f)
all_src=(tests/'soc_sources.f').read_text().splitlines()+src
all_src=['+incdir+snapshot/source/cpu/core','+incdir+snapshot/source/soc']+list(dict.fromkeys(all_src))
(tests/'cpu_sources.f').write_text('\n'.join(all_src)+'\n')
print('CPU firmware bytes',len(binary),'sources',len(all_src))
