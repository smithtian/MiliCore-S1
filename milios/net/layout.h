#pragma once
// Keep the LVGL objects when an immediate-mode app repeats the same layout.
// Records hold their own strings: MX01 callers often use stack buffers.
typedef struct {
    int kind,x,y,w,h,id;
    char text[96];
    lv_obj_t *label;
} UiOp;
static UiOp ui_ops[40] __attribute__((section(".ddr")));
static unsigned op_count,previous_count;
static int replay,recording,layout_valid;

static void create_op(UiOp *op) {
    if(op->kind==1) ui_window(op->x,op->y,op->w,op->h,op->text);
    else if(op->kind==2) op->label=caption(panel,op->x,op->y,op->text,snow);
    else ui_button(op->x,op->y,op->w,op->text,op->id);
}
static void rebuild_layout(void) {
    ui_clear();
    for(unsigned i=0;i<op_count;i++) create_op(ui_ops+i);
    replay=0;
}
static void begin_layout(void) {
    op_count=0;
    recording=1;
    replay=layout_valid && cursor_page.mode==(MC_VIDEO_STATUS&3);
    layout_valid=0;
    if(!replay) ui_clear();
}
static void record_op(int kind,int x,int y,int w,int h,const char *s,int id) {
    if(!recording || op_count>=40 || strlen(s)>=sizeof ui_ops[0].text) {
        if(replay) rebuild_layout();
        recording=layout_valid=0;
        if(kind==1) ui_window(x,y,w,h,s);
        else if(kind==2) ui_label(x,y,s);
        else ui_button(x,y,w,s,id);
        return;
    }
    UiOp *op=ui_ops+op_count;
    if(replay && (op_count>=previous_count || op->kind!=kind || op->x!=x ||
       op->y!=y || op->w!=w || op->h!=h || op->id!=id ||
       (kind!=2 && strcmp(s,op->text)))) rebuild_layout();
    if(!replay) {
        op->kind=kind;op->x=x;op->y=y;op->w=w;op->h=h;op->id=id;
        strcpy(op->text,s);
        create_op(op);
    } else if(kind==2 && strcmp(s,op->text)) {
        strcpy(op->text,s);
        lv_obj_set_style_text_font(op->label,ui_font(s),0);
        lv_label_set_text(op->label,s);
    }
    op_count++;
}
static void add_window(int x,int y,int w,int h,const char *s) { record_op(1,x,y,w,h,s,0); }
static void add_label(int x,int y,const char *s) { record_op(2,x,y,0,0,s,0); }
static void add_button(int x,int y,int w,const char *s,int id) { record_op(3,x,y,w,0,s,id); }
static void finish_layout(void) {
    if(replay && previous_count!=op_count) rebuild_layout();
    partial_draw=replay;
    ui_present();
    previous_count=op_count;
    layout_valid=recording;
    replay=recording=partial_draw=0;
}
