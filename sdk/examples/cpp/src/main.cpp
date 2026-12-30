#include "mc.h"
struct Led {
    u32 mask;
    void set(bool on) const { mc_led(mask,on); }
};
extern "C" int main(void) {
    constexpr Led light{2};
    for(unsigned i=0;;i++) {
        light.set(!(i & 1));
        mc_poll();
        mc_delay_ms(100);
    }
}
