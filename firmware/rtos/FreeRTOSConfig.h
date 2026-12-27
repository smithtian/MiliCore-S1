#pragma once
#define configCPU_CLOCK_HZ 75000000UL
#define configMTIME_BASE_ADDRESS 0x20003000UL
#define configMTIMECMP_BASE_ADDRESS 0x20003008UL
#define configTICK_RATE_HZ 1000
#define configTICK_TYPE_WIDTH_IN_BITS TICK_TYPE_WIDTH_32_BITS
#define configUSE_PREEMPTION 1
#define configMAX_PRIORITIES 4
#define configMAX_TASK_NAME_LEN 12
#define configMINIMAL_STACK_SIZE 192
#define configISR_STACK_SIZE_WORDS 256
#define configSUPPORT_STATIC_ALLOCATION 1
#define configSUPPORT_DYNAMIC_ALLOCATION 0
#define configKERNEL_PROVIDED_STATIC_MEMORY 1
#define configUSE_IDLE_HOOK 0
#define configUSE_TICK_HOOK 0
#define configUSE_TIMERS 0
#define configCHECK_FOR_STACK_OVERFLOW 2
#define INCLUDE_vTaskDelay 1
#define INCLUDE_xTaskDelayUntil 1
#define INCLUDE_uxTaskGetStackHighWaterMark 1
#ifndef __ASSEMBLER__
__attribute__((noreturn)) void panic(unsigned line);
#define configASSERT(ok) do { if (!(ok)) panic(__LINE__); } while(0)
#endif
#define configTIMER_TASK_STACK_DEPTH configMINIMAL_STACK_SIZE
