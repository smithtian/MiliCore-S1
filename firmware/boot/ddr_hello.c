// Single-hart MC12 example. Only the SDK and startup code are linked.
#include "io.h"
static volatile u32 initialized=0x12345678u;
static volatile u32 count;
int main(unsigned hart) {
    if(hart || count || initialized!=0x12345678u) {
        SET=4;
        for(;;) {}
    }
    printf("Bare metal DDR ready\r\n");
    SET=8;
    for(;;) {
        int c=getch_nowait();
        if(c=='?') printf("hart=%u count=%u\r\n",hart,++count);
        if(c=='!' || c=='w') {
            IO_WDT_SET(CLOCK_HZ/100);
            for(;;) {}
        }
    }
}
