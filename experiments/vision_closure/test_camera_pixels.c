#include "camera_pixels.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void check(int condition, const char *message)
{
    if (!condition) { fprintf(stderr, "CAMERA_PIXELS_FAIL %s\n", message); exit(1); }
}

int main(void)
{
    enum { WIDTH = 1280, HEIGHT = 720, PIXELS = WIDTH * HEIGHT };
    uint32_t *source = malloc((PIXELS + 2u) * sizeof(uint32_t));
    uint32_t *output = malloc((PIXELS / 4u * 3u + 2u) * sizeof(uint32_t));
    const uint32_t sentinel = 0xa55a1234u;
    check(source != NULL && output != NULL, "allocation");
    for (size_t n = 0; n < PIXELS; ++n) {
        const uint32_t raw565 = n & 65535u;
        const uint32_t r = (raw565 >> 11) & 31u, g = (raw565 >> 5) & 63u, b = raw565 & 31u;
        source[n] = 0xa5000000u | (((r << 3) | (r >> 2)) << 16) |
                    (((g << 2) | (g >> 4)) << 8) | (b << 3) | (b >> 2);
    }
    output[0] = sentinel; output[PIXELS / 4u * 3u + 1u] = sentinel;
    check(vision_copy_xrgb_to_rgb(output + 1, PIXELS / 4u * 3u, source, PIXELS) == 0, "full image copy");
    const uint8_t *bytes = (const uint8_t *)(output + 1);
    for (size_t n = 0; n < PIXELS; ++n) {
        const uint32_t raw565 = n & 65535u;
        const uint32_t channels[3] = {(raw565 >> 11) & 31u, (raw565 >> 5) & 63u, raw565 & 31u};
        for (unsigned channel = 0; channel < 3; ++channel) {
            const unsigned shift = channel == 1u ? 2u : 3u;
            const uint8_t expected = (uint8_t)((channels[channel] << shift) | (channels[channel] >> (8u - 2u * shift)));
            check(bytes[n * 3u + channel] == expected, "independent channel/byte reference");
        }
    }
    check(output[0] == sentinel && output[PIXELS / 4u * 3u + 1u] == sentinel, "output guards");
    uint32_t small[8]; for (unsigned n = 0; n < 8; ++n) small[n] = sentinel;
    check(vision_copy_xrgb_to_rgb(small, 2, source, 4) == -1, "short destination");
    check(vision_copy_xrgb_to_rgb(small, 8, source, 3) == -1, "partial group");
    check(vision_copy_xrgb_to_rgb(small, 8, small + 1, 4) == -1, "overlap");
    check(vision_copy_xrgb_to_rgb(small, 8, NULL, 4) == -1, "null");
    check(vision_copy_xrgb_to_rgb(small, 8, source, SIZE_MAX) == -1, "size overflow");
    check(vision_copy_xrgb_to_rgb((uint32_t *)(UINTPTR_MAX - 3u), 8, source, 4) == -1, "pointer overflow");
    check(vision_copy_xrgb_to_rgb((uint32_t *)((uint8_t *)small + 1), 7, source, 4) == -1, "unaligned");
    for (unsigned n = 0; n < 8; ++n) check(small[n] == sentinel, "rejected call wrote destination");
    free(source); free(output);
    puts("CAMERA_PIXELS_PASS pixels=921600 checked_bytes=2764800 RGB565_patterns=65536 negative_cases=7 guards=unchanged");
    return 0;
}
