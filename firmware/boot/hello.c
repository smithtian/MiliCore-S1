#include "io.h"
int main(unsigned hart) {
    if(hart) for(;;) {}
    printf("MiliCore v0.9 UART Hello!\r\n");
    SET=1;
    for(;;) {
        int c=getch_nowait();
        if(c=='!' || c=='w') {
            IO_WDT_SET(CLOCK_HZ/100);
            for(;;) {}
        }
        if(c=='?') printf("Hello, MiliCore!\r\n");
    }
}
