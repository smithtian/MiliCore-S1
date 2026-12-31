#include "gui.h"
static void render(const McGui *g,unsigned count,const char *status) {
    char value[11];
    char *p=value+10;
    *p=0;
    do { *--p='0'+count%10; count/=10; } while(count);
    g->clear();
    g->window(96,76,448,296,"计数器");
    g->label(34,78,"当前数值");
    g->label(188,78,p);
    g->button(34,132,110,"增加",1);
    g->button(164,132,110,"清零",2);
    g->button(294,132,110,"保存",3);
    g->label(34,216,status);
    g->present();
}
int app_main(const McApi *api) {
    const McGui *g=mc_gui(api);
    if(!g) return -1;
    unsigned n=0;
    int loaded=g->load("count",&n,sizeof n)==sizeof n;
    render(g,n,loaded?"已从文件读取":"点击保存写入文件");
    while(!api->stopping()) {
        int id=g->poll();
        if(id<0) break;
        if(!id) { api->sleep_ms(10); continue; }
        if(id==1) n++;
        if(id==2) n=0;
        const char *status="尚未保存";
        if(id==3) status=g->save("count",&n,sizeof n)?"保存成功":"保存失败";
        render(g,n,status);
    }
    return 0;
}
