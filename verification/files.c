#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include <string.h>
typedef unsigned u32;
static _Alignas(4) unsigned char nor[0x180000];
static u32 CACHE[16384],payload[16384],temp[16384];
static int fail_after=-1,writes;
#define FS_TEST
#include "boot/crc.h"
static int valid(const char *s) { return *s && strlen(s)<=15; }
static int same(const char *a,const char *b) { return !strcmp(a,b); }
static int identify(void) { return 1; }
static unsigned char *sector(u32 a,u32 n) {
    assert(a>=0xe00000 && a+n<=0xf80000);
    return nor+(a-0xe00000);
}
static u32 read_flash(u32 a,volatile u32 *p,u32 n) {
    if(p) memcpy((void *)p,sector(a,n),n);
    return crc32((u32 *)sector(a,n),n);
}
static int erase_sector(u32 a) {
    assert(!(a&65535));
    if(fail_after==writes++) return 0;
    memset(sector(a,65536),255,65536);
    return 1;
}
static int program(u32 a,volatile u32 *p,u32 n) {
    unsigned char *dst=sector(a,n);
    int cut=fail_after==writes++;
    for(unsigned i=0;i<(cut?n/2:n);i++) dst[i]&=((unsigned char *)p)[i];
    return !cut;
}
#include "files.h"
int main(void) {
    setbuf(stdout,0);
    memset(nor,255,sizeof nor);
    mount_files();
    assert(!commit_file("bad",payload,65537,1));
    assert(data_save("cfg","abc",3));
    assert(data_save("log","xy",2));
    assert(!data_save("more","no",2));
    mount_files();
    assert(data_load("cfg",temp,2)==-1);
    assert(data_load("cfg",temp,3)==3 && !memcmp(temp,"abc",3));
    assert(data_remove("log"));
    mount_files();
    assert(data_load("log",temp,8)<0);
    for(unsigned k=0;k<16384;k++) payload[k]=k*12345;
    assert(commit_file("max",payload,65536,1));
    mount_files();
    int i=locate("max",1,0);
    assert(load_file(i,temp,65536)==65536 && !memcmp(payload,temp,65536));
    assert(commit_file("max","abcd",4,1));
    static unsigned char saved[sizeof nor];
    memcpy(saved,nor,sizeof nor);
    for(int k=0;k<5;k++) {
        memcpy(nor,saved,sizeof nor);
        mount_files(); fail_after=k; writes=0;
        assert(!commit_file("max","xxxx",4,1));
        mount_files();
        assert(load_file(i,temp,65536)==4 && !memcmp(temp,"abcd",4));
    }
    fail_after=-1;
    memcpy(nor,saved,sizeof nor);
    mount_files();
    *sector(selected[i]+65536,1)^=1;
    mount_files();
    assert(load_file(i,temp,65536)==65536 && !memcmp(payload,temp,65536));
    assert(commit_file("max",0,0,1));
    mount_files();
    assert(locate("max",1,0)<0);
    memset(nor,0x5a,sizeof nor);
    mount_files(); writes=0;
    assert(!commit_file("unknown","test",4,1) && !writes);
    puts("PASS FS bounds, unknown content, max size, deletion, torn writes and CRC fallback");
    return 0;
}
