#include "module.h"
#include "display.h"
int app_main(const McApi *api) {
    McFrame f=mc_begin();
    for(int y=0;y<24;y++) for(int x=0;x<32;x++)
        mc_rect(f,x*20,y*20,20,20,MC_RGB(x*8,y*11,248-x*8));
    if(!mc_present(f)) return 1;
    api->puts_line("RGB565 palette - type stop to return");
    while(!api->stopping()) api->sleep_ms(20);
    return 0;
}
