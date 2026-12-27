#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "io.h"
#include "ddr.h"

#define USE_DDR REG(0x10000040u)
static volatile u32 history[65536][4] DDR_SHARED;
static inline unsigned row(u32 n) { return (n*40503u)&65535; }

#define REQUEST REG(0x10000000u)
#define RESULT(h) REG(0x10000010u+4*(h))
#define STAMP(h) REG(0x10000020u+4*(h))
#define DONE(h) REG(0x10000030u+4*(h))
#define DEPTH 384
static StaticTask_t tcbs[3];
static StackType_t stacks[3][DEPTH] __attribute__((aligned(16)));
static StaticQueue_t queue;
static u32 storage[4];
static QueueHandle_t jobs;
static volatile u32 wakeups,preempted;
extern void freertos_risc_v_trap_handler(void);

void panic(unsigned line) {
    portDISABLE_INTERRUPTS();
    SET=4;
    if(!hart_id()) printf("FAIL line=%u\r\n",line);
    for(;;) {}
}
void vApplicationStackOverflowHook(TaskHandle_t t,char *name) { panic(__LINE__); }
void freertos_risc_v_application_exception_handler(void) { panic(__LINE__); }
void freertos_risc_v_application_interrupt_handler(void) { panic(__LINE__); }

// No blocking call in this loop. A higher priority task must preempt us.
static void probe(void *arg) {
    u32 last=wakeups;
    while(wakeups==last) {}
    preempted=1;
    for(;;) vTaskDelay(1000);
}

static u32 compute(u32 h,u32 n) { return (n*2654435761u)^(0x01010101u*h); }
static void worker(void *arg) {
    u32 h=hart_id(),bit=1u<<h;
    for(;;) {
        ++wakeups;
        // MSIE stays masked. The mailbox bit is a polled doorbell.
        if(preempted && (POST&bit)) {
            ACK=bit;
            BARRIER();
            u32 n=REQUEST;
            if(USE_DDR) {
                configASSERT(history[row(n)][0]==n);
                history[row(n)][h]=compute(h,n);
            } else RESULT(h)=compute(h,n);
            STAMP(h)=xTaskGetTickCount();
            BARRIER();
            DONE(h)=n;
        }
        vTaskDelay(1);
    }
}
static void producer(void *arg) {
    TickType_t next=xTaskGetTickCount();
    for(u32 n=1;;++n) {
        xTaskDelayUntil(&next,10);
        ++wakeups;
        configASSERT(xQueueSend(jobs,&n,0)==pdPASS);
    }
}
static void consumer(void *arg) {
    u32 last[4]={0};
    for(u32 expected=1;;++expected) {
        u32 n;
        configASSERT(xQueueReceive(jobs,&n,100)==pdPASS);
        configASSERT(n==expected);
        if(USE_DDR) history[row(n)][0]=n;
        REQUEST=n;
        send(14);
        TickType_t start=xTaskGetTickCount();
        for(u32 h=1;h<4;h++) {
            while(DONE(h)!=n) {
                configASSERT(xTaskGetTickCount()-start<50);
                vTaskDelay(1);
            }
            BARRIER();
            u32 value=USE_DDR?history[row(n)][h]:RESULT(h);
            configASSERT(value==compute(h,n) && STAMP(h)!=last[h]);
            last[h]=STAMP(h);
        }
        if(n==2) {
            configASSERT(preempted);
            SET=8;
            printf("PASS FreeRTOS AMP=4 preempt=4 queue=OK\r\n");
        }
        if(n%25==0) { if(n%50) SET=1; else CLR=1; }
        if(n%50==0) { if(n%100) SET=2; else CLR=2; }
        int ch=getch_nowait();
        if(ch=='d') printf("DDR status=%u active=%u jobs=%u\r\n",DDR_STATUS,USE_DDR,n);
        if(ch=='w' || ch=='!') {
            IO_WDT_SET(CLOCK_HZ/100);
            for(;;) {}
        }
        if(ch=='?' || n%100==0)
            printf("jobs=%u ticks=%u,%u,%u,%u stack=%u\r\n",n,
                   (u32)xTaskGetTickCount(),last[1],last[2],last[3],
                   (u32)uxTaskGetStackHighWaterMark(NULL));
    }
}
static void create(u32 slot,TaskFunction_t fn,const char *name) {
    configASSERT(xTaskCreateStatic(fn,name,DEPTH,NULL,slot+1,stacks[slot],&tcbs[slot]));
}
int main(unsigned h) {
    __asm__ volatile("csrw mtvec,%0"::"r"(freertos_risc_v_trap_handler):"memory");
    create(0,probe,"probe");
    if(!h) {
        for(u32 i=1;i<4;i++) DONE(i)=0;
        jobs=xQueueCreateStatic(4,sizeof(u32),(uint8_t *)storage,&queue);
        configASSERT(jobs);
        create(1,producer,"producer");
        create(2,consumer,"consumer");
        printf("MiliCore-S1 v1.0 FreeRTOS " tskKERNEL_VERSION_NUMBER " WDT=%u\r\n",IO_WDT_CAUSE);
        USE_DDR=DDR_STATUS&1;
        printf(USE_DDR?"DDR3 READY 256MiB history=1MiB\r\n":"DDR3 OFFLINE BRAM fallback\r\n");
    } else create(1,worker,"worker");
    vTaskStartScheduler();
    panic(__LINE__);
}
