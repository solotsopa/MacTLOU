// SPDX-License-Identifier: GPL-2.0-or-later
// The settings window's language choice and texts, and the settings file.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ps4_aspect.h"
#include "ps4_language.h"
#include "ps4_settings_file.h"
#include "ps4_settings_text.h"

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int pick1(const char *l, uint32_t set) { return ps4_language_pick(&l, 1, set); }

static void pick(void) {
    static const struct { const char *l; int code; } k[] = {
        {"ja-JP", 0}, {"en", 1}, {"en-US", 1}, {"fr-FR", 2}, {"es-ES", 3}, {"de-DE", 4}, {"de", 4}, {"it", 5},
        {"nl", 6}, {"pt-PT", 7}, {"ru-RU", 8}, {"ko", 9}, {"zh-Hant-TW", 10}, {"zh-HK", 10}, {"zh-Hans-HK", 11},
        {"zh", 11}, {"fi-FI", 12}, {"sv", 13}, {"da", 14}, {"nb-NO", 15}, {"nn", 15}, {"pl", 16}, {"pt-BR", 17},
        {"en-GB", 18}, {"tr", 19}, {"es-419", 20}, {"es-MX", 20}, {"ar", 21}, {"fr-CA", 22}, {"cs", 23}, {"hu", 24},
        {"el", 25}, {"ro", 26}, {"th", 27}, {"vi", 28}, {"id-ID", 29},
    };
    for (size_t i = 0; i < sizeof(k) / sizeof(k[0]); i++) CHECK(pick1(k[i].l, PS4_LANG_ALL) == k[i].code);
    CHECK(pick1("fil-PH", PS4_LANG_ALL) == 1); // not Finnish
    CHECK(pick1("uk", PS4_LANG_ALL) == 1);
    // Order of preference, regional variants, then English, then what there is.
    const char *two[] = {"uk-UA", "de-DE"};
    CHECK(ps4_language_pick(two, 2, PS4_LANG_ALL) == 4);
    const char *de_fr[] = {"de", "fr"};
    CHECK(ps4_language_pick(de_fr, 2, 1u << 1 | 1u << 2) == 2);
    CHECK(pick1("en-GB", 1u << 1 | 1u << 2) == 1);
    CHECK(pick1("pt-BR", 1u << 1 | 1u << 7) == 7);
    CHECK(pick1("zh-Hant", 1u << 1 | 1u << 11) == 11);
    CHECK(pick1("de", 1u << 2 | 1u << 18) == 18);
    CHECK(pick1("de", 1u << 8 | 1u << 16) == 8);
    CHECK(ps4_language_pick(NULL, 0, 0) == 1);
}

static void name(void) {
    CHECK(ps4_language_from_name("de") == 4 && ps4_language_from_name("German") == 4);
    CHECK(ps4_language_from_name("4") == 4 && ps4_language_from_name("pt-BR") == 17);
    CHECK(ps4_language_from_name("30") == -1 && ps4_language_from_name("-1") == -1);
    CHECK(ps4_language_from_name("") == -1 && ps4_language_from_name(NULL) == -1);
}

static void texts(void) {
    for (int l = 0; l < PS4_LANG_COUNT; l++) {
        for (int i = 0; i < ST_COUNT; i++) {
            const char *s = ps4_settings_text(l, i);
            CHECK(s && *s);
            CHECK((strstr(s, "%@") != NULL) == (i == ST_MENU_QUIT));
        }
        CHECK(strstr(ps4_settings_text(l, ST_HINT), "⌘,"));
    }
    CHECK(!strcmp(ps4_settings_text(-1, ST_OK), "OK"));
}

static char g_dir[256];

static void write_file(const char *name, const void *data, size_t n) {
    char p[512];
    snprintf(p, sizeof(p), "%s/%s", g_dir, name);
    FILE *f = fopen(p, "wb");
    CHECK(f && fwrite(data, 1, n, f) == n && fclose(f) == 0);
}

static void write_text(const char *name, const char *s) { write_file(name, s, strlen(s)); }

static void trp(void) {
    static const char *names[] = {"TROPCONF.ESFM", "TROP.ESFM", "TROP_01.ESFM", "TROP_04.SFM",
                                  "TROP_30.ESFM",  "TROP_xx.ESFM", "TROP_05.PNG", "TROP_29.ESFM"};
    enum { N = sizeof(names) / sizeof(names[0]) };
    unsigned char b[0x60 + N * 0x40] = {0xDC, 0xA2, 0x4D, 0x00};
    char p[512];
    snprintf(p, sizeof(p), "%s/t.trp", g_dir);
    b[0x13] = N;
    b[0x17] = 0x40;
    for (int i = 0; i < N; i++) memcpy(b + 0x60 + i * 0x40, names[i], strlen(names[i]));
    CHECK(ps4_language_trp(p) == 0); // no file
    write_file("t.trp", b, sizeof(b));
    CHECK(ps4_language_trp(p) == (1u << 1 | 1u << 4 | 1u << 29));
    write_file("t.trp", b, 0x60 + 3 * 0x40 + 20); // cut inside an entry
    CHECK(ps4_language_trp(p) == 1u << 1);
    write_file("t.trp", b, 0x20);
    CHECK(ps4_language_trp(p) == 0);
    memset(b + 0x10, 0xff, 4); // absurd entry count: ends with the file
    write_file("t.trp", b, sizeof(b));
    CHECK(ps4_language_trp(p) == (1u << 1 | 1u << 4 | 1u << 29));
    b[0x17] = 0x20;
    write_file("t.trp", b, sizeof(b));
    CHECK(ps4_language_trp(p) == 0);
    b[0x17] = 0x40;
    b[0] = 0;
    write_file("t.trp", b, sizeof(b));
    CHECK(ps4_language_trp(p) == 0);
}

static void file(void) {
    const Ps4SettingsFile def = {.lang = -1, .pro = 1, .upscale = 0, .hud = 1, .vibration = 0, .mouse_pad = 1, .mouse_speed = 100};
    Ps4SettingsFile s = def;
    CHECK(!ps4_settings_file_load(g_dir, "CUSA1", "game", &s) && s.lang == -1 && s.pro == 1);

    write_text("SharedSupport.cfg", "lang=2\npro=0\nupscale=1\nhud=0\nvibration=1\n"); // presets, still asks
    CHECK(!ps4_settings_file_load(g_dir, "CUSA1", "SharedSupport", &s));
    CHECK(s.lang == 2 && !s.pro && s.upscale && !s.hud && s.vibration);

    s = def;
    write_text("game.lang", "8\n");
    CHECK(!ps4_settings_file_load(g_dir, "CUSA1", "game", &s) && s.lang == 8);
    write_text("game.cfg", "lang=4\n");
    CHECK(ps4_settings_file_load(g_dir, "CUSA1", "game", &s) && s.lang == 4 && s.vibration == 0 && s.icons == 0 && s.aspect == 0 && s.mouse_pad == 1 && s.mouse_speed == 100); // older file: default kept

    write_text("CUSA1.cfg", "lang=1\nmetal=4\nother=x\n");
    CHECK(ps4_settings_file_load(g_dir, "CUSA1", "game", &s) && s.lang == 1 && s.metal == 4);
    s.lang = 10;
    s.vibration = 1;
    s.icons = 2;
    s.aspect = 1;
    s.mouse_pad = 0;
    char p[512], buf[256] = {0};
    snprintf(p, sizeof(p), "%s/CUSA1.cfg", g_dir);
    CHECK(ps4_settings_file_write(p, &s)); // keeps the lines of other writers
    FILE *f = fopen(p, "r");
    CHECK(f && fread(buf, 1, sizeof(buf) - 1, f) > 0);
    fclose(f);
    CHECK(strstr(buf, "lang=10\n") && strstr(buf, "vibration=1\n") && strstr(buf, "metal=4\n") && strstr(buf, "other=x\n") && strstr(buf, "icons=2\n") && strstr(buf, "aspect=1\n") && strstr(buf, "mouse_pad=0\n") && strstr(buf, "mouse_speed=100\n"));
    s.icons = 0;
    s.aspect = 0;
    s.mouse_pad = 1;
    CHECK(ps4_settings_file_read(p, &s) && s.icons == 2 && s.aspect == 1 && s.mouse_pad == 0);
    write_text("icons.cfg", "icons=9\n"); // unknown set: the game's own
    char q[512];
    snprintf(q, sizeof(q), "%s/icons.cfg", g_dir);
    CHECK(ps4_settings_file_read(q, &s) && s.icons == 0);
    s.icons = 2;
    s.mouse_pad = 0;
    s.aspect = 1;
    snprintf(p, sizeof(p), "%s/missing/CUSA1.cfg", g_dir);
    CHECK(!ps4_settings_file_write(p, &s));
}

static bool detect(const char *name, const uint8_t *image, size_t n) {
    write_file(name, image, n);
    char p[512];
    snprintf(p, sizeof(p), "%s/%s", g_dir, name);
    FILE *f = fopen(p, "rb");
    CHECK(f);
    const bool found = ps4_aspect_detect(f);
    fclose(f);
    return found;
}

// The Last of Us Remastered 1.11: only its own initializer matches, and the display variables change only when
// 16:10 is chosen and they hold what that initializer leaves.
static void aspect(void) {
    static const uint8_t init[] = {0x48, 0x8d, 0x05, 0x29, 0xef, 0xce, 0x00, 0xc5, 0xf8, 0x10, 0x0d, 0x31,
                                   0xb6, 0x6b, 0x00, 0xc5, 0xf8, 0x57, 0xc0, 0xc7, 0x00, 0x00, 0x00, 0x00,
                                   0x00, 0xc6, 0x40, 0x05, 0x00, 0xc6, 0x40, 0x04, 0x00, 0xc7, 0x40, 0x14,
                                   0x00, 0x00, 0x00, 0x00, 0xc7, 0x40, 0x18, 0x39, 0x8e, 0xe3, 0x3f};
    const size_t n = 0x17a0000;
    uint8_t *mem = calloc(1, n);
    CHECK(mem);
    uint32_t *size = (uint32_t *)(mem + 0x179f828);
    float *shape = (float *)(mem + 0x179f830); // pixel aspect; aspect is shape[2]
    CHECK(!ps4_aspect_detect(NULL) && !detect("other", mem, 0xac0000) && !ps4_aspect_supported());
    ps4_aspect_choose(true);
    CHECK(!ps4_aspect_is_16_10() && !ps4_aspect_apply(mem, n)); // not a known game
    memcpy(mem + 0xab08f0, init, sizeof(init));
    CHECK(!detect("short", mem, 0xab0900)); // ends inside the code
    CHECK(detect("game", mem, 0xac0000) && ps4_aspect_supported() && ps4_aspect_is_16_10());
    CHECK(!ps4_aspect_apply(mem, n)); // before the initializer ran
    size[0] = 1920, size[1] = 1080, shape[0] = 1.0f, shape[2] = 16.0f / 9.0f;
    ps4_aspect_choose(false);
    CHECK(!ps4_aspect_apply(mem, n) && shape[0] == 1.0f && shape[2] == 16.0f / 9.0f);
    ps4_aspect_choose(true);
    CHECK(ps4_aspect_apply(mem, n) && shape[2] == 1.6f && shape[0] > 0.8999f && shape[0] < 0.9001f);
    mem[0xab08f0 + 3] ^= 1; // another build of the game
    CHECK(!detect("build", mem, 0xac0000) && !ps4_aspect_is_16_10());
    free(mem);
}

int main(int argc, char **argv) {
    CHECK(argc == 3);
    snprintf(g_dir, sizeof(g_dir), "%s", argv[2]);
    static const struct { const char *name; void (*fn)(void); } cases[] = {
        {"pick", pick}, {"name", name}, {"texts", texts}, {"trp", trp}, {"file", file}, {"aspect", aspect}};
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        if (strcmp(argv[1], cases[i].name) != 0) continue;
        cases[i].fn();
        printf("PASS %s\n", argv[1]);
        return 0;
    }
    return 2;
}
