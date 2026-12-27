#pragma once
#include "milicore.h"
#define IO(off) REG(0x20004000u+(off))
#define IO_DIR IO(4)
#define IO_INPUT IO(8)
#define IO_ALT IO(12)
#define IO_EDGE IO(24)
#define IO_PENDING IO(0x700)
#define IO_ROUTE(h) IO(0x710+4u*(h))
#define IO_WDT_CAUSE IO(0x608)
#define IO_WDT_FEED() (IO(0x604)=0x5a5acafeu)
#define IO_WDT_SET(t) (IO(0x600)=(t))
#define IO_UART_STATUS(n) IO(0x104+16u*(n))
#define IO_UART_DATA(n) IO(0x100+16u*(n))
enum { I2C_START=256,I2C_STOP=512,I2C_READ=1024,I2C_NACK=2048 };
extern volatile u32 ext_seen;
// Configure the entire pad bank from a single owning hart.
static inline void io_config(u32 direction,u32 alternate) {
    IO_DIR=0;
    IO_ALT=alternate & 0x003fffffu;
    IO_DIR=direction;
}
static inline u32 gpio_read(void) { return IO_INPUT; }
static inline void irq_route(u32 hart,u32 sources) {
    if(hart<HARTS) IO_ROUTE(hart)=sources & 0x7ffu;
}
// Non-blocking. Use one writer and one reader per UART.
static inline int uart_try_put(u32 ch,unsigned char value) {
    if(ch>1 || !(IO_UART_STATUS(ch)&1)) return 0;
    IO_UART_DATA(ch)=value;
    return 1;
}
static inline int uart_try_get(u32 ch) {
    if(ch>1) return -1;
    u32 st=IO_UART_STATUS(ch);
    if(st&12) { (void)IO_UART_DATA(ch); return -2; }
    return st&2 ? (int)IO_UART_DATA(ch) : -1;
}
static inline void gpio_set(u32 bits) { IO(0x10)=bits; }
static inline void gpio_clear(u32 bits) { IO(0x14)=bits; }
static inline void pwm_config(u32 ch,unsigned short period,unsigned short high) {
    if(ch<8) IO(0x400+4*ch)=((u32)period<<16)|high;
}
static inline void timer_start(u32 ch,u32 ticks,int repeat) {
    if(ch>=4) return;
    IO(0x504+16*ch)=0;
    IO(0x500+16*ch)=ticks;
    IO(0x504+16*ch)=repeat ? 3 : 1;
}
static inline void timer_stop(u32 ch) { if(ch<4) IO(0x504+16*ch)=0; }
int spi_byte(u32 ch,unsigned char value,int hold);
int i2c_byte(u32 ch,u32 command);
int io_check(u32 hart);
