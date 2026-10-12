# 0 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
# 0 "<built-in>"
# 0 "<command-line>"
# 1 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
# 19 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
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
# 20 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 2
# 53 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *core_list_find(list_head *list, list_data *info);
list_head *core_list_reverse(list_head *list);
list_head *core_list_remove(list_head *item);
list_head *core_list_undo_remove(list_head *item_removed,
                                 list_head *item_modified);
list_head *core_list_insert_new(list_head * insert_point,
                                list_data * info,
                                list_head **memblock,
                                list_data **datablock,
                                list_head * memblock_end,
                                list_data * datablock_end);
typedef ee_s32 (*list_cmp)(list_data *a, list_data *b, core_results *res);
list_head *core_list_mergesort(list_head * list,
                               list_cmp cmp,
                               core_results *res);

ee_s16
calc_func(ee_s16 *pdata, core_results *res)
{
    ee_s16 data = *pdata;
    ee_s16 retval;
    ee_u8 optype
        = (data >> 7)
          & 1;
    if (optype)
        return (data & 0x007f);
    else
    {
        ee_s16 flag = data & 0x7;
        ee_s16 dtype
            = ((data >> 3)
               & 0xf);
        dtype |= dtype << 4;
        switch (flag)
        {
            case 0:
                if (dtype < 0x22)
                    dtype = 0x22;
                retval = core_bench_state(res->size,
                                          res->memblock[3],
                                          res->seed1,
                                          res->seed2,
                                          dtype,
                                          res->crc);
                if (res->crcstate == 0)
                    res->crcstate = retval;
                break;
            case 1:
                retval = core_bench_matrix(&(res->mat), dtype, res->crc);
                if (res->crcmatrix == 0)
                    res->crcmatrix = retval;
                break;
            default:
                retval = data;
                break;
        }
        res->crc = crcu16(retval, res->crc);
        retval &= 0x007f;
        *pdata = (data & 0xff00) | 0x0080 | retval;
        return retval;
    }
}





ee_s32
cmp_complex(list_data *a, list_data *b, core_results *res)
{
    ee_s16 val1 = calc_func(&(a->data16), res);
    ee_s16 val2 = calc_func(&(b->data16), res);
    return val1 - val2;
}






ee_s32
cmp_idx(list_data *a, list_data *b, core_results *res)
{
    if (res == 
# 136 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
              ((void *)0)
# 136 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                  )
    {
        a->data16 = (a->data16 & 0xff00) | (0x00ff & (a->data16 >> 8));
        b->data16 = (b->data16 & 0xff00) | (0x00ff & (b->data16 >> 8));
    }
    return a->idx - b->idx;
}

void
copy_info(list_data *to, list_data *from)
{
    to->data16 = from->data16;
    to->idx = from->idx;
}
# 158 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
ee_u16
core_bench_list(core_results *res, ee_s16 finder_idx)
{
    ee_u16 retval = 0;
    ee_u16 found = 0, missed = 0;
    list_head *list = res->list;
    ee_s16 find_num = res->seed3;
    list_head *this_find;
    list_head *finder, *remover;
    list_data info = {0};
    ee_s16 i;

    info.idx = finder_idx;


    for (i = 0; i < find_num; i++)
    {
        info.data16 = (i & 0xff);
        this_find = core_list_find(list, &info);
        list = core_list_reverse(list);
        if (this_find == 
# 178 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                        ((void *)0)
# 178 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                            )
        {
            missed++;
            retval += (list->next->info->data16 >> 8) & 1;
        }
        else
        {
            found++;
            if (this_find->info->data16 & 0x1)
                retval += (this_find->info->data16 >> 9) & 1;

            if (this_find->next != 
# 189 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                                  ((void *)0)
# 189 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                                      )
            {
                finder = this_find->next;
                this_find->next = finder->next;
                finder->next = list->next;
                list->next = finder;
            }
        }
        if (info.idx >= 0)
            info.idx++;



    }
    retval += found * 4 - missed;

    if (finder_idx > 0)
        list = core_list_mergesort(list, cmp_complex, res);
    remover = core_list_remove(list->next);


    finder = core_list_find(list, &info);
    if (!finder)
        finder = list->next;
    while (finder)
    {
        retval = crc16(list->info->data16, retval);
        finder = finder->next;
    }



    remover = core_list_undo_remove(remover, list->next);

    list = core_list_mergesort(list, cmp_idx, 
# 223 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                                             ((void *)0)
# 223 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                                                 );

    finder = list->next;
    while (finder)
    {
        retval = crc16(list->info->data16, retval);
        finder = finder->next;
    }



    return retval;
}
# 250 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_init(ee_u32 blksize, list_head *memblock, ee_s16 seed)
{

    ee_u32 per_item = 16 + sizeof(struct list_data_s);
    ee_u32 size = (blksize / per_item)
                  - 2;

    list_head *memblock_end = memblock + size;
    list_data *datablock = (list_data *)(memblock_end);
    list_data *datablock_end = datablock + size;

    ee_u32 i;
    list_head *finder, *list = memblock;
    list_data info;


    list->next = 
# 267 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                        ((void *)0)
# 267 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                            ;
    list->info = datablock;
    list->info->idx = 0x0000;
    list->info->data16 = (ee_s16)0x8080;
    memblock++;
    datablock++;
    info.idx = 0x7fff;
    info.data16 = (ee_s16)0xffff;
    core_list_insert_new(
        list, &info, &memblock, &datablock, memblock_end, datablock_end);


    for (i = 0; i < size; i++)
    {
        ee_u16 datpat = ((ee_u16)(seed ^ i) & 0xf);
        ee_u16 dat
            = (datpat << 3) | (i & 0x7);
        info.data16 = (dat << 8) | dat;

        core_list_insert_new(
            list, &info, &memblock, &datablock, memblock_end, datablock_end);
    }

    finder = list->next;
    i = 1;
    while (finder->next != 
# 292 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                          ((void *)0)
# 292 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                              )
    {
        if (i < size / 5)
            finder->info->idx = i++;
        else
        {
            ee_u16 pat = (ee_u16)(i++ ^ seed);
            finder->info->idx = 0x3fff
                                & (((i & 0x07) << 8)
                                   | pat);

        }
        finder = finder->next;
    }
    list = core_list_mergesort(list, cmp_idx, 
# 306 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                                             ((void *)0)
# 306 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                                                 );
# 318 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
    return list;
}
# 335 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_insert_new(list_head * insert_point,
                     list_data * info,
                     list_head **memblock,
                     list_data **datablock,
                     list_head * memblock_end,
                     list_data * datablock_end)
{
    list_head *newitem;

    if ((*memblock + 1) >= memblock_end)
        return 
# 346 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
              ((void *)0)
# 346 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                  ;
    if ((*datablock + 1) >= datablock_end)
        return 
# 348 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
              ((void *)0)
# 348 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                  ;

    newitem = *memblock;
    (*memblock)++;
    newitem->next = insert_point->next;
    insert_point->next = newitem;

    newitem->info = *datablock;
    (*datablock)++;
    copy_info(newitem->info, info);

    return newitem;
}
# 376 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_remove(list_head *item)
{
    list_data *tmp;
    list_head *ret = item->next;

    tmp = item->info;
    item->info = ret->info;
    ret->info = tmp;

    item->next = item->next->next;
    ret->next = 
# 387 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                ((void *)0)
# 387 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                    ;
    return ret;
}
# 407 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_undo_remove(list_head *item_removed, list_head *item_modified)
{
    list_data *tmp;

    tmp = item_removed->info;
    item_removed->info = item_modified->info;
    item_modified->info = tmp;

    item_removed->next = item_modified->next;
    item_modified->next = item_removed;
    return item_removed;
}
# 434 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_find(list_head *list, list_data *info)
{
    if (info->idx >= 0)
    {
        while (list && (list->info->idx != info->idx))
            list = list->next;
        return list;
    }
    else
    {
        while (list && ((list->info->data16 & 0xff) != info->data16))
            list = list->next;
        return list;
    }
}
# 464 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_reverse(list_head *list)
{
    list_head *next = 
# 467 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                     ((void *)0)
# 467 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                         , *tmp;
    while (list)
    {
        tmp = list->next;
        list->next = next;
        next = list;
        list = tmp;
    }
    return next;
}
# 499 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
list_head *
core_list_mergesort(list_head *list, list_cmp cmp, core_results *res)
{
    list_head *p, *q, *e, *tail;
    ee_s32 insize, nmerges, psize, qsize, i;

    insize = 1;

    while (1)
    {
        p = list;
        list = 
# 510 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
              ((void *)0)
# 510 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                  ;
        tail = 
# 511 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
              ((void *)0)
# 511 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                  ;

        nmerges = 0;

        while (p)
        {
            nmerges++;

            q = p;
            psize = 0;
            for (i = 0; i < insize; i++)
            {
                psize++;
                q = q->next;
                if (!q)
                    break;
            }


            qsize = insize;


            while (psize > 0 || (qsize > 0 && q))
            {


                if (psize == 0)
                {

                    e = q;
                    q = q->next;
                    qsize--;
                }
                else if (qsize == 0 || !q)
                {

                    e = p;
                    p = p->next;
                    psize--;
                }
                else if (cmp(p->info, q->info, res) <= 0)
                {


                    e = p;
                    p = p->next;
                    psize--;
                }
                else
                {

                    e = q;
                    q = q->next;
                    qsize--;
                }


                if (tail)
                {
                    tail->next = e;
                }
                else
                {
                    list = e;
                }
                tail = e;
            }


            p = q;
        }

        tail->next = 
# 583 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c" 3 4
                    ((void *)0)
# 583 "D:\\PDS_builds\\C09_NPU_OPTIONAL_20261013\\coremark_long_r3\\boot_performance\\core_list_join.c"
                        ;


        if (nmerges <= 1)
            return list;


        insize *= 2;
    }



}
