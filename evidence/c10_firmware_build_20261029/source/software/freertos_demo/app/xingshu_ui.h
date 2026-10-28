#ifndef XINGSHU_UI_H
#define XINGSHU_UI_H
#include <stdint.h>
void xingshu_ui_init(void);
void xingshu_ui_step(void);
/* Task context only; bounded mailbox, never draws or accesses SD. */
void xingshu_touch_submit(uint16_t x, uint16_t y, uint8_t down);
extern volatile uint32_t xingshu_touch_drops;
#endif
