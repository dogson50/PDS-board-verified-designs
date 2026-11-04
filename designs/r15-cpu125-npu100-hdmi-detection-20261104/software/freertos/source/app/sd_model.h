#ifndef R15_SD_MODEL_H
#define R15_SD_MODEL_H
#include <stdint.h>
/* The caller owns the mounted FatFs volume. All payload writes use SD DMA. */
int sd_model_load(uint32_t *loaded_bytes);
void sd_model_progress(uint32_t completed, uint32_t total);
#endif
