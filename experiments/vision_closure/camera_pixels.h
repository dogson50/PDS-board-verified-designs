#ifndef VISION_CAMERA_PIXELS_H
#define VISION_CAMERA_PIXELS_H
#include <stddef.h>
#include <stdint.h>

/* Isolated integration helper, not a frame-ownership implementation.
 * Caller must hold an immutable completed-video-frame lease and exclusive
 * ownership of the idle NPU input. Both buffers must be proven uncached.
 * Source is the parser's 00RRGGBB words, destination is packed R,G,B bytes
 * written as aligned little-endian words. No CPU cache maintenance implied.
 * Return -1 before any write for invalid size, alignment, range or overlap.
 */
int vision_copy_xrgb_to_rgb(volatile uint32_t *destination, size_t destination_words,
                          const volatile uint32_t *source, size_t pixels);
#endif
