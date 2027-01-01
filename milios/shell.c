#include "mc.h"
#include "module.h"

#define MAX_SIZE 65536u
#define SLOTS 4
#define EXEC ((volatile u32 *)0x40190000u)
#define SLOT(i) (EXEC + (1u+(i))*(MAX_SIZE/4))
#define STAGE SLOT(SLOTS)
const u32 mc_shell_reserve=1;
typedef struct { char name[16]; u32 size,crc; } Entry;
static Entry catalog[SLOTS];
static volatile u32 running,cancel;
static TaskHandle_t worker;
static SemaphoreHandle_t output;

#ifdef MILIOS_GUI
#include "desktop.h"
#include "gui.h"
static QueueHandle_t points;
static volatile unsigned gui_active;
static int poll_gui(void) {
    u32 event;
    gui_active=1;
    if(cancel) return -1;
    if(xQueueReceive(points,&event,0)!=pdPASS) return 0;
    return ui_point(event&1023,(event>>10)&511,event>>19);
}
#define REDRAW() desktop(catalog,running)
#else
#define REDRAW() ((void)0)
#endif

static int same(const char *a,const char *b) {
    while(*a && *a==*b) { a++; b++; }
    return *a==*b;
}
static int valid(const char *p) {
    unsigned n=0;
    for(;*p;p++,n++)
        if(!((*p>='a' && *p<='z') || (*p>='A' && *p<='Z') ||
             (*p>='0' && *p<='9') || *p=='_' || *p=='-')) return 0;
    return n && n<16;
}
#ifdef MILIOS_GUI
#include "files.h"
#include "workspace.h"
#ifdef MC_ETHERNET
#include "net/port.h"
#endif
// Called only while idle and holding the console mutex. Emit RGB565 runs.
static void capture_screen(void) {
    unsigned mode=MC_VIDEO_STATUS&3;
    if(mode<2) { printf("ERR SCREEN\r\n"); return; }
    const volatile McPixel *p=MC_VIDEO_PAGE(mode);
    printf("SCREEN 640 480\r\n");
    unsigned runs=0;
    for(unsigned i=0;i<640*480;) {
        unsigned start=i,v=p[i++];
        while(i<640*480 && i-start<65535 && p[i]==v) i++;
        unsigned code=((i-start)<<16)|v;
        for(int k=28;k>=0;k-=4) putch("0123456789abcdef"[(code>>k)&15]);
        if(++runs==16 || i==640*480) { putch('\r'); putch('\n'); runs=0; }
    }
    printf("OK SCREEN\r\n");
}
static void restore(void) {
    mount_files();
    for(int i=0;i<SLOTS;i++) {
        Record *r=&directory[i];
        if(!r->size || (r->size&3) || load_file(i,SLOT(i),MAX_SIZE)<0) continue;
        catalog[i].size=r->size;
        catalog[i].crc=r->crc;
        for(int k=0;k<16;k++) catalog[i].name[k]=r->name[k];
    }
}
#endif
static void words(volatile u32 *to,const volatile u32 *from,u32 bytes) {
    for(u32 i=0;i<(bytes+3)/4;i++) to[i]=from[i];
    BARRIER();
}
static u32 checksum(const volatile u32 *p,u32 n) {
    u32 crc=~0u;
    for(u32 i=0;i<n;i++) {
        crc^=((const volatile unsigned char *)p)[i];
        for(int j=0;j<8;j++) crc=(crc>>1)^(0xedb88320u & -(crc&1));
    }
    return ~crc;
}
static int receive(unsigned char *dst,u32 len) {
    u32 then=read_cycle();
    while(len) {
        int c=getch_nowait();
        if(c==-2 || read_cycle()-then>2*CLOCK_HZ) return 0;
        if(c<0) continue;
        *dst++=c;
        len--;
        then=read_cycle();
    }
    return 1;
}
// Only publish an image after a complete transfer. A failed replacement
// leaves the previous program untouched. Each burst fits the RX FIFO.
static void install(unsigned i,const char *name) {
    u32 header[3],buf[4];
    printf("MX HEADER\r\n");
    if(!receive((unsigned char *)header,12)) { printf("ERR RX\r\n"); return; }
    u32 n=header[1];
    if(header[0]!=0x3130584d || !n || n>MAX_SIZE || (n&3)) {
        printf("ERR HEADER\r\n"); return;
    }
    for(u32 pos=0;pos<n;pos+=16) {
        u32 bytes=n-pos<16 ? n-pos : 16;
        putch('+');
        if(!receive((unsigned char *)buf,bytes)) { printf("\r\nERR RX\r\n"); return; }
        words(STAGE+pos/4,buf,bytes);
    }
    if(checksum(STAGE,n)!=header[2]) { printf("ERR CRC\r\n"); return; }
    words(SLOT(i),STAGE,n);
    Entry *e=&catalog[i];
    e->size=n; e->crc=header[2];
    for(u32 j=0;(e->name[j]=name[j])!=0;j++) {}
    REDRAW();
    printf("OK PUT %s %u\r\n",name,n);
}

static void line(const char *s) {
    xSemaphoreTake(output,portMAX_DELAY);
    printf("APP %s\r\n",s);
    xSemaphoreGive(output);
}
static int stopping(void) { return cancel!=0; }
static void sleep_ms(u32 ms) { vTaskDelay(ms ? ms:1); }
#ifdef MILIOS_GUI
static const McGui extensions={{1,line,mc_led,sleep_ms,stopping},0x3632474d,
#ifdef MC_ETHERNET
    begin_layout,add_window,add_label,add_button,finish_layout,
#else
    ui_clear,ui_window,ui_label,ui_button,ui_present,
#endif
    poll_gui,data_load,data_save,data_remove};
#define api extensions.base
#else
static const McApi api={1,line,mc_led,sleep_ms,stopping};
#endif
static void execute(void *unused) {
    for(;;) {
        ulTaskNotifyTake(pdTRUE,portMAX_DELAY);
        // The executing task is pinned to hart 1. Invalidate that hart's
        // instruction cache after copying new code to the shared address.
        __asm__ volatile("fence.i" ::: "memory");
        int result=((int (*)(const McApi *))EXEC)(&api);
        xSemaphoreTake(output,portMAX_DELAY);
        unsigned slot=running-1;
        running=cancel=0;
        REDRAW();
        printf("EXIT %s %d\r\n",catalog[slot].name,result);
        xSemaphoreGive(output);
    }
}
static void command(char *cmd) {
    char *name=cmd;
    while(*name && *name!=' ') name++;
    if(*name) *name++=0;
    if(same(cmd,"help")) {
#ifdef MILIOS_GUI
        printf("screen | clock HHMM | start | deskfiles | settings | about | files | save NAME | forget NAME | bars | home | 1-4 | ptr XXXYYYB\r\n");
#endif
        printf("ls | put NAME | run NAME | stop | rm NAME | status | !\r\n"); return;
    }
#ifdef MC_ETHERNET
    if(same(cmd,"vnc")) {
        unsigned flags=ETH_REG(0);
        if((flags&65535)!=0x4d45) { printf("ERR MAC\r\n"); return; }
        if(same(name,"phy") && (!vnc_enabled || net_ready)) {
            for(unsigned phy=1;phy<=7;phy++) {
                unsigned id=md_read(phy,2);
                if(id!=0 && id!=65535) printf("PHY %u %04x %04x BMSR=%04x STAT=%04x\r\n",
                    phy,id,md_read(phy,3),md_read(phy,1),md_read(phy,26));
            }
        } else if(same(name,"on")) {
            vnc_enabled=1;
            if(!running && cursor_page.pixels) cursor(cx,cy);
        }
        else if(same(name,"off")) { vnc_enabled=0; xQueueReset(controls); }
        else if(*name) { printf("ERR VNC\r\n");return; }
        printf("OK VNC %s ready=%u viewer=%u rx=%u tx=%u flags=%x\r\n",
               vnc_enabled?"on":"off",net_ready,online,rx_packets,tx_packets,flags);
        return;
    }
#endif
    if(same(cmd,"ls")) {
        for(unsigned i=0;i<SLOTS;i++) if(catalog[i].size)
            printf("FILE %s %u %x\r\n",catalog[i].name,catalog[i].size,catalog[i].crc);
        printf("OK LS\r\n"); return;
    }
    if(same(cmd,"status")) {
        printf("OK STATUS %s\r\n",running ? catalog[running-1].name : "idle"); return;
    }
    if(same(cmd,"stop")) {
        if(running) cancel=1;
        printf(running ? "OK STOP\r\n" : "ERR IDLE\r\n"); return;
    }
#ifdef MILIOS_GUI
    if(same(cmd,"clock")) {
        for(int i=0;i<4;i++) if(name[i]<'0'||name[i]>'9') { printf("ERR TIME\r\n"); return; }
        if(name[4] || name[2]>'5' || name[0]>'2' || (name[0]=='2' && name[1]>'3')) {
            printf("ERR TIME\r\n"); return;
        }
        if(running) { printf("ERR BUSY\r\n"); return; }
        local_time[0]=name[0]; local_time[1]=name[1]; local_time[2]=':';
        local_time[3]=name[2]; local_time[4]=name[3];
        if(MC_VIDEO_STATUS&2) workspace_draw();
        printf("OK CLOCK\r\n"); return;
    }
    char key[2]={0};
    if(same(cmd,"ptr")) {
        unsigned v=0,k=0;
        for(;name[k] && k<7;k++) {
            if(name[k]<'0' || name[k]>'9') break;
            v=v*10+name[k]-'0';
        }
        unsigned x=v/10000,y=(v/10)%1000,click=v%10;
        if(k!=7 || name[k] || x>=640 || y>=480 || click>1) { printf("ERR POINT\r\n"); return; }
        if(running) {
            if(!gui_active && !click) { printf("OK PTR\r\n"); return; }
            u32 msg=x|(y<<10)|(click<<19);
            if(xQueueSend(points,&msg,0)!=pdPASS) { printf("ERR QUEUE\r\n"); return; }
            printf("OK PTR\r\n"); return;
        }
        int slot=0;
        if(MC_VIDEO_STATUS&2) {
            cursor(x,y);
            if(click) slot=workspace_click(x,y);
        }
        if(slot<1 || slot>4) { printf("OK PTR\r\n"); return; }
        key[0]='0'+slot; cmd=key;
    }
#endif
    if(running) { printf("ERR BUSY\r\n"); return; }
#ifdef MILIOS_GUI
    if(same(cmd,"screen")) { capture_screen(); return; }
    if(same(cmd,"files")) {
        for(unsigned k=0;k<6;k++) if(directory[k].size)
            printf("DISK %s %s %u\r\n",k<4?"APP":"DATA",directory[k].name,directory[k].size);
        printf(mounted?"OK FILES\r\n":"ERR FLASH\r\n"); return;
    }
    if(same(cmd,"forget")) {
        int ok=commit_file(name,0,0,1);
        if(ok && view==FILES && storage) workspace_draw();
        printf(ok?"OK FORGET\r\n":"ERR FLASH\r\n"); return;
    }
    if(same(cmd,"start") || same(cmd,"deskfiles") || same(cmd,"settings") || same(cmd,"about")) {
        view=same(cmd,"start")?START:same(cmd,"deskfiles")?FILES:same(cmd,"settings")?SETTINGS:ABOUT;
        workspace_draw();
        printf(view==START?"OK START\r\n":view==FILES?"OK DESKFILES\r\n":
               view==SETTINGS?"OK SETTINGS\r\n":"OK ABOUT\r\n"); return;
    }
    if(same(cmd,"bars")) { MC_VIDEO_CONTROL=0; printf("OK BARS\r\n"); return; }
    if(same(cmd,"home")) { REDRAW(); printf("OK HOME\r\n"); return; }
    if(cmd[0]>='1' && cmd[0]<='4' && !cmd[1]) {
        Entry *slot=&catalog[cmd[0]-'1'];
        if(!slot->size) { printf("ERR MISSING\r\n"); return; }
        name=slot->name;
        cmd="run";
    }
#endif
    if(!valid(name)) { printf("ERR NAME\r\n"); return; }
    unsigned i,empty=SLOTS;
    for(i=0;i<SLOTS;i++) {
        if(!catalog[i].size) { empty=i; continue; }
        if(same(catalog[i].name,name)) break;
    }
    if(same(cmd,"put")) {
        if(i==SLOTS) i=empty;
        if(i==SLOTS) { printf("ERR FULL\r\n"); return; }
        install(i,name); return;
    }
    if(i==SLOTS) { printf("ERR MISSING\r\n"); return; }
#ifdef MILIOS_GUI
    if(same(cmd,"save")) {
        int ok=checksum(SLOT(i),catalog[i].size)==catalog[i].crc &&
               commit_file(name,SLOT(i),catalog[i].size,1);
        if(ok && view==FILES && storage) workspace_draw();
        printf(ok?"OK SAVE\r\n":"ERR FLASH\r\n"); return;
    }
#endif
    if(same(cmd,"rm")) { catalog[i].size=0; REDRAW(); printf("OK RM\r\n"); return; }
    if(!same(cmd,"run")) { printf("ERR COMMAND\r\n"); return; }
    words(EXEC,SLOT(i),catalog[i].size);
    if(checksum(EXEC,catalog[i].size)!=catalog[i].crc) { printf("ERR CRC\r\n"); return; }
#ifdef MILIOS_GUI
#ifdef MC_ETHERNET
    layout_valid=recording=replay=0;
#endif
    gui_active=0;
    xQueueReset(points);
#endif
    running=i+1; cancel=0;
    REDRAW();
    printf("OK RUN %s\r\n",name);
    BARRIER();
    xTaskNotifyGive(worker);
}
static void console(void *unused) {
    char input[48];
    unsigned n=0;
#ifdef MILIOS_GUI
    restore();
    ui_init();
#endif
    REDRAW();
    printf("MX01 READY\r\n");
    for(;;) {
        int c=mc_poll();
        if(c==-1) {
#ifdef MC_ETHERNET
            unsigned key;
            if(!n && xQueueReceive(controls,&key,0)==pdPASS) {
                xSemaphoreTake(output,portMAX_DELAY);
                dispatch(key);
                xSemaphoreGive(output);
            }
#endif
            continue;
        }
        if(c==-2) { n=sizeof(input); continue; }
        if(c==8 || c==127) { if(n && n<sizeof(input)) n--; continue; }
        if(c!='\n' && c!='\r') {
            if(n<sizeof(input)) input[n++]=c;
            continue;
        }
        if(!n) continue;
        xSemaphoreTake(output,portMAX_DELAY);
        if(n>=sizeof(input)) printf("ERR LINE\r\n");
        else { input[n]=0; command(input); }
        n=0;
        xSemaphoreGive(output);
    }
}
int main(void) {
    configASSERT(DDR_STATUS==1);
#ifdef MILIOS_GUI
    points=xQueueCreate(12,sizeof(u32));
    configASSERT(points);
#endif
    output=xSemaphoreCreateMutex();
    configASSERT(output);
    configASSERT(xTaskCreateAffinitySet(execute,"mx",4096,NULL,1,2,&worker)==pdPASS);
    configASSERT(xTaskCreateAffinitySet(console,"shell",4096,NULL,2,1,NULL)==pdPASS);
#ifdef MC_ETHERNET
    controls=xQueueCreate(16,sizeof(unsigned));
    configASSERT(controls);
    configASSERT(xTaskCreateAffinitySet(network,"ethernet",4096,NULL,2,4,NULL)==pdPASS);
#endif
    vTaskStartScheduler();
    configASSERT(0);
}
