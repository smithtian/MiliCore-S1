#pragma once
#ifdef MC_ETHERNET
#define DESK_VERSION "2.8"
#else
#define DESK_VERSION "2.7"
#endif
// Hardware spans for the desktop. Application windows retain the LVGL driver.
enum { HOME, START, FILES, SETTINGS, ABOUT };
static int view,theme,storage;
static char local_time[6];
static const Entry *programs;
static unsigned active_app;
static const char *const tools[]={"MiliOS","开始","文件管理","个性设置","系统信息"};
#define WHITE 0xf7fbff
#define MUTED 0xa1b8d0
#define NAVY 0x101c32
#define PANEL 0x1c304c
#define MINT 0x68e7cd
static McPixel color(unsigned c) { return MC_RGB(c>>16,(c>>8)&255,c&255); }
static void box(int x,int y,int w,int h,unsigned c) {
    mc_rect(target,x,y,w,h,color(c));
}
static void roundbox(int x,int y,int w,int h,int r,unsigned c) {
    box(x,y+r,w,h-2*r,c);
    int d=r;
    for(int i=0;i<r;i++) {
        while(d && (r-d+1)*(r-d+1)+(r-i-1)*(r-i-1)<=r*r) d--;
        box(x+d,y+i,w-2*d,1,c);
        box(x+d,y+h-i-1,w-2*d,1,c);
    }
}
static void disk(int x,int y,int r,unsigned c) { roundbox(x-r,y-r,2*r,2*r,r,c); }
static unsigned mix(unsigned a,unsigned b,int i,int n) {
    unsigned result=0;
    for(int shift=0;shift<=16;shift+=8)
        result|=((((a>>shift)&255)*(n-i)+((b>>shift)&255)*i)/n)<<shift;
    return result;
}
// Desktop strings are UTF-8 literals or ASCII names validated by the loader.
static int text_at(int x,int y,const char *s,unsigned c,int limit,int draw) {
    int start=x;
    while(*s) {
        unsigned ch=(unsigned char)*s++;
        if(ch>=224 && *s && s[1]) {
            ch=((ch&15)<<12)|((s[0]&63)<<6)|(s[1]&63); s+=2;
        }
        lv_font_glyph_dsc_t g={0};
        if(!lv_font_get_glyph_dsc(&mc_font,&g,ch,0)) continue;
        if(x+g.adv_w>start+limit) break;
        if(draw && g.box_w) {
            const unsigned char *bits=lv_font_get_glyph_bitmap(g.resolved_font,ch);
            int depth=g.bpp;
            if(bits && (depth==2 || depth==4)) {
                for(int j=0;j<g.box_h;j++) for(int i=0;i<g.box_w;i++) {
                    int k=(j*g.box_w+i)*depth,mask=(1<<depth)-1;
                    int alpha=(bits[k/8]>>(8-depth-(k&7)))&mask;
                    if(!alpha) continue;
                    int dx=x+g.ofs_x+i,dy=y+16-g.box_h-g.ofs_y+j;
                    if((unsigned)dx>=640 || (unsigned)dy>=480) continue;
                    volatile McPixel *p=target.pixels+dy*640+dx;
                    if(alpha==mask) *p=color(c);
                    else {
                        unsigned v=*p;
                        *p=color(mix(((v&0xf800)<<8)|((v&0x7e0)<<5)|((v&31)<<3),c,alpha,mask));
                    }
                }
            }
        }
        x+=g.adv_w;
    }
    return x-start;
}
static void label_at(int x,int y,const char *s,unsigned c) { text_at(x,y,s,c,640-x,1); }
static void title_at(int x,int y,const char *s) {
    int w=text_at(0,0,s,0,98,0);
    roundbox(x-w/2-7,y-2,w+14,24,6,0x122442);
    text_at(x-w/2,y,s,WHITE,98,1);
}
static const unsigned palettes[][9]={
    {0x122452,0x506abc,0xff9f89,0x796ba2,0x42467e,0x222f5a,0x18214a,0xffdf9b,0x0c1935},
    {0x06283e,0x138399,0xadeabc,0x468f95,0x23657b,0x16445b,0x0e354a,0xfff6ce,0x061e30},
    {0x251446,0x974d9a,0xffac94,0xa25680,0x693c75,0x442e63,0x32214d,0xffefc4,0x1a1234}
};
static unsigned seed;
static unsigned rng(void) { seed=seed*1664525u+1013904223u; return seed>>12; }
static void pine(int x,int y,int h,unsigned c) {
    box(x-1,y-h,3,h,c);
    for(int k=0;k<4;k++) for(int j=0;j<h/3;j++) {
        int w=j*(4+k)/10;
        box(x-w,y-h+k*h/6+j,2*w+1,1,c);
    }
}
static void wallpaper(void) {
    const unsigned *p=palettes[theme];
    seed=3269;
    for(int y=0;y<278;y++)
        box(0,y,640,1,y<145?mix(p[0],p[1],y,145):mix(p[1],p[2],y-145,133));
    for(int i=0;i<92;i++) {
        int x=rng()%640,y=rng()%160;
        box(x,y,2,2,i%3?0xa7bbd8:WHITE);
        if(i%17==0) { box(x-2,y,6,1,WHITE); box(x,y-2,1,6,WHITE); }
    }
    disk(437,179,60,mix(p[1],p[2],2,3));
    disk(437,179,51,p[7]);
    for(int y=194;y<226;y+=7) box(382,y,110,1+(y-194)/11,mix(p[2],p[7],1,3));
    // Three jagged ridge lines, rasterized as horizontal runs.
    static const short heights[3][17]={
        {122,146,170,151,163,187,198,161,199,209,223,235,210,188,164,192,176},
        {155,181,193,217,203,229,208,225,237,228,249,255,234,223,215,187,160},
        {202,216,225,238,246,236,255,263,267,272,277,276,267,255,238,227,211}
    };
    for(int layer=0;layer<3;layer++) {
        short ridge[160];
        for(int i=0;i<160;i++) {
            int a=heights[layer][i/10],b=heights[layer][i/10+1];
            ridge[i]=a+(b-a)*(i%10)/10+rng()%6;
        }
        for(int y=120;y<278;y+=2) {
            int i=0;
            while(i<160) {
                while(i<160 && y<ridge[i]) i++;
                int a=i;
                while(i<160 && y>=ridge[i]) i++;
                if(i>a) box(a*4,y,(i-a)*4,2,p[3+layer]);
            }
        }
    }
    for(int y=278;y<436;y++) box(0,y,640,1,mix(p[1],p[6],y-278,158));
    for(int i=0;i<170;i++) {
        int x=rng()%640,y=278+rng()%146;
        box(x,y,3+rng()%50,1,p[i%2?4:5]);
    }
    for(int i=0;i<36;i++) {
        int w=6+rng()%(96-i*2);
        box(422+(int)(rng()%30)-w/2,278+i*3,w,1+(i%2),mix(p[7],p[1],i,38));
    }
    for(int y=0;y<110;y++) {
        int w=32+y*3+(rng()%16);
        box(0,328+y,w,2,p[8]); box(640-w/2,328+y,w/2,2,p[8]);
    }
    for(int i=0;i<18;i++) {
        int x=rng()%245;
        pine(x,331+x/3,36+rng()%87,p[8]);
    }
    for(int i=0;i<9;i++) {
        int x=rng()%126;
        pine(640-x,330+x/2,50+rng()%108,p[8]);
    }
    // A small sailboat in the reflection.
    for(int y=0;y<26;y++) {
        box(386-y*2/3,301+y,y*2/3,1,p[7]);
        if(y>7) box(389,301+y,(y-7)*2/3,1,WHITE);
    }
    box(386,300,2,31,p[8]);
    for(int y=0;y<6;y++) box(365+y,329+y,41-2*y,1,p[8]);
}
static int named(const char *a,const char *b) {
    while(*a && *a==*b) { a++; b++; }
    return *a==*b;
}
static const char *friendly(const char *name) {
    if(named(name,"counter")) return "计数器";
    if(named(name,"colors")) return "调色板";
    if(named(name,"pulse")) return "指示灯";
    return name;
}
static void icon(int x,int y,int type,const char *name) {
    roundbox(x+1,y+4,52,52,13,0x132640);
    if(type==FILES) {
        roundbox(x,y,52,52,13,0x3983e0);
        roundbox(x+7,y+11,18,22,4,0xffbf39);
        roundbox(x+7,y+15,38,25,4,0xffcf4a);
        roundbox(x+7,y+20,38,20,4,0xffe595);
    } else if(type==SETTINGS) {
        roundbox(x,y,52,52,13,0x8365e7);
        for(int i=0;i<3;i++) {
            int a=x+16+10*i,b=y+15+11*i;
            box(x+9,b-1,34,3,WHITE); disk(a,b,6,WHITE); disk(a,b,3,0x6746c1);
        }
    } else if(type==ABOUT) {
        roundbox(x,y,52,52,13,0x147885);
        for(int i=0;i<3;i++) roundbox(x+10+12*i,y+11+(i==1?9:0),8,i==1?20:29,3,MINT);
    } else if(named(name,"counter")) {
        roundbox(x,y,52,52,13,0xf89844);
        roundbox(x+10,y+8,32,12,3,NAVY);
        for(int j=0;j<2;j++) for(int i=0;i<3;i++)
            roundbox(x+10+i*12,y+24+j*11,8,8,2,i==2?0xa33d31:WHITE);
    } else if(named(name,"colors")) {
        roundbox(x,y,52,52,13,WHITE);
        disk(x+26,y+17,12,0xff605e); disk(x+17,y+32,12,0x4090ef);
        disk(x+35,y+32,12,0x16ba94); disk(x+26,y+26,6,0xffcf41);
    } else if(named(name,"pulse")) {
        roundbox(x,y,52,52,13,0x165374);
        disk(x+26,y+24,15,0x288998); disk(x+26,y+24,10,MINT);
        box(x+18,y+41,16,2,WHITE);
    } else {
        roundbox(x,y,52,52,13,0x193350);
        label_at(x+10,y+15,">_",MINT);
    }
}
static void number_at(int x,int y,unsigned n) {
    char s[11]; char *q=s+10;
    *q=0;
    do { *--q='0'+n%10; n/=10; } while(n);
    label_at(x,y,q,WHITE);
}
static int nth(int k) {
    for(int i=3;i>=0;i--) if(programs[i].size && k--==0) return i;
    return -1;
}
static void menu(void) {
    roundbox(10,54,242,374,14,NAVY);
    label_at(30,69,"MiliOS",MINT); label_at(190,69,DESK_VERSION,MUTED);
    for(int k=0;k<4;k++) {
        int i=nth(k),y=105+k*42;
        if(i<0) continue;
        roundbox(22,y,218,36,8,PANEL);
        number_at(34,y+8,i+1);
        text_at(62,y+8,friendly(programs[i].name),WHITE,170,1);
    }
    box(28,278,205,1,0x384965);
    for(int k=0;k<3;k++) label_at(34,296+43*k,tools[k+2],WHITE);
}
static void workspace_panel(void) {
    roundbox(80,60,484,340,14,0x081628);
    roundbox(78,54,484,340,14,NAVY);
    label_at(102,72,tools[view],WHITE);
    roundbox(512,66,32,30,9,0x9e4756); label_at(524,71,"x",WHITE);
    box(100,106,440,1,0x36506b);
    if(view==SETTINGS) {
        label_at(104,128,"桌面壁纸",MINT);
        const char *names[]={"晚霞","青湖","紫夜"};
        for(int i=0;i<3;i++) {
            int x=104+i*148;
            roundbox(x-3,175,140,114,9,i==theme?MINT:PANEL);
            for(int j=0;j<3;j++) box(x,178+36*j,134,36,palettes[i][j]);
            disk(x+86,238,18,palettes[i][7]);
            label_at(x+48,306,names[i],i==theme?MINT:WHITE);
        }
        label_at(104,352,"点击切换，仅本次运行有效",MUTED);
    } else if(view==FILES) {
        for(int i=0;i<2;i++) {
            roundbox(102+145*i,116,136,30,8,i==storage?MINT:PANEL);
            label_at(120+145*i,121,i?"闪存文件":"运行内存",i==storage?NAVY:WHITE);
        }
        label_at(456,121,"Bytes",MUTED);
        int row=0;
        for(int i=0;i<(storage?6:4);i++) {
            unsigned size=storage?directory[i].size:programs[i].size;
            if(!size) continue;
            int y=154+row++*34;
            const char *name=storage?directory[i].name:programs[i].name;
            roundbox(102,y,436,30,5,PANEL);
            label_at(116,y+5,i>=4?"DATA":"MXE",MINT);
            label_at(182,y+5,name,WHITE); number_at(456,y+5,size);
        }
        if(!row) label_at(104,170,"暂无文件",MUTED);
        label_at(104,364,storage?"只读列表":"点击文件启动应用",MUTED);
    } else {
        label_at(104,134,"MiliOS  " DESK_VERSION,MINT);
        label_at(104,181,"MiliCore S1     /     RV32IMA     4 x 75 MHz",WHITE);
        label_at(104,222,"FreeRTOS SMP     /     DDR3  256 MiB",WHITE);
        label_at(104,263,"HDMI     640 x 480     RGB565",WHITE);
        label_at(104,304,"使用电脑鼠标操作，右键停止应用",MUTED);
        label_at(104,344,"应用数量",MUTED);
        int n=0;
        while(nth(n)>=0) n++;
        number_at(195,344,n);
    }
}
static void workspace_draw(void) {
    target=mc_begin();
    if(!target.pixels) return;
    wallpaper();
    for(int k=0;k<3;k++) {
        icon(34,26+k*102,k+2,"");
        title_at(60,87+k*102,tools[k+2]);
    }
    for(int k=0;k<4;k++) {
        int i=nth(k);
        if(i<0) break;
        icon(146,26+k*102,0,programs[i].name);
        title_at(172,87+k*102,friendly(programs[i].name));
    }
    box(0,436,640,44,NAVY);
    box(0,436,640,1,0x425274);
    roundbox(9,442,95,32,8,view==START?0x30636a:PANEL);
    for(int k=0;k<3;k++) box(23+k*7,448+(k==1?6:0),5,k==1?13:19,MINT);
    label_at(56,448,"开始",WHITE);
    for(int i=0;i<3;i++) {
        int x=116+92*i;
        if(view==i+2) box(x,476,78,3,MINT);
        label_at(x+3,448,tools[i+2],view==i+2?MINT:WHITE);
    }
    if(active_app) {
        label_at(409,448,"运行中",MINT);
        text_at(471,448,programs[active_app-1].name,WHITE,159,1);
    } else if(local_time[0]) {
        disk(443,458,4,MINT);
        label_at(457,448,"MiliOS",WHITE);
        box(545,449,1,18,0x385375);
        label_at(565,448,local_time,WHITE);
    } else {
        disk(499,458,4,MINT);
        label_at(515,448,"MiliOS   " DESK_VERSION,WHITE);
    }
    if(view==START) menu();
    else if(view>=FILES) workspace_panel();
    if(mc_present(target)) {
#ifdef MC_ETHERNET
        desk_slot=active_app?0:view+1;
        BARRIER();
#endif
        draw_count++;
        cursor_page.pixels=0;
        cursor(cx,cy);
    }
}
static void desktop(const Entry *apps,unsigned run) {
    programs=apps; active_app=run;
    view=HOME;
    workspace_draw();
}
static int workspace_click(int x,int y) {
    int next=HOME;
    if(y>=436) {
        if(x>=9 && x<104) next=START;
        else if(x>=116 && x<392) next=FILES+(x-116)/92;
        if(next==view) next=HOME;
    } else if(view==START) {
        if(x>=22 && x<240 && y>=105 && y<273 && (y-105)%42<36) {
            int i=nth((y-105)/42);
            if(i>=0) return i+1;
        }
        if(x>=22 && x<240 && y>=288 && y<417) next=FILES+(y-288)/43;
    } else if(view>=FILES) {
        if(x>=78 && x<562 && y>=54 && y<394 && !(x>=512 && x<544 && y>=66 && y<96)) {
            if(view==SETTINGS && y>=175 && y<337 && x>=104 && x<548) theme=(x-104)/148;
            else if(view==FILES && x>=102 && x<392 && y>=116 && y<146) {
                int tab=(x-102)/145;
                if(tab!=storage) {
                    storage=tab;
                    workspace_draw();
                }
                return 0;
            } else if(view==FILES && !storage && x>=102 && x<538 && y>=154 && y<290) {
                int row=(y-154)/34;
                for(int i=0;i<4;i++) if(programs[i].size && row--==0) return i+1;
                return 0;
            } else return 0;
        }
    } else if(y>=18 && y<426 && (y-18)%102<94) {
        int k=(y-18)/102;
        if(x>=8 && x<112 && k<3) next=FILES+k;
        if(x>=120 && x<224) return nth(k)+1;
    }
    if(next!=view) { view=next; workspace_draw(); }
    return 0;
}
