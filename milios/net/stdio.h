#pragma once
#ifdef __riscv
int printf(const char *,...);
#else
#include_next <stdio.h>
#endif
