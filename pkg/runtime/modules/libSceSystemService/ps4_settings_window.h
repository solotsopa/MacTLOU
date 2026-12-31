// SPDX-License-Identifier: GPL-2.0-or-later
// The settings window: how it looks and what it asks. What the settings do is in ps4_settings.m.
#pragma once
#import <Cocoa/Cocoa.h>
#include <stdbool.h>
#include "ps4_settings_file.h"

typedef struct {
    Ps4SettingsFile shown;
    struct { bool pro, upscale, hud, vibration, metal, icons, mouse_pad; } locked; // set by the environment
    bool icon_sets[PS4_ICONS_AUTO]; // the icon sets this game has, by their stored value
    bool in_game;                   // shown while the game runs, with a Cancel button
    int icons_in_use;               // the set the game loaded; -1 before it did
} Ps4SettingsView;

@interface PS4SettingsWindow : NSWindow
- (instancetype)initWithView:(const Ps4SettingsView *)view;
// Called once, when the user is done; `save` is false for Cancel.
@property(nonatomic, copy) void (^done)(BOOL save);
// s with what the user chose. Settings set by the environment keep the value in s.
- (void)read:(Ps4SettingsFile *)s;
@end

// The icon set for the connected controller, or PC without one, and that controller's name (nil without one).
// Main thread. wait_s: how long to wait for macOS to report a controller; it does so shortly after the launch.
int ps4_settings_connected_icons(double wait_s, NSString **name);
