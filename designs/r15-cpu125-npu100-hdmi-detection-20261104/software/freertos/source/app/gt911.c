#include <stdint.h>

#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "gt911.h"
#include "lcd_service.h"
#include "soc.h"
#include "xingshu_ui.h"
#include "benchmark_service.h"
#include "npu_service.h"

#define LCD_BASE        0x10006000u
#define LCD_RD          (*(volatile uint32_t *)(LCD_BASE + 0x008u))
#define LCD_CS          (*(volatile uint32_t *)(LCD_BASE + 0x010u))
#define LCD_RES         (*(volatile uint32_t *)(LCD_BASE + 0x014u))
#define LCD_CRES        (*(volatile uint32_t *)(LCD_BASE + 0x01cu))
#define LCD_CINT        (*(volatile uint32_t *)(LCD_BASE + 0x020u))
#define LCD_CSCL        (*(volatile uint32_t *)(LCD_BASE + 0x024u))
#define LCD_CSDA        (*(volatile uint32_t *)(LCD_BASE + 0x028u))
#define LCD_SAMPLE      (*(volatile uint32_t *)(LCD_BASE + 0x02cu))

/* Current touch-IRQ bitstreams include the CINT output-enable register. */
#ifndef GT911_HAS_CINT_OE
#define GT911_HAS_CINT_OE 1
#endif
#if GT911_HAS_CINT_OE
#define LCD_CINT_OE      (*(volatile uint32_t *)(LCD_BASE + 0x030u))
#endif

#define GT911_WADDR     0x28u
#define GT911_RADDR     0x29u

static TaskHandle_t touch_waiter;
volatile uint32_t gt911_irq_count;
volatile uint32_t gt911_irq_timeouts;
volatile uint32_t gt911_irq_faults;
volatile uint32_t gt911_ready;
volatile uint32_t gt911_io_errors;

/* The assembly port saves the complete task context before this hook.
 * Acknowledge/notify only: I2C and UART logging belong in task context.
 * FreeRTOS keeps MIE clear here; OS-level nested ISRs are not enabled. */
void freertos_risc_v_application_interrupt_handler(uint32_t cause)
{
    BaseType_t higher_woken = pdFALSE;
    uint32_t pending = SOC_IRQ_PENDING;
    if (cause == UINT32_C(0x8000000b)) {
        /* PENDING is raw, including lower-priority requests masked by an
         * active NPU claim. Leave touch queued until that claim is drained. */
        if ((pending & SOC_IRQ_TOUCH) != 0u && (pending & SOC_IRQ_NPU) == 0u) {
            // Mask level sources while the task drains GT911 status.
            SOC_TOUCH_IRQ_CTRL &= ~1u;
            __asm__ volatile ("fence iorw, iorw" ::: "memory");
            SOC_IRQ_CLEAR = SOC_IRQ_TOUCH;
            __asm__ volatile ("fence iorw, iorw" ::: "memory");
            SOC_IRQ_EOI = 1u;
            ++gt911_irq_count;
            if (touch_waiter != NULL) vTaskNotifyGiveFromISR(touch_waiter, &higher_woken);
        }
        if ((pending & SOC_IRQ_UART_RX) != 0u) {
            // Loader traffic is filtered before this single-byte RX buffer.
            uint8_t byte=(uint8_t)*(volatile uint32_t *)UINT32_C(0x10000008);
            benchmark_uart_receive(byte);
            npu_uart_receive(byte);
            __asm__ volatile ("fence iorw, iorw" ::: "memory");
            SOC_IRQ_CLEAR = SOC_IRQ_UART_RX;
            __asm__ volatile ("fence iorw, iorw" ::: "memory");
            SOC_IRQ_EOI = 1u;
        }
        if ((pending & SOC_IRQ_NPU) != 0u) npu_irq_from_isr(&higher_woken);
        if ((pending & ~(SOC_IRQ_TOUCH | SOC_IRQ_UART_RX | SOC_IRQ_NPU)) != 0u) {
            ++gt911_irq_faults;
            __asm__ volatile ("csrc mie, %0" :: "r"(UINT32_C(0x800)) : "memory");
        }
        // VexiiRiscv MEIP is a level; claim/EOI and source drain remove it.
        __asm__ volatile ("fence iorw, iorw" ::: "memory");
        if (higher_woken != pdFALSE) vTaskSwitchContext();
    } else {
        ++gt911_irq_faults;
        __asm__ volatile ("csrw mie, zero" ::: "memory");
    }
}

static void delay_cycles(uint32_t cycles)
{
    uint32_t begin,now;
    __asm__ volatile("csrr %0,mcycle":"=r"(begin));
    do { __asm__ volatile("csrr %0,mcycle":"=r"(now)); } while((uint32_t)(now-begin)<cycles);
}
static void delay_short(void) { delay_cycles(configCPU_CLOCK_HZ/500000u); }
static void delay_ms(uint32_t milliseconds)
{
    while(milliseconds--) delay_cycles(configCPU_CLOCK_HZ/1000u);
}

static uint32_t sample_bus(void)
{
    LCD_RD = 1u;
    return LCD_SAMPLE;
}

static int read_sda(void) { return (sample_bus() & 1u) != 0u; }
static void sda_low(void) { LCD_CSDA = 0u; }
static void sda_release(void) { LCD_CSDA = 1u; }
static void scl_low(void) { LCD_CSCL = 0u; }
static void scl_release(void) { LCD_CSCL = 1u; }

static void i2c_start(void)
{
    sda_release();
    scl_release();
    delay_short();
    sda_low();
    delay_short();
    scl_low();
    delay_short();
}

static void i2c_stop(void)
{
    sda_low();
    delay_short();
    scl_release();
    delay_short();
    sda_release();
    delay_short();
}

static int i2c_write_byte(uint8_t value)
{
    uint32_t bit;
    for (bit = 0u; bit < 8u; ++bit) {
        if ((value & 0x80u) != 0u) sda_release(); else sda_low();
        delay_short();
        scl_release();
        delay_short();
        scl_low();
        delay_short();
        value <<= 1;
    }
    sda_release();
    delay_short();
    scl_release();
    delay_short();
    bit = (uint32_t)read_sda();
    scl_low();
    delay_short();
    return bit == 0u;
}

static uint8_t i2c_read_byte(int send_ack)
{
    uint32_t bit;
    uint8_t value = 0u;
    sda_release();
    for (bit = 0u; bit < 8u; ++bit) {
        value <<= 1;
        scl_release();
        delay_short();
        if (read_sda()) value |= 1u;
        scl_low();
        delay_short();
    }
    if (send_ack) sda_low(); else sda_release();
    delay_short();
    scl_release();
    delay_short();
    scl_low();
    sda_release();
    delay_short();
    return value;
}

static int gt911_read(uint16_t address, uint8_t *data, uint32_t count)
{
    uint32_t index;
    int ok = 1;
    i2c_start();
    ok &= i2c_write_byte(GT911_WADDR);
    ok &= i2c_write_byte((uint8_t)(address >> 8));
    ok &= i2c_write_byte((uint8_t)address);
    i2c_start();
    ok &= i2c_write_byte(GT911_RADDR);
    for (index = 0u; index < count; ++index) {
        data[index] = i2c_read_byte(index + 1u < count);
    }
    i2c_stop();
    return ok;
}

static int gt911_write8(uint16_t address, uint8_t value)
{
    int ok;
    i2c_start();
    ok = i2c_write_byte(GT911_WADDR);
    ok &= i2c_write_byte((uint8_t)(address >> 8));
    ok &= i2c_write_byte((uint8_t)address);
    ok &= i2c_write_byte(value);
    i2c_stop();
    return ok;
}

static void gt911_reset(void)
{
    LCD_CS = 1u;
    LCD_RD = 1u;
    LCD_CSCL = 1u;
    LCD_CSDA = 1u;
    LCD_CINT = 1u;
#if GT911_HAS_CINT_OE
    LCD_CINT_OE = 1u;
#endif
    LCD_RES = 1u;
    LCD_CRES = 0u;
    delay_ms(2u);
    LCD_CINT = 0u;
    LCD_RES = 0u;
    delay_ms(20u);
    LCD_CINT = 1u;
    delay_ms(2u);
    LCD_RES = 1u;
    delay_ms(20u);
#if GT911_HAS_CINT_OE
    LCD_CINT_OE = 0u;
#endif
    LCD_CSDA = 1u;
    LCD_CSCL = 1u;
}

void gt911_prepare(void)
{
    taskENTER_CRITICAL();
    SOC_TOUCH_IRQ_CTRL = 0u;
    gt911_reset();
    taskEXIT_CRITICAL();
}

static void print_hex_bytes(const uint8_t *data, uint32_t count)
{
    uint32_t index;
    for (index = 0u; index < count; ++index) {
        console_puthex32(data[index]);
        if (index + 1u != count) console_putc(' ');
    }
}

void gt911_task(void *argument)
{
    uint8_t id[4];
    uint8_t resolution[4];
    uint8_t module_switch;
    (void)argument;

    console_lock();
    console_puts("GT911_TASK_START\r\n");
    console_unlock();
    while (lcd_service_is_ready() == pdFALSE) {
        vTaskDelay(pdMS_TO_TICKS(10u));
    }
    taskENTER_CRITICAL();
    touch_waiter = xTaskGetCurrentTaskHandle();
    taskEXIT_CRITICAL();
    taskENTER_CRITICAL();
    if (!gt911_read(0x8140u, id, sizeof(id)) ||
        !gt911_read(0x8146u, resolution, sizeof(resolution)) ||
        !gt911_read(0x804du, &module_switch, 1u)) {
        taskEXIT_CRITICAL();
        console_lock();
        console_puts("GT911_INIT_FAIL\r\n");
        console_unlock();
        vTaskDelete(NULL);
    }
    taskEXIT_CRITICAL();

    console_lock();
    console_puts("GT911_ID=");
    print_hex_bytes(id, sizeof(id));
    console_puts(" RES=");
    print_hex_bytes(resolution, sizeof(resolution));
    console_puts(" IRQ2_MODE=");
    console_puthex32(module_switch & 3u);
    console_puts("\r\n");
    console_unlock();
    gt911_ready = 1u;

    for (;;) {
        uint8_t status;
        uint8_t point[8];
        uint32_t x=0u, y=0u, count=0u;
        int event=0, status_ok;
        taskENTER_CRITICAL();
        status_ok=gt911_read(0x814eu, &status, 1u);
        if (!status_ok) ++gt911_io_errors;
        if (status_ok && (status & 0x80u) != 0u) {
            count = status & 0x0fu;
            if (count == 0u) event=1;
            else if (count<=5u && gt911_read(0x8150u, point, sizeof(point))) {
                x = (uint32_t)point[0] | ((uint32_t)point[1] << 8);
                y = (uint32_t)point[2] | ((uint32_t)point[3] << 8);
                event=1;
            } else {
                ++gt911_io_errors;
            }
            if (!gt911_write8(0x814eu, 0u)) ++gt911_io_errors;
        }
        // Trigger mode follows the actual chip configuration read above.
        // First drain status, then re-arm; timeout also recovers missed edges.
        SOC_TOUCH_IRQ_CTRL = ((uint32_t)(module_switch & 3u) << 1) | 1u;
        taskEXIT_CRITICAL();
        if (event) {
            xingshu_touch_submit((uint16_t)x,(uint16_t)y,count!=0u);
            if (count) {
                console_lock(); console_puts("GT911_TOUCH X="); console_puthex32(x);
                console_puts(" Y="); console_puthex32(y); console_puts(" N=");
                console_puthex32(count); console_puts("\r\n"); console_unlock();
            }
        }
        if (ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(250u)) == 0u) ++gt911_irq_timeouts;
    }
}
