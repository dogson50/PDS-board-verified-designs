#ifndef SOC_CONSOLE_H
#define SOC_CONSOLE_H

#include <stdint.h>

/* Small polled console used during board bring-up. */
void console_putc(char value);
void console_puts(const char *text);
void console_puthex32(uint32_t value);
void console_delay(void);
void console_lock(void);
void console_unlock(void);

#endif
