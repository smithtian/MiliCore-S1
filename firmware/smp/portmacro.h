#pragma once
#include "milicore.h"
typedef uint32_t StackType_t;
typedef int32_t BaseType_t;
typedef uint32_t UBaseType_t;
typedef uint32_t TickType_t;
#define portMAX_DELAY UINT32_MAX
#define portSTACK_GROWTH (-1)
#define portBYTE_ALIGNMENT 16
#define portTICK_PERIOD_MS (1000UL/configTICK_RATE_HZ)
#define portTICK_TYPE_IS_ATOMIC 1
#define portCRITICAL_NESTING_IN_TCB 1
#define portGET_CORE_ID() ((BaseType_t)hart_id())
#define portYIELD_CORE(h) send(1u<<(h))
#define portYIELD() __asm__ volatile("ecall" ::: "memory")
#define portYIELD_FROM_ISR(x) do { if(x) send(1u<<hart_id()); } while(0)
#define portDISABLE_INTERRUPTS() __asm__ volatile("csrci mstatus,8" ::: "memory")
#define portENABLE_INTERRUPTS() __asm__ volatile("csrsi mstatus,8" ::: "memory")
#define portMEMORY_BARRIER() BARRIER()
static inline u32 smpMask(void) {
    u32 old;
    __asm__ volatile("csrrci %0,mstatus,8":"=r"(old)::"memory");
    return old & 8;
}
#define portSET_INTERRUPT_MASK() smpMask()
#define portCLEAR_INTERRUPT_MASK(s) do { if(s) portENABLE_INTERRUPTS(); } while(0)
#define portENTER_CRITICAL() vTaskEnterCritical()
#define portEXIT_CRITICAL() vTaskExitCritical()
#define portENTER_CRITICAL_FROM_ISR() vTaskEnterCriticalFromISR()
#define portEXIT_CRITICAL_FROM_ISR(s) vTaskExitCriticalFromISR(s)
void smpLock(unsigned);
void smpUnlock(unsigned);
#define portGET_TASK_LOCK() smpLock(0)
#define portRELEASE_TASK_LOCK() smpUnlock(0)
#define portGET_ISR_LOCK() smpLock(1)
#define portRELEASE_ISR_LOCK() smpUnlock(1)
#define portNOP() __asm__ volatile("nop")
#define portTASK_FUNCTION_PROTO(fn,arg) void fn(void *arg)
#define portTASK_FUNCTION portTASK_FUNCTION_PROTO
