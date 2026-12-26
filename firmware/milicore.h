#pragma once
typedef unsigned u32;
typedef unsigned long long u64;
#define REG(a) (*(volatile u32 *)(a))
#define SET REG(0x20000000)
#define CLR REG(0x20000004)
#define UART REG(0x20001000)
#define STATUS REG(0x20001004)
#define POST REG(0x20002000)
#define ACK REG(0x20002004)
#define MTIME REG(0x20003000)
#define MTIMEH REG(0x20003004)
#define BARRIER() __asm__ volatile ("fence iorw,iorw" ::: "memory")
static inline u32 read_cycle(void) {
    u32 x;
    __asm__ volatile("csrr %0,mcycle":"=r"(x)::"memory");
    return x;
}
static inline u32 read_instret(void) {
    u32 x;
    __asm__ volatile("csrr %0,minstret":"=r"(x)::"memory");
    return x;
}
void benchmark(int validation);
static inline u32 hart_id(void) {
    u32 id;
    __asm__ volatile ("csrr %0,mhartid":"=r"(id));
    return id;
}
static inline u64 ticks(void) {
    u32 hi,lo;
    do { hi=MTIMEH; lo=MTIME; } while(hi!=MTIMEH);
    return ((u64)hi<<32)|lo;
}
static inline void alarm_at(u64 t) {
    volatile u32 *cmp=(volatile u32 *)(0x20003008u+(hart_id()<<3));
    cmp[0]=~0u;
    cmp[1]=t>>32;
    cmp[0]=(u32)t;
}
static inline void send(u32 mask) { BARRIER(); POST=mask; }
void irq_init(void);
extern volatile u32 incoming, alarms;
void putch(char c);
int getch_nowait(void);
int printf(const char *fmt,...);
