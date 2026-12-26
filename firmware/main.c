typedef unsigned u32;
#define REG(a) (*(volatile u32 *)(a))
#define SET REG(0x20000000)
#define CLR REG(0x20000004)
#define POST REG(0x20002000)
#define ACK REG(0x20002004)
#define MSG REG(0x10000000)
#define REPLY REG(0x10000004)
#define BARRIER() __asm__ volatile ("fence iorw,iorw" ::: "memory")
#ifndef PERIOD
#define PERIOD 32768u
#endif
static inline void wait_for(u32 mask) {
    while (!(POST & mask)) {}
    ACK = mask;
    BARRIER();
}
static inline void send(u32 mask) {
    BARRIER();
    POST = mask;
}
// Each hart controls one LED. LED2 latches an error, LED3 marks a million replies.
int main(unsigned hart) {
    u32 mask = 1u << hart;
    for (u32 n = 1;; ++n) {
        if (hart == 0) {
            MSG = n;
            send(2);
            wait_for(1);
            if (REPLY != (n ^ 0x5a5aa5a5u)) {
                SET = 4;
                for (;;) {}
            }
            if (n == 1000000) SET = 8;
        } else {
            wait_for(2);
            REPLY = MSG ^ 0x5a5aa5a5u;
            send(1);
        }
        if (n & (PERIOD << hart)) SET = mask;
        else CLR = mask;
    }
}
