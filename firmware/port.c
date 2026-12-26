#include "coremark.h"
#define TURN REG(0x10000028)
#define BEGIN(h) REG(0x10000060+((h)<<2))
#define END(h) REG(0x10000070+((h)<<2))
volatile ee_s32 seed1_volatile,seed2_volatile,seed3_volatile=0x66;
volatile ee_s32 seed4_volatile=1800,seed5_volatile;
ee_u32 default_num_contexts=1;
static u32 begin_cycles,begin_inst,elapsed,inst,parallel_run;
void start_time(void) {
    if(parallel_run) rendezvous();
    begin_inst=read_instret();
    begin_cycles=read_cycle();
}
void stop_time(void) {
    u32 stop=read_cycle();
    inst=read_instret()-begin_inst;
    elapsed=stop-begin_cycles;
    if(parallel_run) {
        u32 hart=hart_id();
        BEGIN(hart)=begin_cycles;
        END(hart)=stop;
        rendezvous();
        // The reference benchmark prints its own CRC verdict after stop_time.
        // Keep each UART report contiguous, outside the measured interval.
        while(TURN!=hart) {}
        printf("hart=%u\r\n",hart);
    }
}
CORE_TICKS get_time(void) {return elapsed;}
secs_ret time_in_secs(CORE_TICKS n) {return n/CLOCK_HZ;}
void portable_init(core_portable *p,int *argc,char **argv) {p->portable_id=1;}
void portable_fini(core_portable *p) {
    p->portable_id=0;
    printf("cycles=%u instret=%u\r\n",elapsed,inst);
    if(parallel_run) TURN=hart_id()+1;
}
int coremark_main(void);
void benchmark(int validation,int parallel) {
    parallel_run=parallel;
    seed1_volatile=seed2_volatile=validation ? 0x3415 : 0;
    if(!hart_id()) {
        TURN=0;
        printf("CoreMark start %s harts=%u\r\n",validation ? "validation" : "performance",parallel ? 4u : 1u);
    }
    coremark_main();
    if(parallel) {
        rendezvous();
        if(!hart_id()) {
            // Synchronously reset mcycle counters. Offsets relative to hart 0
            // remain small even across a low-word wrap.
            u32 first=BEGIN(0),last=END(0);
            for(u32 i=1;i<HARTS;i++) {
                if((int)(BEGIN(i)-first)<0) first=BEGIN(i);
                if((int)(END(i)-last)>0) last=END(i);
            }
            printf("parallel cycles=%u\r\n",last-first);
        }
    }
}
