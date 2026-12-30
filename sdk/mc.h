#pragma once
#ifdef __cplusplus
extern "C" {
#endif
#include "io.h"
#include "ddr.h"
#define MC_VERSION "2.0"
#define MC_LED_MASK 15u
static inline void mc_led(u32 mask,int on) {
    if(on) SET=mask & MC_LED_MASK; else CLR=mask & MC_LED_MASK;
}
static inline void mc_delay_ms(u32 ms) {
    u64 start=ticks();
    while(ticks()-start<(u64)ms*(CLOCK_HZ/1000u)) {}
}
static inline void mc_reboot(void) {
    IO_WDT_SET(CLOCK_HZ/100);
    for(;;) {}
}
// One console owner. Reserve '!' for the upload tool.
static inline int mc_poll(void) {
    int c=getch_nowait();
    if(c=='!') mc_reboot();
    return c;
}
int mc_spi(u32 channel,const unsigned char *tx,unsigned char *rx,u32 length);
int mc_i2c(u32 channel,u32 addr,const unsigned char *tx,u32 nt,unsigned char *rx,u32 nr);
#ifdef MC_FREERTOS
#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "semphr.h"
u32 mc_snapshot(void);
void mc_task_report(void);
#endif
#ifdef __cplusplus
}
#endif
