#pragma once
#include "milicore.h"
#define DDR_BASE 0x40000000u
#define DDR_BYTES 0x10000000u
// Reserve the top 4 MiB for video and private aliases. Compact cores alias their middle private pages into the top 64 KiB.
#define DDR_APP_BYTES (DDR_BYTES - 0x400000u)
#define DDR_STATUS REG(0x20004620u)
#define DDR_SHARED __attribute__((section(".ddr"),aligned(16)))
// Shared across all harts. No initialization on reset and no AMOs here.
static inline volatile u32 *ddr_word(u32 offset) {
    if ((offset&3) || offset>=DDR_APP_BYTES) return (volatile u32 *)0;
    return (volatile u32 *)(DDR_BASE+offset);
}
