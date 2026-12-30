#include "mc.h"
int main(void) {
    // Internal loopback only. All FEP outputs stay disabled.
    io_config(0,0);
    IO(0x1c)=1;
    unsigned char tx[]={0x55,0xaa},rx[2];
    int ok=!mc_spi(0,tx,rx,2) && rx[0]==tx[0] && rx[1]==tx[1];
    ok=ok && mc_i2c(0,0x50,tx,1,rx,1)==-2;
    IO(0x1c)=0;
    printf("loopback %s\r\n",ok ? "PASS":"FAIL");
    mc_led(ok ? 8:4,1);
    for(;;) mc_poll();
}
