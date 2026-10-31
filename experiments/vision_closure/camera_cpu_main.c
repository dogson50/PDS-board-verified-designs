#include "camera_pixels.h"
#ifdef CAMERA_EVICT_PROBE
#include "camera_cache.h"
#endif

void camera_cpu_main(void)
{
    volatile uint32_t *marker = (volatile uint32_t *)0x100030f0u;
    const volatile uint32_t *video = (const volatile uint32_t *)0x80000000u;
    volatile uint32_t *input = (volatile uint32_t *)0x92800000u;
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
        if (vision_camera_evict_l1((const volatile uint32_t *)0x84600000u, 32768u) != 0 ||
            vision_copy_xrgb_to_rgb(input, 48u, video, 64u) != 0) {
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
