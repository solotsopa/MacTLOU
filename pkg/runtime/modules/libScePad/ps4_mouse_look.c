// SPDX-License-Identifier: GPL-2.0-or-later
// See ps4_mouse_look.h; after runtime_mouselook.c, runtime_pad.c and gow3_mouse.cpp of tlou-remastered-pc.
#include "ps4_mouse_look.h"
#include "ps4_pad_map.h"
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#define RADIANS_PER_POINT 0.0015f
#define DEGREE 0.017453292f
#define TAKE_STALE_US 250000u   // movement no camera took for this long (menus, cutscenes) is dropped
#define SHOWN_US 60000u         // a camera not run for this long (a frame at 20 fps) and
#define SHOWN_READS 4u          // this many pad reads is not shown: one slow frame does not count
#define PUSH_US 100000u
#define CLICK_US 50000u         // a trackpad tap goes down and up at once: the game sees it this long
#define WHEEL_US 100000u
#define PAD_US 1500000u         // a controller's right stick has the camera for this long
#define MOTION_US 60000u        // the stick lets go this long after the last movement
#define STICK_GAIN 0.55f        // stick deflection (before the curve) per point per ms

volatile float ps4_mouse_stick_boost = 1.0f;

static pthread_mutex_t g_mutex = PTHREAD_MUTEX_INITIALIZER;
static int g_enabled = 1;
static bool g_captured, g_paused;
static int g_speed = 100;
static float g_dx, g_dy; // for the camera
static uint64_t g_played_us, g_taken_us, g_shown_us, g_locked_us;
static unsigned g_shown_reads = SHOWN_READS + 1;
static struct {
    bool any, valid;
    uint32_t frame;
    float yaw, pitch;
} g_frame;
static struct {
    uint64_t object;
    uint32_t frame;
} g_applied[8];
static unsigned g_applied_next;
static struct {
    bool held, pressed; // pressed: since the last pad read
    uint64_t until;
} g_buttons[PS4_LOOK_BUTTONS];
static struct {
    float dx, dy, vx, vy; // points; points per ms, smoothed
    uint64_t read_us, motion_us, pad_us, wheel_until;
    uint32_t wheel;
} g_stick;
static struct {
    bool active, pulling;
    float view[4], written[4], object; // object: the heading the game gave the camera, degrees
    float error;
    uint64_t us;
} g_push;

static int forced(void) {
    static int value = -2;
    if (value == -2) {
        const char *env = getenv("PS4_MOUSE_PAD");
        value = !env || !*env ? -1 : atoi(env) != 0;
    }
    return value;
}

bool ps4_mouse_look_locked(void) { return forced() >= 0; }
bool ps4_mouse_look_enabled(void) { return (forced() >= 0 ? forced() : __atomic_load_n(&g_enabled, __ATOMIC_RELAXED)) != 0; }
void ps4_mouse_look_set_enabled(bool on) { __atomic_store_n(&g_enabled, on, __ATOMIC_RELAXED); }

static bool recent(uint64_t then, uint64_t now, uint64_t limit) { return then && (now < then || now - then < limit); }

void ps4_mouse_look_set_captured(bool captured) {
    pthread_mutex_lock(&g_mutex);
    g_captured = captured;
    g_dx = g_dy = 0;
    memset(g_buttons, 0, sizeof(g_buttons));
    memset(&g_stick, 0, sizeof(g_stick));
    if (!captured) ps4_mouse_stick_boost = 1.0f;
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_motion(double dx, double dy, uint64_t now_us) {
    if (!isfinite(dx) || !isfinite(dy) || (dx == 0 && dy == 0)) return;
    pthread_mutex_lock(&g_mutex);
    if (g_captured) {
        g_stick.dx += (float)dx;
        g_stick.dy += (float)dy;
        g_stick.motion_us = now_us;
        if (!g_paused) {
            if (!recent(g_taken_us, now_us, TAKE_STALE_US)) g_dx = g_dy = 0;
            g_dx += (float)dx;
            g_dy += (float)dy;
        }
    }
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_button(Ps4LookButton button, bool down) {
    if ((unsigned)button >= PS4_LOOK_BUTTONS) return;
    pthread_mutex_lock(&g_mutex);
    if (g_captured) {
        if (down && !g_buttons[button].held) g_buttons[button].pressed = true;
        g_buttons[button].held = down;
    }
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_wheel(bool up, uint64_t now_us) {
    pthread_mutex_lock(&g_mutex);
    if (g_captured) {
        g_stick.wheel = up ? PS4_PADMAP_RIGHT : PS4_PADMAP_LEFT;
        g_stick.wheel_until = now_us + WHEEL_US;
    }
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_set_speed(int percent) {
    pthread_mutex_lock(&g_mutex);
    g_speed = percent < 10 ? 10 : percent > 400 ? 400 : percent;
    pthread_mutex_unlock(&g_mutex);
}

int ps4_mouse_look_speed(void) {
    pthread_mutex_lock(&g_mutex);
    const int speed = g_speed;
    pthread_mutex_unlock(&g_mutex);
    return speed;
}

static float wrap(float degrees) { return remainderf(degrees, 360.0f); }
static float heading(const float *v) { return atan2f(v[0], v[2]) / DEGREE; }

static uint8_t stick_byte(float v) { return (uint8_t)lrintf(128.0f + fmaxf(-1.0f, fminf(1.0f, v)) * 127.0f); }

// The hooks turn the camera now (true) or get nothing. What moved before a change went the other way.
static void hooks_have_it(bool direct) {
    if (g_paused == direct) g_dx = g_dy = 0;
    g_paused = !direct;
}

// Pushing an object with a free camera: while the left stick moves the player, the right stick turns the
// object until its front, or its back when the camera looks at it from there, lies along the camera.
static void steer_push(Ps4LookPad *pad) {
    const float x = ((float)pad->lx - 128) / 127.5f, y = ((float)pad->ly - 128) / 127.5f;
    if (hypotf(x, y) <= 0.3f) return;
    g_push.pulling = fabsf(g_push.error) > (g_push.pulling ? 75.0f : 105.0f);
    const float aim = g_push.pulling ? wrap(g_push.error + 180.0f) : g_push.error, angle = fabsf(aim);
    if (angle <= 2.0f) return;
    const float s = 0.25f + 0.75f * fminf(1.0f, (angle - 2.0f) / 23.0f);
    if (angle > 25.0f) ps4_mouse_stick_boost = fminf(3.0f, angle / 25.0f);
    pad->rx = stick_byte(aim > 0 ? -s : s); // a negative stick x raises the heading
    pad->ry = 128;
}

// The games turn at about (deflection past the dead zone)^1.5 of their full speed: this is the inverse, so
// the turn follows the mouse's speed.
static float curve(float v) { return v < 0.002f ? 0.0f : 0.15f + 0.85f * powf(v, 2.0f / 3.0f); }

static void sample_locked(Ps4LookPad *pad, uint64_t now) {
    static const uint32_t bits[PS4_LOOK_BUTTONS] = {PS4_PADMAP_R2, PS4_PADMAP_L2, PS4_PADMAP_R3};
    if (abs(pad->rx - 128) > 24 || abs(pad->ry - 128) > 24) g_stick.pad_us = now;
    for (int i = 0; i < PS4_LOOK_BUTTONS; i++) {
        if (g_buttons[i].pressed) g_buttons[i].until = now + CLICK_US;
        g_buttons[i].pressed = false;
        if (!g_buttons[i].held && now >= g_buttons[i].until) continue;
        pad->buttons |= bits[i];
        if (i == PS4_LOOK_LEFT) pad->r2 = 255;
        if (i == PS4_LOOK_RIGHT) pad->l2 = 255;
    }
    if (now < g_stick.wheel_until) pad->buttons |= g_stick.wheel;

    float dt = recent(g_stick.read_us, now, 50000) && now > g_stick.read_us ? (float)(now - g_stick.read_us) / 1000.0f : 50.0f;
    if (!g_stick.read_us) dt = 16.0f;
    if (dt < 1.0f) dt = 1.0f;
    g_stick.read_us = now;
    const float blend = dt / (dt + 25.0f);
    g_stick.vx += (g_stick.dx / dt - g_stick.vx) * blend;
    g_stick.vy += (g_stick.dy / dt - g_stick.vy) * blend;
    g_stick.dx = g_stick.dy = 0;
    if (g_shown_reads <= SHOWN_READS) g_shown_reads++;

    if (recent(g_push.us, now, PUSH_US)) {
        hooks_have_it(true);
        g_stick.vx = g_stick.vy = 0;
        steer_push(pad);
        return;
    }
    // A hooked camera that is shown takes the mouse, also at the start of aiming: until the aim camera is
    // shown the other one is, and both turn.
    const bool locked = recent(g_locked_us, now, PUSH_US);
    const bool direct = !locked && (recent(g_shown_us, now, SHOWN_US) || g_shown_reads <= SHOWN_READS);
    hooks_have_it(direct);
    if (direct || !recent(g_stick.motion_us, now, MOTION_US)) {
        g_stick.vx = g_stick.vy = 0;
        return;
    }
    const float gain = STICK_GAIN * (float)g_speed / 100.0f;
    const float vx = g_stick.vx * gain, vy = g_stick.vy * gain, speed = hypotf(vx, vy);
    // An object steered by the stick turns at most 33 degrees/s at the full stick: more there.
    const float out = curve(speed) * (locked ? 4.0f : 1.0f);
    if (out == 0) return;
    if (out > 1.0f) ps4_mouse_stick_boost = fminf(out, 50.0f);
    pad->rx = stick_byte(vx / speed * fminf(out, 1.0f));
    pad->ry = stick_byte(vy / speed * fminf(out, 1.0f));
}

void ps4_mouse_look_pad(Ps4LookPad *pad, uint64_t now_us) {
    pthread_mutex_lock(&g_mutex);
    ps4_mouse_stick_boost = 1.0f;
    if (g_captured) sample_locked(pad, now_us);
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_shown(uint64_t now_us) {
    pthread_mutex_lock(&g_mutex);
    g_shown_us = now_us;
    g_shown_reads = 0;
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_yaw_locked(uint64_t now_us) {
    pthread_mutex_lock(&g_mutex);
    g_locked_us = now_us;
    pthread_mutex_unlock(&g_mutex);
}

void ps4_mouse_look_push_end(void) {
    pthread_mutex_lock(&g_mutex);
    g_push.active = false;
    pthread_mutex_unlock(&g_mutex);
}

bool ps4_mouse_look_push(float wanted[4], float shown[4], float yaw, uint64_t now_us) {
    if (!isfinite(wanted[0]) || !isfinite(wanted[2]) || !isfinite(shown[0]) || !isfinite(shown[2])) return false;
    pthread_mutex_lock(&g_mutex);
    const bool allowed = g_captured && !recent(g_stick.pad_us, now_us, PAD_US);
    if (!allowed) {
        g_push.active = false;
    } else {
        if (!g_push.active) { // from the shown camera, so nothing jumps
            const float h = atan2f(shown[0], shown[2]);
            g_push.view[0] = sinf(h);
            g_push.view[2] = cosf(h);
            g_push.object = heading(wanted);
            g_push.active = true;
            g_push.pulling = false;
        } else if (memcmp(wanted, g_push.written, sizeof(g_push.written))) {
            g_push.object = heading(wanted); // the game set it again since the last frame
        }
        static const float up[3] = {0, 1, 0};
        if (yaw != 0) ps4_mouse_look_turn(g_push.view, up, -yaw);
        wanted[0] = shown[0] = g_push.view[0];
        wanted[2] = shown[2] = g_push.view[2];
        memcpy(g_push.written, wanted, sizeof(g_push.written));
        g_push.error = wrap(heading(g_push.view) - g_push.object);
        g_push.us = now_us;
    }
    pthread_mutex_unlock(&g_mutex);
    return allowed;
}

bool ps4_mouse_look_take(uint64_t object, uint32_t frame, uint64_t now_us, float *yaw, float *pitch) {
    pthread_mutex_lock(&g_mutex);
    if (!g_frame.any || g_frame.frame != frame) {
        const bool fresh = recent(g_taken_us, now_us, TAKE_STALE_US);
        const float scale = RADIANS_PER_POINT * (float)g_speed / 100.0f;
        if (g_frame.any && recent(g_shown_us, now_us, PUSH_US)) g_played_us = now_us;
        g_frame.any = true;
        g_frame.frame = frame;
        g_frame.valid = g_captured && !g_paused && fresh && (g_dx != 0 || g_dy != 0);
        g_frame.yaw = g_dx * scale;
        g_frame.pitch = g_dy * scale;
        g_dx = g_dy = 0;
        g_taken_us = now_us;
    }
    bool first = true;
    unsigned slot = 0;
    const unsigned n = sizeof(g_applied) / sizeof(g_applied[0]);
    while (slot < n && g_applied[slot].object != object) slot++;
    if (slot < n) {
        first = g_applied[slot].frame != frame;
    } else {
        slot = g_applied_next;
        g_applied_next = (g_applied_next + 1) % n;
    }
    g_applied[slot].object = object;
    g_applied[slot].frame = frame;
    *yaw = g_frame.yaw;
    *pitch = g_frame.pitch;
    const bool valid = g_frame.valid && first;
    pthread_mutex_unlock(&g_mutex);
    return valid;
}

uint64_t ps4_mouse_look_played(void) {
    pthread_mutex_lock(&g_mutex);
    const uint64_t at = g_played_us;
    pthread_mutex_unlock(&g_mutex);
    return at;
}

static float dot(const float *a, const float *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }

void ps4_mouse_look_turn(float v[3], const float k[3], float angle) {
    const float c = cosf(angle), s = sinf(angle), d = dot(k, v) * (1.0f - c);
    const float x = v[0], y = v[1], z = v[2];
    v[0] = x * c + (k[1] * z - k[2] * y) * s + k[0] * d;
    v[1] = y * c + (k[2] * x - k[0] * z) * s + k[1] * d;
    v[2] = z * c + (k[0] * y - k[1] * x) * s + k[2] * d;
}

void ps4_mouse_look_aim(float direction[3], const float up_in[3], float yaw, float pitch) {
    float up[3] = {0, 1, 0};
    const float n = sqrtf(dot(up_in, up_in));
    if (n > 0.5f && n < 2.0f) { // false for NaN
        for (int i = 0; i < 3; i++) up[i] = up_in[i] / n;
    }
    ps4_mouse_look_turn(direction, up, -yaw);
    if (pitch == 0) return;
    const float length = sqrtf(dot(direction, direction)), along = dot(direction, up);
    float flat[3];
    for (int i = 0; i < 3; i++) flat[i] = direction[i] - up[i] * along;
    const float flat_length = sqrtf(dot(flat, flat));
    if (!(flat_length > 1e-4f && length > 1e-4f)) return;
    const float limit = 80.0f * DEGREE, now = atan2f(along, flat_length);
    float elevation = now - pitch;
    // a direction the game itself put past the limit may come back, not go further
    if (elevation > limit) elevation = fmaxf(limit, fminf(now, elevation));
    if (elevation < -limit) elevation = fminf(-limit, fmaxf(now, elevation));
    const float f = length * cosf(elevation) / flat_length, u = length * sinf(elevation);
    for (int i = 0; i < 3; i++) direction[i] = flat[i] * f + up[i] * u;
}

float ps4_mouse_look_zoom(float fov) {
    if (!(fov > 1.0f && fov < 170.0f)) return 1.0f;
    float zoom = tanf(fov * 0.5f * DEGREE) / tanf(30.0f * DEGREE);
    zoom = zoom < 0.02f ? 0.02f : zoom > 2.0f ? 2.0f : zoom;
    return fov < 45.0f ? zoom * 0.4f : zoom; // a scope
}
