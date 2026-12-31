#pragma once
#include "module.h"
// MiliOS 2.6 extension. The original MX01 prefix stays binary-compatible.
// Use only from the application worker, while it owns the screen.
typedef struct {
    McApi base;
    unsigned tag;
    void (*clear)(void);
    void (*window)(int x,int y,int width,int height,const char *title);
    void (*label)(int x,int y,const char *utf8);
    void (*button)(int x,int y,int width,const char *text,int id);
    void (*present)(void);
    int (*poll)(void); // positive button ID, 0 idle, -1 close
    int (*load)(const char *name,void *data,unsigned capacity);
    int (*save)(const char *name,const void *data,unsigned length);
    int (*remove)(const char *name);
} McGui;
static inline const McGui *mc_gui(const McApi *api) {
    const McGui *g=(const McGui *)api;
    return g->tag==0x3632474d ? g:0;
}
