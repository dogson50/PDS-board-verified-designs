"""Real D750 CPU + production FreeRTOS kernel/port/timer, SRAM-only test tasks."""
from pathlib import Path
import hashlib,json,subprocess,sys,time
R=Path(__file__).resolve().parents[1];D=R/'software/freertos_demo';S=R/'project/snapshot/source'
O=R/'evidence'/sys.argv[1];O.mkdir(exist_ok=False)
G=Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
def run(args,name,timeout=180):
    start=time.monotonic()
    try:p=subprocess.run(list(map(str,args)),cwd=O,capture_output=True,text=True,timeout=timeout)
    except subprocess.TimeoutExpired as e:
        (O/(name+'.log')).write_bytes((e.stdout or b'')+(e.stderr or b''))
        (O/'RESULT.json').write_text(json.dumps(dict(status='TIMEOUT',stage=name,timeout_seconds=timeout)))
        raise
    (O/(name+'.log')).write_text(p.stdout+p.stderr)
    assert p.returncode==0,(name,p.stdout[-1500:],p.stderr[-2000:])
    print(name,round(time.monotonic()-start,2),p.stdout[-800:],flush=True)
main=(D/'app/main.c').read_text()
helpers=main[main.index('static void set_trap_vector'):main.index('static void heartbeat_task')]
(O/'smoke.c').write_text('''#include <stdint.h>
#include "FreeRTOS.h"
#include "task.h"
#include "soc_timer.h"
#define LED (*(volatile uint32_t*)0x10002000u)
#define OVERRIDE (*(volatile uint32_t*)0x10002004u)
static StaticTask_t a,b,idle;
static StackType_t sa[256],sb[256],si[256];
static volatile uint32_t ca,cb;
__attribute__((used,externally_visible,noreturn))
void freertos_risc_v_application_exception_handler(void){LED=0xee;for(;;){}}
'''+helpers+'''
void vApplicationGetIdleTaskMemory(StaticTask_t **t,StackType_t **s,uint32_t *n){*t=&idle;*s=si;*n=256;}
static void worker(void *arg){
 uint32_t id=(uint32_t)arg, expected=0x12345678u+id;
 volatile uint32_t guard[8];
 for(uint32_t i=0;i<8;i++)guard[i]=expected+i;
 for(;;){
  for(uint32_t i=0;i<8;i++)if(guard[i]!=expected+i){LED=0xee;for(;;){}}
  if(id)cb++;else ca++;
  if(ca>=4 && cb>=4 && xTaskGetTickCount()>=5){LED=0xa5;for(;;){}}
  taskYIELD();vTaskDelay(1);
 }
}
int main(void){
 OVERRIDE=1;LED=3;set_trap_vector();
 if(!xTaskCreateStatic(worker,"A",256,(void*)0,2,sa,&a))LED=0xee;
 if(!xTaskCreateStatic(worker,"B",256,(void*)1,2,sb,&b))LED=0xee;
 vTaskStartScheduler();LED=0xee;for(;;){}
}
''')
(O/'smoke.ld').write_text('''OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { BOOT(rwx): ORIGIN=0x2000,LENGTH=0xe000 }
SECTIONS {
 .text : { KEEP(*(.text.start)) *(.text .text.*) } > BOOT
 .rodata : { *(.rodata .rodata.*) } > BOOT
 .data : { *(.sdata .sdata.*) *(.data .data.*) } > BOOT
 .bss (NOLOAD) : { . = ALIGN(16);__bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON) . = ALIGN(16); __bss_end = .; } > BOOT
 __ddr_bss_start = __bss_end; __ddr_bss_end = __bss_end; __stack_top = 0xfff0;
 ASSERT(__bss_end < 0xf000,"smoke exceeds SRAM")
 /DISCARD/ : { *(.comment) *(.eh_frame*) *(.riscv.attributes) }
}
'''.replace('ORIGIN=','ORIGIN = ').replace('LENGTH=','LENGTH = '))
src=[D/'startup/start.S',O/'smoke.c',D/'FreeRTOS-Kernel/tasks.c',D/'FreeRTOS-Kernel/list.c',D/'port/port.c',D/'port/portASM.S',R/'software/fatfs_cn/runtime/memory.c']
inc=[D,D/'app',D/'include',D/'port',D/'FreeRTOS-Kernel/include',D/'FreeRTOS-Kernel/portable/GCC/RISC-V']
args=[G/'riscv-none-elf-gcc.exe','-march=rv32im_zicsr','-mabi=ilp32','-mno-relax','-msmall-data-limit=0','-Os','-flto',
 '-ffreestanding','-fno-builtin','-ffunction-sections','-fdata-sections','-nostdlib','-nostartfiles','-include',D/'FreeRTOSConfig.h']
for i in inc:args+=['-I',i]
run(args+['-Wl,--gc-sections,--no-relax,-T'+str(O/'smoke.ld'),*src,'-lgcc','-o',O/'smoke.elf'],'firmware_compile')
run([G/'riscv-none-elf-objcopy.exe','-O','binary',O/'smoke.elf',O/'smoke.bin'],'firmware_bin')
blob=(O/'smoke.bin').read_bytes();blob+=bytes(-len(blob)%4)
(O/'smoke.memh').write_text('@00000800\n'+'\n'.join(f'{int.from_bytes(blob[i:i+4],"little"):08x}' for i in range(0,len(blob),4))+'\n')
tb=(R/'evidence/directed_r1/tb_d750_irq_timer_cpu.sv').read_text().split('    task uart_byte')[0]
tb=tb.replace('tb_d750_irq_timer_cpu','tb_freertos_smoke').replace('irq_timer_cpu.memh','smoke.memh')
tb+='''
 initial begin repeat(30)@(negedge clk);rst=0;end
 integer ticks=0;reg previous_mtip=0;
 initial begin
  repeat(11)begin
   repeat(170000)@(negedge clk);
   $display("PROGRESS time=%d ticks=%d led=%h iaddr=%h daddr=%h",dut.d2el_time,ticks,led,dut.c_i_araddr,dut.c_d_araddr);
  end
 end
 always @(posedge clk) if(!rst)begin
  previous_mtip<=dut.machine_timer_irq;
  if(dut.machine_timer_irq && !previous_mtip)ticks<=ticks+1;
 end
 initial begin
  wait(led==8'ha5 || led==8'hee);
  if(led==8'hee)$fatal(1,"FreeRTOS exception/context failure");
  if(ticks<5)$fatal(1,"insufficient MTIP deadlines %d",ticks);
  $display("PASS D750 FreeRTOS: production kernel/port/timer, two tasks, yield, vTaskDelay, stack/context guards, >=5 real 1kHz MTIP ticks (%d)",ticks);$finish;
 end
 initial begin repeat(1800000)@(negedge clk);$fatal(1,"FreeRTOS timeout led=%h ticks=%d",led,ticks);end
endmodule
'''
(O/'tb_freertos_smoke.sv').write_text(tb)
files=list(json.loads((R/'evidence/directed_r1/CPU_SOURCES.json').read_text()))
run(['C:/iverilog/bin/iverilog.exe','-g2012','-I',S/'soc','-I',S/'cpu/core','-I',S/'ethernet','-s','tb_freertos_smoke','-o',O/'smoke.vvp',*files,O/'tb_freertos_smoke.sv'],'rtl_compile')
run(['C:/iverilog/bin/vvp.exe',O/'smoke.vvp'],'simulation',timeout=900)
(O/'RESULT.json').write_text(json.dumps(dict(status='PASS',cpu_hz=170000000,tick_hz=1000,actual_cpu=True,
 production_kernel_port_timer=True,fixture='SRAM-only stacks; DDR/UI not simulated',board_test=False,
 inputs={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in [*map(Path,files),*src,D/'FreeRTOSConfig.h',D/'app/soc_timer.h',D/'app/main.c',Path(__file__)]}),indent=2))
