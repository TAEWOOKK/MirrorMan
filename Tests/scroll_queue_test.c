#include <assert.h>
#include <stdlib.h>
#include "controller.h"
void sc_mutex_lock(sc_mutex *m) {(void)m;}
void sc_mutex_unlock(sc_mutex *m) {(void)m;}
void sc_cond_signal(sc_cond *c) {(void)c;}
static struct sc_control_msg move(int y) {
    struct sc_control_msg m = {.type=SC_CONTROL_MSG_TYPE_INJECT_TOUCH_EVENT};
    m.inject_touch_event.action = AMOTION_EVENT_ACTION_MOVE;
    m.inject_touch_event.pointer_id = 7;
    m.inject_touch_event.position.screen_size.width = 100;
    m.inject_touch_event.position.screen_size.height = 200;
    m.inject_touch_event.position.point.y = y;
    return m;
}
int main(void) {
    setenv("SIDEFLIP_SCROLL_FILE", "test", 1);
    struct sc_controller c = {0};
    c.queue.cap=128; c.queue.data=calloc(c.queue.cap,sizeof(*c.queue.data)); assert(c.queue.data);
    c.queue.size=16; c.queue.data[14]=move(0); c.queue.data[15]=move(10);
    struct sc_control_msg m=move(20); assert(sc_controller_push_msg(&c,&m));
    assert(c.queue.size==16 && c.queue.data[15].inject_touch_event.position.point.y==20);
    m=move(15); assert(sc_controller_push_msg(&c,&m)); assert(c.queue.size==17);
    c.queue.size=16; c.queue.data[14]=move(0); c.queue.data[15]=move(10);
    for (int y=20; y<=1010; y+=10) {
        m=move(y); assert(sc_controller_push_msg(&c,&m));
    }
    assert(c.queue.size==16 && c.queue.data[15].inject_touch_event.position.point.y==1010);
    unsetenv("SIDEFLIP_SCROLL_FILE");
    c.queue.size=16; c.queue.data[14]=move(0); c.queue.data[15]=move(10);
    int dropped=0;
    for (int y=20; y<=1010; y+=10) {
        m=move(y); if (!sc_controller_push_msg(&c,&m)) ++dropped;
    }
    assert(dropped>0 && c.queue.size==60);
    setenv("SIDEFLIP_SCROLL_FILE", "test", 1);
    c.queue.size=17;
    m=move(25); m.inject_touch_event.pointer_id=8;
    assert(sc_controller_push_msg(&c,&m)); assert(c.queue.size==18);
    c.queue.size=4;
    struct sc_control_msg scroll={.type=SC_CONTROL_MSG_TYPE_INJECT_SCROLL_EVENT};
    scroll.inject_scroll_event.vscroll=0.5f;
    scroll.inject_scroll_event.position.screen_size.width=100;
    scroll.inject_scroll_event.position.screen_size.height=200;
    c.queue.data[3]=scroll;
    assert(sc_controller_push_msg(&c,&scroll));
    assert(c.queue.size==4 && c.queue.data[3].inject_scroll_event.vscroll==1.f);
    scroll.inject_scroll_event.vscroll=-0.5f;
    assert(sc_controller_push_msg(&c,&scroll)); assert(c.queue.size==5);
    c.queue.size=60;
    m.type=SC_CONTROL_MSG_TYPE_INJECT_TOUCH_EVENT; m.inject_touch_event.action=AMOTION_EVENT_ACTION_DOWN;
    assert(sc_controller_push_msg(&c,&m)); assert(c.queue.size==61);
    m.inject_touch_event.action=AMOTION_EVENT_ACTION_UP;
    assert(sc_controller_push_msg(&c,&m)); assert(c.queue.size==62);
    assert(c.queue.data[60].inject_touch_event.action==AMOTION_EVENT_ACTION_DOWN);
    assert(c.queue.data[61].inject_touch_event.action==AMOTION_EVENT_ACTION_UP);
    free(c.queue.data); return 0;
}
