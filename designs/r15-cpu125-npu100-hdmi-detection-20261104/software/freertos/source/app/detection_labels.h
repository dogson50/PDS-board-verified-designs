#ifndef DETECTION_LABELS_H
#define DETECTION_LABELS_H
#include <stdint.h>
#define DETECTION_LABELS_MAX 8u
typedef struct {
    uint16_t x0,y0,x1,y1,class_id,score;
} npu_detection_t;
const char *npu_class_name(unsigned class_id);
unsigned npu_confidence_percent(uint16_t score);
void npu_labels_task(void *argument);
void npu_labels_metrics(uint32_t *refreshes,uint32_t *maximum_us);
#endif
