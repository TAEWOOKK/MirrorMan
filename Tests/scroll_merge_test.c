#include <assert.h>
#include <math.h>
#include "../Engine/sideflip-scroll.h"
int main(void) {
    float x = 0, y = 0;
    assert(sideflip_scroll_merge(.25f, 1.f, .5f, 2.f, &x, &y));
    assert(x == .75f && y == 3.f);
    assert(!sideflip_scroll_merge(0.f, 1.f, 0.f, -1.f, &x, &y));
    assert(!sideflip_scroll_merge(1.f, 0.f, 0.f, 1.f, &x, &y));
    assert(!sideflip_scroll_merge(0.f, 15.f, 0.f, 2.f, &x, &y));
    assert(sideflip_scroll_merge(0.f, -1.f, 0.f, -2.f, &x, &y));
    assert(y == -3.f);
    assert(sideflip_wheel_is_discrete(0.f, 1.f));
    assert(sideflip_wheel_is_discrete(0.f, -3.f));
    assert(!sideflip_wheel_is_discrete(0.f, .4f));
    assert(!sideflip_wheel_is_discrete(.1f, 1.f));
    assert(!sideflip_wheel_is_discrete(0.f, NAN));
    float tail = .3f, out = 0.f;
    unsigned step = 0;
    assert(sideflip_wheel_momentum_next(&tail, &step, &out) && out == .3f);
    float prior = out;
    while (sideflip_wheel_momentum_next(&tail, &step, &out)) {
        assert(out > 0.f && out < prior); prior = out;
    }
    assert(step <= 6);
    tail = -.3f; step = 0;
    assert(sideflip_wheel_momentum_next(&tail, &step, &out) && out < 0.f);
    tail = NAN; step = 0;
    assert(!sideflip_wheel_momentum_next(&tail, &step, &out));
    assert(sideflip_drag_same_direction(0, 0, 0, 10, 0, 20));
    assert(!sideflip_drag_same_direction(0, 0, 0, 10, 0, 5));
    assert(!sideflip_drag_same_direction(0, 0, 0, 10, 10, 10));
    assert(sideflip_drag_same_direction(INT32_MIN, 0, 0, 0, INT32_MAX, 0));
    assert(!sideflip_scroll_merge(NAN, 0.f, 1.f, 0.f, &x, &y));
    for (int a = -16; a <= 16; ++a) {
        for (int b = -16; b <= 16; ++b) {
            bool same_direction = (a == 0) == (b == 0) && (!a || (a > 0) == (b > 0));
            bool representable = a + b >= -16 && a + b <= 16;
            bool ok = sideflip_scroll_merge(0.f, (float) a, 0.f, (float) b, &x, &y);
            assert(ok == (same_direction && representable));
            if (ok) assert(x == 0.f && y == (float) (a + b));
        }
    }
    return 0;
}
