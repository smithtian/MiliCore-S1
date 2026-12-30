#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "semphr.h"
#include "io.h"
#include "ddr.h"

#ifdef DDR_EXEC
extern u32 mc_snapshot(void);
extern void mc_task_report(void);
#endif
#define N 20
#define DEPTH 320
static TaskHandle_t workers[N];
static StaticTask_t tcbs[N];
static StackType_t stacks[N][DEPTH] DDR_SHARED;
static QueueHandle_t replies;
static SemaphoreHandle_t mutex;
static u32 completed;
static volatile u32 busy[4],stopProbe;
static void probe(void *arg) {
    u32 h=(u32)arg;
    // No blocking or kernel calls until the coordinator preempts us.
    while(!stopProbe) ++busy[h];
    for(;;) ulTaskNotifyTake(pdTRUE,portMAX_DELAY);
}
extern volatile u32 ipis[4];
typedef struct { u32 id,round,hart; } Reply;

static void worker(void *arg) {
    u32 id=(u32)arg;
    for(u32 n=1;;n++) {
        configASSERT(ulTaskNotifyTake(pdTRUE,portMAX_DELAY)==1);
        configASSERT(xSemaphoreTake(mutex,100)==pdPASS);
        ++completed;
        configASSERT(xSemaphoreGive(mutex)==pdPASS);
        Reply r={id,n,hart_id()};
        configASSERT(xQueueSend(replies,&r,100)==pdPASS);
    }
}
static void coordinator(void *arg) {
    TaskHandle_t self=xTaskGetCurrentTaskHandle();
    volatile u32 cookie=0x51c0ffee;
    u32 hits[4]={0},mask=0;
    TickType_t last=xTaskGetTickCount();
    for(u32 n=1;;n++) {
        u32 target=(n-1)&3;
        vTaskCoreAffinitySet(self,1u<<target);
        configASSERT(hart_id()==target && self==xTaskGetCurrentTaskHandle());
        configASSERT(cookie==0x51c0ffee && (u32)&cookie>=DDR_BASE);
        mask|=1u<<target;
        u32 seen=0;
        for(u32 i=0;i<N;i++) configASSERT(xTaskNotifyGive(workers[i])==pdPASS);
        for(u32 i=0;i<N;i++) {
            Reply r;
            configASSERT(xQueueReceive(replies,&r,200)==pdPASS);
            configASSERT(r.id<N && r.round==n && !(seen&(1u<<r.id)));
            configASSERT(r.hart<4 && (r.id>=4 || r.hart==r.id));
            seen|=1u<<r.id;
            hits[r.hart]++;
        }
        configASSERT(completed==n*N);
        if(n==4) {
            for(u32 i=0;i<4;i++) configASSERT(busy[i] && ipis[i]);
            stopProbe=1;
#ifdef DDR_EXEC
            configASSERT(mc_snapshot()==29);
#endif
            configASSERT(mask==15);
            printf("PASS SMP cores=4 workers=20 migration=15 queue=OK mutex=OK preempt=4\r\n");
            SET=8;
        }
        IO_WDT_FEED();
        int c=getch_nowait();
        if(c=='!' || c=='w') { IO_WDT_SET(CLOCK_HZ/100); for(;;) {} }
#ifdef DDR_EXEC
        if(c=='t') mc_task_report();
#endif
        if(c=='d') printf("DDR status=%u heapFree=%u\r\n",DDR_STATUS,(u32)xPortGetFreeHeapSize());
        if(n%25==0 || c=='?' || n==4) {
            printf("round=%u tick=%u mask=%u jobs=%u,%u,%u,%u ipi=%u,%u,%u,%u stack=%u\r\n",
                n,(u32)xTaskGetTickCount(),mask,hits[0],hits[1],hits[2],hits[3],
                ipis[0],ipis[1],ipis[2],ipis[3],(u32)uxTaskGetStackHighWaterMark(NULL));
            if(n&1) SET=1; else CLR=1;
        }
        xTaskDelayUntil(&last,40);
    }
}
int main(void) {
#ifdef DDR_EXEC
    printf("MiliCore-S1 v1.2 DDR FreeRTOS " tskKERNEL_VERSION_NUMBER " SMP WDT=%u\r\n",IO_WDT_CAUSE);
#else
    printf("MiliCore-S1 v1.1 FreeRTOS " tskKERNEL_VERSION_NUMBER " SMP WDT=%u\r\n",IO_WDT_CAUSE);
#endif
    IO_WDT_SET(3*CLOCK_HZ);
    configASSERT(DDR_STATUS==1);
    replies=xQueueCreate(N,sizeof(Reply));
    mutex=xSemaphoreCreateMutex();
    configASSERT(replies && mutex);
    for(u32 i=0;i<4;i++)
        configASSERT(xTaskCreateAffinitySet(probe,"probe",256,(void *)i,1,1u<<i,NULL)==pdPASS);
    for(u32 i=0;i<N;i++) {
        workers[i]=xTaskCreateStaticAffinitySet(worker,"worker",DEPTH,(void *)i,
            2,stacks[i],&tcbs[i],i<4 ? 1u<<i : 15u);
        configASSERT(workers[i]);
    }
    configASSERT(xTaskCreate(coordinator,"control",512,NULL,3,NULL)==pdPASS);
    vTaskStartScheduler();
    configASSERT(0);
}
