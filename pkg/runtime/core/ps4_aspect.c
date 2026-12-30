// SPDX-License-Identifier: GPL-2.0-or-later
#include "ps4_aspect.h"
#include <math.h>
#include <string.h>

// The engine's display variables, as offsets from `display`: u32 width, u32 height, f32 pixel aspect
// (height * aspect / width), f32 aspect. `code` is the start of the static initializer that sets them.
enum { DISPLAY_WIDTH = 0x8, DISPLAY_HEIGHT = 0xc, DISPLAY_PIXEL_ASPECT = 0x10, DISPLAY_ASPECT = 0x18 };

typedef struct {
    uint32_t init;
    uint8_t code[47];
    uint32_t display;
} AspectGame;

static const AspectGame kGames[] = {
    // The Last of Us Remastered 1.11 (CUSA00556)
    {0xab08f0,
     {
      0x48, 0x8d, 0x05, 0x29, 0xef, 0xce, 0x00, 0xc5, 0xf8, 0x10, 0x0d, 0x31, 0xb6, 0x6b, 0x00, 0xc5,
      0xf8, 0x57, 0xc0, 0xc7, 0x00, 0x00, 0x00, 0x00, 0x00, 0xc6, 0x40, 0x05, 0x00, 0xc6, 0x40, 0x04,
      0x00, 0xc7, 0x40, 0x14, 0x00, 0x00, 0x00, 0x00, 0xc7, 0x40, 0x18, 0x39, 0x8e, 0xe3, 0x3f},
     0x179f820},
};

static const AspectGame *g_game;
static bool g_wide;

bool ps4_aspect_detect(FILE *image) {
    g_game = NULL;
    for (size_t i = 0; image && i < sizeof(kGames) / sizeof(kGames[0]); i++) {
        const AspectGame *g = &kGames[i];
        uint8_t code[sizeof(g->code)];
        if (fseek(image, (long)g->init, SEEK_SET) != 0 || fread(code, 1, sizeof(code), image) != sizeof(code)) continue;
        if (memcmp(code, g->code, sizeof(code)) == 0) g_game = g;
    }
    return g_game != NULL;
}

bool ps4_aspect_supported(void) { return g_game != NULL; }

void ps4_aspect_choose(bool wide_16_10) { g_wide = wide_16_10; }

bool ps4_aspect_is_16_10(void) { return g_wide && g_game; }

bool ps4_aspect_apply(uint8_t *mem, size_t mem_size) {
    if (!ps4_aspect_is_16_10() || !mem || g_game->display + DISPLAY_ASPECT + 4 > mem_size) return false;
    uint8_t *d = mem + g_game->display;
    uint32_t w, h;
    float aspect;
    memcpy(&w, d + DISPLAY_WIDTH, 4);
    memcpy(&h, d + DISPLAY_HEIGHT, 4);
    memcpy(&aspect, d + DISPLAY_ASPECT, 4);
    if (!w || !h || fabsf(aspect - 16.0f / 9.0f) > 1e-4f) return false;
    aspect = 1.6f;
    const float pixel = (float)h * aspect / (float)w;
    memcpy(d + DISPLAY_ASPECT, &aspect, 4);
    memcpy(d + DISPLAY_PIXEL_ASPECT, &pixel, 4);
    return true;
}
