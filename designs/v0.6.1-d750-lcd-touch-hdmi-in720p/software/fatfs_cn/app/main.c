#include <stdint.h>

#include "console.h"
#include "ff.h"
#include "soc.h"

/* The LCD peripheral is the CPU-owned ST7796 8-bit interface in the
 * verified display bitstream.  Every write is a complete GPIO transaction;
 * the CPU remains the only owner of these pins. */
#define LCD_BASE_ADDR UINT32_C(0x10006000)
#define LCD_DATA      (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x000u))
#define LCD_WR        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x004u))
#define LCD_RD        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x008u))
#define LCD_DC        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x00cu))
#define LCD_CS        (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x010u))
#define LCD_RES       (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x014u))
#define LCD_BLK       (*(volatile uint32_t *)(LCD_BASE_ADDR + 0x018u))

#define FONT_DDR_ADDR UINT32_C(0x90010000)
#define FONT_HEADER_BYTES UINT32_C(64)
#define FONT_IMAGE_BYTES UINT32_C(283136)

static volatile uint8_t *const font_image =
    (volatile uint8_t *)(uintptr_t)FONT_DDR_ADDR;

static void delay_cycles(uint32_t count)
{
    volatile uint32_t i;
    for (i = 0u; i < count; ++i) {
        __asm__ volatile ("nop");
    }
}

static void lcd_write(uint8_t value, int data)
{
    LCD_CS = 0u;
    LCD_DC = data ? 1u : 0u;
    LCD_DATA = value;
    LCD_WR = 0u;
    LCD_WR = 1u;
    LCD_CS = 1u;
}

static void lcd_cmd(uint8_t value)
{
    lcd_write(value, 0);
}

static void lcd_data(uint8_t value)
{
    lcd_write(value, 1);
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
    LCD_BLK = 1u;
    LCD_CS = 1u;
    LCD_RD = 1u;
    LCD_RES = 0u;
    delay_cycles(20000000u);
    LCD_RES = 1u;
    delay_cycles(20000000u);

    lcd_cmd(0x11u);
    delay_cycles(24000000u);
    lcd_cmd(0xf0u); lcd_data(0xc3u);
    lcd_cmd(0xf0u); lcd_data(0x96u);
    lcd_cmd(0x36u); lcd_data(0x28u);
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

static void lcd_fill(uint8_t hi, uint8_t lo)
{
    uint32_t pixel;
    lcd_window(0u, 0u, 319u, 223u);
    /* Keep the same 320x480 stream length as the known-good assembly image.
     * The controller wraps the stream according to its configured scan mode. */
    for (pixel = 0u; pixel < 153600u; ++pixel) {
        lcd_data(hi);
        lcd_data(lo);
    }
}

static uint32_t gbk_offset(uint8_t lead, uint8_t trail)
{
    uint32_t row = (uint32_t)lead - 0xa1u;
    uint32_t col = (uint32_t)trail - 0xa1u;
    return FONT_HEADER_BYTES + ((row * 94u + col) * 32u);
}

static void draw_gbk(uint16_t x, uint16_t y, uint8_t lead, uint8_t trail,
                     uint16_t fg, uint16_t bg)
{
    uint32_t offset;
    uint32_t row;

    if (lead < 0xa1u || lead > 0xfeu || trail < 0xa1u || trail > 0xfeu) {
        return;
    }
    offset = gbk_offset(lead, trail);
    lcd_window(x, y, (uint16_t)(x + 15u), (uint16_t)(y + 15u));
    for (row = 0u; row < 16u; ++row) {
        uint8_t low = font_image[offset + row * 2u];
        uint8_t high = font_image[offset + row * 2u + 1u];
        uint32_t col;
        for (col = 0u; col < 16u; ++col) {
            uint8_t bits = (col < 8u) ? low : high;
            uint16_t color = (bits & (uint8_t)(1u << (col & 7u))) ? fg : bg;
            lcd_data((uint8_t)(color >> 8));
            lcd_data((uint8_t)color);
        }
    }
}

static int font_header_valid(void)
{
    static const char magic[] = "ZJYGBK16";
    uint32_t i;
    for (i = 0u; i < 8u; ++i) {
        if (font_image[i] != (uint8_t)magic[i]) {
            return 0;
        }
    }
    return font_image[8] == 1u && font_image[9] == 16u &&
           font_image[10] == 16u && font_image[11] == 1u &&
           font_image[20] == 0x40u && font_image[21] == 0u;
}

static void show_font_error(uint32_t code)
{
    console_puts("FATFS_FONT_ERROR=0x");
    console_puthex32(code);
    console_puts("\r\n");
    /* Blue means the LCD itself is alive but the FATFS/font stage failed. */
    lcd_fill(0x00u, 0x1fu);
    for (;;) {
    }
}

int main(void)
{
    FATFS fs;
    FIL file;
    FRESULT result;
    UINT bytes_read = 0u;

    console_puts("FATFS_FONT_START\r\n");
    lcd_init();
    lcd_fill(0xf8u, 0x00u);
    console_puts("LCD_READY\r\n");

    result = f_mount(&fs, "", 1u);
    if (result != FR_OK) {
        show_font_error(0x100u | (uint32_t)result);
    }
    console_puts("FAT_MOUNT_OK\r\n");

    result = f_open(&file, "CHFONT.BIN", FA_READ);
    if (result != FR_OK) {
        show_font_error(0x200u | (uint32_t)result);
    }
    if ((uint32_t)f_size(&file) < FONT_IMAGE_BYTES) {
        (void)f_close(&file);
        show_font_error(0x300u);
    }

    console_puts("FILE_OPEN_OK\r\n");
    console_puts("FONT_READ_BEGIN\r\n");
    result = f_read(&file, (void *)(uintptr_t)FONT_DDR_ADDR,
                    FONT_IMAGE_BYTES, &bytes_read);
    (void)f_close(&file);
    if (result != FR_OK || bytes_read != FONT_IMAGE_BYTES ||
        !font_header_valid()) {
        show_font_error(0x400u | (uint32_t)result);
    }
    console_puts("CHFONT_BIN_OK\r\n");

    /* “中文字体测试” in GB2312.  The background stays red so the panel
     * gives a visible indication while the glyphs are being drawn. */
    draw_gbk(16u, 96u, 0xd6u, 0xd0u, 0xffffu, 0xf800u);
    draw_gbk(32u, 96u, 0xceu, 0xc4u, 0xffffu, 0xf800u);
    draw_gbk(48u, 96u, 0xd7u, 0xd6u, 0xffffu, 0xf800u);
    draw_gbk(64u, 96u, 0xccu, 0xe5u, 0xffffu, 0xf800u);
    draw_gbk(80u, 96u, 0xb2u, 0xe2u, 0xffffu, 0xf800u);
    draw_gbk(96u, 96u, 0xcau, 0xd4u, 0xffffu, 0xf800u);
    console_puts("CHINESE_GLYPH_OK\r\n");
    LCD_CS = 1u;
    LCD_BLK = 1u;
    for (;;) {
    }
}
