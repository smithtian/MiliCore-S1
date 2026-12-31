#include "module.h"
int app_main(const McApi *api) {
    api->puts_line("Blinking LED0");
    unsigned n=0;
    while(!api->stopping()) {
        api->led(1,++n & 1);
        for(int i=0;i<10 && !api->stopping();i++) api->sleep_ms(10);
    }
    api->led(1,0);
    return 0;
}
