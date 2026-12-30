// SPDX-License-Identifier: GPL-2.0-or-later
#include "ps4_mouse_look.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

#define NEAR(a, b) assert(fabsf((a) - (b)) < 1e-4f)
#define MS 1000u

static float yaw, pitch;

// Each movement turns the camera once per frame, whatever the number of cameras and calls.
static void frames(void) {
    uint64_t t = 1000 * MS;
    ps4_mouse_look_set_captured(true);
    ps4_mouse_look_take(1, 900, t - 900 * MS, &yaw, &pitch);
    ps4_mouse_look_take(1, 901, t - 890 * MS, &yaw, &pitch);
    assert(ps4_mouse_look_played() == 0); // a camera behind a menu
    ps4_mouse_look_shown(t);
    assert(!ps4_mouse_look_take(1, 1, t, &yaw, &pitch)); // nothing moved
    assert(ps4_mouse_look_played() == t);
    ps4_mouse_look_shown(t + MS);
    ps4_mouse_look_take(1, 1, t + MS, &yaw, &pitch);
    assert(ps4_mouse_look_played() == t); // paused: the game's frame stands still
    ps4_mouse_look_motion(10, -4, t + 2 * MS);
    ps4_mouse_look_motion(10, -4, t + 3 * MS);
    assert(ps4_mouse_look_take(1, 2, t + 16 * MS, &yaw, &pitch));
    NEAR(yaw, .03f);
    NEAR(pitch, -.012f);
    assert(!ps4_mouse_look_take(1, 2, t + 16 * MS, &yaw, &pitch)); // same object, same frame
    assert(ps4_mouse_look_take(2, 2, t + 16 * MS, &yaw, &pitch));
    NEAR(yaw, .03f);
    assert(!ps4_mouse_look_take(1, 3, t + 32 * MS, &yaw, &pitch));
    // motion stamped just before the camera read it is kept
    ps4_mouse_look_motion(5, 0, t + 31 * MS);
    assert(ps4_mouse_look_take(1, 4, t + 48 * MS, &yaw, &pitch));
    ps4_mouse_look_set_speed(200);
    ps4_mouse_look_motion(10, 0, t + 50 * MS);
    assert(ps4_mouse_look_take(1, 5, t + 64 * MS, &yaw, &pitch));
    NEAR(yaw, .03f);
    ps4_mouse_look_set_speed(100);
    // no camera for a while: that movement is dropped
    ps4_mouse_look_motion(500, 0, t + 70 * MS);
    assert(!ps4_mouse_look_take(1, 6, t + 900 * MS, &yaw, &pitch));
    ps4_mouse_look_motion(NAN, INFINITY, t + 901 * MS);
    assert(!ps4_mouse_look_take(1, 7, t + 916 * MS, &yaw, &pitch));
}

static Ps4LookPad Pad(uint64_t t) {
    Ps4LookPad pad = {.lx = 128, .ly = 128, .rx = 128, .ry = 128};
    ps4_mouse_look_pad(&pad, t);
    return pad;
}

// Either the camera or the stick gets the movement, never both.
static void handover(void) {
    uint64_t t = 1000 * MS;
    ps4_mouse_look_motion(9, 9, t);
    assert(Pad(t).rx == 128); // not captured
    ps4_mouse_look_set_captured(true);
    ps4_mouse_look_take(1, 1, t, &yaw, &pitch);
    Pad(t);
    ps4_mouse_look_motion(9, 0, t + MS);
    assert(Pad(t + 10 * MS).rx > 140); // no camera seen
    assert(!ps4_mouse_look_take(1, 2, t + 16 * MS, &yaw, &pitch));
    ps4_mouse_look_shown(t + 16 * MS);
    ps4_mouse_look_motion(9, 9, t + 18 * MS);
    assert(Pad(t + 20 * MS).rx == 128);
    ps4_mouse_look_motion(9, 0, t + 31 * MS);
    assert(Pad(t + 31 * MS).rx == 128);
    assert(ps4_mouse_look_take(1, 3, t + 32 * MS, &yaw, &pitch));
    // one slow frame: few pad reads, the camera keeps the mouse and what it moved
    ps4_mouse_look_shown(t + 32 * MS);
    ps4_mouse_look_motion(10, 0, t + 100 * MS);
    assert(Pad(t + 200 * MS).rx == 128);
    assert(ps4_mouse_look_take(1, 4, t + 201 * MS, &yaw, &pitch));
    NEAR(yaw, .015f);
    // a cutscene: the pad is read, no camera runs
    for (int i = 1; i <= 10; i++) {
        ps4_mouse_look_motion(9, 0, t + (201 + i * 10) * MS);
        assert((Pad(t + (201 + i * 10) * MS).rx == 128) == (i < 4));
    }
    assert(!ps4_mouse_look_take(1, 5, t + 302 * MS, &yaw, &pitch));
    ps4_mouse_look_set_captured(false);
    ps4_mouse_look_motion(9, 0, t + 303 * MS);
    assert(Pad(t + 303 * MS).rx == 128);
}

// The stick follows the mouse's speed, past the full stick through the boost, and stops with the mouse.
static void stick(void) {
    uint64_t t = 1000 * MS;
    ps4_mouse_look_set_captured(true);
    float last = 0;
    for (int points = 1; points <= 256; points *= 4) {
        Ps4LookPad pad = {0};
        for (int i = 0; i < 30; i++) {
            t += 10 * MS;
            ps4_mouse_look_motion(0, -points, t);
            pad = Pad(t);
        }
        const float turn = (float)(128 - pad.ry) / 127 * ps4_mouse_stick_boost;
        assert(pad.rx == 128 && turn > last + .05f);
        last = turn;
    }
    assert(last > 3 && Pad(t + 30 * MS).ry == 1);
    assert(Pad(t + 70 * MS).ry == 128 && ps4_mouse_stick_boost == 1);
    // with a camera locked by the game too
    ps4_mouse_look_shown(t + 200 * MS);
    ps4_mouse_look_yaw_locked(t + 201 * MS);
    ps4_mouse_look_motion(20, 0, t + 205 * MS);
    assert(Pad(t + 205 * MS).rx > 200);
}

static void buttons(void) {
    uint64_t t = 1000 * MS;
    ps4_mouse_look_button(PS4_LOOK_LEFT, true);
    assert(Pad(t).buttons == 0);
    ps4_mouse_look_set_captured(true);
    assert(Pad(t).buttons == 0);
    ps4_mouse_look_button(PS4_LOOK_LEFT, true); // a tap: down and up between two reads
    ps4_mouse_look_button(PS4_LOOK_LEFT, false);
    Ps4LookPad pad = Pad(t += 10 * MS);
    assert(pad.buttons == 0x200 && pad.r2 == 255 && pad.l2 == 0);
    assert(Pad(t + 40 * MS).r2 == 255 && Pad(t + 51 * MS).r2 == 0);
    t += 100 * MS;
    ps4_mouse_look_button(PS4_LOOK_RIGHT, true);
    ps4_mouse_look_button(PS4_LOOK_MIDDLE, true);
    assert(Pad(t).buttons == 0x104 && Pad(t + 900 * MS).l2 == 255);
    ps4_mouse_look_wheel(true, t += 1000 * MS);
    assert(Pad(t).buttons == 0x124);
    ps4_mouse_look_wheel(false, t);
    assert(Pad(t).buttons == 0x184 && Pad(t + 100 * MS).buttons == 0x104);
    ps4_mouse_look_set_captured(false);
    ps4_mouse_look_set_captured(true);
    assert(Pad(t).buttons == 0);
}

// A pushed object turns to where the free camera looks, by its front or its back.
static void push(void) {
    uint64_t t = 1000 * MS;
    float wanted[4] = {0, 0, 1}, shown[4] = {0, 0, 1};
    assert(!ps4_mouse_look_push(wanted, shown, 0, t)); // not captured
    ps4_mouse_look_set_captured(true);
    assert(ps4_mouse_look_push(wanted, shown, .5f, t));
    NEAR(wanted[0], sinf(-.5f));
    NEAR(shown[2], cosf(.5f));
    Ps4LookPad forward = {.lx = 128, .ly = 0, .rx = 128, .ry = 128}, pad = forward;
    ps4_mouse_look_pad(&pad, t);
    assert(pad.rx == 255 && ps4_mouse_stick_boost > 1); // the camera is to the right (lower heading)
    assert(Pad(t).rx == 128); // standing still
    // the game turns the object to there
    wanted[0] = sinf(-.5f), wanted[2] = cosf(.5f), wanted[3] = 1;
    assert(ps4_mouse_look_push(wanted, shown, 0, t + 16 * MS));
    pad = forward;
    ps4_mouse_look_pad(&pad, t + 16 * MS);
    assert(pad.rx == 128);
    // behind it: nothing to turn either, the player pulls
    assert(ps4_mouse_look_push(wanted, shown, 3.1415927f, t + 32 * MS));
    pad = forward;
    ps4_mouse_look_pad(&pad, t + 32 * MS);
    assert(pad.rx == 128);
    // a controller's right stick steers it itself
    pad.rx = 255;
    ps4_mouse_look_pad(&pad, t + 40 * MS);
    assert(!ps4_mouse_look_push(wanted, shown, 0, t + 48 * MS));
}

static void turns(void) {
    const float up[3] = {0, 1, 0}, bad[3] = {0, 0, 0}, deg = (float)M_PI / 180;
    float v[3] = {0, 0, -1}; // forward -z: right is +x
    ps4_mouse_look_aim(v, up, 90 * deg, 0);
    NEAR(v[0], 1); NEAR(v[1], 0); NEAR(v[2], 0);
    ps4_mouse_look_aim(v, bad, 0, 30 * deg); // mouse down looks down; a bad up vector means +y
    NEAR(v[1], -.5f);
    NEAR(sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]), 1);
    ps4_mouse_look_aim(v, up, 0, 3);
    NEAR(v[1], -sinf(80 * deg));
    ps4_mouse_look_aim(v, up, 0, -6);
    NEAR(v[1], sinf(80 * deg));
    float steep[3] = {cosf(85 * deg), sinf(85 * deg), 0};
    ps4_mouse_look_aim(steep, up, 0, -1); // already past the limit: no jump back, no further
    NEAR(steep[1], sinf(85 * deg));
    ps4_mouse_look_aim(steep, up, 0, 45 * deg);
    NEAR(steep[1], sinf(40 * deg));
    float two[3] = {0, 0, -2};
    ps4_mouse_look_aim(two, up, 0, 20 * deg);
    NEAR(sqrtf(two[1] * two[1] + two[2] * two[2]), 2);
    NEAR(ps4_mouse_look_zoom(60), 1);
    assert(ps4_mouse_look_zoom(20) < .2f && ps4_mouse_look_zoom(50) < 1);
    NEAR(ps4_mouse_look_zoom(NAN), 1);
}

int main(int argc, char **argv) {
    assert(argc == 2);
    if (!strcmp(argv[1], "frames")) frames();
    else if (!strcmp(argv[1], "handover")) handover();
    else if (!strcmp(argv[1], "stick")) stick();
    else if (!strcmp(argv[1], "buttons")) buttons();
    else if (!strcmp(argv[1], "push")) push();
    else if (!strcmp(argv[1], "turns")) turns();
    else return 2;
    printf("PASS %s\n", argv[1]);
    return 0;
}
