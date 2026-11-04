#ifndef FREERTOS_STORAGE_SERVICE_H
#define FREERTOS_STORAGE_SERVICE_H

#include "FreeRTOS.h"
#include "task.h"
#include <stdint.h>

#define STORAGE_LOADING 0u
#define STORAGE_READY 1u
#define STORAGE_ERROR 2u
#define ASSET_FONT 1u
#define ASSET_WALL 2u
#define ASSET_SPLASH 4u
#define ASSET_ICON(n) (8u << (n))
#define UI_MAX_MODELS 8u
typedef struct {
    char id[13];
    char name[25];
    uint8_t declared_installed;
} ui_model_t;

extern volatile uint32_t storage_state;
extern volatile uint32_t storage_assets;
extern volatile uint32_t storage_last_error;
extern volatile uint32_t storage_model_count;
extern ui_model_t storage_models[UI_MAX_MODELS];
/* GUI requests; the storage task owns all FatFs objects and reloads. */
void storage_request_reload(void);

void storage_service_task(void *argument);

#endif
