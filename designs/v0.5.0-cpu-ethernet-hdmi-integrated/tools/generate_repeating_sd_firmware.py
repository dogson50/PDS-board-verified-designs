"""RV32I joint workload with repeated native SD DMA reads through real MMIO."""
from pathlib import Path

words, labels, fixups = [], {}, []
def emit(w): words.append(w)
def label(n): labels[n] = len(words) * 4
def lui(rd,v): emit((v & 0xfffff000) | (rd << 7) | 0x37)
def addi(rd,rs,imm): emit(((imm & 4095) << 20) | (rs << 15) | (rd << 7) | 0x13)
def andi(rd,rs,imm): emit(((imm & 4095) << 20) | (rs << 15) | (7 << 12) | (rd << 7) | 0x13)
def lw(rd,rs,imm=0): emit(((imm & 4095) << 20) | (rs << 15) | (2 << 12) | (rd << 7) | 3)
def sw(rs,base,imm=0): emit(((imm & 0xfe0) << 20) | (rs << 20) | (base << 15) | (2 << 12) | ((imm & 31) << 7) | 0x23)
def branch(a,b,target,funct=1): fixups.append((len(words),a,b,target,funct)); emit(0)

lui(1,0x84000000); lui(2,0x90000000); lui(3,0x10000000)
lui(9,0x10001000); addi(4,0,1); addi(7,0,74)
label('loop')
sw(4,1); lw(5,1); branch(4,5,'bad')
sw(4,2); lw(5,2); branch(4,5,'bad')
sw(7,3); addi(4,4,1)
# REG_STATUS bit1 covers card commands, queued start, native data and DMA.
# Never reissue until all sides are idle; treat error/overflow as failure.
lw(11,9,32); andi(12,11,24); branch(12,0,'bad')
andi(12,11,2); branch(12,0,'sd_skip')
lw(11,9,12); addi(12,0,11); branch(11,12,'sd_skip')
addi(12,0,4); sw(12,9,4); addi(12,0,1); sw(12,9,8)
lui(12,0x900f0000); sw(12,9,36); addi(12,0,8); sw(12,9)
label('sd_skip')
addi(1,1,32); addi(2,2,32); branch(0,0,'loop',0)
label('bad'); addi(7,0,70); sw(7,3); branch(0,0,'bad',0)
for i,a,b,target,funct in fixups:
    off = (labels[target]-4*i) & 8191
    words[i] = ((off>>12)<<31) | (((off>>5)&63)<<25) | (b<<20) | (a<<15) | (funct<<12) | (((off>>1)&15)<<8) | (((off>>11)&1)<<7) | 0x63
out = Path(__file__).resolve().parents[1] / 'project/tests/joint_repeat_sd.memh'
out.write_text('@00000800\n' + '\n'.join('%08x' % w for w in words) + '\n', encoding='ascii')
print('Wrote', len(words), 'instructions to', out)
