#include "io.h"
static int exchange(u32 base,u32 cmd) {
    if(IO(base+4)&1) return -1;
    IO(base)=cmd;
    u32 start=read_cycle(),st;
    do {
        st=IO(base+4);
        if(read_cycle()-start>CLOCK_HZ/4) return -3;
    } while(st&1);
    if(st&4) return -3;
    if(st&2) return -2;
    return (int)IO(base);
}
int spi_byte(u32 ch,unsigned char value,int hold) {
    if(ch>=2) return -1;
    return exchange(0x200+16*ch,value|(hold?256u:0u));
}
int i2c_byte(u32 ch,u32 command) {
    if(ch>=2) return -1;
    return exchange(0x300+16*ch,command);
}
int io_check(u32 hart) {
    // One-shot timer k must reach only hart k.
    IO_ROUTE(hart)=1u<<hart;
    timer_start(hart,1024,0);
    u32 start=read_cycle();
    while(!ext_seen) if(read_cycle()-start>CLOCK_HZ/100) return 1;
    IO_ROUTE(hart)=0;
    if(ext_seen!=(1u<<hart)) return 2;
    if(hart) return 0;
    // All expansion drivers stay off throughout the self-test.
    IO(0x1c)=1;
    gpio_set(0xdeadbeef);
    gpio_clear(0x00ff0000);
    if(IO_INPUT!=0xde00beef) return 3;
    gpio_clear(~0u);
    for(u32 k=0;k<8;k++) pwm_config(k,128,128);
    if(IO(0x420)!=255) return 4;
    for(u32 k=0;k<8;k++) pwm_config(k,0,0);
    if(IO(0x420)) return 5;
    for(u32 k=0;k<2;k++) {
        if(spi_byte(k,0xa5^k,0)!=(int)(0xa5^k)) return 6;
        // Released SDA during ACK models an absent target, not an external device.
        if(i2c_byte(k,I2C_START|I2C_STOP|0xa0)!=-2) return 7;
    }
    for(u32 k=0;k<8;k++) IO_UART_DATA(1)=0xa0+k;
    start=read_cycle();
    while(((IO_UART_STATUS(1)>>8)&31)<8)
        if(read_cycle()-start>CLOCK_HZ/100) return 8;
    for(u32 k=0;k<8;k++) if(IO_UART_DATA(1)!=0xa0+k) return 9;
    IO(0x1c)=0;
    IO_PENDING=0x7f0;
    return 0;
}
