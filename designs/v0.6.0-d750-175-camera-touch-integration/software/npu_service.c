#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "soc.h"
#include "npu_service.h"
#include "graph74.h"
#include "c10_payload.h"

#define NPU_REG(offset) (*(volatile uint32_t *)(UINT32_C(0x10003000) + (offset)))
#define C10_ID UINT32_C(0x50313700)

/* Status register 0x004, matching p125_graph74_cpu_endpoint.sv. */
#define C10_STATUS_STARTED       (1u << 0)
#define C10_STATUS_OP0           (1u << 1)
#define C10_STATUS_OP1           (1u << 2)
#define C10_STATUS_ERROR         (1u << 3)
#define C10_STATUS_FINISH        (1u << 4)
#define C10_STATUS_GENERAL       (1u << 5)
#define C10_STATUS_SUBMIT_READY  (1u << 6)

#define C10_POST_DONE  (1u << 1)
#define C10_POST_ERROR (1u << 2)
#define C10_TIMEOUT_CYCLES UINT32_C(50000000)

volatile uint32_t soc_npu_irq_count;
volatile uint32_t soc_npu_golden_count;
volatile uint32_t soc_npu_fault;
volatile uint32_t soc_npu_payload_api_entry;
static volatile uint32_t last_status;

static inline uint32_t npu_read(uint32_t offset)
{
    uint32_t value = NPU_REG(offset);
    __asm__ volatile("fence iorw, iorw" ::: "memory");
    return value;
}

static inline void npu_write(uint32_t offset, uint32_t value)
{
    __asm__ volatile("fence iorw, iorw" ::: "memory");
    NPU_REG(offset) = value;
    __asm__ volatile("fence iorw, iorw" ::: "memory");
}

static unsigned graph_products(unsigned index)
{
    const unsigned *descriptor = p125_graph74[index];
    if (descriptor[P125_KIND] != 1u) return 0u;
    return descriptor[P125_H] * descriptor[P125_W] * descriptor[P125_CIN] *
           descriptor[P125_COUT] * descriptor[P125_K] * descriptor[P125_K];
}

static int wait_status(uint32_t mask, uint32_t *status_out)
{
    const uint32_t begin = npu_read(0x00c);
    for (;;) {
        const uint32_t status = npu_read(0x004);
        last_status = status;
        if (status & C10_STATUS_ERROR) {
            if (status_out) *status_out = status;
            return -2;
        }
        if ((status & mask) == mask) {
            if (status_out) *status_out = status;
            return 0;
        }
        if ((uint32_t)(npu_read(0x00c) - begin) > C10_TIMEOUT_CYCLES) {
            if (status_out) *status_out = status;
            return -1;
        }
    }
}

static int wait_post_done(uint32_t *post_status)
{
    const uint32_t begin = npu_read(0x00c);
    for (;;) {
        const uint32_t status = npu_read(0x600);
        if (post_status) *post_status = status;
        if (status & C10_POST_ERROR) return -2;
        if (status & C10_POST_DONE) return 0;
        if ((uint32_t)(npu_read(0x00c) - begin) > C10_TIMEOUT_CYCLES) return -1;
    }
}

void soc_npu_interrupt(void)
{
    last_status = npu_read(0x004);
    ++soc_npu_irq_count;
    SOC_IRQ_CLEAR = SOC_IRQ_NPU;
    __asm__ volatile("fence iorw, iorw" ::: "memory");
    SOC_IRQ_EOI = 1u;
}

void soc_npu_init(void)
{
    /* Keep the bounded FatFs loader reachable in the linked image while its
     * file names and CRC manifest remain an explicit board configuration. */
    soc_npu_payload_api_entry = (uint32_t)(uintptr_t)&c10_payload_load_file;
    /* This check proves only that the firmware's translated C10 payload
     * windows are internally consistent. It does not claim that SD files
     * have been loaded, nor that a board inference has run. */
    if (c10_payload_self_check() != C10_PAYLOAD_OK) {
        soc_npu_fault = 0x2001u;
        console_puts("SOC_C10_PAYLOAD_MAP_FAIL\r\n");
    } else if (npu_read(0x000) != C10_ID) {
        soc_npu_fault = 1u;
        console_puts("SOC_NPU_C10_ID_FAIL\r\n");
    } else {
        console_puts("SOC_C10_PAYLOAD_API_READY\r\n");
        console_puts("SOC_C10_PAYLOAD_MAP_READY input=0x90400000 rgb=0x92400000 model=0x92800000\r\n");
        console_puts("SOC_NPU_C10_CONFIG_READY graph74=74\r\n");
    }
}

void soc_npu_task(void *argument)
{
    (void)argument;
    uint32_t status = 0u;
    uint32_t post_status = 0u;
    uint32_t error = 0u;
    const uint32_t begin = npu_read(0x00c);
    vTaskDelay(pdMS_TO_TICKS(1000u));

    if (soc_npu_fault) {
        console_puts("SOC_NPU_C10_FAIL code=00000001\r\n");
        vTaskDelete(NULL);
        return;
    }

    npu_write(0x008, 1u);
    if (wait_status(C10_STATUS_OP0, &status) != 0) {
        error = 0x100u | (status & 0xffu);
        goto failed;
    }
    if (npu_read(0x018) != graph_products(0) ||
        npu_read(0x01c) != graph_products(1) ||
        npu_read(0x020) != 1024u) {
        error = 0x104u;
        goto failed;
    }

    npu_write(0x008, 2u);
    if (wait_status(C10_STATUS_OP1, &status) != 0) {
        error = 0x110u | (status & 0xffu);
        goto failed;
    }

    /* The three post heads consume the producer fences from graph ops 58/61,
     * 64/67 and 70/73. These values are the C10 software/RTL contract. */
    npu_write(0x0f0, UINT32_C(0x91000000));
    npu_write(0x610, 0x01f53b00u);
    npu_write(0x614, 0x020b1e00u);
    npu_write(0x618, 0x00500050u);
    npu_write(0x61c, 0x00000008u);
    npu_write(0x620, 0x02161100u);
    npu_write(0x624, 0x021b8c00u);
    npu_write(0x628, 0x00280028u);
    npu_write(0x62c, 0x00000010u);
    npu_write(0x630, 0x021e4b00u);
    npu_write(0x634, 0x021fac00u);
    npu_write(0x638, 0x00140014u);
    npu_write(0x63c, 0x00000020u);
    npu_write(0x640, 26214u);

    for (unsigned index = 2u; index < 74u; ++index) {
        if (wait_status(C10_STATUS_SUBMIT_READY, &status) != 0) {
            error = 0x200u | index;
            goto failed;
        }
        npu_write(0x02c, index);
        npu_write(0x008, 4u);
        if (wait_status(C10_STATUS_GENERAL, &status) != 0 ||
            npu_read(0x030) != index ||
            npu_read(0x034) != graph_products(index) ||
            npu_read(0x038) != 0u) {
            error = 0x300u | index;
            goto failed;
        }
        npu_write(0x0f0, UINT32_C(0x91000000) | index);
        npu_write(0x008, 8u);
        if (index == 61u) npu_write(0x600, 1u);
    }

    if (wait_post_done(&post_status) != 0) {
        error = 0x400u | (post_status & 0xffu);
        goto failed;
    }
    if (npu_read(0x604) != 8400u || npu_read(0x674) != 28u ||
        npu_read(0x678) != 28u || npu_read(0x67c) != 579111u ||
        npu_read(0x680) != 4u || npu_read(0x69c) != 41u ||
        npu_read(0x6a0) != 1797171503u) {
        error = 0x500u;
        goto failed;
    }

    /* Verify all four detection heads. The six words per head are x/y/w/h,
     * class and score in the endpoint's fixed post-result window. */
    static const uint32_t detections[4][6] = {
        {200u, 271u, 267u, 444u, 57723u, 7294u},
        {260u, 273u, 300u, 424u, 42687u, 7217u},
        {194u, 216u, 455u, 384u, 366520u, 8210u},
        {410u, 281u, 455u, 429u, 34813u, 7347u},
    };
    for (unsigned head = 0u; head < 4u; ++head) {
        npu_write(0x650, head);
        for (unsigned word = 0u; word < 6u; ++word) {
            if (npu_read(0x684u + word * 4u) != detections[head][word]) {
                error = 0x600u | (head << 4) | word;
                goto failed;
            }
        }
    }

    npu_write(0x0e0, npu_read(0x00c) - begin);
    npu_write(0x0e4, 74u);
    npu_write(0x0e8, npu_read(0x024));
    npu_write(0x0f4, npu_read(0x028));
    npu_write(0x0ec, npu_read(0x014) - npu_read(0x010));
    if (npu_read(0x024) != 76488704u || npu_read(0x028) != 1u) {
        error = 0x700u;
        goto failed;
    }

    ++soc_npu_golden_count;
    npu_write(0x0f0, UINT32_C(0x600dcafe));
    console_lock();
    console_puts("SOC_NPU_C10_GRAPH74_GOLDEN_PASS ops=74 cycles=");
    console_puthex32(npu_read(0x00c));
    console_puts(" hardware_cycles=");
    console_puthex32(npu_read(0x014) - npu_read(0x010));
    console_puts(" detections=4\r\n");
    console_unlock();
    vTaskDelete(NULL);
    return;

failed:
    soc_npu_fault = error ? error : 0xfffu;
    npu_write(0x0f0, UINT32_C(0xbad00000) | soc_npu_fault);
    console_lock();
    console_puts("SOC_NPU_C10_GRAPH74_FAIL code=");
    console_puthex32(soc_npu_fault);
    console_puts(" status=");
    console_puthex32(last_status);
    console_puts(" post=");
    console_puthex32(post_status);
    console_puts("\r\n");
    console_unlock();
    vTaskDelete(NULL);
}
