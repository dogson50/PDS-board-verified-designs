#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

#ifndef __ASSEMBLER__
#include <stdint.h>
#endif

/* R15 CPU and fabric machine timer use independent clock domains. */
#define configCPU_CLOCK_HZ              ( 125000000UL )
#define configMTIME_CLOCK_HZ            ( 200000000UL )
#define configTICK_RATE_HZ              ( 1000U )
#define configMTIME_TICK_INCREMENT      ( configMTIME_CLOCK_HZ / configTICK_RATE_HZ )

/* Standard MTIP from the SoC MMIO timer; compare uses the same 200 MHz
 * timebase as D750 rdtime. There is no private 0x7c0 timer CSR. */
#define configMTIME_BASE_ADDRESS        ( 0x10007000UL )
#define configMTIMECMP_BASE_ADDRESS     ( 0x10007008UL )

#define configMAX_PRIORITIES             5
#define configMINIMAL_STACK_SIZE        256
#define configTOTAL_HEAP_SIZE           0
#define configMAX_TASK_NAME_LEN         16
#define configUSE_PREEMPTION            1
#define configUSE_TIME_SLICING           1
#define configUSE_IDLE_HOOK              0
#define configUSE_TICK_HOOK              0
#define configUSE_16_BIT_TICKS           0
#define configUSE_MUTEXES                1
#define configUSE_RECURSIVE_MUTEXES     0
#define configUSE_COUNTING_SEMAPHORES   1
#define configUSE_QUEUE_SETS             0
#define configUSE_TIMERS                 0
#define configUSE_TASK_NOTIFICATIONS    1
#define configUSE_TRACE_FACILITY         0
#define configUSE_STATS_FORMATTING_FUNCTIONS 0
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 0

#define configSUPPORT_STATIC_ALLOCATION  1
#define configSUPPORT_DYNAMIC_ALLOCATION 0
#define configCHECK_FOR_STACK_OVERFLOW   0
#define configUSE_MALLOC_FAILED_HOOK     0
#define configASSERT( x )                do { if ( !( x ) ) { taskDISABLE_INTERRUPTS(); for ( ;; ) { } } } while ( 0 )

#define configPRIO_BITS                  3
#define configKERNEL_INTERRUPT_PRIORITY 0
#define configMAX_SYSCALL_INTERRUPT_PRIORITY 0
#define configNUM_THREAD_LOCAL_STORAGE_POINTERS 0
#define configMESSAGE_BUFFER_LENGTH_TYPE size_t

#define INCLUDE_vTaskDelay               1
#define INCLUDE_xTaskGetSchedulerState  1
#define INCLUDE_xTaskGetCurrentTaskHandle 1
#define INCLUDE_vTaskDelete              1
#define INCLUDE_xTaskAbortDelay          0
#define INCLUDE_uxTaskGetStackHighWaterMark 1

#define configISR_STACK_SIZE_WORDS       256
#define configTASK_RETURN_ADDRESS        0

#endif
