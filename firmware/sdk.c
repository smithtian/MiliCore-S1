#include "io.h"
#include <stdarg.h>
volatile u32 incoming, alarms, ext_seen;

__attribute__((interrupt("machine"),aligned(4)))
static void isr(void) {
    u32 cause;
    __asm__ volatile("csrr %0,mcause":"=r"(cause));
    if (cause==0x8000000bu) {
        u32 active=IO_PENDING & IO_ROUTE(hart_id());
        IO_PENDING=active;
        ext_seen|=active;
    } else if (cause==0x80000003u) {
        ACK=1u<<hart_id();
        BARRIER();
        incoming=1;
    } else if (cause==0x80000007u) {
        alarm_at(~0ull);
        alarms++;
    } else {
        SET=4;
        for (;;) {}
    }
}
void irq_init(void) {
    incoming=0;
    alarms=0;
    __asm__ volatile("csrw mtvec,%0\ncsrw mie,%1\ncsrsi mstatus,8"
                     :: "r"(isr),"r"(0x888):"memory");
}
void putch(char c) {
    while(!(STATUS&1)) {}
    UART=(unsigned char)c;
}
int getch_nowait(void) {
    u32 state=STATUS;
    if(state&12) { (void)UART; return -2; }
    return state&2 ? (int)UART : -1;
}
// Decimal conversion without a compiler runtime or M-extension.
static u32 decimal(u32 n, char *digit) {
    u32 q=0,r=0;
    for(int i=31;i>=0;--i) {
        r=(r<<1)|((n>>i)&1);
        if(r>=10) { r-=10; q|=1u<<i; }
    }
    *digit='0'+r;
    return q;
}
int printf(const char *fmt,...) {
    va_list ap;
    va_start(ap,fmt);
    int count=0;
    while(*fmt) {
        char c=*fmt++;
        if(c=='%' && *fmt) {
            c=*fmt++;
            unsigned width=0;
            if(c=='0' && *fmt=='4') { width=4; ++fmt; c=*fmt++; }
            int wide=c=='l';
            if(wide) c=*fmt++;
            if(c=='u' || c=='x' || c=='d') {
                u32 v=wide ? (u32)va_arg(ap,unsigned long) :
                    c=='d' ? (u32)va_arg(ap,int) : va_arg(ap,u32);
                if(c=='d' && (int)v<0) { putch('-'); ++count; v=-v; }
                char buf[10]; unsigned k=0;
                do {
                    if(c!='x') v=decimal(v,&buf[k++]);
                    else { buf[k++]="0123456789abcdef"[v&15]; v>>=4; }
                } while(v);
                while(k<width) buf[k++]='0';
                while(k) { putch(buf[--k]); ++count; }
                continue;
            }
            if(c=='s') {
                const char *s=va_arg(ap,const char *);
                while(*s) { putch(*s++); ++count; }
                continue;
            }
            if(c=='c') c=(char)va_arg(ap,int);
        }
        putch(c); ++count;
    }
    va_end(ap);
    return count;
}
