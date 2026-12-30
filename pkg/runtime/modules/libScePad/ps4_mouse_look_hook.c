// SPDX-License-Identifier: GPL-2.0-or-later
// Mouse look in The Last of Us Remastered 1.11 (see ps4_mouse_look.h). These run at the start of the game's
// functions, with the guest registers in ctx; unlike a shim they do not return from the function.
#include "ps4_mouse_look.h"
#include "recomp_runtime.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum {
    TLOU_CLOCK = 0x156a480,      // pointer to the game clock: +0x1c0 u32 frame
    TLOU_PLAYER_OF = 0x49c630,   // the player of a camera's player id, or NULL
    TLOU_PITCH_STEP = 0x754610,  // f32 step(curve, pitch, delta)
};
// Fields of the camera object.
enum {
    CAM_PLAYER = 0xf0,           // u32 player id
    CAM_BLEND = 0x134,           // f32 how much of the shown view this camera gives, 0..1
    CAM_FOV = 0x180,             // f32 degrees
    CAM_SHOWN_DIR = 0x1d0,       // f32[4], eases towards the wanted direction
    CAM_WANTED_DIR = 0x1e0,
    CAM_LOCK_FRAME = 0x1f4,      // u32 frame the lock was last set in, by the setter 0x2982a0
    CAM_YAW_LOCK = 0x1f8,        // u8: scripted moments, a pushed object
    CAM_LOCK_SPEED = 0x1fc,      // f32 how fast the camera follows: 4.0 or 4.5 while an object is pushed
    CAM_CURVE = 0x220,
    CAM_PITCH_COPY = 0x340,
    CAM_RECENTRE = 0x370,        // u8
    CAM_PITCH = 0x380,           // f32 0..1 on the vertical curve, whose half spans about 57 degrees
    CAM_INPUT_FRAME = 0x390,     // u32 frame of the last look input
    CAM_END = 0x3a0,
    AIM_CONTROLLER = 0x1d0,      // the aim camera's controller is at this offset of the camera
};

static uint64_t now_us(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000; }

static void *guest(GuestContext *ctx, uint64_t addr, size_t size) {
    return addr >= 0x1000 && addr < ctx->mem_size && size <= ctx->mem_size - addr ? ctx->mem_base + addr : NULL;
}

static float f32(const uint8_t *p) {
    float v;
    memcpy(&v, p, 4);
    return v;
}

static uint32_t frame_number(GuestContext *ctx) {
    uint64_t clock;
    memcpy(&clock, ctx->mem_base + TLOU_CLOCK, 8);
    const uint8_t *p = guest(ctx, clock, 0x1c4);
    uint32_t frame = 0;
    if (p) memcpy(&frame, p + 0x1c0, 4);
    return frame;
}

static float pitch_step(GuestContext *ctx, uint64_t curve, float pitch, float delta) {
    // recomp_shim_call_guest with float arguments and result
    uint64_t gprs[17];
    xmm_reg_t xmm[8];
    memcpy(gprs, &ctx->rax, sizeof(gprs));
    memcpy(xmm, ctx->xmm, sizeof(xmm));
    ctx->rsp = (ctx->rsp - 128) & ~(uint64_t)15;
    ctx->rdi = curve;
    memset(ctx->xmm, 0, sizeof(ctx->xmm[0]) * 2);
    memcpy(&ctx->xmm[0], &pitch, 4);
    memcpy(&ctx->xmm[1], &delta, 4);
    recomp_call_guest(ctx, TLOU_PITCH_STEP);
    float next;
    memcpy(&next, &ctx->xmm[0], 4);
    memcpy(&ctx->rax, gprs, sizeof(gprs));
    memcpy(ctx->xmm, xmm, sizeof(xmm));
    return next;
}

static bool debug(void) {
    static int on = -1;
    if (on < 0) on = getenv("PS4_MOUSE_LOOK_DEBUG") != NULL;
    return on;
}

static bool shown(const uint8_t *camera) { return f32(camera + CAM_BLEND) > 0.5f; }

// PS4_MOUSE_LOOK=0: the cameras do not take the mouse, it is the right stick everywhere.
static bool camera_takes_mouse(void) {
    static int on = -1;
    if (on < 0) {
        const char *env = getenv("PS4_MOUSE_LOOK");
        on = !env || strcmp(env, "0") != 0;
    }
    return on != 0;
}

// The player pushes a dumpster or a pallet: the game points the camera along the object every frame.
static bool pushing(const uint8_t *camera, uint32_t frame) {
    uint32_t set;
    memcpy(&set, camera + CAM_LOCK_FRAME, 4);
    const float speed = f32(camera + CAM_LOCK_SPEED);
    return frame - set <= 2 && (fabsf(speed - 4.0f) < 1e-3f || fabsf(speed - 4.5f) < 1e-3f);
}

static bool push(uint8_t *camera, float yaw, uint64_t now) {
    float wanted[4], direction[4];
    memcpy(wanted, camera + CAM_WANTED_DIR, sizeof(wanted));
    memcpy(direction, camera + CAM_SHOWN_DIR, sizeof(direction));
    if (!ps4_mouse_look_push(wanted, direction, yaw, now)) return false;
    memcpy(camera + CAM_WANTED_DIR, wanted, sizeof(wanted));
    memcpy(camera + CAM_SHOWN_DIR, direction, sizeof(direction));
    if (debug()) fprintf(stderr, "[mouse-look] pushing, heading %.1f\n", atan2f(wanted[0], wanted[2]) * 57.29578f);
    return true;
}

// Third-person camera input 0x297440(camera, stick).
void ps4_tlou_camera_input(GuestContext *ctx) {
    const uint64_t addr = ctx->rdi;
    uint8_t *camera = guest(ctx, addr, CAM_END);
    if (!camera) return;
    uint32_t player;
    memcpy(&player, camera + CAM_PLAYER, 4);
    if (!recomp_shim_call_guest(ctx, TLOU_PLAYER_OF, 0, player, 0, 0, 0)) return;
    const uint64_t now = now_us();
    const bool locked = camera[CAM_YAW_LOCK] != 0, on_screen = shown(camera);
    if (!locked && on_screen && camera_takes_mouse()) ps4_mouse_look_shown(now);
    const uint32_t frame = frame_number(ctx);
    if (debug() && on_screen && frame % 6 == 0) {
        fprintf(stderr, "[mouse-look] view frame %u heading %.2f curve %.4f boost %.2f locked %d\n", frame,
                atan2f(f32(camera + CAM_SHOWN_DIR), f32(camera + CAM_SHOWN_DIR + 8)) * 57.29578f, f32(camera + CAM_PITCH),
                ps4_mouse_stick_boost, locked);
    }
    float yaw = 0, pitch = 0;
    const bool took = ps4_mouse_look_take(addr, frame, now, &yaw, &pitch);
    if (!locked || !on_screen) {
        if (on_screen) ps4_mouse_look_push_end();
    } else if (!(pushing(camera, frame) && push(camera, took ? yaw : 0, now))) {
        ps4_mouse_look_yaw_locked(now);
    }
    if (!took) return;
    if (yaw != 0 && !locked) {
        // both the wanted and the shown direction: the camera follows at once
        static const float up[3] = {0, 1, 0};
        for (int at = CAM_SHOWN_DIR; at <= CAM_WANTED_DIR; at += CAM_WANTED_DIR - CAM_SHOWN_DIR) {
            float v[3];
            memcpy(v, camera + at, sizeof(v));
            if (!isfinite(v[0]) || !isfinite(v[1]) || !isfinite(v[2])) continue;
            ps4_mouse_look_turn(v, up, -yaw);
            memcpy(camera + at, v, sizeof(v));
        }
    }
    if (pitch != 0) {
        const float next = pitch_step(ctx, addr + CAM_CURVE, f32(camera + CAM_PITCH), pitch * 57.29578f / 57.0f);
        if (isfinite(next)) {
            memcpy(camera + CAM_PITCH, &next, 4);
            memcpy(camera + CAM_PITCH_COPY, &next, 4);
        }
    }
    // as after stick input: the camera does not recentre itself for a while
    memcpy(camera + CAM_INPUT_FRAME, &frame, 4);
    camera[CAM_RECENTRE] = 0;
    if (debug()) {
        fprintf(stderr, "[mouse-look] camera frame %u yaw %.4f pitch %.4f -> heading %.2f curve %.4f\n", frame, yaw, pitch,
                atan2f(f32(camera + CAM_WANTED_DIR), f32(camera + CAM_WANTED_DIR + 8)) * 57.29578f, f32(camera + CAM_PITCH));
    }
}

// Aim camera controller 0x56b6e0(out, controller, stick, direction, flag, up): turns the direction it starts from.
void ps4_tlou_aim_input(GuestContext *ctx) {
    const uint64_t addr = ctx->rsi;
    if (addr < AIM_CONTROLLER) return;
    const uint8_t *camera = guest(ctx, addr - AIM_CONTROLLER, CAM_END);
    float *direction = guest(ctx, ctx->rcx, 12);
    const float *up_in = guest(ctx, ctx->r9, 12);
    if (!camera || !direction) return;
    const uint64_t now = now_us();
    if (shown(camera) && camera_takes_mouse()) ps4_mouse_look_shown(now);
    const uint32_t frame = frame_number(ctx);
    float yaw, pitch, v[3], up[3] = {0, 1, 0};
    if (!ps4_mouse_look_take(addr, frame, now, &yaw, &pitch)) return;
    memcpy(v, direction, sizeof(v));
    if (up_in) memcpy(up, up_in, sizeof(up));
    if (!isfinite(v[0]) || !isfinite(v[1]) || !isfinite(v[2])) return;
    const float zoom = ps4_mouse_look_zoom(f32(camera + CAM_FOV));
    ps4_mouse_look_aim(v, up, yaw * zoom, pitch * zoom);
    memcpy(direction, v, sizeof(v));
    if (debug()) {
        fprintf(stderr, "[mouse-look] aim frame %u yaw %.4f pitch %.4f zoom %.2f shown %d -> %.3f %.3f %.3f\n", frame, yaw, pitch,
                zoom, shown(camera), v[0], v[1], v[2]);
    }
}
