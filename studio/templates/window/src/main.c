#include "form.generated.h"

// 在设计器里设置按钮 ID，在这里处理事件。1 增加，2 复位，3 退出。
int app_main(const McApi *api) {
    const McGui *ui = mc_gui(api);
    if (!ui) return -1;
    unsigned level = 0;
    api->puts_line("Window ready");
    draw(ui, level);
    while (!api->stopping()) {
        int event = ui->poll();
        if (event < 0 || event == 3) break;
        if (event == 1) level = (level + 1) % 10;
        if (event == 2) level = 0;
        if (event > 0) draw(ui, level);
        else api->sleep_ms(10);
    }
    return 0;
}
