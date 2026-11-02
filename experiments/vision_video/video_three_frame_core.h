#ifndef VIDEO_THREE_FRAME_CORE_H
#define VIDEO_THREE_FRAME_CORE_H
#include <stdint.h>

#define V3_PIXELS (1280u * 720u)
struct v3_result {
 uint32_t matches, first_bad, actual, expected, crc;
};
static uint32_t v3_expected(unsigned pixel, unsigned phase) {
 static const uint32_t colors[8] = {
  0, 0x00ffffff, 0x00ff0000, 0x0000ff00,
  0x000000ff, 0x00ffff00, 0x0000ffff, 0x00ff00ff
 };
 return colors[((pixel % 1280u) / 160u + phase) % 8u];
}
static struct v3_result v3_scan(volatile const uint32_t *pixels, unsigned phase) {
 struct v3_result r = {0, V3_PIXELS, 0, 0, 0xffffffffu};
 for (unsigned i = 0; i < V3_PIXELS; ++i) {
  uint32_t value = pixels[i], expected = v3_expected(i, phase);
  if (value == expected) ++r.matches;
  else if (r.first_bad == V3_PIXELS) {
   r.first_bad = i; r.actual = value; r.expected = expected;
  }
  for (unsigned b = 0; b < 4; ++b) {
   r.crc ^= (value >> (8 * b)) & 255u;
   for (unsigned bit = 0; bit < 8; ++bit)
    r.crc = (r.crc >> 1) ^ (0xedb88320u & -(r.crc & 1u));
  }
 }
 r.crc = ~r.crc;
 return r;
}
#endif
