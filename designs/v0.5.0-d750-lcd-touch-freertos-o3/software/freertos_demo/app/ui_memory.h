/* This allocation is for the LCD seed5 NPU=0 image only. Re-audit before
 * integration with another CPU/NPU or DMA memory map. CPU-owned, cacheable
 * private DDR; neither an SD DMA buffer nor a video/NPU buffer. The seed5
 * uncached W1 path rejects partial WSTRB writes (SB/SH). L1 handles these
 * writes and emits full cache lines in the private 0x84000000 window.
 * diskio must use its CPU/FIFO path here, never direct SD DMA. */
#ifndef XINGSHU_UI_MEMORY_H
#define XINGSHU_UI_MEMORY_H
#include <stdint.h>
#define UI_WIDTH 320u
#define UI_HEIGHT 480u
#define UI_PIXELS (UI_WIDTH * UI_HEIGHT)
#define UI_FONT_BYTES 283136u
#define UI_ICON_PIXELS (48u * 48u)
#ifndef UI_FONT_ADDR
#define UI_FONT_ADDR UINT32_C(0x84010000)
#define UI_FRAME_ADDR UINT32_C(0x84060000)
#define UI_WALL_ADDR UINT32_C(0x840b0000)
#define UI_SPLASH_ADDR UINT32_C(0x84100000)
#define UI_ICONS_ADDR UINT32_C(0x84150000)
#define UI_CANVAS_ADDR UINT32_C(0x84160000)
#define UI_STORAGE_ADDR UINT32_C(0x84170000)
_Static_assert(UI_FONT_ADDR >= UINT32_C(0x84000000) &&
               UI_STORAGE_ADDR + 4096u <= UINT32_C(0x90000000),
               "GUI must remain inside CPU private cacheable DDR");
#endif
#define UI_FONT ((const uint8_t *)(uintptr_t)UI_FONT_ADDR)
#define UI_FRAME ((uint16_t *)(uintptr_t)UI_FRAME_ADDR)
#define UI_WALL ((uint16_t *)(uintptr_t)UI_WALL_ADDR)
#define UI_SPLASH ((uint16_t *)(uintptr_t)UI_SPLASH_ADDR)
#define UI_ICONS ((uint16_t *)(uintptr_t)UI_ICONS_ADDR)
#define UI_CANVAS ((uint8_t *)(uintptr_t)UI_CANVAS_ADDR)
#define UI_CANVAS_BYTES (224u * 156u / 8u)
#endif
