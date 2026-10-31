#include "camera_pixels.h"
#ifdef CAMERA_EVICT_PROBE
#include "camera_cache.h"
#endif
#ifdef CAMERA_RTOS_PROBE
#include "FreeRTOS.h"
#include "task.h"
#endif

#ifdef CAMERA_IRQ_PROBE
static volatile unsigned camera_timer_count;

static uint32_t camera_mstatus(void)
{
    uint32_t value;
    __asm__ volatile("csrr %0,mstatus" : "=r"(value));
    return value;
}

static void camera_timer_arm(void)
{
    volatile uint32_t *timer = (volatile uint32_t *)0x10007000u;
    uint32_t hi, lo, again;
    do {
        hi = timer[1]; lo = timer[0]; again = timer[1];
    } while (hi != again);
    uint64_t compare = (((uint64_t)hi << 32) | lo) + 4096u;
    timer[2] = UINT32_MAX;
    timer[3] = (uint32_t)(compare >> 32);
    timer[2] = (uint32_t)compare;
    __asm__ volatile("fence iorw,iorw\ncsrs mie,%0" :: "r"(128u) : "memory");
}

void __attribute__((interrupt("machine"), aligned(4))) camera_timer_trap(void)
{
    uint32_t cause;
    __asm__ volatile("csrr %0,mcause" : "=r"(cause));
    if (cause != 0x80000007u) {
        *(volatile uint32_t *)0x100030f0u = 0xbad0ca08u;
        for (;;) {}
    }
    __asm__ volatile("csrc mie,%0" :: "r"(128u) : "memory");
    ((volatile uint32_t *)0x10007000u)[2] = UINT32_MAX;
    ((volatile uint32_t *)0x10007000u)[3] = UINT32_MAX;
    ++camera_timer_count;
    *(volatile uint32_t *)0x100030f0u = 0xca100000u + camera_timer_count;
}
#endif

void camera_cpu_main(void)
{
    volatile uint32_t *marker = (volatile uint32_t *)0x100030f0u;
    const volatile uint32_t *video = (const volatile uint32_t *)0x80000000u;
    volatile uint32_t *input = (volatile uint32_t *)0x92800000u;
#ifdef CAMERA_IRQ_PROBE
    __asm__ volatile("csrw mtvec,%0\ncsrci mstatus,8" :: "r"(camera_timer_trap) : "memory");
#endif
    *marker = 0xca000001u;
    if (vision_copy_xrgb_to_rgb(input, 48u, video, 64u) != 0) {
        *marker = 0xbad0ca02u;
        return;
    }
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    /* CPU independently reads each packed output word through its uncached
     * alias. Source guards and physical byte/order checks are external too. */
    for (unsigned word = 0; word < 48u; ++word) {
        uint32_t expected = 0;
        for (unsigned byte = 0; byte < 4u; ++byte) {
            const unsigned position = word * 4u + byte;
            const unsigned pixel = position / 3u, channel = position % 3u;
            const uint32_t value = video[pixel];
            expected |= ((value >> ((2u - channel) * 8u)) & 255u) << (byte * 8u);
        }
        if (input[word] != expected) {
            *marker = 0xbad0ca03u;
            return;
        }
    }
    __asm__ volatile("fence iorw,iorw" ::: "memory");
#ifdef CAMERA_CACHE_PROBE
    /* The host changes the physical video bytes only after this ordered
     * marker, emulating a completed new DMA frame with the old lines warm. */
    *marker = 0xca000002u;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    if (vision_copy_xrgb_to_rgb(input, 48u, video, 64u) != 0) {
        *marker = 0xbad0ca04u;
        return;
    }
    for (unsigned word = 0; word < 48u; ++word) {
        uint32_t expected = 0;
        for (unsigned byte = 0; byte < 4u; ++byte) {
            const unsigned position = word * 4u + byte;
            const uint32_t value = video[position / 3u];
            expected |= ((value >> ((2u - position % 3u) * 8u)) & 255u) << (byte * 8u);
        }
        if (input[word] != expected) {
            *marker = 0xbad0ca05u;
            return;
        }
    }
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    *marker = 0x600dca01u;
#ifdef CAMERA_EVICT_PROBE
    for (unsigned generation = 0; generation < 2u; ++generation) {
        /* Host consumes each previous result before updating video here. */
        *marker = 0xca000003u + generation;
#ifdef CAMERA_IRQ_PROBE
        camera_timer_arm();
        if (vision_camera_evict_l1_irq_guarded(
                (const volatile uint32_t *)0x84600000u, 32768u) != 0 ||
            (camera_mstatus() & 8u) != (generation ? 8u : 0u)) {
            *marker = 0xbad0ca09u;
            return;
        }
        if (!generation) {
            uint32_t pending;
            __asm__ volatile("csrr %0,mip" : "=r"(pending));
            if (camera_timer_count != 0u || !(pending & 128u)) {
                *marker = 0xbad0ca0au;
                return;
            }
            *marker = 0xca110001u;
            __asm__ volatile("csrsi mstatus,8" ::: "memory");
        }
        for (unsigned limit = 0; camera_timer_count != generation + 1u; ++limit) {
            if (limit == 10000u) {
                *marker = 0xbad0ca0bu;
                return;
            }
        }
        if (vision_camera_evict_l1_irq_guarded(NULL, 32768u) != -1 ||
            !(camera_mstatus() & 8u)) {
            *marker = 0xbad0ca0cu;
            return;
        }
        if (vision_copy_xrgb_to_rgb(input, 48u, video, 64u) != 0) {
#elif defined(CAMERA_RTOS_PROBE)
        taskENTER_CRITICAL();
        TickType_t before = xTaskGetTickCount();
        int evicted = vision_camera_evict_l1_irq_guarded(
            (const volatile uint32_t *)0x84600000u, 32768u);
        uint32_t mstatus;
        __asm__ volatile("csrr %0,mstatus" : "=r"(mstatus));
        if ((mstatus & 8u) || xTaskGetTickCount() != before) {
            *marker = 0xbad0ca0du;
            return;
        }
        taskEXIT_CRITICAL();
        if (evicted || vision_copy_xrgb_to_rgb(input, 48u, video, 64u) != 0) {
#else
        if (vision_camera_evict_l1((const volatile uint32_t *)0x84600000u, 32768u) != 0 ||
            vision_copy_xrgb_to_rgb(input, 48u, video, 64u) != 0) {
#endif
            *marker = 0xbad0ca06u;
            return;
        }
        for (unsigned word = 0; word < 48u; ++word) {
            uint32_t expected = 0;
            for (unsigned byte = 0; byte < 4u; ++byte) {
                const unsigned position = word * 4u + byte;
                const uint32_t value = video[position / 3u];
                expected |= ((value >> ((2u - position % 3u) * 8u)) & 255u) << (byte * 8u);
            }
            if (input[word] != expected) {
                *marker = 0xbad0ca07u;
                return;
            }
        }
        __asm__ volatile("fence iorw,iorw" ::: "memory");
        *marker = 0x600dca02u + generation;
    }
#endif
#else
    *marker = 0x600dca00u;
#endif
}
