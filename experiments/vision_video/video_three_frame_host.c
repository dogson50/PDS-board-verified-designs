#include <stdio.h>
#include <stdlib.h>
#include "video_three_frame_core.h"

int main(int argc, char **argv) {
 if (argc != 3) return 2;
 FILE *f = fopen(argv[1], "rb");
 uint32_t *pixels = malloc(V3_PIXELS * sizeof(*pixels));
 if (!f || !pixels || fread(pixels, sizeof(*pixels), V3_PIXELS, f) != V3_PIXELS) return 3;
 if (fgetc(f) != EOF) return 4;
 fclose(f);
 unsigned phase = (unsigned)strtoul(argv[2], NULL, 10);
 if (phase > 2) return 5;
 struct v3_result r = v3_scan(pixels, phase);
 printf("%u %u %08x %08x %08x\n", r.matches, r.first_bad, r.actual, r.expected, r.crc);
 free(pixels);
 return 0;
}
