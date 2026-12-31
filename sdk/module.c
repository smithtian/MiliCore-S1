#include "module.h"
extern unsigned __zero[], __limit[];
__attribute__((section(".entry"))) int _start(const McApi *api) {
    for(volatile unsigned *p=__zero;p<__limit;p++) *p=0;
    return api->version==1 ? app_main(api) : -1;
}
