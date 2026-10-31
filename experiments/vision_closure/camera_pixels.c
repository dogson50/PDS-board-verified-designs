#include "camera_pixels.h"

#if __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
#error "The D750 framebuffer adapter requires little-endian word stores"
#endif

int vision_copy_xrgb_to_rgb(volatile uint32_t *destination, size_t destination_words,
                          const volatile uint32_t *source, size_t pixels)
{
    const uintptr_t src = (uintptr_t)source, dst = (uintptr_t)destination;
    size_t source_bytes, output_bytes;
    if (source == NULL || destination == NULL || pixels == 0u ||
        (pixels & 3u) != 0u || pixels > SIZE_MAX / 4u || ((src | dst) & 3u) != 0u)
        return -1;
    source_bytes = pixels * 4u;
    output_bytes = pixels / 4u * 12u;
    if (destination_words < output_bytes / 4u || src > UINTPTR_MAX - source_bytes ||
        dst > UINTPTR_MAX - output_bytes || (src < dst + output_bytes && dst < src + source_bytes))
        return -1;
    for (size_t pixel = 0u; pixel < pixels; pixel += 4u) {
        const uint32_t a = source[pixel], b = source[pixel + 1u];
        const uint32_t c = source[pixel + 2u], d = source[pixel + 3u];
        destination[0] = ((a >> 16) & 255u) | (a & 0xff00u) |
                         ((a & 255u) << 16) | ((b & 0xff0000u) << 8);
        destination[1] = ((b >> 8) & 255u) | ((b & 255u) << 8) |
                         (c & 0xff0000u) | ((c & 0xff00u) << 16);
        destination[2] = (c & 255u) | ((d & 0xff0000u) >> 8) |
                         ((d & 0xff00u) << 8) | ((d & 255u) << 24);
        destination += 3;
    }
    return 0;
}
