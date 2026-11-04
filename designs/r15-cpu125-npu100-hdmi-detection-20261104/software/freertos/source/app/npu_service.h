#ifndef R15_NPU_SERVICE_H
#define R15_NPU_SERVICE_H
#include <stdint.h>
#include "FreeRTOS.h"
#include "task.h"
#include "npu_metrics.h"
#include "detection_labels.h"
enum { NPU_LOADING, NPU_READY, NPU_RUNNING, NPU_FAULT };
typedef struct {
    uint32_t state, sequence, weights_ready, configured, continuous;
    uint32_t weight_bytes, load_ms, config_us, hardware_cycles, hardware_us;
    uint32_t detections, boxes, video_frames, video_error, last_error, irq_count;
    uint32_t labels_enabled,label_sequence;
    npu_detection_t records[DETECTION_LABELS_MAX];
    uint64_t last_cpu_cycles;
    npu_metrics_t timing;
} npu_status_t;
int npu_storage_begin(void);
void npu_storage_complete(uint32_t error,uint32_t bytes,uint64_t cycles);
int npu_request(unsigned mode);
int npu_is_active(void);
void npu_snapshot(npu_status_t *out);
void npu_export_uart(void);
void npu_uart_receive(uint8_t byte);
void npu_irq_from_isr(BaseType_t *higher_woken);
void npu_service_task(void *argument);
uint64_t npu_cpu_cycles(void);
#endif
