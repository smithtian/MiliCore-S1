#include "module.h"
#include "display.h"
int app_main(const McApi *api) {
    McFrame f=mc_begin();
    for(int y=0;y<24;y++) for(int x=0;x<32;x++)
        mc_rect(f,x*20,y*20,20,20,MC_RGB(x*8,y*11,248-x*8));
    if(!mc_present(f)) return 1;
    f=mc_begin();
    mc_copy_front(f);
    mc_rect(f,24,24,592,3,0xffff);
    if(!mc_present(f)) return 2;
    api->puts_line("RGB565 palette - type stop to return");
    while(!api->stopping()) api->sleep_ms(20);
    return 0;
}
