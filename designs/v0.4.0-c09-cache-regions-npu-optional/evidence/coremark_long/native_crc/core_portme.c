#include "coremark.h"
#include <time.h>
#if PERFORMANCE_RUN
volatile ee_s32 seed1_volatile=0,seed2_volatile=0;
#else
volatile ee_s32 seed1_volatile=0x3415,seed2_volatile=0x3415;
#endif
volatile ee_s32 seed3_volatile=0x66,seed4_volatile=ITERATIONS,seed5_volatile=0;
ee_u32 default_num_contexts=1;
static clock_t b,e;
void start_time(void){b=clock();} void stop_time(void){e=clock();}
CORE_TICKS get_time(void){return e-b;} secs_ret time_in_secs(CORE_TICKS t){return (double)t/CLOCKS_PER_SEC;}
void portable_init(core_portable*p,int*a,char*v[]){(void)a;(void)v;p->portable_id=1;}
void portable_fini(core_portable*p){p->portable_id=0;}
