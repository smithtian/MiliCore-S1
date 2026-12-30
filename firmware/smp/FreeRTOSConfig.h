#pragma once
#include "../rtos/FreeRTOSConfig.h"
#undef configSUPPORT_DYNAMIC_ALLOCATION
#define configSUPPORT_DYNAMIC_ALLOCATION 1
#define configAPPLICATION_ALLOCATED_HEAP 1
#define configTOTAL_HEAP_SIZE (512 * 1024)
#define configNUMBER_OF_CORES 4
#define configUSE_CORE_AFFINITY 1
#define configRUN_MULTIPLE_PRIORITIES 1
#define configUSE_TIME_SLICING 1
#define configUSE_TASK_NOTIFICATIONS 1
#define configUSE_MUTEXES 1
#define INCLUDE_xTaskGetCurrentTaskHandle 1
#undef configASSERT
void smpFail(const char *, unsigned) __attribute__((noreturn));
#ifdef MC_FREERTOS
#define MC_ASSERT_SOURCE __FILE_NAME__
#else
#define MC_ASSERT_SOURCE __FILE__
#endif
#define configASSERT(x) do { if (!(x)) smpFail(MC_ASSERT_SOURCE,__LINE__); } while (0)
#define configUSE_PASSIVE_IDLE_HOOK 0

#ifdef DDR_EXEC
#define configUSE_TRACE_FACILITY 1
#define configRECORD_STACK_HIGH_ADDRESS 1
#endif
