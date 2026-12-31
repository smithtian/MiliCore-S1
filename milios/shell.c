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
static const McApi api={1,line,mc_led,sleep_ms,stopping};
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
        printf("ls | put NAME | run NAME | stop | rm NAME | status | !\r\n"); return;
    }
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
    if(running) { printf("ERR BUSY\r\n"); return; }
#ifdef MILIOS_GUI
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
    if(same(cmd,"rm")) { catalog[i].size=0; REDRAW(); printf("OK RM\r\n"); return; }
    if(!same(cmd,"run")) { printf("ERR COMMAND\r\n"); return; }
    words(EXEC,SLOT(i),catalog[i].size);
    if(checksum(EXEC,catalog[i].size)!=catalog[i].crc) { printf("ERR CRC\r\n"); return; }
    running=i+1; cancel=0;
    REDRAW();
    printf("OK RUN %s\r\n",name);
    BARRIER();
    xTaskNotifyGive(worker);
}
static void console(void *unused) {
    char input[48];
    unsigned n=0;
    REDRAW();
    printf("MX01 READY\r\n");
    for(;;) {
        int c=mc_poll();
        if(c==-1) continue;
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
    output=xSemaphoreCreateMutex();
    configASSERT(output);
    configASSERT(xTaskCreateAffinitySet(execute,"mx",2048,NULL,1,2,&worker)==pdPASS);
    configASSERT(xTaskCreateAffinitySet(console,"shell",768,NULL,2,1,NULL)==pdPASS);
    vTaskStartScheduler();
    configASSERT(0);
}
