#include "mc.h"
int mc_spi(u32 channel,const unsigned char *tx,unsigned char *rx,u32 length) {
    if(channel>1 || !length) return -1;
    for(u32 i=0;i<length;i++) {
        int v=spi_byte(channel,tx ? tx[i] : 255,i+1<length);
        if(v<0) return v;
        if(rx) rx[i]=(unsigned char)v;
    }
    return 0;
}
// Combined 7-bit transaction, repeated START for register reads.
int mc_i2c(u32 channel,u32 addr,const unsigned char *tx,u32 nt,unsigned char *rx,u32 nr) {
    if(channel>1 || addr>127 || (nt && !tx) || (nr && !rx) || (!nt && !nr)) return -1;
    int v;
    if(nt) {
        v=i2c_byte(channel,I2C_START|(addr<<1));
        if(v<0) return v;
        for(u32 i=0;i<nt;i++) {
            v=i2c_byte(channel,tx[i]|((i+1==nt && !nr)?I2C_STOP:0));
            if(v<0) return v;
        }
    }
    if(nr) {
        v=i2c_byte(channel,I2C_START|(addr<<1)|1);
        if(v<0) return v;
        for(u32 i=0;i<nr;i++) {
            v=i2c_byte(channel,I2C_READ|(i+1==nr ? I2C_NACK|I2C_STOP : 0));
            if(v<0) return v;
            rx[i]=(unsigned char)v;
        }
    }
    return 0;
}
