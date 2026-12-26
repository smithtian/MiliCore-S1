#pragma once
#include <stddef.h>
#include "milicore.h"
#define HAS_FLOAT 0
#define HAS_TIME_H 0
#define USE_CLOCK 0
#define HAS_STDIO 0
#define HAS_PRINTF 0
#define HAS_C99 0
#define COMPILER_VERSION "Clang " __clang_version__
#define COMPILER_FLAGS "-O2 RV32IMA -ffreestanding -fno-stack-protector"
#define MEM_LOCATION "private BRAM (static)"
#define MEM_METHOD MEM_STATIC
#define SEED_METHOD SEED_VOLATILE
#define MULTITHREAD 1
#define MAIN_HAS_NOARGC 1
#define MAIN_HAS_NORETURN 0
#define MAIN_FUNC_NAME coremark_main
#define ee_printf printf
#define align_mem(p) ((void *)(((u32)(p)+3u)&~3u))
typedef short ee_s16;
typedef unsigned short ee_u16;
typedef int ee_s32;
typedef unsigned char ee_u8;
typedef unsigned ee_u32,ee_ptr_int,CORE_TICKS;
typedef size_t ee_size_t;
typedef struct { ee_u8 portable_id; } core_portable;
extern ee_u32 default_num_contexts;
void portable_init(core_portable *,int *,char **);
void portable_fini(core_portable *);
