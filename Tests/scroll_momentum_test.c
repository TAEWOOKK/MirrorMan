// Build against the patched scrcpy sources; no phone or network is required.
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <SDL3/SDL.h>
#include "input_manager.c"

static unsigned received;
static float previous;
static bool strict_decay = true;
struct sc_point sc_screen_convert_window_to_frame_coords(struct sc_screen *screen, float x, float y) {
    (void) screen;
    return (struct sc_point) {(int32_t) x, (int32_t) y};
}
static void capture_scroll(struct sc_mouse_processor *mp,
                           const struct sc_mouse_scroll_event *event) {
    (void) mp;
    assert(event->hscroll == 0.f);
    assert(event->vscroll > 0.f);
    if (strict_decay && received) assert(event->vscroll < previous);
    previous = event->vscroll;
    ++received;
}
int main(void) {
    assert(SDL_Init(0));
    char path[] = "/tmp/mirrorman-scroll-momentum-XXXXXX";
    int fd = mkstemp(path); assert(fd >= 0);
    FILE *file = fdopen(fd, "w"); assert(file);
    fputs("1.0 1", file); fclose(file);
    assert(!setenv("SIDEFLIP_SCROLL_FILE", path, 1));
    struct sc_mouse_processor_ops ops = {.process_mouse_scroll = capture_scroll};
    struct sc_mouse_processor processor = {.ops = &ops};
    struct sc_screen screen = {0};
    struct sc_input_manager im = {0};
    im.mp = &processor; im.screen = &screen;
    im.sideflip_scroll_timer = 0x7fffffff;
    im.sideflip_scroll_tail = .3f;
    SDL_GetMouseState(&im.sideflip_scroll_mouse_x, &im.sideflip_scroll_mouse_y);
    SDL_Delay(60);
    for (int i = 0; i < 10 && im.sideflip_scroll_timer; ++i) sideflip_scroll_tick(&im);
    assert(received > 0 && received <= 6 && !im.sideflip_scroll_timer);
    unsigned previous_received = received;
    file = fopen(path, "w"); assert(file); fputs("1.0 0", file); fclose(file);
    im.sideflip_scroll_timer = 0x7fffffff; im.sideflip_scroll_tail = .3f; im.sideflip_scroll_step = 0;
    sideflip_scroll_tick(&im);
    assert(!im.sideflip_scroll_timer && received == previous_received);
    strict_decay = false;
    received = 0;
    processor.relative_mode = true;
    file = fopen(path, "w"); assert(file); fputs("2.0 1", file); fclose(file);
    SDL_MouseWheelEvent wheel = {0};
    wheel.y = 1.f;
    sc_input_manager_process_mouse_wheel(&im, &wheel);
    assert(received == 1 && previous == 2.f && im.sideflip_scroll_timer);
    wheel.y = .2f;
    sc_input_manager_process_mouse_wheel(&im, &wheel);
    assert(received == 2 && previous > .39f && previous < .41f && !im.sideflip_scroll_timer);
    file = fopen(path, "w"); assert(file); fputs("1.0 0", file); fclose(file);
    wheel.y = 1.f;
    sc_input_manager_process_mouse_wheel(&im, &wheel);
    assert(received == 3 && previous == 1.f && !im.sideflip_scroll_timer);
    remove(path); unsetenv("SIDEFLIP_SCROLL_FILE"); SDL_Quit();
    return 0;
}
