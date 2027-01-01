#pragma once
#include "lwip/netif.h"
#include "lwip/pbuf.h"
#define ETH_REG(off) REG(0x20006000u+(off))
static QueueHandle_t controls;
static volatile unsigned vnc_enabled,net_ready;
u32_t sys_now(void) { return xTaskGetTickCount(); }

static void net_key(unsigned key) {
    if(key==0xff1b || key==0xffbe || key==0xffbf || key==0xffc0 ||
       key==0xffc1 || key==0xff50 || (key>='1' && key<='4'))
        xQueueSend(controls,&key,0);
}
static void net_click(unsigned x,unsigned y) {
    unsigned word=0x80000000u|x|(y<<10);
    xQueueSend(controls,&word,0);
}
static err_t wire_output(struct netif *,struct pbuf *);
#include "server.h"

static err_t wire_output(struct netif *n,struct pbuf *p) {
    (void)n;
    if(p->tot_len>1514 || p->tot_len<14) return ERR_BUF;
    unsigned then=read_cycle();
    while(ETH_REG(0)&(1u<<17)) if(read_cycle()-then>750000) return ERR_IF;
    unsigned packed=0,i=0;
    for(struct pbuf *q=p;q;q=q->next) {
        const unsigned char *b=q->payload;
        unsigned j=0;
        if(!((i|(uintptr_t)b)&3)) {
            typedef unsigned Word __attribute__((may_alias));
            for(;j+4<=q->len;j+=4,i+=4)
                ETH_REG(0x800+i)=*(const Word *)(b+j);
        }
        for(;j<q->len;j++,i++) {
            packed|=(unsigned)b[j]<<(8*(i&3));
            if((i&3)==3 || i+1==p->tot_len) {
                ETH_REG(0x800+(i&~3u))=packed;
                packed=0;
            }
        }
    }
    BARRIER();ETH_REG(0)=i;tx_packets++;
    return ERR_OK;
}
static void wire_input(int enabled) {
    ETH_REG(8)=511;
    unsigned bytes=ETH_REG(4);
    struct pbuf *p=enabled && bytes>=14 && bytes<=1514 ?
        pbuf_alloc(PBUF_RAW,bytes,PBUF_RAM):NULL;
    if(p) {
        unsigned char *b=p->payload;
        for(unsigned i=0;i<bytes;i+=4) {
            ETH_REG(8)=i>>2;
            unsigned w=ETH_REG(4);
            for(unsigned j=0;j<4 && i+j<bytes;j++) b[i+j]=w>>(8*j);
        }
    }
    ETH_REG(4)=1;
    rx_packets++;
    if(p && adapter.input(p,&adapter)!=ERR_OK) pbuf_free(p);
}
// Clause 22 management. Only advertise 100BASE-TX full duplex; no
// change to persistent PHY settings. ETHA PHYAD=1 on MA703FA.
static unsigned md_bit(unsigned value) {
    ETH_REG(12)=value;
    unsigned start=read_cycle();
    while(read_cycle()-start<45) {}
    // Sample before the next rising edge advances the PHY shift register.
    unsigned result=ETH_REG(12)&1;
    ETH_REG(12)=value|1;
    start=read_cycle();
    while(read_cycle()-start<45) {}
    ETH_REG(12)=value;
    return result;
}
static void md_send(unsigned value,int n) {
    while(n--) md_bit(2|(((value>>n)&1)<<2));
}
static unsigned md_read(unsigned phy,unsigned reg) {
    md_send(~0u,32); md_send(6,4); md_send(phy,5); md_send(reg,5);
    md_bit(0);md_bit(0);
    unsigned v=0;
    for(int i=0;i<16;i++) v=(v<<1)|md_bit(0);
    md_bit(0);return v;
}
static void md_write(unsigned phy,unsigned reg,unsigned word) {
    md_send(~0u,32);md_send(5,4);md_send(phy,5);md_send(reg,5);
    md_send(2,2);md_send(word,16);md_bit(0);
}
static void network(void *unused) {
    (void)unused;
    while(!vnc_enabled) vTaskDelay(50);
    if(md_read(1,2)==0x001c && (md_read(1,3)&0xfff0)==0xc910) {
        md_write(1,9,0);
        md_write(1,4,0x101);
        md_write(1,0,0x1200);
        vTaskDelay(2500);
    }
    if(!serve_init()) { vnc_enabled=0; for(;;) vTaskDelay(1000); }
    net_ready=1;
    for(;;) {
        if(!vnc_enabled && viewer) hangup();
        for(int i=0;i<8 && (ETH_REG(0)&(1u<<16));i++) wire_input(vnc_enabled);
        if(vnc_enabled) serve_step(draw_count);
        else sys_check_timeouts();
        vTaskDelay(vnc_enabled?1:50);
    }
}
// Only the console owns the desktop. The TCP task never executes a command.
static void command(char *);
static void dispatch(unsigned key) {
    char buf[16]={0};
    if(!vnc_enabled) return;
    if(key>>31) {
        unsigned x=key&1023,y=(key>>10)&511;
        memcpy(buf,"ptr 0000001",12);
        for(int i=0;i<3;i++) {
            buf[6-i]='0'+x%10;buf[9-i]='0'+y%10;x/=10;y/=10;
        }
    } else if(key>='1' && key<='4') buf[0]=key;
    else strcpy(buf,key==0xff1b?(running?"stop":"home"):
        key==0xffbe?"start":key==0xffbf?"deskfiles":
        key==0xffc0?"settings":key==0xffc1?"about":"home");
    command(buf);
}
