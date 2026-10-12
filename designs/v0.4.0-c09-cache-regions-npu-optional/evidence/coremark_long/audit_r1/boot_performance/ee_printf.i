# 0 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
# 0 "<built-in>"
# 0 "<command-line>"
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"



# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h" 1
# 38 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h"
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_portme.h" 1


# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 1 3 4
# 160 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4

# 160 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef int ptrdiff_t;
# 229 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef unsigned int size_t;
# 344 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef int wchar_t;
# 440 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
typedef struct {
  long long __max_align_ll __attribute__((__aligned__(__alignof__(long long))));
  long double __max_align_ld __attribute__((__aligned__(__alignof__(long double))));
# 451 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
} max_align_t;
# 465 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stddef.h" 3 4
  typedef __typeof__(nullptr) nullptr_t;
# 4 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_portme.h" 2
# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint.h" 1 3 4
# 14 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint.h" 3 4
# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint-gcc.h" 1 3 4
# 34 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint-gcc.h" 3 4
typedef signed char int8_t;


typedef short int int16_t;


typedef long int int32_t;


typedef long long int int64_t;


typedef unsigned char uint8_t;


typedef short unsigned int uint16_t;


typedef long unsigned int uint32_t;


typedef long long unsigned int uint64_t;




typedef signed char int_least8_t;
typedef short int int_least16_t;
typedef long int int_least32_t;
typedef long long int int_least64_t;
typedef unsigned char uint_least8_t;
typedef short unsigned int uint_least16_t;
typedef long unsigned int uint_least32_t;
typedef long long unsigned int uint_least64_t;



typedef int int_fast8_t;
typedef int int_fast16_t;
typedef int int_fast32_t;
typedef long long int int_fast64_t;
typedef unsigned int uint_fast8_t;
typedef unsigned int uint_fast16_t;
typedef unsigned int uint_fast32_t;
typedef long long unsigned int uint_fast64_t;




typedef int intptr_t;


typedef unsigned int uintptr_t;




typedef long long int intmax_t;
typedef long long unsigned int uintmax_t;
# 15 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdint.h" 2 3 4
# 5 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_portme.h" 2
# 15 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_portme.h"

# 15 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_portme.h"
typedef int16_t ee_s16;
typedef uint16_t ee_u16;
typedef int32_t ee_s32;
typedef uint32_t ee_u32;
typedef uint8_t ee_u8;
typedef double ee_f32;
typedef uintptr_t ee_ptr_int;
typedef size_t ee_size_t;


typedef uint64_t CORE_TICKS;
# 34 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_portme.h"
extern ee_u32 default_num_contexts;
typedef struct CORE_PORTABLE_S { ee_u8 portable_id; } core_portable;
void portable_init(core_portable *, int *, char *[]);
void portable_fini(core_portable *);
int ee_printf(const char *, ...);
# 39 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h" 2
# 48 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h"
void *iterate(void *pres);






typedef double secs_ret;
# 68 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h"
void start_time(void);
void stop_time(void);
CORE_TICKS get_time(void);
secs_ret time_in_secs(CORE_TICKS ticks);


ee_u16 crcu8(ee_u8 data, ee_u16 crc);
ee_u16 crc16(ee_s16 newval, ee_u16 crc);
ee_u16 crcu16(ee_u16 newval, ee_u16 crc);
ee_u16 crcu32(ee_u32 newval, ee_u16 crc);
ee_u8 check_data_types(void);
void * portable_malloc(ee_size_t size);
void portable_free(void *p);
ee_s32 parseval(char *valstring);
# 91 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h"
typedef struct list_data_s
{
    ee_s16 data16;
    ee_s16 idx;
} list_data;

typedef struct list_head_s
{
    struct list_head_s *next;
    struct list_data_s *info;
} list_head;




typedef ee_s16 MATDAT;
typedef ee_s32 MATRES;





typedef struct MAT_PARAMS_S
{
    int N;
    MATDAT *A;
    MATDAT *B;
    MATRES *C;
} mat_params;



typedef enum CORE_STATE
{
    CORE_START = 0,
    CORE_INVALID,
    CORE_S1,
    CORE_S2,
    CORE_INT,
    CORE_FLOAT,
    CORE_EXPONENT,
    CORE_SCIENTIFIC,
    NUM_CORE_STATES
} core_state_e;


typedef struct RESULTS_S
{

    ee_s16 seed1;
    ee_s16 seed2;
    ee_s16 seed3;
    void * memblock[4];
    ee_u32 size;
    ee_u32 iterations;
    ee_u32 execs;
    struct list_head_s *list;
    mat_params mat;

    ee_u16 crc;
    ee_u16 crclist;
    ee_u16 crcmatrix;
    ee_u16 crcstate;
    ee_s16 err;

    core_portable port;
} core_results;
# 166 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\coremark.h"
list_head *core_list_init(ee_u32 blksize, list_head *memblock, ee_s16 seed);
ee_u16 core_bench_list(core_results *res, ee_s16 finder_idx);


void core_init_state(ee_u32 size, ee_s16 seed, ee_u8 *p);
ee_u16 core_bench_state(ee_u32 blksize,
                        ee_u8 *memblock,
                        ee_s16 seed1,
                        ee_s16 seed2,
                        ee_s16 step,
                        ee_u16 crc);


ee_u32 core_init_matrix(ee_u32 blksize,
                        void * memblk,
                        ee_s32 seed,
                        mat_params *p);
ee_u16 core_bench_matrix(mat_params *p, ee_s16 seed, ee_u16 crc);
# 5 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 2
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\console.h" 1






void console_putc(char value);
void console_puts(const char *text);
void console_puthex32(uint32_t value);
void console_delay(void);
# 6 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 2
# 1 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdarg.h" 1 3 4
# 40 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdarg.h" 3 4

# 40 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdarg.h" 3 4
typedef __builtin_va_list __gnuc_va_list;
# 103 "E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/lib/gcc/riscv-none-elf/15.2.0/include/stdarg.h" 3 4
typedef __gnuc_va_list va_list;
# 7 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 2


# 8 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
static int printed;
static void put(char c) { console_putc(c); ++printed; }
static void number(uint64_t v, unsigned base, unsigned width, char fill) {
    char b[32]; unsigned n=0;
    do { b[n++]="0123456789abcdef"[v%base]; v/=base; } while(v);
    while(width>n) { put(fill); --width; }
    while(n) put(b[--n]);
}
int ee_printf(const char *f, ...) {
    va_list ap; 
# 17 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
               __builtin_c23_va_start(
# 17 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
               ap,f
# 17 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
               )
# 17 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                             ; printed=0;
    while(*f) {
        if(*f!='%') { put(*f++); continue; }
        ++f; unsigned width=0,precision=6; char fill=' '; int lng=0;
        if(*f=='0') { fill='0'; ++f; }
        while(*f>='0'&&*f<='9')width=width*10+(unsigned)(*f++-'0');
        if(*f=='.') { ++f;precision=0;while(*f>='0'&&*f<='9')precision=precision*10+(unsigned)(*f++-'0'); }
        if(*f=='l') { lng=1; ++f; }
        char c=*f++;
        if(c=='s') { const char *s=
# 26 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                  __builtin_va_arg(
# 26 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                  ap
# 26 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                  ,
# 26 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                  const char*
# 26 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                  )
# 26 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                        ; while(*s)put(*s++); }
        else if(c=='c')put((char)
# 27 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                __builtin_va_arg(
# 27 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                ap
# 27 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                ,
# 27 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                int
# 27 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                )
# 27 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                              );
        else if(c=='%')put('%');
        else if(c=='u'||c=='x') { uint64_t v=lng?
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                __builtin_va_arg(
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                ap
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                ,
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                unsigned long
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                )
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                                        :
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                                         __builtin_va_arg(
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                                         ap
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                                         ,
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                                         unsigned int
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                                         )
# 29 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                                                                ;number(v,c=='x'?16:10,width,fill); }
        else if(c=='d') { int64_t v=lng?
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                       __builtin_va_arg(
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                       ap
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                       ,
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                       long
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                       )
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                      :
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                       __builtin_va_arg(
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                       ap
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                       ,
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                       int
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                                                       )
# 30 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                                                     ; if(v<0){put('-');v=-v;}number((uint64_t)v,10,width,fill); }
        else if(c=='f') {
            double v=
# 32 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                    __builtin_va_arg(
# 32 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                    ap
# 32 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                    ,
# 32 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                    double
# 32 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
                    )
# 32 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
                                     ;if(v<0){put('-');v=-v;}
            if(precision>9)precision=9;
            uint32_t scale=1;for(unsigned i=0;i<precision;++i)scale*=10;
            uint64_t rounded=(uint64_t)(v*(double)scale+0.5);
            number(rounded/scale,10,0,' ');
            if(precision){put('.');number(rounded%scale,10,precision,'0');}
        } else { put('%');put(c); }
    }
    
# 40 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
   __builtin_va_end(
# 40 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
   ap
# 40 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c" 3 4
   )
# 40 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\ee_printf.c"
             ;return printed;
}
