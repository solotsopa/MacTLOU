// SPDX-License-Identifier: GPL-2.0-or-later
// 16:10 picture for games whose engine keeps the display's shape in a variable. The game still renders its own
// buffer size (1920x1080), but for a 16:10 display: the camera sees more at the top and bottom, and the window
// shows the buffer at 16:10 (ps4_metal_screen.m). Nothing is changed in games that are not in the table.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#ifdef __cplusplus
extern "C" {
#endif

// Looks for a known game in its guest image file (guest_image.bin; NULL: none); true when it can draw at 16:10.
// Call it before the guest runs.
bool ps4_aspect_detect(FILE *image);
bool ps4_aspect_supported(void); // the result of the last ps4_aspect_detect

// Chooses 16:10 (needs a detected game; ignored otherwise) or the game's 16:9.
void ps4_aspect_choose(bool wide_16_10);
bool ps4_aspect_is_16_10(void);

// Writes the chosen shape into the game's display variables. Called when the game opens the video output: its
// static initializers, which set them to 16:9, have run by then. Returns whether it wrote.
bool ps4_aspect_apply(uint8_t *mem, size_t mem_size);

#ifdef __cplusplus
}
#endif
