#include "FreeRTOS.h"
#include "task.h"
#include "io.h"
#include "ddr.h"

uint8_t ucHeap[configTOTAL_HEAP_SIZE] DDR_SHARED;
static volatile u32 locks[2], depth[2][4], go;
volatile u32 ipis[4];
static u64 deadline;
extern void trapEntry(void);
extern void restoreTask(void) __attribute__((noreturn));

// Recursive per hart. The kernel takes the task lock before the ISR lock.
void smpLock(unsigned i) {
    u32 h=hart_id();
    if(!depth[i][h]) spin_lock(&locks[i]);
    ++depth[i][h];
    BARRIER();
}
void smpUnlock(unsigned i) {
    u32 h=hart_id();
    configASSERT(depth[i][h]);
    BARRIER();
    if(!--depth[i][h]) spin_unlock(&locks[i]);
}
void smpFail(const char *file,unsigned line) {
    portDISABLE_INTERRUPTS();
    SET=4;
    printf("FAIL hart=%u %s line=%u\r\n",hart_id(),file,line);
    // Allow the serial loader to recover a failed RAM trial.
    for(;;) if(getch_nowait()=='!') { IO_WDT_SET(CLOCK_HZ/100); for(;;) {} }
}
void vApplicationStackOverflowHook(TaskHandle_t t,char *name) { smpFail(name,0); }
static void returned(void) { smpFail("task returned",0); }
StackType_t *pxPortInitialiseStack(StackType_t *top,TaskFunction_t fn,void *arg) {
    StackType_t *frame=top-32;
    frame[0]=(u32)fn;
    frame[1]=(u32)returned;
    frame[2]=0x1880; // MPP=M, MPIE=1, MIE=0 until mret
    frame[10]=(u32)arg;
    return frame;
}
#ifdef DDR_EXEC
static volatile u32 executed[4];
static void checkCode(void) {
    u32 pc;
#ifdef DDR_PROBE
    extern u32 sweep(u32);
    pc=sweep(hart_id());
    configASSERT(pc>=DDR_BASE+65536);
#else
    __asm__ volatile("auipc %0,0":"=r"(pc));
#endif
    configASSERT(pc>=DDR_BASE && pc<DDR_BASE+0xfff00);
    executed[hart_id()]=pc;
    BARRIER();
}
#endif
static void prepare(u32 mask) {
    __asm__ volatile("csrw mtvec,%0\ncsrw mie,%1" :: "r"(trapEntry),"r"(mask):"memory");
}
void secondary(u32 h) {
    u32 bit=1u<<h;
    while(!(POST&bit)) {}
    BARRIER();
    prepare(8);
#ifdef DDR_EXEC
    checkCode();
#endif
    ACK=bit;
    while(!go) {}
    BARRIER();
    restoreTask();
}
BaseType_t xPortStartScheduler(void) {
    prepare(0x88);
    send(14);
#ifdef DDR_EXEC
    checkCode();
#endif
    while(POST&14) {}
#ifdef DDR_EXEC
    BARRIER();
    printf("DDR EXEC pc=%x,%x,%x,%x\r\n",executed[0],executed[1],executed[2],executed[3]);
#endif
    deadline=ticks()+CLOCK_HZ/configTICK_RATE_HZ;
    alarm_at(deadline);
    BARRIER();
    go=1;
    restoreTask();
}
void vPortEndScheduler(void) { configASSERT(0); }
void dispatch(u32 *frame) {
    u32 cause,h=hart_id();
    __asm__ volatile("csrr %0,mcause":"=r"(cause));
    if(cause==11) frame[0]+=4;
    else if(cause==0x80000003u) {
        ACK=1u<<h;
        BARRIER();
        ++ipis[h];
    } else if(cause==0x80000007u && h==0) {
        deadline+=CLOCK_HZ/configTICK_RATE_HZ;
        alarm_at(deadline);
        UBaseType_t mask=taskENTER_CRITICAL_FROM_ISR();
        BaseType_t change=xTaskIncrementTick();
        taskEXIT_CRITICAL_FROM_ISR(mask);
        if(!change) return;
    } else {
        printf("trap=%x pc=%x\r\n",cause,frame[0]);
        smpFail(MC_ASSERT_SOURCE,__LINE__);
    }
    vTaskSwitchContext(h);
}
