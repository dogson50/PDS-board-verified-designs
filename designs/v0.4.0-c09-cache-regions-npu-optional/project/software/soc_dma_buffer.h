/* Explicit ownership for non-coherent DMA. Buffers must be disjoint, line
 * aligned and entirely inside the dedicated cached-DMA window. Single owner
 * (including interrupt handlers) is required; this is not a hardware snooper. */
#ifndef SOC_DMA_BUFFER_H
#define SOC_DMA_BUFFER_H
#include <stdint.h>
#include <stddef.h>
#include "soc_address_map.h"
#define SOC_CACHE_LINE_BYTES 32u
#define SOC_DMA_CACHED_BASE  SOC_DMA_CACHED_BASE_ADDR
#define SOC_DMA_CACHED_LIMIT SOC_DMA_CACHED_LIMIT_ADDR
enum soc_dma_direction { SOC_DMA_TO_DEVICE, SOC_DMA_FROM_DEVICE, SOC_DMA_BIDIRECTIONAL };
enum soc_dma_owner { SOC_DMA_CPU, SOC_DMA_DEVICE };
struct soc_dma_buffer {
    uintptr_t base;
    size_t bytes;
    enum soc_dma_owner owner;
    enum soc_dma_direction direction;
};
static inline void soc_memory_fence(void) { __asm__ volatile("fence rw,rw" ::: "memory"); }
static inline void soc_cache_clean_line(uintptr_t a) {
    __asm__ volatile("csrw 0x3a1,%0" :: "r"(a) : "memory");
}
static inline void soc_cache_invalidate_line(uintptr_t a) {
    __asm__ volatile("csrw 0x3a2,%0" :: "r"(a) : "memory");
}
static inline int soc_dma_buffer_init(struct soc_dma_buffer *b, uintptr_t base, size_t bytes) {
    if (!b || !bytes || ((base | bytes) & (SOC_CACHE_LINE_BYTES-1u)) ||
        base < SOC_DMA_CACHED_BASE || base > SOC_DMA_CACHED_LIMIT ||
        bytes > (size_t)(SOC_DMA_CACHED_LIMIT-base+1u)) return -1;
    b->base=base; b->bytes=bytes; b->owner=SOC_DMA_CPU; b->direction=SOC_DMA_TO_DEVICE;
    return 0;
}
static inline int soc_dma_buffer_release(struct soc_dma_buffer *b, enum soc_dma_direction d) {
    if (!b || b->owner!=SOC_DMA_CPU || d<SOC_DMA_TO_DEVICE || d>SOC_DMA_BIDIRECTIONAL) return -1;
    soc_memory_fence();
    for (uintptr_t a=b->base; a<b->base+b->bytes; a+=SOC_CACHE_LINE_BYTES) {
#ifndef SOC_TEST_SKIP_CLEAN
        /* The CPU CSR acknowledgement includes L1D THEN L2 and the DDR B response. */
        soc_cache_clean_line(a);
#endif
        /* Before device writes, remove all old copies and possible dirty lines. */
        if (d!=SOC_DMA_TO_DEVICE) soc_cache_invalidate_line(a);
    }
    soc_memory_fence(); b->direction=d; b->owner=SOC_DMA_DEVICE;
    return 0;
}
static inline int soc_dma_buffer_acquire(struct soc_dma_buffer *b, int device_completed) {
    if (!b || b->owner!=SOC_DMA_DEVICE || !device_completed) return -1;
    soc_memory_fence();
    if (b->direction!=SOC_DMA_TO_DEVICE)
        for (uintptr_t a=b->base; a<b->base+b->bytes; a+=SOC_CACHE_LINE_BYTES)
            soc_cache_invalidate_line(a);
    soc_memory_fence(); b->owner=SOC_DMA_CPU;
    return 0;
}
#endif
