// Called from one application task. GDB can read the last completed sample.
#include "FreeRTOS.h"
#include "task.h"
#include "io.h"
#ifndef MC_MAX_TASKS
#define MC_MAX_TASKS 40
#endif
TaskStatus_t mc_tasks[MC_MAX_TASKS];
volatile u32 mc_task_count, mc_snapshot_tick;
u32 mc_snapshot(void) {
    mc_task_count=0;
    BARRIER();
    u32 n=uxTaskGetSystemState(mc_tasks,MC_MAX_TASKS,NULL);
    mc_snapshot_tick=xTaskGetTickCount();
    BARRIER();
    mc_task_count=n;
    return n;
}
void mc_task_report(void) {
    u32 n=mc_snapshot();
    printf("TASKS=%u tick=%u heap=%u minHeap=%u\r\n",n,mc_snapshot_tick,
        (u32)xPortGetFreeHeapSize(),(u32)xPortGetMinimumEverFreeHeapSize());
    if(!n) printf("Snapshot unavailable, capacity=%u\r\n",MC_MAX_TASKS);
    for(u32 i=0;i<n;i++) {
        TaskStatus_t *t=&mc_tasks[i];
        u32 bytes=(u32)(t->pxEndOfStack-t->pxStackBase+1)*sizeof(StackType_t);
        printf("%u %s state=%u prio=%u mask=%x minFree=%u span=%u\r\n",
            (u32)t->xTaskNumber,t->pcTaskName,(u32)t->eCurrentState,
            (u32)t->uxCurrentPriority,(u32)t->uxCoreAffinityMask,
            (u32)t->usStackHighWaterMark*4,bytes);
    }
}
