#ifndef SIDEFLIP_SCROLL_H
#define SIDEFLIP_SCROLL_H
#include <stdbool.h>
#include <stdint.h>

// Merge only same-direction deltas that fit scrcpy's representable range.
// Opposite directions and overflow remain separate to preserve the gesture.
static inline bool
sideflip_scroll_merge(float old_x, float old_y, float new_x, float new_y,
                      float *merged_x, float *merged_y) {
    if ((old_x == 0) != (new_x == 0) || (old_y == 0) != (new_y == 0)) return false;
    if ((old_x != 0 && new_x != 0 && (old_x > 0) != (new_x > 0)) ||
        (old_y != 0 && new_y != 0 && (old_y > 0) != (new_y > 0))) {
        return false;
    }
    float x = old_x + new_x;
    float y = old_y + new_y;
    if (!(x >= -16 && x <= 16 && y >= -16 && y <= 16)) return false;
    *merged_x = x;
    *merged_y = y;
    return true;
}
// SDL wheel values for ordinary detented mouse wheels are integral. Fractional
// high-resolution trackpad events already include macOS momentum; do not add it twice.
static inline bool
sideflip_wheel_is_discrete(float horizontal, float vertical) {
    float magnitude = vertical < 0 ? -vertical : vertical;
    if (horizontal != 0 || !(magnitude >= .95f && magnitude <= 16.f)) return false;
    int integer = (int) (magnitude + .5f);
    float difference = magnitude - integer;
    if (difference < 0) difference = -difference;
    return difference < .02f;
}

// A short, bounded tail for discrete mouse-wheel input. Trackpad events are
// excluded above because macOS already sends their momentum.
static inline bool
sideflip_wheel_momentum_next(float *tail, unsigned *step, float *output) {
    if (*step >= 6 || !(*tail >= .02f || *tail <= -.02f)) return false;
    *output = *tail;
    *tail *= .55f;
    ++*step;
    return true;
}

// Only replace a queued drag sample when the next point keeps both axes'
// direction. Turns and reversals must remain visible to Android's gesture tracker.
static inline bool
sideflip_drag_same_direction(int32_t ax, int32_t ay, int32_t bx, int32_t by,
                             int32_t cx, int32_t cy) {
    int64_t x1 = (int64_t) bx - ax, x2 = (int64_t) cx - bx;
    int64_t y1 = (int64_t) by - ay, y2 = (int64_t) cy - by;
    if ((x1 == 0) != (x2 == 0) || (y1 == 0) != (y2 == 0)) return false;
    return !(x1 && x2 && ((x1 > 0) != (x2 > 0))) &&
           !(y1 && y2 && ((y1 > 0) != (y2 > 0)));
}
#endif
