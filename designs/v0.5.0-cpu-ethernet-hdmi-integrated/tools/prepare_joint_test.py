"""Generate joint-bench wiring and RV32I memory/UART stress firmware."""
from pathlib import Path
import re
root = Path(__file__).resolve().parents[1]
tests = root / 'project/tests'

# integrated_dma_fixture.sv is maintained directly, including the production AXI CDC.

# Execute real CPU instructions: dirty L1/L2 write+read, noncached DDR,
# software compare, UART 'J', then repeat with a changing data signature.
words=[];labels={};fixups=[]
def emit(w):words.append(w)
def label(n):labels[n]=len(words)*4
def lui(rd,v):emit((v&0xfffff000)|(rd<<7)|0x37)
def addi(rd,rs,imm):emit(((imm&4095)<<20)|(rs<<15)|(rd<<7)|0x13)
def lw(rd,rs,imm=0):emit(((imm&4095)<<20)|(rs<<15)|(2<<12)|(rd<<7)|3)
def sw(rs,base,imm=0):emit(((imm&0xfe0)<<20)|(rs<<20)|(base<<15)|(2<<12)|((imm&31)<<7)|0x23)
def branch(a,b,target,funct=1):fixups.append((len(words),a,b,target,funct));emit(0)
lui(1,0x84000000);lui(2,0x90000000);lui(3,0x10000000)
lui(9,0x10001000);addi(10,0,0)
addi(4,0,1);addi(7,0,74)
label('loop');sw(4,1);lw(5,1);branch(4,5,'bad')
sw(4,2);lw(5,2);branch(4,5,'bad')
sw(7,3);addi(4,4,1)
branch(10,0,'sd_skip')
lw(11,9,12);addi(12,0,11);branch(11,12,'sd_skip')
addi(12,0,4);sw(12,9,4);addi(12,0,1);sw(12,9,8)
lui(12,0x900f0000);sw(12,9,36);addi(12,0,8);sw(12,9)
addi(10,0,1)
label('sd_skip')
addi(1,1,32);addi(2,2,32)
branch(0,0,'loop',0)
label('bad');addi(7,0,70);sw(7,3);branch(0,0,'bad',0)
for i,a,b,target,funct in fixups:
    off=(labels[target]-4*i)&8191
    words[i]=((off>>12)<<31)|(((off>>5)&63)<<25)|(b<<20)|(a<<15)|(funct<<12)|(((off>>1)&15)<<8)|(((off>>11)&1)<<7)|0x63
(tests/'joint_stress.memh').write_text('@00000800\n'+'\n'.join('%08x'%w for w in words)+'\n')

# Reuse the parent CPU parameter/port set; connect all real DMA channels.
y=(tests/'tb_cache_dma.sv').read_text()
decl=y[y.index('wire [31:0] dma_w2_addr_base_o;'):y.index(' cpu_ddr_storage_subsystem #(')]
cpu=y[y.index(' cpu_ddr_storage_subsystem #('):y.index(' npu_soc_endpoint ep(')]
cpu=cpu.replace('.BOOT_INIT_FILE("")','.BOOT_INIT_FILE(SD_REPEAT ? "tests/joint_repeat_sd.memh" : "tests/joint_stress.memh")').replace('.ENABLE_NPU(1)', '.ENABLE_NPU(0)')
cpu=re.sub(r'^\.npu_[^\n]+\n','',cpu,flags=re.M)
cpu=cpu.replace('.cpu_intr_i(irq)',".cpu_intr_i(1'b0)").replace('.uart_txd_o()', '.uart_txd_o(uart_tx)').replace('.sdclk_o()', '.sdclk_o(sdclk)').replace('.sdcmd_io()', '.sdcmd_io(sdcmd)').replace('.sddat_io()', '.sddat_io(sddat)')
(tests/'joint_cpu_wiring.vh').write_text(decl+cpu)
print('Prepared CPU wiring and RV32 CPU stress program; fixture maintained separately.')
