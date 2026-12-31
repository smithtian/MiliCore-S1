#include "module.h"
static volatile unsigned count;
static volatile unsigned initial=42;
int app_main(const McApi *api) {
    if(count++ || initial++!=42) return 1;
    api->puts_line("Hello from MX01");
    return 0;
}
