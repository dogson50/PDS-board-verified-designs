from pathlib import Path
import shutil,subprocess,json,hashlib
import ddr_boot as host
O=Path(__file__).parent;R=O.parent
P=Path('E:/PDS_CPU/L2_R17_COMBINED_SYNTH/board_r1/sd_extended_build')
B=O/'extensions_build_r2';B.mkdir(exist_ok=False)
for name in ['start.S','trap.c','console.c','console.h','memory.c','soc.h','app.ld','sdio.c','sdio.h']:shutil.copyfile(P/name,B/name)
# Align the older diagnostic template's inclusive limit with the current map.
soc=(B/'soc.h').read_text().replace('#define SOC_BOOT_LIMIT_ADDR  UINT32_C(0x00010000)','#define SOC_BOOT_LIMIT_ADDR  UINT32_C(0x0000ffff)')
(B/'soc.h').write_text(soc)
shutil.copyfile(R/'software/soc_dma_buffer.h',B/'soc_dma_buffer.h')
shutil.copyfile(R/'snapshot/source/soc/soc_address_map.h',B/'soc_address_map.h')
s=(P/'board_io_test.c').read_text().replace('#include "soc.h"','#include "soc.h"\n#include "soc_dma_buffer.h"').replace('UINT32_C(0x97020000)','UINT32_C(0x98020000)')
s=s.replace('    console_puts("SD_DMA_BEGIN\\r\\n");','''    struct soc_dma_buffer buffer;
    uint32_t bytes=(n*4+offset+64+31)&~31u;
    if(soc_dma_buffer_init(&buffer,DMA_BASE,bytes) ||
       soc_dma_buffer_release(&buffer,SOC_DMA_FROM_DEVICE))fail("DMA_RELEASE",0,0,1);
    console_puts("SD_DMA_BEGIN\\r\\n");''')
s=s.replace('    if(result!=SDIO_OK)fail("SD_DMA_COMPLETION",0,0,(uint32_t)result);','''    if(result!=SDIO_OK)fail("SD_DMA_COMPLETION",0,0,(uint32_t)result);
    if(soc_dma_buffer_acquire(&buffer,1))fail("DMA_ACQUIRE",0,0,1);''')
(B/'managed_sd.c').write_text(s)
cmd=json.loads((P/'BUILD.json').read_text())['base_command']
tc=Path(cmd[0]).parent
base=cmd[:cmd.index('-I')]+['-I',str(B),'-T',str(B/'app.ld')]
records=[]
def build(label,sources,flags=[]):
    elf=B/(label+'.elf');binary=B/(label+'.bin')
    args=base+flags+[str(B/n) for n in sources]+['-lgcc','-o',str(elf)]
    cp=subprocess.run(args,capture_output=True,text=True);(B/(label+'_compile.log')).write_text(cp.stdout+cp.stderr);cp.check_returncode()
    subprocess.run([str(tc/'riscv-none-elf-objcopy.exe'),'-O','binary',str(elf),str(binary)],check=True)
    syms={v.split()[2]:int(v.split()[0],16) for v in subprocess.check_output([str(tc/'riscv-none-elf-nm.exe'),'-n',str(elf)],text=True).splitlines() if len(v.split())==3}
    blob=binary.read_bytes();blob+=bytes((-len(blob))%4)
    image=host.make_image(blob,max(len(blob),(syms['__bss_end']-host.BASE+3)&~3),entry=syms['_start'])
    (O/'firmware'/(label+'.XBI')).write_bytes(image)
    records.append(dict(label=label,command=args,image=host.parse_image(image)))
for mode in [4,5,6]:build('managed_sd_'+str(mode),['start.S','trap.c','console.c','memory.c','sdio.c','managed_sd.c'],['-DBOARD_MODE='+str(mode)])
start=(B/'start.S').read_text();start=start[:start.index('.Ltrap:')]+'''.Ltrap:
    addi sp, sp, -8
    sw t0, 0(sp)
    sw t1, 4(sp)
    csrr t0, mcause
    la t1, trap_cause
    sw t0, 0(t1)
    csrr t0, mtval
    la t1, trap_value
    sw t0, 0(t1)
    la t1, trap_count
    lw t0, 0(t1)
    addi t0, t0, 1
    sw t0, 0(t1)
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    lw t0, 0(sp)
    lw t1, 4(sp)
    addi sp, sp, 8
    mret
'''
(B/'npu_off_start.S').write_text(start)
(B/'npu_off.c').write_text('''#include <stdint.h>
#include "console.h"
volatile uint32_t trap_count,trap_cause,trap_value;
int main(void) {
    uint32_t i,x;
    console_puts("NPU_DISABLED_TEST_BEGIN\\r\\n");
    for(i=0;i<16;++i) {
        uintptr_t a=0x10003000u+4*i;
        __asm__ volatile("lw %0,0(%1)" : "=r"(x) : "r"(a) : "memory");
        (void)x;
        if(trap_count!=2*i+1 || trap_cause!=5 || trap_value!=a)goto fail;
        __asm__ volatile("sw %0,0(%1)" :: "r"(i),"r"(a) : "memory");
        if(trap_count!=2*i+2 || trap_cause!=7 || trap_value!=a)goto fail;
    }
    console_puts("NPU_DISABLED_PASS loads=16 stores=16\\r\\n");
    for(;;){}
fail:
    console_puts("NPU_DISABLED_FAIL count=");console_puthex32(trap_count);
    console_puts(" cause=");console_puthex32(trap_cause);
    console_puts(" value=");console_puthex32(trap_value);console_puts("\\r\\n");
    for(;;){}
}
''')
build('npu_disabled',['npu_off_start.S','console.c','memory.c','npu_off.c'])
(B/'BUILD.json').write_text(json.dumps(dict(records=records,files={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in B.iterdir() if p.is_file()}),indent=2))
print('BOARD_EXTENSION_BUILDS_PASS',flush=True)
