/* Runs in SRAM with interrupts disabled. Only CPU-private application DDR
 * can be written; per-packet CRC and whole-image readback CRC gate execution. */
#include <stdint.h>
#include "ddr_image.h"
#define UART_TX (*(volatile uint32_t *)UINT32_C(0x10000000))
#define UART_STATUS (*(volatile uint32_t *)UINT32_C(0x10000004))
#define UART_RX (*(volatile uint32_t *)UINT32_C(0x10000008))
static uint8_t payload[1024];
#ifdef XINGSHU_DDR_LOADER_HOST_TEST
#include <stdio.h>
#include <stdlib.h>
extern volatile uint8_t *host_ddr(uint32_t address);
extern void host_application_start(void);
#define DDR_POINTER(address) host_ddr(address)
static void put(uint8_t byte) { putchar(byte); }
static uint8_t get(void) { int byte=getchar(); if (byte==EOF) exit(7); return (uint8_t)byte; }
static void order_data(void) {}
static void order_code(void) {}
static void clear_transport_irq(void) {}
#else
#define DDR_POINTER(address) ((volatile uint8_t *)(uintptr_t)(address))
static void put(uint8_t byte) { while (!(UART_STATUS&1u)) {} UART_TX=byte; }
static uint8_t get(void) { while (!(UART_STATUS&2u)) {} return (uint8_t)UART_RX; }
static void order_data(void) { __asm__ volatile("fence rw,rw" ::: "memory"); }
static void order_code(void) { __asm__ volatile("fence rw,rw\nfence.i" ::: "memory"); }
static void clear_transport_irq(void)
{
    /* The software transfer uses normal UART RX, which can leave IRQ0 sticky.
     * Drain/claim it before FreeRTOS enables external interrupts. */
    *(volatile uint32_t *)UINT32_C(0x10005000)=1u;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    *(volatile uint32_t *)UINT32_C(0x10005004)=1u;
    __asm__ volatile("fence iorw,iorw" ::: "memory");
}
#endif
static void puts_uart(const char *s) { while (*s) put((uint8_t)*s++); }
static uint32_t crc_byte(uint32_t crc,uint8_t byte)
{
    unsigned bit; crc^=byte;
    for (bit=0;bit<8u;++bit) crc=(crc>>1)^(UINT32_C(0xedb88320)&(0u-(crc&1u)));
    return crc;
}
static uint32_t word(const uint8_t *p)
{ return p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24); }
static void magic(void)
{
    static const uint8_t bytes[4]={'X','S','D','1'};
    unsigned matched=0;
    while (matched<4u) {
        uint8_t b=get();
        matched=b==bytes[matched]?matched+1u:b==bytes[0]?1u:0u;
    }
}
__attribute__((noreturn)) void ddr_loader_trap(void)
{
    puts_uart("APP_DDR_LOAD_FAIL trap\r\n");
    for (;;) {}
}
void ddr_loader_main(void)
{
    uint8_t header[9],checksum[4];
    puts_uart("DDR_LOADER_READY\r\n");
    for (;;) {
        uint32_t crc=UINT32_MAX,address,length,index; unsigned command;
        magic();
        for (index=0;index<9u;++index) { header[index]=get(); crc=crc_byte(crc,header[index]); }
        command=header[0]; address=word(header+1); length=word(header+5);
        if (length>sizeof(payload)) { put(0x1fu); continue; }
        for (index=0;index<length;++index) { payload[index]=get(); crc=crc_byte(crc,payload[index]); }
        for (index=0;index<4u;++index) checksum[index]=get();
        if (~crc!=word(checksum)) { put(0x1fu); continue; }
        if (command==1u && length && address>=APP_IMAGE_ADDRESS &&
            address-APP_IMAGE_ADDRESS<=APP_IMAGE_BYTES &&
            length<=APP_IMAGE_BYTES-(address-APP_IMAGE_ADDRESS)) {
            volatile uint8_t *dest=DDR_POINTER(address);
            for (index=0;index<length;++index) dest[index]=payload[index];
            order_data();
            put(0x79u);
        } else if (command==4u && !length) {
            put(0x79u);
        } else if (command==2u && !length) {
            const volatile uint8_t *image=DDR_POINTER(APP_IMAGE_ADDRESS);
            crc=UINT32_MAX;
            for (index=0;index<APP_IMAGE_BYTES;++index) crc=crc_byte(crc,image[index]);
            if (~crc!=APP_IMAGE_CRC32) { put(0x1fu); continue; }
            put(0x79u);
            puts_uart("APP_DDR_LOAD_OK CRC_OK entry=84300000\r\n");
            clear_transport_irq();
            order_code();
#ifdef XINGSHU_DDR_LOADER_HOST_TEST
            host_application_start();
#else
            ((void (*)(void))(uintptr_t)APP_IMAGE_ADDRESS)();
#endif
            ddr_loader_trap();
        } else put(0x1fu);
    }
}
