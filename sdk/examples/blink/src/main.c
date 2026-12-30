#include "mc.h"
volatile u32 beats;
int main(void) {
    printf("MiliCore " MC_VERSION " blink\r\n");
    for(;;) {
        mc_led(1,++beats & 1);
        if(mc_poll()=='?') printf("beats=%u\r\n",beats);
        mc_delay_ms(100);
    }
}
