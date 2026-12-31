// Settings of the host application, resolved once before the guest starts
// (ps4_host_settings_init, called from main()):
//   - PS4 Pro (Neo) mode reported to the game (sceKernelIsNeoMode; on by default),
//   - the Metal renderer,
//   - MetalFX upscaling of the presented frame,
//   - the FPS counter,
//   - controller vibration (scePadSetVibration; off by default),
//   - mouse controls and their speed (ps4_mouse_look.h),
//   - the button icons the game draws: PlayStation, Xbox, PC (keyboard and mouse), or the ones for the controller
//     that is connected at the start (the default). Xbox and PC are only offered when the application root has
//     button-icons/xbox or button-icons/pc with changed copies of game files; they replace the originals
//     (ps4_vfs_set_overlay),
//   - the system language (sceSystemServiceParamGetInt(ORBIS_SYSTEM_SERVICE_PARAM_ID_LANG)): the first of the
//     user's macOS languages that the game's data has, or lang= in the settings file. It is not in the window:
//     games take it as the default for a new profile only. The Last of Us Remastered stores its text, subtitle
//     and speech language in its profile save, and its Options menu changes them.
// Values come from ~/Library/Application Support/PS4Recomp/settings/<title id>.cfg; a window
// (ps4_settings_window.h) asks for them on the first launch and whenever Option is held at startup, and Cmd+,
// opens it as a sheet of the game window (ps4_host_settings_show). The game reads the Pro mode many times and
// keeps what it derives from it, so that changes with a restart, as do the renderer and the button icons, which the
// game loads once; the others change at once. Environment variables override the stored
// values: PS4_LANG, PS4_PRO=0|1 (or PS4_NEO_MODE), PS4_GNM_METAL=3|4, PS4_UPSCALE=off|metalfx,
// MTL_HUD_ENABLED=0|1, PS4_VIBRATION=0|1, PS4_MOUSE_PAD=0|1, PS4_BUTTON_ICONS=auto|playstation|xbox|pc;
// PS4_NO_DIALOGS=1 never shows the window.
//
// The window is in the macOS user language.

#import <Cocoa/Cocoa.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "ps4_game_key.h"
#include "ps4_language.h"
#include "ps4_settings_file.h"
#include "ps4_mouse_look.h"
#include "ps4_settings_text.h"
#import "ps4_settings_window.h"
#include "ps4_vfs.h"
#include "recomp_runtime.h"

// Languages with a speech pack in the game data, else those of its trophy packs; every language
// when the data has neither.
static uint32_t available_langs(void) {
    const char *root = ps4_vfs_get_app_root();
    uint32_t set = 0;
    for (int i = 0; i < PS4_LANG_COUNT; i++) {
        char p[2300];
        struct stat st;
        snprintf(p, sizeof(p), "%s/build/ps4/main/sound1/streams/speech/%s-sp.psarc", root ? root : ".",
                 ps4_languages[i].pack);
        bool ok = stat(p, &st) == 0;
        if (!ok) {
            snprintf(p, sizeof(p), "%s/build/ps4/main/sound1/streams/speech/%s", root ? root : ".",
                     ps4_languages[i].pack);
            ok = stat(p, &st) == 0;
        }
        if (ok) set |= 1u << i;
    }
    if (set) return set;
    for (int i = 0; i < 100; i++) {
        char guest[64], host[1024];
        snprintf(guest, sizeof(guest), "/app0/sce_sys/trophy/trophy%02d.trp", i);
        if (ps4_vfs_resolve(guest, host, sizeof(host)) != 0) break;
        struct stat st;
        if (stat(host, &st) != 0) break;
        set |= ps4_language_trp(host);
    }
    return set ? set : PS4_LANG_ALL;
}

// The first of the user's macOS languages that is in the set.
static int system_language(uint32_t set) {
    @autoreleasepool {
        const char *locales[32];
        int n = 0;
        for (NSString *l in [NSLocale preferredLanguages]) {
            if (n < 32) locales[n++] = l.UTF8String;
        }
        return ps4_language_pick(locales, n, set);
    }
}

int ps4_host_ui_language(void) {
    static int lang;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lang = system_language(PS4_LANG_ALL); });
    return lang;
}

static NSString *text(Ps4SettingsText id) { return @(ps4_settings_text(ps4_host_ui_language(), id)); }

// The stored choice, and the values in use: environment variables override the choice, and
// some changes are in use after a restart.
static Ps4SettingsFile g_stored = {.lang = -1, .pro = 1, .upscale = 0, .hud = 1, .vibration = 0, .icons = PS4_ICONS_AUTO, .mouse_pad = 1, .mouse_speed = 100, .metal = 3};
static int g_lang, g_pro, g_metal;
static int g_icons;      // the choice at the start, PS4_ICONS_AUTO included
static int g_icons_used; // the set the game loaded
static atomic_bool g_upscale, g_hud, g_vibration;
static bool g_settings_ready;
static struct { bool lang, pro, upscale, hud, vibration, metal, icons, mouse_pad; } g_locked; // set by the environment

static bool env_set(const char *name) {
    const char *e = getenv(name);
    return e && *e;
}

static void settings_dir(char *out, size_t n) {
    // Follows the save data location (PS4RECOMP_DATA_DIR), so a separate data dir
    // also has its own settings.
    const char *data_dir = getenv("PS4RECOMP_DATA_DIR");
    if (data_dir && *data_dir) {
        snprintf(out, n, "%s/settings", data_dir);
        return;
    }
    const char *home = getenv("HOME");
    snprintf(out, n, "%s/Library/Application Support/PS4Recomp/settings", home ? home : ".");
}

// Names of the button icon sets by their stored value.
static const char *const kIconSets[] = {"playstation", "xbox", "pc", "auto"};

// The folder with the game files of an icon set; false when this game has none.
static bool icons_dir(int set, char *out, size_t n) {
    struct stat st;
    if (set <= PS4_ICONS_PLAYSTATION || set >= PS4_ICONS_AUTO) return false;
    snprintf(out, n, "%s/button-icons/%s", ps4_vfs_get_app_root(), kIconSets[set]);
    return stat(out, &st) == 0 && S_ISDIR(st.st_mode);
}

static void game_key(char *out, size_t n) {
    if (!ps4_current_game_key(out, n)) snprintf(out, n, "default");
}

static bool save_settings(const Ps4SettingsFile *s) {
    char dir[1500], key[256], path[2048];
    settings_dir(dir, sizeof(dir));
    [[NSFileManager defaultManager] createDirectoryAtPath:@(dir) withIntermediateDirectories:YES attributes:nil error:nil];
    game_key(key, sizeof(key));
    snprintf(path, sizeof(path), "%s/%s.cfg", dir, key);
    if (ps4_settings_file_write(path, s)) return true;
    fprintf(stderr, "[ps4-settings] could not write %s\n", path);
    return false;
}

static NSAlert *notice(Ps4SettingsText id) {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = text(id);
    [alert addButtonWithTitle:text(ST_OK)];
    return alert;
}

// How long the start waits for a controller: macOS reports the connected ones a moment after the launch.
#define ICONS_WAIT_S 1.0

// The icon set for a choice, one that this game has.
static int icons_for(int choice, double wait_s) {
    char dir[1100];
    if (choice == PS4_ICONS_AUTO) {
        if (!icons_dir(PS4_ICONS_XBOX, dir, sizeof(dir)) && !icons_dir(PS4_ICONS_PC, dir, sizeof(dir))) return PS4_ICONS_PLAYSTATION;
        NSString *name;
        choice = ps4_settings_connected_icons(wait_s, &name);
        if (wait_s > 0) fprintf(stderr, "[ps4-settings] controller for the button icons: %s\n", name ? name.UTF8String : "none");
    }
    return icons_dir(choice, dir, sizeof(dir)) ? choice : PS4_ICONS_PLAYSTATION;
}

// What the window shows: the stored choice, and the value in use for an option the environment sets.
static Ps4SettingsFile shown_settings(const Ps4SettingsFile *stored) {
    Ps4SettingsFile s = *stored;
    if (g_locked.pro) s.pro = g_pro;
    if (g_locked.metal) s.metal = g_metal;
    if (g_locked.icons) s.icons = g_icons;
    if (g_locked.upscale) s.upscale = atomic_load(&g_upscale);
    if (g_locked.hud) s.hud = atomic_load(&g_hud);
    if (g_locked.vibration) s.vibration = atomic_load(&g_vibration);
    if (g_locked.mouse_pad) s.mouse_pad = ps4_mouse_look_enabled();
    return s;
}

static PS4SettingsWindow *make_window(const Ps4SettingsFile *stored, bool in_game) {
    Ps4SettingsView v = {.shown = shown_settings(stored), .in_game = in_game,
                         .icons_in_use = in_game ? g_icons_used : -1};
    v.locked.pro = g_locked.pro;
    v.locked.upscale = g_locked.upscale;
    v.locked.hud = g_locked.hud;
    v.locked.vibration = g_locked.vibration;
    v.locked.metal = g_locked.metal;
    v.locked.icons = g_locked.icons;
    v.locked.mouse_pad = g_locked.mouse_pad;
    char dir[1100];
    for (int i = 0; i < PS4_ICONS_AUTO; i++) v.icon_sets[i] = i == PS4_ICONS_PLAYSTATION || icons_dir(i, dir, sizeof(dir));
    return [[PS4SettingsWindow alloc] initWithView:&v];
}

static void show_startup_window(Ps4SettingsFile *s) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        PS4SettingsWindow *w = make_window(s, false);
        w.done = ^(BOOL save) {
            (void)save;
            [NSApp stopModal];
        };
        [w center];
        [NSApp activateIgnoringOtherApps:YES];
        [NSApp runModalForWindow:w];
        [w orderOut:nil];
        [w read:s];
        if (!save_settings(s)) [notice(ST_SAVE_FAILED) runModal];
    }
}

void ps4_host_settings_init(void) {
    if (g_settings_ready) return;
    char dir[1500], key[256], base[256];
    settings_dir(dir, sizeof(dir));
    game_key(key, sizeof(key));
    if (!ps4_game_key_for_root(NULL, ps4_vfs_get_app_root(), base, sizeof(base))) snprintf(base, sizeof(base), "default");
    Ps4SettingsFile s = g_stored;
    // An app can bring its own starting values; the user's saved settings replace them.
    char defaults[1100];
    snprintf(defaults, sizeof(defaults), "%s/default-settings.cfg", ps4_vfs_get_app_root());
    ps4_settings_file_read(defaults, &s);
    const bool stored = ps4_settings_file_load(dir, key, base, &s);
    if (s.metal != 3 && s.metal != 4) s.metal = 3;
    if (s.lang < 0 || s.lang >= PS4_LANG_COUNT) s.lang = system_language(available_langs());

    // Environment overrides.
    const int env_lang = ps4_language_from_name(getenv("PS4_LANG"));
    g_locked.lang = env_lang >= 0;
    g_locked.pro = env_set("PS4_PRO") || env_set("PS4_NEO_MODE");
    g_locked.metal = env_set("PS4_GNM_METAL");
    g_locked.upscale = env_set("PS4_UPSCALE");
    g_locked.hud = env_set("MTL_HUD_ENABLED");
    g_locked.vibration = env_set("PS4_VIBRATION");
    g_locked.mouse_pad = ps4_mouse_look_locked();
    g_locked.icons = env_set("PS4_BUTTON_ICONS");
    g_lang = env_lang;
    g_icons = PS4_ICONS_PLAYSTATION;
    for (int i = 0; g_locked.icons && i <= PS4_ICONS_AUTO; i++) {
        if (strcasecmp(getenv("PS4_BUTTON_ICONS"), kIconSets[i]) == 0) g_icons = i;
    }
    g_pro = env_set("PS4_NEO_MODE") ? getenv("PS4_NEO_MODE")[0] == '1'
                                    : g_locked.pro && strcmp(getenv("PS4_PRO"), "0") != 0;
    g_metal = g_locked.metal && env_set("PS4_GNM_METAL") ? (atoi(getenv("PS4_GNM_METAL")) == 4 ? 4 : 3) : 3;
    atomic_store(&g_upscale, g_locked.upscale && strcasecmp(getenv("PS4_UPSCALE"), "metalfx") == 0);
    atomic_store(&g_hud, g_locked.hud && strcmp(getenv("MTL_HUD_ENABLED"), "0") != 0);
    atomic_store(&g_vibration, g_locked.vibration && strcmp(getenv("PS4_VIBRATION"), "0") != 0);

    const bool option_held = ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0;
    if ((!stored || option_held) && ps4_host_settings_available() && !getenv("PS4_LANG")) {
        if ([NSThread isMainThread]) {
            show_startup_window(&s);
        } else {
            __block Ps4SettingsFile bs = s;
            dispatch_sync(dispatch_get_main_queue(), ^{ show_startup_window(&bs); });
            s = bs;
        }
    }
    g_stored = s;
    if (!g_locked.lang) g_lang = s.lang;
    if (!g_locked.pro) g_pro = s.pro;
    if (!g_locked.metal) g_metal = s.metal;
    if (!g_locked.icons) g_icons = s.icons;
    // GameController reports on the main thread's run loop.
    if ([NSThread isMainThread]) {
        g_icons_used = icons_for(g_icons, ICONS_WAIT_S);
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{ g_icons_used = icons_for(g_icons, ICONS_WAIT_S); });
    }
    char overlay[1100];
    ps4_vfs_set_overlay(icons_dir(g_icons_used, overlay, sizeof(overlay)) ? overlay : NULL);
    if (!g_locked.upscale) atomic_store(&g_upscale, s.upscale != 0);
    if (!g_locked.hud) atomic_store(&g_hud, s.hud != 0);
    if (!g_locked.vibration) atomic_store(&g_vibration, s.vibration != 0);
    if (!g_locked.mouse_pad) ps4_mouse_look_set_enabled(s.mouse_pad != 0);
    ps4_mouse_look_set_speed(s.mouse_speed);
    g_settings_ready = true;
    fprintf(stderr, "[ps4-settings] language %d, PS4 Pro mode %s, MetalFX upscaling %s, FPS HUD %s, vibration %s, button icons %s (%s)\n",
            g_lang, g_pro ? "on" : "off", atomic_load(&g_upscale) ? "on" : "off", atomic_load(&g_hud) ? "on" : "off",
            atomic_load(&g_vibration) ? "on" : "off", kIconSets[g_icons], kIconSets[g_icons_used]);
}

bool ps4_host_settings_available(void) { return getenv("PS4_NO_DIALOGS") == NULL; }

static void begin_sheet(NSAlert *alert, NSWindow *window, void (^done)(NSModalResponse)) {
    alert.window.preventsApplicationTerminationWhenModal = NO;
    [alert beginSheetModalForWindow:window
                  completionHandler:^(NSModalResponse r) {
                      [alert.window orderOut:nil];
                      done(r);
                  }];
}

static void ask_restart(NSWindow *window, void (*closed)(void)) {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = text(ST_RESTART_TITLE);
    alert.informativeText = text(ST_RESTART_TEXT);
    [alert addButtonWithTitle:text(ST_LATER)]; // the default: a restart loses unsaved progress
    [alert addButtonWithTitle:text(ST_RESTART_NOW)];
    begin_sheet(alert, window, ^(NSModalResponse r) {
        if (r == NSAlertSecondButtonReturn) {
            const int err = ps4_host_restart();
            fprintf(stderr, "[ps4-settings] restart failed: %s\n", strerror(err));
            begin_sheet(notice(ST_RESTART_FAILED), window, ^(NSModalResponse r2) {
                (void)r2;
                closed();
            });
            return;
        }
        closed();
    });
}

void ps4_host_settings_show(void *ns_window, void (*closed)(void)) {
    ps4_host_settings_init();
    NSWindow *window = (__bridge NSWindow *)ns_window;
    PS4SettingsWindow *w = make_window(&g_stored, true);
    __weak PS4SettingsWindow *weak = w;
    w.done = ^(BOOL save) { [window endSheet:weak returnCode:save ? NSModalResponseOK : NSModalResponseCancel]; };
    [window beginSheet:w
        completionHandler:^(NSModalResponse r) {
            [w orderOut:nil];
            if (r != NSModalResponseOK) {
                closed();
                return;
            }
            Ps4SettingsFile s = g_stored;
            [w read:&s];
            if (!g_locked.upscale) atomic_store(&g_upscale, s.upscale != 0);
            if (!g_locked.hud) atomic_store(&g_hud, s.hud != 0);
            if (!g_locked.vibration) atomic_store(&g_vibration, s.vibration != 0);
            if (!g_locked.mouse_pad) ps4_mouse_look_set_enabled(s.mouse_pad != 0);
            ps4_mouse_look_set_speed(s.mouse_speed);
            if (!save_settings(&s)) {
                begin_sheet(notice(ST_SAVE_FAILED), window, ^(NSModalResponse r2) {
                    (void)r2;
                    closed();
                });
                return;
            }
            // Asks only about what the user changed now, not again about a restart put off before.
            const Ps4SettingsFile old = g_stored;
            g_stored = s;
            if ((!g_locked.pro && s.pro != old.pro && s.pro != g_pro) || (!g_locked.metal && s.metal != old.metal && s.metal != g_metal) ||
                (!g_locked.icons && s.icons != old.icons && icons_for(s.icons, 0) != g_icons_used)) {
                ask_restart(window, closed);
            } else {
                closed();
            }
        }];
}

int ps4_host_choose_language(void) {
    ps4_host_settings_init();
    return g_lang;
}

int ps4_host_setting_pro_mode(void) {
    ps4_host_settings_init();
    return g_pro;
}

int ps4_host_setting_upscale(void) {
    ps4_host_settings_init();
    return atomic_load(&g_upscale);
}

int ps4_host_setting_metal(void) {
    ps4_host_settings_init();
    return g_metal;
}

int ps4_host_setting_hud(void) {
    ps4_host_settings_init();
    return atomic_load(&g_hud);
}

int ps4_host_setting_vibration(void) {
    ps4_host_settings_init();
    return atomic_load(&g_vibration);
}
