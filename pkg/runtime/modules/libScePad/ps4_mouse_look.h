// SPDX-License-Identifier: GPL-2.0-or-later
// Mouse controls: the mouse turns a game's own camera by its movement, without a virtual right stick (no dead
// zone, stick curve or turn speed limit). The emitter calls the hooks in ps4_mouse_look_hook.c at the start
// of the camera input functions of the games it knows (pkg/emitter/game_hooks.go). Where no hooked camera is
// shown (climbing, cutscenes, other games) the mouse is the right stick; its buttons are pad buttons.
// The method, the stick curve and the addresses and camera fields for The Last of Us Remastered 1.11 are from
// https://github.com/ravencaio/tlou-remastered-pc (gow3_pc/src/runtime_mouselook.c and runtime_pad.c,
// gow3_pc/gpu/shim/gow3_mouse.cpp; GPL-2.0-or-later).
#ifndef PS4_MOUSE_LOOK_H
#define PS4_MOUSE_LOOK_H

#include <stdbool.h>
#include <stdint.h>

// The setting (on by default); PS4_MOUSE_PAD=0|1 overrides and locks it.
bool ps4_mouse_look_enabled(void);
bool ps4_mouse_look_locked(void);
void ps4_mouse_look_set_enabled(bool on);

// Host side. Input counts while the mouse is captured; a change of the capture lets go of every button.
typedef enum { PS4_LOOK_LEFT, PS4_LOOK_RIGHT, PS4_LOOK_MIDDLE, PS4_LOOK_BUTTONS } Ps4LookButton; // R2, L2, R3
void ps4_mouse_look_set_captured(bool captured);
void ps4_mouse_look_motion(double dx, double dy, uint64_t now_us);
void ps4_mouse_look_button(Ps4LookButton button, bool down);
void ps4_mouse_look_wheel(bool up, uint64_t now_us); // D-pad right / left
void ps4_mouse_look_set_speed(int percent); // 100: about 0.086 degrees per point of mouse movement
int ps4_mouse_look_speed(void);

// Pad side, at each pad read, with the state of the keys and the controller: adds the mouse.
typedef struct {
    uint32_t buttons;
    uint8_t lx, ly, rx, ry, l2, r2;
} Ps4LookPad;
void ps4_mouse_look_pad(Ps4LookPad *pad, uint64_t now_us);
// What the game multiplies its right stick by (emitted code reads it, pkg/emitter/game_hooks.go): more than 1
// while the mouse asks for more than the full stick.
extern volatile float ps4_mouse_stick_boost;

// Camera side.
void ps4_mouse_look_shown(uint64_t now_us); // a hooked camera that is on screen ran
// The movement of this game frame, in radians. Cameras that run in the same frame get the same one, each
// object once. False: none for this object now.
bool ps4_mouse_look_take(uint64_t object, uint32_t frame, uint64_t now_us, float *yaw, float *pitch);
// When a hooked camera that is on screen last ran in a new game frame: not in menus and pauses. 0: never.
uint64_t ps4_mouse_look_played(void);
// The shown camera's yaw is locked by the game: the right stick steers a pushed object or does nothing.
void ps4_mouse_look_yaw_locked(uint64_t now_us);
// Pushing a dumpster or a pallet: the camera stays free and the pad side steers the object to where it looks.
// Turns the game's wanted and shown directions (each frame). False: not now, a controller is in use.
bool ps4_mouse_look_push(float wanted[4], float shown[4], float yaw, uint64_t now_us);
void ps4_mouse_look_push_end(void);

void ps4_mouse_look_turn(float v[3], const float axis[3], float angle); // about a unit axis
// Turns an aim direction about `up`: yaw to the right, pitch down, at most 80 degrees from level.
void ps4_mouse_look_aim(float direction[3], const float up[3], float yaw, float pitch);
float ps4_mouse_look_zoom(float fov_degrees); // slower turns through a scope; 1 at the normal aiming view

#endif
