#include <stdint.h>

#include "FreeRTOS.h"
#include "task.h"
#include "console.h"
#include "lcd_service.h"
#include "gt911.h"
#include "xingshu_ui.h"

#define LCD_BASE_ADDR UINT32_C(0x10006000)
#define LCD_DATA      (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x000u))
#define LCD_WR        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x004u))
#define LCD_RD        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x008u))
#define LCD_DC        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x00cu))
#define LCD_CS        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x010u))
#define LCD_RES       (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x014u))
#define LCD_BLK       (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x018u))

static volatile BaseType_t ready;

static void delay_cycles(uint32_t count)
{
    uint32_t begin,now;
    __asm__ volatile("csrr %0,mcycle":"=r"(begin));
    do { __asm__ volatile("csrr %0,mcycle":"=r"(now)); } while((uint32_t)(now-begin)<count);
}

static void lcd_write(uint8_t value, BaseType_t data)
{
    LCD_CS = 0u;
    LCD_DC = data ? 1u : 0u;
    LCD_DATA = value;
    /* >=100ns software gaps; budget pad skew separately in STA. */
    delay_cycles((configCPU_CLOCK_HZ+9999999u)/10000000u);
    LCD_WR = 0u;
    delay_cycles((configCPU_CLOCK_HZ+9999999u)/10000000u);
    LCD_WR = 1u;
    delay_cycles((configCPU_CLOCK_HZ+9999999u)/10000000u);
    LCD_CS = 1u;
}

static void lcd_cmd(uint8_t value)
{
    lcd_write(value, pdFALSE);
}

static void lcd_data(uint8_t value)
{
    lcd_write(value, pdTRUE);
}

static void lcd_window(uint16_t x0, uint16_t y0, uint16_t x1, uint16_t y1)
{
    lcd_cmd(0x2au);
    lcd_data((uint8_t)(x0 >> 8));
    lcd_data((uint8_t)x0);
    lcd_data((uint8_t)(x1 >> 8));
    lcd_data((uint8_t)x1);
    lcd_cmd(0x2bu);
    lcd_data((uint8_t)(y0 >> 8));
    lcd_data((uint8_t)y0);
    lcd_data((uint8_t)(y1 >> 8));
    lcd_data((uint8_t)y1);
    lcd_cmd(0x2cu);
}

static void lcd_init(void)
{
    LCD_BLK = 0u;
    LCD_CS = 1u;
    LCD_RD = 1u;
    /* GT911 selects its I2C address during the shared panel reset. Never
     * reset the LCD again after this handshake or after drawing the GUI. */
    gt911_prepare();
    console_lock(); console_puts("PANEL_RESET_DONE\r\n"); console_unlock();

    lcd_cmd(0x11u);
    delay_cycles(configCPU_CLOCK_HZ/8u);
    lcd_cmd(0xf0u); lcd_data(0xc3u);
    lcd_cmd(0xf0u); lcd_data(0x96u);
    /* ZJY350P20CTG21 portrait: MX=1, MV=0, BGR=1. Board observation
     * confirmed MX=0 (0x08) mirrors the entire page left/right. Keep the
     * CPU frame row-major and correct the physical panel in MADCTL. */
    lcd_cmd(0x36u); lcd_data(0x48u);
    lcd_cmd(0x3au); lcd_data(0x05u);
    lcd_cmd(0xe8u);
    lcd_data(0x40u); lcd_data(0x82u); lcd_data(0x07u); lcd_data(0x18u);
    lcd_data(0x27u); lcd_data(0x0au); lcd_data(0xb6u); lcd_data(0x33u);
    lcd_cmd(0xc5u); lcd_data(0x27u);
    lcd_cmd(0xc2u); lcd_data(0xa7u);
    lcd_cmd(0xe0u);
    lcd_data(0xf0u); lcd_data(0x01u); lcd_data(0x06u); lcd_data(0x0fu);
    lcd_data(0x12u); lcd_data(0x1du); lcd_data(0x36u); lcd_data(0x54u);
    lcd_data(0x44u); lcd_data(0x0cu); lcd_data(0x18u); lcd_data(0x16u);
    lcd_data(0x13u); lcd_data(0x15u);
    lcd_cmd(0xe1u);
    lcd_data(0xf0u); lcd_data(0x01u); lcd_data(0x05u); lcd_data(0x0au);
    lcd_data(0x0bu); lcd_data(0x07u); lcd_data(0x32u); lcd_data(0x44u);
    lcd_data(0x44u); lcd_data(0x0cu); lcd_data(0x18u); lcd_data(0x17u);
    lcd_data(0x13u); lcd_data(0x16u);
    lcd_cmd(0xf0u); lcd_data(0x3cu);
    lcd_cmd(0xf0u); lcd_data(0x69u);
    lcd_cmd(0x29u);
}

void lcd_service_flush(const uint16_t *pixels, uint16_t x0, uint16_t y0,
                       uint16_t x1, uint16_t y1)
{
    uint32_t x, y;
    if (x0>x1 || y0>y1 || x1>=320u || y1>=480u) return;
    lcd_window(x0,y0,x1,y1);
    for (y=y0; y<=y1; ++y) {
        for (x=x0; x<=x1; ++x) {
            uint16_t color=pixels[y*320u+x];
            lcd_data((uint8_t)(color >> 8));
            lcd_data((uint8_t)color);
        }
        /* Let the touch and SD tasks run even during full-screen updates. */
        if ((y & 15u)==15u) vTaskDelay(pdMS_TO_TICKS(1u));
    }
}

BaseType_t lcd_service_is_ready(void)
{
    return ready;
}

void lcd_service_task(void *argument)
{
    (void)argument;
    console_lock();
    console_puts("LCD_TASK_START\r\n");
    console_unlock();
    lcd_init();
    LCD_BLK = 1u;
    console_lock(); console_puts("LCD_INIT_DONE GUI_INIT_BEGIN\r\n"); console_unlock();
    xingshu_ui_init();
    LCD_BLK = 1u;
    ready = pdTRUE;
    console_lock();
    console_puts("LCD_SERVICE_READY\r\n");
    console_unlock();
    for (;;) {
        xingshu_ui_step();
        vTaskDelay(pdMS_TO_TICKS(20u));
    }
}
