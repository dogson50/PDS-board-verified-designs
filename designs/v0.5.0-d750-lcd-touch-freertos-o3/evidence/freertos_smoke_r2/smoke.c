#include <stdint.h>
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
static void set_trap_vector(void)
{
    extern void freertos_risc_v_trap_handler(void);
    uintptr_t vector = (uintptr_t)&freertos_risc_v_trap_handler;
    __asm__ volatile ("csrw mtvec, %0" : : "r"(vector) : "memory");
}

/* Absolute deadlines preserve RTOS ticks across a delayed interrupt.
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
