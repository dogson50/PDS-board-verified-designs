#ifndef SOC_V06_NPU_SERVICE_H
#define SOC_V06_NPU_SERVICE_H
#include <stdint.h>
enum c10_run_mode { GOLDEN_TEST = 0, INFERENCE_RUN = 1 };
#define C10_MAX_DETECTIONS 64u
struct c10_detection {
    int32_t x1, y1, x2, y2;
    uint32_t class_id, score_q16, anchor;
};
struct c10_result {
    uint32_t count, candidates, checksum, nms_signature, hardware_cycles;
    struct c10_detection detections[C10_MAX_DETECTIONS];
};
extern volatile uint32_t soc_npu_irq_count;
extern volatile uint32_t soc_npu_golden_count;
extern volatile uint32_t soc_npu_fault;
extern volatile uint32_t soc_npu_payload_state;
extern struct c10_result soc_npu_result;
/* Called only by the storage task, which owns all FatFs access. */
void soc_npu_load_payload(void);
/* The current endpoint is one-shot until reset; a second call is rejected. */
int soc_npu_execute(enum c10_run_mode mode, struct c10_result *result);
void soc_npu_init(void);
void soc_npu_interrupt(void);
void soc_npu_task(void *argument);
#endif
