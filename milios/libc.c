#include <string.h>
size_t strlen(const char *s) { size_t n=0; while(s[n]) n++; return n; }
int memcmp(const void *a,const void *b,size_t n) {
    const unsigned char *x=a,*y=b;
    for(size_t i=0;i<n;i++) if(x[i]!=y[i]) return x[i]-y[i];
    return 0;
}
char *strcpy(char *d,const char *s) { return memcpy(d,s,strlen(s)+1); }
int strcmp(const char *a,const char *b) {
    while(*a && *a==*b) { a++; b++; }
    return (unsigned char)*a-(unsigned char)*b;
}
void *memmove(void *d,const void *s,size_t n) {
    unsigned char *x=d;
    const unsigned char *y=s;
    if(x<y) return memcpy(d,s,n);
    while(n) { n--; x[n]=y[n]; }
    return d;
}
int strncmp(const char *a,const char *b,size_t n) {
    while(n && *a && *a==*b) { n--; a++; b++; }
    return n ? (unsigned char)*a-(unsigned char)*b:0;
}
int atoi(const char *p) {
    unsigned n=0;
    while(*p==' ' || *p=='\t') p++;
    int negative=*p=='-';
    if(negative || *p=='+') p++;
    while(*p>='0' && *p<='9') n=n*10+(*p++-'0');
    return negative?(int)(0u-n):(int)n;
}
