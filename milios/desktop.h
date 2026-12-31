#pragma once
#include "display.h"
#include "lvgl.h"
#include "cjk.h"

static McFrame target;
static lv_disp_drv_t screen_driver;
static lv_disp_draw_buf_t drawbuf;
static lv_indev_drv_t mouse_driver;
static lv_indev_data_t pointer;
static lv_obj_t *panel,*windows[4],*tabs[4];
static int action,window_count;
static unsigned draw_count;
static const unsigned ink=0x10243a, sea=0x59e5bd, snow=0xf1f7fc, dim=0xa6bfd5;
static void flush(lv_disp_drv_t *d,const lv_area_t *a,lv_color_t *src) {
    int width=a->x2-a->x1+1;
    for(int y=a->y1;y<=a->y2;y++,src+=width) {
        int x=0;
        while(x<width) {
            int end=x+1;
            while(end<width && src[end].full==src[x].full) end++;
            if(end-x>=8) mc_rect(target,a->x1+x,y,end-x,1,src[x].full);
            else for(int k=x;k<end;k++) mc_pixel(target,a->x1+k,y,src[k].full);
            x=end;
        }
    }
    lv_disp_flush_ready(d);
}
static void mouse_read(lv_indev_drv_t *drv,lv_indev_data_t *d) {
    (void)drv;
    d->point=pointer.point;
    d->state=pointer.state;
}
static void ui_init(void) {
    lv_init();
#ifdef __riscv
    lv_color_t *tile=(lv_color_t *)0x40240000;
#else
    static lv_color_t tile[640*16];
#endif
    lv_disp_draw_buf_init(&drawbuf,tile,0,640*16);
    lv_disp_drv_init(&screen_driver);
    screen_driver.hor_res=640; screen_driver.ver_res=480;
    screen_driver.draw_buf=&drawbuf; screen_driver.flush_cb=flush;
    lv_disp_drv_register(&screen_driver);
    lv_indev_drv_init(&mouse_driver);
    mouse_driver.type=LV_INDEV_TYPE_POINTER;
    mouse_driver.read_cb=mouse_read;
    lv_indev_drv_register(&mouse_driver);
}
static lv_obj_t *block(lv_obj_t *base,int x,int y,int w,int h,unsigned color,int radius) {
    lv_obj_t *o=lv_obj_create(base);
    lv_obj_remove_style_all(o);
    lv_obj_clear_flag(o,LV_OBJ_FLAG_SCROLLABLE|LV_OBJ_FLAG_CLICKABLE);
    lv_obj_set_pos(o,x,y); lv_obj_set_size(o,w,h);
    lv_obj_set_style_radius(o,radius,0);
    lv_obj_set_style_bg_opa(o,LV_OPA_COVER,0);
    lv_obj_set_style_bg_color(o,lv_color_hex(color),0);
    return o;
}
static void caption(lv_obj_t *o,int x,int y,const char *s,unsigned color) {
    lv_obj_t *l=lv_label_create(o);
    lv_obj_clear_flag(l,LV_OBJ_FLAG_CLICKABLE);
    const char *q=s;
    while(*q && (unsigned char)*q<128) q++;
    lv_obj_set_style_text_font(l,*q?&mc_font:&lv_font_montserrat_16,0);
    lv_obj_set_style_text_color(l,lv_color_hex(color),0);
    lv_label_set_text(l,s);
    lv_obj_set_pos(l,x,y);
}
static void clicked(lv_event_t *e) {
    action=(int)(intptr_t)lv_event_get_user_data(e);
}
static void hit(lv_obj_t *o,int id) {
    lv_obj_add_flag(o,LV_OBJ_FLAG_CLICKABLE);
    lv_obj_add_event_cb(o,clicked,LV_EVENT_CLICKED,(void *)(intptr_t)id);
}
static void ui_clear(void) {
    panel=lv_scr_act();
    lv_obj_clean(panel);
    lv_obj_clear_flag(panel,LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_bg_opa(panel,255,0);
    lv_obj_set_style_bg_color(panel,lv_color_hex(0x091929),0);
    action=window_count=0;
    pointer.state=LV_INDEV_STATE_RELEASED;
}
static void ui_label(int x,int y,const char *s) { caption(panel,x,y,s,snow); }
static void ui_button(int x,int y,int w,const char *s,int id) {
    lv_obj_t *b=block(panel,x,y,w,42,sea,9);
    caption(b,14,12,s,ink);
    if(id>0) hit(b,id);
}
static void ui_window(int x,int y,int w,int h,const char *s) {
    if(window_count>=4) return;
    int k=window_count++;
    panel=windows[k]=block(lv_scr_act(),x,y,w,h,ink,14);
    lv_obj_add_flag(panel,LV_OBJ_FLAG_CLICKABLE);
    lv_obj_t *bar=block(panel,0,0,w,46,0x24405c,0);
    caption(bar,16,14,s,snow); hit(bar,-10-k);
    lv_obj_t *small=block(bar,w-80,8,30,30,0x375875,7);
    caption(small,11,4,"-",snow); hit(small,-20-k);
    lv_obj_t *close=block(bar,w-42,8,30,30,0xac4855,7);
    caption(close,10,5,"x",snow); hit(close,-30-k);
    tabs[k]=block(lv_scr_act(),14+k*155,436,146,34,0x245372,8);
    caption(tabs[k],10,8,s,snow); hit(tabs[k],-10-k);
}
static McPixel saved[16*12];
static McFrame cursor_page;
static int cx,cy;
static void cursor(int x,int y) {
    if(cursor_page.pixels && cursor_page.mode==(MC_VIDEO_STATUS&3))
        for(int j=0;j<16;j++) for(int i=0;i<12;i++)
            mc_pixel(cursor_page,cx+i,cy+j,saved[j*12+i]);
    unsigned page=MC_VIDEO_STATUS&3;
    if(page<2) { cursor_page.pixels=0; return; }
    cursor_page.mode=page;
    cursor_page.pixels=MC_VIDEO_PAGE(page);
    cx=x; cy=y;
    for(int j=0;j<16 && y+j<480;j++) for(int i=0;i<12 && x+i<640;i++) {
        saved[j*12+i]=cursor_page.pixels[(y+j)*640+x+i];
        if(i*4<=j*3 && j<13+i/3)
            mc_pixel(cursor_page,x+i,y+j,!i || i==j*3/4 || j>=12+i/3?0:0xffff);
    }
}
static void ui_present(void) {
    target=mc_begin();
    if(!target.pixels) return;
    lv_obj_invalidate(lv_scr_act());
    lv_refr_now(NULL);
    if(mc_present(target)) {
        draw_count++;
        cursor_page.pixels=0;
        cursor(cx,cy);
    }
}
// Movement only touches the saved cursor patch. Clicks pass through LVGL hit testing.
static int ui_point(unsigned x,unsigned y,int click) {
    cursor(x,y);
    if(!click) return 0;
    pointer.point.x=x; pointer.point.y=y;
    action=0;
    for(int i=0;i<2;i++) {
        pointer.state=i?LV_INDEV_STATE_RELEASED:LV_INDEV_STATE_PRESSED;
        lv_tick_inc(20);
        lv_indev_read_timer_cb(mouse_driver.read_timer);
    }
    int a=action;
    if(a>=0) return a;
    int k=(-a)%10;
    if(k>=window_count || !windows[k]) return 0;
    if(a<=-30) {
        lv_obj_del(tabs[k]); lv_obj_del(windows[k]);
        windows[k]=0;
        panel=lv_scr_act();
        for(int i=0;i<window_count;i++) if(windows[i]) panel=windows[i];
        if(panel==lv_scr_act()) return -1;
    } else if(a<=-20) lv_obj_add_flag(windows[k],LV_OBJ_FLAG_HIDDEN);
    else {
        panel=windows[k];
        lv_obj_clear_flag(panel,LV_OBJ_FLAG_HIDDEN);
        lv_obj_move_foreground(panel);
    }
    ui_present();
    return 0;
}
static void desktop(const Entry *apps,unsigned run) {
    ui_clear();
    for(int i=0;i<3;i++) block(panel,32+10*i,28+6*(i&1),7,26-6*(i&1),sea,3);
    ui_label(76,33,"MiliOS   /   2.6");
    caption(panel,452,33,"MiliCore  S1     4C",dim);
    block(panel,32,77,576,1,0x294460,0);
    caption(panel,32,99,"应用程序",sea);
    caption(panel,506,99,run?"运行中":"桌面",dim);
    const unsigned colors[]={0x67bdfb,0xffbe76,0x59e5bd,0xd0a4ff};
    for(int i=0;i<4;i++) {
        int x=32+296*(i%2),y=136+132*(i/2),used=apps[i].size!=0;
        lv_obj_t *card=block(panel,x,y,280,116,run==i+1?0x16524e:ink,14);
        lv_obj_t *icon=block(card,20,18,42,42,used?colors[i]:0x294460,10);
        char key[2]={(char)('1'+i),0};
        caption(icon,16,12,key,used?ink:dim);
        caption(card,78,30,used?apps[i].name:"空",used?snow:dim);
        caption(card,22,78,run==i+1?"正在运行":used?"点击打开":"等待安装",used?colors[i]:dim);
        if(used) hit(card,i+1);
    }
    block(panel,32,414,576,1,0x294460,0);
    caption(panel,32,439,"1 - 4    Run         Stop    Exit         Bars    Test",dim);
    caption(panel,528,439,"RGB565",sea);
    ui_present();
}
