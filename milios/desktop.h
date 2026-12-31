#pragma once
#include "display.h"

// Five columns per glyph, least significant bit at the top.
static const unsigned char font[][5]={
 {126,17,17,17,126},{127,73,73,73,54},{62,65,65,65,34},{127,65,65,34,28},
 {127,73,73,73,65},{127,9,9,9,1},{62,65,73,73,122},{127,8,8,8,127},
 {65,65,127,65,65},{32,64,65,63,1},{127,8,20,34,65},{127,64,64,64,64},
 {127,2,12,2,127},{127,4,8,16,127},{62,65,65,65,62},{127,9,9,9,6},
 {62,65,81,33,94},{127,9,25,41,70},{38,73,73,73,50},{1,1,127,1,1},
 {63,64,64,64,63},{31,32,64,32,31},{63,64,56,64,63},{99,20,8,20,99},
 {3,4,120,4,3},{97,81,73,69,67},
 {62,81,73,69,62},{0,66,127,64,0},{98,81,73,73,70},{34,65,73,73,54},
 {24,20,18,127,16},{39,69,69,69,57},{60,74,73,73,48},{1,113,9,5,3},
 {54,73,73,73,54},{6,73,73,41,30},{8,8,8,8,8},{64,64,64,64,64},{0,0,64,0,0}
};
static void label(McFrame f,int x,int y,int scale,const char *s,McPixel c) {
    for(;*s;s++,x+=6*scale) {
        int ch=*s;
        if(ch>='a' && ch<='z') ch-=32;
        int k=ch>='A' && ch<='Z'?ch-'A':
              ch>='0' && ch<='9'?26+ch-'0':ch=='-'?36:ch=='_'?37:ch=='.'?38:-1;
        if(k<0) continue;
        for(int i=0;i<5;i++) for(int j=0;j<7;j++)
            if(font[k][i]&(1<<j)) mc_rect(f,x+i*scale,y+j*scale,scale,scale,c);
    }
}
static void desktop(const Entry *apps,unsigned run) {
    McFrame f=mc_begin();
    if(!f.pixels) return;
    const McPixel bg=0x08c5,mint=0x5f98,muted=0x9559;
    mc_rect(f,0,0,640,480,bg);
    for(int i=0;i<3;i++) mc_rect(f,32+10*i,26+6*(i&1),7,26-6*(i&1),mint);
    label(f,76,29,3,"MILIOS",0xffff);
    label(f,452,33,2,"MILICORE S1",muted);
    mc_rect(f,32,77,576,1,0x29cb);
    label(f,32,104,2,"APPLICATIONS",mint);
    label(f,502,104,2,run?"RUNNING":"STANDBY",run?mint:muted);
    for(unsigned i=0;i<4;i++) {
        int x=32+296*(i%2),y=142+132*(i/2);
        int used=apps[i].size!=0,live=run==i+1;
        McPixel accent=live?mint:used?0x7ddf:0x530f;
        mc_rect(f,x,y,280,116,live?0x124a:0x1128);
        mc_rect(f,x,y,4,116,accent);
        mc_rect(f,x+22,y+18,30,30,accent);
        char key[2]={(char)('1'+i),0};
        label(f,x+32,y+26,2,key,bg);
        label(f,x+68,y+26,2,live?"ACTIVE":used?"READY":"EMPTY",accent);
        label(f,x+22,y+72,2,used?apps[i].name:"-",used?0xffff:muted);
    }
    mc_rect(f,32,418,576,1,0x29cb);
    label(f,32,442,2,"1-4 RUN    STOP    BARS    HOME",muted);
    label(f,560,442,2,"2.1",mint);
    mc_present(f);
}
