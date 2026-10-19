"""Port the frozen LCD software copy to the D750 timer and address map."""
from pathlib import Path
import re
root=Path(__file__).resolve().parents[1]
demo=root/'software/freertos_demo'
def save(p,s):p.write_text(s,encoding='utf-8')
for name in ('gt911.c','lcd_service.c'):
    p=demo/'app'/name;s=p.read_text();assert '0x10004000' in s
    save(p,s.replace('0x10004000','0x10006000'))
for name in ('include/soc.h','app/main.c'):
    p=root/'software/fatfs_cn'/name
    save(p,p.read_text().replace('0x100040','0x100060'))
p=demo/'FreeRTOSConfig.h';s=p.read_text().replace('200000000UL','170000000UL').replace('at 200 MHz','at 170 MHz')
start=s.index('/* This CPU implements a single-shot');stop=s.index('#define configMAX_PRIORITIES',start)
s=s[:start]+'''/* Standard MTIP from the SoC MMIO timer; compare uses the same 170 MHz
 * timebase as D750 rdtime. There is no private 0x7c0 timer CSR. */
#define configMTIME_BASE_ADDRESS        ( 0x10007000UL )
#define configMTIMECMP_BASE_ADDRESS     ( 0x10007008UL )

'''+s[stop:];save(p,s)
p=demo/'app/main.c';s=p.read_text().replace('#include "benchmark_service.h"','#include "benchmark_service.h"\n#include "soc_timer.h"')
start=s.index('static inline uint32_t read_mcycle');end=s.index('/* The default port handler',start)
s=s[:start]+s[end:]
start=s.index('/* The upstream RISC-V port declares');end=s.index('static void heartbeat_task',start)
s=s[:start]+'''/* Absolute deadlines preserve RTOS ticks across a delayed interrupt.
 * The RV32 compare sequence prevents transient deadlines in the past. */
extern uint64_t ullNextTime;
void vPortSetupTimerInterrupt(void)
{
    ullNextTime=soc_timer_read()+(uint32_t)configMTIME_TICK_INCREMENT;
    soc_timer_compare(ullNextTime);
}
__attribute__((used,externally_visible))
void vPortReloadTimer(void)
{
    ullNextTime+=(uint32_t)configMTIME_TICK_INCREMENT;
    soc_timer_compare(ullNextTime);
}

'''+s[end:];s=s.replace('The seed5 private window','The D750 private window');save(p,s)
p=demo/'port/portASM.S';s=p.read_text();start=s.index('.macro portUPDATE_MTIMER_COMPARE_REGISTER');end=s.index('    .endm',start)+len('    .endm')
s=s[:start]+'''.macro portUPDATE_MTIMER_COMPARE_REGISTER
    /* Complete context is already saved. MTIP follows the MMIO compare. */
    call vPortReloadTimer
    .endm'''+s[end:];save(p,s)
p=demo/'app/gt911.c';s=p.read_text()
s=s.replace('// This CPU latches MEIP; completing the peripheral alone is not enough.\n        __asm__ volatile ("fence iorw, iorw\\n csrc mip, %0" :: "r"(UINT32_C(0x800)) : "memory");',
    '// VexiiRiscv MEIP is a level; claim/EOI and source drain remove it.\n        __asm__ volatile ("fence iorw, iorw" ::: "memory");')
start=s.index('static void delay_short(void)');end=s.index('static uint32_t sample_bus',start)
s=s[:start]+'''static void delay_cycles(uint32_t cycles)
{
    uint32_t begin,now;
    __asm__ volatile("csrr %0,mcycle":"=r"(begin));
    do { __asm__ volatile("csrr %0,mcycle":"=r"(now)); } while((uint32_t)(now-begin)<cycles);
}
static void delay_short(void) { delay_cycles(configCPU_CLOCK_HZ/500000u); }
static void delay_ms(uint32_t milliseconds)
{
    while(milliseconds--) delay_cycles(configCPU_CLOCK_HZ/1000u);
}

'''+s[end:];save(p,s)
p=demo/'app/lcd_service.c';s=p.read_text();start=s.index('static void delay_cycles(uint32_t count)');end=s.index('static void lcd_write',start)
s=s[:start]+'''static void delay_cycles(uint32_t count)
{
    uint32_t begin,now;
    __asm__ volatile("csrr %0,mcycle":"=r"(begin));
    do { __asm__ volatile("csrr %0,mcycle":"=r"(now)); } while((uint32_t)(now-begin)<count);
}

'''+s[end:];s=s.replace('delay_cycles(24000000u)','delay_cycles(configCPU_CLOCK_HZ/8u)');save(p,s)
p=demo/'app/xingshu_ui.c';save(p,p.read_text().replace('200 MHz','170 MHz'))
p=demo/'app/benchmark_service.c';s=p.read_text().replace('lcd_seed5 cpu_hz=0bebc200','d750_lcd_touch cpu_hz=0a21fe80');save(p,s)
# Keep old project's tasks untouched. Every build/download path is local.
for name in ('build_freertos_demo.ps1','compile_cpu.ps1','verify_xingshu_ui.ps1','render_ui_host_check.py'):
    s=(root.parent/'tasks'/name).read_text(encoding='utf-8-sig')
    s=s.replace('lcd_zjy350p20ctg21\\software\\','software\\')
    s=s.replace('"lcd_zjy350p20ctg21\\archive\\xingshu_ui_20261019\\host_verify"','"evidence\\host_verify"')
    s=s.replace('"sdcard\\xingshu_v2\\SYSTEM"','"..\\sdcard\\xingshu_v2\\SYSTEM"')
    s=s.replace('cpu_config_hz = 200000000','cpu_config_hz = 170000000')
    s=s.replace('"lcd_zjy350p20ctg21_touch_irq_timing_pass_seed5.sbit"','"D750_LCD_TOUCH.sbit"')
    s=s.replace('intended_bitstream_sha256 = "f93a94f81c5b0fca4895b4776191f2e3dc1c51ed5bee1e72f7c1451400509c01"','intended_bitstream_sha256 = $null')
    s=s.replace('name = "Xingshu FreeRTOS GUI"','name = "Xingshu D750 FreeRTOS GUI"')
    save(root/'tasks'/name,s)
assert '0x7c0' not in (demo/'port/portASM.S').read_text()
assert 'csrc mip' not in (demo/'app/gt911.c').read_text()
print('D750 firmware port written; LCD=0x10006000, timer=0x10007000, CPU=170MHz')
