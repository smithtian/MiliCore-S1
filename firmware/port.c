#include "coremark.h"
volatile ee_s32 seed1_volatile,seed2_volatile,seed3_volatile=0x66;
volatile ee_s32 seed4_volatile=1200,seed5_volatile;
ee_u32 default_num_contexts=1;
static u32 begin_cycles,begin_inst,elapsed,inst;
void start_time(void) {
    begin_inst=read_instret();
    begin_cycles=read_cycle();
}
void stop_time(void) {
    elapsed=read_cycle()-begin_cycles;
    inst=read_instret()-begin_inst;
}
CORE_TICKS get_time(void) {return elapsed;}
secs_ret time_in_secs(CORE_TICKS n) {return n/50000000u;}
void portable_init(core_portable *p,int *argc,char **argv) {p->portable_id=1;}
void portable_fini(core_portable *p) {
    p->portable_id=0;
    printf("cycles=%u instret=%u\r\n",elapsed,inst);
}
int coremark_main(void);
void benchmark(int validation) {
    seed1_volatile=seed2_volatile=validation ? 0x3415 : 0;
    printf("CoreMark start %s\r\n",validation ? "validation" : "performance");
    coremark_main();
}
