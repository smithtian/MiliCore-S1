#pragma once
#include "boot/crc.h"
#ifndef FS_TEST
#include "boot/nor.h"
static int erase_sector(u32 a) {
    if(a<0xe00000 || a>=0xf80000 || (a&65535)) return 0;
    xfer(6); address(0xd8,a);
    return idle();
}
#define CACHE ((volatile u32 *)0x40250000u)
#endif
// Four executables, two user files. Each has two independently committed
// generations, each a metadata sector followed by a 64 KiB payload sector.
#define FS_TAG 0x3246534dU
typedef struct { u32 tag,seq,size,crc; char name[16]; u32 check; } Record;
static Record directory[6];
static u32 selected[6];
static int mounted;
static u32 base_of(unsigned i) { return 0xe00000u+i*0x40000u; }
static int record(u32 a,Record *r) {
    read_flash(a+256,(u32 *)r,sizeof *r);
    if(r->tag!=FS_TAG || r->size>65536 || r->name[15] ||
       crc32((u32 *)r,sizeof *r-4)!=r->check) return 0;
    if(!r->size) return 1; // tombstone
    return valid(r->name) && read_flash(a+65536,0,(r->size+3)&~3u)==r->crc;
}
static void mount_files(void) {
    mounted=identify();
    for(unsigned i=0;i<6;i++) {
        selected[i]=0;
        directory[i]=(Record){0};
        if(!mounted) continue;
        for(unsigned j=0;j<2;j++) {
            Record r;
            u32 a=base_of(i)+j*0x20000;
            if(record(a,&r) && (!selected[i] || (int)(r.seq-directory[i].seq)>0)) {
                selected[i]=a; directory[i]=r;
            }
        }
    }
}
static int locate(const char *name,int app,int create) {
    if(!mounted || !valid(name)) return -1;
    int free_slot=-1;
    for(int i=app?0:4;i<(app?4:6);i++) {
        if(!directory[i].size) free_slot=i;
        else if(same(name,directory[i].name)) return i;
    }
    return create?free_slot:-1;
}
static int blank_sector(u32 a) {
    read_flash(a,CACHE,65536);
    for(int i=0;i<16384;i++) if(CACHE[i]!=~0u) return 0;
    return 1;
}
// Refuse unknown content. A provisional marker is installed before data;
// a torn write can be reclaimed without interpreting it as a committed file.
static int commit_file(const char *name,const volatile void *src,u32 n,int app) {
    int i=locate(name,app,n!=0);
    if(i<0 || n>65536 || (n && !src) || !identify()) return 0;
    u32 a=base_of(i)+(selected[i]==base_of(i)?0x20000:0);
    u32 marker[2];
    read_flash(a,marker,8);
    if(marker[0]!=FS_TAG || marker[1]!=~FS_TAG) {
        if(!blank_sector(a) || !blank_sector(a+65536)) return 0;
    } else if(!erase_sector(a+65536) || !erase_sector(a)) return 0;
    marker[0]=FS_TAG; marker[1]=~FS_TAG;
    if(!program(a,marker,8) || read_flash(a,0,8)!=crc32(marker,8)) return 0;
    Record r={FS_TAG,directory[i].seq+1,n,0,{0},0};
    if(n) {
        for(unsigned j=0;name[j];j++) r.name[j]=name[j];
        u32 bytes=(n+3)&~3u;
        CACHE[(n-1)/4]=0;
        for(u32 j=0;j<n;j++) ((volatile unsigned char *)CACHE)[j]=((const volatile unsigned char *)src)[j];
        r.crc=crc32(CACHE,bytes);
        if(!program(a+65536,CACHE,bytes) || read_flash(a+65536,0,bytes)!=r.crc) return 0;
    }
    r.check=crc32((u32 *)&r,sizeof r-4);
    Record verify;
    if(!program(a+256,(u32 *)&r,sizeof r) || !record(a,&verify) || verify.check!=r.check) return 0;
    selected[i]=a; directory[i]=r;
    return 1;
}
static int load_file(int i,volatile void *dst,u32 capacity) {
    if(i<0 || i>=6 || !dst || !selected[i]) return -1;
    u32 n=directory[i].size;
    if(!n || n>capacity || read_flash(selected[i]+65536,CACHE,(n+3)&~3u)!=directory[i].crc) return -1;
    for(u32 j=0;j<n;j++) ((volatile unsigned char *)dst)[j]=((volatile unsigned char *)CACHE)[j];
    return n;
}
static int data_load(const char *name,void *data,unsigned cap) { return load_file(locate(name,0,0),data,cap); }
static int data_save(const char *name,const void *data,unsigned n) { return n && commit_file(name,data,n,0); }
static int data_remove(const char *name) { return commit_file(name,0,0,0); }
