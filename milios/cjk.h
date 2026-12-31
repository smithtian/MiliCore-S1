// MiliOS Mono CJK. Noto Sans SC derivatives are licensed under OFL.txt.
#include "cjk_table.h"
static int code_at(int n) { return cjk[2*n]|(cjk[2*n+1]<<8); }
static const uint8_t *font_bitmap(const lv_font_t *font,uint32_t ch) {
    int lo=1,hi=code_at(0);
    while(lo<=hi) {
        int m=(lo+hi)/2;
        if(code_at(m)==ch) return cjk+2+2*code_at(0)+64*(m-1);
        if(code_at(m)<ch) lo=m+1;
        else hi=m-1;
    }
    return NULL;
}
static bool font_info(const lv_font_t *f,lv_font_glyph_dsc_t *d,uint32_t c,uint32_t next) {
    if(!font_bitmap(f,c)) return false;
    *d=(lv_font_glyph_dsc_t){.adv_w=16,.box_w=16,.box_h=16,.ofs_y=-2,.bpp=2};
    return true;
}
static const lv_font_t mc_font={.get_glyph_dsc=font_info,.get_glyph_bitmap=font_bitmap,
    .line_height=20,.base_line=4,.fallback=&lv_font_montserrat_16};
