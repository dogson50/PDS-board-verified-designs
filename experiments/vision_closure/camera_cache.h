#ifndef VISION_CAMERA_CACHE_H
#define VISION_CAMERA_CACHE_H
#include <stddef.h>
#include <stdint.h>

/* Isolated fallback for this exact RC's 64-set, 4-way, 64-byte L1D and
 * video-bypass L2. Not a generic RISC-V cache-maintenance API.
 * Caller owns an immutable video frame, excludes concurrent cached accesses
 * during the sweep,
 * and reserves a disjoint, cacheable 32KiB eviction buffer. Eight distinct
 * tags per set force out every prior line under the RC's tree-PLRU policy.
 * CPU must never write the DMA video buffers: a dirty old video line could
 * overwrite a newer DMA frame on eviction. This is not a DMA invalidate API.
 * This must be repeated after each DMA update, before reading any video.
 */
static inline int vision_camera_evict_l1(const volatile uint32_t *buffer, size_t bytes)
{
    if (buffer == NULL || bytes < 32768u || ((uintptr_t)buffer & 63u) != 0u)
        return -1;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    for (size_t offset = 0; offset < 32768u / sizeof(uint32_t); offset += 16u)
        (void)buffer[offset];
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    return 0;
}

/* Single-hart M-mode adapter. Restore only the caller's interrupt-enable bit;
 * an already-disabled caller must stay disabled, including on invalid input.
 * The reserved buffer and immutable frame lease remain caller obligations.
 */
static inline int vision_camera_evict_l1_irq_guarded(
    const volatile uint32_t *buffer, size_t bytes)
{
    uint32_t previous;
    __asm__ volatile("csrrci %0,mstatus,8" : "=r"(previous) :: "memory");
    int status = vision_camera_evict_l1(buffer, bytes);
    previous &= 8u;
    __asm__ volatile("csrs mstatus,%0" :: "r"(previous) : "memory");
    return status;
}
#endif
