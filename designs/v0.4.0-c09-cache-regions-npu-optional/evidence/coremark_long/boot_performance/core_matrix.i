# 0 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
# 0 "<built-in>"
# 0 "<command-line>"
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
# 19 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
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
# 20 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c" 2
# 38 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
ee_s16 matrix_test(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B, MATDAT val);
ee_s16 matrix_sum(ee_u32 N, MATRES *C, MATDAT clipval);
void matrix_mul_const(ee_u32 N, MATRES *C, MATDAT *A, MATDAT val);
void matrix_mul_vect(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B);
void matrix_mul_matrix(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B);
void matrix_mul_matrix_bitextract(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B);
void matrix_add_const(ee_u32 N, MATDAT *A, MATDAT val);
# 91 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
ee_u16
core_bench_matrix(mat_params *p, ee_s16 seed, ee_u16 crc)
{
    ee_u32 N = p->N;
    MATRES *C = p->C;
    MATDAT *A = p->A;
    MATDAT *B = p->B;
    MATDAT val = (MATDAT)seed;

    crc = crc16(matrix_test(N, C, A, B, val), crc);

    return crc;
}
# 129 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
ee_s16
matrix_test(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B, MATDAT val)
{
    ee_u16 crc = 0;
    MATDAT clipval = (0xf000 | (val));

    matrix_add_const(N, A, val);



    matrix_mul_const(N, C, A, val);
    crc = crc16(matrix_sum(N, C, clipval), crc);



    matrix_mul_vect(N, C, A, B);
    crc = crc16(matrix_sum(N, C, clipval), crc);



    matrix_mul_matrix(N, C, A, B);
    crc = crc16(matrix_sum(N, C, clipval), crc);



    matrix_mul_matrix_bitextract(N, C, A, B);
    crc = crc16(matrix_sum(N, C, clipval), crc);




    matrix_add_const(N, A, -val);
    return crc;
}
# 180 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
ee_u32
core_init_matrix(ee_u32 blksize, void *memblk, ee_s32 seed, mat_params *p)
{
    ee_u32 N = 0;
    MATDAT *A;
    MATDAT *B;
    ee_s32 order = 1;
    MATDAT val;
    ee_u32 i = 0, j = 0;
    if (seed == 0)
        seed = 1;
    while (j < blksize)
    {
        i++;
        j = i * i * 2 * 4;
    }
    N = i - 1;
    A = (MATDAT *)(void *)(4 + (((ee_ptr_int)(memblk) - 1) & ~(ee_ptr_int)3));
    B = A + N * N;

    for (i = 0; i < N; i++)
    {
        for (j = 0; j < N; j++)
        {
            seed = ((order * seed) % 65536);
            val = (seed + order);
            val = ((0) ? (val)&0x0ff : (val)&0x0ffff);
            B[i * N + j] = val;
            val = (val + order);
            val = ((1) ? (val)&0x0ff : (val)&0x0ffff);
            A[i * N + j] = val;
            order++;
        }
    }

    p->A = A;
    p->B = B;
    p->C = (MATRES *)(void *)(4 + (((ee_ptr_int)(B + N * N) - 1) & ~(ee_ptr_int)3));
    p->N = N;




    return N;
}
# 237 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_matrix.c"
ee_s16
matrix_sum(ee_u32 N, MATRES *C, MATDAT clipval)
{
    MATRES tmp = 0, prev = 0, cur = 0;
    ee_s16 ret = 0;
    ee_u32 i, j;
    for (i = 0; i < N; i++)
    {
        for (j = 0; j < N; j++)
        {
            cur = C[i * N + j];
            tmp += cur;
            if (tmp > clipval)
            {
                ret += 10;
                tmp = 0;
            }
            else
            {
                ret += (cur > prev) ? 1 : 0;
            }
            prev = cur;
        }
    }
    return ret;
}





void
matrix_mul_const(ee_u32 N, MATRES *C, MATDAT *A, MATDAT val)
{
    ee_u32 i, j;
    for (i = 0; i < N; i++)
    {
        for (j = 0; j < N; j++)
        {
            C[i * N + j] = (MATRES)A[i * N + j] * (MATRES)val;
        }
    }
}




void
matrix_add_const(ee_u32 N, MATDAT *A, MATDAT val)
{
    ee_u32 i, j;
    for (i = 0; i < N; i++)
    {
        for (j = 0; j < N; j++)
        {
            A[i * N + j] += val;
        }
    }
}






void
matrix_mul_vect(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B)
{
    ee_u32 i, j;
    for (i = 0; i < N; i++)
    {
        C[i] = 0;
        for (j = 0; j < N; j++)
        {
            C[i] += (MATRES)A[i * N + j] * (MATRES)B[j];
        }
    }
}






void
matrix_mul_matrix(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B)
{
    ee_u32 i, j, k;
    for (i = 0; i < N; i++)
    {
        for (j = 0; j < N; j++)
        {
            C[i * N + j] = 0;
            for (k = 0; k < N; k++)
            {
                C[i * N + j] += (MATRES)A[i * N + k] * (MATRES)B[k * N + j];
            }
        }
    }
}






void
matrix_mul_matrix_bitextract(ee_u32 N, MATRES *C, MATDAT *A, MATDAT *B)
{
    ee_u32 i, j, k;
    for (i = 0; i < N; i++)
    {
        for (j = 0; j < N; j++)
        {
            C[i * N + j] = 0;
            for (k = 0; k < N; k++)
            {
                MATRES tmp = (MATRES)A[i * N + k] * (MATRES)B[k * N + j];
                C[i * N + j] += (((tmp) >> (2)) & (~(0xffffffff << (4)))) * (((tmp) >> (5)) & (~(0xffffffff << (7))));
            }
        }
    }
}
