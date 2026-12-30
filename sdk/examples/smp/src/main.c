#include "mc.h"
static QueueHandle_t queue;
static void worker(void *arg) {
    for(;;) {
        u32 h=hart_id();
        configASSERT(xQueueSend(queue,&h,portMAX_DELAY)==pdPASS);
        vTaskDelay(pdMS_TO_TICKS(200));
    }
}
static void console(void *arg) {
    u32 h,mask=0;
    for(;;) {
        if(xQueueReceive(queue,&h,pdMS_TO_TICKS(20))) {
            mask|=1u<<h;
            if(mask==15) {
                printf("SMP ready mask=%u\r\n",mask);
                mc_led(8,1);
                mask=0;
            }
        }
        int c=mc_poll();
        if(c=='t') mc_task_report();
        if(c=='?') printf("tick=%u\r\n",(u32)xTaskGetTickCount());
    }
}
int main(void) {
    configASSERT(DDR_STATUS==1);
    queue=xQueueCreate(16,sizeof(u32));
    configASSERT(queue);
    for(u32 h=0;h<4;h++)
        configASSERT(xTaskCreateAffinitySet(worker,"worker",320,NULL,1,1u<<h,NULL)==pdPASS);
    configASSERT(xTaskCreate(console,"console",512,NULL,2,NULL)==pdPASS);
    vTaskStartScheduler();
    configASSERT(0);
}
