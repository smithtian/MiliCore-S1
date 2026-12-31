#ifndef LV_CONF_H
#define LV_CONF_H
#define LV_COLOR_DEPTH 16
#define LV_MEM_SIZE (256U*1024U)
#ifdef __riscv
#define LV_MEM_ADR 0x40200000u
#endif

#define LV_FONT_MONTSERRAT_16 1
#define LV_FONT_MONTSERRAT_14 0
#define LV_FONT_DEFAULT &lv_font_montserrat_16
#define LV_USE_THEME_DEFAULT 0
#define LV_USE_THEME_BASIC 0
#define LV_USE_THEME_MONO 0
#define LV_USE_GRID 0
#define LV_USE_FLEX 0
#define LV_USE_SNAPSHOT 0
#define LV_USE_LOG 0
#define LV_USE_PERF_MONITOR 0
#define LV_USE_USER_DATA 1
#endif
