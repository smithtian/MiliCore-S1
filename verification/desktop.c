// Native smoke test and raw RGB565 capture of the actual desktop renderer.
#include <stdio.h>
#undef NDEBUG
#include <assert.h>
static unsigned control;
static unsigned pages[2][640*480/2];
#define MC_VIDEO_CONTROL control
#define MC_VIDEO_STATUS control
#define MC_VIDEO_PAGE(n) ((volatile McPixel *)pages[(n)&1])
typedef struct {char name[16]; unsigned size,crc;} Entry;
#include "desktop.h"
#define main nor_test
#include "files.c"
#undef main
#include "workspace.h"
#include "../sdk/examples/counter/src/main.c"
static int not_stopping(void) { return 0; }
static int click_index;
static int test_events(void) {
    switch(click_index++) {
    case 0: return ui_point(150,220,1);
    case 1: return ui_point(420,220,1);
    case 2: {
        FILE *fp=fopen("counter.raw","wb");
        assert(fp && fwrite(pages[control&1],sizeof(pages[0]),1,fp)==1);
        assert(fclose(fp)==0);
        return ui_point(514,96,1);
    }
    default: assert(0); return -1;
    }
}
static const McGui gui={{1,0,0,0,not_stopping},0x3632474d,
    ui_clear,ui_window,ui_label,ui_button,ui_present,test_events,data_load,data_save,data_remove};
int main(void) {
    Entry apps[4]={{0},{"pulse",1,0},{"colors",1,0},{"counter",896,0}};
    McFrame f=mc_begin();
    mc_rect(f,-2,-1,5,2,0xffff);
    assert(f.pixels[2]==65535 && !f.pixels[3] && !f.pixels[640]);
    mc_rect(f,637,479,10,10,1234);
    assert(f.pixels[307199]==1234 && !f.pixels[307196]);
    assert(nor_test()==0);
    memset(nor,255,sizeof nor);
    mount_files();
    mc_rect(f,0,0,640,480,0x4321);
    McFrame back={MC_VIDEO_PAGE(3),3};
    mc_copy_rect(back,7,1,628,479);
    assert(back.pixels[646]==0 && back.pixels[647]==0x4321);
    assert(back.pixels[1274]==0x4321 && back.pixels[1275]==0);
    mc_copy_front(back);
    assert(!memcmp(pages[0],pages[1],sizeof pages[0]));
    ui_init();
    desktop(apps,0);
    assert(control==2);
    assert(workspace_click(170,44)==4);
    assert(workspace_click(170,160)==3);
    assert(workspace_click(480,310)==0);
    FILE *fp=fopen("desktop.raw","wb");
    assert(fp && fwrite(pages[0],sizeof(pages[0]),1,fp)==1);
    assert(fclose(fp)==0);
    workspace_click(56,458);
    assert(view==START && workspace_click(110,110)==4);
    workspace_click(47,302);
    assert(view==FILES && workspace_click(190,165)==2);
    unsigned frames=draw_count;
    workspace_click(300,129);
    assert(storage==1 && draw_count==frames+1);
    assert(MC_VIDEO_PAGE(control)[124*640+260]==color(MINT));
    workspace_click(140,129);
    assert(storage==0 && draw_count==frames+2);
    assert(MC_VIDEO_PAGE(control)[124*640+120]==color(MINT));
    workspace_click(530,78);
    assert(view==HOME);
    workspace_click(240,458);
    assert(view==SETTINGS);
    workspace_click(294,229);
    assert(theme==1 && view==HOME);
    workspace_click(50,249);
    assert(view==ABOUT);
    workspace_click(530,78);
    assert(view==HOME);
    ui_clear();
    ui_window(32,32,400,280,"First");
    ui_button(22,84,120,"Test",7);
    ui_window(252,112,280,220,"Second");
    ui_present();
    assert(ui_point(443+20,130,1)==0);
    assert(lv_obj_has_flag(windows[1],LV_OBJ_FLAG_HIDDEN));
    assert(ui_point(192,450,1)==0);
    assert(!lv_obj_has_flag(windows[1],LV_OBJ_FLAG_HIDDEN));
    assert(ui_point(508,132,1)==0 && windows[1]==0);
    assert(ui_point(98,135,1)==7);
    assert(ui_point(406,53,1)==-1);
    assert(app_main(&gui.base)==0);
    mount_files();
    unsigned n=0;
    assert(data_load("count",&n,4)==4 && n==1);
    click_index=0;
    assert(app_main(&gui.base)==0);
    mount_files();
    assert(data_load("count",&n,4)==4 && n==2);
    puts("PASS counter app, GUI to storage, remount and relaunch");
    puts("PASS desktop, windows, focus, close, restore and application events");
    return 0;
}
